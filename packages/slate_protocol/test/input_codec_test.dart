import 'dart:typed_data';

import 'package:slate_protocol/slate_protocol.dart';
import 'package:test/test.dart';

void main() {
  _systemActionTests();
  group('InputCodec round trip', () {
    test('cursor move survives encode and decode', () {
      const original = CursorMoveEvent(12.5, -7.25);
      final decoded = InputCodec.decode(InputCodec.encode(original));

      expect(decoded, isA<CursorMoveEvent>());
      decoded as CursorMoveEvent;
      expect(decoded.dx, closeTo(12.5, 1 / 32));
      expect(decoded.dy, closeTo(-7.25, 1 / 32));
    });

    test('cursor move frame is five bytes', () {
      expect(InputCodec.encode(const CursorMoveEvent(1, 1)).length, 5);
    });

    test(
      'sub-pixel motion is preserved to within one sixteenth of a pixel',
      () {
        for (final value in [0.0625, 0.125, 0.5, 0.9375, -0.0625, -0.4375]) {
          final decoded =
              InputCodec.decode(InputCodec.encode(CursorMoveEvent(value, 0)))
                  as CursorMoveEvent;
          expect(
            decoded.dx,
            closeTo(value, 1 / 32),
            reason: 'lost precision encoding $value',
          );
        }
      },
    );

    test('scroll carries both axes and its flags', () {
      const original = ScrollEvent(
        -3.5,
        18.75,
        flags: ScrollFlags.momentum | ScrollFlags.precise,
      );
      final decoded =
          InputCodec.decode(InputCodec.encode(original)) as ScrollEvent;

      expect(decoded.dx, closeTo(-3.5, 1 / 32));
      expect(decoded.dy, closeTo(18.75, 1 / 32));
      expect(decoded.isMomentum, isTrue);
      expect(decoded.isPrecise, isTrue);
    });

    test('scroll end round trips', () {
      expect(
        InputCodec.decode(InputCodec.encode(const ScrollEndEvent())),
        isA<ScrollEndEvent>(),
      );
    });

    test('every button and action combination round trips', () {
      for (final button in MouseButton.values) {
        for (final action in ButtonAction.values) {
          final original = ButtonEvent(button, action);
          expect(
            InputCodec.decode(InputCodec.encode(original)),
            original,
            reason: 'failed for $button / $action',
          );
        }
      }
    });

    test('ping and pong preserve a full 64 bit timestamp', () {
      const micros = 1720000000123456;
      final ping =
          InputCodec.decode(InputCodec.encode(const PingEvent(42, micros)))
              as PingEvent;
      expect(ping.sequence, 42);
      expect(ping.originMicros, micros);

      final pong =
          InputCodec.decode(InputCodec.encode(const PongEvent(42, micros)))
              as PongEvent;
      expect(pong.sequence, 42);
      expect(pong.originMicros, micros);
    });

    test('key event round trips with modifiers', () {
      const original = KeyEvent(
        0x5A,
        action: KeyAction.down,
        modifiers: KeyModifiers.control | KeyModifiers.shift,
      );
      expect(InputCodec.decode(InputCodec.encode(original)), original);
    });

    test('gesture round trips', () {
      const original = GestureEvent(
        GestureKind.swipeLeft,
        fingers: 3,
        magnitudeX: -120.5,
        magnitudeY: 4,
      );
      final decoded =
          InputCodec.decode(InputCodec.encode(original)) as GestureEvent;

      expect(decoded.kind, GestureKind.swipeLeft);
      expect(decoded.fingers, 3);
      expect(decoded.magnitudeX, closeTo(-120.5, 1 / 32));
    });

    test('text round trips including multi-byte characters', () {
      const original = TextInputEvent('hello — naïve 🎯');
      expect(InputCodec.decode(InputCodec.encode(original)), original);
    });
  });

  group('InputCodec robustness against bad input', () {
    test('empty frame throws a decode exception', () {
      expect(
        () => InputCodec.decode(Uint8List(0)),
        throwsA(isA<SlateDecodeException>()),
      );
    });

    test('unknown opcode is ignored rather than fatal', () {
      // Forward compatibility: a newer peer may send opcodes we have never
      // heard of, and that must not tear down the session.
      expect(InputCodec.decode(Uint8List.fromList([0xFE, 0, 0])), isNull);
    });

    test('truncated frame throws instead of reading out of bounds', () {
      final full = InputCodec.encode(const CursorMoveEvent(10, 10));
      final truncated = Uint8List.sublistView(full, 0, full.length - 1);

      expect(
        () => InputCodec.decode(truncated),
        throwsA(isA<SlateDecodeException>()),
      );
    });

    test('unknown button value is ignored rather than fatal', () {
      expect(InputCodec.decode(Uint8List.fromList([0x03, 0x7F, 0x00])), isNull);
    });

    test('random bytes never crash the decoder', () {
      // A hostile or buggy peer can put anything on the wire. Every outcome
      // must be either a value, a null, or an SlateDecodeException.
      var seed = 12345;
      for (var i = 0; i < 2000; i++) {
        seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF;
        final length = seed % 24;
        final bytes = Uint8List(length);
        for (var j = 0; j < length; j++) {
          seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF;
          bytes[j] = seed & 0xFF;
        }

        try {
          InputCodec.decode(bytes);
        } on SlateDecodeException {
          // Expected for malformed input.
        }
      }
    });
  });

  group('fixed point', () {
    test('saturates instead of wrapping on absurd input', () {
      // A wrapped value would fling the cursor to the opposite corner.
      final decoded =
          InputCodec.decode(InputCodec.encode(const CursorMoveEvent(1e9, -1e9)))
              as CursorMoveEvent;

      expect(decoded.dx, greaterThan(0));
      expect(decoded.dy, lessThan(0));
      expect(decoded.dx, lessThanOrEqualTo(kFixedPointMaxValue));
    });

    test('NaN is neutralised to zero', () {
      expect(toFixed16(double.nan), 0);
      final decoded =
          InputCodec.decode(InputCodec.encode(CursorMoveEvent(double.nan, 0)))
              as CursorMoveEvent;
      expect(decoded.dx, 0);
    });

    test('accumulateWhole carries the fraction forward', () {
      // Three frames of 0.4px must eventually produce a whole pixel of travel,
      // otherwise slow movement would never move the cursor at all.
      var carry = 0.0;
      var total = 0;
      for (var i = 0; i < 3; i++) {
        final result = accumulateWhole(0.4, carry);
        total += result.whole;
        carry = result.carry;
      }

      expect(total, 1);
      expect(carry, closeTo(0.2, 1e-9));
    });

    test('accumulateWhole handles negative motion symmetrically', () {
      var carry = 0.0;
      var total = 0;
      for (var i = 0; i < 3; i++) {
        final result = accumulateWhole(-0.4, carry);
        total += result.whole;
        carry = result.carry;
      }

      expect(total, -1);
    });
  });
}

