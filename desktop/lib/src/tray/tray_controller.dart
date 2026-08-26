import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../app/companion_host.dart';
import '../diagnostics/diagnostics.dart';

/// The system tray icon and its menu.
///
/// The companion spends most of its life here rather than in a window. A
/// wireless trackpad has to be reachable the moment a phone connects, which
/// means the process outlives its window — so the tray is the app's real
/// presence, and the dashboard is something the user opens when they want it.
class TrayController with TrayListener {
  TrayController({
    required CompanionHost host,
    required this.onOpenDashboard,
    required this.onOpenSettings,
  }) : _host = host;

  static const String _iconAsset = 'assets/slate_icon.ico';

  final CompanionHost _host;
  final VoidCallback onOpenDashboard;
  final VoidCallback onOpenSettings;

  Timer? _refreshTimer;
  String? _lastTooltip;

  Future<void> initialise() async {
    if (!Platform.isWindows) return;

    try {
      await trayManager.setIcon(await _resolveIconPath());
      trayManager.addListener(this);
      await _rebuildMenu();

      // The menu is a snapshot, so it has to be rebuilt as the state behind it
      // changes. Every two seconds is often enough for a menu a user opens
      // occasionally, and cheap enough to ignore.
      _refreshTimer = Timer.periodic(
        const Duration(seconds: 2),
        (_) => _rebuildMenu(),
      );

      _host.server.addListener(_rebuildMenu);
      _host.pairing.addListener(_rebuildMenu);
    } on Exception {
      // A missing tray is a degraded experience, not a fatal one; the window
      // still works and the server is already listening.
      _host.diagnostics.log(
        LogLevel.warning,
        'The system tray icon could not be created.',
      );
    }
  }

  /// Copies the packaged icon to a real file on disk.
  ///
  /// The tray API needs a filesystem path, and a Flutter asset lives inside the
  /// bundle rather than as a loose file, so it has to be extracted once.
  Future<String> _resolveIconPath() async {
    final directory = await getApplicationSupportDirectory();
    final file = File('${directory.path}${Platform.pathSeparator}tray.ico');

    if (!await file.exists()) {
      final bytes = await rootBundle.load(_iconAsset);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
    }
    return file.path;
  }

  Future<void> _rebuildMenu() async {
    if (!Platform.isWindows) return;

    final session = _host.server.activeSession;
    final deviceName = session?.device?.name;
    final isConnected = session?.isActive ?? false;

    final status = switch ((isConnected, _host.server.status.isListening)) {
      (true, _) => 'Connected to ${deviceName ?? 'a phone'}',
      (false, true) => 'Waiting for a phone',
      (false, false) => 'Not listening',
    };

    // Windows truncates a tooltip and redraws it on every set; skipping an
    // unchanged one stops the icon flickering every two seconds.
    if (status != _lastTooltip) {
      _lastTooltip = status;
      try {
        await trayManager.setToolTip('slate — $status');
      } on Exception {
        // Cosmetic only.
      }
    }

    try {
      await trayManager.setContextMenu(
        Menu(
          items: [
            MenuItem(key: 'status', label: status, disabled: true),
            MenuItem.separator(),
            MenuItem(key: 'open', label: 'Open dashboard'),
            MenuItem(key: 'settings', label: 'Settings'),
            MenuItem.separator(),
            if (isConnected)
              MenuItem(
                key: 'disconnect',
                label: 'Disconnect ${deviceName ?? 'phone'}',
              ),
            MenuItem.checkbox(
              key: 'pairing',
              label: 'Accept new phones',
              checked: _host.pairing.isOpen,
            ),
            MenuItem.checkbox(
              key: 'startup',
              label: 'Start with Windows',
              checked: _host.settings.startWithWindows,
            ),
            MenuItem.separator(),
            MenuItem(key: 'quit', label: 'Quit slate'),
          ],
        ),
      );
    } on Exception {
      // The menu will be rebuilt on the next tick.
    }
  }

  /// A left click opens the dashboard, which is what people expect from a tray
  /// icon whether or not it is documented anywhere.
  @override
  void onTrayIconMouseDown() => unawaited(_showWindow());

  @override
  void onTrayIconRightMouseDown() => unawaited(trayManager.popUpContextMenu());

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'open':
        onOpenDashboard();
        unawaited(_showWindow());
      case 'settings':
        onOpenSettings();
        unawaited(_showWindow());
      case 'disconnect':
        unawaited(_host.server.disconnectActive());
      case 'pairing':
        if (_host.pairing.isOpen) {
          _host.pairing.closePairing();
        } else {
          _host.pairing.openPairing();
        }
        unawaited(_rebuildMenu());
      case 'startup':
        _host.settings.setStartWithWindows(!_host.settings.startWithWindows);
        unawaited(_rebuildMenu());
      case 'quit':
        unawaited(_quit());
    }
  }

  Future<void> _showWindow() async {
    await windowManager.setSkipTaskbar(false);
    await windowManager.show();
    await windowManager.focus();
  }

  /// The only path that actually ends the process.
  ///
  /// Stops the server first so the phone is told the computer is going away,
  /// and so anything it was holding is released rather than being left down.
  Future<void> _quit() async {
    await _host.stop();
    await trayManager.destroy();
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
  }

  void dispose() {
    _refreshTimer?.cancel();
    _host.server.removeListener(_rebuildMenu);
    _host.pairing.removeListener(_rebuildMenu);
    trayManager.removeListener(this);
  }
}
