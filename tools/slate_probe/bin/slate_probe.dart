import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:slate_client/slate_client.dart';
import 'package:slate_protocol/slate_protocol.dart';

/// A headless phone, for exercising the companion without a device in hand.
///
/// It speaks the same protocol through the same client library the phone app
/// uses, so anything it proves about discovery, pairing, latency, or input is a
/// statement about the code that actually ships — not about a mock of it.
///
/// ```text
/// dart run slate_probe discover
/// dart run slate_probe connect --code 482931
/// dart run slate_probe connect --host 192.168.1.20 --code 482931 --demo
/// dart run slate_probe latency --code 482931
/// ```
Future<int> main(List<String> arguments) async {
  if (arguments.isEmpty || arguments.first == '--help') {
    _printUsage();
    return 0;
  }

  final options = _Options.parse(arguments.skip(1).toList());

  return switch (arguments.first) {
    'discover' => await _discover(options),
    'connect' => await _connect(options, demo: options.demo),
    'latency' => await _latency(options),
    final unknown => _unknown(unknown),
  };
}

int _unknown(String command) {
  stderr.writeln('Unknown command "$command".');
  _printUsage();
  return 64; // EX_USAGE
}

void _printUsage() {
  stdout.writeln('''
slate probe — a headless phone for testing the companion.

Commands
  discover                 List companions on this network.
  connect                  Connect, pair if needed, and hold the link open.
  latency                  Connect and report round trip time.

Options
  --host <address>         Skip discovery and dial this address directly.
  --port <number>          Defaults to $kDefaultServerPort.
  --code <digits>          Pairing code shown on the computer.
  --qr <token>             Pairing token lifted from the QR code.
  --demo                   Send a short cursor pattern once connected.
  --seconds <number>       How long to stay connected. Defaults to 10.
''');
}

Future<int> _discover(_Options options) async {
  final client = DiscoveryClient(deviceId: _probeIdentity.id);

  if (!await client.start()) {
    stderr.writeln(
      'Could not open the discovery socket. Another program may be using '
      'UDP port $kDiscoveryPort.',
    );
    return 1;
  }

  stdout.writeln('Searching for ${options.seconds}s...\n');
  await Future<void>.delayed(Duration(seconds: options.seconds));

  final found = client.current;
  await client.dispose();

  if (found.isEmpty) {
    stdout.writeln('No computers found.');
    return 1;
  }

  for (final computer in found) {
    stdout.writeln(
      '${computer.name.padRight(22)} ${computer.osLabel.padRight(12)} '
      '${computer.host}:${computer.port}'
      '${computer.pairingOpen ? '  [ready to pair]' : ''}',
    );
  }
  return 0;
}

Future<int> _connect(_Options options, {required bool demo}) async {
  final session = await _openSession(options);
  if (session == null) return 1;

  if (demo) await _runDemo(session);

  stdout.writeln('Holding the link for ${options.seconds}s...');
  await Future<void>.delayed(Duration(seconds: options.seconds));

  stdout.writeln(
    'Sent ${session.framesSent} frames · '
    '${session.roundTripMillis.toStringAsFixed(1)} ms round trip',
  );
  await session.disconnect();
  await session.dispose();
  return 0;
}

Future<int> _latency(_Options options) async {
  final session = await _openSession(options);
  if (session == null) return 1;

  stdout.writeln('Sampling for ${options.seconds}s...\n');
  final samples = <double>[];

  final timer = Timer.periodic(const Duration(milliseconds: 250), (_) {
    if (session.roundTripMillis > 0) samples.add(session.roundTripMillis);
  });

  await Future<void>.delayed(Duration(seconds: options.seconds));
  timer.cancel();

  if (samples.isEmpty) {
    stdout.writeln('No round trips were measured.');
  } else {
    samples.sort();
    stdout
      ..writeln('samples  ${samples.length}')
      ..writeln('min      ${samples.first.toStringAsFixed(2)} ms')
      ..writeln(
        'median   ${samples[samples.length ~/ 2].toStringAsFixed(2)} ms',
      )
      ..writeln('max      ${samples.last.toStringAsFixed(2)} ms');
  }

  await session.disconnect();
  await session.dispose();
  return 0;
}

