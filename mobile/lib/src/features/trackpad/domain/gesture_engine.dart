import 'dart:math' as math;
import 'dart:ui';

import 'package:slate_protocol/slate_protocol.dart';

import 'pointer_dynamics.dart';
import 'scroll_dynamics.dart';

/// Timings and distances that define how the gestures feel.
///
/// Grouped into one object so they can be tuned in one place and overridden
/// wholesale in a test, rather than being scattered as magic numbers through
/// the state machine.
class GestureTuning {
  const GestureTuning({
    this.tapSlop = 12,
    this.tapTimeout = const Duration(milliseconds: 260),
    this.doubleTapWindow = const Duration(milliseconds: 300),
    this.doubleTapSlop = 40,
    this.longPressTimeout = const Duration(milliseconds: 480),
    this.multiFingerThreshold = 55,
  });

  static const GestureTuning standard = GestureTuning();

  /// How far a finger may travel and still count as a tap.
  ///
  /// Generous by desktop standards because a finger pivots slightly as it
  /// lifts; too small a value turns ordinary taps into one-pixel drags.
  final double tapSlop;

  /// Longest a finger may stay down and still count as a tap.
  final Duration tapTimeout;

  /// How soon after a tap a second tap counts as a double tap.
  final Duration doubleTapWindow;

  /// How near the first tap the second must land.
  final double doubleTapSlop;

  /// How long a still finger must stay down to trigger the long press action.
  final Duration longPressTimeout;

  /// Centroid travel needed before a three or four finger swipe fires.
  final double multiFingerThreshold;
}

/// Haptic strengths the engine asks for.
///
/// The engine names the *feeling* rather than calling a platform API, so it
/// stays testable and so the haptics setting can silence everything in one
/// place.
enum HapticCue {
  /// A tap landed.
  light,

  /// A right click, or a drag latching.
  medium,

  /// A long press or a multi-finger gesture committed.
  heavy,

  /// A soft tick as a state changes.
  selection,
}

/// What the engine emits. The owner wires these to the network and to haptics.
///
/// Callbacks rather than a stream: a stream adds a microtask hop between the
/// touch event and the socket write, and at 120Hz that hop is measurable. These
/// are invoked synchronously from inside the pointer handler.
class GestureCallbacks {
  const GestureCallbacks({
    required this.onCursorMove,
    required this.onButton,
    required this.onScroll,
    required this.onScrollEnd,
    required this.onGesture,
    required this.onHaptic,
    this.onDragChanged,
  });

  final void Function(double dx, double dy) onCursorMove;
  final void Function(MouseButton button, ButtonAction action) onButton;
  final void Function(double dx, double dy, int flags) onScroll;
  final void Function() onScrollEnd;
  final void Function(GestureKind kind, int fingers) onGesture;
  final void Function(HapticCue cue) onHaptic;

  /// Notifies the UI that a drag latched or released, so the surface can show
  /// it. Purely presentational.
  final void Function(bool isDragging)? onDragChanged;
}

/// What the current touch has been resolved to be.
enum _Phase {
  /// Nothing down.
  idle,

  /// One finger down, could still be a tap, a drag, or a long press.
  undecided,

  /// One finger, committed to moving the cursor.
  moving,

  /// Left button held; movement drags.
  dragging,

  /// Two fingers down, could still be a right click.
  twoFingerUndecided,

  /// Two fingers, committed to scrolling.
  scrolling,

  /// Three or more fingers down, waiting for a swipe direction.
  multiFinger,

  /// The gesture has already fired; ignore everything until release.
  spent,
}

