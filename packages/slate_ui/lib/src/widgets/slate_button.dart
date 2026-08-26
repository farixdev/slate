import 'package:flutter/widgets.dart';

import '../tokens/slate_metrics.dart';
import '../tokens/slate_theme.dart';

/// Visual weight of a button.
enum SlateButtonStyle {
  /// The one action the screen is about. At most one per view.
  primary,

  /// A supporting action.
  secondary,

  /// A tertiary action with no chrome until hovered.
  ghost,

  /// Something destructive: forget a device, clear logs.
  danger,
}

enum SlateButtonSize { small, medium, large }

/// The button used everywhere in both apps.
///
/// Feedback is a fast scale-down on press rather than a Material ripple. A
/// ripple animates outward over a couple of hundred milliseconds, which reads
/// as lag on a control that should feel mechanical; a 90ms squeeze reads as the
/// button physically taking the press.
class SlateButton extends StatefulWidget {
  const SlateButton({
    required this.label,
    required this.onPressed,
    this.style = SlateButtonStyle.secondary,
    this.size = SlateButtonSize.medium,
    this.icon,
    this.expand = false,
    this.busy = false,
    super.key,
  });

  final String label;

  /// `null` disables the button.
  final VoidCallback? onPressed;

  final SlateButtonStyle style;
  final SlateButtonSize size;
  final IconData? icon;

  /// Stretch to the available width.
  final bool expand;

  /// Show a progress indicator and refuse input.
  final bool busy;

  @override
  State<SlateButton> createState() => _SlateButtonState();
}

class _SlateButtonState extends State<SlateButton> {
  bool _pressed = false;
  bool _hovered = false;

  bool get _enabled => widget.onPressed != null && !widget.busy;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);
    final colors = theme.colors;

    final (height, horizontalPadding, textStyle) = switch (widget.size) {
      SlateButtonSize.small => (34.0, SlateSpacing.md, theme.text.caption),
      SlateButtonSize.medium => (44.0, SlateSpacing.xl, theme.text.label),
      SlateButtonSize.large => (
        54.0,
        SlateSpacing.xxl,
        theme.text.label.copyWith(fontSize: 15),
      ),
    };

    final isPrimary = widget.style == SlateButtonStyle.primary;
    final isDanger = widget.style == SlateButtonStyle.danger;

    final foreground = switch (widget.style) {
      SlateButtonStyle.primary => colors.accentInk,
      SlateButtonStyle.secondary => colors.textPrimary,
      SlateButtonStyle.ghost => colors.textSecondary,
      SlateButtonStyle.danger => colors.danger,
    };

    final background = switch (widget.style) {
      SlateButtonStyle.primary => null, // painted with the accent gradient
      SlateButtonStyle.secondary => colors.surfaceRaised,
      SlateButtonStyle.ghost =>
        _hovered
            ? colors.textPrimary.withValues(alpha: 0.05)
            : const Color(0x00000000),
      SlateButtonStyle.danger => colors.danger.withValues(alpha: 0.10),
    };

    final border = switch (widget.style) {
      SlateButtonStyle.primary || SlateButtonStyle.ghost => null,
      SlateButtonStyle.secondary => Border.all(
        color: _hovered ? colors.hairlineStrong : colors.hairline,
      ),
      SlateButtonStyle.danger => Border.all(
        color: colors.danger.withValues(alpha: 0.35),
      ),
    };

    final content = Row(
      mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (widget.busy)
          _ButtonSpinner(color: foreground)
        else if (widget.icon != null) ...[
          Icon(widget.icon, size: 17, color: foreground),
          const SizedBox(width: SlateSpacing.sm),
        ],
        if (!widget.busy)
          Flexible(
            child: Text(
              widget.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textStyle.copyWith(color: foreground),
            ),
          ),
      ],
    );

    return MouseRegion(
      cursor: _enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTapDown: _enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: _enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: _enabled ? () => setState(() => _pressed = false) : null,
        onTap: _enabled ? widget.onPressed : null,
        child: AnimatedOpacity(
          duration: SlateMotion.fast,
          opacity: _enabled ? 1 : 0.42,
          child: AnimatedScale(
            duration: SlateMotion.instant,
            curve: SlateMotion.standard,
            scale: _pressed ? 0.97 : 1,
            child: AnimatedContainer(
              duration: SlateMotion.fast,
              height: height,
              width: widget.expand ? double.infinity : null,
              padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
              decoration: BoxDecoration(
                color: background,
                gradient: isPrimary ? colors.accentGradient : null,
                borderRadius: SlateRadius.allMd,
                border: border,
                boxShadow: isPrimary && _enabled && !isDanger
                    ? theme.accentBloom
                    : SlateElevation.none,
              ),
              child: Center(child: content),
            ),
          ),
        ),
      ),
    );
  }
}

/// A minimal indeterminate spinner that matches the button's foreground.
class _ButtonSpinner extends StatefulWidget {
  const _ButtonSpinner({required this.color});

  final Color color;

  @override
  State<_ButtonSpinner> createState() => _ButtonSpinnerState();
}

class _ButtonSpinnerState extends State<_ButtonSpinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RotationTransition(
      turns: _controller,
      child: SizedBox(
        width: 16,
        height: 16,
        child: CustomPaint(painter: _ArcPainter(widget.color)),
      ),
    );
  }
}

class _ArcPainter extends CustomPainter {
  const _ArcPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..color = color;

    canvas.drawArc(
      Offset.zero & size,
      -1.2,
      3.6,
      false,
      paint..color = color.withValues(alpha: 0.9),
    );
  }

  @override
  bool shouldRepaint(_ArcPainter oldDelegate) => oldDelegate.color != color;
}
