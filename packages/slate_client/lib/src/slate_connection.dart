import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:slate_protocol/slate_protocol.dart';

import 'credential_store.dart';
import 'link_state.dart';

/// Something the connection wants to tell the UI about, beyond its state.
sealed class LinkEvent {
  const LinkEvent();
}

/// The computer wants a pairing code before it will accept this phone.
class PairingRequired extends LinkEvent {
  const PairingRequired({required this.server, required this.pairingOpen});

  final DeviceIdentity server;
  final bool pairingOpen;
}

/// A pairing attempt was refused.
class PairingRefused extends LinkEvent {
  const PairingRefused({required this.reason, required this.attemptsRemaining});

  final RejectionReason reason;
  final int attemptsRemaining;
}

/// Pairing succeeded and a token was stored.
class PairingSucceeded extends LinkEvent {
  const PairingSucceeded(this.server);

  final DeviceIdentity server;
}

/// The computer sent settings the phone should adopt.
class SettingsReceived extends LinkEvent {
  const SettingsReceived(this.settings);

  final TrackpadSettings settings;
}

/// The session is authenticated and input may be sent.
class LinkConnected extends LinkEvent {
  const LinkConnected(this.server);

  final DeviceIdentity server;
}

/// The session ended.
class LinkClosed extends LinkEvent {
  const LinkClosed(this.failure);

  final LinkFailure failure;
}

/// The phone's end of the link.
///
/// Owns the WebSocket, the handshake, the heartbeat, and automatic reconnect.
/// Pure `dart:io`, so the same implementation runs on Android, on iOS, and in
/// a headless test.
///
/// The one performance rule that governs the design: [send] is synchronous and
/// does no work beyond encoding a handful of bytes and handing them to the
/// socket. No await, no stream hop, no state notification. A gesture callback
/// on the phone can call it directly at 120Hz without touching the frame
/// budget.
class SlateConnection {
  SlateConnection({
    required this.deviceIdentity,
    required CredentialStore credentials,
    Set<String> capabilities = const {
      Capabilities.scroll,
      Capabilities.horizontalScroll,
      Capabilities.gestures,
      Capabilities.keyboard,
      Capabilities.textInput,
    },
  }) : _credentials = credentials,
       _capabilities = capabilities;

  /// How long to wait for the socket itself before giving up.
  static const Duration connectTimeout = Duration(seconds: 6);

  /// How long to wait for the handshake to finish once connected.
  static const Duration handshakeTimeout = Duration(seconds: 8);

  /// Reconnect backoff, in order. The first retry is almost immediate because
  /// the overwhelmingly common outage is a one-second Wi-Fi hiccup; the later
  /// steps back off so a phone left in a pocket does not hammer the network
  /// or the battery.
  static const List<Duration> backoffSchedule = [
    Duration(milliseconds: 400),
    Duration(milliseconds: 900),
    Duration(seconds: 2),
    Duration(seconds: 4),
    Duration(seconds: 8),
    Duration(seconds: 15),
  ];

  final DeviceIdentity deviceIdentity;
  final CredentialStore _credentials;
  final Set<String> _capabilities;

  final _random = Random();
  final StreamController<LinkEvent> _events =
      StreamController<LinkEvent>.broadcast();
  final StreamController<LinkStatus> _statusChanges =
      StreamController<LinkStatus>.broadcast();

  WebSocket? _socket;
  StreamSubscription<dynamic>? _subscription;
  Timer? _handshakeTimer;
  Timer? _heartbeatTimer;
  Timer? _reconnectTimer;

  final Stopwatch _clock = Stopwatch()..start();

  LinkStatus _status = const LinkStatus();
  ServerEndpoint? _endpoint;
  DeviceIdentity? _server;

  /// Set while a pairing attempt is in flight, so a user who taps submit twice
  /// does not burn two of the computer's limited attempts on one code.
  bool _awaitingPairResult = false;

  bool _shouldReconnect = false;
  int _reconnectAttempt = 0;

  /// Guards the one automatic retry after a stale token is discarded, so a
  /// computer that keeps saying "unknown device" cannot spin us in a loop.
  bool _tokenPurgedThisAttempt = false;