/// The trackpad gesture recogniser.
///
/// Deliberately not built from Flutter's gesture arena. The arena is designed
/// for widgets competing over a gesture and introduces both delay and
/// all-or-nothing ownership; a trackpad instead needs continuous interpretation
/// of every pointer, with the freedom to change its mind about what a touch is
/// while it is still happening. So this consumes raw pointer events directly
/// and keeps the whole interpretation in one explicit state machine.
///
/// It is pure Dart with no widget dependency, which means every gesture in the
/// product can be verified in a unit test by feeding synthetic pointer events.
class GestureEngine {
  GestureEngine({
    required GestureCallbacks callbacks,
    TrackpadSettings settings = TrackpadSettings.defaults,
    GestureTuning tuning = GestureTuning.standard,
  }) : _callbacks = callbacks,
       _settings = settings,
       _tuning = tuning,
       _pointer = PointerDynamics(settings: settings),
       _scroll = ScrollDynamics(settings: settings);

  final GestureCallbacks _callbacks;
  final GestureTuning _tuning;

  TrackpadSettings _settings;
  final PointerDynamics _pointer;
  final ScrollDynamics _scroll;

  _Phase _phase = _Phase.idle;

  /// Live pointers, keyed by pointer id, in the order they went down.
  final Map<int, Offset> _pointers = {};
  final List<int> _pointerOrder = [];

  /// Where and when the current gesture started.
  Offset _originPosition = Offset.zero;
  int _originMicros = 0;

  /// The finger the cursor is following. Fixed at touch-down so a second finger
  /// landing cannot make the cursor jump to it.
  int? _primaryPointer;

  /// Centroid of the two scrolling fingers on the previous sample.
  Offset _lastCentroid = Offset.zero;
  int _lastCentroidMicros = 0;

  /// Start of a multi-finger swipe, for measuring its travel.
  Offset _multiFingerOrigin = Offset.zero;

  /// When and where the last completed tap happened, for double-tap detection.
  int _lastTapMicros = 0;
  Offset _lastTapPosition = Offset.zero;

  /// True once this touch has been recognised as the second tap of a pair.
  bool _isSecondTap = false;

  /// Set when the long press timer has fired for the current touch.
  bool _longPressFired = false;

  /// True while the left button is held for a drag.
  bool _dragLatched = false;

  bool get isDragging => _dragLatched;

  bool get isScrolling => _phase == _Phase.scrolling || _scroll.isCoasting;

  int get activePointerCount => _pointers.length;

  /// Finger speed of the last cursor sample, for the surface's light effect.
  double get pointerSpeed => _pointer.lastSpeed;

  TrackpadSettings get settings => _settings;

  set settings(TrackpadSettings value) {
    _settings = value;
    _pointer.settings = value;
    _scroll.settings = value;
  }

  /// A finger touched down.
  void pointerDown(int pointerId, Offset position, int timestampMicros) {
    // Any touch catches a coasting scroll, exactly like grabbing a spinning
    // wheel. Done before anything else so the catch feels immediate.
    if (_scroll.isCoasting) {
      _scroll.stop();
      _callbacks.onScrollEnd();
    }

    _pointers[pointerId] = position;
    _pointerOrder.add(pointerId);

    switch (_pointers.length) {
      case 1:
        _beginSingleFinger(pointerId, position, timestampMicros);
      case 2:
        _beginTwoFingers(position, timestampMicros);
      default:
        _beginMultiFinger(timestampMicros);
    }
  }

  void _beginSingleFinger(int pointerId, Offset position, int timestampMicros) {
    _primaryPointer = pointerId;
    _originPosition = position;
    _originMicros = timestampMicros;
    _longPressFired = false;

    // A second touch that lands soon enough and close enough to the last tap is
    // the start of a tap-and-drag: tap, then tap-and-hold to pick the thing up.
    // It is how every modern trackpad works and it is the only way to drag
    // without a physical button.
    _isSecondTap =
        _settings.tapToClick &&
        _lastTapMicros != 0 &&
        (timestampMicros - _lastTapMicros) <=
            _tuning.doubleTapWindow.inMicroseconds &&
        (position - _lastTapPosition).distance <= _tuning.doubleTapSlop;

    _pointer.begin(position, timestampMicros);
    _phase = _Phase.undecided;
  }

