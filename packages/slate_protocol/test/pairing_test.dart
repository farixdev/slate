import 'dart:typed_data';

import 'package:slate_protocol/slate_protocol.dart';
import 'package:test/test.dart';

void main() {
  group('PairingCrypto', () {
    test('a valid proof verifies', () {
      final token = PairingCrypto.generateToken();
      final nonce = PairingCrypto.generateNonce();
      final proof = PairingCrypto.computeProof(token: token, nonce: nonce);

      expect(
        PairingCrypto.verifyProof(token: token, nonce: nonce, proof: proof),
        isTrue,
      );
    });

    test('a proof for the wrong token is refused', () {
      final nonce = PairingCrypto.generateNonce();
      final proof = PairingCrypto.computeProof(
        token: PairingCrypto.generateToken(),
        nonce: nonce,
      );

      expect(
        PairingCrypto.verifyProof(
          token: PairingCrypto.generateToken(),
          nonce: nonce,
          proof: proof,
        ),
        isFalse,
      );
    });

    test('a proof cannot be replayed against a different nonce', () {
      // This is the whole point of the challenge: capturing one session must
      // not let an attacker authenticate to the next one.
      final token = PairingCrypto.generateToken();
      final proof = PairingCrypto.computeProof(
        token: token,
        nonce: PairingCrypto.generateNonce(),
      );

      expect(
        PairingCrypto.verifyProof(
          token: token,
          nonce: PairingCrypto.generateNonce(),
          proof: proof,
        ),
        isFalse,
      );
    });

    test('empty key material never verifies', () {
      // Guards against an empty proof comparing equal to an empty expectation.
      expect(PairingCrypto.computeProof(token: '', nonce: 'abc'), isEmpty);
      expect(
        PairingCrypto.verifyProof(token: '', nonce: 'abc', proof: ''),
        isFalse,
      );
      expect(
        PairingCrypto.verifyProof(token: 'x', nonce: '', proof: ''),
        isFalse,
      );
    });

    test('a non base64 token yields no proof rather than throwing', () {
      expect(
        PairingCrypto.computeProof(token: 'not!base64!', nonce: 'abc'),
        isEmpty,
      );
    });

    test('nonces and tokens do not repeat', () {
      final nonces = {
        for (var i = 0; i < 500; i++) PairingCrypto.generateNonce(),
      };
      final tokens = {
        for (var i = 0; i < 500; i++) PairingCrypto.generateToken(),
      };

      expect(nonces.length, 500);
      expect(tokens.length, 500);
    });

    test('pairing codes are six digits and cover the full range', () {
      final seen = <String>{};
      for (var i = 0; i < 400; i++) {
        final code = PairingCrypto.generatePairingCode();
        expect(code.length, PairingCrypto.pairingCodeDigits);
        expect(RegExp(r'^[0-9]{6}$').hasMatch(code), isTrue);
        seen.add(code);
      }

      // Uniformly drawn six digit codes should essentially never collide over
      // 400 draws; a low unique count would mean a biased generator.
      expect(seen.length, greaterThan(390));
    });

    test('codes format for display and normalise back', () {
      expect(PairingCrypto.formatPairingCode('482931'), '482 931');
      expect(PairingCrypto.normalisePairingCode('482 931'), '482931');
      expect(PairingCrypto.normalisePairingCode('482-931'), '482931');
      expect(PairingCrypto.normalisePairingCode('  4 8 2 9 3 1  '), '482931');
    });

    test('constant time compare is still correct', () {
      expect(PairingCrypto.constantTimeEquals('abc123', 'abc123'), isTrue);
      expect(PairingCrypto.constantTimeEquals('abc123', 'abc124'), isFalse);
      expect(PairingCrypto.constantTimeEquals('abc', 'abcd'), isFalse);
      expect(PairingCrypto.constantTimeEquals('', ''), isTrue);
    });

    test('randomBytes returns the requested length', () {
      expect(PairingCrypto.randomBytes(32), hasLength(32));
      expect(PairingCrypto.randomBytes(0), isEmpty);
    });
  });

  group('PairingUri', () {
    test('round trips through its string form', () {
      const original = PairingUri(
        host: '192.168.1.20',
        port: 45770,
        serverId: 'pc-xyz',
        serverName: 'Faris-PC',
        qrToken: 'abc123token',
      );

      final parsed = PairingUri.tryParse(original.toString())!;

      expect(parsed.host, '192.168.1.20');
      expect(parsed.port, 45770);
      expect(parsed.serverId, 'pc-xyz');
      expect(parsed.serverName, 'Faris-PC');
      expect(parsed.qrToken, 'abc123token');
    });

    test('a server name with spaces survives encoding', () {
      const original = PairingUri(
        host: '10.0.0.5',
        port: 45770,
        serverId: 'id',
        serverName: "Faris's Gaming PC",
        qrToken: 'tok',
      );

      expect(
        PairingUri.tryParse(original.toString())!.serverName,
        "Faris's Gaming PC",
      );
    });

    test('an unrelated QR code is rejected cleanly', () {
      // A camera reads whatever is in frame; rejecting is the normal path.
      expect(PairingUri.tryParse('https://example.com'), isNull);
      expect(PairingUri.tryParse('WIFI:S:MyNetwork;T:WPA;P:pass;;'), isNull);
      expect(PairingUri.tryParse(''), isNull);
      expect(PairingUri.tryParse('slate://something-else?h=1'), isNull);
    });

    test('a percent escape that is not valid UTF-8 is rejected, not thrown', () {
      // Regression. Uri.queryParameters decodes lazily, so %FF threw on access
      // rather than on parse — and a camera reads whatever is put in front of
      // it, so that is ordinary input for this method.
      expect(PairingUri.tryParse('slate://pair?h=%FF&id=a&t=b'), isNull);
      expect(PairingUri.tryParse('slate://pair?h=1.2.3.4&id=%E0%A4%A&t=b'), isNull);
      expect(() => PairingUri.tryParse('slate://pair?h=%FF'), returnsNormally);
    });

    test('random scanned strings never throw', () {
      var seed = 24680;
      for (var i = 0; i < 500; i++) {
        seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF;
        final length = seed % 40;
        final buffer = StringBuffer('slate://pair?');
        for (var j = 0; j < length; j++) {
          seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF;
          buffer.writeCharCode(32 + (seed % 95));
        }
        expect(() => PairingUri.tryParse(buffer.toString()), returnsNormally);
      }
    });

    test('a code missing required fields is rejected', () {
      expect(PairingUri.tryParse('slate://pair?h=1.2.3.4&p=45770'), isNull);
      expect(PairingUri.tryParse('slate://pair?id=x&t=y'), isNull);
    });

    test('an out of range port is rejected', () {
      expect(
        PairingUri.tryParse('slate://pair?h=1.2.3.4&p=99999&id=x&t=y'),
        isNull,
      );
    });

    test('an incompatible protocol version is rejected', () {
      expect(
        PairingUri.tryParse('slate://pair?h=1.2.3.4&p=45770&id=x&t=y&v=99'),
        isNull,
      );
    });
  });

  group('DiscoveryPacket', () {
    test('an announcement round trips', () {
      const server = DeviceIdentity(
        id: 'pc-xyz',
        name: 'Faris-PC',
        platform: DevicePlatform.windows,
        osLabel: 'Windows 11',
      );

      final decoded = DiscoveryPacket.decode(
        DiscoveryPacket.announce(
          server: server,
          serverPort: 45770,
          pairingOpen: true,
        ).encode(),
      )!;

      expect(decoded.kind, DiscoveryKind.announce);
      expect(decoded.deviceName, 'Faris-PC');
      expect(decoded.osLabel, 'Windows 11');
      expect(decoded.serverPort, 45770);
      expect(decoded.pairingOpen, isTrue);
      expect(decoded.toIdentity(), server);
    });

    test('a probe round trips with its reply port', () {
      final decoded = DiscoveryPacket.decode(
        DiscoveryPacket.probe(deviceId: 'phone-1', replyPort: 51234).encode(),
      )!;

      expect(decoded.kind, DiscoveryKind.probe);
      expect(decoded.deviceId, 'phone-1');
      expect(decoded.replyPort, 51234);
    });

    test('unrelated broadcast traffic is rejected without throwing', () {
      // The discovery port sees every kind of chatter on a busy network.
      expect(DiscoveryPacket.decode(Uint8List(0)), isNull);
      expect(DiscoveryPacket.decode(Uint8List.fromList([1, 2, 3])), isNull);
      expect(
        DiscoveryPacket.decode(Uint8List.fromList('HELLO WORLD'.codeUnits)),
        isNull,
      );
    });

    test('correct magic but a broken body is rejected without throwing', () {
      final datagram = Uint8List.fromList([
        ...kDiscoveryMagic,
        kProtocolVersion,
        ...'{not json'.codeUnits,
      ]);

      expect(DiscoveryPacket.decode(datagram), isNull);
    });

    test('an incompatible protocol version is filtered out', () {
      final datagram = Uint8List.fromList([
        ...kDiscoveryMagic,
        99,
        ...'{"t":"announce"}'.codeUnits,
      ]);

      expect(DiscoveryPacket.decode(datagram), isNull);
    });

    test('random datagrams never crash the parser', () {
      var seed = 987654321;
      for (var i = 0; i < 2000; i++) {
        seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF;
        final length = seed % 40;
        final bytes = Uint8List(length);
        for (var j = 0; j < length; j++) {
          seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF;
          bytes[j] = seed & 0xFF;
        }
        expect(() => DiscoveryPacket.decode(bytes), returnsNormally);
      }
    });
  });
}
