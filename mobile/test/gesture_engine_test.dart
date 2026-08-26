import 'package:flutter_test/flutter_test.dart';
import 'package:slate_mobile/src/features/trackpad/domain/gesture_engine.dart';
import 'package:slate_protocol/slate_protocol.dart';

/// Records everything the engine emits, so a test can assert on the sequence.
class _Recorder {
  final List<(MouseButton, ButtonAction)> buttons = [];
  final List<Offset> moves = [];
  final List<({Offset delta, int flags})> scrolls = [];
  final List<(GestureKind, int)> gestures = [];
  final List<HapticCue> haptics = [];
  int scrollEnds = 0;
  final List<bool> dragChanges = [];

  Offset get totalMove => moves.fold(Offset.zero, (sum, delta) => sum + delta);

  Offset get totalScroll =>
      scrolls.fold(Offset.zero, (sum, entry) => sum + entry.delta);

  GestureCallbacks get callbacks => GestureCallbacks(
    onCursorMove: (dx, dy) => moves.add(Offset(dx, dy)),
    onButton: buttons.add.compose,
    onScroll: (dx, dy, flags) =>
        scrolls.add((delta: Offset(dx, dy), flags: flags)),
    onScrollEnd: () => scrollEnds++,
    onGesture: (kind, fingers) => gestures.add((kind, fingers)),
    onHaptic: haptics.add,
    onDragChanged: dragChanges.add,
  );
}

extension on void Function((MouseButton, ButtonAction)) {
  void Function(MouseButton, ButtonAction) get compose =>
      (button, action) => this((button, action));
}

/// Drives an engine with synthetic pointer events on a virtual clock.
///
/// Using an explicit clock rather than real time is what makes gesture timing —
/// tap timeouts, double-tap windows — deterministic instead of flaky.
class _Driver {
  _Driver({TrackpadSettings? settings, GestureTuning? tuning})
    : recorder = _Recorder() {
    engine = GestureEngine(
      callbacks: recorder.callbacks,
      settings: settings ?? TrackpadSettings.defaults,
      tuning: tuning ?? GestureTuning.standard,
    );
  }

  final _Recorder recorder;
  late final GestureEngine engine;

  int _clockMicros = 0;
  int _nextPointerId = 1;

  int get now => _clockMicros;

  void advance(Duration duration) => _clockMicros += duration.inMicroseconds;

  int down(Offset position) {
    final id = _nextPointerId++;
    engine.pointerDown(id, position, _clockMicros);
    return id;
  }

  void move(
    int id,
    Offset position, {
    Duration step = const Duration(milliseconds: 8),
  }) {
    advance(step);
    engine.pointerMove(id, position, _clockMicros);
  }

  void up(int id, Offset position) =>
      engine.pointerUp(id, position, _clockMicros);

  /// A steady drag from [from] to [to], as a real finger would produce.
  void dragTo(int id, Offset from, Offset to, {int steps = 12}) {
    for (var i = 1; i <= steps; i++) {
      move(id, Offset.lerp(from, to, i / steps)!);
    }
  }
}

