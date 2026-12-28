import 'dart:async';
import 'dart:io';

import 'package:slate_client/slate_client.dart';
import 'package:slate_protocol/slate_protocol.dart';
import 'package:test/test.dart';

void main() {
  late List<RawDatagramSocket> opened;
  late DiscoveryClient client;

  setUp(() {
    opened = [];
    client = DiscoveryClient(
      deviceId: 'phone',
      bindSocket: () async {
        final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
        opened.add(socket);
        return socket;
      },
    );
  });

  tearDown(() => client.dispose());

  /// Waits for the test's own computer. A real one running on this machine can
  /// answer as well.
  Future<DiscoveredComputer> nextAnswer() => client.computers
      .expand((computers) => computers)
      .firstWhere((computer) => computer.id == 'pc');

  /// Answers a search the way a computer does.
  Future<void> answer(RawDatagramSocket socket) async {
    final computer = await RawDatagramSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    addTearDown(computer.close);
    computer.send(
      DiscoveryPacket.announce(
        server: const DeviceIdentity(
          id: 'pc',
          name: 'Studio PC',
          platform: DevicePlatform.windows,
        ),
        serverPort: kDefaultServerPort,
        pairingOpen: true,
      ).encode(),
      InternetAddress.loopbackIPv4,
      socket.port,
    );
  }

  test('finds a computer that answers', () async {
    expect(await client.start(), isTrue);
    final found = nextAnswer();
    await answer(opened.single);
    expect((await found).name, 'Studio PC');
  });

  // Two searches at once used to leave the first one's answer unread, which
  // froze the app.
  test('two starts at once share one search', () async {
    final results = await Future.wait([client.start(), client.start()]);
    expect(results, [true, true]);
    expect(opened, hasLength(1));

    final found = nextAnswer();
    await answer(opened.single);
    expect((await found).id, 'pc');
  });

  test('stopping while starting leaves nothing running', () async {
    final starting = client.start();
    await client.stop();
    expect(await starting, isTrue);
    expect(client.isRunning, isFalse);
  });

  test('can start again after stopping mid-start', () async {
    final first = client.start();
    await client.stop();
    expect(await client.start(), isTrue);
    await first;
    expect(client.isRunning, isTrue);
    expect(opened, hasLength(2));

    final found = nextAnswer();
    await answer(opened.last);
    expect((await found).id, 'pc');
  });

  // Dart closes the socket after a failed send, such as when Wi-Fi drops.
  test('keeps searching after its socket is lost', () async {
    await client.start();
    opened.single.close();
    await Future<void>.delayed(DiscoveryClient.probeInterval * 2);
    expect(opened, hasLength(2));

    final found = nextAnswer();
    await answer(opened.last);
    expect((await found).id, 'pc');
  });

  test('says so when no socket can be opened', () async {
    final offline = DiscoveryClient(
      deviceId: 'phone',
      bindSocket: () => throw const SocketException('no network'),
    );
    expect(await offline.start(), isFalse);
    expect(offline.isRunning, isFalse);
    await offline.dispose();
  });
}