  void _beginTwoFingers(Offset position, int timestampMicros) {
    // Whatever the first finger was doing is now a two-finger gesture. A drag
    // already in progress is left latched on purpose: dragging with one finger
    // and scrolling with a second is a real workflow.
    if (_phase == _Phase.moving || _phase == _Phase.undecided) {
      _pointer.end();
    }

    _originPosition = position;
    _originMicros = timestampMicros;
    _lastCentroid = _centroid();
    _lastCentroidMicros = timestampMicros;
    _scroll.begin();
    _phase = _Phase.twoFingerUndecided;
  }

  void _beginMultiFinger(int timestampMicros) {
    if (_phase == _Phase.scrolling) _endScroll();

    _multiFingerOrigin = _centroid();
    _originMicros = timestampMicros;
    _phase = _Phase.multiFinger;
  }

  /// A finger moved.
  void pointerMove(int pointerId, Offset position, int timestampMicros) {
    if (!_pointers.containsKey(pointerId)) return;
    _pointers[pointerId] = position;

    switch (_phase) {
      case _Phase.undecided:
        _updateUndecided(pointerId, position, timestampMicros);
      case _Phase.moving || _Phase.dragging:
        _updateCursor(pointerId, position, timestampMicros);
      case _Phase.twoFingerUndecided:
        _updateTwoFingerUndecided(timestampMicros);
      case _Phase.scrolling:
        _updateScroll(timestampMicros);
      case _Phase.multiFinger:
        _updateMultiFinger();
      case _Phase.idle || _Phase.spent:
        break;
    }
  }

  void _updateUndecided(int pointerId, Offset position, int timestampMicros) {
    if (pointerId != _primaryPointer) return;

    final travelled = (position - _originPosition).distance;
    if (travelled <= _tuning.tapSlop) {
      // Still inside the slop circle. Feed the filter anyway so that when the
      // finger does commit to moving, the filter is already warmed up and the
      // first real movement is not smoothed into mush.
      _pointer.update(position, timestampMicros);
      return;
    }

    if (_isSecondTap) {
      // Tap, then hold and move: pick the object up.
      _latchDrag();
      _phase = _Phase.dragging;
    } else {
      _phase = _Phase.moving;
    }

    _updateCursor(pointerId, position, timestampMicros);
  }

  void _updateCursor(int pointerId, Offset position, int timestampMicros) {
    if (pointerId != _primaryPointer) return;

    final delta = _pointer.update(position, timestampMicros);
    if (delta == null) return;

    _callbacks.onCursorMove(delta.dx, delta.dy);
  }

  void _updateTwoFingerUndecided(int timestampMicros) {
    if (_pointers.length < 2) return;

    final centroid = _centroid();
    if ((centroid - _originPosition).distance <= ScrollDynamics.slop) return;

    _phase = _Phase.scrolling;
    // Reset the reference so the slop distance is not itself scrolled; without
    // this the content jumps by the threshold the moment scrolling starts.
    _lastCentroid = centroid;
    _lastCentroidMicros = timestampMicros;
    _updateScroll(timestampMicros);
  }

  void _updateScroll(int timestampMicros) {
    if (_pointers.length < 2) return;

    final centroid = _centroid();
    final delta = centroid - _lastCentroid;
    final dt = (timestampMicros - _lastCentroidMicros) / 1e6;
    _lastCentroid = centroid;
    _lastCentroidMicros = timestampMicros;

    final scroll = _scroll.update(delta, dt);
    if (scroll == null) return;

    _callbacks.onScroll(scroll.dx, scroll.dy, ScrollFlags.precise);
  }

  void _updateMultiFinger() {
    final travel = _centroid() - _multiFingerOrigin;
    if (travel.distance < _tuning.multiFingerThreshold) return;

    final kind = _directionOf(travel);
    if (kind == GestureKind.none) return;

    _callbacks.onGesture(kind, _pointers.length);
    _callbacks.onHaptic(HapticCue.heavy);
    // One gesture per touch. Without this, a long swipe would fire repeatedly
    // and switch through four virtual desktops.
    _phase = _Phase.spent;
  }

