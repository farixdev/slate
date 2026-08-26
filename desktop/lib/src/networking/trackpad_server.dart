import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:slate_protocol/slate_protocol.dart';

import '../diagnostics/diagnostics.dart';
import '../input/input_injector.dart';
import '../pairing/pairing_service.dart';
import '../windows/win_system.dart';
import 'client_session.dart';

/// Whether the server is listening, and why not if it is not.
enum ServerPhase { stopped, starting, listening, failed }

/// Immutable snapshot of the server for the UI to render.
@immutable
class ServerStatus {
  const ServerStatus({
    required this.phase,
    this.port = 0,
    this.addresses = const [],
    this.failureMessage = '',
  });

  final ServerPhase phase;
  final int port;

  /// Every local IPv4 address the phone could reach us on. Shown in the manual
  /// connection dialog, because a machine on both Wi-Fi and Ethernet has more
  /// than one and only the user knows which network the phone is on.
  final List<String> addresses;

  /// Human-readable reason the server could not start. Never a raw exception.
  final String failureMessage;

  bool get isListening => phase == ServerPhase.listening;

  String get primaryAddress => addresses.isEmpty ? '' : addresses.first;
}

/// Accepts phone connections and routes their input to Windows.
///
/// One authenticated session is active at a time. A second phone that
/// authenticates displaces the first with an explicit reason, which is far
/// less confusing than two devices fighting over one cursor.
class TrackpadServer extends ChangeNotifier {
  TrackpadServer({
    required PairingService pairing,
    required InputInjector injector,
    required Diagnostics diagnostics,
    required DeviceIdentity Function() readServerIdentity,
    required TrackpadSettings Function() readSettings,
    required void Function(TrackpadSettings settings) onSettingsFromClient,
  }) : _pairing = pairing,
       _injector = injector,
       _diagnostics = diagnostics,
       _readServerIdentity = readServerIdentity,
       _readSettings = readSettings,
       _onSettingsFromClient = onSettingsFromClient;

  final PairingService _pairing;
  final InputInjector _injector;
  final Diagnostics _diagnostics;
  final DeviceIdentity Function() _readServerIdentity;
  final TrackpadSettings Function() _readSettings;
  final void Function(TrackpadSettings) _onSettingsFromClient;

  HttpServer? _server;
  ServerStatus _status = const ServerStatus(phase: ServerPhase.stopped);

  final List<ClientSession> _sessions = [];
  ClientSession? _activeSession;

  /// Set by [dispose] so the shutdown path stops notifying a listener tree
  /// that is already gone.
  bool _disposed = false;

  /// Notifies listeners unless this server has been disposed.
  ///
  /// Sessions close asynchronously, so a socket can finish tearing down after
  /// the app has already shut the server down — and notifying a disposed
  /// `ChangeNotifier` throws. Routing every notification through one place is
  /// what stops a new call site from quietly missing the check.
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  ServerStatus get status => _status;

  /// The session currently allowed to drive the cursor, if any.
  ClientSession? get activeSession => _activeSession;

  List<ClientSession> get sessions => List.unmodifiable(_sessions);

  bool get hasActiveSession => _activeSession?.isActive ?? false;

  /// Starts listening on [port], falling back to an ephemeral port if it is
  /// taken.
  ///
  /// Binding is the one startup step that can genuinely fail on a user's
  /// machine — another copy already running, or a firewall policy — so the
  /// failure is captured into [status] as plain language rather than thrown.
  Future<void> start({int port = kDefaultServerPort}) async {
    if (_status.phase == ServerPhase.listening ||
        _status.phase == ServerPhase.starting) {
      return;
    }

    _setStatus(const ServerStatus(phase: ServerPhase.starting));

    try {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, port);
    } on SocketException catch (error) {
      if (error.osError?.errorCode == 10048) {
        // Address already in use. Try an ephemeral port so a second instance,
        // or a stale socket in TIME_WAIT, does not leave the user stranded.
        try {
          _server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
        } on SocketException {
          _failToStart(
            'Another program is already using port $port, and no other '
            'port was available.',
          );
          return;
        }
      } else {
        _failToStart(
          'Windows would not let slate listen for connections. Check that '
          'your firewall allows it on private networks.',
        );
        return;
      }
    }

    final server = _server;
    if (server == null) return;

    server.listen(_handleRequest, onError: (Object _) {}, cancelOnError: false);

