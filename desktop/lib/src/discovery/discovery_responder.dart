import 'dart:async';
import 'dart:io';

import 'package:slate_protocol/slate_protocol.dart';

import '../diagnostics/diagnostics.dart';

/// Makes the computer findable on the local network.
///
/// Uses UDP rather than mDNS. Windows has no dependable built-in mDNS
/// responder — Bonjour is not present on a stock install — and the Dart mDNS
/// packages are client-side only. Plain UDP works identically on Windows and
/// on both mobile platforms, and it is small enough to reason about
/// completely.
///
/// Findability is covered three ways, because home networks vary enough that
/// no single one is reliable:
///
///  * the phone broadcasts a probe and the desktop answers it directly;
///  * the desktop broadcasts an unsolicited announcement on a timer, for
///    phones that only listen;
///  * both go to the limited broadcast address and to a multicast group, since
///    some access points filter one but not the other.
///
/// If all of that fails, the user can still type an IP address or scan the QR
/// code, so discovery is a convenience rather than a dependency.
class DiscoveryResponder {
  DiscoveryResponder({
    required Diagnostics diagnostics,
    required DeviceIdentity Function() readIdentity,
    required int Function() readServerPort,
    required bool Function() readPairingOpen,
  }) : _diagnostics = diagnostics,
       _readIdentity = readIdentity,
       _readServerPort = readServerPort,
       _readPairingOpen = readPairingOpen;

  /// How often an unsolicited announcement goes out.
  static const Duration announceInterval = Duration(seconds: 3);

  final Diagnostics _diagnostics;
  final DeviceIdentity Function() _readIdentity;
  final int Function() _readServerPort;
  final bool Function() _readPairingOpen;

  RawDatagramSocket? _socket;
  Timer? _announceTimer;
  bool _isRunning = false;
  String _failureMessage = '';

  bool get isRunning => _isRunning;

  /// Plain-language reason discovery is unavailable, or empty when fine.
  String get failureMessage => _failureMessage;

  /// Binds the discovery socket and starts answering probes.
  ///
  /// Never throws. If the port is taken, the desktop simply will not be
  /// auto-discoverable, and the UI falls back to telling the user to connect
  /// manually — a degraded experience, not a broken app.
  Future<void> start() async {
    if (_isRunning) return;

    try {
      final socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        kDiscoveryPort,
        reuseAddress: true,
        reusePort: false,
      );
      socket.broadcastEnabled = true;

      // Multicast is best-effort. Some adapters and some VPN stacks refuse to
      // join a group, and that must not stop broadcast discovery from working.
      try {
        socket.joinMulticast(InternetAddress(kDiscoveryMulticastGroup));
      } on OSError {
        _diagnostics.log(
          LogLevel.warning,
          'Multicast unavailable; using broadcast discovery only.',
        );
      } on SocketException {
        _diagnostics.log(
          LogLevel.warning,
          'Multicast unavailable; using broadcast discovery only.',
        );
      }

      _socket = socket;
      socket.listen(
        _handleSocketEvent,
        onError: (Object _) {},
        cancelOnError: false,
      );

      _isRunning = true;
      _failureMessage = '';
      _announceTimer = Timer.periodic(announceInterval, (_) => _announce());
      _announce();

      _diagnostics.log(
        LogLevel.info,
        'Discovery listening on UDP $kDiscoveryPort',
      );
    } on SocketException {
      _isRunning = false;
      _failureMessage =
          'Another program is using the discovery port, so your phone will '
          'not find this computer automatically. You can still connect by '
          'entering the IP address or scanning the QR code.';
      _diagnostics.log(LogLevel.warning, _failureMessage);
    }
  }

  void _handleSocketEvent(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;

    final datagram = _socket?.receive();
    if (datagram == null) return;

    final packet = DiscoveryPacket.decode(datagram.data);
    // Anything unrecognised is ordinary background noise on a shared port.
    if (packet == null || packet.kind != DiscoveryKind.probe) return;

    // Reply straight back to the prober. A unicast reply reaches the phone
    // even on networks where client-to-client broadcast is filtered.
    _sendTo(
      datagram.address,
      packet.replyPort ?? datagram.port,
      _buildAnnouncement(),
    );
  }

  void _announce() {
    final announcement = _buildAnnouncement();
    _sendTo(InternetAddress('255.255.255.255'), kDiscoveryPort, announcement);
    _sendTo(
      InternetAddress(kDiscoveryMulticastGroup),
      kDiscoveryPort,
      announcement,
    );
  }

  DiscoveryPacket _buildAnnouncement() => DiscoveryPacket.announce(
    server: _readIdentity(),
    serverPort: _readServerPort(),
    pairingOpen: _readPairingOpen(),
  );

  void _sendTo(InternetAddress address, int port, DiscoveryPacket packet) {
    final socket = _socket;
    if (socket == null) return;

    try {
      socket.send(packet.encode(), address, port);
    } on SocketException {
      // A single failed datagram is normal when an interface goes away
      // mid-send; the next announcement will get through.
    } on OSError {
      // As above.
    }
  }

  /// Tells listening phones we are going away, then releases the socket.
  ///
  /// The goodbye is what stops a phone from showing a computer that shut down
  /// thirty seconds ago as still available.
  Future<void> stop() async {
    _announceTimer?.cancel();
    _announceTimer = null;

    final socket = _socket;
    if (socket != null) {
      final identity = _readIdentity();
      final goodbye = DiscoveryPacket(
        kind: DiscoveryKind.goodbye,
        protocolVersion: kProtocolVersion,
        deviceId: identity.id,
        deviceName: identity.name,
      );
      _sendTo(InternetAddress('255.255.255.255'), kDiscoveryPort, goodbye);
      _sendTo(
        InternetAddress(kDiscoveryMulticastGroup),
        kDiscoveryPort,
        goodbye,
      );

      socket.close();
    }

    _socket = null;
    _isRunning = false;
  }
}
