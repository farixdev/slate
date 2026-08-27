/// Shared wire protocol for slate.
///
/// This package is the single source of truth for how the phone and the
/// Windows companion talk to each other. It is pure Dart with no Flutter
/// dependency, so both apps and the test harness compile against exactly the
/// same definitions and a change to the wire format cannot silently diverge
/// between the two.
///
/// The link carries two kinds of traffic:
///
///  * **Binary frames** for input. Cursor motion, scroll, buttons, keys and
///    the latency probe. Hand-packed, five to thirteen bytes, no parsing.
///  * **Text frames** for control. Handshake, pairing, settings sync and
///    diagnostics. JSON, because these are rare and benefit from being
///    readable.
///
/// WebSocket already distinguishes the two frame types, so no discriminator is
/// needed at the transport layer: a binary frame goes to [InputCodec], a text
/// frame to [ControlCodec].
library;

export 'src/binary/byte_buffers.dart';
export 'src/binary/fixed_point.dart';
export 'src/codec/control_codec.dart';
export 'src/codec/input_codec.dart';
export 'src/discovery/discovery_messages.dart';
export 'src/errors.dart';
export 'src/json_read.dart';
export 'src/messages/control_messages.dart';
export 'src/messages/input_events.dart';
export 'src/model/device.dart';
export 'src/model/system_action.dart';
export 'src/model/trackpad_settings.dart';
export 'src/model/virtual_keys.dart';
export 'src/protocol_version.dart';
export 'src/security/pairing_crypto.dart';
export 'src/security/pairing_uri.dart';
