import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../tokens/slate_metrics.dart';
import '../tokens/slate_theme.dart';

/// What a status indicator is currently saying.
enum SlateStatusTone { neutral, live, working, warning, bad }

/// A small state dot, with a slow halo when the state is live.
///
/// The halo only animates in [SlateStatusTone.live] and
/// [SlateStatusTone.working]. Animating it in every state would turn a status
/// indicator into decoration — the motion is the signal, so it has to be
/// reserved for the states that are actually in motion.
class SlateStatusDot extends StatefulWidget {
  const SlateStatusDot({
    this.tone = SlateStatusTone.neutral,
    this.size = 9,
    super.key,
  });

  final SlateStatusTone tone;
  final double size;

  @override
  State<SlateStatusDot> createState() => _SlateStatusDotState();
}

class _SlateStatusDotState extends State<SlateStatusDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: SlateMotion.ambient,
  );

  @override
  void initState() {
    super.initState();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(SlateStatusDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tone != widget.tone) _syncAnimation();
  }

  void _syncAnimation() {
    final shouldAnimate =
        widget.tone == SlateStatusTone.live ||
        widget.tone == SlateStatusTone.working;

    if (shouldAnimate && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!shouldAnimate && _controller.isAnimating) {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Color _colorFor(SlateThemeData theme) => switch (widget.tone) {
    SlateStatusTone.neutral => theme.colors.textTertiary,
    SlateStatusTone.live => theme.colors.success,
    SlateStatusTone.working => theme.colors.accent,
    SlateStatusTone.warning => theme.colors.warning,
    SlateStatusTone.bad => theme.colors.danger,
  };

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);
    final color = _colorFor(theme);
    final haloExtent = widget.size * 2.6;

    return SizedBox(
      width: haloExtent,
      height: haloExtent,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          // Two halos half a cycle apart, so the ring never fully disappears
          // and the pulse reads as continuous rather than as a blink.
          return Stack(
            alignment: Alignment.center,
            children: [
              for (final phase in const [0.0, 0.5])
                _Halo(
                  progress: (_controller.value + phase) % 1,
                  color: color,
                  maxExtent: haloExtent,
                  visible: _controller.isAnimating,
                ),
              child!,
            ],
          );
        },
        child: Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: color.withValues(alpha: 0.5),
                blurRadius: 8,
                spreadRadius: 1,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Halo extends StatelessWidget {
  const _Halo({
    required this.progress,
    required this.color,
    required this.maxExtent,
    required this.visible,
  });

  final double progress;
  final Color color;
  final double maxExtent;
  final bool visible;

  @override
  Widget build(BuildContext context) {
    if (!visible) return const SizedBox.shrink();

    final scale = 0.35 + progress * 0.65;
    return Opacity(
      opacity: (1 - progress) * 0.32,
      child: Container(
        width: maxExtent * scale,
        height: maxExtent * scale,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: color, width: 1.2),
        ),
      ),
    );
  }
}

/// A status dot with a label, as one pill.
class SlateStatusPill extends StatelessWidget {
  const SlateStatusPill({
    required this.label,
    required this.tone,
    this.detail,
    super.key,
  });

  final String label;
  final SlateStatusTone tone;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);
    final colors = theme.colors;

    final accent = switch (tone) {
      SlateStatusTone.neutral => colors.textTertiary,
      SlateStatusTone.live => colors.success,
      SlateStatusTone.working => colors.accent,
      SlateStatusTone.warning => colors.warning,
      SlateStatusTone.bad => colors.danger,
    };

    return Container(
      padding: const EdgeInsets.only(
        left: SlateSpacing.xs,
        right: SlateSpacing.md,
        top: SlateSpacing.xs,
        bottom: SlateSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: theme.isDark ? 0.10 : 0.08),
        borderRadius: SlateRadius.allPill,
        border: Border.all(color: accent.withValues(alpha: 0.22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SlateStatusDot(tone: tone, size: 7),
          const SizedBox(width: SlateSpacing.xxs),
          Text(
            label,
            style: theme.text.caption.copyWith(
              color: accent,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (detail != null) ...[
            const SizedBox(width: SlateSpacing.sm),
            Text(detail!, style: theme.text.caption),
          ],
        ],
      ),
    );
  }
}

/// The expanding radar used while looking for computers.
///
/// Ambient motion with nothing behind it would be dishonest, so this is only
/// ever shown while discovery is genuinely running: the rings are a report that
/// probes are going out, not a decorative loading state.
class SlateRadarPulse extends StatefulWidget {
  const SlateRadarPulse({this.size = 190, this.child, super.key});

  final double size;
  final Widget? child;

  @override
  State<SlateRadarPulse> createState() => _SlateRadarPulseState();
}

class _SlateRadarPulseState extends State<SlateRadarPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3200),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) => CustomPaint(
          painter: _RadarPainter(
            progress: _controller.value,
            color: theme.colors.accent,
          ),
          child: Center(child: child),
        ),
        child: widget.child,
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  const _RadarPainter({required this.progress, required this.color});

  final double progress;
  final Color color;

  static const int _ringCount = 3;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final maxRadius = size.shortestSide / 2;

    for (var i = 0; i < _ringCount; i++) {
      final phase = (progress + i / _ringCount) % 1;
      // Ease the radius out so rings move quickly at first and linger at the
      // edge, which reads as a wave rather than as a constant-speed circle.
      final eased = 1 - math.pow(1 - phase, 2.2).toDouble();
      final radius = maxRadius * (0.22 + eased * 0.78);

      canvas.drawCircle(
        centre,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = color.withValues(alpha: (1 - phase) * 0.45),
      );
    }
  }

  @override
  bool shouldRepaint(_RadarPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}
