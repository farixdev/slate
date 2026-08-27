@TestOn('windows')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:slate_desktop/src/input/gesture_bindings.dart';
import 'package:slate_desktop/src/input/input_injector.dart';
import 'package:slate_desktop/src/input/input_sink.dart';
import 'package:slate_protocol/slate_protocol.dart';
import 'package:win32/win32.dart';

/// Records what the injector asked the operating system to do.
///
/// Standing in for the real Win32 layer means the accumulation logic, the wheel
/// maths, and the button bookkeeping can be asserted exactly, without the test
/// suite grabbing the developer's cursor. The end-to-end suite covers the real
/// `SendInput` path separately.
class _FakeSink implements InputSink {

  @override
  InputResult lockWorkStation() {
    locked++;
    return const InputResult.ok();
  }

  int locked = 0;
  final List<({int dx, int dy})> relativeMoves = [];
  final List<({int x, int y})> absoluteMoves = [];
  final List<int> buttonsDown = [];
  final List<int> buttonsUp = [];
  final List<int> clicks = [];
  final List<int> doubleClicks = [];
  final List<int> wheels = [];
  final List<int> horizontalWheels = [];
  final List<({int key, bool down})> keys = [];
  final List<({int key, List<int> modifiers})> chords = [];
  final List<int> characters = [];

  ({int x, int y}) position = (x: 500, y: 400);

  /// Makes every call fail, to exercise the blocked path.
  bool blocked = false;

  /// Makes the position unreadable, as happens on a secure desktop.
  bool positionUnavailable = false;

  int errorCode = 0;

  InputResult get _result =>
      blocked ? InputResult.blocked(errorCode) : const InputResult.ok();

  @override
  InputResult moveRelative(int dx, int dy) {
    relativeMoves.add((dx: dx, dy: dy));
    return _result;
  }

  @override
  ({int x, int y})? cursorPosition() => positionUnavailable ? null : position;

  @override
  InputResult setCursorPosition(int x, int y) {
    absoluteMoves.add((x: x, y: y));
    position = (x: x, y: y);
    return _result;
  }

  @override
  InputResult buttonDown(int button) {
    buttonsDown.add(button);
    return _result;
  }

  @override
  InputResult buttonUp(int button) {
    buttonsUp.add(button);
    return _result;
  }

  @override
  InputResult click(int button) {
    clicks.add(button);
    return _result;
  }

  @override
  InputResult doubleClick(int button) {
    doubleClicks.add(button);
    return _result;
  }

  @override
  InputResult wheel(int delta) {
    wheels.add(delta);
    return _result;
  }

  @override
  InputResult horizontalWheel(int delta) {
    horizontalWheels.add(delta);
    return _result;
  }

  @override
  InputResult key(int virtualKey, {required bool down}) {
    keys.add((key: virtualKey, down: down));
    return _result;
  }

  @override
  InputResult keyChord(int virtualKey, {List<int> modifiers = const []}) {
    chords.add((key: virtualKey, modifiers: modifiers));
    return _result;
  }

  @override
  InputResult unicodeChar(int codeUnit) {
    characters.add(codeUnit);
    return _result;
  }

  @override
  void dispose() {}
}

