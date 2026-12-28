@TestOn('windows')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:slate_desktop/src/pairing/paired_device_store.dart';
import 'package:slate_desktop/src/pairing/pairing_service.dart';
import 'package:slate_protocol/slate_protocol.dart';

import 'temp_directory.dart';

const _phone = DeviceIdentity(
  id: 'phone-1',
  name: 'Test Phone',
  platform: DevicePlatform.android,
  osLabel: 'Android 15',
);

void main() {
  late Directory directory;
  late File file;
  late PairedDeviceStore store;
  late PairingService pairing;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('slate_pairing');
    file = File('${directory.path}${Platform.pathSeparator}devices.json');
    store = PairedDeviceStore(file);
    pairing = PairingService(store);
    await pairing.load();
  });

  tearDown(() async {
    pairing.dispose();
    await deleteTemporaryDirectory(directory);
  });

  group('pairing attempts', () {
    test('the displayed code pairs and issues a token', () async {
      pairing.openPairing();
      final code = pairing.state.code;

      final result = await pairing.attemptPairing(identity: _phone, code: code);

      expect(result.outcome, PairingOutcome.accepted);
      expect(result.token, isNotNull);
      expect(store.isPaired(_phone.id), isTrue);
    });

    test('a wrong code is refused and burns one attempt', () async {
      pairing.openPairing();
      final wrong = pairing.state.code == '000000' ? '111111' : '000000';

      final result = await pairing.attemptPairing(
        identity: _phone,
        code: wrong,
      );

      expect(result.outcome, PairingOutcome.wrongCode);
      expect(result.token, isNull);
      expect(
        pairing.state.attemptsRemaining,
        PairingCrypto.maxPairingAttempts - 1,
      );
      expect(store.isPaired(_phone.id), isFalse);
    });

    test('a code with spaces or dashes still works', () async {
      // A user reading digits off a screen may well type the spacing too.
      pairing.openPairing();
      final code = pairing.state.code;
      final spaced = '${code.substring(0, 3)} ${code.substring(3)}';

      final result = await pairing.attemptPairing(
        identity: _phone,
        code: spaced,
      );

      expect(result.outcome, PairingOutcome.accepted);
    });

    test('running out of attempts locks out and replaces the code', () async {
      // Five guesses at a six digit code, after which the code ceases to
      // exist. That is what makes brute force impractical.
      pairing.openPairing();
      final original = pairing.state.code;
      final wrong = original == '000000' ? '111111' : '000000';

      for (var i = 0; i < PairingCrypto.maxPairingAttempts; i++) {
        await pairing.attemptPairing(identity: _phone, code: wrong);
      }

      expect(pairing.isOpen, isFalse);
      expect(pairing.state.code, isNot(original));

      final afterLockout = await pairing.attemptPairing(
        identity: _phone,
        code: original,
      );
      expect(afterLockout.outcome, PairingOutcome.notOpen);
    });

    test('pairing is refused when it is not open', () async {
      pairing.closePairing();

      final result = await pairing.attemptPairing(
        identity: _phone,
        code: pairing.state.code,
      );

      expect(result.outcome, PairingOutcome.notOpen);
      expect(store.isPaired(_phone.id), isFalse);
    });

    test('a device with no id cannot pair', () async {
      pairing.openPairing();

      final result = await pairing.attemptPairing(
        identity: const DeviceIdentity(
          id: '',
          name: 'Nameless',
          platform: DevicePlatform.android,
        ),
        code: pairing.state.code,
      );

      expect(result.outcome, PairingOutcome.wrongCode);
      expect(store.isEmpty, isTrue);
    });

    test('opening pairing rotates the code', () async {
      // So a code glimpsed over someone's shoulder stops working once the
      // panel is closed and reopened.
      pairing.openPairing();
      final first = pairing.state.code;
      pairing.openPairing();

      expect(pairing.state.code, isNot(first));
    });

    test('a successful pairing rotates the code', () async {
      // Otherwise the same digits could quietly pair a second device.
      pairing.openPairing();
      final code = pairing.state.code;
      await pairing.attemptPairing(identity: _phone, code: code);

      expect(pairing.state.code, isNot(code));
    });
  });

  group('QR tokens', () {
    test('a QR token pairs without a typed code', () async {
      pairing.openPairing();

      final result = await pairing.attemptPairing(
        identity: _phone,
        code: '',
        qrToken: pairing.state.qrToken,
      );

      expect(result.outcome, PairingOutcome.accepted);
    });

    test('a spent QR token does not work twice', () async {
      pairing.openPairing();
      final token = pairing.state.qrToken;

      await pairing.attemptPairing(identity: _phone, code: '', qrToken: token);
      pairing.openPairing();

      final second = await pairing.attemptPairing(
        identity: const DeviceIdentity(
          id: 'phone-2',
          name: 'Second',
          platform: DevicePlatform.ios,
        ),
        code: '',
        qrToken: token,
      );

      expect(second.outcome, PairingOutcome.wrongCode);
    });

    test('an empty QR token is not treated as a match', () async {
      // Guards against an empty string comparing equal to an empty stored
      // token and letting anything pair.
      pairing.openPairing();

      final result = await pairing.attemptPairing(
        identity: _phone,
        code: '',
        qrToken: '',
      );

      expect(result.outcome, PairingOutcome.wrongCode);
    });
  });

  group('session authentication', () {
    test('a paired device verifies with a correct proof', () async {
      pairing.openPairing();
      final result = await pairing.attemptPairing(
        identity: _phone,
        code: pairing.state.code,
      );

      final nonce = PairingCrypto.generateNonce();
      final proof = PairingCrypto.computeProof(
        token: result.token!,
        nonce: nonce,
      );

      expect(
        pairing.verifySession(deviceId: _phone.id, nonce: nonce, proof: proof),
        isTrue,
      );
    });

    test('an unknown device never verifies', () {
      expect(
        pairing.verifySession(
          deviceId: 'never-seen',
          nonce: PairingCrypto.generateNonce(),
          proof: 'anything',
        ),
        isFalse,
      );
    });

    test('a proof from a different token is refused', () async {
      pairing.openPairing();
      await pairing.attemptPairing(identity: _phone, code: pairing.state.code);

      final nonce = PairingCrypto.generateNonce();
      final wrongProof = PairingCrypto.computeProof(
        token: PairingCrypto.generateToken(),
        nonce: nonce,
      );

      expect(
        pairing.verifySession(
          deviceId: _phone.id,
          nonce: nonce,
          proof: wrongProof,
        ),
        isFalse,
      );
    });

    test('forgetting a device stops it verifying immediately', () async {
      pairing.openPairing();
      final result = await pairing.attemptPairing(
        identity: _phone,
        code: pairing.state.code,
      );
      final nonce = PairingCrypto.generateNonce();
      final proof = PairingCrypto.computeProof(
        token: result.token!,
        nonce: nonce,
      );

      await pairing.forget(_phone.id);

      expect(
        pairing.verifySession(deviceId: _phone.id, nonce: nonce, proof: proof),
        isFalse,
      );
    });

    test('re-pairing issues a different token', () async {
      pairing.openPairing();
      final first = await pairing.attemptPairing(
        identity: _phone,
        code: pairing.state.code,
      );
      pairing.openPairing();
      final second = await pairing.attemptPairing(
        identity: _phone,
        code: pairing.state.code,
      );

      expect(second.token, isNot(first.token));
    });
  });

  group('persistence', () {
    test('a paired device survives a restart', () async {
      pairing.openPairing();
      final result = await pairing.attemptPairing(
        identity: _phone,
        code: pairing.state.code,
      );

      final reopened = PairedDeviceStore(file);
      await reopened.load();

      expect(reopened.isPaired(_phone.id), isTrue);
      expect(reopened.tokenFor(_phone.id), result.token);
      expect(reopened.byId(_phone.id)!.name, _phone.name);
    });

    test('renaming persists and does not change the token', () async {
      pairing.openPairing();
      final result = await pairing.attemptPairing(
        identity: _phone,
        code: pairing.state.code,
      );
      await pairing.rename(_phone.id, 'Renamed Phone');

      final reopened = PairedDeviceStore(file);
      await reopened.load();

      expect(reopened.byId(_phone.id)!.name, 'Renamed Phone');
      expect(reopened.tokenFor(_phone.id), result.token);
    });

    test('an empty rename is refused', () async {
      pairing.openPairing();
      await pairing.attemptPairing(identity: _phone, code: pairing.state.code);

      expect(await pairing.rename(_phone.id, '   '), isFalse);
      expect(store.byId(_phone.id)!.name, _phone.name);
    });

    test('a missing file loads as empty rather than failing', () async {
      final missing = PairedDeviceStore(
        File('${directory.path}${Platform.pathSeparator}nope.json'),
      );
      await missing.load();

      expect(missing.isEmpty, isTrue);
    });

    test('a corrupted file costs one re-pair, not a failed start', () async {
      // A hand-edited or truncated devices file must not stop the companion
      // from launching.
      await file.writeAsString('{ this is not json');

      final damaged = PairedDeviceStore(file);
      await damaged.load();

      expect(damaged.isEmpty, isTrue);
    });

    test('entries missing a token are skipped', () async {
      await file.writeAsString(
        jsonEncode([
          {'id': 'no-token', 'name': 'Broken'},
          {'name': 'No id', 'token': 'abc'},
          {'id': 'good', 'name': 'Fine', 'token': 'xyz'},
        ]),
      );

      final loaded = PairedDeviceStore(file);
      await loaded.load();

      expect(loaded.count, 1);
      expect(loaded.isPaired('good'), isTrue);
    });

    test('rapid pairings do not corrupt the file', () async {
      // Writes are chained rather than racing, so two devices pairing back to
      // back cannot interleave two rename-into-place sequences.
      for (var i = 0; i < 12; i++) {
        pairing.openPairing();
        await pairing.attemptPairing(
          identity: DeviceIdentity(
            id: 'device-$i',
            name: 'Phone $i',
            platform: DevicePlatform.android,
          ),
          code: pairing.state.code,
        );
      }

      final reopened = PairedDeviceStore(file);
      await reopened.load();

      expect(reopened.count, 12);
    });

    test('forgetting everything empties the store on disk', () async {
      pairing.openPairing();
      await pairing.attemptPairing(identity: _phone, code: pairing.state.code);
      await pairing.forgetAll();

      final reopened = PairedDeviceStore(file);
      await reopened.load();

      expect(reopened.isEmpty, isTrue);
    });
  });
}
