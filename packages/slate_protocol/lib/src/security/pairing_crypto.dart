import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Cryptographic primitives behind pairing and session authentication.
///
/// The threat this defends against is modest but real: anything else on the
/// same Wi-Fi can reach the companion's port, and a wireless trackpad is
/// literally remote control of the machine. So no device gets to send input
/// until it has proved it holds a token that a human authorised by reading a
/// code off the screen.
///
/// The scheme:
///
///  1. Pairing. The desktop shows six digits. The phone sends them. On a
///     match the desktop mints a 32-byte random token, stores it against the
///     phone's device id, and returns it once.
///  2. Every later connection. The desktop sends a fresh random nonce; the
///     phone returns `HMAC-SHA256(token, nonce)`. The desktop recomputes it
///     and compares in constant time.
///
/// The token therefore crosses the network exactly once, at the moment a human
/// authorised it. A passive listener who captures a later session sees only a
/// nonce and a proof, neither of which is reusable.
abstract final class PairingCrypto {
  static final Random _secureRandom = Random.secure();

  /// Length of a pairing token, in bytes.
  static const int tokenLengthBytes = 32;

  /// Length of an authentication nonce, in bytes.
  static const int nonceLengthBytes = 24;

  /// Number of digits in a human-entered pairing code.
  static const int pairingCodeDigits = 6;

  /// Failed pairing attempts allowed before the desktop stops accepting them.
  ///
  /// Six digits is a million combinations; a small ceiling plus a code that
  /// rotates on lockout makes brute force impractical while staying forgiving
  /// of an honest typo.
  static const int maxPairingAttempts = 5;

  /// Generates cryptographically secure random bytes.
  static Uint8List randomBytes(int length) {
    final bytes = Uint8List(length);
    for (var i = 0; i < length; i++) {
      bytes[i] = _secureRandom.nextInt(256);
    }
    return bytes;
  }

  /// Mints a new pairing token, base64 encoded.
  static String generateToken() => base64Encode(randomBytes(tokenLengthBytes));

  /// Mints a new challenge nonce, base64 encoded.
  static String generateNonce() => base64Encode(randomBytes(nonceLengthBytes));

  /// Mints a random opaque device identifier.
  static String generateDeviceId() =>
      base64Url.encode(randomBytes(16)).replaceAll('=', '');

  /// Mints a single-use token embedded in the pairing QR code.
  static String generateQrToken() =>
      base64Url.encode(randomBytes(18)).replaceAll('=', '');

  /// Mints a uniformly random six digit pairing code.
  ///
  /// Drawn digit by digit from a secure source rather than by taking a modulus
  /// of a single random integer, which would bias the distribution.
  static String generatePairingCode() {
    final buffer = StringBuffer();
    for (var i = 0; i < pairingCodeDigits; i++) {
      buffer.write(_secureRandom.nextInt(10));
    }
    return buffer.toString();
  }

  /// Formats a code for display as `482 931`.
  static String formatPairingCode(String code) {
    if (code.length != pairingCodeDigits) return code;
    return '${code.substring(0, 3)} ${code.substring(3)}';
  }

  /// Strips everything but digits, so a user pasting `482-931` still works.
  static String normalisePairingCode(String input) =>
      input.replaceAll(RegExp(r'[^0-9]'), '');

  /// Computes the proof a phone returns for a challenge.
  ///
  /// Returns an empty string when either input is unusable, so a caller cannot
  /// accidentally produce a proof over empty key material and have it compare
  /// equal to another empty proof.
  static String computeProof({required String token, required String nonce}) {
    if (token.isEmpty || nonce.isEmpty) return '';
    final Uint8List key;
    try {
      key = base64Decode(token);
    } on FormatException {
      return '';
    }
    if (key.isEmpty) return '';
    final digest = Hmac(sha256, key).convert(utf8.encode(nonce));
    return base64Encode(digest.bytes);
  }

  /// Verifies a proof against the expected token in constant time.
  static bool verifyProof({
    required String token,
    required String nonce,
    required String proof,
  }) {
    final expected = computeProof(token: token, nonce: nonce);
    if (expected.isEmpty || proof.isEmpty) return false;
    return constantTimeEquals(expected, proof);
  }

  /// Compares two strings without leaking their contents through timing.
  ///
  /// Length is compared up front, which is unavoidable and harmless here since
  /// both codes and digests are fixed length. The byte loop deliberately has
  /// no early exit.
  static bool constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var difference = 0;
    for (var i = 0; i < a.length; i++) {
      difference |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return difference == 0;
  }
}
