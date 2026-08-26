import 'dart:async';

/// Where pairing tokens are kept.
///
/// Abstract so the phone can put them in the platform keystore while a test
/// keeps them in memory. The connection layer never learns which it is talking
/// to, which is what keeps it free of platform dependencies and testable
/// without a device.
abstract interface class CredentialStore {
  /// The token for a computer, or `null` if this phone is not paired with it.
  Future<String?> readToken(String serverId);

  /// Stores a token issued during pairing.
  Future<void> writeToken(String serverId, String token);

  /// Forgets a computer.
  Future<void> deleteToken(String serverId);

  /// Every computer this phone holds a token for.
  Future<Set<String>> knownServers();
}

/// In-memory store, for tests and for a session the user asked not to save.
class InMemoryCredentialStore implements CredentialStore {
  final Map<String, String> _tokens = {};

  @override
  Future<String?> readToken(String serverId) async => _tokens[serverId];

  @override
  Future<void> writeToken(String serverId, String token) async {
    _tokens[serverId] = token;
  }

  @override
  Future<void> deleteToken(String serverId) async {
    _tokens.remove(serverId);
  }

  @override
  Future<Set<String>> knownServers() async => _tokens.keys.toSet();
}
