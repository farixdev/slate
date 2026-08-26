import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:slate_ui/slate_ui.dart';

/// Tells the art on a page whether it is the one being looked at.
///
/// A `PageView` keeps neighbouring pages alive, so without this every piece of
/// art would animate at once and the app would be requesting frames for three
/// screens nobody can see.
class OnboardingArtScope extends InheritedWidget {
  const OnboardingArtScope({
    required this.isActive,
    required super.child,
    super.key,
  });

  final bool isActive;

  static bool of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<OnboardingArtScope>()
          ?.isActive ??
      true;

  @override
  bool updateShouldNotify(OnboardingArtScope oldWidget) =>
      oldWidget.isActive != isActive;
}

/// Base for the animated illustrations.
///
/// Everything is drawn with a `CustomPainter` rather than shipped as an image
/// or a Lottie file: it is resolution independent, it weighs nothing, and it
/// picks up the user's accent colour so the introduction already looks like the
/// app they are about to use.
abstract class _AnimatedArt extends StatefulWidget {
  const _AnimatedArt({required this.period, super.key});

  final Duration period;

  CustomPainter buildPainter(double progress, SlateThemeData theme);

  @override
  State<_AnimatedArt> createState() => _AnimatedArtState();
}

class _AnimatedArtState extends State<_AnimatedArt>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.period,
  );

  bool _wasActive = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);
    final isActive = OnboardingArtScope.of(context);

    if (isActive != _wasActive) {
      _wasActive = isActive;
      if (isActive) {
        _controller.repeat();
      } else {
        _controller.stop();
      }
    }

    return SizedBox(
      width: 260,
      height: 220,
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => CustomPaint(
            painter: widget.buildPainter(_controller.value, theme),
            size: const Size(260, 220),
          ),
        ),
      ),
    );
  }
}

/// A phone with a finger on it, and a cursor moving on a screen beside it.
class CursorArt extends _AnimatedArt {
  const CursorArt({super.key}) : super(period: const Duration(seconds: 4));

  @override
  CustomPainter buildPainter(double progress, SlateThemeData theme) =>
      _CursorPainter(progress, theme);
}

class _CursorPainter extends CustomPainter {
  const _CursorPainter(this.progress, this.theme);

  final double progress;
  final SlateThemeData theme;

  @override
  void paint(Canvas canvas, Size size) {
    final colors = theme.colors;

    // The monitor.
    final screen = Rect.fromLTWH(size.width * 0.28, 10, size.width * 0.7, 118);
    _panel(canvas, screen, colors, radius: 12);

    // The phone, overlapping the monitor so the two read as one system.
    final phone = Rect.fromLTWH(6, 62, 96, 146);
    _panel(canvas, phone, colors, radius: 16, raised: true);

    // The finger traces a slow figure that never quite repeats, so it reads as
    // a hand rather than as a loop.
    final angle = progress * math.pi * 2;
    final touch = Offset(
      phone.center.dx + math.sin(angle) * 26,
      phone.center.dy + math.sin(angle * 2) * 34,
    );

    canvas.drawCircle(
      touch,
      34,
      Paint()
        ..shader = RadialGradient(
          colors: [
            colors.accent.withValues(alpha: 0.30),
            colors.accent.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: touch, radius: 34)),
    );
    canvas.drawCircle(touch, 9, Paint()..color = colors.accent);

    // The cursor mirrors the finger, scaled up onto the monitor. That mapping
    // is the entire product in one picture.
    final cursor = Offset(
      screen.center.dx + math.sin(angle) * 74,
      screen.center.dy + math.sin(angle * 2) * 34,
    );
    _cursor(canvas, cursor, colors.textPrimary);
  }

