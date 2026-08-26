import 'dart:io';

import 'package:win32_registry/win32_registry.dart';

import 'win_system.dart';

/// Registers the companion to launch when the user signs in.
///
/// Writes to `HKCU\...\Run` rather than the machine-wide `HKLM` key. That is
/// deliberate: the per-user key needs no administrator rights, so enabling the
/// option never triggers a UAC prompt, and it only affects the person who
/// asked for it rather than everyone who uses the PC.
abstract final class StartupRegistry {
  static const String _runKeyPath =
      r'Software\Microsoft\Windows\CurrentVersion\Run';

  /// Value name under the Run key. Stable, so toggling never orphans an entry.
  static const String _valueName = 'slate';

  /// Flag appended to the launch command so the app knows to start hidden.
  ///
  /// Nobody wants a dashboard window in their face every time they log in; the
  /// app belongs in the tray until they ask for it.
  static const String startupFlag = '--startup';

  /// Whether the app is currently registered to start with Windows.
  ///
  /// Returns `false` rather than throwing if the registry cannot be read, since
  /// a locked-down machine should degrade to "not enabled" rather than break
  /// the settings screen.
  static bool isEnabled() {
    if (!Platform.isWindows) return false;
    try {
      final key = Registry.openPath(
        RegistryHive.currentUser,
        path: _runKeyPath,
        desiredAccessRights: AccessRights.readOnly,
      );
      try {
        return key.getStringValue(_valueName) != null;
      } finally {
        key.close();
      }
    } on Exception {
      return false;
    }
  }

  /// Turns the startup entry on or off.
  ///
  /// Returns whether the registry now reflects the requested state.
  static bool setEnabled(bool enabled) {
    if (!Platform.isWindows) return false;
    try {
      final key = Registry.openPath(
        RegistryHive.currentUser,
        path: _runKeyPath,
        desiredAccessRights: AccessRights.allAccess,
      );
      try {
        if (enabled) {
          // Quoted because Program Files paths contain spaces, and an unquoted
          // path there is a classic unquoted-service-path problem.
          key.createValue(
            RegistryValue.string(
              _valueName,
              '"${WinSystem.executablePath()}" $startupFlag',
            ),
          );
        } else {
          key.deleteValue(_valueName);
        }
        return true;
      } finally {
        key.close();
      }
    } on Exception {
      return false;
    }
  }

  /// True when this process was launched by the startup entry.
  static bool launchedAtStartup(List<String> arguments) =>
      arguments.contains(startupFlag);
}
