import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:slate_ui/slate_ui.dart';

import '../tray/tray_controller.dart';
import 'providers.dart';
import 'window_shell.dart';

/// The root of the Windows companion.
///
/// Dark by default and not switchable. Unlike the phone, this window mostly
/// sits behind other things or lives in the tray, and a bright panel appearing
/// over a dark desktop is jarring; committing to one look also means the tray
/// icon, the window chrome, and the dashboard can be tuned as one piece.
class DesktopApp extends ConsumerStatefulWidget {
  const DesktopApp({this.startedHidden = false, super.key});

  final bool startedHidden;

  @override
  ConsumerState<DesktopApp> createState() => _DesktopAppState();
}

class _DesktopAppState extends ConsumerState<DesktopApp> {
  late final TrayController _tray;

  @override
  void initState() {
    super.initState();

    _tray = TrayController(
      host: ref.read(hostProvider),
      onOpenDashboard: () =>
          ref.read(pageProvider.notifier).select(DesktopPage.dashboard),
      onOpenSettings: () =>
          ref.read(pageProvider.notifier).select(DesktopPage.settings),
    );
    _tray.initialise();
  }

  @override
  void dispose() {
    _tray.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = SlateThemeBuilder.colorsFor(Brightness.dark, SlateAccent.iris);

    return MaterialApp(
      title: 'slate',
      debugShowCheckedModeBanner: false,
      theme: SlateThemeBuilder.material(colors),
      home: SlateTheme(
        data: SlateThemeData(colors: colors),
        child: const WindowShell(),
      ),
    );
  }
}
