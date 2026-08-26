import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:slate_protocol/slate_protocol.dart';

import 'paired_device.dart';
import 'paired_device_store.dart';

/// Outcome of a pairing attempt, as the server sees it.
enum PairingOutcome { accepted, wrongCode, lockedOut, notOpen }

/// State the pairing panel renders from.
@immutable
class PairingState {
  const PairingState({
    required this.code,
    required this.qrToken,
    required this.isOpen,
    required this.attemptsRemaining,
  });

  /// Six digits, shown on screen for the user to type into the phone.
  final String code;

  /// Single-use token embedded in the QR code.
  final String qrToken;

  /// Whether new pairings are currently accepted.
  final bool isOpen;

  final int attemptsRemaining;

  bool get isLockedOut => attemptsRemaining <= 0;

  String get formattedCode => PairingCrypto.formatPairingCode(code);
}

/// Owns the pairing code, the attempt budget, and the authorised device list.
///
/// Two ways in, both requiring a human at the computer:
///
///  * the six digit code displayed on screen, typed into the phone;
///  * a QR code containing a single-use token, which is the same
///    authorisation in a faster form.
///
/// Either way a random per-device token is issued and stored. Nothing on the
/// network can pair without one of those two, which is what keeps an arbitrary
/// LAN client from taking over the mouse.
class PairingService extends ChangeNotifier {
  PairingService(this._store);

  final PairedDeviceStore _store;

  String _code = PairingCrypto.generatePairingCode();
  String _qrToken = PairingCrypto.generateQrToken();
  bool _isOpen = true;
  int _attemptsRemaining = PairingCrypto.maxPairingAttempts;

  PairedDeviceStore get store => _store;

  PairingState get state => PairingState(
    code: _code,
    qrToken: _qrToken,
    isOpen: _isOpen,
    attemptsRemaining: _attemptsRemaining,
  );

  List<PairedDevice> get pairedDevices => _store.devices;

  bool get isOpen => _isOpen;

  Future<void> load() async {
    await _store.load();
    notifyListeners();
  }

  /// Opens pairing and issues a fresh code and QR token.
  ///
  /// Rotating on every open means a code glimpsed over someone's shoulder
  /// stops working the moment the panel is closed and reopened.
  void openPairing() {
    _code = PairingCrypto.generatePairingCode();
    _qrToken = PairingCrypto.generateQrToken();
    _attemptsRemaining = PairingCrypto.maxPairingAttempts;
    _isOpen = true;
    notifyListeners();
  }

  /// Stops accepting new pairings. Already-paired devices are unaffected.
  void closePairing() {
    if (!_isOpen) return;
    _isOpen = false;
    notifyListeners();
  }

  /// Generates a new code without changing whether pairing is open.
  void rotateCode() {
    _code = PairingCrypto.generatePairingCode();
    _qrToken = PairingCrypto.generateQrToken();
    _attemptsRemaining = PairingCrypto.maxPairingAttempts;
    notifyListeners();
  }

  /// Validates a pairing attempt and, on success, issues a token.
  ///
  /// A failed attempt burns one of the budget. When the budget is exhausted the
  /// code is rotated and pairing closes, so a brute force attempt against six
  /// digits gets five guesses at a code that then ceases to exist.
  Future<({PairingOutcome outcome, String? token})> attemptPairing({
    required DeviceIdentity identity,
    required String code,
    String? qrToken,
  }) async {
    if (!_isOpen) {
      return (outcome: PairingOutcome.notOpen, token: null);
    }
    if (_attemptsRemaining <= 0) {
      return (outcome: PairingOutcome.lockedOut, token: null);
    }
    if (identity.id.isEmpty) {
      return (outcome: PairingOutcome.wrongCode, token: null);
    }

    final matchesQr =
        qrToken != null &&
        qrToken.isNotEmpty &&
        PairingCrypto.constantTimeEquals(_qrToken, qrToken);

    final matchesCode = PairingCrypto.constantTimeEquals(
      _code,
      PairingCrypto.normalisePairingCode(code),
    );

    if (!matchesQr && !matchesCode) {
      _attemptsRemaining--;
      if (_attemptsRemaining <= 0) {
        _isOpen = false;
        _code = PairingCrypto.generatePairingCode();
        _qrToken = PairingCrypto.generateQrToken();
      }
      notifyListeners();
      return (
        outcome: _attemptsRemaining <= 0
            ? PairingOutcome.lockedOut
            : PairingOutcome.wrongCode,
        token: null,
      );
    }

    final token = PairingCrypto.generateToken();
    await _store.add(identity: identity, token: token);

    // A QR token is single use; the typed code is rotated too so the same
    // digits cannot pair a second, unnoticed device.
    _qrToken = PairingCrypto.generateQrToken();
    _code = PairingCrypto.generatePairingCode();
    _attemptsRemaining = PairingCrypto.maxPairingAttempts;
    notifyListeners();

    return (outcome: PairingOutcome.accepted, token: token);
  }

  /// Verifies a returning device's challenge response.
  ///
  /// This is the check that runs on every reconnect, so it must be cheap and
  /// must never leak whether a device id exists through timing or through a
  /// different rejection path.
  bool verifySession({
    required String deviceId,
    required String nonce,
    required String proof,
  }) {
    final token = _store.tokenFor(deviceId);
    if (token == null) {
      // Still do the work, so an unknown id costs the same as a bad proof.
      PairingCrypto.verifyProof(
        token: PairingCrypto.generateToken(),
        nonce: nonce,
        proof: proof,
      );
      return false;
    }
    return PairingCrypto.verifyProof(token: token, nonce: nonce, proof: proof);
  }

  Future<void> markSeen(String deviceId) => _store.touch(deviceId);

  /// Revokes a device. It cannot reconnect until it pairs again.
  Future<bool> forget(String deviceId) async {
    final removed = await _store.remove(deviceId);
    if (removed) notifyListeners();
    return removed;
  }

  Future<bool> rename(String deviceId, String name) async {
    final renamed = await _store.rename(deviceId, name);
    if (renamed) notifyListeners();
    return renamed;
  }

  Future<void> forgetAll() async {
    await _store.removeAll();
    notifyListeners();
  }
}
