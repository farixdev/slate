import 'dart:ui' show PointMode;
import 'dart:typed_data';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:slate_ui/slate_ui.dart';

/// One live touch on the surface.
class SurfaceTouch {
  SurfaceTouch({required this.position, required this.strength});

  Offset position;

  /// 0 to 1, driven by finger speed. A fast finger leaves a brighter trail.
  double strength;
}

/// A tap ripple, expanding and fading.
class SurfaceRipple {
  SurfaceRipple({
    required this.position,
    required this.startedAt,
    this.strong = false,
  });

  /// Where it started. Null means the centre of the pad, which is what a click
  /// from the buttons underneath gets — there was no finger on the glass.
  final Offset? position;

  final Duration startedAt;

  /// Right clicks and gesture commits ring wider than a plain tap.
  final bool strong;
}

/// Everything the surface painter draws, outside the widget tree.
///
/// This is the crux of keeping the trackpad smooth. Touch positions change at
/// up to 120Hz, and routing that through `setState` would rebuild and re-layout
/// the widget subtree on every single sample — the exact "expensive work inside
/// touch callbacks" that turns a trackpad into a slideshow.
///
/// Instead the visual state lives in this [ChangeNotifier], the painter listens
/// to it via `CustomPainter.repaint`, and a touch move triggers a repaint of one
/// layer and nothing else. No build, no layout, no widget allocation.
class SurfaceVisualState extends ChangeNotifier {
  final Map<int, SurfaceTouch> touches = {};
  final List<SurfaceRipple> ripples = [];

  Duration _now = Duration.zero;
  bool _isDragging = false;
  Offset? _lastTouch;

  Duration get now => _now;
  bool get isDragging => _isDragging;

  /// Where the most recent finger was, so a tap ripples where it happened
  /// rather than at some fixed point.
  Offset? get lastTouch => _lastTouch;

  /// True while anything needs animating, so the owner can idle its ticker
  /// rather than burn a frame callback on a static screen.
  bool get needsTicking => ripples.isNotEmpty || touches.isNotEmpty;

  Size? _gridSize;
  Float32List? _gridPoints;

  /// The grid's dot positions for a given surface size.
  ///
  /// Built once per size and kept, because the alternative is laying out a few
  /// hundred points inside `paint()` on every frame — and `paint()` runs on the
  /// same thread that is delivering pointer events. Anything expensive here
  /// turns directly into cursor lag, which is the one thing this surface cannot
  /// afford.
  Float32List gridPoints(Size size) {
    final cached = _gridPoints;
    if (cached != null && _gridSize == size) return cached;

    const spacing = 26.0;
    final columns = (size.width / spacing).floor();
    final rows = (size.height / spacing).floor();
    if (columns < 2 || rows < 2) {
      _gridSize = size;
      return _gridPoints = Float32List(0);
    }

    // Centred, so the margin is even on both sides rather than all collecting
    // at the right and bottom edges.
    final offsetX = (size.width - (columns - 1) * spacing) / 2;
    final offsetY = (size.height - (rows - 1) * spacing) / 2;

    final points = Float32List(columns * rows * 2);
    var i = 0;
    for (var row = 0; row < rows; row++) {
      for (var column = 0; column < columns; column++) {
        points[i++] = offsetX + column * spacing;
        points[i++] = offsetY + row * spacing;
      }
    }

    _gridSize = size;
    return _gridPoints = points;
  }

  void touchDown(int pointer, Offset position) {
    touches[pointer] = SurfaceTouch(position: position, strength: 0.55);
    _lastTouch = position;
    notifyListeners();
  }

  void touchMove(int pointer, Offset position, double speed) {
    final touch = touches[pointer];
    if (touch == null) return;

    touch.position = position;
    _lastTouch = position;
    // Ease toward the speed-derived brightness rather than snapping to it, so
    // the light swells and settles instead of flickering sample to sample.
    final target = 0.5 + (speed / 2600).clamp(0.0, 0.5);
    touch.strength += (target - touch.strength) * 0.25;
    notifyListeners();
  }

