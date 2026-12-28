@TestOn('windows')
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:slate_desktop/src/app/companion_host.dart';
import 'package:slate_desktop/src/input/input_sink.dart';
import 'package:slate_desktop/src/ui/pages/dashboard_page.dart';
import 'package:slate_desktop/src/ui/pages/devices_page.dart';
import 'package:slate_desktop/src/ui/pages/diagnostics_page.dart';
import 'package:slate_desktop/src/ui/pages/settings_page.dart';
import 'package:slate_desktop/src/ui/providers.dart';
import 'package:slate_protocol/slate_protocol.dart';
import 'package:slate_ui/slate_ui.dart';

import 'temp_directory.dart';

/// A sink that records nothing, so a widget test never moves a real cursor.
class _SilentSink implements InputSink {

  @override
  InputResult lockWorkStation() {
    locked++;
    return const InputResult.ok();
  }

  int locked = 0;
  @override
  InputResult moveRelative(int dx, int dy) => const InputResult.ok();
  @override
  ({int x, int y})? cursorPosition() => (x: 0, y: 0);
  @override
  InputResult setCursorPosition(int x, int y) => const InputResult.ok();
  @override
  InputResult buttonDown(int button) => const InputResult.ok();
  @override
  InputResult buttonUp(int button) => const InputResult.ok();
  @override
  InputResult click(int button) => const InputResult.ok();
  @override
  InputResult doubleClick(int button) => const InputResult.ok();
  @override
  InputResult wheel(int delta) => const InputResult.ok();
  @override
  InputResult horizontalWheel(int delta) => const InputResult.ok();
  @override
  InputResult key(int virtualKey, {required bool down}) =>
      const InputResult.ok();
  @override
  InputResult keyChord(int virtualKey, {List<int> modifiers = const []}) =>
      const InputResult.ok();
  @override
  InputResult unicodeChar(int codeUnit) => const InputResult.ok();
  @override
  void dispose() {}
}

/// Renders every desktop page in a window-sized surface.
///
/// Widget tests rather than screenshots, because what actually needs proving is
/// that each page builds, lays out at the real window size, and does not
/// overflow — and a test asserts that on every run, which an eyeballed
/// screenshot does not.
///
/// The pages are pumped individually rather than inside the window shell: the
/// shell talks to `window_manager`, whose platform channel does not exist in a
/// test, and the pages are where all the content lives anyway.
void main() {
  late Directory directory;
  late CompanionHost host;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('slate_ui');
    host = CompanionHost.create(directory: directory, input: _SilentSink());
    // Port 0 asks the OS for a free one, so the suite never collides with a
    // companion the developer happens to be running.
    await host.start(port: 0);
    host.pairing.openPairing();
  });

  tearDown(() async {
    await host.stop();
    host.dispose();
    await deleteTemporaryDirectory(directory);
  });

  Widget wrap(Widget page) {
    final colors = SlateThemeBuilder.colorsFor(Brightness.dark, SlateAccent.iris);

    return ProviderScope(
      overrides: [hostProvider.overrideWithValue(host)],
      child: MaterialApp(
        theme: SlateThemeBuilder.material(colors),
        home: SlateTheme(
          data: SlateThemeData(colors: colors),
          child: Scaffold(
            backgroundColor: colors.canvas,
            body: SlateBackdrop(child: page),
          ),
        ),
      ),
    );
  }

  Future<void> pumpAt(WidgetTester tester, Widget page) async {
    // The real minimum window size, so a layout that only works when it is
    // wide fails here rather than on a user's screen.
    tester.view.physicalSize = const Size(1000, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(wrap(page));
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('the dashboard shows the pairing invitation', (tester) async {
    await pumpAt(tester, const DashboardPage());

    expect(find.text('Trackpad'), findsWidgets);
    expect(find.text('Waiting for your phone'), findsOneWidget);
    expect(find.text('Pairing code'), findsOneWidget);
    // The code is shown formatted, the way it is meant to be read aloud.
    expect(find.text(host.pairing.state.formattedCode), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the dashboard offers to reopen pairing when it is closed', (
    tester,
  ) async {
    host.pairing.closePairing();
    await pumpAt(tester, const DashboardPage());

    expect(find.text('Not accepting new phones'), findsOneWidget);
    expect(find.text('Add a phone'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the devices page explains the empty state', (tester) async {
    await pumpAt(tester, const DevicesPage());

    expect(find.text('No phones paired'), findsOneWidget);
    expect(find.text('Devices'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a paired device appears on the devices page', (tester) async {
    // runAsync, because a widget test runs on a fake clock and real file I/O
    // would simply never complete inside it.
    await tester.runAsync(
      () => host.pairing.attemptPairing(
        identity: const DeviceIdentity(
          id: 'phone-ui',
          name: 'Test Phone',
          platform: DevicePlatform.android,
          osLabel: 'Android 15',
        ),
        code: host.pairing.state.code,
      ),
    );

    await pumpAt(tester, const DevicesPage());

    expect(find.text('Test Phone'), findsOneWidget);
    expect(find.text('Forget'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the settings page renders every control', (tester) async {
    await pumpAt(tester, const SettingsPage());

    expect(find.text('Cursor speed'), findsOneWidget);
    expect(find.text('Acceleration'), findsOneWidget);
    expect(find.text('Natural scrolling'), findsOneWidget);
    expect(find.text('Start with Windows'), findsOneWidget);
    expect(find.text('Three-finger swipe up'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('changing a setting on the desktop is applied and saved', (
    tester,
  ) async {
    await pumpAt(tester, const SettingsPage());
    final before = host.settings.trackpad;

    await tester.tap(find.text('High'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(host.settings.trackpad.acceleration, AccelerationProfile.high);
    expect(host.injector.settings.acceleration, AccelerationProfile.high);
    // The revision must advance, or the phone would ignore the change as old.
    expect(host.settings.trackpad.revision, greaterThan(before.revision));
  });

  testWidgets('the diagnostics page renders with no session', (tester) async {
    await pumpAt(tester, const DiagnosticsPage());

    expect(find.text('Diagnostics'), findsWidgets);
    expect(find.text('Waiting for a phone'), findsOneWidget);
    expect(find.text('Protocol version'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pages lay out without overflowing at the minimum size', (
    tester,
  ) async {
    // A RenderFlex overflow is reported through takeException, so this catches
    // the classic desktop bug of a row that only fits on a wide monitor.
    for (final page in const [
      DashboardPage(),
      DevicesPage(),
      SettingsPage(),
      DiagnosticsPage(),
    ]) {
      tester.view.physicalSize = const Size(880, 620);
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(wrap(page));
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        tester.takeException(),
        isNull,
        reason: '${page.runtimeType} overflowed at the minimum window size',
      );
    }
    tester.view.reset();
  });
}
