import 'package:meta/meta.dart';

import '../json_read.dart';
import '../model/device.dart';
import '../model/trackpad_settings.dart';

/// Discriminator for a control (JSON text) frame.
///
/// Control traffic is deliberately kept off the binary path: it is rare,
/// it benefits from being readable in a packet capture, and it needs to carry
/// arbitrary shapes. The hot path stays binary; everything else is JSON.
enum ControlType {
  hello('hello'),
  authChallenge('auth_challenge'),
  authResponse('auth_response'),
  pairRequest('pair_request'),
  pairResult('pair_result'),
  sessionReady('session_ready'),
  sessionRejected('session_rejected'),
  settingsSync('settings_sync'),
  stats('stats'),
  disconnect('disconnect'),
  error('error');

  const ControlType(this.wireName);

  final String wireName;

  static ControlType? fromWire(String? value) {
    for (final type in ControlType.values) {
      if (type.wireName == value) return type;
    }
    return null;
  }
}

/// Why a session was refused or torn down.
///
/// Every value maps to a specific, human-readable explanation in the UI. The
/// enum exists precisely so that no raw exception text is ever shown to a
/// user.
enum RejectionReason {
  invalidCode('invalid_code'),
  unknownDevice('unknown_device'),
  badProof('bad_proof'),
  tooManyAttempts('too_many_attempts'),
  pairingNotOpen('pairing_not_open'),
  protocolMismatch('protocol_mismatch'),
  revoked('revoked'),
  replaced('replaced'),
  serverShuttingDown('server_shutting_down'),
  timeout('timeout'),
  malformed('malformed'),
  unknown('unknown');

  const RejectionReason(this.wireName);

  final String wireName;

  static RejectionReason fromWire(String? value) {
    for (final reason in RejectionReason.values) {
      if (reason.wireName == value) return reason;
    }
    return RejectionReason.unknown;
  }
}

/// Optional feature a peer advertises at handshake time.
///
/// Capability strings, rather than version comparisons, are what let features
/// ship independently on each side.
abstract final class Capabilities {
  static const String scroll = 'scroll';
  static const String horizontalScroll = 'hscroll';
  static const String keyboard = 'keyboard';
  static const String gestures = 'gestures';
  static const String mediaKeys = 'media';
  static const String textInput = 'text';

  static const Set<String> desktopDefaults = {
    scroll,
    horizontalScroll,
    keyboard,
    gestures,
    mediaKeys,
    textInput,
  };
}

/// A JSON control frame.
@immutable
sealed class ControlMessage {
  const ControlMessage();

  ControlType get type;

  /// Body of the frame, excluding the envelope fields the codec adds.
  Map<String, Object?> toPayload();
}

/// First frame a phone sends. Announces who it is and what it can do.
@immutable
final class HelloMessage extends ControlMessage {
  const HelloMessage({
    required this.device,
    required this.protocolVersion,
    this.capabilities = const {},
    this.hasStoredToken = false,
  });

  final DeviceIdentity device;
  final int protocolVersion;
  final Set<String> capabilities;

  /// Tells the desktop whether to expect a token proof or a pairing code, so
  /// the UI can show the right prompt without a wasted round trip.
  final bool hasStoredToken;

  @override
  ControlType get type => ControlType.hello;

  @override
  Map<String, Object?> toPayload() => {
    'device': device.toJson(),
    'protocolVersion': protocolVersion,
    'capabilities': capabilities.toList(growable: false),
    'hasToken': hasStoredToken,
  };

  static HelloMessage fromPayload(Map<String, Object?> json) {
    return HelloMessage(
      device: DeviceIdentity.fromJson(readMap(json['device'])),
      protocolVersion: readInt(json['protocolVersion']),
      capabilities: readStringSet(json['capabilities']),
      hasStoredToken: readBool(json['hasToken']),
    );
  }
}

/// Desktop's reply to [HelloMessage]: a fresh nonce plus who it is.
///
/// The nonce is single-use. A phone proves it holds the pairing token by
/// returning an HMAC over this nonce, which means the token itself is never
/// transmitted after the initial pairing, and a captured proof cannot be
/// replayed against a later session.
@immutable
final class AuthChallengeMessage extends ControlMessage {
  const AuthChallengeMessage({
    required this.nonce,
    required this.server,
    required this.protocolVersion,
    required this.pairingOpen,
    this.capabilities = const {},
  });