  /// A finger lifted.
  void pointerUp(int pointerId, Offset position, int timestampMicros) {
    final wasPrimary = pointerId == _primaryPointer;
    _pointers.remove(pointerId);
    _pointerOrder.remove(pointerId);

    switch (_phase) {
      case _Phase.undecided:
        if (wasPrimary) _resolveTap(position, timestampMicros);

      case _Phase.moving:
        if (wasPrimary) _pointer.end();

      case _Phase.dragging:
        if (wasPrimary) {
          _releaseDrag();
          _pointer.end();
        }

      case _Phase.twoFingerUndecided:
        // Both fingers went down and came up without travelling: a right click.
        if (_settings.twoFingerTapRightClick &&
            (timestampMicros - _originMicros) <=
                _tuning.tapTimeout.inMicroseconds) {
          _callbacks.onButton(MouseButton.right, ButtonAction.click);
          _callbacks.onHaptic(HapticCue.medium);
        }
        _phase = _Phase.spent;

      case _Phase.scrolling:
        if (_pointers.length < 2) _endScroll();

      case _Phase.multiFinger:
        // Fingers are coming off a multi-finger gesture that never reached its
        // threshold. The origin centroid was measured with all of them down,
        // so continuing to compare against it would read the act of lifting as
        // a swipe and, say, switch the user's virtual desktop.
        _phase = _Phase.spent;

      case _Phase.spent || _Phase.idle:
        break;
    }

    if (_pointers.isEmpty) _resetToIdle();
  }

  void _resolveTap(Offset position, int timestampMicros) {
    _pointer.end();

    final heldFor = timestampMicros - _originMicros;
    final travelled = (position - _originPosition).distance;
    final isTap =
        heldFor <= _tuning.tapTimeout.inMicroseconds &&
        travelled <= _tuning.tapSlop;

    if (!isTap || !_settings.tapToClick) {
      _phase = _Phase.spent;
      return;
    }

    if (_isSecondTap) {
      _callbacks.onButton(MouseButton.left, ButtonAction.doubleClick);
      _callbacks.onHaptic(HapticCue.medium);
      // Cleared so a third tap starts a fresh pair rather than chaining.
      _lastTapMicros = 0;
    } else {
      _callbacks.onButton(MouseButton.left, ButtonAction.click);
      _callbacks.onHaptic(HapticCue.light);
      _lastTapMicros = timestampMicros;
      _lastTapPosition = position;
    }

    _phase = _Phase.spent;
  }

  /// A touch was cancelled by the system — an incoming call, a system gesture,
  /// the app going to the background.
  ///
  /// Everything is released. A cancelled drag that stayed latched would leave
  /// the desktop holding a mouse button with no finger on the glass.
  void pointerCancel(int pointerId) {
    _pointers.remove(pointerId);
    _pointerOrder.remove(pointerId);

    if (_pointers.isEmpty) {
      if (_dragLatched) _releaseDrag();
      if (_phase == _Phase.scrolling) _endScroll();
      _resetToIdle();
    }
  }

  /// Called on every frame while a scroll is coasting.
  ///
  /// Returns whether momentum is still running, so the owner can stop its
  /// ticker rather than burning a frame callback forever.
  bool tickMomentum(Duration elapsed, Duration previousElapsed) {
    if (!_scroll.isCoasting) return false;

    final dt = (elapsed - previousElapsed).inMicroseconds / 1e6;
    final step = _scroll.tickMomentum(dt);

    if (step == null) {
      if (!_scroll.isCoasting) {
        _callbacks.onScrollEnd();
        return false;
      }
      return true;
    }

    _callbacks.onScroll(
      step.dx,
      step.dy,
      ScrollFlags.precise | ScrollFlags.momentum,
    );
    return true;
  }