void main() {
  _systemActionTests();
  late _FakeSink sink;

  InputInjector injectorWith({
    TrackpadSettings settings = TrackpadSettings.defaults,
    GestureBindings bindings = GestureBindings.defaults,
  }) {
    sink = _FakeSink();
    return InputInjector(input: sink, settings: settings, bindings: bindings);
  }

  group('cursor movement', () {
    test('whole pixel movement passes straight through', () {
      final injector = injectorWith();
      injector.apply(const CursorMoveEvent(7, -3));

      expect(sink.relativeMoves, [(dx: 7, dy: -3)]);
    });

    test('sub-pixel movement accumulates rather than being dropped', () {
      // Windows only takes whole pixels. Without carry, a stream of half-pixel
      // movements would round to zero forever and slow, deliberate movement
      // would be impossible.
      final injector = injectorWith();
      for (var i = 0; i < 4; i++) {
        injector.apply(const CursorMoveEvent(0.5, 0));
      }

      final total = sink.relativeMoves.fold(0, (sum, move) => sum + move.dx);
      expect(total, 2);
    });

    test('movement too small to round is not sent at all', () {
      final injector = injectorWith();
      injector.apply(const CursorMoveEvent(0.2, 0.1));

      expect(sink.relativeMoves, isEmpty);
    });

    test('carry works symmetrically for negative movement', () {
      final injector = injectorWith();
      for (var i = 0; i < 4; i++) {
        injector.apply(const CursorMoveEvent(-0.5, 0));
      }

      final total = sink.relativeMoves.fold(0, (sum, move) => sum + move.dx);
      expect(total, -2);
    });

    test('a non-finite delta is counted and ignored', () {
      // A malformed peer, or a bug upstream, must not put a NaN into a Win32
      // call where the behaviour is undefined.
      final injector = injectorWith();
      injector
        ..apply(CursorMoveEvent(double.nan, 0))
        ..apply(CursorMoveEvent(double.infinity, 0));

      expect(sink.relativeMoves, isEmpty);
      expect(injector.stats.unknownEvents, 2);
    });

    test('precision mode reads the live position and moves absolutely', () {
      final injector = injectorWith(
        settings: const TrackpadSettings(
          pointerMode: PointerInjectionMode.precision,
        ),
      );
      sink.position = (x: 100, y: 100);

      injector.apply(const CursorMoveEvent(20, 10));

      expect(sink.absoluteMoves, [(x: 120, y: 110)]);
      expect(sink.relativeMoves, isEmpty);
    });

    test('precision mode clamps to the desktop bounds', () {
      // Otherwise a long swipe would walk the cursor off-screen and strand it
      // somewhere the user cannot reach.
      final injector = injectorWith(
        settings: const TrackpadSettings(
          pointerMode: PointerInjectionMode.precision,
        ),
      );
      final screen = injector.screen;
      sink.position = (x: screen.right - 5, y: screen.bottom - 5);

      injector.apply(const CursorMoveEvent(5000, 5000));

      expect(sink.absoluteMoves.single.x, lessThan(screen.right));
      expect(sink.absoluteMoves.single.y, lessThan(screen.bottom));
    });

    test(
      'precision mode gives up gracefully when the position is unreadable',
      () {
        final injector = injectorWith(
          settings: const TrackpadSettings(
            pointerMode: PointerInjectionMode.precision,
          ),
        );
        sink.positionUnavailable = true;

        injector.apply(const CursorMoveEvent(10, 10));

        expect(sink.absoluteMoves, isEmpty);
        expect(injector.stats.eventsBlocked, 1);
      },
    );
  });

  group('scrolling', () {
    test('pixel scroll becomes wheel units', () {
      final injector = injectorWith();
      // One notch of finger travel should be about one wheel detent.
      injector.apply(const ScrollEvent(0, kPixelsPerWheelNotch));

      expect(sink.wheels.single, closeTo(120, 1));
    });

    test('sub-unit scroll accumulates', () {
      final injector = injectorWith();
      for (var i = 0; i < 10; i++) {
        injector.apply(const ScrollEvent(0, 0.2));
      }

      final total = sink.wheels.fold(0, (sum, delta) => sum + delta);
      expect(total, greaterThan(0));
    });

    test('horizontal scroll goes to the horizontal wheel', () {
      final injector = injectorWith();
      injector.apply(const ScrollEvent(kPixelsPerWheelNotch, 0));

      expect(sink.horizontalWheels.single, closeTo(120, 1));
      expect(sink.wheels, isEmpty);
    });

    test('scroll end clears the carried remainder', () {
      // Otherwise a fraction left over from one gesture would leak into the
      // start of the next one and produce a small unexplained jump.
      // 0.4px is 0.8 wheel units: enough to build carry, not enough to emit.
      // Two of them back to back would cross 1.0 and emit — unless the scroll
      // end in between wiped the remainder, which is what this asserts.
      final injector = injectorWith();
      injector.apply(const ScrollEvent(0, 0.4));
      expect(sink.wheels, isEmpty, reason: 'setup: 0.8 units should not emit');

      injector
        ..apply(const ScrollEndEvent())
        ..apply(const ScrollEvent(0, 0.4));

      expect(
        sink.wheels,
        isEmpty,
        reason: 'the remainder leaked across the end of the gesture',
      );
    });

    test('a non-finite scroll is ignored', () {
      final injector = injectorWith();
      injector.apply(ScrollEvent(double.nan, double.nan));

      expect(sink.wheels, isEmpty);
      expect(injector.stats.unknownEvents, 1);
    });
  });

  group('buttons', () {
    test('a click is one atomic click, not a down and an up', () {
      final injector = injectorWith();
      injector.apply(const ButtonEvent.leftClick());

      expect(sink.clicks, [0]);
      expect(sink.buttonsDown, isEmpty);
      expect(sink.buttonsUp, isEmpty);
    });

    test('right and middle map to the right button numbers', () {
      final injector = injectorWith();
      injector
        ..apply(const ButtonEvent(MouseButton.right, ButtonAction.click))
        ..apply(const ButtonEvent(MouseButton.middle, ButtonAction.click));

      expect(sink.clicks, [1, 2]);
    });

    test('a double click is sent as one event', () {
      final injector = injectorWith();
      injector.apply(const ButtonEvent.doubleClick());

      expect(sink.doubleClicks, [0]);
    });

    test('a held button is tracked and released', () {
      final injector = injectorWith();

      injector.apply(const ButtonEvent.dragStart());
      expect(injector.hasHeldButtons, isTrue);
      expect(sink.buttonsDown, [0]);

      injector.apply(const ButtonEvent.dragEnd());
      expect(injector.hasHeldButtons, isFalse);
      expect(sink.buttonsUp, [0]);
    });

    test('a repeated press does not double down', () {
      // Two downs and one up would leave the button held from Windows' point of
      // view even though the app believes it released it.
      final injector = injectorWith();
      injector
        ..apply(const ButtonEvent.dragStart())
        ..apply(const ButtonEvent.dragStart());

      expect(sink.buttonsDown, [0]);
    });

    test('an unmatched release is ignored', () {
      final injector = injectorWith();
      injector.apply(const ButtonEvent.dragEnd());

      expect(sink.buttonsUp, isEmpty);
    });

    test('releaseAll frees every held button', () {
      // The single most important cleanup in the app: a phone that vanishes
      // mid-drag must not leave the PC with a button held down.
      final injector = injectorWith();
      injector
        ..apply(const ButtonEvent(MouseButton.left, ButtonAction.down))
        ..apply(const ButtonEvent(MouseButton.right, ButtonAction.down))
        ..releaseAll();

      expect(sink.buttonsUp, containsAll(<int>[0, 1]));
      expect(injector.hasHeldButtons, isFalse);
    });

    test('a refused release keeps the button marked as held', () {
      // Regression. The bookkeeping used to be cleared before SendInput's
      // result was known, so a release refused by Windows — which happens over
      // an elevated window — left the button physically down with nothing left
      // that would ever release it.
      final injector = injectorWith();
      injector.apply(const ButtonEvent.dragStart());
      expect(injector.hasHeldButtons, isTrue);

      sink
        ..blocked = true
        ..errorCode = 5;
      injector.apply(const ButtonEvent.dragEnd());

      expect(
        injector.hasHeldButtons,
        isTrue,
        reason: 'a refused release must not be recorded as successful',
      );

      // Once injection is allowed again, the release still goes out.
      sink.blocked = false;
      injector.apply(const ButtonEvent.dragEnd());
      expect(injector.hasHeldButtons, isFalse);
      expect(sink.buttonsUp, hasLength(2));
    });

    test('a refused press is not recorded as held', () {
      final injector = injectorWith();
      sink.blocked = true;
      injector.apply(const ButtonEvent.dragStart());

      expect(injector.hasHeldButtons, isFalse);

      // And the next attempt is not swallowed as a duplicate.
      sink.blocked = false;
      injector.apply(const ButtonEvent.dragStart());
      expect(injector.hasHeldButtons, isTrue);
      expect(sink.buttonsDown, hasLength(2));
    });

    test('releaseAll is safe to call with nothing held', () {
      injectorWith().releaseAll();
      expect(sink.buttonsUp, isEmpty);
    });
  });

  group('keyboard and gestures', () {
    test('a key press with modifiers becomes a chord', () {
      final injector = injectorWith();
      injector.apply(const KeyEvent(0x43, modifiers: KeyModifiers.control));

      expect(sink.chords.single.key, 0x43);
      expect(sink.chords.single.modifiers, contains(0x11)); // VK_CONTROL
    });

    test('a three finger swipe up triggers task view', () {
      final injector = injectorWith();
      injector.apply(const GestureEvent(GestureKind.swipeUp, fingers: 3));

      expect(sink.chords.single.key, VK_TAB);
      expect(sink.chords.single.modifiers, contains(VK_LWIN));
    });

    test('an unbound gesture does nothing', () {
      final injector = injectorWith(
        bindings: GestureBindings.defaults.withBinding(
          const GestureTrigger(GestureKind.swipeUp, 3),
          SystemAction.none,
        ),
      );
      injector.apply(const GestureEvent(GestureKind.swipeUp, fingers: 3));

      expect(sink.chords, isEmpty);
    });

    test('rebinding a gesture changes what it does', () {
      final injector = injectorWith(
        bindings: GestureBindings.defaults.withBinding(
          const GestureTrigger(GestureKind.swipeUp, 3),
          SystemAction.mute,
        ),
      );
      injector.apply(const GestureEvent(GestureKind.swipeUp, fingers: 3));

      expect(sink.chords.single.key, VK_VOLUME_MUTE);
    });

    test('a shared key definition reaches Windows as its chord', () {
      // The phone sends what KeyboardLayout declares; nothing translates in
      // between, so a wrong constant here would be a wrong key on the PC.
      final injector = injectorWith();
      final copy = KeyboardLayout.shortcuts.firstWhere((k) => k.id == 'copy');

      injector.apply(KeyEvent(copy.virtualKey, modifiers: copy.modifiers));

      expect(sink.chords.single.key, 0x43); // C
      expect(sink.chords.single.modifiers, contains(0x11)); // VK_CONTROL
    });

    test('every key the phone offers is a usable virtual key', () {
      // Guards against a typo in the shared table shipping as a dead button.
      final everyKey = [
        ...KeyboardLayout.modifiers,
        ...KeyboardLayout.arrows,
        ...KeyboardLayout.editing,
        ...KeyboardLayout.shortcuts,
        ...KeyboardLayout.functionKeys,
      ];

      expect(everyKey, isNotEmpty);
      for (final key in everyKey) {
        expect(
          key.virtualKey,
          inInclusiveRange(1, 0xFE),
          reason: '${key.id} has an out-of-range virtual key',
        );
        expect(key.label.trim(), isNotEmpty, reason: '${key.id} has no label');
      }

      // Ids are what a stored layout preference would key on.
      expect(
        everyKey.map((k) => k.id).toSet().length,
        everyKey.length,
        reason: 'two keys share an id',
      );
    });

    test('a sticky modifier combines with the key it precedes', () {
      final injector = injectorWith();
      injector.apply(
        const KeyEvent(
          VirtualKeys.arrowRight,
          modifiers: KeyModifiers.control | KeyModifiers.shift,
        ),
      );

      final chord = sink.chords.single;
      expect(chord.key, VirtualKeys.arrowRight);
      expect(chord.modifiers, containsAll(<int>[0x11, 0x10]));
    });

    test('text is typed one code unit at a time', () {
      final injector = injectorWith();
      injector.apply(const TextInputEvent('Hi'));

      expect(sink.characters, 'Hi'.codeUnits);
    });

    test('a ping never reaches the input queue', () {
      // Heartbeats are a session concern; putting one through SendInput would
      // be both wrong and slow.
      final injector = injectorWith();
      injector
        ..apply(const PingEvent(1, 0))
        ..apply(const PongEvent(1, 0));

      expect(sink.relativeMoves, isEmpty);
      expect(sink.clicks, isEmpty);
      expect(injector.stats.eventsApplied, 0);
    });
  });

  group('blocked injection', () {
    test('a refusal is counted rather than thrown', () {
      final injector = injectorWith();
      sink
        ..blocked = true
        ..errorCode = 5;

      injector.apply(const CursorMoveEvent(10, 10));

      expect(injector.stats.eventsBlocked, 1);
      expect(injector.stats.lastBlockWasPrivilege, isTrue);
    });

    test('a non-privilege failure is not reported as one', () {
      final injector = injectorWith();
      sink
        ..blocked = true
        ..errorCode = 1400;

      injector.apply(const CursorMoveEvent(10, 10));

      expect(injector.stats.eventsBlocked, 1);
      expect(injector.stats.lastBlockWasPrivilege, isFalse);
    });

    test('the injector keeps working after a refusal', () {
      final injector = injectorWith();
      sink.blocked = true;
      injector.apply(const CursorMoveEvent(10, 10));

      sink.blocked = false;
      injector.apply(const CursorMoveEvent(10, 10));

      expect(injector.stats.eventsApplied, 1);
      expect(sink.relativeMoves, hasLength(2));
    });
  });

  group('settings changes', () {
    test('switching pointer mode takes effect immediately', () {
      final injector = injectorWith();
      injector.apply(const CursorMoveEvent(10, 0));
      expect(sink.relativeMoves, hasLength(1));

      injector
        ..updateSettings(
          const TrackpadSettings(pointerMode: PointerInjectionMode.precision),
        )
        ..apply(const CursorMoveEvent(10, 0));

      expect(sink.absoluteMoves, hasLength(1));
    });
  });
}

