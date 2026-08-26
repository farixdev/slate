import 'package:meta/meta.dart';
import 'package:slate_protocol/slate_protocol.dart';

/// Where the link to a computer currently stands.
///
/// These are the states the connection UI renders, one to one. Keeping them
/// explicit rather than deriving them from booleans is what lets every screen
/// show an honest, specific message instead of a generic spinner.
enum LinkState {
  /// Nothing attempted yet.
  idle,

  /// Looking for computers on the network.
  discovering,

  /// TCP and handshake in progress.
  connecting,

  /// Waiting on a pairing code or a QR token to be accepted.
  pairing,

  /// Authenticated. Input is flowing.
  connected,

  /// The link dropped and is being retried automatically.
  reconnecting,

  /// Not connected, and not trying to be.
  disconnected,
}

/// Why a link ended, in terms the UI can turn into a sentence.
enum LinkFailure {
  none,

  /// The computer could not be reached at all.
  unreachable,

  /// The computer answered but refused the pairing code.
  wrongCode,

  /// Too many wrong codes; the computer stopped accepting attempts.
  lockedOut,

  /// This phone is no longer paired. It must pair again.
  notPaired,

  /// The computer is not currently accepting new pairings.
  pairingClosed,

  /// The two builds speak different protocol versions.
  versionMismatch,

  /// Another phone took over the session.
  replaced,

  /// The computer is shutting down.
  serverStopped,

  /// The link went quiet and timed out.
  timedOut,
}

/// A snapshot of the link, safe to rebuild UI from.
@immutable
class LinkStatus {
  const LinkStatus({
    this.state = LinkState.idle,
    this.computer,
    this.failure = LinkFailure.none,
    this.roundTripMillis = 0,
    this.attemptsRemaining = 0,
    this.reconnectAttempt = 0,
  });

  final LinkState state;

  /// Who we are connected to, or were trying to connect to.
  final DeviceIdentity? computer;

  final LinkFailure failure;

  /// Smoothed round-trip time in milliseconds.
  final double roundTripMillis;

  /// Pairing attempts left before the computer locks out.
  final int attemptsRemaining;

  /// Which retry we are on, for showing progress during a long outage.
  final int reconnectAttempt;

  bool get isConnected => state == LinkState.connected;
  bool get isBusy =>
      state == LinkState.connecting ||
      state == LinkState.pairing ||
      state == LinkState.reconnecting;

  LinkStatus copyWith({
    LinkState? state,
    DeviceIdentity? computer,
    LinkFailure? failure,
    double? roundTripMillis,
    int? attemptsRemaining,
    int? reconnectAttempt,
  }) => LinkStatus(
    state: state ?? this.state,
    computer: computer ?? this.computer,
    failure: failure ?? this.failure,
    roundTripMillis: roundTripMillis ?? this.roundTripMillis,
    attemptsRemaining: attemptsRemaining ?? this.attemptsRemaining,
    reconnectAttempt: reconnectAttempt ?? this.reconnectAttempt,
  );

  /// Maps a protocol rejection onto a failure the UI can explain.
  static LinkFailure failureFor(RejectionReason reason) => switch (reason) {
    RejectionReason.invalidCode => LinkFailure.wrongCode,
    RejectionReason.tooManyAttempts => LinkFailure.lockedOut,
    RejectionReason.unknownDevice ||
    RejectionReason.badProof ||
    RejectionReason.revoked => LinkFailure.notPaired,
    RejectionReason.pairingNotOpen => LinkFailure.pairingClosed,
    RejectionReason.protocolMismatch => LinkFailure.versionMismatch,
    RejectionReason.replaced => LinkFailure.replaced,
    RejectionReason.serverShuttingDown => LinkFailure.serverStopped,
    RejectionReason.timeout => LinkFailure.timedOut,
    RejectionReason.malformed || RejectionReason.unknown => LinkFailure.none,
  };

  @override
  String toString() =>
      'LinkStatus(${state.name}, ${computer?.name ?? 'no computer'}, '
      'failure: ${failure.name})';
}

/// Where a connection is pointed.
@immutable
class ServerEndpoint {
  const ServerEndpoint({
    required this.host,
    required this.port,
    this.serverId = '',
    this.name = '',
  });

  final String host;
  final int port;

  /// Known id, when the endpoint came from discovery or a QR code. Lets the
  /// phone notice it reached a different computer than the one it expected.
  final String serverId;

  final String name;

  Uri get uri => Uri(scheme: 'ws', host: host, port: port);

  @override
  bool operator ==(Object other) =>
      other is ServerEndpoint && other.host == host && other.port == port;

  @override
  int get hashCode => Object.hash(host, port);

  @override
  String toString() => '$host:$port';
}
