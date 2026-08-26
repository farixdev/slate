/// Wire protocol version negotiated between the phone and the Windows
/// companion.
///
/// The version is bumped whenever an existing message *changes shape*. Adding
/// a brand new opcode or a new optional JSON field does not require a bump —
/// both sides are required to ignore what they do not understand, which is
/// what lets the protocol evolve without a lockstep upgrade.
library;

/// Version this build speaks.
const int kProtocolVersion = 1;

/// Oldest peer version this build can still talk to.
const int kMinSupportedProtocolVersion = 1;

/// True when a peer advertising [peerVersion] can be served by this build.
bool isProtocolCompatible(int peerVersion) =>
    peerVersion >= kMinSupportedProtocolVersion &&
    peerVersion <= kProtocolVersion;

/// Default TCP port the desktop companion listens on for WebSocket sessions.
const int kDefaultServerPort = 45770;

/// Default UDP port used for local network discovery.
const int kDiscoveryPort = 45771;

/// Multicast group used as a supplement to subnet broadcast, for networks
/// where broadcast traffic is filtered but multicast is not.
const String kDiscoveryMulticastGroup = '239.255.77.71';

/// Interval at which either peer sends a heartbeat.
const Duration kHeartbeatInterval = Duration(seconds: 2);

/// A session is considered dead when no traffic arrives for this long.
const Duration kSessionTimeout = Duration(seconds: 8);
