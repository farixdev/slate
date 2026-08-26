import 'package:flutter/material.dart';
import 'package:slate_ui/slate_ui.dart';

/// The two click buttons beneath the surface.
///
/// Gestures are the primary way to click, and these exist for the cases where a
/// gesture is awkward: holding a right click open on a menu, or clicking
/// without disturbing a cursor that is already exactly where it needs to be.
///
/// Kept visually quiet on purpose — a hairline, no fill, no accent — so they
/// read as part of the chassis under the pad rather than as controls competing
/// with it.
class TrackpadButtons extends StatelessWidget {
  const TrackpadButtons({
    required this.enabled,
    required this.onLeft,
    required this.onRight,
    this.compact = false,
    super.key,
  });

  final bool enabled;
  final VoidCallback onLeft;
  final VoidCallback onRight;

  /// Shorter, for landscape, where the height belongs to the pad instead.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: compact ? 42 : 54,
      child: Row(
        children: [
          Expanded(
            child: _ClickButton(
              label: 'Left',
              enabled: enabled,
              onPressed: onLeft,
              alignment: Alignment.centerRight,
            ),
          ),
          const SizedBox(width: SlateSpacing.md),
          Expanded(
            child: _ClickButton(
              label: 'Right',
              enabled: enabled,
              onPressed: onRight,
              alignment: Alignment.centerLeft,
            ),
          ),
        ],
      ),
    );
  }
}

class _ClickButton extends StatefulWidget {
  const _ClickButton({
    required this.label,
    required this.enabled,
    required this.onPressed,
    required this.alignment,
  });

  final String label;
  final bool enabled;
  final VoidCallback onPressed;

  /// Which way the button's inner highlight leans, so the pair reads as one
  /// split bar rather than as two unrelated slabs.
  final Alignment alignment;

  @override
  State<_ClickButton> createState() => _ClickButtonState();
}

class _ClickButtonState extends State<_ClickButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);
    final colors = theme.colors;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      // Fires on press rather than on release. A physical trackpad button
      // clicks when it goes down, and waiting for the finger to lift adds a
      // delay the user can feel.
      onTapDown: widget.enabled
          ? (_) {
              setState(() => _pressed = true);
              widget.onPressed();
            }
          : null,
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedOpacity(
        duration: SlateMotion.fast,
        opacity: widget.enabled ? 1 : 0.4,
        child: AnimatedScale(
          duration: SlateMotion.instant,
          scale: _pressed ? 0.98 : 1,
          child: AnimatedContainer(
            duration: SlateMotion.fast,
            decoration: BoxDecoration(
              color: _pressed ? colors.surfaceRaised : colors.surface,
              borderRadius: SlateRadius.allMd,
              border: Border.all(
                color: _pressed ? colors.hairlineStrong : colors.hairline,
              ),
              gradient: _pressed
                  ? null
                  : LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color.lerp(colors.surface, colors.surfaceRaised, 0.5)!,
                        colors.surface,
                      ],
                    ),
            ),
            child: Center(
              child: Text(
                widget.label,
                style: theme.text.caption.copyWith(
                  color: _pressed ? colors.textPrimary : colors.textSecondary,
                  letterSpacing: 0.4,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