void _systemActionTests() {
  group('system actions', () {
    late _FakeSink sink;
    late InputInjector injector;

    setUp(() {
      sink = _FakeSink();
      injector = InputInjector(input: sink);
    });

    test('an action with a keystroke sends that keystroke', () {
      injector.apply(const SystemActionEvent(SystemAction.playPause));
      expect(sink.chords, hasLength(1));
      expect(sink.chords.single.key, 0xB3); // VK_MEDIA_PLAY_PAUSE
    });

    test('seeking sends a bare arrow, never a media or modified key', () {
      injector.apply(const SystemActionEvent(SystemAction.seekForward));
      injector.apply(const SystemActionEvent(SystemAction.seekBackward));

      expect(sink.chords.map((c) => c.key), [0x27, 0x25]); // Right, Left
      // Alt+arrow is browser navigation and would leave the page mid-video;
      // the media keys change track. Both are worse than seeking the wrong
      // number of seconds, so a seek must go out unmodified.
      expect(sink.chords.every((c) => c.modifiers.isEmpty), isTrue);
    });

    test('locking calls the API rather than sending Win+L', () {
      injector.apply(const SystemActionEvent(SystemAction.lockScreen));
      expect(sink.locked, 1);
      // Win+L never reaches injected input, so a keystroke here would be a
      // silent no-op.
      expect(sink.chords, isEmpty);
    });

    test('latched modifiers are released before the action fires', () {
      // The phone's key bar latches modifiers: they are held on this end until
      // it says otherwise. Without releasing them, Play/Pause goes out as
      // Shift+Play/Pause and the button appears to work only sometimes.
      injector.apply(
        const KeyEvent(0x10, action: KeyAction.down), // Shift down
      );
      sink.chords.clear();

      injector.apply(const SystemActionEvent(SystemAction.playPause));

      expect(
        sink.keys.where((k) => !k.down).map((k) => k.key),
        contains(0x10),
        reason: 'shift should have been released first',
      );
      expect(sink.chords.single.modifiers, isEmpty);
    });

    test('brightness sends no keystroke — there is no key for it', () {
      injector.apply(const SystemActionEvent(SystemAction.brightnessUp));
      injector.apply(const SystemActionEvent(SystemAction.brightnessDown));
      expect(sink.chords, isEmpty);
      expect(sink.locked, 0);
    });

    test('a no-op action does nothing at all', () {
      injector.apply(const SystemActionEvent(SystemAction.none));
      expect(sink.chords, isEmpty);
      expect(sink.keys, isEmpty);
    });
  });
}