  /// Set when the computer has just refused the stored token, so the immediate
  /// retry goes in as an unpaired device and reaches the pairing prompt.
  bool _ignoreStoredToken = false;

  int _pingSequence = 0;
  int? _outstandingPing;
  double _smoothedRtt = 0;
  int _framesSent = 0;

  Stream<LinkEvent> get events => _events.stream;
  Stream<LinkStatus> get statusChanges => _statusChanges.stream;

  LinkStatus get status => _status;
  bool get isConnected => _status.state == LinkState.connected;
  DeviceIdentity? get server => _server;
  int get framesSent => _framesSent;
  double get roundTripMillis => _smoothedRtt;

  /// Connects to [endpoint].
  ///
  /// If a token for that computer is already stored, the handshake completes
  /// silently. Otherwise a [PairingRequired] event is emitted and the caller
  /// should collect a code and call [submitPairingCode].
  ///
  /// [pairingCode] and [qrToken] let a caller skip that round trip when the
  /// code is already known, which is what makes QR pairing feel instant.
  Future<void> connect(
    ServerEndpoint endpoint, {
    String? pairingCode,
    String? qrToken,
    bool autoReconnect = true,
  }) async {
    await _teardown();

    _endpoint = endpoint;
    _shouldReconnect = autoReconnect;
    _reconnectAttempt = 0;
    _tokenPurgedThisAttempt = false;
    _ignoreStoredToken = false;
    _pendingCode = pairingCode;
    _pendingQrToken = qrToken;

    await _openSocket();
  }

  String? _pendingCode;
  String? _pendingQrToken;

  Future<void> _openSocket() async {
    final endpoint = _endpoint;
    if (endpoint == null) return;

    _setStatus(
      _status.copyWith(
        state: _reconnectAttempt > 0
            ? LinkState.reconnecting
            : LinkState.connecting,
        failure: LinkFailure.none,
        reconnectAttempt: _reconnectAttempt,
      ),
    );

    try {
      final socket = await WebSocket.connect(
        endpoint.uri.toString(),
      ).timeout(connectTimeout);

      _socket = socket;
      _subscription = socket.listen(
        _handleFrame,
        onError: (Object _) => _handleDrop(LinkFailure.unreachable),
        onDone: () => _handleDrop(_status.failure),
        cancelOnError: false,
      );

      _handshakeTimer = Timer(handshakeTimeout, () {
        if (_status.state != LinkState.connected) {
          _handleDrop(LinkFailure.timedOut);
        }
      });

      _sendControl(
        HelloMessage(
          device: deviceIdentity,
          protocolVersion: kProtocolVersion,
          capabilities: _capabilities,
          // Must reflect what will actually be sent, so the desktop shows the
          // right prompt instead of waiting for a proof that is not coming.
          hasStoredToken:
              !_ignoreStoredToken &&
              await _credentials.readToken(endpoint.serverId) != null,
        ),
      );
    } on TimeoutException {
      _handleDrop(LinkFailure.unreachable);
    } on SocketException {
      _handleDrop(LinkFailure.unreachable);
    } on WebSocketException {
      _handleDrop(LinkFailure.unreachable);
    } on HandshakeException {
      _handleDrop(LinkFailure.unreachable);
    }
  }

  void _handleFrame(dynamic frame) {
    try {
      if (frame is String) {
        // The control handler is async, so anything it throws surfaces as an
        // unhandled rejection rather than in the catch below. It carries its
        // own guard; this call must not pretend to cover it.
        unawaited(_handleControlGuarded(frame));
      } else if (frame is Uint8List) {
        _handleInput(frame);
      } else if (frame is List<int>) {
        _handleInput(Uint8List.fromList(frame));
      }
    } on SlateVersionException {
      _setStatus(_status.copyWith(failure: LinkFailure.versionMismatch));
      _shouldReconnect = false;
      _handleDrop(LinkFailure.versionMismatch);
    } on SlateProtocolException {
      // A single unreadable frame is not worth dropping the link over.
    }
  }

