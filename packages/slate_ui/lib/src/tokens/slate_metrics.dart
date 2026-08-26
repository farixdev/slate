import 'package:flutter/widgets.dart';

/// Spacing, radii, and elevation.
///
/// One four-point scale runs through the whole product. Every gap in either app
/// is a value from [SlateSpacing]; nothing is nudged by an arbitrary number. That
/// is the difference between a layout that feels engineered and one that feels
/// assembled.
abstract final class SlateSpacing {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double xxxl = 32;
  static const double huge = 40;
  static const double giant = 56;

  /// Comfortable page margin on a phone.
  static const double pageMobile = 20;

  /// Page margin on a desktop window, where there is room to breathe.
  static const double pageDesktop = 28;
}

/// Corner radii.
///
/// Radii scale with the element: a small control gets a small radius, and a
/// large surface gets a large one. Reusing one radius everywhere is what makes
/// an interface look flat and undesigned.
abstract final class SlateRadius {
  static const Radius xs = Radius.circular(6);
  static const Radius sm = Radius.circular(10);
  static const Radius md = Radius.circular(14);
  static const Radius lg = Radius.circular(20);
  static const Radius xl = Radius.circular(28);
  static const Radius pill = Radius.circular(999);

  static const BorderRadius allXs = BorderRadius.all(xs);
  static const BorderRadius allSm = BorderRadius.all(sm);
  static const BorderRadius allMd = BorderRadius.all(md);
  static const BorderRadius allLg = BorderRadius.all(lg);
  static const BorderRadius allXl = BorderRadius.all(xl);
  static const BorderRadius allPill = BorderRadius.all(pill);
}

/// Motion timings and curves.
///
/// Durations are short. An interface that has to acknowledge a tap in under a
/// frame cannot afford a 400ms flourish; the long durations here are reserved
/// for ambient motion that nobody is waiting on, like the discovery pulse.
abstract final class SlateMotion {
  /// A press or a hover. Must feel instantaneous.
  static const Duration instant = Duration(milliseconds: 90);

  /// The default for a state change.
  static const Duration fast = Duration(milliseconds: 160);

  /// A panel appearing, a value settling.
  static const Duration normal = Duration(milliseconds: 260);

  /// A screen transition.
  static const Duration slow = Duration(milliseconds: 420);

  /// Ambient loops: the connection pulse, the discovery radar.
  static const Duration ambient = Duration(milliseconds: 2400);

  /// Things arriving on screen decelerate into place.
  static const Curve enter = Curves.easeOutCubic;

  /// Things leaving accelerate away.
  static const Curve exit = Curves.easeInCubic;

  /// Two-way state changes.
  static const Curve standard = Curves.easeInOutCubic;

  /// A little overshoot, for a control that should feel physical.
  static const Curve spring = Curves.easeOutBack;
}

/// Shadow recipes.
///
/// Shadows here are wide and very soft rather than tight and dark. A tight
/// shadow reads as a sticker sitting on the page; a diffuse one reads as a
/// surface with air beneath it.
abstract final class SlateElevation {
  static List<BoxShadow> resting(Color shadow, {required bool isDark}) => [
    BoxShadow(
      color: shadow.withValues(alpha: isDark ? 0.40 : 0.05),
      blurRadius: 24,
      offset: const Offset(0, 6),
      spreadRadius: -6,
    ),
  ];

  static List<BoxShadow> raised(Color shadow, {required bool isDark}) => [
    BoxShadow(
      color: shadow.withValues(alpha: isDark ? 0.55 : 0.09),
      blurRadius: 40,
      offset: const Offset(0, 14),
      spreadRadius: -10,
    ),
  ];

  /// A coloured bloom under an accent element, so the accent looks lit rather
  /// than painted.
  static List<BoxShadow> accentBloom(Color accent, {required bool isDark}) => [
    BoxShadow(
      color: accent.withValues(alpha: isDark ? 0.34 : 0.24),
      blurRadius: 28,
      offset: const Offset(0, 10),
      spreadRadius: -8,
    ),
  ];

  static const List<BoxShadow> none = [];
}
