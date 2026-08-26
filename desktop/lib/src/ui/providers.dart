import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/companion_host.dart';
import '../diagnostics/diagnostics.dart';
import '../input/input_injector.dart';
import '../networking/trackpad_server.dart';
import '../pairing/pairing_service.dart';
import '../settings/desktop_settings.dart';

/// The running companion.
///
/// Overridden at the root with the instance `main` already started, so the UI
/// never has to deal with a half-initialised host or an async gate before its
/// first frame.
final hostProvider = Provider<CompanionHost>(
  (ref) => throw StateError(
    'hostProvider must be overridden in main() with the started CompanionHost.',
  ),
);

final settingsProvider = Provider<DesktopSettings>(
  (ref) => ref.watch(hostProvider).settings,
);

final pairingProvider = Provider<PairingService>(
  (ref) => ref.watch(hostProvider).pairing,
);

final serverProvider = Provider<TrackpadServer>(
  (ref) => ref.watch(hostProvider).server,
);

final diagnosticsProvider = Provider<Diagnostics>(
  (ref) => ref.watch(hostProvider).diagnostics,
);

final injectorProvider = Provider<InputInjector>(
  (ref) => ref.watch(hostProvider).injector,
);

/// Which page the sidebar has selected.
enum DesktopPage {
  dashboard('Trackpad'),
  devices('Devices'),
  settings('Settings'),
  diagnostics('Diagnostics');

  const DesktopPage(this.label);

  final String label;
}

/// Current page. A plain notifier rather than a router: the companion is a
/// single window with four panels and no deep links, so a full routing stack
/// would be machinery with nothing to do.
class PageController extends Notifier<DesktopPage> {
  @override
  DesktopPage build() => DesktopPage.dashboard;

  void select(DesktopPage page) => state = page;
}

final pageProvider = NotifierProvider<PageController, DesktopPage>(
  PageController.new,
);
