@TestOn('windows')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:slate_client/slate_client.dart';
import 'package:slate_desktop/src/app/companion_host.dart';
import 'package:slate_desktop/src/windows/win_input.dart';
import 'package:slate_protocol/slate_protocol.dart';

import 'temp_directory.dart';

/// The full pipeline, end to end, against the real Windows cursor.
///
/// This is the test that matters most. It stands up the actual companion —
/// real WebSocket server, real pairing, real `SendInput` — points the actual
/// phone client at it over the loopback interface, and then asks Windows where
/// the cursor is. Nothing is stubbed on the path from a gesture to the pointer,
/// which is the only way to know the product works rather than that the units
/// agree with each other.
void main() {
  late Directory dataDirectory;
  late CompanionHost host;
  late SlateConnection phone;
  late WinInput probe;
  late ({int x, int y}) origin;

  const phoneIdentity = DeviceIdentity(
    id: 'test-phone-0001',
    name: 'Test Phone',
    platform: DevicePlatform.android,
    osLabel: 'Android 15',
  );

  /// Waits for [condition], polling rather than sleeping a fixed amount, so
  /// the suite is neither flaky on a slow machine nor slow on a fast one.
  Future<bool> waitFor(
    bool Function() condition, {
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (condition()) return true;
      await Future<void>.delayed(const Duration(milliseconds: 15));
    }
    return condition();
  }

  /// Parks the cursor somewhere with room to move in every direction, so an
  /// assertion never fails merely because Windows clamped at a screen edge.
  void centreCursor() {
    final screen = host.injector.screen;
    probe.setCursorPosition(
      screen.left + screen.width ~/ 2,
      screen.top + screen.height ~/ 2,
    );
  }

  setUpAll(() async {
    probe = WinInput();
    origin = probe.cursorPosition() ?? (x: 0, y: 0);

    dataDirectory = await Directory.systemTemp.createTemp('slate_e2e');
    host = CompanionHost.create(directory: dataDirectory);

    // Port 0 asks the OS for a free port, so the suite never collides with a
    // real companion the developer happens to be running.
    await host.start(port: 0);
    expect(
      host.server.status.isListening,
      isTrue,
      reason: 'server failed: ${host.server.status.failureMessage}',
    );

    phone = SlateConnection(
      deviceIdentity: phoneIdentity,
      credentials: InMemoryCredentialStore(),
    );
  });

  tearDownAll(() async {
    // Put the cursor back where the developer left it.
    probe.setCursorPosition(origin.x, origin.y);
    probe.dispose();

    await phone.dispose();
    await host.stop();
    host.dispose();
    await deleteTemporaryDirectory(dataDirectory);
  });

  test('an unpaired phone cannot move the cursor', () async {
    // The core security promise: reaching the port is not authorisation.
    final intruder = SlateConnection(
      deviceIdentity: const DeviceIdentity(
        id: 'intruder-9999',
        name: 'Intruder',
        platform: DevicePlatform.android,
      ),
      credentials: InMemoryCredentialStore(),
    );
    addTearDown(intruder.dispose);

    var pairingWasRequested = false;
    intruder.events.listen((event) {
      if (event is PairingRequired) pairingWasRequested = true;
    });

    await intruder.connect(
      ServerEndpoint(host: '127.0.0.1', port: host.server.status.port),
      autoReconnect: false,
    );
    await waitFor(() => pairingWasRequested);

    centreCursor();
    final before = probe.cursorPosition()!;
    final appliedBefore = host.injector.stats.eventsApplied;

    // Send input anyway, as a hostile client would.
    for (var i = 0; i < 20; i++) {
      intruder.send(const CursorMoveEvent(15, 15));
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));

    // The claim is that none of that reached the input layer. Counting applied
    // events measures exactly that, and unlike an absolute cursor reading it
    // cannot be disturbed by anything else on the machine touching the mouse.
    expect(
      host.injector.stats.eventsApplied,
      appliedBefore,
      reason: 'an unauthenticated client reached the Windows input layer',
    );

    // And as a second, independent check: the cursor did not travel the way
    // those events would have moved it. Twenty moves of +15 would be several
    // hundred pixels down and to the right; a small drift in any direction is
    // something else on the machine and is not what this test is about.
    final after = probe.cursorPosition()!;
    expect(
      after.x - before.x,
      lessThan(100),
      reason: 'the cursor travelled as the rejected input would have moved it',
    );
    expect(after.y - before.y, lessThan(100));
    expect(intruder.isConnected, isFalse);
  });

  test('a wrong pairing code is refused', () async {
    var refusal = 0;
    final subscription = phone.events.listen((event) {
      if (event is PairingRefused) refusal++;
    });
    addTearDown(subscription.cancel);

    await phone.connect(
      ServerEndpoint(host: '127.0.0.1', port: host.server.status.port),
      pairingCode: '000000',
      autoReconnect: false,
    );

    // A six digit code guessed at random would be right one time in a million;
    // if this ever fails, the code check is not doing anything.
    final wrongCode = host.pairing.state.code == '000000' ? '111111' : '000000';
    expect(wrongCode, isNot(host.pairing.state.code));

    expect(await waitFor(() => refusal > 0), isTrue);
    expect(phone.isConnected, isFalse);
  });

  test('the correct pairing code establishes a session', () async {
    await phone.disconnect();

    final code = host.pairing.state.code;
    await phone.connect(
      ServerEndpoint(host: '127.0.0.1', port: host.server.status.port),
      pairingCode: code,
      autoReconnect: false,
    );

    expect(
      await waitFor(() => phone.isConnected),
      isTrue,
      reason: 'pairing with the displayed code did not connect',
    );
    expect(host.server.hasActiveSession, isTrue);
    expect(host.pairing.pairedDevices.single.id, phoneIdentity.id);
  });

  test('cursor movement reaches the real Windows cursor', () async {
    expect(phone.isConnected, isTrue);
    centreCursor();
    final before = probe.cursorPosition()!;

    // Precision mode so the assertion is exact. Compatible mode routes through
    // the Windows pointer ballistics, which legitimately amplify the delta by
    // an amount that depends on the machine's own mouse settings.
    host.applyTrackpadSettings(
      host.settings.trackpad.copyWith(
        pointerMode: PointerInjectionMode.precision,
      ),
    );

    for (var i = 0; i < 10; i++) {
      phone.send(const CursorMoveEvent(6, 4));
    }

    expect(
      await waitFor(() {
        final now = probe.cursorPosition()!;
        return now.x == before.x + 60 && now.y == before.y + 40;
      }),
      isTrue,
      reason:
          'expected the cursor at ${before.x + 60},${before.y + 40} but found '
          '${probe.cursorPosition()}',
    );
  });

  test('sub-pixel movement accumulates instead of being dropped', () async {
    centreCursor();
    final before = probe.cursorPosition()!;

    // Ten frames of a third of a pixel must produce three whole pixels. Without
    // carry, every one of these would round to zero and slow, deliberate
    // movement would be impossible.
    for (var i = 0; i < 10; i++) {
      phone.send(const CursorMoveEvent(0.3125, 0));
    }

    expect(
      await waitFor(() => probe.cursorPosition()!.x == before.x + 3),
      isTrue,
      reason: 'sub-pixel motion did not accumulate',
    );
  });

  test(
    'relative movement is applied through SendInput in compatible mode',
    () async {
      host.applyTrackpadSettings(
        host.settings.trackpad.copyWith(
          pointerMode: PointerInjectionMode.compatible,
        ),
      );

      centreCursor();
      final before = probe.cursorPosition()!;

      for (var i = 0; i < 10; i++) {
        phone.send(const CursorMoveEvent(-8, 0));
      }

      // The exact distance depends on the machine's pointer acceleration, so
      // assert on direction and that it actually travelled, not on a figure that
      // would differ between developers' machines.
      expect(
        await waitFor(() => probe.cursorPosition()!.x < before.x - 20),
        isTrue,
        reason: 'compatible mode did not move the cursor left',
      );

      host.applyTrackpadSettings(
        host.settings.trackpad.copyWith(
          pointerMode: PointerInjectionMode.precision,
        ),
      );
    },
  );

  test('clicks, scrolls and gestures are accepted and forwarded', () async {
    final appliedBefore = host.injector.stats.eventsApplied;

    phone
      ..send(const ButtonEvent.leftClick())
      ..send(const ButtonEvent.rightClick())
      ..send(const ScrollEvent(0, 120))
      ..send(const ScrollEvent(120, 0))
      ..send(const ScrollEndEvent());

    expect(
      await waitFor(
        () => host.injector.stats.eventsApplied >= appliedBefore + 4,
      ),
      isTrue,
      reason: 'input events did not reach the Windows input layer',
    );
    expect(host.injector.stats.eventsBlocked, 0);
  });

  test(
    'a drag that is interrupted does not leave a button stuck down',
    () async {
      // The single worst failure this app could have: a phone that goes out of
      // range mid-drag leaving the PC with the left button held down.
      phone.send(const ButtonEvent.dragStart());
      expect(await waitFor(() => host.injector.hasHeldButtons), isTrue);

      await phone.disconnect();

      expect(
        await waitFor(() => !host.injector.hasHeldButtons),
        isTrue,
        reason: 'the left button was left held after the phone disconnected',
      );
    },
  );

  test('a paired phone reconnects without pairing again', () async {
    // The stored token, proved over a fresh challenge, is what makes this
    // silent — the user pairs once, not once per reconnect.
    var pairingWasRequested = false;
    final subscription = phone.events.listen((event) {
      if (event is PairingRequired) pairingWasRequested = true;
    });
    addTearDown(subscription.cancel);

    await phone.connect(
      ServerEndpoint(host: '127.0.0.1', port: host.server.status.port),
      autoReconnect: false,
    );

    expect(await waitFor(() => phone.isConnected), isTrue);
    expect(pairingWasRequested, isFalse);
  });

  test('latency is measured and stays well under the target', () async {
    expect(phone.isConnected, isTrue);

    expect(
      await waitFor(
        () => phone.roundTripMillis > 0,
        timeout: const Duration(seconds: 10),
      ),
      isTrue,
      reason: 'no round trip time was ever measured',
    );

    // Loopback is not Wi-Fi, so this is a floor rather than a field
    // measurement. It does prove the protocol and the server add no meaningful
    // delay of their own.
    expect(phone.roundTripMillis, lessThan(20));
  });

  test('typed text and key chords reach the Windows input queue', () async {
    // The keyboard feature end to end: a phone sends text and virtual keys over
    // the real socket and they come out of the real SendInput path. Where they
    // land cannot be asserted without a focused window to type into, so this
    // asserts the part that is verifiable — that Windows accepted them rather
    // than the app dropping or refusing them.
    expect(phone.isConnected, isTrue);
    final before = host.injector.stats.eventsApplied;

    phone
      ..send(const TextInputEvent('slate'))
      ..send(const KeyEvent(VirtualKeys.backspace))
      ..send(
        const KeyEvent(VirtualKeys.arrowRight, modifiers: KeyModifiers.control),
      )
      ..send(const KeyEvent(VirtualKeys.f5));

    // Four characters plus three keys, every one through the real Win32 layer.
    expect(
      await waitFor(() => host.injector.stats.eventsApplied >= before + 7),
      isTrue,
      reason: 'typed input did not reach the Windows input layer',
    );
    expect(host.injector.stats.eventsBlocked, 0);
    expect(host.injector.stats.unknownEvents, 0);
  });

  test('an unpaired phone cannot type either', () async {
    // The security boundary covers the keyboard exactly as it covers the
    // cursor: reaching the port is not authorisation to type on the machine.
    final intruder = SlateConnection(
      deviceIdentity: const DeviceIdentity(
        id: 'keyboard-intruder',
        name: 'Intruder',
        platform: DevicePlatform.android,
      ),
      credentials: InMemoryCredentialStore(),
    );
    addTearDown(intruder.dispose);

    var prompted = false;
    final subscription = intruder.events.listen((event) {
      if (event is PairingRequired) prompted = true;
    });
    addTearDown(subscription.cancel);

    await intruder.connect(
      ServerEndpoint(host: '127.0.0.1', port: host.server.status.port),
      autoReconnect: false,
    );
    await waitFor(() => prompted);

    final before = host.injector.stats.eventsApplied;
    for (var i = 0; i < 10; i++) {
      intruder
        ..send(const TextInputEvent('malicious'))
        ..send(const KeyEvent(VirtualKeys.f4, modifiers: KeyModifiers.alt));
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));

    expect(
      host.injector.stats.eventsApplied,
      before,
      reason: 'an unauthenticated client typed on the computer',
    );
    expect(intruder.isConnected, isFalse);
  });

  test('revoking a device disconnects it and blocks reconnection', () async {
    expect(phone.isConnected, isTrue);

    await host.forgetDevice(phoneIdentity.id);
    expect(await waitFor(() => !phone.isConnected), isTrue);
    expect(host.pairing.pairedDevices, isEmpty);

    // And it cannot simply reconnect with the token it still holds.
    var pairingWasRequested = false;
    final subscription = phone.events.listen((event) {
      if (event is PairingRequired) pairingWasRequested = true;
    });
    addTearDown(subscription.cancel);

    await phone.connect(
      ServerEndpoint(host: '127.0.0.1', port: host.server.status.port),
      autoReconnect: false,
    );

    expect(await waitFor(() => pairingWasRequested), isTrue);
    expect(phone.isConnected, isFalse);
  });

  test('a phone waiting on a typed code is not dropped mid-entry', () async {
    // Runs last on purpose: it authenticates a second phone, and the server
    // deliberately displaces the existing session when it does, so putting it
    // earlier would disconnect the shared phone the other tests rely on.
    //
    // Regression, and the case the rest of this suite could not catch: every
    // other test hands the pairing code over programmatically, so none of them
    // ever waits the way a person does. Both ends used to run a handshake
    // watchdog through that wait — eight seconds on the phone, ten on the
    // desktop — so a user reading six digits off the screen would have the
    // connection torn out from under them somewhere around the fourth digit.
    host.pairing.openPairing();

    final slowUser = SlateConnection(
      deviceIdentity: const DeviceIdentity(
        id: 'slow-typist',
        name: 'Slow Typist',
        platform: DevicePlatform.android,
      ),
      credentials: InMemoryCredentialStore(),
    );
    addTearDown(slowUser.dispose);

    var prompted = false;
    final subscription = slowUser.events.listen((event) {
      if (event is PairingRequired) prompted = true;
    });
    addTearDown(subscription.cancel);

    await slowUser.connect(
      ServerEndpoint(host: '127.0.0.1', port: host.server.status.port),
      autoReconnect: false,
    );
    expect(await waitFor(() => prompted), isTrue);

    // Longer than both of the old watchdogs, and a realistic amount of time to
    // find a phone, read a code, and type it.
    await Future<void>.delayed(const Duration(seconds: 14));

    expect(
      slowUser.status.state,
      LinkState.pairing,
      reason: 'the phone gave up while the user was still typing',
    );

    // And the code still works after the wait.
    slowUser.submitPairingCode(host.pairing.state.code);

    expect(
      await waitFor(() => slowUser.isConnected),
      isTrue,
      reason: 'a code typed after a realistic pause was refused',
    );

    await slowUser.disconnect();
    await host.forgetDevice('slow-typist');
  });
}
