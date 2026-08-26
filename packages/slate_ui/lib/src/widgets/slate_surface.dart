import 'package:flutter/widgets.dart';

import '../tokens/slate_metrics.dart';
import '../tokens/slate_theme.dart';

/// How much a surface stands off the page.
enum SlateSurfaceLevel {
  /// Flush with the canvas, defined only by its hairline.
  flat,

  /// The default card.
  resting,

  /// A panel above other panels: a sheet, a dialog.
  raised,

  /// An inset well.
  sunken,
}

/// The one card in the system.
///
/// Every panel in both apps is this widget. Having a single implementation is
/// what keeps radii, borders, and shadows consistent without anyone having to
/// remember the numbers — and it means changing how a surface reads is one edit
/// rather than a search across two apps.
class SlateSurface extends StatelessWidget {
  const SlateSurface({
    required this.child,
    this.level = SlateSurfaceLevel.resting,
    this.padding = const EdgeInsets.all(SlateSpacing.xl),
    this.borderRadius = SlateRadius.allLg,
    this.borderColor,
    this.color,
    this.clip = false,
    this.width,
    this.height,
    super.key,
  });

  final Widget child;
  final SlateSurfaceLevel level;
  final EdgeInsetsGeometry padding;
  final BorderRadius borderRadius;

  /// Overrides the hairline, for a card that needs to signal state.
  final Color? borderColor;

  final Color? color;
  final bool clip;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);
    final colors = theme.colors;

    final background =
        color ??
        switch (level) {
          SlateSurfaceLevel.flat => colors.surface,
          SlateSurfaceLevel.resting => colors.surface,
          SlateSurfaceLevel.raised => colors.surfaceRaised,
          SlateSurfaceLevel.sunken => colors.surfaceSunken,
        };

    final shadows = switch (level) {
      SlateSurfaceLevel.flat || SlateSurfaceLevel.sunken => SlateElevation.none,
      SlateSurfaceLevel.resting => theme.restingShadow,
      SlateSurfaceLevel.raised => theme.raisedShadow,
    };

    return Container(
      width: width,
      height: height,
      padding: padding,
      clipBehavior: clip ? Clip.antiAlias : Clip.none,
      decoration: BoxDecoration(
        color: background,
        borderRadius: borderRadius,
        border: Border.all(color: borderColor ?? colors.hairline, width: 1),
        boxShadow: shadows,
      ),
      child: child,
    );
  }
}