  /// Fires the configured long press action.
  ///
  /// Driven by a timer the owner starts on touch-down, rather than by the
  /// engine holding its own timer, so the engine stays free of `dart:async` and
  /// a test can trigger it deterministically instead of waiting half a second.
  void longPressElapsed() {
    if (_phase != _Phase.undecided || _longPressFired) return;
    _longPressFired = true;

    switch (_settings.longPressAction) {
      case LongPressAction.none:
        return;
      case LongPressAction.rightClick:
        _callbacks.onButton(MouseButton.right, ButtonAction.click);
        _callbacks.onHaptic(HapticCue.heavy);
        _phase = _Phase.spent;
      case LongPressAction.middleClick:
        _callbacks.onButton(MouseButton.middle, ButtonAction.click);
        _callbacks.onHaptic(HapticCue.heavy);
        _phase = _Phase.spent;
      case LongPressAction.dragLock:
        _latchDrag();
        _phase = _Phase.dragging;
    }
  }

  /// Explicit click, from the on-screen buttons under the surface.
  void triggerButton(MouseButton button) {
    _callbacks.onButton(button, ButtonAction.click);
    _callbacks.onHaptic(
      button == MouseButton.right ? HapticCue.medium : HapticCue.light,
    );
  }

  void _latchDrag() {
    if (_dragLatched) return;
    _dragLatched = true;
    _callbacks.onButton(MouseButton.left, ButtonAction.down);
    _callbacks.onHaptic(HapticCue.medium);
    _callbacks.onDragChanged?.call(true);
  }

  void _releaseDrag() {
    if (!_dragLatched) return;
    _dragLatched = false;
    _callbacks.onButton(MouseButton.left, ButtonAction.up);
    _callbacks.onHaptic(HapticCue.light);
    _callbacks.onDragChanged?.call(false);
  }

  void _endScroll() {
    if (_scroll.release()) {
      // Momentum takes over; the owner's ticker will drive it.
      _phase = _Phase.spent;
      return;
    }
    _callbacks.onScrollEnd();
    _phase = _Phase.spent;
  }

  void _resetToIdle() {
    // Every finger is off the glass, so nothing may still be held. The phase
    // is not a reliable guide here: a drag that was interrupted by a second
    // finger leaves via the two-finger or spent branch, never via `dragging`,
    // so releasing only in that branch would strand the button down.
    if (_dragLatched) _releaseDrag();

    _phase = _Phase.idle;
    _primaryPointer = null;
    _isSecondTap = false;
    _longPressFired = false;
    _pointer.end();
  }

  /// Releases everything held. Called when the link drops or the app is
  /// backgrounded mid-gesture.
  void abort() {
    if (_dragLatched) _releaseDrag();
    if (_scroll.isCoasting || _phase == _Phase.scrolling) {
      _scroll.stop();
      _callbacks.onScrollEnd();
    }
    _pointers.clear();
    _pointerOrder.clear();
    _resetToIdle();
  }

  Offset _centroid() {
    if (_pointers.isEmpty) return Offset.zero;

    var sumX = 0.0;
    var sumY = 0.0;
    for (final position in _pointers.values) {
      sumX += position.dx;
      sumY += position.dy;
    }
    return Offset(sumX / _pointers.length, sumY / _pointers.length);
  }

  /// Resolves a travel vector to the nearest cardinal direction.
  ///
  /// Requires the dominant axis to be clearly dominant; a diagonal that is
  /// genuinely ambiguous produces no gesture rather than an arbitrary guess,
  /// because guessing wrong here switches the user's virtual desktop.
  static GestureKind _directionOf(Offset travel) {
    final absX = travel.dx.abs();
    final absY = travel.dy.abs();

    if (math.max(absX, absY) < math.min(absX, absY) * 1.4) {
      return GestureKind.none;
    }

    if (absX > absY) {
      return travel.dx > 0 ? GestureKind.swipeRight : GestureKind.swipeLeft;
    }
    return travel.dy > 0 ? GestureKind.swipeDown : GestureKind.swipeUp;
  }
}
