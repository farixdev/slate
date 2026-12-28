import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:slate_client/slate_client.dart';
import 'package:slate_protocol/slate_protocol.dart';

import '../../../core/app_preferences.dart';
import '../../../services/feedback_service.dart';

/// The phone is being asked to pair with a computer.
@immutable
class PairingPrompt {
  const PairingPrompt({
    required this.server,
    required this.pairingOpen,
    this.attemptsRemaining = 0,
    this.lastFailure,
  });

  final DeviceIdentity server;

  /// Whether the computer is currently accepting pairings at all.
  final bool pairingOpen;

  final int attemptsRemaining;

  /// Set after a refused attempt, so the sheet can explain what went wrong.
  final RejectionReason? lastFailure;

  PairingPrompt copyWith({
    int? attemptsRemaining,
    RejectionReason? lastFailure,
    bool clearFailure = false,
  }) => PairingPrompt(
    server: server,
    pairingOpen: pairingOpen,
    attemptsRemaining: attemptsRemaining ?? this.attemptsRemaining,
    lastFailure: clearFailure ? null : (lastFailure ?? this.lastFailure),
  );
}

/// Owns the link and the discovery sweep, and exposes both to the UI.
///
/// The hot path deliberately bypasses this class. Gestures call
/// [connection] directly and its `send` runs synchronously into the socket;
/// nothing about cursor movement passes through a notifier or triggers a
/// rebuild. This class only handles the things a human is waiting on:
/// discovering, pairing, connecting, and reporting why something failed.
class ConnectionController extends ChangeNotifier {
  ConnectionController({
    required DeviceIdentity identity,
    required CredentialStore credentials,
    required AppPreferences preferences,
    required FeedbackService feedback,
  }) : _preferences = preferences,
       _feedback = feedback,
       connection = SlateConnection(
         deviceIdentity: identity,
         credentials: credentials,
       ),
       discovery = DiscoveryClient(deviceId: identity.id) {
    _statusSubscription = connection.statusChanges.listen(_onStatus);
    _eventSubscription = connection.events.listen(_onEvent);
    _discoverySubscription = discovery.computers.listen(_onComputers);
  }

  final AppPreferences _preferences;
  final FeedbackService _feedback;

  /// The live link. Held directly by the trackpad so gestures reach the socket
  /// without an intervening layer.
  final SlateConnection connection;

  final DiscoveryClient discovery;

  late final StreamSubscription<LinkStatus> _statusSubscription;
  late final StreamSubscription<LinkEvent> _eventSubscription;
  late final StreamSubscription<List<DiscoveredComputer>>
  _discoverySubscription;

  LinkStatus _status = const LinkStatus();
  List<DiscoveredComputer> _computers = const [];
  bool _discoveryAvailable = true;
  PairingPrompt? _pairingPrompt;
  bool _isSubmittingCode = false;

  /// The endpoint of the attempt in flight, so a successful connection can be
  /// written into the address book with the address that actually worked.
  ServerEndpoint? _pendingEndpoint;

  LinkStatus get status => _status;
  List<DiscoveredComputer> get computers => _computers;

  /// False when the discovery socket could not be bound, so the UI can go
  /// straight to offering manual entry rather than showing an empty sweep.
  bool get discoveryAvailable => _discoveryAvailable;

  bool get isDiscovering => discovery.isRunning;
  PairingPrompt? get pairingPrompt => _pairingPrompt;
  bool get isSubmittingCode => _isSubmittingCode;
  bool get isConnected => _status.isConnected;
  DeviceIdentity? get computer => _status.computer;

  Future<void> startDiscovery() async {
    if (discovery.isRunning) {
      discovery.reset();
      notifyListeners();
      return;
    }

    _discoveryAvailable = await discovery.start();
    notifyListeners();
  }

  Future<void> stopDiscovery() async {
    await discovery.stop();
    notifyListeners();
  }

  /// Clears the list and probes again, for the "Try again" button.
  void sweepAgain() {
    discovery.reset();
    notifyListeners();
  }

  Future<void> connectToDiscovered(DiscoveredComputer target) => _connect(
    ServerEndpoint(
      host: target.host,
      port: target.port,
      serverId: target.id,
      name: target.name,
    ),
  );

  Future<void> connectToKnown(KnownComputer target) => _connect(
    ServerEndpoint(
      host: target.host,
      port: target.port,
      serverId: target.id,
      name: target.name,
    ),
  );

