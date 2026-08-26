import 'dart:convert';

import 'package:slate_protocol/slate_protocol.dart';
import 'package:test/test.dart';

const _device = DeviceIdentity(
  id: 'phone-abc',
  name: "Faris's iPhone",
  platform: DevicePlatform.ios,
  osLabel: 'iOS 18',
);

const _server = DeviceIdentity(
  id: 'pc-xyz',
  name: 'Faris-PC',
  platform: DevicePlatform.windows,
  osLabel: 'Windows 11',
);

void main() {
  group('ControlCodec round trip', () {
    test('hello preserves identity and capabilities', () {
      const original = HelloMessage(
        device: _device,
        protocolVersion: kProtocolVersion,
        capabilities: {Capabilities.scroll, Capabilities.keyboard},
        hasStoredToken: true,
      );

      final decoded =
          ControlCodec.decode(ControlCodec.encode(original)) as HelloMessage;

      expect(decoded.device, _device);
      expect(decoded.hasStoredToken, isTrue);
      expect(decoded.capabilities, containsAll(<String>{'scroll', 'keyboard'}));
    });

    test('auth challenge round trips', () {
      final original = AuthChallengeMessage(
        nonce: PairingCrypto.generateNonce(),
        server: _server,
        protocolVersion: kProtocolVersion,
        pairingOpen: true,
      );

      final decoded =
          ControlCodec.decode(ControlCodec.encode(original))
              as AuthChallengeMessage;

      expect(decoded.nonce, original.nonce);
      expect(decoded.server, _server);
      expect(decoded.pairingOpen, isTrue);
    });

    test('pair result carries a token when accepted', () {
      final token = PairingCrypto.generateToken();
      final decoded =
          ControlCodec.decode(
                ControlCodec.encode(
                  PairResultMessage(accepted: true, token: token),
                ),
              )
              as PairResultMessage;

      expect(decoded.accepted, isTrue);
      expect(decoded.token, token);
      expect(decoded.reason, isNull);
    });

    test('pair result carries a reason when refused', () {
      final decoded =
          ControlCodec.decode(
                ControlCodec.encode(
                  const PairResultMessage(
                    accepted: false,
                    reason: RejectionReason.invalidCode,
                    attemptsRemaining: 3,
                  ),
                ),
              )
              as PairResultMessage;

      expect(decoded.accepted, isFalse);
      expect(decoded.reason, RejectionReason.invalidCode);
      expect(decoded.attemptsRemaining, 3);
      expect(decoded.token, isNull);
    });

    test('session ready carries settings and screen size', () {
      const settings = TrackpadSettings(
        cursorSensitivity: 1.75,
        acceleration: AccelerationProfile.high,
        naturalScrolling: false,
        revision: 9,
      );

      final decoded =
          ControlCodec.decode(
                ControlCodec.encode(
                  const SessionReadyMessage(
                    sessionId: 'sess-1',
                    server: _server,
                    settings: settings,
                    screenWidth: 3840,
                    screenHeight: 2160,
                  ),
                ),
              )
              as SessionReadyMessage;

      expect(decoded.sessionId, 'sess-1');
      expect(decoded.settings, settings);
      expect(decoded.screenWidth, 3840);
      expect(decoded.screenHeight, 2160);
    });

    test('settings sync round trips every field', () {
      const settings = TrackpadSettings(
        cursorSensitivity: 0.55,
        scrollSensitivity: 2.25,
        acceleration: AccelerationProfile.off,
        naturalScrolling: false,
        tapToClick: false,
        twoFingerTapRightClick: false,
        scrollMomentum: false,
        longPressAction: LongPressAction.dragLock,
        pointerMode: PointerInjectionMode.precision,
        revision: 17,
      );

      final decoded =
          ControlCodec.decode(
                ControlCodec.encode(const SettingsSyncMessage(settings)),
              )
              as SettingsSyncMessage;

      expect(decoded.settings, settings);
    });

    test('stats round trips', () {
      final decoded =
          ControlCodec.decode(
                ControlCodec.encode(
                  const StatsMessage(
                    roundTripMillis: 8.4,
                    packetsSent: 12430,
                    packetsDropped: 2,
                  ),
                ),
              )
              as StatsMessage;

      expect(decoded.roundTripMillis, closeTo(8.4, 1e-9));
      expect(decoded.packetsSent, 12430);
      expect(decoded.packetsDropped, 2);
    });
  });

  group('ControlCodec robustness', () {
    test('malformed JSON throws a decode exception', () {
      expect(
        () => ControlCodec.decode('{not json'),
        throwsA(isA<SlateDecodeException>()),
      );
    });

    test('a JSON array rather than an object is rejected', () {
      expect(
        () => ControlCodec.decode('[1,2,3]'),
        throwsA(isA<SlateDecodeException>()),
      );
    });

    test('a missing version is rejected', () {
      expect(
        () => ControlCodec.decode('{"t":"hello","d":{}}'),
        throwsA(isA<SlateDecodeException>()),
      );
    });

    test('an incompatible version reports the peer version', () {
      expect(
        () => ControlCodec.decode('{"v":99,"t":"hello","d":{}}'),
        throwsA(
          isA<SlateVersionException>().having(
            (error) => error.peerVersion,
            'peerVersion',
            99,
          ),
        ),
      );
    });

    test('an unknown message type is ignored rather than fatal', () {
      // Forward compatibility: a newer peer can send types we do not know.
      expect(
        ControlCodec.decode(
          jsonEncode({'v': kProtocolVersion, 't': 'from_the_future', 'd': {}}),
        ),
        isNull,
      );
    });

    test('a message missing its body falls back to defaults', () {
      final decoded =
          ControlCodec.decode(jsonEncode({'v': kProtocolVersion, 't': 'hello'}))
              as HelloMessage;

      expect(decoded.device.name, 'Unknown device');
      expect(decoded.device.platform, DevicePlatform.unknown);
      expect(decoded.capabilities, isEmpty);
    });

    test('wrong-typed fields fall back rather than throwing', () {
      final decoded =
          ControlCodec.decode(
                jsonEncode({
                  'v': kProtocolVersion,
                  't': 'settings_sync',
                  'd': {
                    'settings': {
                      'cursorSensitivity': 'not a number',
                      'naturalScrolling': 'yes',
                      'acceleration': 12,
                      'revision': -4,
                    },
                  },
                }),
              )
              as SettingsSyncMessage;

      expect(decoded.settings.cursorSensitivity, 1.0);
      expect(decoded.settings.naturalScrolling, isTrue);
      expect(decoded.settings.acceleration, AccelerationProfile.medium);
      expect(decoded.settings.revision, 0);
    });

    test('out of range sensitivity is clamped', () {
      final decoded =
          ControlCodec.decode(
                jsonEncode({
                  'v': kProtocolVersion,
                  't': 'settings_sync',
                  'd': {
                    'settings': {
                      'cursorSensitivity': 9999,
                      'scrollSensitivity': -5,
                    },
                  },
                }),
              )
              as SettingsSyncMessage;

      expect(decoded.settings.cursorSensitivity, kMaxSensitivity);
      expect(decoded.settings.scrollSensitivity, kMinSensitivity);
    });

    test('every message type survives a wrong-typed body', () {
      // Fuzzes the shape rather than the bytes: for each message type, feed a
      // body where every field is the wrong type. Nothing may throw except a
      // declared protocol exception.
      const wrongTypes = <Object?>[
        42,
        3.14,
        true,
        'string',
        <Object?>[1, 2],
        <String, Object?>{'nested': 1},
        null,
      ];

      for (final type in ControlType.values) {
        for (final wrong in wrongTypes) {
          final frame = jsonEncode({
            'v': kProtocolVersion,
            't': type.wireName,
            'd': {
              'device': wrong,
              'server': wrong,
              'settings': wrong,
              'nonce': wrong,
              'proof': wrong,
              'deviceId': wrong,
              'code': wrong,
              'qrToken': wrong,
              'token': wrong,
              'accepted': wrong,
              'reason': wrong,
              'attemptsRemaining': wrong,
              'sessionId': wrong,
              'capabilities': wrong,
              'screen': wrong,
              'protocolVersion': wrong,
              'pairingOpen': wrong,
              'hasToken': wrong,
              'rtt': wrong,
              'sent': wrong,
              'dropped': wrong,
              'detail': wrong,
            },
          });

          expect(
            () => ControlCodec.decode(frame),
            returnsNormally,
            reason: 'type ${type.wireName} threw on a $wrong body',
          );
        }
      }
    });

    test('a body that is not an object at all falls back to defaults', () {
      for (final body in <Object?>[42, 'text', <Object?>[], null]) {
        final frame = jsonEncode({
          'v': kProtocolVersion,
          't': 'session_ready',
          'd': body,
        });
        final decoded = ControlCodec.decode(frame) as SessionReadyMessage;
        expect(decoded.settings, TrackpadSettings.defaults);
      }
    });

    test('peekVersion reads the version without a full decode', () {
      expect(ControlCodec.peekVersion('{"v":7,"t":"hello"}'), 7);
      expect(ControlCodec.peekVersion('garbage'), isNull);
    });
  });

  group('TrackpadSettings', () {
    test('bumped advances the revision so sync can order edits', () {
      const settings = TrackpadSettings(revision: 4);
      expect(settings.bumped().revision, 5);
    });

    test('presets map back from raw values', () {
      expect(
        const TrackpadSettings(cursorSensitivity: 1.0).cursorPreset,
        SensitivityPreset.medium,
      );
      expect(
        const TrackpadSettings(cursorSensitivity: 0.55).cursorPreset,
        SensitivityPreset.low,
      );
      expect(
        const TrackpadSettings(cursorSensitivity: 1.23).cursorPreset,
        SensitivityPreset.custom,
      );
    });

    test('copyWith clamps out of range values', () {
      expect(
        TrackpadSettings.defaults
            .copyWith(cursorSensitivity: 99)
            .cursorSensitivity,
        kMaxSensitivity,
      );
    });
  });
}
