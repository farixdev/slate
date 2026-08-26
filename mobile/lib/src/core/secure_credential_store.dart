import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:slate_client/slate_client.dart';

/// Keeps pairing tokens in the platform keystore.
///
/// A pairing token is remote control of a computer, so it belongs in the
/// Android Keystore or the iOS Keychain rather than in shared preferences,
/// where any backup or a rooted device would expose it. On Android this is
/// backed by `EncryptedSharedPreferences`.
///
/// Every method degrades rather than throws. Secure storage can genuinely fail
/// on a device with a damaged keystore, and the right outcome there is that the
/// user is asked to pair again, not that the app crashes on launch.
class SecureCredentialStore implements CredentialStore {
  SecureCredentialStore({FlutterSecureStorage? storage})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(encryptedSharedPreferences: true),
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.first_unlock,
            ),
          );

  static const String _prefix = 'slate.token.';

  final FlutterSecureStorage _storage;

  @override
  Future<String?> readToken(String serverId) async {
    if (serverId.isEmpty) return null;
    try {
      return await _storage.read(key: '$_prefix$serverId');
    } on Exception {
      return null;
    }
  }

  @override
  Future<void> writeToken(String serverId, String token) async {
    if (serverId.isEmpty) return;
    try {
      await _storage.write(key: '$_prefix$serverId', value: token);
    } on Exception {
      // The session still works; the user just has to pair again next time.
    }
  }

  @override
  Future<void> deleteToken(String serverId) async {
    if (serverId.isEmpty) return;
    try {
      await _storage.delete(key: '$_prefix$serverId');
    } on Exception {
      // Nothing useful to do; the desktop will refuse a stale token anyway.
    }
  }

  @override
  Future<Set<String>> knownServers() async {
    try {
      final all = await _storage.readAll();
      return {
        for (final key in all.keys)
          if (key.startsWith(_prefix)) key.substring(_prefix.length),
      };
    } on Exception {
      return const {};
    }
  }
}