  void touchUp(int pointer) {
    if (touches.remove(pointer) != null) notifyListeners();
  }

  void clearTouches() {
    if (touches.isEmpty) return;
    touches.clear();
    notifyListeners();
  }

  /// Rings the surface. With no [at], it rings wherever the last finger was,
  /// falling back to the centre when the click came from a button rather than
  /// from the glass.
  void addRipple({Offset? at, bool strong = false}) {
    ripples.add(
      SurfaceRipple(
        position: at ?? _lastTouch,
        startedAt: _now,
        strong: strong,
      ),
    );
    notifyListeners();
  }

  void setDragging(bool value) {
    if (_isDragging == value) return;
    _isDragging = value;
    notifyListeners();
  }

  /// Advances the clock and retires finished ripples.
  void tick(Duration elapsed) {
    _now = elapsed;
    ripples.removeWhere(
      (ripple) => elapsed - ripple.startedAt > TrackpadPainter.rippleDuration,
    );
    notifyListeners();
  }
}

/// Paints the trackpad bed: the surface, the light under each finger, and tap
/// ripples.
///
/// The look aimed for is a sheet of smoked glass over a lit panel, rather than
/// a flat rectangle with a border. Three things do that work: a vertical
/// gradient so the surface has a direction to its light, a bright hairline
/// along the top edge where a real bevel would catch a highlight, and a
/// vignette so the middle sits forward of the corners.
class TrackpadPainter extends CustomPainter {
  TrackpadPainter({
    required this.state,
    required this.colors,
    required this.enabled,
    this.reduceMotion = false,
  }) : super(repaint: state);

  static const Duration rippleDuration = Duration(milliseconds: 520);

  final SurfaceVisualState state;
  final SlateColors colors;

  /// When false the surface is drawn inert, because there is nothing on the
  /// other end for a gesture to reach.
  final bool enabled;

  /// Honours the system's "reduce motion" setting.
  ///
  /// The expanding rings are the part that moves for its own sake, so they go.
  /// The light under the finger stays: it is not decoration but the only thing
  /// telling you the surface is registering your touch at all, and removing it
  /// would take away feedback from the people this setting exists to help.
  final bool reduceMotion;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final radius = RRect.fromRectAndRadius(bounds, SlateRadius.lg);

    canvas.save();
    canvas.clipRRect(radius);

    _paintBed(canvas, bounds);
    _paintGrid(canvas, size);
    if (enabled) {
      _paintTouchLight(canvas, bounds);
      if (!reduceMotion) _paintRipples(canvas, bounds);
    }
    _paintVignette(canvas, bounds);
    _paintBevel(canvas, size);

