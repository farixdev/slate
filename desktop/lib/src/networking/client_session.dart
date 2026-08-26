import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:slate_protocol/slate_protocol.dart';

import '../pairing/pairing_service.dart';

/// Where a connection is in the handshake.
///
/// The phase is what enforces the security boundary: binary input frames are
/// only ever dispatched in [active], so a socket that has not proved itself
/// cannot move the mouse no matter what it sends.
enum SessionPhase {
  /// Connected, waiting for the client to say hello.
  greeting,

  /// Challenge sent, waiting for a proof or a pairing attempt.
  challenged,

  /// Authenticated. Input flows.
  active,

  /// Finished. No further traffic is processed.
  closed,
}

/// Live counters for one connection.
class SessionMetrics {
  int framesReceived = 0;
  int inputEventsApplied = 0;

  /// Frames that could not be decoded. Over TCP nothing is lost in transit, so
  /// a non-zero count here means a peer bug or something hostile, not a flaky
  /// network — which is exactly why it is reported separately.
  int malformedFrames = 0;

  /// Heartbeats sent with no reply before the next one went out.
  int missedHeartbeats = 0;

  /// Most recent round-trip time in milliseconds.
  double lastRttMillis = 0;

  /// Smoothed round-trip time. A single sample bounces around too much to put
  /// in front of a user, so the dashboard shows this instead.
  double smoothedRttMillis = 0;

  DateTime connectedAt = DateTime.now();

  Duration get uptime => DateTime.now().difference(connectedAt);

  void recordRtt(double millis) {
    lastRttMillis = millis;
    smoothedRttMillis = smoothedRttMillis == 0
        ? millis
        : smoothedRttMillis * 0.8 + millis * 0.2;
  }
}

/// One phone's connection: handshake, authentication, then input.
///
/// The session owns nothing global. It receives the services it needs and
/// reports outwards through callbacks, so it can be exercised in a test
/// against a plain socket pair with no Windows involvement at all.
class ClientSession {
  ClientSession({
    required WebSocket socket,
    required this.remoteAddress,
    required PairingService pairing,
    required DeviceIdentity serverIdentity,
    required TrackpadSettings Function() readSettings,
    required Set<String> capabilities,
    required ({int width, int height}) Function() readScreenSize,
    required void Function(InputEvent event) onInput,
    required void Function(ClientSession session) onAuthenticated,
    required void Function(ClientSession session, RejectionReason? reason)
    onClosed,
    required void Function(TrackpadSettings settings) onSettingsReceived,
  }) : _socket = socket,
       _pairing = pairing,
       _serverIdentity = serverIdentity,
       _readSettings = readSettings,
       _capabilities = capabilities,
       _readScreenSize = readScreenSize,
       _onInput = onInput,
       _onAuthenticated = onAuthenticated,
       _onClosed = onClosed,
       _onSettingsReceived = onSettingsReceived;

  /// How long a client has to complete the handshake before being dropped.
  ///
  /// Short, because a socket that connects and then says nothing is a port
  /// scanner far more often than it is a phone.
  static const Duration handshakeTimeout = Duration(seconds: 10);

  /// How long a client may sit unauthenticated once it has been offered a
  /// pairing challenge and pairing is open.
  ///
  /// The silence in that window is a person reading six digits off this screen
  /// and typing them into a phone. Ten seconds would drop the connection while
  /// they were still on the third digit, which would make manual pairing
  /// impossible; two minutes is generous for a human and still bounded.
  static const Duration pairingTimeout = Duration(minutes: 2);

  /// Malformed frames tolerated before the connection is treated as hostile.
  static const int malformedFrameLimit = 32;

  final WebSocket _socket;
  final String remoteAddress;
  final PairingService _pairing;
  final DeviceIdentity _serverIdentity;
  final TrackpadSettings Function() _readSettings;
  final Set<String> _capabilities;
  final ({int width, int height}) Function() _readScreenSize;
  final void Function(InputEvent) _onInput;
  final void Function(ClientSession) _onAuthenticated;
  final void Function(ClientSession, RejectionReason?) _onClosed;
  final void Function(TrackpadSettings) _onSettingsReceived;

  final SessionMetrics metrics = SessionMetrics();

  /// Monotonic clock for latency. Deliberately not wall time, which can jump
  /// backwards when the machine syncs its clock and would produce negative
  /// round trips.
  final Stopwatch _clock = Stopwatch()..start();

  SessionPhase _phase = SessionPhase.greeting;
  DeviceIdentity? _device;
  String _nonce = '';
  String _sessionId = '';

  StreamSubscription<dynamic>? _subscription;
  Timer? _handshakeTimer;
  Timer? _heartbeatTimer;

  int _pingSequence = 0;
  int? _outstandingPing;
  DateTime _lastTraffic = DateTime.now();

  SessionPhase get phase => _phase;
  bool get isActive => _phase == SessionPhase.active;
  DeviceIdentity? get device => _device;
  String get sessionId => _sessionId;

