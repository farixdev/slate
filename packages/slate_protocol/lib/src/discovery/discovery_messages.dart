import 'dart:convert';
import 'dart:typed_data';

import 'package:meta/meta.dart';

import '../json_read.dart';
import '../model/device.dart';
import '../protocol_version.dart';

/// Four byte magic that leads every discovery datagram.
///
/// UDP broadcast and multicast ports pick up all kinds of unrelated chatter on
/// a busy network. Checking five cheap bytes before attempting a UTF-8 decode
/// and a JSON parse keeps that noise from turning into wasted work or spurious
/// error logs.
const List<int> kDiscoveryMagic = [0x53, 0x4C, 0x41, 0x54]; // "SLAT"

/// Kind of discovery datagram.
enum DiscoveryKind {
  /// Phone asking "is there a companion out there?".
  probe('probe'),

  /// Desktop announcing itself, either unsolicited or in reply to a probe.
  announce('announce'),

  /// Desktop telling phones it is going away, so they can drop it from the
  /// list immediately instead of waiting for it to time out.
  goodbye('goodbye');

  const DiscoveryKind(this.wireName);

  final String wireName;

  static DiscoveryKind? fromWire(String? value) {
    for (final kind in DiscoveryKind.values) {
      if (kind.wireName == value) return kind;
    }
    return null;
  }
}

/// A discovery datagram, in either direction.
@immutable
class DiscoveryPacket {
  const DiscoveryPacket({
    required this.kind,
    required this.protocolVersion,
    this.deviceId = '',
    this.deviceName = '',
    this.osLabel = '',
    this.platform = DevicePlatform.unknown,
    this.serverPort = kDefaultServerPort,
    this.pairingOpen = false,
    this.replyPort,
  });

  /// Builds the probe a phone broadcasts while the discovery screen is open.
  factory DiscoveryPacket.probe({required String deviceId, int? replyPort}) {
    return DiscoveryPacket(
      kind: DiscoveryKind.probe,
      protocolVersion: kProtocolVersion,
      deviceId: deviceId,
      replyPort: replyPort,
    );
  }

  /// Builds the announcement the desktop sends.
  factory DiscoveryPacket.announce({
    required DeviceIdentity server,
    required int serverPort,
    required bool pairingOpen,
  }) {
    return DiscoveryPacket(
      kind: DiscoveryKind.announce,
      protocolVersion: kProtocolVersion,
      deviceId: server.id,
      deviceName: server.name,
      osLabel: server.osLabel,
      platform: server.platform,
      serverPort: serverPort,
      pairingOpen: pairingOpen,
    );
  }

  final DiscoveryKind kind;
  final int protocolVersion;
  final String deviceId;
  final String deviceName;
  final String osLabel;
  final DevicePlatform platform;

  /// TCP port the WebSocket server is listening on.
  final int serverPort;

  /// Whether the desktop is currently accepting new pairings. Lets the phone
  /// show "Ready to pair" versus "Already set up" before connecting.
  final bool pairingOpen;

  /// UDP port a probing phone wants the reply sent to. Present because a phone
  /// may bind an ephemeral port rather than the well-known one.
  final int? replyPort;

  /// Serialises to a datagram: magic, then a version byte, then JSON.
  Uint8List encode() {
    final body = utf8.encode(
      jsonEncode({
        't': kind.wireName,
        'v': protocolVersion,
        if (deviceId.isNotEmpty) 'id': deviceId,
        if (deviceName.isNotEmpty) 'name': deviceName,
        if (osLabel.isNotEmpty) 'os': osLabel,
        if (platform != DevicePlatform.unknown) 'platform': platform.wireName,
        if (kind == DiscoveryKind.announce) 'port': serverPort,
        if (kind == DiscoveryKind.announce) 'pairing': pairingOpen,
        if (replyPort != null) 'reply': replyPort,
      }),
    );

    final datagram = Uint8List(kDiscoveryMagic.length + 1 + body.length)
      ..setRange(0, kDiscoveryMagic.length, kDiscoveryMagic)
      ..[kDiscoveryMagic.length] = kProtocolVersion & 0xFF
      ..setRange(
        kDiscoveryMagic.length + 1,
        kDiscoveryMagic.length + 1 + body.length,
        body,
      );
    return datagram;
  }

  /// Parses a datagram, returning `null` for anything that is not a
  /// well-formed packet this build understands.
  ///
  /// Never throws. Discovery reads from a socket that anything on the LAN can
  /// write to, so malformed input is the expected case, not an exceptional
  /// one.
  static DiscoveryPacket? decode(Uint8List datagram) {
    if (datagram.length < kDiscoveryMagic.length + 2) return null;
    for (var i = 0; i < kDiscoveryMagic.length; i++) {
      if (datagram[i] != kDiscoveryMagic[i]) return null;
    }

    final version = datagram[kDiscoveryMagic.length];
    if (!isProtocolCompatible(version)) return null;

    final Object? raw;
    try {
      raw = jsonDecode(
        utf8.decode(
          Uint8List.sublistView(datagram, kDiscoveryMagic.length + 1),
          allowMalformed: false,
        ),
      );
    } on FormatException {
      return null;
    }
    if (raw is! Map) return null;

    final json = raw.cast<String, Object?>();
    final kind = DiscoveryKind.fromWire(readStringOrNull(json['t']));
    if (kind == null) return null;

    final reply = json['reply'];
    return DiscoveryPacket(
      kind: kind,
      protocolVersion: readInt(json['v'], version),
      deviceId: readString(json['id']),
      deviceName: readString(json['name']),
      osLabel: readString(json['os']),
      platform: DevicePlatform.fromWire(readStringOrNull(json['platform'])),
      serverPort: readIntInRange(
        json['port'],
        min: 1,
        max: 65535,
        fallback: kDefaultServerPort,
      ),
      pairingOpen: readBool(json['pairing']),
      replyPort: reply is int && reply > 0 && reply <= 65535 ? reply : null,
    );
  }

  /// Reconstructs the identity of the announcing computer.
  DeviceIdentity toIdentity() => DeviceIdentity(
    id: deviceId,
    name: deviceName.isEmpty ? 'Windows PC' : deviceName,
    platform: platform == DevicePlatform.unknown
        ? DevicePlatform.windows
        : platform,
    osLabel: osLabel,
  );

  @override
  String toString() =>
      'DiscoveryPacket(${kind.wireName}, $deviceName, port: $serverPort)';
}