    _setStatus(
      ServerStatus(
        phase: ServerPhase.listening,
        port: server.port,
        addresses: await localAddresses(),
      ),
    );
    _diagnostics.log(LogLevel.info, 'Listening on port ${server.port}');
  }

  void _failToStart(String message) {
    _setStatus(
      ServerStatus(phase: ServerPhase.failed, failureMessage: message),
    );
    _diagnostics.log(LogLevel.error, message);
  }

  Future<void> _handleRequest(HttpRequest request) async {
    if (!WebSocketTransformer.isUpgradeRequest(request)) {
      // Anything that is not a WebSocket upgrade gets a terse reply. This port
      // is not a web server and should not look like one.
      request.response
        ..statusCode = HttpStatus.badRequest
        ..headers.contentType = ContentType.text
        ..write('slate companion. Connect with the slate app.');
      await request.response.close();
      return;
    }

    final WebSocket socket;
    try {
      socket = await WebSocketTransformer.upgrade(request);
    } on Exception {
      return;
    }

    final remote = request.connectionInfo?.remoteAddress.address ?? 'unknown';

    final session = ClientSession(
      socket: socket,
      remoteAddress: remote,
      pairing: _pairing,
      serverIdentity: _readServerIdentity(),
      readSettings: _readSettings,
      capabilities: Capabilities.desktopDefaults,
      readScreenSize: () {
        final screen = WinSystem.virtualScreen();
        return (width: screen.width, height: screen.height);
      },
      onInput: _handleInput,
      onAuthenticated: _handleAuthenticated,
      onClosed: _handleClosed,
      onSettingsReceived: _onSettingsFromClient,
    );

    _sessions.add(session);
    _diagnostics.log(LogLevel.info, 'Connection from $remote');
    session.start();
    _notify();
  }

  /// The hot path: one decoded event on its way to the Windows input queue.
  ///
  /// Deliberately does not notify listeners. Rebuilding the dashboard on every
  /// cursor frame would put widget work in front of the thing that has to feel
  /// instant; the UI polls the counters on a timer instead.
  void _handleInput(InputEvent event) {
    _injector.apply(event);
    _diagnostics.countEvent();
  }

  void _handleAuthenticated(ClientSession session) {
    final previous = _activeSession;
    if (previous != null && previous != session && previous.isActive) {
      _diagnostics.log(
        LogLevel.info,
        'Replacing session from ${previous.remoteAddress}',
      );
      unawaited(previous.disconnect(RejectionReason.replaced));

      // Release here rather than leaving it to _handleClosed. That callback
      // only fires after the old socket finishes closing, by which point
      // _activeSession already points at the new session and its identity
      // check can never match — so a phone displaced mid-drag would hand over
      // a physically held mouse button.
      _injector.releaseAll();
    }

    _activeSession = session;
    _diagnostics.log(
      LogLevel.info,
      'Authenticated: ${session.device?.name ?? 'unknown device'}',
    );
    _notify();
  }

  void _handleClosed(ClientSession session, RejectionReason? reason) {
    _sessions.remove(session);

    if (identical(_activeSession, session)) {
      _activeSession = null;
      // The phone is gone; anything it was holding must not stay held. A drag
      // interrupted by a dead Wi-Fi link would otherwise leave the left button
      // down and the PC effectively unusable.
      _injector.releaseAll();
    }

    if (reason != null) {
      _diagnostics.log(LogLevel.info, 'Session closed (${reason.wireName})');
    }
    _notify();
  }

  /// Pushes settings changed on the desktop out to the connected phone.
  void broadcastSettings(TrackpadSettings settings) {
    _activeSession?.sendSettings(settings);
  }

  /// Ends the active session at the user's request.
  Future<void> disconnectActive() async {
    await _activeSession?.disconnect(RejectionReason.unknown);
  }

  /// Drops any session belonging to a device that was just revoked.
  Future<void> disconnectDevice(String deviceId) async {
    for (final session in _sessions.toList(growable: false)) {
      if (session.device?.id == deviceId) {
        await session.disconnect(RejectionReason.revoked);
      }
    }
  }

  Future<void> stop() async {
    for (final session in _sessions.toList(growable: false)) {
      await session.disconnect(RejectionReason.serverShuttingDown);
    }
    _sessions.clear();
    _activeSession = null;

    await _server?.close(force: true);
    _server = null;
    _setStatus(const ServerStatus(phase: ServerPhase.stopped));
  }

  void _setStatus(ServerStatus status) {
    _status = status;
    _notify();
  }

  /// Every usable local IPv4 address, loopback excluded.
  static Future<List<String>> localAddresses() async {
    try {
      final interfaces = await NetworkInterface.list(
        includeLoopback: false,
        type: InternetAddressType.IPv4,
      );
      return [
        for (final interface in interfaces)
          for (final address in interface.addresses)
            if (!address.isLoopback) address.address,
      ];
    } on OSError {
      return const [];
    } on SocketException {
      return const [];
    }
  }

  @override
  void dispose() {
    // Mark first: stop() runs asynchronously and would otherwise notify a
    // ChangeNotifier that super.dispose() has already torn down.
    _disposed = true;
    unawaited(stop());
    super.dispose();
  }
}