  /// Begins listening. Returns immediately; the handshake runs on the socket.
  void start() {
    _subscription = _socket.listen(
      _onFrame,
      onError: (Object _) => _close(null),
      onDone: () => _close(null),
      cancelOnError: false,
    );

    // A socket that connects and then says nothing must not hold a slot open
    // forever; port scanners do exactly this.
    _handshakeTimer = Timer(handshakeTimeout, () {
      if (_phase != SessionPhase.active) {
        _reject(RejectionReason.timeout, 'Handshake not completed in time.');
      }
    });
  }

  void _onFrame(dynamic frame) {
    _lastTraffic = DateTime.now();
    metrics.framesReceived++;

    try {
      if (frame is String) {
        _handleControlFrame(frame);
      } else if (frame is Uint8List) {
        _handleInputFrame(frame);
      } else if (frame is List<int>) {
        _handleInputFrame(Uint8List.fromList(frame));
      } else {
        metrics.malformedFrames++;
      }
    } on SlateVersionException catch (error) {
      _reject(
        RejectionReason.protocolMismatch,
        'Peer speaks protocol v${error.peerVersion}.',
      );
    } on SlateProtocolException {
      // One bad frame is not worth dropping a working session over; a stream
      // of them is, because it means the peer is broken or probing.
      metrics.malformedFrames++;
      if (metrics.malformedFrames > malformedFrameLimit) {
        _reject(RejectionReason.malformed, 'Too many malformed frames.');
      }
    }
  }

  void _handleInputFrame(Uint8List frame) {
    // The security boundary. Nothing moves the cursor before authentication.
    if (_phase != SessionPhase.active) {
      metrics.malformedFrames++;
      return;
    }

    final event = InputCodec.decode(frame);
    if (event == null) return; // Unknown opcode from a newer client.

    // Latency probes are answered here rather than being handed to the input
    // layer, so a heartbeat never travels through the Windows input queue.
    switch (event) {
      case PingEvent(:final sequence, :final originMicros):
        _send(InputCodec.encode(PongEvent(sequence, originMicros)));
        return;
      case PongEvent(:final sequence, :final originMicros):
        if (sequence == _outstandingPing) {
          _outstandingPing = null;
          metrics.recordRtt(
            (_clock.elapsedMicroseconds - originMicros) / 1000.0,
          );
        }
        return;
      default:
        metrics.inputEventsApplied++;
        _onInput(event);
    }
  }

  void _handleControlFrame(String frame) {
    final message = ControlCodec.decode(frame);
    if (message == null) return; // Unknown type from a newer client.

    switch (message) {
      case HelloMessage():
        _handleHello(message);
      case AuthResponseMessage():
        _handleAuthResponse(message);
      case PairRequestMessage():
        unawaited(_handlePairRequest(message));
      case SettingsSyncMessage(:final settings):
        if (_phase == SessionPhase.active) _onSettingsReceived(settings);
      case StatsMessage():
        break;
      case DisconnectMessage():
        _close(null);
      case AuthChallengeMessage() ||
          PairResultMessage() ||
          SessionReadyMessage() ||
          SessionRejectedMessage() ||
          ErrorMessage():
        // Server-to-client messages; a client sending one is confused but
        // harmless, so it is ignored rather than treated as an attack.
        break;
    }
  }

  void _handleHello(HelloMessage message) {
    if (_phase != SessionPhase.greeting) return;

    if (!isProtocolCompatible(message.protocolVersion)) {
      _reject(
        RejectionReason.protocolMismatch,
        'Client protocol v${message.protocolVersion} is not supported.',
      );
      return;
    }
    if (message.device.id.isEmpty) {
      _reject(RejectionReason.malformed, 'Client sent no device id.');
      return;
    }

    _device = message.device;
    _nonce = PairingCrypto.generateNonce();
    _phase = SessionPhase.challenged;

    // A phone that already holds a token answers within a round trip, so the
    // short deadline still applies to it. Only a client that has to wait for a
    // human gets the longer one.
    if (_pairing.isOpen && !_pairing.store.isPaired(message.device.id)) {
      _handshakeTimer?.cancel();
      _handshakeTimer = Timer(pairingTimeout, () {
        if (_phase != SessionPhase.active) {
          _reject(
            RejectionReason.timeout,
            'Pairing was not completed in time.',
          );
        }
      });
    }

    _sendControl(
      AuthChallengeMessage(
        nonce: _nonce,
        server: _serverIdentity,
        protocolVersion: kProtocolVersion,
        pairingOpen: _pairing.isOpen,
        capabilities: _capabilities,
      ),
    );
  }