void main() {
  group('single finger', () {
    test('a quick touch and release is a left click', () {
      final driver = _Driver();
      final id = driver.down(const Offset(100, 100));
      driver.advance(const Duration(milliseconds: 60));
      driver.up(id, const Offset(101, 100));

      expect(driver.recorder.buttons, [(MouseButton.left, ButtonAction.click)]);
      expect(driver.recorder.haptics, contains(HapticCue.light));
    });

    test('a touch held too long is not a click', () {
      // Holding without moving should not silently click when the finger lifts;
      // that is how users end up clicking things they were only resting on.
      final driver = _Driver();
      final id = driver.down(const Offset(100, 100));
      driver.advance(const Duration(milliseconds: 600));
      driver.up(id, const Offset(100, 100));

      expect(driver.recorder.buttons, isEmpty);
    });

    test('a touch that travels is not a click', () {
      final driver = _Driver();
      final id = driver.down(const Offset(100, 100));
      driver.dragTo(id, const Offset(100, 100), const Offset(160, 100));
      driver.up(id, const Offset(160, 100));

      expect(driver.recorder.buttons, isEmpty);
      expect(driver.recorder.moves, isNotEmpty);
    });

    test('tap to click can be turned off', () {
      final driver = _Driver(
        settings: const TrackpadSettings(tapToClick: false),
      );
      final id = driver.down(const Offset(100, 100));
      driver.advance(const Duration(milliseconds: 60));
      driver.up(id, const Offset(100, 100));

      expect(driver.recorder.buttons, isEmpty);
    });

    test('movement inside the slop circle emits nothing', () {
      // A finger resting on glass wanders by a pixel or two. That must not
      // become cursor movement, or the pointer drifts while the user holds
      // still on a target.
      final driver = _Driver();
      final id = driver.down(const Offset(100, 100));
      driver.move(id, const Offset(103, 101));
      driver.move(id, const Offset(101, 103));
      driver.move(id, const Offset(104, 102));

      expect(driver.recorder.moves, isEmpty);
      driver.up(id, const Offset(104, 102));
    });

    test(
      'movement past the slop circle moves the cursor in that direction',
      () {
        final driver = _Driver();
        final id = driver.down(const Offset(100, 100));
        driver.dragTo(id, const Offset(100, 100), const Offset(220, 160));
        driver.up(id, const Offset(220, 160));

        expect(driver.recorder.moves, isNotEmpty);
        expect(driver.recorder.totalMove.dx, greaterThan(0));
        expect(driver.recorder.totalMove.dy, greaterThan(0));
      },
    );

    test('two quick taps in the same place are a double click', () {
      final driver = _Driver();

      final first = driver.down(const Offset(100, 100));
      driver.advance(const Duration(milliseconds: 50));
      driver.up(first, const Offset(100, 100));

      driver.advance(const Duration(milliseconds: 120));
      final second = driver.down(const Offset(103, 101));
      driver.advance(const Duration(milliseconds: 50));
      driver.up(second, const Offset(103, 101));

      expect(driver.recorder.buttons, [
        (MouseButton.left, ButtonAction.click),
        (MouseButton.left, ButtonAction.doubleClick),
      ]);
    });

    test('a second tap too late is two separate clicks', () {
      final driver = _Driver();

      final first = driver.down(const Offset(100, 100));
      driver.advance(const Duration(milliseconds: 50));
      driver.up(first, const Offset(100, 100));

      driver.advance(const Duration(milliseconds: 900));
      final second = driver.down(const Offset(100, 100));
      driver.advance(const Duration(milliseconds: 50));
      driver.up(second, const Offset(100, 100));

      expect(driver.recorder.buttons, [
        (MouseButton.left, ButtonAction.click),
        (MouseButton.left, ButtonAction.click),
      ]);
    });

    test('a second tap too far away is two separate clicks', () {
      final driver = _Driver();

      final first = driver.down(const Offset(100, 100));
      driver.advance(const Duration(milliseconds: 50));
      driver.up(first, const Offset(100, 100));

      driver.advance(const Duration(milliseconds: 120));
      final second = driver.down(const Offset(300, 300));
      driver.advance(const Duration(milliseconds: 50));
      driver.up(second, const Offset(300, 300));

      expect(driver.recorder.buttons, [
        (MouseButton.left, ButtonAction.click),
        (MouseButton.left, ButtonAction.click),
      ]);
    });

    test('three consecutive taps do not chain into a triple', () {
      // After a double click the pair is cleared, so a third tap starts fresh
      // rather than firing another double.
      final driver = _Driver();

      for (var i = 0; i < 3; i++) {
        final id = driver.down(const Offset(100, 100));
        driver.advance(const Duration(milliseconds: 40));
        driver.up(id, const Offset(100, 100));
        driver.advance(const Duration(milliseconds: 100));
      }

      expect(driver.recorder.buttons, [
        (MouseButton.left, ButtonAction.click),
        (MouseButton.left, ButtonAction.doubleClick),
        (MouseButton.left, ButtonAction.click),
      ]);
    });
  });

  group('drag', () {
    test('tap then hold and move latches the left button', () {
      final driver = _Driver();

      final first = driver.down(const Offset(100, 100));
      driver.advance(const Duration(milliseconds: 40));
      driver.up(first, const Offset(100, 100));

      driver.advance(const Duration(milliseconds: 100));
      final second = driver.down(const Offset(100, 100));
      driver.dragTo(second, const Offset(100, 100), const Offset(200, 140));

      expect(driver.engine.isDragging, isTrue);
      expect(
        driver.recorder.buttons,
        contains((MouseButton.left, ButtonAction.down)),
      );
      expect(driver.recorder.moves, isNotEmpty);

      driver.up(second, const Offset(200, 140));
      expect(driver.recorder.buttons.last, (MouseButton.left, ButtonAction.up));
      expect(driver.engine.isDragging, isFalse);
      expect(driver.recorder.dragChanges, [true, false]);
    });

    test('a long press with drag lock latches the button', () {
      final driver = _Driver(
        settings: const TrackpadSettings(
          longPressAction: LongPressAction.dragLock,
        ),
      );

      final id = driver.down(const Offset(100, 100));
      driver.advance(const Duration(milliseconds: 500));
      driver.engine.longPressElapsed();

      expect(driver.engine.isDragging, isTrue);

      driver.dragTo(id, const Offset(100, 100), const Offset(180, 100));
      expect(driver.recorder.moves, isNotEmpty);

      driver.up(id, const Offset(180, 100));
      expect(driver.engine.isDragging, isFalse);
    });

    test('a cancelled drag releases the button', () {
      // The system taking the touch away — an incoming call, a system gesture —
      // must never leave the desktop holding a mouse button.
      final driver = _Driver(
        settings: const TrackpadSettings(
          longPressAction: LongPressAction.dragLock,
        ),
      );

      final id = driver.down(const Offset(100, 100));
      driver.advance(const Duration(milliseconds: 500));
      driver.engine.longPressElapsed();
      expect(driver.engine.isDragging, isTrue);

      driver.engine.pointerCancel(id);

      expect(driver.engine.isDragging, isFalse);
      expect(driver.recorder.buttons.last, (MouseButton.left, ButtonAction.up));
    });

    test('a drag interrupted by a second finger still releases', () {
      // Regression. The release used to live only in the `dragging` branch of
      // pointerUp, but landing a second finger moves the phase to the
      // two-finger path — so the touch ended somewhere else entirely and the
      // left button stayed physically held on the desktop.
      final driver = _Driver();

      final first = driver.down(const Offset(100, 100));
      driver.advance(const Duration(milliseconds: 40));
      driver.up(first, const Offset(100, 100));

      driver.advance(const Duration(milliseconds: 100));
      final second = driver.down(const Offset(100, 100));
      driver.dragTo(second, const Offset(100, 100), const Offset(200, 140));
      expect(driver.engine.isDragging, isTrue);

      // A second finger lands, then every finger comes off.
      final third = driver.down(const Offset(300, 300));
      driver.advance(const Duration(milliseconds: 30));
      driver.up(second, const Offset(200, 140));
      driver.up(third, const Offset(300, 300));

      expect(driver.engine.isDragging, isFalse);
      expect(driver.recorder.buttons.last, (
        MouseButton.left,
        ButtonAction.up,
      ), reason: 'the left button was left held down');
    });

    test('lifting fingers from a multi-finger rest fires no gesture', () {
      // Regression. Dropping from three fingers to one used to keep comparing
      // against the three-finger centroid, so the act of lifting registered as
      // a swipe and switched the virtual desktop.
      final driver = _Driver();
      final ids = [
        driver.down(const Offset(100, 300)),
        driver.down(const Offset(200, 300)),
        driver.down(const Offset(300, 300)),
      ];

      driver.advance(const Duration(milliseconds: 60));
      driver.up(ids[2], const Offset(300, 300));
      driver.up(ids[1], const Offset(200, 300));
      driver.advance(const Duration(milliseconds: 40));
      driver.engine.pointerMove(ids[0], const Offset(100, 300), driver.now);
      driver.up(ids[0], const Offset(100, 300));

      expect(driver.recorder.gestures, isEmpty);
      expect(driver.recorder.moves, isEmpty);
    });

    test('abort releases a latched drag', () {
      final driver = _Driver(
        settings: const TrackpadSettings(
          longPressAction: LongPressAction.dragLock,
        ),
      );

      driver.down(const Offset(100, 100));
      driver.advance(const Duration(milliseconds: 500));
      driver.engine.longPressElapsed();

      driver.engine.abort();

      expect(driver.engine.isDragging, isFalse);
      expect(driver.recorder.buttons.last, (MouseButton.left, ButtonAction.up));
    });
  });

  group('long press', () {
    test('fires the configured right click', () {
      final driver = _Driver();
      driver.down(const Offset(100, 100));
      driver.advance(const Duration(milliseconds: 500));
      driver.engine.longPressElapsed();

      expect(driver.recorder.buttons, [
        (MouseButton.right, ButtonAction.click),
      ]);
      expect(driver.recorder.haptics, contains(HapticCue.heavy));
    });

    test('can be set to do nothing', () {
      final driver = _Driver(
        settings: const TrackpadSettings(longPressAction: LongPressAction.none),
      );
      driver.down(const Offset(100, 100));
      driver.engine.longPressElapsed();

      expect(driver.recorder.buttons, isEmpty);
    });

    test('does not fire once the finger has started moving', () {
      // The timer keeps running after the user commits to moving the cursor; a
      // right click landing mid-movement would be baffling.
      final driver = _Driver();
      final id = driver.down(const Offset(100, 100));
      driver.dragTo(id, const Offset(100, 100), const Offset(200, 100));

      driver.engine.longPressElapsed();

      expect(driver.recorder.buttons, isEmpty);
    });

    test('fires only once per touch', () {
      final driver = _Driver();
      driver.down(const Offset(100, 100));
      driver.engine.longPressElapsed();
      driver.engine.longPressElapsed();

      expect(driver.recorder.buttons, hasLength(1));
    });
  });

  group('two fingers', () {
    test('a two finger tap is a right click', () {
      final driver = _Driver();
      final a = driver.down(const Offset(100, 100));
      final b = driver.down(const Offset(150, 105));
      driver.advance(const Duration(milliseconds: 70));
      driver.up(b, const Offset(150, 105));
      driver.up(a, const Offset(100, 100));

      expect(driver.recorder.buttons, [
        (MouseButton.right, ButtonAction.click),
      ]);
      expect(driver.recorder.haptics, contains(HapticCue.medium));
    });

    test('a two finger tap can be turned off', () {
      final driver = _Driver(
        settings: const TrackpadSettings(twoFingerTapRightClick: false),
      );
      final a = driver.down(const Offset(100, 100));
      final b = driver.down(const Offset(150, 105));
      driver.advance(const Duration(milliseconds: 70));
      driver.up(b, const Offset(150, 105));
      driver.up(a, const Offset(100, 100));

      expect(driver.recorder.buttons, isEmpty);
    });

    test(
      'two fingers moving vertically scroll rather than move the cursor',
      () {
        final driver = _Driver();
        final a = driver.down(const Offset(100, 200));
        final b = driver.down(const Offset(150, 205));

        for (var i = 1; i <= 12; i++) {
          driver.advance(const Duration(milliseconds: 8));
          driver.engine.pointerMove(a, Offset(100, 200 - i * 8.0), driver.now);
          driver.engine.pointerMove(b, Offset(150, 205 - i * 8.0), driver.now);
        }

        expect(driver.recorder.scrolls, isNotEmpty);
        expect(
          driver.recorder.moves,
          isEmpty,
          reason: 'two fingers must never move the cursor',
        );
        expect(driver.recorder.buttons, isEmpty);
      },
    );

    test('natural scrolling inverts the direction', () {
      Offset scrollFor({required bool natural}) {
        final driver = _Driver(
          settings: TrackpadSettings(naturalScrolling: natural),
        );
        final a = driver.down(const Offset(100, 200));
        final b = driver.down(const Offset(150, 205));

        for (var i = 1; i <= 12; i++) {
          driver.advance(const Duration(milliseconds: 8));
          driver.engine.pointerMove(a, Offset(100, 200 + i * 8.0), driver.now);
          driver.engine.pointerMove(b, Offset(150, 205 + i * 8.0), driver.now);
        }
        return driver.recorder.totalScroll;
      }

      final natural = scrollFor(natural: true);
      final traditional = scrollFor(natural: false);

      expect(natural.dy, greaterThan(0));
      expect(traditional.dy, lessThan(0));
    });

    test('horizontal two finger movement scrolls horizontally', () {
      final driver = _Driver();
      final a = driver.down(const Offset(100, 200));
      final b = driver.down(const Offset(150, 205));

      for (var i = 1; i <= 12; i++) {
        driver.advance(const Duration(milliseconds: 8));
        driver.engine.pointerMove(a, Offset(100 + i * 8.0, 200), driver.now);
        driver.engine.pointerMove(b, Offset(150 + i * 8.0, 205), driver.now);
      }

      expect(driver.recorder.totalScroll.dx.abs(), greaterThan(0));
    });

    test('scroll sensitivity scales the output', () {
      Offset scrollWith(double sensitivity) {
        final driver = _Driver(
          settings: TrackpadSettings(scrollSensitivity: sensitivity),
        );
        final a = driver.down(const Offset(100, 200));
        final b = driver.down(const Offset(150, 205));

        for (var i = 1; i <= 12; i++) {
          driver.advance(const Duration(milliseconds: 8));
          driver.engine.pointerMove(a, Offset(100, 200 + i * 8.0), driver.now);
          driver.engine.pointerMove(b, Offset(150, 205 + i * 8.0), driver.now);
        }
        return driver.recorder.totalScroll;
      }

      expect(scrollWith(2.0).dy.abs(), greaterThan(scrollWith(0.5).dy.abs()));
    });

    test('a scroll flick coasts and then stops', () {
      final driver = _Driver();
      final a = driver.down(const Offset(100, 400));
      final b = driver.down(const Offset(150, 405));

      // A fast flick: large steps in a short time.
      for (var i = 1; i <= 10; i++) {
        driver.advance(const Duration(milliseconds: 6));
        driver.engine.pointerMove(a, Offset(100, 400 - i * 26.0), driver.now);
        driver.engine.pointerMove(b, Offset(150, 405 - i * 26.0), driver.now);
      }

      final duringGesture = driver.recorder.scrolls.length;
      driver.up(b, const Offset(150, 145));
      driver.up(a, const Offset(100, 140));

      // Run frames until momentum reports it has finished.
      var elapsed = Duration.zero;
      var previous = Duration.zero;
      var frames = 0;
      while (frames < 600) {
        previous = elapsed;
        elapsed += const Duration(milliseconds: 16);
        if (!driver.engine.tickMomentum(elapsed, previous)) break;
        frames++;
      }

      expect(
        driver.recorder.scrolls.length,
        greaterThan(duringGesture),
        reason: 'the flick did not coast',
      );
      expect(
        driver.recorder.scrolls.last.flags & ScrollFlags.momentum,
        isNot(0),
        reason: 'coasting frames must be marked as momentum',
      );
      expect(frames, lessThan(600), reason: 'momentum never came to rest');
      expect(driver.recorder.scrollEnds, greaterThan(0));
    });

    test('momentum can be turned off', () {
      final driver = _Driver(
        settings: const TrackpadSettings(scrollMomentum: false),
      );
      final a = driver.down(const Offset(100, 400));
      final b = driver.down(const Offset(150, 405));

      for (var i = 1; i <= 10; i++) {
        driver.advance(const Duration(milliseconds: 6));
        driver.engine.pointerMove(a, Offset(100, 400 - i * 26.0), driver.now);
        driver.engine.pointerMove(b, Offset(150, 405 - i * 26.0), driver.now);
      }

      driver.up(b, const Offset(150, 145));
      driver.up(a, const Offset(100, 140));

      expect(
        driver.engine.tickMomentum(
          const Duration(milliseconds: 16),
          Duration.zero,
        ),
        isFalse,
      );
      expect(driver.recorder.scrollEnds, greaterThan(0));
    });

    test('touching down catches a coasting scroll', () {
      final driver = _Driver();
      final a = driver.down(const Offset(100, 400));
      final b = driver.down(const Offset(150, 405));

      for (var i = 1; i <= 10; i++) {
        driver.advance(const Duration(milliseconds: 6));
        driver.engine.pointerMove(a, Offset(100, 400 - i * 26.0), driver.now);
        driver.engine.pointerMove(b, Offset(150, 405 - i * 26.0), driver.now);
      }
      driver.up(b, const Offset(150, 145));
      driver.up(a, const Offset(100, 140));

      driver.engine.tickMomentum(
        const Duration(milliseconds: 16),
        Duration.zero,
      );
      expect(driver.engine.isScrolling, isTrue);

      driver.down(const Offset(200, 300));

      expect(
        driver.engine.tickMomentum(
          const Duration(milliseconds: 32),
          const Duration(milliseconds: 16),
        ),
        isFalse,
        reason: 'a new touch must stop the coast',
      );
    });

    test('a fast two finger swipe scrolls further than a slow one', () {
      // Scroll acceleration: identical finger travel covers more of a document
      // when the swipe is quick, so a long page is not eight separate drags.
      Offset scrollWith({required Duration step}) {
        final driver = _Driver(
          settings: const TrackpadSettings(
            acceleration: AccelerationProfile.high,
          ),
        );
        final a = driver.down(const Offset(100, 400));
        final b = driver.down(const Offset(150, 405));

        for (var i = 1; i <= 14; i++) {
          driver.advance(step);
          driver.engine.pointerMove(a, Offset(100, 400 - i * 20.0), driver.now);
          driver.engine.pointerMove(b, Offset(150, 405 - i * 20.0), driver.now);
        }
        return driver.recorder.totalScroll;
      }

      final fast = scrollWith(step: const Duration(milliseconds: 5));
      final slow = scrollWith(step: const Duration(milliseconds: 45));

      expect(fast.dy.abs(), greaterThan(slow.dy.abs() * 1.2));
    });

    test(
      'with acceleration off, scroll speed does not change the distance',
      () {
        Offset scrollWith({required Duration step}) {
          final driver = _Driver(
            settings: const TrackpadSettings(
              acceleration: AccelerationProfile.off,
            ),
          );
          final a = driver.down(const Offset(100, 400));
          final b = driver.down(const Offset(150, 405));

          for (var i = 1; i <= 14; i++) {
            driver.advance(step);
            driver.engine.pointerMove(
              a,
              Offset(100, 400 - i * 20.0),
              driver.now,
            );
            driver.engine.pointerMove(
              b,
              Offset(150, 405 - i * 20.0),
              driver.now,
            );
          }
          return driver.recorder.totalScroll;
        }

        final fast = scrollWith(step: const Duration(milliseconds: 5));
        final slow = scrollWith(step: const Duration(milliseconds: 45));

        expect(fast.dy.abs(), closeTo(slow.dy.abs(), slow.dy.abs() * 0.1));
      },
    );
  });

  group('multi-finger gestures', () {
    test('three fingers swiping up fire a three finger swipe up', () {
      final driver = _Driver();
      final ids = [
        driver.down(const Offset(100, 400)),
        driver.down(const Offset(160, 400)),
        driver.down(const Offset(220, 400)),
      ];

      for (var i = 1; i <= 10; i++) {
        driver.advance(const Duration(milliseconds: 10));
        for (var j = 0; j < ids.length; j++) {
          driver.engine.pointerMove(
            ids[j],
            Offset(100.0 + j * 60, 400 - i * 12.0),
            driver.now,
          );
        }
      }

      expect(driver.recorder.gestures, [(GestureKind.swipeUp, 3)]);
    });

    test('four fingers are reported as four fingers', () {
      final driver = _Driver();
      final ids = [
        driver.down(const Offset(80, 400)),
        driver.down(const Offset(140, 400)),
        driver.down(const Offset(200, 400)),
        driver.down(const Offset(260, 400)),
      ];

      for (var i = 1; i <= 10; i++) {
        driver.advance(const Duration(milliseconds: 10));
        for (var j = 0; j < ids.length; j++) {
          driver.engine.pointerMove(
            ids[j],
            Offset(80.0 + j * 60 + i * 12.0, 400),
            driver.now,
          );
        }
      }

      expect(driver.recorder.gestures, [(GestureKind.swipeRight, 4)]);
    });

    test('a long swipe fires exactly one gesture', () {
      // Otherwise a single swipe would page through four virtual desktops.
      final driver = _Driver();
      final ids = [
        driver.down(const Offset(100, 500)),
        driver.down(const Offset(160, 500)),
        driver.down(const Offset(220, 500)),
      ];

      for (var i = 1; i <= 40; i++) {
        driver.advance(const Duration(milliseconds: 8));
        for (var j = 0; j < ids.length; j++) {
          driver.engine.pointerMove(
            ids[j],
            Offset(100.0 + j * 60, 500 - i * 12.0),
            driver.now,
          );
        }
      }

      expect(driver.recorder.gestures, hasLength(1));
    });

    test('an ambiguous diagonal fires nothing', () {
      // Guessing wrong here switches the user's virtual desktop, so a genuinely
      // 45-degree swipe should do nothing rather than pick a side.
      final driver = _Driver();
      final ids = [
        driver.down(const Offset(100, 400)),
        driver.down(const Offset(160, 400)),
        driver.down(const Offset(220, 400)),
      ];

      for (var i = 1; i <= 10; i++) {
        driver.advance(const Duration(milliseconds: 10));
        for (var j = 0; j < ids.length; j++) {
          driver.engine.pointerMove(
            ids[j],
            Offset(100.0 + j * 60 + i * 12.0, 400 - i * 12.0),
            driver.now,
          );
        }
      }

      expect(driver.recorder.gestures, isEmpty);
    });

    test('three fingers never move the cursor or scroll', () {
      final driver = _Driver();
      final ids = [
        driver.down(const Offset(100, 400)),
        driver.down(const Offset(160, 400)),
        driver.down(const Offset(220, 400)),
      ];

      for (var i = 1; i <= 10; i++) {
        driver.advance(const Duration(milliseconds: 10));
        for (var j = 0; j < ids.length; j++) {
          driver.engine.pointerMove(
            ids[j],
            Offset(100.0 + j * 60, 400 - i * 12.0),
            driver.now,
          );
        }
      }

      expect(driver.recorder.moves, isEmpty);
      expect(driver.recorder.scrolls, isEmpty);
    });
  });

  group('acceleration', () {
    test(
      'a fast flick travels further than a slow drag of the same distance',
      () {
        // The whole point of acceleration: identical finger travel produces more
        // cursor travel when done quickly.
        Offset travelWith({required Duration step}) {
          final driver = _Driver(
            settings: const TrackpadSettings(
              acceleration: AccelerationProfile.high,
            ),
          );
          final id = driver.down(const Offset(100, 300));
          for (var i = 1; i <= 20; i++) {
            driver.move(id, Offset(100 + i * 14.0, 300), step: step);
          }
          driver.up(id, const Offset(380, 300));
          return driver.recorder.totalMove;
        }

        final fast = travelWith(step: const Duration(milliseconds: 5));
        final slow = travelWith(step: const Duration(milliseconds: 40));

        expect(fast.dx, greaterThan(slow.dx * 1.3));
      },
    );

    test('with acceleration off, speed does not change the distance', () {
      Offset travelWith({required Duration step}) {
        final driver = _Driver(
          settings: const TrackpadSettings(
            acceleration: AccelerationProfile.off,
          ),
        );
        final id = driver.down(const Offset(100, 300));
        for (var i = 1; i <= 20; i++) {
          driver.move(id, Offset(100 + i * 14.0, 300), step: step);
        }
        driver.up(id, const Offset(380, 300));
        return driver.recorder.totalMove;
      }

      final fast = travelWith(step: const Duration(milliseconds: 5));
      final slow = travelWith(step: const Duration(milliseconds: 40));

      // Both should land near the raw finger travel, minus the slop the gesture
      // spent deciding it was a movement at all.
      expect(fast.dx, closeTo(slow.dx, slow.dx * 0.12));
    });

    test('sensitivity scales cursor travel', () {
      Offset travelWith(double sensitivity) {
        final driver = _Driver(
          settings: TrackpadSettings(
            cursorSensitivity: sensitivity,
            acceleration: AccelerationProfile.off,
          ),
        );
        final id = driver.down(const Offset(100, 300));
        for (var i = 1; i <= 20; i++) {
          driver.move(id, Offset(100 + i * 14.0, 300));
        }
        driver.up(id, const Offset(380, 300));
        return driver.recorder.totalMove;
      }

      expect(travelWith(2.0).dx, greaterThan(travelWith(0.5).dx * 2.5));
    });

    test('slow deliberate movement stays close to one to one', () {
      // The precision zone. Without it, fine positioning on a small target is
      // impossible no matter what the sensitivity is set to.
      final driver = _Driver(
        settings: const TrackpadSettings(
          acceleration: AccelerationProfile.high,
        ),
      );

      final id = driver.down(const Offset(100, 300));
      // Past the slop first, so the measurement covers only the slow part.
      driver.dragTo(id, const Offset(100, 300), const Offset(130, 300));
      driver.recorder.moves.clear();

      for (var i = 1; i <= 30; i++) {
        driver.move(
          id,
          Offset(130 + i * 0.9, 300),
          step: const Duration(milliseconds: 40),
        );
      }

      // 27px of very slow finger travel should be roughly 27px of cursor.
      expect(driver.recorder.totalMove.dx, closeTo(27, 8));
    });
  });

  group('robustness', () {
    test('an unknown pointer id is ignored', () {
      final driver = _Driver();
      driver.engine.pointerMove(999, const Offset(50, 50), driver.now);
      driver.engine.pointerUp(999, const Offset(50, 50), driver.now);

      expect(driver.recorder.moves, isEmpty);
      expect(driver.recorder.buttons, isEmpty);
    });

    test('a second finger does not make the cursor jump to it', () {
      final driver = _Driver();
      final a = driver.down(const Offset(100, 100));
      driver.dragTo(a, const Offset(100, 100), const Offset(160, 100));
      driver.recorder.moves.clear();

      // A second finger lands far away. If the engine followed the centroid or
      // switched primary pointer, the cursor would leap across the screen.
      driver.down(const Offset(600, 600));
      driver.advance(const Duration(milliseconds: 8));

      expect(driver.recorder.moves, isEmpty);
    });

    test('settings can change mid-gesture without breaking it', () {
      final driver = _Driver();
      final id = driver.down(const Offset(100, 100));
      driver.dragTo(id, const Offset(100, 100), const Offset(180, 100));

      driver.engine.settings = const TrackpadSettings(cursorSensitivity: 2.5);
      driver.dragTo(id, const Offset(180, 100), const Offset(260, 100));

      driver.up(id, const Offset(260, 100));
      expect(driver.recorder.moves, isNotEmpty);
    });

    test(
      'a gesture interrupted by settings change still releases the drag',
      () {
        final driver = _Driver(
          settings: const TrackpadSettings(
            longPressAction: LongPressAction.dragLock,
          ),
        );
        final id = driver.down(const Offset(100, 100));
        driver.engine.longPressElapsed();
        driver.engine.settings = const TrackpadSettings();
        driver.up(id, const Offset(100, 100));

        expect(driver.engine.isDragging, isFalse);
      },
    );

    test('the on-screen buttons emit clicks', () {
      final driver = _Driver();
      driver.engine.triggerButton(MouseButton.left);
      driver.engine.triggerButton(MouseButton.right);

      expect(driver.recorder.buttons, [
        (MouseButton.left, ButtonAction.click),
        (MouseButton.right, ButtonAction.click),
      ]);
    });

    test('zero and negative time steps do not produce bad output', () {
      // Timestamps can repeat or go backwards across an app resume; the
      // pipeline must not divide by zero or emit a NaN into the wire format.
      final driver = _Driver();
      final id = driver.down(const Offset(100, 100));

      driver.engine.pointerMove(id, const Offset(200, 200), driver.now);
      driver.engine.pointerMove(id, const Offset(300, 300), driver.now - 5000);

      for (final move in driver.recorder.moves) {
        expect(move.dx.isFinite, isTrue);
        expect(move.dy.isFinite, isTrue);
      }
    });
  });
}
