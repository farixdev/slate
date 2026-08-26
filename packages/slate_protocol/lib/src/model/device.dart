import 'package:meta/meta.dart';

import '../json_read.dart';

/// Broad platform family of a peer. Used for iconography and for deciding
/// which platform-specific affordances to offer.
enum DevicePlatform {
  android('android'),
  ios('ios'),
  windows('windows'),
  unknown('unknown');

  const DevicePlatform(this.wireName);

  final String wireName;

  static DevicePlatform fromWire(String? value) {
    for (final platform in DevicePlatform.values) {
      if (platform.wireName == value) return platform;
    }
    return DevicePlatform.unknown;
  }
}

/// Stable identity of a phone or a computer.
///
/// [id] is a random opaque identifier minted once on first launch and kept for
/// the lifetime of the install. It is deliberately not derived from any
/// hardware identifier: nothing here should be able to fingerprint a device
/// across reinstalls, and a user who wants a clean slate gets one by clearing
/// app data.
@immutable
class DeviceIdentity {
  const DeviceIdentity({
    required this.id,
    required this.name,
    required this.platform,
    this.osLabel = '',
    this.appVersion = '',
  });

  /// Random opaque device identifier.
  final String id;

  /// Human-facing name, e.g. `Faris-PC` or `Faris's iPhone`.
  final String name;

  final DevicePlatform platform;

  /// Marketing-style OS label for display, e.g. `Windows 11`.
  final String osLabel;

  final String appVersion;

  DeviceIdentity copyWith({String? name, String? osLabel, String? appVersion}) {
    return DeviceIdentity(
      id: id,
      name: name ?? this.name,
      platform: platform,
      osLabel: osLabel ?? this.osLabel,
      appVersion: appVersion ?? this.appVersion,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'platform': platform.wireName,
    if (osLabel.isNotEmpty) 'os': osLabel,
    if (appVersion.isNotEmpty) 'appVersion': appVersion,
  };

  /// Reads an identity from an untrusted map.
  ///
  /// Every field is defensively coerced: this parses data that arrived over
  /// the network, so a missing or wrong-typed field must degrade to a default
  /// rather than throw.
  static DeviceIdentity fromJson(Map<String, Object?> json) {
    final name = readString(json['name']).trim();
    return DeviceIdentity(
      id: readString(json['id']),
      name: name.isEmpty ? 'Unknown device' : name,
      platform: DevicePlatform.fromWire(readStringOrNull(json['platform'])),
      osLabel: readString(json['os']),
      appVersion: readString(json['appVersion']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DeviceIdentity &&
      other.id == id &&
      other.name == name &&
      other.platform == platform &&
      other.osLabel == osLabel &&
      other.appVersion == appVersion;

  @override
  int get hashCode => Object.hash(id, name, platform, osLabel, appVersion);

  @override
  String toString() => 'DeviceIdentity($name, ${platform.wireName}, id: $id)';
}
