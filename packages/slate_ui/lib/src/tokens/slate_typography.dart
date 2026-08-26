import 'package:flutter/widgets.dart';

/// The slate type scale.
///
/// Built on each platform's own UI font rather than a bundled webfont. That is
/// a deliberate choice, not a shortcut: system text renders with the hinting
/// and optical sizing the OS was tuned for, it costs nothing to load, and it
/// makes the app feel native on a phone and on Windows at the same time. The
/// personality comes from the scale, the weights, and the tracking — which is
/// where it comes from in most well-set interfaces anyway.
///
/// Two rules run through the scale:
///
///  * Large text gets negative tracking, small text gets positive. Type set at
///    32pt with default spacing looks loose; type set at 12pt with default
///    spacing looks cramped.
///  * Numbers that update in place — latency, packet counts, the pairing code —
///    use tabular figures, so a digit changing does not make the row twitch.
@immutable
class SlateTypography {
  const SlateTypography({required this.color, required this.secondaryColor});

  final Color color;
  final Color secondaryColor;

  /// Monospaced stack for codes and live numbers, in preference order across
  /// Windows, Android, and iOS.
  static const List<String> monoFallback = [
    'Cascadia Mono',
    'Consolas',
    'Roboto Mono',
    'Menlo',
    'monospace',
  ];

  /// Keeps digits the same width so live values do not jitter.
  static const FontFeature _tabular = FontFeature.tabularFigures();

  /// The one big statement per screen.
  TextStyle get display => TextStyle(
    color: color,
    fontSize: 34,
    height: 1.12,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.9,
  );

  /// Screen titles.
  TextStyle get title => TextStyle(
    color: color,
    fontSize: 24,
    height: 1.2,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.45,
  );

  /// Section and card headings.
  TextStyle get headline => TextStyle(
    color: color,
    fontSize: 18,
    height: 1.3,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.2,
  );

  /// The default reading size.
  TextStyle get body => TextStyle(
    color: color,
    fontSize: 15,
    height: 1.45,
    fontWeight: FontWeight.w400,
  );

  /// Body weight for a row's primary line.
  TextStyle get bodyStrong => TextStyle(
    color: color,
    fontSize: 15,
    height: 1.35,
    fontWeight: FontWeight.w500,
    letterSpacing: -0.1,
  );

  /// Supporting copy under a heading or a row.
  TextStyle get bodyMuted => TextStyle(
    color: secondaryColor,
    fontSize: 14,
    height: 1.45,
    fontWeight: FontWeight.w400,
  );

  /// Buttons and field labels.
  TextStyle get label => TextStyle(
    color: color,
    fontSize: 13,
    height: 1.2,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.1,
  );

  /// The smallest supporting text.
  TextStyle get caption => TextStyle(
    color: secondaryColor,
    fontSize: 12,
    height: 1.3,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.15,
  );

  /// All-caps section eyebrow. Wide tracking is what makes small caps legible.
  TextStyle get overline => TextStyle(
    color: secondaryColor,
    fontSize: 11,
    height: 1.2,
    fontWeight: FontWeight.w700,
    letterSpacing: 1.1,
  );

  /// Live numbers: latency, counters.
  TextStyle get metric => TextStyle(
    color: color,
    fontSize: 26,
    height: 1.1,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.6,
    fontFeatures: const [_tabular],
  );

  /// Small live numbers inside a row.
  TextStyle get metricSmall => TextStyle(
    color: color,
    fontSize: 14,
    height: 1.2,
    fontWeight: FontWeight.w600,
    fontFeatures: const [_tabular],
  );

  /// The pairing code, set as large as it can go and spaced so it can be read
  /// aloud across a room.
  TextStyle get pairingCode => TextStyle(
    color: color,
    fontSize: 44,
    height: 1.1,
    fontWeight: FontWeight.w600,
    letterSpacing: 6,
    fontFamilyFallback: monoFallback,
    fontFeatures: const [_tabular],
  );

  /// Log lines and technical values.
  TextStyle get mono => TextStyle(
    color: secondaryColor,
    fontSize: 12,
    height: 1.5,
    fontWeight: FontWeight.w400,
    fontFamilyFallback: monoFallback,
    fontFeatures: const [_tabular],
  );
}