  void _handleAuthResponse(AuthResponseMessage message) {
    if (_phase != SessionPhase.challenged) return;

    final device = _device;
    if (device == null || message.deviceId != device.id) {
      _reject(RejectionReason.unknownDevice, 'Device id mismatch.');
      return;
    }

    if (!_pairing.store.isPaired(device.id)) {
      // Reported distinctly from a bad proof so the phone can offer to pair
      // instead of telling the user their perfectly good token is wrong.
      _reject(RejectionReason.unknownDevice, 'Device is not paired.');
      return;
    }

    final ok = _pairing.verifySession(
      deviceId: device.id,
      nonce: _nonce,
      proof: message.proof,
    );
    if (!ok) {
      _reject(RejectionReason.badProof, 'Authentication proof did not match.');
      return;
    }

    _activate();
  }

  Future<void> _handlePairRequest(PairRequestMessage message) async {
    if (_phase != SessionPhase.challenged) return;

    final device = _device;
    if (device == null || message.deviceId != device.id) {
      _reject(RejectionReason.unknownDevice, 'Device id mismatch.');
      return;
    }

    final result = await _pairing.attemptPairing(
      identity: device,
      code: message.code,
      qrToken: message.qrToken,
    );

    if (_phase == SessionPhase.closed) return;

    switch (result.outcome) {
      case PairingOutcome.accepted:
        _sendControl(PairResultMessage(accepted: true, token: result.token));
        _activate();

      case PairingOutcome.wrongCode:
        // The socket stays open so the user can simply try again, rather than
        // being bounced back to the discovery screen after one typo.
        _sendControl(
          PairResultMessage(
            accepted: false,
            reason: RejectionReason.invalidCode,
            attemptsRemaining: _pairing.state.attemptsRemaining,
          ),
        );

      case PairingOutcome.lockedOut:
        _sendControl(
          const PairResultMessage(
            accepted: false,
            reason: RejectionReason.tooManyAttempts,
          ),
        );
        _reject(RejectionReason.tooManyAttempts, 'Pairing attempts exhausted.');

      case PairingOutcome.notOpen:
        _sendControl(
          const PairResultMessage(
            accepted: false,
            reason: RejectionReason.pairingNotOpen,
          ),
        );
        _reject(RejectionReason.pairingNotOpen, 'Pairing is not open.');
    }
  }

  void _activate() {
    _phase = SessionPhase.active;
    _sessionId = PairingCrypto.generateDeviceId();
    _handshakeTimer?.cancel();
    _handshakeTimer = null;
    metrics.connectedAt = DateTime.now();

    final device = _device;
    if (device != null) unawaited(_pairing.markSeen(device.id));

    final screen = _readScreenSize();
    _sendControl(
      SessionReadyMessage(
        sessionId: _sessionId,
        server: _serverIdentity,
        settings: _readSettings(),
        capabilities: _capabilities,
        screenWidth: screen.width,
        screenHeight: screen.height,
      ),
    );

    _startHeartbeat();
    _onAuthenticated(this);
  }

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(kHeartbeatInterval, (_) {
      if (_phase != SessionPhase.active) return;

      // A socket can stay open long after the phone is unreachable — Wi-Fi
      // dropping does not produce a FIN. The watchdog is what turns that into
      // a prompt "Disconnected" instead of a cursor that quietly stops moving.
      if (DateTime.now().difference(_lastTraffic) > kSessionTimeout) {
        _reject(RejectionReason.timeout, 'No traffic within the timeout.');
        return;
      }

      if (_outstandingPing != null) metrics.missedHeartbeats++;

      _pingSequence = (_pingSequence + 1) & 0x7FFFFFFF;
      _outstandingPing = _pingSequence;
      _send(
        InputCodec.encode(PingEvent(_pingSequence, _clock.elapsedMicroseconds)),
      );
    });
  }

  /// Pushes updated settings to the phone.
  void sendSettings(TrackpadSettings settings) {
    if (_phase != SessionPhase.active) return;
    _sendControl(SettingsSyncMessage(settings));
  }

  void _sendControl(ControlMessage message) {
    _send(ControlCodec.encode(message));
  }

  void _send(Object frame) {
    if (_phase == SessionPhase.closed) return;
    try {
      _socket.add(frame);
    } on StateError {
      // Socket closed underneath us between the check and the write.
      _close(null);
    }
  }

  void _reject(RejectionReason reason, String detail) {
    if (_phase == SessionPhase.closed) return;
    _sendControl(SessionRejectedMessage(reason: reason, detail: detail));
    _close(reason);
  }

  /// Closes the session on purpose, telling the phone why.
  Future<void> disconnect(RejectionReason reason) async {
    if (_phase == SessionPhase.closed) return;
    _sendControl(DisconnectMessage(reason: reason));
    await _close(reason);
  }

  Future<void> _close(RejectionReason? reason) async {
    if (_phase == SessionPhase.closed) return;
    _phase = SessionPhase.closed;

    _handshakeTimer?.cancel();
    _heartbeatTimer?.cancel();
    _handshakeTimer = null;
    _heartbeatTimer = null;

    unawaited(_subscription?.cancel());
    _subscription = null;

    try {
      await _socket.close(WebSocketStatus.normalClosure);
    } on Exception {
      // Already gone; nothing useful to do.
    }

    _onClosed(this, reason);
  }
}
