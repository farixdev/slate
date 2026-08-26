import 'package:flutter/widgets.dart';

import '../tokens/slate_metrics.dart';
import '../tokens/slate_theme.dart';

/// The ambient background used behind every screen.
///
/// Two very large, very soft accent blooms sitting far off the edges of the
/// canvas. They are almost subliminal — a few percent opacity — but they stop
/// a dark screen from reading as flat black, which is the difference between a
/// surface that feels lit and one that feels switched off.
///
/// Painted once as a static gradient rather than animated. Ambient motion
/// behind a trackpad would compete for the compositor every frame, and this
/// app's entire premise is that the compositor stays free for the cursor.
class SlateBackdrop extends StatelessWidget {
  const SlateBackdrop({required this.child, this.intensity = 1, super.key});

  final Widget child;

  /// Scales both blooms, for a screen that wants a quieter ground.
  final double intensity;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);
    final colors = theme.colors;
    final strength = theme.isDark ? 0.13 : 0.09;

    return DecoratedBox(
      decoration: BoxDecoration(color: colors.canvas),
      child: Stack(
        children: [
          Positioned(
            top: -220,
            left: -160,
            child: _Bloom(
              color: colors.accent,
              opacity: strength * intensity,
              size: 520,
            ),
          ),
          Positioned(
            bottom: -260,
            right: -200,
            child: _Bloom(
              color: colors.accentAlt,
              opacity: strength * 0.75 * intensity,
              size: 560,
            ),
          ),
          Positioned.fill(child: child),
        ],
      ),
    );
  }
}

class _Bloom extends StatelessWidget {
  const _Bloom({
    required this.color,
    required this.opacity,
    required this.size,
  });

  final Color color;
  final double opacity;
  final double size;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [
              color.withValues(alpha: opacity),
              color.withValues(alpha: 0),
            ],
            stops: const [0, 1],
          ),
        ),
      ),
    );
  }
}

/// A screen header.
///
/// Replaces Material's `AppBar` entirely. An `AppBar` brings a fixed height, a
/// centred title on some platforms, an elevation surface, and a back button
/// styled by whichever platform is running — none of which belong in a product
/// that should look identical on a phone and on Windows.
class SlateHeader extends StatelessWidget {
  const SlateHeader({
    required this.title,
    this.subtitle,
    this.leading,
    this.actions = const [],
    this.compact = false,
    super.key,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final List<Widget> actions;

  /// Uses the smaller title size, for a nested screen.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (leading != null) ...[
          leading!,
          const SizedBox(width: SlateSpacing.md),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: compact ? theme.text.headline : theme.text.title,
              ),
              if (subtitle != null) ...[
                const SizedBox(height: SlateSpacing.xxs),
                Text(subtitle!, style: theme.text.bodyMuted),
              ],
            ],
          ),
        ),
        for (final action in actions) ...[
          const SizedBox(width: SlateSpacing.sm),
          action,
        ],
      ],
    );
  }
}

/// A round icon button, used for back arrows and inline actions.
class SlateIconButton extends StatefulWidget {
  const SlateIconButton({
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.tone,
    this.size = 40,
    super.key,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final Color? tone;
  final double size;

  @override
  State<SlateIconButton> createState() => _SlateIconButtonState();
}

class _SlateIconButtonState extends State<SlateIconButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);
    final colors = theme.colors;
    final enabled = widget.onPressed != null;
    final tint = widget.tone ?? colors.textSecondary;

    return Semantics(
      button: true,
      label: widget.tooltip,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
          onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
          onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
          onTap: widget.onPressed,
          child: AnimatedScale(
            duration: SlateMotion.instant,
            scale: _pressed ? 0.92 : 1,
            child: AnimatedContainer(
              duration: SlateMotion.fast,
              width: widget.size,
              height: widget.size,
              decoration: BoxDecoration(
                color: _hovered && enabled
                    ? colors.surfaceRaised
                    : const Color(0x00000000),
                borderRadius: SlateRadius.allMd,
                border: Border.all(
                  color: _hovered && enabled
                      ? colors.hairline
                      : const Color(0x00000000),
                ),
              ),
              child: Icon(
                widget.icon,
                size: widget.size * 0.45,
                color: enabled ? tint : colors.textTertiary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A centred message for an empty or failed state.
///
/// Every empty state in the product goes through this, so none of them can end
/// up as a bare spinner or a shrug. The [hints] list exists specifically so a
/// failure can tell the user what to check rather than only what went wrong.
class SlateEmptyState extends StatelessWidget {
  const SlateEmptyState({
    required this.title,
    required this.message,
    this.icon,
    this.hints = const [],
    this.action,
    super.key,
  });

  final String title;
  final String message;
  final IconData? icon;

  /// Concrete things the user can check, shown as a short checklist.
  final List<String> hints;

  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);
    final colors = theme.colors;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Container(
                width: 62,
                height: 62,
                decoration: BoxDecoration(
                  color: colors.surfaceRaised,
                  borderRadius: SlateRadius.allLg,
                  border: Border.all(color: colors.hairline),
                ),
                child: Icon(icon, size: 26, color: colors.textTertiary),
              ),
              const SizedBox(height: SlateSpacing.xl),
            ],
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.text.headline,
            ),
            const SizedBox(height: SlateSpacing.sm),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.text.bodyMuted,
            ),
            if (hints.isNotEmpty) ...[
              const SizedBox(height: SlateSpacing.xl),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final hint in hints)
                    Padding(
                      padding: const EdgeInsets.only(bottom: SlateSpacing.sm),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            margin: const EdgeInsets.only(top: 7),
                            width: 4,
                            height: 4,
                            decoration: BoxDecoration(
                              color: colors.textTertiary,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: SlateSpacing.md),
                          Expanded(
                            child: Text(hint, style: theme.text.bodyMuted),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
            if (action != null) ...[
              const SizedBox(height: SlateSpacing.xxl),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