  /// Base64 random challenge.
  final String nonce;

  final DeviceIdentity server;
  final int protocolVersion;

  /// Whether the desktop is currently showing a pairing code and will accept
  /// a [PairRequestMessage].
  final bool pairingOpen;

  final Set<String> capabilities;

  @override
  ControlType get type => ControlType.authChallenge;

  @override
  Map<String, Object?> toPayload() => {
    'nonce': nonce,
    'server': server.toJson(),
    'protocolVersion': protocolVersion,
    'pairingOpen': pairingOpen,
    'capabilities': capabilities.toList(growable: false),
  };

  static AuthChallengeMessage fromPayload(Map<String, Object?> json) {
    return AuthChallengeMessage(
      nonce: readString(json['nonce']),
      server: DeviceIdentity.fromJson(readMap(json['server'])),
      protocolVersion: readInt(json['protocolVersion']),
      pairingOpen: readBool(json['pairingOpen']),
      capabilities: readStringSet(json['capabilities']),
    );
  }
}

/// Phone proves possession of its stored pairing token.
@immutable
final class AuthResponseMessage extends ControlMessage {
  const AuthResponseMessage({required this.deviceId, required this.proof});

  final String deviceId;

  /// Base64 `HMAC-SHA256(token, nonce)`.
  final String proof;

  @override
  ControlType get type => ControlType.authResponse;

  @override
  Map<String, Object?> toPayload() => {'deviceId': deviceId, 'proof': proof};

  static AuthResponseMessage fromPayload(Map<String, Object?> json) {
    return AuthResponseMessage(
      deviceId: readString(json['deviceId']),
      proof: readString(json['proof']),
    );
  }
}

/// Phone asks to pair, presenting the code shown on the computer screen.
@immutable
final class PairRequestMessage extends ControlMessage {
  const PairRequestMessage({
    required this.deviceId,
    required this.code,
    this.qrToken,
  });

  final String deviceId;

  /// The six digits the user read off the desktop, digits only.
  final String code;

  /// Single-use token lifted from a scanned QR code, which stands in for the
  /// typed digits.
  final String? qrToken;

  @override
  ControlType get type => ControlType.pairRequest;

  @override
  Map<String, Object?> toPayload() => {
    'deviceId': deviceId,
    'code': code,
    if (qrToken != null) 'qrToken': qrToken,
  };

  static PairRequestMessage fromPayload(Map<String, Object?> json) {
    return PairRequestMessage(
      deviceId: readString(json['deviceId']),
      code: readString(json['code']),
      qrToken: readStringOrNull(json['qrToken']),
    );
  }
}

/// Outcome of a pairing attempt.
@immutable
final class PairResultMessage extends ControlMessage {
  const PairResultMessage({
    required this.accepted,
    this.token,
    this.reason,
    this.attemptsRemaining = 0,
  });

  final bool accepted;

  /// Base64 long-lived token, present only when [accepted].
  final String? token;

  final RejectionReason? reason;
  final int attemptsRemaining;

  @override
  ControlType get type => ControlType.pairResult;

  @override
  Map<String, Object?> toPayload() => {
    'accepted': accepted,
    if (token != null) 'token': token,
    if (reason != null) 'reason': reason!.wireName,
    'attemptsRemaining': attemptsRemaining,
  };

  static PairResultMessage fromPayload(Map<String, Object?> json) {
    return PairResultMessage(
      accepted: readBool(json['accepted']),
      token: readStringOrNull(json['token']),
      reason: json['reason'] == null
          ? null
          : RejectionReason.fromWire(readStringOrNull(json['reason'])),
      attemptsRemaining: readInt(json['attemptsRemaining']),
    );
  }
}

/// Authentication succeeded; input may now flow.
@immutable
final class SessionReadyMessage extends ControlMessage {
  const SessionReadyMessage({
    required this.sessionId,
    required this.server,
    required this.settings,
    this.capabilities = const {},
    this.screenWidth = 0,
    this.screenHeight = 0,
  });

  final String sessionId;
  final DeviceIdentity server;

  /// Desktop's current settings, so the phone can adopt them on reconnect
  /// instead of overwriting them.
  final TrackpadSettings settings;

  final Set<String> capabilities;
  final int screenWidth;
  final int screenHeight;

