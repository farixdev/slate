import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

import 'src/app/companion_host.dart';
import 'src/ui/desktop_app.dart';
import 'src/ui/providers.dart';
import 'src/windows/startup_registry.dart';

/// Entry point for the Windows companion.
///
/// Everything that must happen before the first frame happens here: the
/// services start listening, and the window is configured but not yet shown.
/// Showing it only once it is fully laid out avoids the white flash that a
/// Flutter desktop app otherwise gives you on launch.
Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  await windowManager.ensureInitialized();

  final host = CompanionHost.create(
    directory: await CompanionHost.resolveDataDirectory(),
  );
  await host.start();

  // Launched by the Windows startup entry: go straight to the tray. Nobody
  // wants a dashboard in their face every time they sign in.
  final startedHidden = StartupRegistry.launchedAtStartup(arguments);

  const windowOptions = WindowOptions(
    size: Size(1000, 720),
    minimumSize: Size(880, 620),
    center: true,
    backgroundColor: Colors.transparent,
    skipTaskbar: false,
    // The frame is drawn by the app so the companion looks the same as the
    // phone rather than like a stock Windows dialog.
    titleBarStyle: TitleBarStyle.hidden,
    title: 'slate',
  );

  await windowManager.waitUntilReadyToShow(windowOptions, () async {
    // Closing the window puts the app in the tray instead of quitting, which
    // is the whole point of a companion that has to stay reachable.
    await windowManager.setPreventClose(true);

    if (startedHidden) {
      await windowManager.setSkipTaskbar(true);
      return;
    }
    await windowManager.show();
    await windowManager.focus();
  });

  runApp(
    ProviderScope(
      overrides: [hostProvider.overrideWithValue(host)],
      child: DesktopApp(startedHidden: startedHidden),
    ),
  );

  // Release anything the phone was holding before the process goes away, so a
  // shutdown mid-drag cannot leave a mouse button stuck down.
  ProcessSignal.sigint.watch().listen((_) async {
    await host.stop();
    exit(0);
  });
}
