import 'package:flutter/material.dart';

import 'slate_colors.dart';
import 'slate_metrics.dart';
import 'slate_typography.dart';

/// The accent a user has chosen.
///
/// Offered because personalising the one live colour is the cheapest way to
/// make an app feel like the user's own, and it costs nothing structurally: the
/// accent is the only saturated colour in the system, so swapping it cannot
/// break a layout or a contrast ratio.
enum SlateAccent {
  iris(
    'Iris',
    Color(0xFF7C6CFF),
    Color(0xFF3ED6C5),
    Color(0xFF5B4BE8),
    Color(0xFF11A395),
  ),
  ember(
    'Ember',
    Color(0xFFFF7A59),
    Color(0xFFFFC46B),
    Color(0xFFE2542F),
    Color(0xFFB87A08),
  ),
  moss(
    'Moss',
    Color(0xFF4ADE80),
    Color(0xFF22D3EE),
    Color(0xFF15904E),
    Color(0xFF0E7C90),
  ),
  rose(
    'Rose',
    Color(0xFFFF6B9D),
    Color(0xFFC084FC),
    Color(0xFFD62F6C),
    Color(0xFF8B45D6),
  );

  const SlateAccent(
    this.label,
    this.darkPrimary,
    this.darkSecondary,
    this.lightPrimary,
    this.lightSecondary,
  );

  final String label;
  final Color darkPrimary;
  final Color darkSecondary;
  final Color lightPrimary;
  final Color lightSecondary;

  static SlateAccent fromName(String? name) {
    for (final accent in SlateAccent.values) {
      if (accent.name == name) return accent;
    }
    return SlateAccent.iris;
  }
}

/// Everything the design system exposes to a widget.
///
/// Provided through an [InheritedWidget] rather than through Material's
/// [ThemeData] extensions so that reading a token is a single lookup with no
/// casting, and so the tokens stay readable in code as `theme.colors.accent`
/// rather than as a chain of nullable getters.
class SlateThemeData {
  SlateThemeData({required this.colors})
    : text = SlateTypography(
        color: colors.textPrimary,
        secondaryColor: colors.textSecondary,
      );

  final SlateColors colors;
  final SlateTypography text;

  bool get isDark => colors.isDark;

  List<BoxShadow> get restingShadow =>
      SlateElevation.resting(colors.shadow, isDark: isDark);

  List<BoxShadow> get raisedShadow =>
      SlateElevation.raised(colors.shadow, isDark: isDark);

  List<BoxShadow> get accentBloom =>
      SlateElevation.accentBloom(colors.accent, isDark: isDark);
}

/// Makes [SlateThemeData] available to the subtree.
class SlateTheme extends InheritedWidget {
  const SlateTheme({required this.data, required super.child, super.key});

  final SlateThemeData data;

  /// The nearest theme.
  ///
  /// Falls back to the dark palette rather than throwing when no [SlateTheme] is
  /// above the caller. A missing provider should show a component that looks
  /// slightly wrong, not a red screen — particularly in a widget test that only
  /// wanted to pump one component.
  static SlateThemeData of(BuildContext context) {
    final theme = context.dependOnInheritedWidgetOfExactType<SlateTheme>();
    return theme?.data ?? SlateThemeData(colors: SlateColors.dark);
  }

  @override
  bool updateShouldNotify(SlateTheme oldWidget) => oldWidget.data != data;
}

/// Builds the Material theme that sits underneath our own tokens.
///
/// Material is still there — it supplies text selection, scrollbars, overlays,
/// and focus traversal, and reimplementing those would be a waste. What it is
/// not allowed to do is decide how anything looks, so every default that would
/// show through is overridden here.
abstract final class SlateThemeBuilder {
  static SlateColors colorsFor(Brightness brightness, SlateAccent accent) {
    final base = brightness == Brightness.dark
        ? SlateColors.dark
        : SlateColors.light;

    if (accent == SlateAccent.iris) return base;

    return SlateColors(
      brightness: base.brightness,
      canvas: base.canvas,
      surface: base.surface,
      surfaceRaised: base.surfaceRaised,
      surfaceSunken: base.surfaceSunken,
      hairline: base.hairline,
      hairlineStrong: base.hairlineStrong,
      textPrimary: base.textPrimary,
      textSecondary: base.textSecondary,
      textTertiary: base.textTertiary,
      accent: base.isDark ? accent.darkPrimary : accent.lightPrimary,
      accentAlt: base.isDark ? accent.darkSecondary : accent.lightSecondary,
      accentInk: base.accentInk,
      success: base.success,
      warning: base.warning,
      danger: base.danger,
      shadow: base.shadow,
      glow: base.isDark ? accent.darkPrimary : accent.lightPrimary,
    );
  }

  static ThemeData material(SlateColors colors) {
    final typography = SlateTypography(
      color: colors.textPrimary,
      secondaryColor: colors.textSecondary,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: colors.brightness,
      scaffoldBackgroundColor: colors.canvas,
      canvasColor: colors.canvas,
      splashFactory: NoSplash.splashFactory,
      // Material's ink ripple fights the deliberate press-scale used on our own
      // controls; every interactive surface here provides its own feedback.
      highlightColor: Colors.transparent,
      hoverColor: colors.textPrimary.withValues(alpha: 0.04),
      colorScheme:
          ColorScheme.fromSeed(
            seedColor: colors.accent,
            brightness: colors.brightness,
          ).copyWith(
            surface: colors.surface,
            primary: colors.accent,
            onPrimary: colors.accentInk,
            error: colors.danger,
            outline: colors.hairline,
          ),
      textTheme: TextTheme(
        displayLarge: typography.display,
        titleLarge: typography.title,
        titleMedium: typography.headline,
        bodyLarge: typography.body,
        bodyMedium: typography.body,
        labelLarge: typography.label,
        labelSmall: typography.caption,
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: colors.accent,
        selectionColor: colors.accent.withValues(alpha: 0.28),
        selectionHandleColor: colors.accent,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: colors.surfaceRaised,
          borderRadius: SlateRadius.allSm,
          border: Border.all(color: colors.hairline),
        ),
        textStyle: typography.caption.copyWith(color: colors.textPrimary),
        waitDuration: const Duration(milliseconds: 500),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStatePropertyAll(
          colors.textTertiary.withValues(alpha: 0.4),
        ),
        thickness: const WidgetStatePropertyAll(6),
        radius: SlateRadius.pill,
      ),
      dividerTheme: DividerThemeData(
        color: colors.hairline,
        thickness: 1,
        space: 1,
      ),
    );
  }
}
