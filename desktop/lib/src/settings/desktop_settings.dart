import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:slate_protocol/slate_protocol.dart';

import '../input/gesture_bindings.dart';
import '../storage/atomic_file.dart';
import '../windows/startup_registry.dart';
import '../windows/win_system.dart';

/// Everything the desktop companion remembers between launches.
///
/// The trackpad half of this is shared with the phone and travels over the
/// wire; the window and startup half is local to this machine. They live in
/// one store because they are saved together, but only [trackpad] is ever
/// synced.
class DesktopSettings extends ChangeNotifier {
  DesktopSettings(this._file);

  final File _file;

  /// Identity of this computer as the phone sees it.
  ///
  /// The id is minted once and kept, so a phone recognises the same computer
  /// after a rename or a change of IP address.
  String _serverId = '';
  String _computerName = '';

  TrackpadSettings _trackpad = TrackpadSettings.defaults;
  GestureBindings _gestures = GestureBindings.defaults;

  bool _minimiseToTray = true;
  bool _showTrayNotifications = true;

  Future<void> _pendingWrite = Future<void>.value();

  String get serverId => _serverId;
  String get computerName => _computerName;
  TrackpadSettings get trackpad => _trackpad;
  GestureBindings get gestures => _gestures;
  bool get minimiseToTray => _minimiseToTray;
  bool get showTrayNotifications => _showTrayNotifications;

  /// Read live from the registry rather than cached, so the toggle reflects
  /// reality even if something else changed the Run key.
  bool get startWithWindows => StartupRegistry.isEnabled();

  DeviceIdentity get identity => DeviceIdentity(
    id: _serverId,
    name: _computerName,
    platform: DevicePlatform.windows,
    osLabel: WinSystem.osLabel(),
  );

  /// Loads from disk, filling in defaults for a first run.
  Future<void> load() async {
    final raw = await readJsonSafely(_file);
    final json = raw is Map
        ? raw.cast<String, Object?>()
        : const <String, Object?>{};

    _serverId = readString(json['serverId']);
    if (_serverId.isEmpty) {
      _serverId = PairingCrypto.generateDeviceId();
    }

    _computerName = readString(json['computerName']).trim();
    if (_computerName.isEmpty) {
      _computerName = WinSystem.computerName();
    }

    _trackpad = TrackpadSettings.fromJson(readMap(json['trackpad']));
    _gestures = GestureBindings.fromJson(readMap(json['gestures']));
    _minimiseToTray = readBool(json['minimiseToTray'], true);
    _showTrayNotifications = readBool(json['showTrayNotifications'], true);

    notifyListeners();

    // A first run has an id that has never been written; persist it now so the
    // phone sees a stable identity from the very first pairing.
    if (!json.containsKey('serverId')) unawaited(_persist());
  }

  /// Applies a locally made change and bumps the revision so the phone adopts
  /// it rather than echoing its own older copy back.
  void updateTrackpad(TrackpadSettings settings) {
    _trackpad = settings.bumped();
    notifyListeners();
    unawaited(_persist());
  }

  /// Applies settings that arrived from the phone.
  ///
  /// Ignores anything not strictly newer than what we already have. Without
  /// this check, two peers that both save and re-broadcast would trade the
  /// same payload back and forth indefinitely.
  bool adoptFromPeer(TrackpadSettings settings) {
    if (settings.revision <= _trackpad.revision) return false;

    _trackpad = settings;
    notifyListeners();
    unawaited(_persist());
    return true;
  }

  void updateGestures(GestureBindings gestures) {
    _gestures = gestures;
    notifyListeners();
    unawaited(_persist());
  }

  void renameComputer(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed == _computerName) return;

    _computerName = trimmed;
    notifyListeners();
    unawaited(_persist());
  }

  void setMinimiseToTray(bool value) {
    if (_minimiseToTray == value) return;
    _minimiseToTray = value;
    notifyListeners();
    unawaited(_persist());
  }

  void setShowTrayNotifications(bool value) {
    if (_showTrayNotifications == value) return;
    _showTrayNotifications = value;
    notifyListeners();
    unawaited(_persist());
  }

  /// Toggles the Windows startup entry. Returns whether it took effect.
  bool setStartWithWindows(bool value) {
    final ok = StartupRegistry.setEnabled(value);
    notifyListeners();
    return ok;
  }

  Future<void> _persist() {
    _pendingWrite = _pendingWrite.then(
      (_) => writeJsonAtomically(_file, {
        'serverId': _serverId,
        'computerName': _computerName,
        'trackpad': _trackpad.toJson(),
        'gestures': _gestures.toJson(),
        'minimiseToTray': _minimiseToTray,
        'showTrayNotifications': _showTrayNotifications,
      }).then((_) {}),
    );
    return _pendingWrite;
  }
}
