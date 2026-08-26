import 'package:flutter/widgets.dart';

/// The slate colour system.
///
/// The identity is a cool graphite ground lit by a single iris-to-aqua accent.
/// The ground is deliberately blue-shifted rather than neutral grey — a pure
/// grey next to a saturated accent reads as cheap, whereas a ground that shares
/// the accent's hue family makes the whole surface feel considered.
///
/// The accent is used sparingly, and almost always as the gradient rather than
/// as a flat fill: one live element per screen. Everything else is ground,
/// hairline, and type. That restraint is what separates this from a dashboard
/// with a colour for every metric.
@immutable
class SlateColors {
  const SlateColors({
    required this.brightness,
    required this.canvas,
    required this.surface,
    required this.surfaceRaised,
    required this.surfaceSunken,
    required this.hairline,
    required this.hairlineStrong,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.accent,
    required this.accentAlt,
    required this.accentInk,
    required this.success,
    required this.warning,
    required this.danger,
    required this.shadow,
    required this.glow,
  });

  final Brightness brightness;

  /// The page behind everything.
  final Color canvas;

  /// Default card and panel fill.
  final Color surface;

  /// A panel that sits above another panel.
  final Color surfaceRaised;

  /// An inset well — the trackpad bed, a code field.
  final Color surfaceSunken;

  /// One-pixel dividers and card borders.
  final Color hairline;

  /// A border that needs to be seen: focus, selection.
  final Color hairlineStrong;

  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;

  /// Primary accent (iris).
  final Color accent;

  /// Secondary accent (aqua). Used as the far end of the signature gradient.
  final Color accentAlt;

  /// Text and icons drawn on top of [accent].
  final Color accentInk;

  final Color success;
  final Color warning;
  final Color danger;

  /// Base colour for elevation shadows.
  final Color shadow;

  /// Colour of the soft light bloom under the trackpad surface.
  final Color glow;

  bool get isDark => brightness == Brightness.dark;

  /// The signature gradient. Never full-bleed across a whole screen; it belongs
  /// on one element at a time.
  LinearGradient get accentGradient => LinearGradient(
    colors: [accent, accentAlt],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  /// A soft radial bloom, used for the light that follows a finger.
  RadialGradient glowGradient(double opacity) => RadialGradient(
    colors: [
      glow.withValues(alpha: opacity),
      glow.withValues(alpha: opacity * 0.35),
      glow.withValues(alpha: 0),
    ],
    stops: const [0, 0.45, 1],
  );

  static const SlateColors dark = SlateColors(
    brightness: Brightness.dark,
    canvas: Color(0xFF08090D),
    surface: Color(0xFF121420),
    surfaceRaised: Color(0xFF1A1D2C),
    surfaceSunken: Color(0xFF0C0E16),
    hairline: Color(0xFF23273A),
    hairlineStrong: Color(0xFF343A52),
    textPrimary: Color(0xFFEDEFF7),
    textSecondary: Color(0xFF9BA1B7),
    textTertiary: Color(0xFF666C82),
    accent: Color(0xFF7C6CFF),
    accentAlt: Color(0xFF3ED6C5),
    accentInk: Color(0xFF0A0B12),
    success: Color(0xFF3DD68C),
    warning: Color(0xFFF5A524),
    danger: Color(0xFFF5566B),
    shadow: Color(0xFF000000),
    glow: Color(0xFF8E80FF),
  );

  static const SlateColors light = SlateColors(
    brightness: Brightness.light,
    canvas: Color(0xFFF5F6FB),
    surface: Color(0xFFFFFFFF),
    surfaceRaised: Color(0xFFFFFFFF),
    surfaceSunken: Color(0xFFEFF1F8),
    hairline: Color(0xFFE3E6F0),
    hairlineStrong: Color(0xFFC9CEDE),
    textPrimary: Color(0xFF11131C),
    textSecondary: Color(0xFF585E75),
    textTertiary: Color(0xFF8A90A6),
    // Darkened against the light ground so text on the accent still clears
    // contrast requirements; the dark accent would fail on white.
    accent: Color(0xFF5B4BE8),
    accentAlt: Color(0xFF11A395),
    accentInk: Color(0xFFFFFFFF),
    success: Color(0xFF12A05C),
    warning: Color(0xFFB86E00),
    danger: Color(0xFFD92D45),
    shadow: Color(0xFF1B2040),
    glow: Color(0xFF7C6CFF),
  );

  /// The accent tinted for use as a subtle fill behind itself.
  Color accentWash(double opacity) => accent.withValues(alpha: opacity);
}
