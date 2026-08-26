/// The slate design system.
///
/// One visual language, shared by the phone app and the Windows companion. Both
/// import this package, so a change to a colour, a radius, or a motion curve
/// lands in both products at once and they cannot drift apart.
///
/// The system is deliberately small: one card, one button, one switch, one
/// slider, one row. Anything a screen needs beyond that is composed from these
/// rather than invented locally, which is what keeps two applications built by
/// different code paths looking like one product.
library;

export 'src/tokens/slate_colors.dart';
export 'src/tokens/slate_metrics.dart';
export 'src/tokens/slate_theme.dart';
export 'src/tokens/slate_typography.dart';
export 'src/widgets/slate_button.dart';
export 'src/widgets/slate_controls.dart';
export 'src/widgets/slate_rows.dart';
export 'src/widgets/slate_scaffold.dart';
export 'src/widgets/slate_status.dart';
export 'src/widgets/slate_surface.dart';