  @override
  ControlType get type => ControlType.sessionReady;

  @override
  Map<String, Object?> toPayload() => {
    'sessionId': sessionId,
    'server': server.toJson(),
    'settings': settings.toJson(),
    'capabilities': capabilities.toList(growable: false),
    'screen': {'w': screenWidth, 'h': screenHeight},
  };

  static SessionReadyMessage fromPayload(Map<String, Object?> json) {
    final screen = readMap(json['screen']);
    return SessionReadyMessage(
      sessionId: readString(json['sessionId']),
      server: DeviceIdentity.fromJson(readMap(json['server'])),
      settings: TrackpadSettings.fromJson(readMap(json['settings'])),
      capabilities: readStringSet(json['capabilities']),
      screenWidth: readInt(screen['w']),
      screenHeight: readInt(screen['h']),
    );
  }
}

/// Authentication failed; the socket is about to close.
@immutable
final class SessionRejectedMessage extends ControlMessage {
  const SessionRejectedMessage({required this.reason, this.detail = ''});

  final RejectionReason reason;

  /// Extra context for diagnostics. Never surfaced verbatim in the UI.
  final String detail;

  @override
  ControlType get type => ControlType.sessionRejected;

  @override
  Map<String, Object?> toPayload() => {
    'reason': reason.wireName,
    if (detail.isNotEmpty) 'detail': detail,
  };

  static SessionRejectedMessage fromPayload(Map<String, Object?> json) {
    return SessionRejectedMessage(
      reason: RejectionReason.fromWire(readStringOrNull(json['reason'])),
      detail: readString(json['detail']),
    );
  }
}

/// Settings changed on one side and should be adopted by the other.
@immutable
final class SettingsSyncMessage extends ControlMessage {
  const SettingsSyncMessage(this.settings);

  final TrackpadSettings settings;

  @override
  ControlType get type => ControlType.settingsSync;

  @override
  Map<String, Object?> toPayload() => {'settings': settings.toJson()};

  static SettingsSyncMessage fromPayload(Map<String, Object?> json) {
    return SettingsSyncMessage(
      TrackpadSettings.fromJson(readMap(json['settings'])),
    );
  }
}

/// Periodic link quality report from the phone, shown on the desktop
/// diagnostics page.
@immutable
final class StatsMessage extends ControlMessage {
  const StatsMessage({
    this.roundTripMillis = 0,
    this.packetsSent = 0,
    this.packetsDropped = 0,
  });

  final double roundTripMillis;
  final int packetsSent;
  final int packetsDropped;

  @override
  ControlType get type => ControlType.stats;

  @override
  Map<String, Object?> toPayload() => {
    'rtt': roundTripMillis,
    'sent': packetsSent,
    'dropped': packetsDropped,
  };

  static StatsMessage fromPayload(Map<String, Object?> json) {
    return StatsMessage(
      roundTripMillis: readDouble(json['rtt']),
      packetsSent: readInt(json['sent']),
      packetsDropped: readInt(json['dropped']),
    );
  }
}

/// Either peer is closing the session on purpose.
///
/// Sending this before closing the socket is what makes the difference between
/// "Disconnected" and a spurious "Reconnecting..." on the other end.
@immutable
final class DisconnectMessage extends ControlMessage {
  const DisconnectMessage({this.reason = RejectionReason.unknown});

  final RejectionReason reason;

  @override
  ControlType get type => ControlType.disconnect;

  @override
  Map<String, Object?> toPayload() => {'reason': reason.wireName};

  static DisconnectMessage fromPayload(Map<String, Object?> json) {
    return DisconnectMessage(
      reason: RejectionReason.fromWire(readStringOrNull(json['reason'])),
    );
  }
}

/// Non-fatal protocol complaint, e.g. a frame that could not be decoded.
@immutable
final class ErrorMessage extends ControlMessage {
  const ErrorMessage({required this.code, this.detail = ''});

  final String code;
  final String detail;

  @override
  ControlType get type => ControlType.error;

  @override
  Map<String, Object?> toPayload() => {
    'code': code,
    if (detail.isNotEmpty) 'detail': detail,
  };

  static ErrorMessage fromPayload(Map<String, Object?> json) {
    return ErrorMessage(
      code: readString(json['code'], 'unknown'),
      detail: readString(json['detail']),
    );
  }
}
