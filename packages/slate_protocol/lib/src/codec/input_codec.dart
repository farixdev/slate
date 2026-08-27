import 'dart:convert';
import 'dart:typed_data';

import '../binary/byte_buffers.dart';
import '../binary/fixed_point.dart';
import '../errors.dart';
import '../messages/input_events.dart';
import '../model/system_action.dart';

/// Binary codec for the input hot path.
///
/// Input frames are encoded by hand rather than as JSON. A cursor move is five
/// bytes here versus roughly ninety as JSON, and more importantly it costs no
/// string allocation and no parse on either side. At 120Hz that difference is
/// the difference between a trackpad that feels attached to the cursor and one
/// that feels like it is negotiating with it.
///
/// Frame layouts, all big-endian:
///
/// ```text
/// cursorMove  [op:u8][dx:i16 Q4][dy:i16 Q4]                          5 bytes
/// scroll      [op:u8][dx:i16 Q4][dy:i16 Q4][flags:u8]                6 bytes
/// scrollEnd   [op:u8]                                                1 byte
/// button      [op:u8][button:u8][action:u8]                          3 bytes
/// ping        [op:u8][seq:u32][originMicros:u64]                    13 bytes
/// pong        [op:u8][seq:u32][originMicros:u64]                    13 bytes
/// key         [op:u8][action:u8][vk:u16][modifiers:u8]               5 bytes
/// gesture     [op:u8][kind:u8][fingers:u8][magX:i16 Q4][magY:i16 Q4] 7 bytes
/// text        [op:u8][len:u16][utf8 ...]                          3+n bytes
/// ```
abstract final class InputCodec {
  /// Encodes [event] into a single WebSocket binary frame.
  static Uint8List encode(InputEvent event) {
    final writer = ByteWriter(_capacityHintFor(event));
    writer.writeUint8(event.opcode.value);

    switch (event) {
      case CursorMoveEvent(:final dx, :final dy):
        writer.writeInt16(toFixed16(dx));
        writer.writeInt16(toFixed16(dy));

      case ScrollEvent(:final dx, :final dy, :final flags):
        writer.writeInt16(toFixed16(dx));
        writer.writeInt16(toFixed16(dy));
        writer.writeUint8(flags);

      case ScrollEndEvent():
        break;

      case SystemActionEvent(:final action):
        writer.writeUint8(action.value);

      case ButtonEvent(:final button, :final action):
        writer.writeUint8(button.value);
        writer.writeUint8(action.value);

      case PingEvent(:final sequence, :final originMicros):
        writer.writeUint32(sequence);
        writer.writeUint64(originMicros);

      case PongEvent(:final sequence, :final originMicros):
        writer.writeUint32(sequence);
        writer.writeUint64(originMicros);

      case KeyEvent(:final virtualKey, :final action, :final modifiers):
        writer.writeUint8(action.value);
        writer.writeUint16(virtualKey);
        writer.writeUint8(modifiers);

      case GestureEvent(
        :final kind,
        :final fingers,
        :final magnitudeX,
        :final magnitudeY,
      ):
        writer.writeUint8(kind.value);
        writer.writeUint8(fingers);
        writer.writeInt16(toFixed16(magnitudeX));
        writer.writeInt16(toFixed16(magnitudeY));

      case TextInputEvent(:final text):
        final encoded = utf8.encode(text);
        if (encoded.length > 0xFFFF) {
          throw SlateDecodeException(
            'Text payload of ${encoded.length} bytes exceeds the 65535 byte '
            'frame limit.',
          );
        }
        writer.writeUint16(encoded.length);
        writer.writeBytes(encoded);
    }

    return writer.takeBytes();
  }

  /// Decodes a WebSocket binary frame.
  ///
  /// Returns `null` for a frame whose opcode this build does not know, which
  /// is how forward compatibility is preserved: an older peer silently ignores
  /// a newer peer's extra event types instead of tearing down the session.
  ///
  /// Throws [SlateDecodeException] for a frame that is recognised but
  /// malformed, since that indicates real corruption rather than a version
  /// difference.
  static InputEvent? decode(Uint8List frame) {
    if (frame.isEmpty) {
      throw const SlateDecodeException('Empty binary frame.');
    }

    final reader = ByteReader(frame);
    final rawOpcode = reader.readUint8();
    final opcode = InputOpcode.fromValue(rawOpcode);
    if (opcode == null) return null;

    switch (opcode) {
      case InputOpcode.cursorMove:
        final dx = fromFixed16(reader.readInt16());
        final dy = fromFixed16(reader.readInt16());
        return CursorMoveEvent(dx, dy);

      case InputOpcode.scroll:
        final dx = fromFixed16(reader.readInt16());
        final dy = fromFixed16(reader.readInt16());
        final flags = reader.readUint8();
        return ScrollEvent(dx, dy, flags: flags);

      case InputOpcode.scrollEnd:
        return const ScrollEndEvent();

      case InputOpcode.button:
        final button = MouseButton.fromValue(reader.readUint8());
        final action = ButtonAction.fromValue(reader.readUint8());
        if (button == null || action == null) return null;
        return ButtonEvent(button, action);

      case InputOpcode.ping:
        return PingEvent(reader.readUint32(), reader.readUint64());

      case InputOpcode.pong:
        return PongEvent(reader.readUint32(), reader.readUint64());

      case InputOpcode.key:
        final action = KeyAction.fromValue(reader.readUint8());
        final virtualKey = reader.readUint16();
        final modifiers = reader.readUint8();
        if (action == null) return null;
        return KeyEvent(virtualKey, action: action, modifiers: modifiers);

      case InputOpcode.gesture:
        final kind = GestureKind.fromValue(reader.readUint8());
        final fingers = reader.readUint8();
        final magnitudeX = fromFixed16(reader.readInt16());
        final magnitudeY = fromFixed16(reader.readInt16());
        if (kind == null) return null;
        return GestureEvent(
          kind,
          fingers: fingers,
          magnitudeX: magnitudeX,
          magnitudeY: magnitudeY,
        );

      case InputOpcode.systemAction:
        // An action this build has never heard of decodes to null, so the
        // frame is dropped and the session carries on. That is the point: a
        // newer phone may offer buttons this computer has no idea about.
        final action = SystemAction.fromValue(reader.readUint8());
        if (action == null) return null;
        return SystemActionEvent(action);

      case InputOpcode.text:
        final length = reader.readUint16();
        final bytes = reader.readBytes(length);
        try {
          return TextInputEvent(utf8.decode(bytes));
        } on FormatException catch (error) {
          throw SlateDecodeException('Text frame is not valid UTF-8: $error');
        }
    }
  }

  /// Sizes the write buffer so the common frames never reallocate.
  static int _capacityHintFor(InputEvent event) => switch (event) {
    CursorMoveEvent() => 5,
    ScrollEvent() => 6,
    ScrollEndEvent() => 1,
    ButtonEvent() => 3,
    PingEvent() || PongEvent() => 13,
    KeyEvent() => 5,
    GestureEvent() => 7,
    SystemActionEvent() => 2,
    TextInputEvent(:final text) => 3 + text.length * 2,
  };
}
