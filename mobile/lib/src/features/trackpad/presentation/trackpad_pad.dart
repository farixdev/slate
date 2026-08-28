import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:slate_ui/slate_ui.dart';

import '../domain/gesture_engine.dart';
import 'trackpad_surface.dart';

/// The touch surface itself.
///
/// Uses [Listener] rather than a `GestureDetector`. A `GestureDetector` routes
/// through the gesture arena, which resolves one winner per pointer sequence
/// and adds a recognition delay before it does — neither of which suits a
/// trackpad, where several fingers must be tracked at once and the meaning of a
/// touch can change while it is still happening. `Listener` hands over raw
/// pointer events and lets [GestureEngine] do all the interpreting.
///
/// Three rules keep this fast, and they are the difference between a trackpad
/// that feels attached to the cursor and one that does not:
///
///  * A pointer event never calls `setState`. It mutates [visual], which only
///    the painter listens to.
///  * A pointer event never awaits anything. It reaches the socket
///    synchronously.
///  * The ticker only runs while something actually needs animating.
class TrackpadPad extends StatefulWidget {
  const TrackpadPad({
    required this.engine,
    required this.visual,
    required this.enabled,
    this.disabledMessage,
    super.key,
  });

  final GestureEngine engine;

  /// Owned by the parent, so a click from the buttons under the pad can ring
  /// the same surface without this widget exposing a controller.
  final SurfaceVisualState visual;

  /// False when there is no computer on the other end.
  final bool enabled;

  /// Shown over the inert surface, explaining why it does nothing.
  final Widget? disabledMessage;

  @override
  State<TrackpadPad> createState() => _TrackpadPadState();
}

class _TrackpadPadState extends State<TrackpadPad>
    with SingleTickerProviderStateMixin {
  /// Created eagerly rather than lazily.
  ///
  /// A `late final` ticker looks harmless until `dispose` is the first thing to
  /// touch it: creating a ticker reads `TickerMode` from the context, and doing
  /// that on an element that is already deactivated throws. Building it up
  /// front means it always exists by the time it has to be torn down.
  late final Ticker _ticker;

  Duration _lastTick = Duration.zero;

  Timer? _longPressTimer;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    // The parent can add a ripple at any time, so the ticker has to react to
    // the state changing rather than only to pointer events arriving here.
    widget.visual.addListener(_syncTicker);
  }

  @override
  void didUpdateWidget(TrackpadPad oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visual != widget.visual) {
      oldWidget.visual.removeListener(_syncTicker);
      widget.visual.addListener(_syncTicker);
    }
  }

  @override
  void dispose() {
    widget.visual.removeListener(_syncTicker);
    _longPressTimer?.cancel();
    // A Ticker asserts if it is disposed while still running, which is exactly
    // what happens when the user leaves the screen mid-gesture.
    if (_ticker.isActive) _ticker.stop();
    _ticker.dispose();
    super.dispose();
  }

  /// Starts the ticker if anything needs it, stops it when nothing does.
  ///
  /// A permanently running ticker would keep the app requesting frames while
  /// the user is not touching anything, which costs battery for no reason.
  void _syncTicker() {
    final needed = widget.visual.needsTicking || widget.engine.isScrolling;
    if (needed && !_ticker.isActive) {
      _lastTick = Duration.zero;
      _ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    widget.visual.tick(elapsed);
    widget.engine.tickMomentum(elapsed, _lastTick);
    _lastTick = elapsed;

    if (!widget.visual.needsTicking && !widget.engine.isScrolling) {
      _ticker.stop();
    }
  }

  /// A monotonic microsecond stamp for the engine.
  ///
  /// Taken from the event itself. Pointer timestamps come from the platform's
  /// own input clock, which is more accurate than reading a Dart clock after
  /// the event has already been dispatched and queued.
  int _stampOf(PointerEvent event) {
    final micros = event.timeStamp.inMicroseconds;
    return micros > 0 ? micros : DateTime.now().microsecondsSinceEpoch;
  }

  void _onPointerDown(PointerDownEvent event) {
    if (!widget.enabled) return;

    widget.engine.pointerDown(
      event.pointer,
      event.localPosition,
      _stampOf(event),
    );
    widget.visual.touchDown(event.pointer, event.localPosition);

    // The engine keeps no timers of its own so it stays testable; the long
    // press clock lives here instead and calls into it.
    _longPressTimer?.cancel();
    if (widget.engine.activePointerCount == 1) {
      _longPressTimer = Timer(
        GestureTuning.standard.longPressTimeout,
        widget.engine.longPressElapsed,
      );
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!widget.enabled) return;

    widget.engine.pointerMove(
      event.pointer,
      event.localPosition,
      _stampOf(event),
    );
    widget.visual.touchMove(
      event.pointer,
      event.localPosition,
      widget.engine.pointerSpeed,
    );
  }

  void _onPointerUp(PointerUpEvent event) {
    // Deliberately not gated on `enabled`, unlike down and move. The link can
    // drop while a finger is still on the glass, and refusing to process the
    // lift would strand that pointer in both the engine and the visual state —
    // leaving a phantom light on the pad and a ticker running forever.
    _longPressTimer?.cancel();
    _longPressTimer = null;

    widget.engine.pointerUp(
      event.pointer,
      event.localPosition,
      _stampOf(event),
    );
    widget.visual.touchUp(event.pointer);
    _syncTicker();
  }

  void _onPointerCancel(PointerCancelEvent event) {
    _longPressTimer?.cancel();
    _longPressTimer = null;

    widget.engine.pointerCancel(event.pointer);
    widget.visual.touchUp(event.pointer);
  }

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    return ListenableBuilder(
      listenable: widget.visual,
      // Only the drag border reacts to this rebuild. The surface itself is a
      // RepaintBoundary painted straight from the notifier, so touch movement
      // never re-runs this builder's child.
      builder: (context, child) => AnimatedContainer(
        duration: SlateMotion.fast,
        decoration: BoxDecoration(
          borderRadius: SlateRadius.allLg,
          border: Border.all(
            color: widget.visual.isDragging
                ? theme.colors.accentAlt
                : theme.colors.hairline,
            width: widget.visual.isDragging ? 1.6 : 1,
          ),
          boxShadow: theme.restingShadow,
        ),
        child: child,
      ),
      child: ClipRRect(
        borderRadius: SlateRadius.allLg,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerUp,
          onPointerCancel: _onPointerCancel,
          child: RepaintBoundary(
            child: CustomPaint(
              painter: TrackpadPainter(
                state: widget.visual,
                colors: theme.colors,
                enabled: widget.enabled,
                // Someone who gets motion sick from expanding rings has said
                // so at the system level; there is no reason to make them say
                // it again here.
                reduceMotion: MediaQuery.disableAnimationsOf(context),
              ),
              child: widget.enabled
                  ? const SizedBox.expand()
                  : Center(child: widget.disabledMessage),
            ),
          ),
        ),
      ),
    );
  }
}
