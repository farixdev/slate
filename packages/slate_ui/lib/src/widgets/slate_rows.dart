import 'package:flutter/widgets.dart';

import '../tokens/slate_metrics.dart';
import '../tokens/slate_theme.dart';
import 'slate_surface.dart';

/// A titled group of setting rows.
///
/// The eyebrow sits outside the card rather than inside it, so the card holds
/// only content. It is a small thing that keeps long settings screens scannable:
/// the eye can run down the left edge and find the sections without parsing the
/// cards themselves.
class SlateSection extends StatelessWidget {
  const SlateSection({
    required this.title,
    required this.children,
    this.description,
    this.trailing,
    super.key,
  });

  final String title;
  final String? description;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            left: SlateSpacing.xs,
            bottom: SlateSpacing.md,
          ),
          child: Row(
            children: [
              Expanded(child: Text(title, style: theme.text.overline)),
              ?trailing,
            ],
          ),
        ),
        SlateSurface(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0)
                  Container(
                    height: 1,
                    margin: const EdgeInsets.only(left: SlateSpacing.xl),
                    color: theme.colors.hairline,
                  ),
                children[i],
              ],
            ],
          ),
        ),
        if (description != null)
          Padding(
            padding: const EdgeInsets.only(
              left: SlateSpacing.xs,
              top: SlateSpacing.md,
              right: SlateSpacing.sm,
            ),
            child: Text(description!, style: theme.text.caption),
          ),
      ],
    );
  }
}

/// One row inside a [SlateSection].
///
/// Takes either a [trailing] control or an [onTap], never both — a row that is
/// both tappable and holds a switch leaves the user guessing what the tap does.
class SlateRow extends StatefulWidget {
  const SlateRow({
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.tone,
    super.key,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// Overrides the title colour, for a destructive row.
  final Color? tone;

  @override
  State<SlateRow> createState() => _SlateRowState();
}

class _SlateRowState extends State<SlateRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);
    final colors = theme.colors;
    final interactive = widget.onTap != null;

    final content = AnimatedContainer(
      duration: SlateMotion.fast,
      color: _hovered && interactive
          ? colors.textPrimary.withValues(alpha: 0.03)
          : const Color(0x00000000),
      padding: const EdgeInsets.symmetric(
        horizontal: SlateSpacing.xl,
        vertical: SlateSpacing.lg,
      ),
      child: Row(
        children: [
          if (widget.leading != null) ...[
            widget.leading!,
            const SizedBox(width: SlateSpacing.md),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.title,
                  style: theme.text.bodyStrong.copyWith(color: widget.tone),
                ),
                if (widget.subtitle != null) ...[
                  const SizedBox(height: SlateSpacing.xxs),
                  Text(widget.subtitle!, style: theme.text.caption),
                ],
              ],
            ),
          ),
          if (widget.trailing != null) ...[
            const SizedBox(width: SlateSpacing.lg),
            widget.trailing!,
          ],
        ],
      ),
    );

    if (!interactive) return content;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: content,
      ),
    );
  }
}

/// A full-width row that hosts a control beneath its label, for sliders that
/// need the whole width to be usable.
class SlateStackedRow extends StatelessWidget {
  const SlateStackedRow({
    required this.title,
    required this.child,
    this.valueLabel,
    this.subtitle,
    super.key,
  });

  final String title;
  final String? subtitle;

  /// The live value, shown alongside the title so the control does not need to
  /// carry a number of its own.
  final String? valueLabel;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SlateSpacing.xl,
        SlateSpacing.lg,
        SlateSpacing.xl,
        SlateSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: theme.text.bodyStrong)),
              if (valueLabel != null)
                Text(
                  valueLabel!,
                  style: theme.text.metricSmall.copyWith(
                    color: theme.colors.textSecondary,
                  ),
                ),
            ],
          ),
          if (subtitle != null) ...[
            const SizedBox(height: SlateSpacing.xxs),
            Text(subtitle!, style: theme.text.caption),
          ],
          const SizedBox(height: SlateSpacing.xs),
          child,
        ],
      ),
    );
  }
}

/// A label and value pair, for read-only diagnostic facts.
class SlateFactRow extends StatelessWidget {
  const SlateFactRow({
    required this.label,
    required this.value,
    this.valueColor,
    this.monospace = false,
    super.key,
  });

  final String label;
  final String value;
  final Color? valueColor;

  /// Set for values that change in place, so digits stay aligned.
  final bool monospace;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: SlateSpacing.xl,
        vertical: SlateSpacing.md,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: theme.text.body.copyWith(
                color: theme.colors.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: SlateSpacing.lg),
          Text(
            value,
            textAlign: TextAlign.right,
            style: (monospace ? theme.text.metricSmall : theme.text.bodyStrong)
                .copyWith(color: valueColor ?? theme.colors.textPrimary),
          ),
        ],
      ),
    );
  }
}