  /// Connects to a hand-typed address.
  ///
  /// No server id is known yet, so the handshake supplies it; the phone will
  /// still recognise an already-paired computer once it answers.
  Future<void> connectManually(String host, int port) =>
      _connect(ServerEndpoint(host: host.trim(), port: port));

  /// Connects using a scanned QR code, pairing in the same step.
  Future<void> connectWithQr(PairingUri pairing) => _connect(
    ServerEndpoint(
      host: pairing.host,
      port: pairing.port,
      serverId: pairing.serverId,
      name: pairing.serverName,
    ),
    qrToken: pairing.qrToken,
  );

  Future<void> _connect(
    ServerEndpoint endpoint, {
    String? pairingCode,
    String? qrToken,
  }) async {
    _pairingPrompt = null;
    _pendingEndpoint = endpoint;
    notifyListeners();

    await connection.connect(
      endpoint,
      pairingCode: pairingCode,
      qrToken: qrToken,
    );
  }

  /// Submits a code the user typed on the pairing screen.
  void submitPairingCode(String code) {
    if (_isSubmittingCode) return;

    _isSubmittingCode = true;
    _pairingPrompt = _pairingPrompt?.copyWith(clearFailure: true);
    notifyListeners();
    connection.submitPairingCode(code);
  }

  /// Reconnects to the most recent computer, if there is one.
  ///
  /// Used on launch when auto-connect is on, so the common case — the same
  /// phone and the same PC as yesterday — needs no interaction at all.
  Future<bool> autoConnect() async {
    if (!_preferences.autoConnect) return false;

    final last = _preferences.lastComputer;
    if (last == null) return false;

    await connectToKnown(last);
    return true;
  }

  Future<void> retry() => connection.retryNow();

  Future<void> disconnect() async {
    _pairingPrompt = null;
    await connection.disconnect();
    notifyListeners();
  }

  /// Pushes locally changed settings to the computer.
  void pushSettings(TrackpadSettings settings) =>
      connection.sendSettings(settings);

  void _onStatus(LinkStatus status) {
    _status = status;
    notifyListeners();
  }

  Future<void> _onEvent(LinkEvent event) async {
    switch (event) {
      case PairingRequired(:final server, :final pairingOpen):
        _isSubmittingCode = false;
        _pairingPrompt = PairingPrompt(
          server: server,
          pairingOpen: pairingOpen,
          attemptsRemaining: PairingCrypto.maxPairingAttempts,
        );
        notifyListeners();

      case PairingRefused(:final reason, :final attemptsRemaining):
        _isSubmittingCode = false;
        _pairingPrompt = _pairingPrompt?.copyWith(
          attemptsRemaining: attemptsRemaining,
          lastFailure: reason,
        );
        _feedback.failure();
        notifyListeners();

      case PairingSucceeded():
        _isSubmittingCode = false;
        _pairingPrompt = null;
        _feedback.success();
        notifyListeners();

      case LinkConnected(:final server):
        _pairingPrompt = null;
        _feedback.success();
        await _rememberConnection(server);
        // Stop probing once connected: the sweep is only useful while the user
        // is looking for something, and it costs radio time.
        await discovery.stop();
        notifyListeners();

      case SettingsReceived(:final settings):
        await _preferences.adoptTrackpadFromPeer(settings);

      case LinkClosed():
        notifyListeners();
    }
  }

  Future<void> _rememberConnection(DeviceIdentity server) async {
    final endpoint = _pendingEndpoint;
    if (endpoint == null || server.id.isEmpty) return;

    await _preferences.rememberComputer(
      KnownComputer(
        id: server.id,
        name: server.name,
        host: endpoint.host,
        port: endpoint.port,
        osLabel: server.osLabel,
        lastConnected: DateTime.now(),
      ),
    );
  }

  void _onComputers(List<DiscoveredComputer> computers) {
    _computers = computers;
    notifyListeners();
  }

  /// Forgets a computer entirely: address book entry and pairing token.
  Future<void> forgetComputer(
    String serverId,
    CredentialStore credentials,
  ) async {
    await credentials.deleteToken(serverId);
    await _preferences.forgetComputer(serverId);
    if (_status.computer?.id == serverId) await disconnect();
    notifyListeners();
  }

  bool _disposed = false;

  /// Screens stop the search as they close, and that finishes a moment later.
  /// When the whole app is closing, this object is already gone by then.
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_statusSubscription.cancel());
    unawaited(_eventSubscription.cancel());
    unawaited(_discoverySubscription.cancel());
    unawaited(discovery.dispose());
    unawaited(connection.dispose());
    super.dispose();
  }
}