    canvas.restore();
  }


  /*
    The grid.

    Two batched draws, never one per dot. The whole grid goes out dim in a
    single `drawRawPoints`, and then only the handful of dots near a finger are
    collected into a second, brighter call. Both are one canvas op regardless of
    how many dots there are, and nothing here allocates a Paint, a Path or a
    shader per frame.

    The near-set is rebuilt each frame, which sounds like the expensive part and
    is not: it is a few dozen points out of a few hundred, and the loop is plain
    arithmetic over a Float32List.

    Brightening is additive rather than a blur. A MaskFilter or a saveLayer here
    would cost a full offscreen pass every frame on the raster thread, which is
    exactly the sort of thing that makes a trackpad feel slow.
  */
  void _paintGrid(Canvas canvas, Size size) {
    final points = state.gridPoints(size);
    if (points.isEmpty) return;

    final base = colors.textTertiary.withValues(
      alpha: enabled ? (colors.isDark ? 0.11 : 0.09) : 0.05,
    );

    canvas.drawRawPoints(
      PointMode.points,
      points,
      Paint()
        ..color = base
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round,
    );

    if (!enabled || state.touches.isEmpty) return;

    // How far a finger's influence reaches, and how many dots that can cover.
    const reach = 78.0;
    const reachSquared = reach * reach;

    final near = <double>[];
    for (var i = 0; i < points.length; i += 2) {
      final x = points[i];
      final y = points[i + 1];

      var closest = double.infinity;
      for (final touch in state.touches.values) {
        final dx = x - touch.position.dx;
        final dy = y - touch.position.dy;
        final distance = dx * dx + dy * dy;
        if (distance < closest) closest = distance;
      }

      if (closest < reachSquared) {
        near..add(x)..add(y);
      }
    }

    if (near.isEmpty) return;

    canvas.drawRawPoints(
      PointMode.points,
      Float32List.fromList(near),
      Paint()
        ..color = colors.accent.withValues(alpha: 0.5)
        ..strokeWidth = 2.8
        ..strokeCap = StrokeCap.round
        // Additive, so the dots gain light over the bed rather than being
        // painted on top of it as flat colour.
        ..blendMode = BlendMode.plus,
    );
  }

  void _paintBed(Canvas canvas, Rect bounds) {
    final base = colors.isDark ? colors.surfaceSunken : colors.surface;
    final top = Color.lerp(base, colors.surfaceRaised, 0.55)!;

    canvas.drawRect(
      bounds,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, base],
        ).createShader(bounds),
    );
  }

  void _paintTouchLight(Canvas canvas, Rect bounds) {
    if (state.touches.isEmpty) return;

    // Drag mode tints the light toward the accent, so the user can see the
    // surface is holding something without a label appearing over the pad.
    final tint = state.isDragging ? colors.accentAlt : colors.glow;
    final reach = bounds.shortestSide * 0.42;

    for (final touch in state.touches.values) {
      final strength = touch.strength.clamp(0.0, 1.0);
      canvas.drawCircle(
        touch.position,
        reach,
        Paint()
          ..shader =
              RadialGradient(
                colors: [
                  tint.withValues(alpha: 0.20 * strength),
                  tint.withValues(alpha: 0.09 * strength),
                  tint.withValues(alpha: 0),
                ],
                stops: const [0, 0.4, 1],
              ).createShader(
                Rect.fromCircle(center: touch.position, radius: reach),
              ),
      );
    }
  }

  void _paintRipples(Canvas canvas, Rect bounds) {
    for (final ripple in state.ripples) {
      final elapsed = state.now - ripple.startedAt;
      final progress = (elapsed.inMicroseconds / rippleDuration.inMicroseconds)
          .clamp(0.0, 1.0);

      // Decelerating expansion: the ring leaps out and then eases to a stop,
      // which reads as an impact rather than as a growing circle.
      final eased = 1 - math.pow(1 - progress, 2.6).toDouble();
      final radius = (ripple.strong ? 96.0 : 62.0) * eased;
      final opacity = (1 - progress) * (ripple.strong ? 0.5 : 0.34);
      if (opacity <= 0.01) continue;

      canvas.drawCircle(
        ripple.position ?? bounds.center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6 * (1 - progress * 0.5)
          ..color = (ripple.strong ? colors.accentAlt : colors.accent)
              .withValues(alpha: opacity),
      );
    }
  }

  void _paintVignette(Canvas canvas, Rect bounds) {
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = RadialGradient(
          radius: 0.95,
          colors: [
            const Color(0x00000000),
            colors.shadow.withValues(alpha: colors.isDark ? 0.30 : 0.045),
          ],
          stops: const [0.55, 1],
        ).createShader(bounds),
    );
  }

  /// The highlight along the top edge, where a real bevel would catch light.
  void _paintBevel(Canvas canvas, Size size) {
    final highlight = colors.isDark
        ? Colors.white.withValues(alpha: 0.055)
        : Colors.white.withValues(alpha: 0.85);

    canvas.drawLine(
      const Offset(20, 0.75),
      Offset(size.width - 20, 0.75),
      Paint()
        ..strokeWidth = 1.5
        ..shader = LinearGradient(
          colors: [
            highlight.withValues(alpha: 0),
            highlight,
            highlight.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromLTWH(20, 0, size.width - 40, 2)),
    );
  }

  @override
  bool shouldRepaint(TrackpadPainter oldDelegate) =>
      oldDelegate.reduceMotion != reduceMotion ||
      oldDelegate.colors != colors || oldDelegate.enabled != enabled;
}