  void _handleInput(Uint8List frame) {
    final event = InputCodec.decode(frame);
    if (event == null) return;

    switch (event) {
      case PingEvent(:final sequence, :final originMicros):
        // Echo verbatim so the desktop can measure its own round trip.
        _sendFrame(InputCodec.encode(PongEvent(sequence, originMicros)));
      case PongEvent(:final sequence, :final originMicros):
        if (sequence != _outstandingPing) return;
        _outstandingPing = null;
        final rtt = (_clock.elapsedMicroseconds - originMicros) / 1000.0;
        _smoothedRtt = _smoothedRtt == 0 ? rtt : _smoothedRtt * 0.8 + rtt * 0.2;
        _setStatus(_status.copyWith(roundTripMillis: _smoothedRtt));
      default:
        break;
    }
  }

  /// Runs the control handler with the protection the binary path gets.
  Future<void> _handleControlGuarded(String frame) async {
    try {
      await _handleControl(frame);
    } on SlateVersionException {
      // The peer speaks a protocol this build cannot serve. Reconnecting would
      // fail identically every time, so stop and let the UI explain.
      _setStatus(_status.copyWith(failure: LinkFailure.versionMismatch));
      _shouldReconnect = false;
      _handleDrop(LinkFailure.versionMismatch);
    } on SlateProtocolException {
      // A single unreadable frame is not worth dropping the link over.
    }
  }

  Future<void> _handleControl(String frame) async {
    final message = ControlCodec.decode(frame);
    if (message == null) return;

    switch (message) {
      case AuthChallengeMessage():
        await _respondToChallenge(message);

      case PairResultMessage():
        await _handlePairResult(message);

      case SessionReadyMessage():
        _handleSessionReady(message);

      case SessionRejectedMessage(:final reason):
        await _handleRejection(reason);

      case SettingsSyncMessage(:final settings):
        _emit(SettingsReceived(settings));

      case DisconnectMessage(:final reason):
        final failure = LinkStatus.failureFor(reason);
        // A deliberate disconnect from the other end is not an outage, so it
        // must not trigger the reconnect loop.
        if (failure == LinkFailure.replaced ||
            failure == LinkFailure.notPaired ||
            failure == LinkFailure.serverStopped) {
          _shouldReconnect = false;
        }
        _handleDrop(failure);

      case HelloMessage() ||
          AuthResponseMessage() ||
          PairRequestMessage() ||
          StatsMessage() ||
          ErrorMessage():
        break;
    }
  }

  Future<void> _respondToChallenge(AuthChallengeMessage message) async {
    _server = message.server;

    // Trust the id the computer states over whatever discovery guessed; a
    // computer that changed address is still the same computer.
    final serverId = message.server.id.isNotEmpty
        ? message.server.id
        : (_endpoint?.serverId ?? '');
    _endpoint = ServerEndpoint(
      host: _endpoint?.host ?? '',
      port: _endpoint?.port ?? kDefaultServerPort,
      serverId: serverId,
      name: message.server.name,
    );

    _setStatus(_status.copyWith(computer: message.server));

    final code = _pendingCode;
    final qrToken = _pendingQrToken;
    if (code != null || qrToken != null) {
      // The user already supplied a code, or scanned one; go straight to it.
      _pendingCode = null;
      _pendingQrToken = null;
      _submitPairing(code ?? '', qrToken);
      return;
    }

    final token = _ignoreStoredToken
        ? null
        : await _credentials.readToken(serverId);
    if (token != null) {
      _sendControl(
        AuthResponseMessage(
          deviceId: deviceIdentity.id,
          proof: PairingCrypto.computeProof(token: token, nonce: message.nonce),
        ),
      );
      return;
    }

    // No token: hand control back to the UI to collect a code.
    //
    // Stop the handshake watchdog first. It exists to drop a peer that
    // connects and then says nothing, but from here the silence is a person
    // reading six digits off a screen and typing them — and eight seconds is
    // nowhere near long enough for that. The user can cancel the sheet, which
    // disconnects explicitly.
    _handshakeTimer?.cancel();
    _handshakeTimer = null;

    _setStatus(_status.copyWith(state: LinkState.pairing));
    _emit(
      PairingRequired(server: message.server, pairingOpen: message.pairingOpen),
    );
  }

  /// Sends a pairing code the user typed.
  void submitPairingCode(String code) {
    if (_socket == null || _awaitingPairResult) return;
    _submitPairing(code, null);
  }

