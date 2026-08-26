import 'package:slate_client/slate_client.dart';
import 'package:slate_protocol/slate_protocol.dart';
import 'package:test/test.dart';

/// The pure parts of the client.
///
/// The connection's live behaviour — handshake, pairing, reconnect — is covered
/// end to end in the desktop suite against a real server, because a mock of a
/// WebSocket would only prove the mock works. What is worth pinning down here
/// is the logic a reader cannot check by eye: the rejection mapping, the backoff
/// shape, and the credential contract.
void main() {
  group('failure mapping', () {
    test('every rejection reason maps to something', () {
      // A reason that fell through to a default would surface as a blank or
      // wrong message in the connection header.
      for (final reason in RejectionReason.values) {
        expect(
          () => LinkStatus.failureFor(reason),
          returnsNormally,
          reason: 'no mapping for ${reason.wireName}',
        );
      }
    });

    test('a revoked device is reported as needing to pair again', () {
      // All three of these mean the same thing to a user: this phone is no
      // longer trusted, and the fix is to pair.
      for (final reason in [
        RejectionReason.unknownDevice,
        RejectionReason.badProof,
        RejectionReason.revoked,
      ]) {
        expect(LinkStatus.failureFor(reason), LinkFailure.notPaired);
      }
    });

    test('a wrong code and a lockout are told apart', () {
      // They need different wording: one invites a retry, the other says the
      // code on screen has changed.
      expect(
        LinkStatus.failureFor(RejectionReason.invalidCode),
        LinkFailure.wrongCode,
      );
      expect(
        LinkStatus.failureFor(RejectionReason.tooManyAttempts),
        LinkFailure.lockedOut,
      );
    });

    test('a protocol mismatch is its own failure', () {
      expect(
        LinkStatus.failureFor(RejectionReason.protocolMismatch),
        LinkFailure.versionMismatch,
      );
    });

    test('an unclassified reason does not invent a failure', () {
      expect(LinkStatus.failureFor(RejectionReason.unknown), LinkFailure.none);
      expect(
        LinkStatus.failureFor(RejectionReason.malformed),
        LinkFailure.none,
      );
    });
  });

  group('reconnect backoff', () {
    test('the first retry is nearly immediate', () {
      // The overwhelmingly common outage is a one second Wi-Fi hiccup, and
      // waiting several seconds for that would feel broken.
      expect(
        SlateConnection.backoffSchedule.first.inMilliseconds,
        lessThan(600),
      );
    });

    test('delays only ever increase', () {
      final schedule = SlateConnection.backoffSchedule;
      for (var i = 1; i < schedule.length; i++) {
        expect(
          schedule[i],
          greaterThan(schedule[i - 1]),
          reason: 'step $i does not back off',
        );
      }
    });

    test('the schedule tops out somewhere sane', () {
      // A phone left in a pocket must not hammer the network, and must not
      // wait so long that picking it up feels dead.
      expect(
        SlateConnection.backoffSchedule.last.inSeconds,
        inInclusiveRange(10, 60),
      );
    });
  });

  group('link status', () {
    test('busy covers exactly the states a user is waiting through', () {
      expect(const LinkStatus(state: LinkState.connecting).isBusy, isTrue);
      expect(const LinkStatus(state: LinkState.pairing).isBusy, isTrue);
      expect(const LinkStatus(state: LinkState.reconnecting).isBusy, isTrue);

      expect(const LinkStatus(state: LinkState.connected).isBusy, isFalse);
      expect(const LinkStatus(state: LinkState.disconnected).isBusy, isFalse);
      expect(const LinkStatus(state: LinkState.idle).isBusy, isFalse);
    });

    test('copyWith keeps what it is not given', () {
      const original = LinkStatus(
        state: LinkState.connected,
        computer: DeviceIdentity(
          id: 'pc',
          name: 'Faris-PC',
          platform: DevicePlatform.windows,
        ),
        roundTripMillis: 9.5,
      );

      final updated = original.copyWith(roundTripMillis: 12);

      expect(updated.state, LinkState.connected);
      expect(updated.computer?.name, 'Faris-PC');
      expect(updated.roundTripMillis, 12);
    });
  });

  group('server endpoint', () {
    test('builds a websocket uri', () {
      const endpoint = ServerEndpoint(host: '192.168.1.20', port: 45770);
      expect(endpoint.uri.toString(), 'ws://192.168.1.20:45770');
    });

    test('equality ignores the display name', () {
      // The same address reached through discovery and through a typed entry is
      // the same endpoint, whatever it happens to be labelled.
      expect(
        const ServerEndpoint(host: '10.0.0.5', port: 45770, name: 'A'),
        const ServerEndpoint(host: '10.0.0.5', port: 45770, name: 'B'),
      );
    });
  });

  group('credential store', () {
    test('a token round trips', () async {
      final store = InMemoryCredentialStore();
      await store.writeToken('pc-1', 'secret');

      expect(await store.readToken('pc-1'), 'secret');
      expect(await store.knownServers(), {'pc-1'});
    });

    test('an unknown server has no token', () async {
      final store = InMemoryCredentialStore();
      expect(await store.readToken('never-seen'), isNull);
    });

    test('deleting revokes it locally', () async {
      final store = InMemoryCredentialStore();
      await store.writeToken('pc-1', 'secret');
      await store.deleteToken('pc-1');

      expect(await store.readToken('pc-1'), isNull);
      expect(await store.knownServers(), isEmpty);
    });

    test('re-pairing replaces the token rather than adding one', () async {
      final store = InMemoryCredentialStore();
      await store.writeToken('pc-1', 'first');
      await store.writeToken('pc-1', 'second');

      expect(await store.readToken('pc-1'), 'second');
      expect(await store.knownServers(), hasLength(1));
    });
  });

  group('discovered computer', () {
    test('two announcements from the same computer are the same entry', () {
      // The list is keyed on identity, so a computer announcing three times a
      // second must not appear three times a second.
      final now = DateTime.now();
      final first = DiscoveredComputer(
        identity: const DeviceIdentity(
          id: 'pc',
          name: 'Faris-PC',
          platform: DevicePlatform.windows,
        ),
        host: '192.168.1.20',
        port: 45770,
        pairingOpen: true,
        lastSeen: now,
      );
      final second = first.copyWith(
        lastSeen: now.add(const Duration(seconds: 3)),
      );

      expect(first, second);
      expect({first, second}, hasLength(1));
    });

    test('a computer that moved address is a different entry', () {
      const identity = DeviceIdentity(
        id: 'pc',
        name: 'Faris-PC',
        platform: DevicePlatform.windows,
      );
      final now = DateTime.now();

      expect(
        DiscoveredComputer(
          identity: identity,
          host: '192.168.1.20',
          port: 45770,
          pairingOpen: true,
          lastSeen: now,
        ),
        isNot(
          DiscoveredComputer(
            identity: identity,
            host: '192.168.1.44',
            port: 45770,
            pairingOpen: true,
            lastSeen: now,
          ),
        ),
      );
    });
  });
}
