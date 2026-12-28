@TestOn('windows')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:slate_client/slate_client.dart';
import 'package:slate_desktop/src/app/companion_host.dart';
import 'package:slate_protocol/slate_protocol.dart';

import 'temp_directory.dart';

/// Discovery over a real UDP socket.
///
/// Runs the actual responder and the actual client against the loopback
/// interface, so what is exercised is the datagram format, the socket options,
/// and the probe/reply exchange — not a mock of any of them.
void main() {
  late Directory dataDirectory;
  late CompanionHost host;

  setUp(() async {
    dataDirectory = await Directory.systemTemp.createTemp('slate_discovery');
    host = CompanionHost.create(directory: dataDirectory);
    await host.start(port: 0);
  });

  tearDown(() async {
    await host.stop();
    host.dispose();
    await deleteTemporaryDirectory(dataDirectory);
  });

  test('a phone finds the companion by broadcasting a probe', () async {
    if (!host.discovery.isRunning) {
      // The well-known discovery port is already held, most likely by a real
      // companion running on this machine. Skipping is correct: the failure
      // being reported would be about the environment, not the code.
      markTestSkipped(
        'Discovery port unavailable: ${host.discovery.failureMessage}',
      );
      return;
    }

    final client = DiscoveryClient(deviceId: 'test-phone-discovery');
    addTearDown(client.dispose);

    expect(await client.start(), isTrue);

    final found = await client.computers
        .firstWhere((list) => list.any((c) => c.id == host.settings.serverId))
        .timeout(
          const Duration(seconds: 10),
          onTimeout: () => const <DiscoveredComputer>[],
        );

    final computer = found
        .where((c) => c.id == host.settings.serverId)
        .toList();
    expect(
      computer,
      isNotEmpty,
      reason: 'the companion did not answer a discovery probe',
    );

    expect(computer.single.name, host.settings.computerName);
    expect(computer.single.osLabel, isNotEmpty);
    expect(
      computer.single.port,
      host.server.status.port,
      reason: 'the announced port must be the one actually listening',
    );
    expect(
      computer.single.pairingOpen,
      isTrue,
      reason: 'a first run with nothing paired should advertise as pairable',
    );
  });

  test('a discovered computer can be connected to directly', () async {
    if (!host.discovery.isRunning) {
      markTestSkipped('Discovery port unavailable');
      return;
    }

    final client = DiscoveryClient(deviceId: 'test-phone-connect');
    addTearDown(client.dispose);
    expect(await client.start(), isTrue);

    final found = await client.computers
        .firstWhere((list) => list.any((c) => c.id == host.settings.serverId))
        .timeout(
          const Duration(seconds: 10),
          onTimeout: () => const <DiscoveredComputer>[],
        );
    final computer = found.firstWhere((c) => c.id == host.settings.serverId);

    // Discovery reports the address it was reached on. Over loopback that is
    // 127.0.0.1, which is exactly what the phone should then dial.
    final phone = SlateConnection(
      deviceIdentity: const DeviceIdentity(
        id: 'test-phone-connect',
        name: 'Test Phone',
        platform: DevicePlatform.android,
      ),
      credentials: InMemoryCredentialStore(),
    );
    addTearDown(phone.dispose);

    await phone.connect(
      ServerEndpoint(
        host: computer.host,
        port: computer.port,
        serverId: computer.id,
        name: computer.name,
      ),
      pairingCode: host.pairing.state.code,
      autoReconnect: false,
    );

    final deadline = DateTime.now().add(const Duration(seconds: 8));
    while (!phone.isConnected && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    expect(
      phone.isConnected,
      isTrue,
      reason: 'could not connect using the address discovery reported',
    );
  });

  test('the QR payload carries everything needed to pair', () {
    final pairing = host.pairing.state;
    final uri = PairingUri(
      host: '192.168.1.20',
      port: host.server.status.port,
      serverId: host.settings.serverId,
      serverName: host.settings.computerName,
      qrToken: pairing.qrToken,
    );

    final parsed = PairingUri.tryParse(uri.toString())!;
    expect(parsed.serverId, host.settings.serverId);
    expect(parsed.qrToken, pairing.qrToken);
    expect(parsed.port, host.server.status.port);
  });

  test('a QR token pairs without the user typing anything', () async {
    final phone = SlateConnection(
      deviceIdentity: const DeviceIdentity(
        id: 'test-phone-qr',
        name: 'QR Phone',
        platform: DevicePlatform.ios,
      ),
      credentials: InMemoryCredentialStore(),
    );
    addTearDown(phone.dispose);

    await phone.connect(
      ServerEndpoint(host: '127.0.0.1', port: host.server.status.port),
      qrToken: host.pairing.state.qrToken,
      autoReconnect: false,
    );

    final deadline = DateTime.now().add(const Duration(seconds: 8));
    while (!phone.isConnected && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    expect(phone.isConnected, isTrue);
    expect(host.pairing.pairedDevices.single.id, 'test-phone-qr');
  });

  test('a used QR token cannot pair a second device', () async {
    // Single use matters: a QR code left on screen, or photographed, must not
    // become a standing invitation.
    final token = host.pairing.state.qrToken;

    final first = SlateConnection(
      deviceIdentity: const DeviceIdentity(
        id: 'qr-first',
        name: 'First',
        platform: DevicePlatform.android,
      ),
      credentials: InMemoryCredentialStore(),
    );
    addTearDown(first.dispose);

    await first.connect(
      ServerEndpoint(host: '127.0.0.1', port: host.server.status.port),
      qrToken: token,
      autoReconnect: false,
    );

    var deadline = DateTime.now().add(const Duration(seconds: 8));
    while (!first.isConnected && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(first.isConnected, isTrue);

    final second = SlateConnection(
      deviceIdentity: const DeviceIdentity(
        id: 'qr-second',
        name: 'Second',
        platform: DevicePlatform.android,
      ),
      credentials: InMemoryCredentialStore(),
    );
    addTearDown(second.dispose);

    var refused = false;
    second.events.listen((event) {
      if (event is PairingRefused) refused = true;
    });

    await second.connect(
      ServerEndpoint(host: '127.0.0.1', port: host.server.status.port),
      qrToken: token,
      autoReconnect: false,
    );

    deadline = DateTime.now().add(const Duration(seconds: 8));
    while (!refused && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    expect(refused, isTrue, reason: 'a spent QR token was accepted again');
    expect(second.isConnected, isFalse);
  });
}
