import 'package:slate_protocol/slate_protocol.dart';

/// A phone the user has authorised, together with the secret that proves it.
///
/// The token is the whole security story: possession of it, demonstrated
/// through an HMAC over a fresh challenge, is what separates an authorised
/// phone from any other device on the same Wi-Fi.
class PairedDevice {
  const PairedDevice({
    required this.id,
    required this.name,
    required this.platform,
    required this.token,
    required this.pairedAt,
    required this.lastSeenAt,
    this.osLabel = '',
  });

  final String id;

  /// Display name. The user can rename this without affecting the pairing.
  final String name;

  final DevicePlatform platform;

  /// Base64 shared secret. Never leaves this machine after it is issued.
  final String token;

  final DateTime pairedAt;
  final DateTime lastSeenAt;
  final String osLabel;

  DeviceIdentity get identity =>
      DeviceIdentity(id: id, name: name, platform: platform, osLabel: osLabel);

  PairedDevice copyWith({String? name, DateTime? lastSeenAt}) => PairedDevice(
    id: id,
    name: name ?? this.name,
    platform: platform,
    token: token,
    pairedAt: pairedAt,
    lastSeenAt: lastSeenAt ?? this.lastSeenAt,
    osLabel: osLabel,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'platform': platform.wireName,
    'token': token,
    'pairedAt': pairedAt.toIso8601String(),
    'lastSeenAt': lastSeenAt.toIso8601String(),
    'os': osLabel,
  };

  /// Reads a record from disk.
  ///
  /// Returns `null` for anything unusable rather than throwing: a corrupted or
  /// hand-edited devices file should cost the user one re-pair, not a desktop
  /// app that refuses to launch.
  static PairedDevice? fromJson(Map<String, Object?> json) {
    final id = readString(json['id']);
    final token = readString(json['token']);
    if (id.isEmpty || token.isEmpty) return null;

    final now = DateTime.now();
    return PairedDevice(
      id: id,
      name: readString(json['name'], 'Phone'),
      platform: DevicePlatform.fromWire(readStringOrNull(json['platform'])),
      token: token,
      pairedAt: DateTime.tryParse(readString(json['pairedAt'])) ?? now,
      lastSeenAt: DateTime.tryParse(readString(json['lastSeenAt'])) ?? now,
      osLabel: readString(json['os']),
    );
  }

  @override
  String toString() => 'PairedDevice($name, ${platform.wireName}, id: $id)';
}