void _systemActionTests() {
  group('SystemActionEvent', () {
    test('round-trips every action', () {
      for (final action in SystemAction.values) {
        final encoded = InputCodec.encode(SystemActionEvent(action));
        expect(encoded, hasLength(2), reason: '${action.wireName} frame size');
        expect(InputCodec.decode(encoded), SystemActionEvent(action));
      }
    });

    test('an unknown action decodes to null rather than throwing', () {
      // What a computer running an older build sees when a newer phone sends a
      // button it has never heard of. Dropping the frame keeps the session up.
      final unknown = Uint8List.fromList([
        InputOpcode.systemAction.value,
        250, // no SystemAction will ever have this value
      ]);
      expect(InputCodec.decode(unknown), isNull);
    });

    test('action values are unique and stable', () {
      // Renumbering these would silently repoint every saved gesture binding
      // and every button on an already-installed phone.
      final values = SystemAction.values.map((a) => a.value).toList();
      expect(values.toSet(), hasLength(values.length));
      expect(SystemAction.none.value, 0);
      expect(SystemAction.back.value, 1);
      expect(SystemAction.lockScreen.value, 13);
    });

    test('wire names are unique, and an unknown one falls back to none', () {
      final names = SystemAction.values.map((a) => a.wireName).toList();
      expect(names.toSet(), hasLength(names.length));
      expect(SystemAction.fromWire('somethingElse'), SystemAction.none);
      expect(SystemAction.fromWire(null), SystemAction.none);
    });
  });
}
