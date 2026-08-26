import 'package:flutter/widgets.dart';

import '../tokens/slate_metrics.dart';
import '../tokens/slate_theme.dart';

/// The switch used for every on/off setting.
///
/// Drawn rather than borrowed from Material or Cupertino, so it carries the
/// same accent gradient and the same motion timings as everything else and does
/// not look like a control that wandered in from another operating system.
class SlateSwitch extends StatelessWidget {
  const SlateSwitch({
    required this.value,
    required this.onChanged,
    this.semanticLabel,
    super.key,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? semanticLabel;

  static const double _width = 46;
  static const double _height = 27;
  static const double _knob = 21;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);
    final colors = theme.colors;
    final enabled = onChanged != null;

    return Semantics(
      label: semanticLabel,
      toggled: value,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: GestureDetector(
          onTap: enabled ? () => onChanged!(!value) : null,
          child: AnimatedOpacity(
            duration: SlateMotion.fast,
            opacity: enabled ? 1 : 0.45,
            child: AnimatedContainer(
              duration: SlateMotion.normal,
              curve: SlateMotion.standard,
              width: _width,
              height: _height,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                gradient: value ? colors.accentGradient : null,
                color: value ? null : colors.surfaceSunken,
                borderRadius: SlateRadius.allPill,
                border: Border.all(
                  color: value ? const Color(0x00000000) : colors.hairline,
                ),
                boxShadow: value ? theme.accentBloom : SlateElevation.none,
              ),
              child: AnimatedAlign(
                duration: SlateMotion.normal,
                curve: SlateMotion.standard,
                alignment: value ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  width: _knob,
                  height: _knob,
                  decoration: BoxDecoration(
                    color: value ? colors.accentInk : colors.textTertiary,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A continuous slider with a live value readout.
///
/// The track is thin and the handle is large: the handle is the touch target
/// and the track is only a reference, so making the track thicker would add
/// visual weight without adding usability.
class SlateSlider extends StatelessWidget {
  const SlateSlider({
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.onChangeEnd,
    super.key,
  });

  final double value;
  final double min;
  final double max;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;

  static const double _trackHeight = 5;
  static const double _handleSize = 22;
  static const double _touchHeight = 40;

  double get _fraction =>
      max <= min ? 0 : ((value - min) / (max - min)).clamp(0.0, 1.0);

  void _emit(double localX, double width, {required bool isEnd}) {
    if (onChanged == null) return;
    final usable = width - _handleSize;
    if (usable <= 0) return;

    final fraction = ((localX - _handleSize / 2) / usable).clamp(0.0, 1.0);
    final next = min + (max - min) * fraction;
    onChanged!(next);
    if (isEnd) onChangeEnd?.call(next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);
    final colors = theme.colors;
    final enabled = onChanged != null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final usable = width - _handleSize;
        final handleLeft = usable * _fraction;

        return MouseRegion(
          cursor: enabled
              ? SystemMouseCursors.resizeLeftRight
              : SystemMouseCursors.basic,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: enabled
                ? (details) =>
                      _emit(details.localPosition.dx, width, isEnd: true)
                : null,
            onHorizontalDragUpdate: enabled
                ? (details) =>
                      _emit(details.localPosition.dx, width, isEnd: false)
                : null,
            onHorizontalDragEnd: enabled
                ? (_) => onChangeEnd?.call(value)
                : null,
            child: AnimatedOpacity(
              duration: SlateMotion.fast,
              opacity: enabled ? 1 : 0.45,
              child: SizedBox(
                height: _touchHeight,
                width: width,
                child: Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    // Track.
                    Container(
                      height: _trackHeight,
                      margin: const EdgeInsets.symmetric(
                        horizontal: _handleSize / 2,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surfaceSunken,
                        borderRadius: SlateRadius.allPill,
                        border: Border.all(color: colors.hairline),
                      ),
                    ),
                    // Filled portion.
                    Positioned(
                      left: _handleSize / 2,
                      child: Container(
                        height: _trackHeight,
                        width: handleLeft.clamp(0.0, usable),
                        decoration: BoxDecoration(
                          gradient: colors.accentGradient,
                          borderRadius: SlateRadius.allPill,
                        ),
                      ),
                    ),
                    // Handle.
                    Positioned(
                      left: handleLeft.clamp(0.0, usable),
                      child: Container(
                        width: _handleSize,
                        height: _handleSize,
                        decoration: BoxDecoration(
                          color: colors.surfaceRaised,
                          shape: BoxShape.circle,
                          border: Border.all(color: colors.accent, width: 2),
                          boxShadow: theme.restingShadow,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A horizontal set of mutually exclusive options.
///
/// Used for the sensitivity presets, where seeing all four choices at once is
/// what makes the control understandable; a dropdown would hide three of them
/// behind a tap.
class SlateSegmented<T> extends StatelessWidget {
  const SlateSegmented({
    required this.options,
    required this.selected,
    required this.onChanged,
    required this.labelOf,
    super.key,
  });

  final List<T> options;
  final T selected;
  final ValueChanged<T>? onChanged;
  final String Function(T option) labelOf;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);
    final colors = theme.colors;

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.surfaceSunken,
        borderRadius: SlateRadius.allMd,
        border: Border.all(color: colors.hairline),
      ),
      child: Row(
        children: [
          for (final option in options)
            Expanded(
              child: _SegmentedItem(
                label: labelOf(option),
                isSelected: option == selected,
                onTap: onChanged == null ? null : () => onChanged!(option),
              ),
            ),
        ],
      ),
    );
  }
}

class _SegmentedItem extends StatelessWidget {
  const _SegmentedItem({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);
    final colors = theme.colors;

    return MouseRegion(
      cursor: onTap == null
          ? SystemMouseCursors.basic
          : SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: SlateMotion.fast,
          curve: SlateMotion.standard,
          height: 34,
          decoration: BoxDecoration(
            color: isSelected ? colors.surfaceRaised : null,
            borderRadius: SlateRadius.allSm,
            border: Border.all(
              color: isSelected ? colors.hairline : const Color(0x00000000),
            ),
            boxShadow: isSelected ? theme.restingShadow : SlateElevation.none,
          ),
          child: Center(
            child: AnimatedDefaultTextStyle(
              duration: SlateMotion.fast,
              style: theme.text.caption.copyWith(
                color: isSelected ? colors.textPrimary : colors.textTertiary,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
              ),
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
        ),
      ),
    );
  }
}