  void _submitPairing(String code, String? qrToken) {
    _awaitingPairResult = true;
    _setStatus(_status.copyWith(state: LinkState.pairing));
    _sendControl(
      PairRequestMessage(
        deviceId: deviceIdentity.id,
        code: PairingCrypto.normalisePairingCode(code),
        qrToken: qrToken,
      ),
    );
  }

  Future<void> _handlePairResult(PairResultMessage message) async {
    _awaitingPairResult = false;

    if (message.accepted) {
      final token = message.token;
      final serverId = _server?.id ?? _endpoint?.serverId ?? '';
      if (token != null && serverId.isNotEmpty) {
        // Persist immediately so an app killed a second later still
        // reconnects without asking the user to pair again.
        await _credentials.writeToken(serverId, token);
      }
      final server = _server;
      if (server != null) _emit(PairingSucceeded(server));
      return;
    }

    _setStatus(
      _status.copyWith(
        failure: LinkStatus.failureFor(
          message.reason ?? RejectionReason.invalidCode,
        ),
        attemptsRemaining: message.attemptsRemaining,
      ),
    );
    _emit(
      PairingRefused(
        reason: message.reason ?? RejectionReason.invalidCode,
        attemptsRemaining: message.attemptsRemaining,
      ),
    );
  }

  void _handleSessionReady(SessionReadyMessage message) {
    _handshakeTimer?.cancel();
    _handshakeTimer = null;
    _server = message.server;
    _reconnectAttempt = 0;

    _setStatus(
      _status.copyWith(
        state: LinkState.connected,
        computer: message.server,
        failure: LinkFailure.none,
        reconnectAttempt: 0,
      ),
    );

    _emit(SettingsReceived(message.settings));
    _emit(LinkConnected(message.server));
    _startHeartbeat();
  }

