import 'dart:convert';

import '../errors.dart';
import '../json_read.dart';
import '../messages/control_messages.dart';
import '../protocol_version.dart';

/// JSON codec for control frames.
///
/// Every frame carries the same envelope:
///
/// ```json
/// { "v": 1, "t": "hello", "ts": 1720000000000, "d": { ... } }
/// ```
///
/// `v` is the protocol version, `t` the message type, `ts` a millisecond
/// timestamp for log correlation, and `d` the message-specific body. Keeping
/// the body nested means a new envelope field can never collide with a
/// message field.
abstract final class ControlCodec {
  static const String _versionKey = 'v';
  static const String _typeKey = 't';
  static const String _timestampKey = 'ts';
  static const String _dataKey = 'd';

  /// Encodes [message] as a WebSocket text frame.
  static String encode(ControlMessage message, {int? timestampMillis}) {
    return jsonEncode({
      _versionKey: kProtocolVersion,
      _typeKey: message.type.wireName,
      _timestampKey: timestampMillis ?? DateTime.now().millisecondsSinceEpoch,
      _dataKey: message.toPayload(),
    });
  }

  /// Decodes a WebSocket text frame.
  ///
  /// Returns `null` when the frame is well-formed but of a type this build
  /// does not know, which lets a newer peer send messages an older one can
  /// safely skip.
  ///
  /// Throws [SlateDecodeException] when the frame is not valid JSON or is
  /// missing its envelope, and [SlateVersionException] when the peer speaks a
  /// protocol this build cannot serve.
  static ControlMessage? decode(String frame) {
    final Object? raw;
    try {
      raw = jsonDecode(frame);
    } on FormatException catch (error) {
      throw SlateDecodeException(
        'Control frame is not valid JSON: ${error.message}',
      );
    }

    if (raw is! Map) {
      throw const SlateDecodeException('Control frame is not a JSON object.');
    }

    final envelope = raw.cast<String, Object?>();
    final version = envelope[_versionKey];
    if (version is! int) {
      throw const SlateDecodeException(
        'Control frame is missing its protocol version.',
      );
    }
    if (!isProtocolCompatible(version)) {
      throw SlateVersionException(
        'Peer speaks protocol v$version; this build supports '
        'v$kMinSupportedProtocolVersion to v$kProtocolVersion.',
        peerVersion: version,
      );
    }

    final type = ControlType.fromWire(readStringOrNull(envelope[_typeKey]));
    if (type == null) return null;

    final payload = readMap(envelope[_dataKey]);

    return switch (type) {
      ControlType.hello => HelloMessage.fromPayload(payload),
      ControlType.authChallenge => AuthChallengeMessage.fromPayload(payload),
      ControlType.authResponse => AuthResponseMessage.fromPayload(payload),
      ControlType.pairRequest => PairRequestMessage.fromPayload(payload),
      ControlType.pairResult => PairResultMessage.fromPayload(payload),
      ControlType.sessionReady => SessionReadyMessage.fromPayload(payload),
      ControlType.sessionRejected => SessionRejectedMessage.fromPayload(
        payload,
      ),
      ControlType.settingsSync => SettingsSyncMessage.fromPayload(payload),
      ControlType.stats => StatsMessage.fromPayload(payload),
      ControlType.disconnect => DisconnectMessage.fromPayload(payload),
      ControlType.error => ErrorMessage.fromPayload(payload),
    };
  }

  /// Reads the protocol version without fully decoding the frame.
  ///
  /// Used during the handshake so a version mismatch can be reported with a
  /// clear message rather than as a decode failure.
  static int? peekVersion(String frame) {
    try {
      final raw = jsonDecode(frame);
      if (raw is Map && raw[_versionKey] is int) return raw[_versionKey] as int;
    } on FormatException {
      return null;
    }
    return null;
  }
}
