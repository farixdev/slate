import 'package:meta/meta.dart';

import '../protocol_version.dart';

/// Everything a phone needs to connect and pair, encoded into one QR code.
///
/// Scanning this collapses the whole setup flow to a single action: the phone
/// learns the address, the port, and a single-use pairing token, so it can
/// skip discovery and skip the typed code entirely.
///
/// Encoded as a URI so it stays human-inspectable and can later be handed to
/// the OS as a deep link without changing the format:
///
/// ```text
/// slate://pair?h=192.168.1.20&p=45770&id=AbC123&n=Faris-PC&t=<token>&v=1
/// ```
@immutable
class PairingUri {
  const PairingUri({
    required this.host,
    required this.port,
    required this.serverId,
    required this.serverName,
    required this.qrToken,
    this.protocolVersion = kProtocolVersion,
  });

  static const String scheme = 'slate';
  static const String host_ = 'pair';

  final String host;
  final int port;
  final String serverId;
  final String serverName;

  /// Single-use token that stands in for the typed pairing code.
  final String qrToken;

  final int protocolVersion;

  Uri toUri() => Uri(
    scheme: scheme,
    host: host_,
    queryParameters: {
      'h': host,
      'p': '$port',
      'id': serverId,
      'n': serverName,
      't': qrToken,
      'v': '$protocolVersion',
    },
  );

  @override
  String toString() => toUri().toString();

  /// Parses a scanned string.
  ///
  /// Returns `null` for anything that is not one of our codes. A camera will
  /// happily read any QR code in view, so rejecting cleanly, rather than
  /// throwing, is the normal path.
  static PairingUri? tryParse(String raw) {
    // The whole body is guarded, not just the parse. `Uri.queryParameters`
    // decodes percent escapes lazily, so a code containing `%FF` — which is
    // valid to encode but not valid UTF-8 — throws on access rather than on
    // parse. A camera reads whatever is in front of it, so that is ordinary
    // input, and this method promises callers it never throws.
    try {
      final uri = Uri.parse(raw.trim());
      if (uri.scheme != scheme || uri.host != host_) return null;

      return _fromParameters(uri.queryParameters);
    } on FormatException {
      return null;
    }
  }

  static PairingUri? _fromParameters(Map<String, String> params) {
    final host = params['h'] ?? '';
    final port = int.tryParse(params['p'] ?? '') ?? kDefaultServerPort;
    final serverId = params['id'] ?? '';
    final qrToken = params['t'] ?? '';
    final version = int.tryParse(params['v'] ?? '') ?? kProtocolVersion;

    if (host.isEmpty || serverId.isEmpty || qrToken.isEmpty) return null;
    if (port <= 0 || port > 65535) return null;
    if (!isProtocolCompatible(version)) return null;

    return PairingUri(
      host: host,
      port: port,
      serverId: serverId,
      serverName: params['n'] ?? 'Windows PC',
      qrToken: qrToken,
      protocolVersion: version,
    );
  }
}
