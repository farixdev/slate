import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:slate_protocol/slate_protocol.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Establishes and remembers who this phone is.
///
/// The identifier is random and minted once on first launch, not derived from
/// any hardware id. That is deliberate: a hardware identifier would follow the
/// user across reinstalls and could be correlated with other apps, and nothing
/// here needs that. Clearing app data gives a genuinely clean slate.
class DeviceIdentityStore {
  DeviceIdentityStore(this._preferences);

  static const String _idKey = 'slate.device.id';
  static const String _nameKey = 'slate.device.name';

  final SharedPreferences _preferences;

  DeviceIdentity? _cached;

  DeviceIdentity get identity =>
      _cached ??
      const DeviceIdentity(
        id: '',
        name: 'Phone',
        platform: DevicePlatform.unknown,
      );

  /// Loads the stored identity, creating one on first run.
  Future<DeviceIdentity> load() async {
    var id = _preferences.getString(_idKey);
    if (id == null || id.isEmpty) {
      id = PairingCrypto.generateDeviceId();
      await _preferences.setString(_idKey, id);
    }

    final storedName = _preferences.getString(_nameKey);
    final name = (storedName != null && storedName.trim().isNotEmpty)
        ? storedName.trim()
        : await _defaultName();

    _cached = DeviceIdentity(
      id: id,
      name: name,
      platform: _platform,
      osLabel: await _osLabel(),
      appVersion: '1.0.0',
    );
    return _cached!;
  }

  /// Renames this phone as the computer will show it.
  Future<void> rename(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;

    await _preferences.setString(_nameKey, trimmed);
    _cached = _cached?.copyWith(name: trimmed);
  }

  static DevicePlatform get _platform {
    if (Platform.isAndroid) return DevicePlatform.android;
    if (Platform.isIOS) return DevicePlatform.ios;
    return DevicePlatform.unknown;
  }

  /// A name the user will recognise on the desktop's device list.
  ///
  /// Falls back through progressively less specific options rather than
  /// failing: an unnamed device in the list would be worse than a generic one.
  Future<String> _defaultName() async {
    final info = DeviceInfoPlugin();
    try {
      if (Platform.isAndroid) {
        final android = await info.androidInfo;
        final model = android.model.trim();
        if (model.isNotEmpty) return model;
        final brand = android.brand.trim();
        if (brand.isNotEmpty) return brand;
      } else if (Platform.isIOS) {
        final ios = await info.iosInfo;
        final name = ios.name.trim();
        if (name.isNotEmpty) return name;
        final model = ios.utsname.machine.trim();
        if (model.isNotEmpty) return model;
      }
    } on Exception {
      // Device info is a nicety; never let it stop the app from starting.
    }
    return Platform.isIOS ? 'iPhone' : 'Phone';
  }

  Future<String> _osLabel() async {
    final info = DeviceInfoPlugin();
    try {
      if (Platform.isAndroid) {
        final android = await info.androidInfo;
        return 'Android ${android.version.release}';
      }
      if (Platform.isIOS) {
        final ios = await info.iosInfo;
        return '${ios.systemName} ${ios.systemVersion}';
      }
    } on Exception {
      // As above.
    }
    return Platform.operatingSystem;
  }
}