  Future<void> _handleRejection(RejectionReason reason) async {
    final failure = LinkStatus.failureFor(reason);

    if (failure == LinkFailure.notPaired) {
      final serverId = _server?.id ?? _endpoint?.serverId ?? '';
      final hadToken =
          serverId.isNotEmpty && await _credentials.readToken(serverId) != null;
      _shouldReconnect = false;

      // The token is kept rather than deleted. Nothing has proved this peer is
      // the computer it claims to be, so a rogue listener on the same address
      // could otherwise permanently unpair the phone just by answering
      // "unknown device". Ignoring it for this attempt is enough to reach the
      // pairing prompt, and a real re-pair overwrites it.

      if (hadToken && !_tokenPurgedThisAttempt) {
        // The computer no longer knows this phone — the user revoked it from
        // the desktop. Discard the dead token and come straight back in as an
        // unpaired device, so they land on the pairing prompt rather than on
        // an unexplained failure they would have to reason about.
        _tokenPurgedThisAttempt = true;
        _ignoreStoredToken = true;
        _setStatus(
          _status.copyWith(
            state: LinkState.connecting,
            failure: LinkFailure.none,
          ),
        );
        await _teardown();
        await _openSocket();
        return;
      }
    }
    if (failure == LinkFailure.versionMismatch ||
        failure == LinkFailure.pairingClosed ||
        failure == LinkFailure.lockedOut) {
      _shouldReconnect = false;
    }

    _setStatus(_status.copyWith(failure: failure));
    _handleDrop(failure);
  }

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(kHeartbeatInterval, (_) {
      if (_status.state != LinkState.connected) return;

      _pingSequence = (_pingSequence + 1) & 0x7FFFFFFF;
      _outstandingPing = _pingSequence;
      _sendFrame(
        InputCodec.encode(PingEvent(_pingSequence, _clock.elapsedMicroseconds)),
      );
    });
  }

  /// Sends an input event. Synchronous, and cheap enough for a touch callback.
  ///
  /// Silently does nothing when not connected. That is deliberate: a gesture
  /// in progress when Wi-Fi drops should simply stop moving the cursor, not
  /// throw an exception into a pointer handler.
  void send(InputEvent event) {
    if (_status.state != LinkState.connected) return;
    _sendFrame(InputCodec.encode(event));
    _framesSent++;
  }

  /// Pushes locally changed settings to the computer.
  void sendSettings(TrackpadSettings settings) {
    if (_status.state != LinkState.connected) return;
    _sendControl(SettingsSyncMessage(settings));
  }

  /// Reports link quality for the desktop diagnostics page.
  void sendStats({required int sent, required int dropped}) {
    if (_status.state != LinkState.connected) return;
    _sendControl(
      StatsMessage(
        roundTripMillis: _smoothedRtt,
        packetsSent: sent,
        packetsDropped: dropped,
      ),
    );
  }

  void _sendControl(ControlMessage message) =>
      _sendFrame(ControlCodec.encode(message));

  void _sendFrame(Object frame) {
    final socket = _socket;
    if (socket == null) return;
    try {
      socket.add(frame);
    } on StateError {
      // The socket closed between the null check and the write.
      _handleDrop(LinkFailure.unreachable);
    }
  }

  void _handleDrop(LinkFailure failure) {
    if (_status.state == LinkState.disconnected && _socket == null) return;

    _handshakeTimer?.cancel();
    _heartbeatTimer?.cancel();
    _handshakeTimer = null;
    _heartbeatTimer = null;
    _outstandingPing = null;
    _awaitingPairResult = false;

    unawaited(_subscription?.cancel());
    _subscription = null;
    unawaited(_socket?.close().catchError((Object _) => null));
    _socket = null;

    _emit(LinkClosed(failure));

    if (_shouldReconnect && _endpoint != null) {
      _scheduleReconnect(failure);
    } else {
      _setStatus(
        _status.copyWith(state: LinkState.disconnected, failure: failure),
      );
    }
  }

  void _scheduleReconnect(LinkFailure failure) {
    _reconnectTimer?.cancel();

    final index = _reconnectAttempt.clamp(0, backoffSchedule.length - 1);
    final base = backoffSchedule[index];
    // Jitter so several phones reconnecting after the same router reboot do
    // not all retry on the same tick.
    final jitter = _random.nextInt(250);
    _reconnectAttempt++;

    _setStatus(
      _status.copyWith(
        state: LinkState.reconnecting,
        failure: failure,
        reconnectAttempt: _reconnectAttempt,
      ),
    );

    _reconnectTimer = Timer(
      Duration(milliseconds: base.inMilliseconds + jitter),
      () {
        if (!_shouldReconnect) return;
        unawaited(_openSocket());
      },
    );
  }

  /// Retries now, cancelling any pending backoff. For a "Try again" button.
  ///
  /// Tears down first. `_openSocket` overwrites `_socket` and `_subscription`
  /// unconditionally, so retrying while a socket is still open would orphan it
  /// with its subscription live — and that orphan's next frame would run
  /// `_handleDrop` against the *new* socket, closing the healthy one.
  Future<void> retryNow() async {
    _reconnectTimer?.cancel();
    _reconnectAttempt = 0;
    _shouldReconnect = true;
    await _teardown();
    await _openSocket();
  }

  /// Closes the link on purpose. No reconnect follows.
  Future<void> disconnect() async {
    _shouldReconnect = false;
    if (_socket != null && _status.state == LinkState.connected) {
      _sendControl(const DisconnectMessage());
    }
    await _teardown();
    _setStatus(const LinkStatus(state: LinkState.disconnected));
  }

  Future<void> _teardown() async {
    _reconnectTimer?.cancel();
    _handshakeTimer?.cancel();
    _heartbeatTimer?.cancel();
    _reconnectTimer = null;
    _handshakeTimer = null;
    _heartbeatTimer = null;

    await _subscription?.cancel();
    _subscription = null;

    final socket = _socket;
    _socket = null;
    if (socket != null) {
      try {
        await socket.close(WebSocketStatus.normalClosure);
      } on Exception {
        // Already gone.
      }
    }
  }

  void _setStatus(LinkStatus status) {
    _status = status;
    if (!_statusChanges.isClosed) _statusChanges.add(status);
  }

  void _emit(LinkEvent event) {
    if (!_events.isClosed) _events.add(event);
  }

  Future<void> dispose() async {
    _shouldReconnect = false;
    await _teardown();
    await _events.close();
    await _statusChanges.close();
  }
}