  @override
  bool shouldRepaint(_CursorPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

/// A phone and a PC with packets travelling between them.
class LinkArt extends _AnimatedArt {
  const LinkArt({super.key}) : super(period: const Duration(seconds: 3));

  @override
  CustomPainter buildPainter(double progress, SlateThemeData theme) =>
      _LinkPainter(progress, theme);
}

class _LinkPainter extends CustomPainter {
  const _LinkPainter(this.progress, this.theme);

  final double progress;
  final SlateThemeData theme;

  @override
  void paint(Canvas canvas, Size size) {
    final colors = theme.colors;

    final phone = Rect.fromLTWH(10, 66, 74, 116);
    final pc = Rect.fromLTWH(size.width - 128, 46, 118, 96);
    _panel(canvas, phone, colors, radius: 14, raised: true);
    _panel(canvas, pc, colors, radius: 12);

    final start = Offset(phone.right + 6, phone.center.dy - 16);
    final end = Offset(pc.left - 6, pc.center.dy + 14);

    // A dashed guide, so the packets have a visible road to travel.
    final path = Path()
      ..moveTo(start.dx, start.dy)
      ..cubicTo(
        start.dx + 50,
        start.dy - 40,
        end.dx - 50,
        end.dy + 40,
        end.dx,
        end.dy,
      );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = colors.hairlineStrong,
    );

    // Three packets spaced along the path, showing a stream rather than a
    // single request.
    final metric = path.computeMetrics().first;
    for (var i = 0; i < 3; i++) {
      final t = (progress + i / 3) % 1;
      final position = metric.getTangentForOffset(metric.length * t)?.position;
      if (position == null) continue;

      canvas.drawCircle(
        position,
        4.5,
        Paint()..color = colors.accentAlt.withValues(alpha: 1 - t * 0.55),
      );
    }
  }

  @override
  bool shouldRepaint(_LinkPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

/// A slow stroke and a fast flick, side by side.
class MotionArt extends _AnimatedArt {
  const MotionArt({super.key}) : super(period: const Duration(seconds: 4));

  @override
  CustomPainter buildPainter(double progress, SlateThemeData theme) =>
      _MotionPainter(progress, theme);
}

class _MotionPainter extends CustomPainter {
  const _MotionPainter(this.progress, this.theme);

  final double progress;
  final SlateThemeData theme;

  @override
  void paint(Canvas canvas, Size size) {
    final colors = theme.colors;
    final pad = Rect.fromLTWH(20, 24, size.width - 40, size.height - 48);
    _panel(canvas, pad, colors, radius: 20, raised: true);

    // Two trails from the same finger travel: the slow one barely moves the
    // cursor, the fast one throws it across. Acceleration, drawn.
    for (var index = 0; index < 2; index++) {
      final isFast = index == 1;
      final y = pad.top + 58 + index * 62;
      final phase = (progress * (isFast ? 2 : 1)) % 1;
      final eased = isFast ? phase * phase : phase;
      final travel = pad.width * (isFast ? 0.72 : 0.26) * eased;

      canvas.drawLine(
        Offset(pad.left + 30, y),
        Offset(pad.left + 30 + travel, y),
        Paint()
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..shader =
              LinearGradient(
                colors: [
                  (isFast ? colors.accentAlt : colors.accent).withValues(
                    alpha: 0,
                  ),
                  isFast ? colors.accentAlt : colors.accent,
                ],
              ).createShader(
                Rect.fromLTWH(pad.left + 30, y - 2, math.max(travel, 1), 4),
              ),
      );
      canvas.drawCircle(
        Offset(pad.left + 30 + travel, y),
        6,
        Paint()..color = isFast ? colors.accentAlt : colors.accent,
      );
    }
  }

  @override
  bool shouldRepaint(_MotionPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

/// Three fingers landing and swiping.
class GestureArt extends _AnimatedArt {
  const GestureArt({super.key}) : super(period: const Duration(seconds: 3));

  @override
  CustomPainter buildPainter(double progress, SlateThemeData theme) =>
      _GesturePainter(progress, theme);
}

class _GesturePainter extends CustomPainter {
  const _GesturePainter(this.progress, this.theme);

  final double progress;
  final SlateThemeData theme;

  @override
  void paint(Canvas canvas, Size size) {
    final colors = theme.colors;
    final pad = Rect.fromLTWH(20, 24, size.width - 40, size.height - 48);
    _panel(canvas, pad, colors, radius: 20, raised: true);

    // Fingers rise, hold, then fade — a beat of stillness at the top so the
    // gesture reads as intentional rather than as a twitch.
    final phase = Curves.easeInOutCubic.transform(
      (progress * 1.6).clamp(0.0, 1.0),
    );
    final lift = 46 * phase;
    final fade = progress > 0.8 ? (1 - progress) / 0.2 : 1.0;

    for (var i = 0; i < 3; i++) {
      final centre = Offset(
        pad.center.dx + (i - 1) * 44,
        pad.center.dy + 34 - lift,
      );

      canvas.drawCircle(
        centre,
        26,
        Paint()
          ..shader = RadialGradient(
            colors: [
              colors.accent.withValues(alpha: 0.24 * fade),
              colors.accent.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: centre, radius: 26)),
      );
      canvas.drawCircle(
        centre,
        8,
        Paint()..color = colors.accent.withValues(alpha: fade),
      );

      // A trail behind each finger showing where it came from.
      canvas.drawLine(
        Offset(centre.dx, centre.dy + lift * 0.75),
        Offset(centre.dx, centre.dy + 8),
        Paint()
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..color = colors.accent.withValues(alpha: 0.22 * fade),
      );
    }
  }

  @override
  bool shouldRepaint(_GesturePainter oldDelegate) =>
      oldDelegate.progress != progress;
}

/// Draws one of the device panels the illustrations are built from.
void _panel(
  Canvas canvas,
  Rect rect,
  SlateColors colors, {
  required double radius,
  bool raised = false,
}) {
  final shape = RRect.fromRectAndRadius(rect, Radius.circular(radius));

  canvas.drawRRect(
    shape,
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          raised ? colors.surfaceRaised : colors.surface,
          colors.surfaceSunken,
        ],
      ).createShader(rect),
  );
  canvas.drawRRect(
    shape,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = colors.hairline,
  );
}

/// The familiar arrow pointer.
void _cursor(Canvas canvas, Offset tip, Color color) {
  final path = Path()
    ..moveTo(tip.dx, tip.dy)
    ..lineTo(tip.dx, tip.dy + 17)
    ..lineTo(tip.dx + 4.4, tip.dy + 13)
    ..lineTo(tip.dx + 7.4, tip.dy + 19.4)
    ..lineTo(tip.dx + 10.4, tip.dy + 18)
    ..lineTo(tip.dx + 7.4, tip.dy + 11.8)
    ..lineTo(tip.dx + 12.6, tip.dy + 11.4)
    ..close();

  canvas
    ..drawPath(
      path,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.28)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    )
    ..drawPath(path, Paint()..color = color)
    ..drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Colors.black.withValues(alpha: 0.35),
    );
}
