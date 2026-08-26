import 'dart:async';
import 'dart:io';

import 'package:meta/meta.dart';
import 'package:slate_protocol/slate_protocol.dart';

/// A computer the phone has found on the network.
@immutable
class DiscoveredComputer {
  const DiscoveredComputer({
    required this.identity,
    required this.host,
    required this.port,
    required this.pairingOpen,
    required this.lastSeen,
  });

  final DeviceIdentity identity;
  final String host;
  final int port;

  /// Whether the computer is currently accepting new pairings, so the phone
  /// can say "Ready to pair" instead of discovering that only after connecting.
  final bool pairingOpen;

  final DateTime lastSeen;

  String get id => identity.id;
  String get name => identity.name;
  String get osLabel => identity.osLabel;

  DiscoveredComputer copyWith({bool? pairingOpen, DateTime? lastSeen}) =>
      DiscoveredComputer(
        identity: identity,
        host: host,
        port: port,
        pairingOpen: pairingOpen ?? this.pairingOpen,
        lastSeen: lastSeen ?? this.lastSeen,
      );

  @override
  bool operator ==(Object other) =>
      other is DiscoveredComputer &&
      other.id == id &&
      other.host == host &&
      other.port == port;

  @override
  int get hashCode => Object.hash(id, host, port);

  @override
  String toString() => 'DiscoveredComputer($name at $host:$port)';
}

/// Finds slate companions on the local network.
///
/// Probes actively rather than waiting to be told: the phone sends a probe to
/// the limited broadcast address and to the multicast group, and any companion
/// that hears it replies directly. Unsolicited announcements from the desktop
/// are picked up too, so a computer that started after the phone did still
/// appears without another probe.
///
/// Every failure mode here is silent by design. A network that blocks
/// broadcast, a VPN that swallows multicast, a phone with Wi-Fi off — all of
/// them mean "no computers found", which the UI already knows how to explain,
/// alongside the manual-address and QR paths that do not need discovery at all.
class DiscoveryClient {
  DiscoveryClient({required this.deviceId});

  /// How often a probe goes out while discovery is running.
  static const Duration probeInterval = Duration(milliseconds: 1200);

  /// A computer that has not been heard from for this long is dropped.
  static const Duration staleAfter = Duration(seconds: 12);

  final String deviceId;

  RawDatagramSocket? _socket;
  Timer? _probeTimer;
  Timer? _sweepTimer;

  final Map<String, DiscoveredComputer> _found = {};
  final StreamController<List<DiscoveredComputer>> _controller =
      StreamController<List<DiscoveredComputer>>.broadcast();

  bool _isRunning = false;

  bool get isRunning => _isRunning;

  /// Emits the current list whenever it changes.
  Stream<List<DiscoveredComputer>> get computers => _controller.stream;

  List<DiscoveredComputer> get current =>
      _found.values.toList(growable: false)
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  /// Starts probing. Safe to call when already running.
  ///
  /// Returns whether a socket could be bound. `false` means the UI should go
  /// straight to offering manual connection.
  Future<bool> start() async {
    if (_isRunning) return true;

    try {
      // Port 0: bind an ephemeral port rather than competing for the
      // well-known one, which the desktop companion may already hold on this
      // machine, and tell the desktop where to reply.
      final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;

      try {
        socket.joinMulticast(InternetAddress(kDiscoveryMulticastGroup));
      } on OSError {
        // Broadcast alone still works on most networks.
      } on SocketException {
        // As above.
      }

      _socket = socket;
      socket.listen(
        _handleSocketEvent,
        onError: (Object _) {},
        cancelOnError: false,
      );

      _isRunning = true;
      _probeTimer = Timer.periodic(probeInterval, (_) => _sendProbe());
      _sweepTimer = Timer.periodic(staleAfter, (_) => _dropStale());
      _sendProbe();
      return true;
    } on SocketException {
      _isRunning = false;
      return false;
    }
  }

  void _handleSocketEvent(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;

    final datagram = _socket?.receive();
    if (datagram == null) return;

    final packet = DiscoveryPacket.decode(datagram.data);
    if (packet == null) return;

    switch (packet.kind) {
      case DiscoveryKind.announce:
        if (packet.deviceId.isEmpty) return;
        final computer = DiscoveredComputer(
          identity: packet.toIdentity(),
          host: datagram.address.address,
          port: packet.serverPort,
          pairingOpen: packet.pairingOpen,
          lastSeen: DateTime.now(),
        );
        // Replace rather than merge: the announcement is the source of truth,
        // including a computer that moved to a new address.
        _found[computer.id] = computer;
        _emit();

      case DiscoveryKind.goodbye:
        if (_found.remove(packet.deviceId) != null) _emit();

      case DiscoveryKind.probe:
        // Another phone looking for a computer. Not our business.
        break;
    }
  }

  void _sendProbe() {
    final socket = _socket;
    if (socket == null) return;

    final probe = DiscoveryPacket.probe(
      deviceId: deviceId,
      replyPort: socket.port,
    ).encode();

    for (final target in const ['255.255.255.255', kDiscoveryMulticastGroup]) {
      try {
        socket.send(probe, InternetAddress(target), kDiscoveryPort);
      } on SocketException {
        // One failed datagram; the next probe will try again.
      } on OSError {
        // As above.
      }
    }
  }

  void _dropStale() {
    final cutoff = DateTime.now().subtract(staleAfter);
    final before = _found.length;
    _found.removeWhere((_, computer) => computer.lastSeen.isBefore(cutoff));
    if (_found.length != before) _emit();
  }

  void _emit() {
    if (_controller.isClosed) return;
    _controller.add(current);
  }

  /// Clears the list without stopping. Used by "Try again".
  void reset() {
    _found.clear();
    _emit();
    _sendProbe();
  }

  Future<void> stop() async {
    _probeTimer?.cancel();
    _sweepTimer?.cancel();
    _probeTimer = null;
    _sweepTimer = null;

    _socket?.close();
    _socket = null;
    _isRunning = false;
  }

  Future<void> dispose() async {
    await stop();
    await _controller.close();
  }
}