/// Discovers or dials, connects, and pairs if the computer asks.
Future<SlateConnection?> _openSession(_Options options) async {
  var endpoint = ServerEndpoint(host: options.host ?? '', port: options.port);

  if (options.host == null) {
    stdout.writeln('Looking for a computer...');
    final client = DiscoveryClient(deviceId: _probeIdentity.id);
    if (!await client.start()) {
      stderr.writeln('Could not open the discovery socket.');
      return null;
    }

    final found = await client.computers
        .firstWhere((list) => list.isNotEmpty)
        .timeout(
          const Duration(seconds: 8),
          onTimeout: () => const <DiscoveredComputer>[],
        );
    await client.dispose();

    if (found.isEmpty) {
      stderr.writeln(
        'No computers found. Check the companion is running, or pass --host.',
      );
      return null;
    }

    final computer = found.first;
    endpoint = ServerEndpoint(
      host: computer.host,
      port: computer.port,
      serverId: computer.id,
      name: computer.name,
    );
    stdout.writeln('Found ${computer.name} at ${computer.host}');
  }

  final connection = SlateConnection(
    deviceIdentity: _probeIdentity,
    credentials: InMemoryCredentialStore(),
  );

  var needsCode = false;
  connection.events.listen((event) {
    switch (event) {
      case PairingRequired(:final server, :final pairingOpen):
        needsCode = true;
        stdout.writeln(
          'Pairing required with ${server.name}'
          '${pairingOpen ? '' : ' (not accepting new devices)'}',
        );
      case PairingRefused(:final reason, :final attemptsRemaining):
        stderr.writeln(
          'Pairing refused: ${reason.wireName} '
          '($attemptsRemaining attempts left)',
        );
      case PairingSucceeded():
        stdout.writeln('Paired.');
      case LinkConnected(:final server):
        stdout.writeln('Connected to ${server.name}.');
      case LinkClosed(:final failure):
        if (failure != LinkFailure.none) {
          stderr.writeln('Link closed: ${failure.name}');
        }
      case SettingsReceived():
        break;
    }
  });

  await connection.connect(
    endpoint,
    pairingCode: options.code,
    qrToken: options.qrToken,
    autoReconnect: false,
  );

  final deadline = DateTime.now().add(const Duration(seconds: 12));
  while (!connection.isConnected && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (needsCode && options.code == null && options.qrToken == null) {
      stderr.writeln(
        'This computer needs a pairing code. Read it off the companion '
        'window and pass it with --code.',
      );
      await connection.dispose();
      return null;
    }
  }

  if (!connection.isConnected) {
    stderr.writeln('Could not establish a session.');
    await connection.dispose();
    return null;
  }

  return connection;
}

/// Draws a circle with the cursor, then clicks and scrolls.
///
/// A visible, obviously deliberate pattern: if the cursor traces a circle on
/// screen, every layer from the socket through to `SendInput` is working.
Future<void> _runDemo(SlateConnection connection) async {
  stdout.writeln('Running the demo pattern...');

  const steps = 120;
  const radius = 140.0;
  var previous = const Point(radius, 0);

  for (var i = 1; i <= steps; i++) {
    final angle = i / steps * math.pi * 2;
    final next = Point(math.cos(angle) * radius, math.sin(angle) * radius);
    connection.send(CursorMoveEvent(next.x - previous.x, next.y - previous.y));
    previous = next;
    await Future<void>.delayed(const Duration(milliseconds: 8));
  }

  connection.send(const ScrollEvent(0, 120));
  await Future<void>.delayed(const Duration(milliseconds: 200));
  connection.send(const ScrollEvent(0, -120));
  await Future<void>.delayed(const Duration(milliseconds: 200));
  connection.send(const ScrollEndEvent());

  stdout.writeln('Demo finished.');
}

class Point {
  const Point(this.x, this.y);

  final double x;
  final double y;
}

const DeviceIdentity _probeIdentity = DeviceIdentity(
  id: 'slate-probe-cli',
  name: 'slate probe',
  platform: DevicePlatform.unknown,
  osLabel: 'CLI',
  appVersion: '1.0.0',
);

/// Command line options, parsed by hand.
///
/// A dependency on `args` for four flags would be more machinery than the tool
/// itself, and this keeps the probe buildable from a bare checkout.
class _Options {
  const _Options({
    this.host,
    this.port = kDefaultServerPort,
    this.code,
    this.qrToken,
    this.demo = false,
    this.seconds = 10,
  });

  final String? host;
  final int port;
  final String? code;
  final String? qrToken;
  final bool demo;
  final int seconds;

  static _Options parse(List<String> arguments) {
    String? host;
    var port = kDefaultServerPort;
    String? code;
    String? qrToken;
    var demo = false;
    var seconds = 10;

    for (var i = 0; i < arguments.length; i++) {
      final argument = arguments[i];
      String? next() => i + 1 < arguments.length ? arguments[++i] : null;

      switch (argument) {
        case '--host':
          host = next();
        case '--port':
          port = int.tryParse(next() ?? '') ?? kDefaultServerPort;
        case '--code':
          code = next();
        case '--qr':
          qrToken = next();
        case '--demo':
          demo = true;
        case '--seconds':
          seconds = int.tryParse(next() ?? '') ?? 10;
      }
    }

    return _Options(
      host: host,
      port: port,
      code: code,
      qrToken: qrToken,
      demo: demo,
      seconds: seconds,
    );
  }
}
