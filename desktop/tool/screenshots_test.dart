// Renders the companion's real pages to PNG for the README and the website.
//
//   cd desktop && flutter test tool/screenshots_test.dart
//
// The computer name and address are placeholders, so a screenshot never
// publishes the details of the machine it was taken on.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:slate_desktop/src/app/companion_host.dart';
import 'package:slate_desktop/src/diagnostics/diagnostics.dart';
import 'package:slate_desktop/src/discovery/discovery_responder.dart';
import 'package:slate_desktop/src/input/input_injector.dart';
import 'package:slate_desktop/src/networking/trackpad_server.dart';
import 'package:slate_desktop/src/pairing/paired_device_store.dart';
import 'package:slate_desktop/src/pairing/pairing_service.dart';
import 'package:slate_desktop/src/settings/desktop_settings.dart';
import 'package:slate_desktop/src/ui/pages/dashboard_page.dart';
import 'package:slate_desktop/src/ui/pages/settings_page.dart';
import 'package:slate_desktop/src/ui/providers.dart';
import 'package:slate_ui/slate_ui.dart';

class _Server extends TrackpadServer {
  _Server({
    required super.pairing,
    required super.injector,
    required super.diagnostics,
    required super.readServerIdentity,
    required super.readSettings,
  }) : super(onSettingsFromClient: _ignore);

  static void _ignore(Object _) {}

  @override
  ServerStatus get status => const ServerStatus(
    phase: ServerPhase.listening,
    port: 45770,
    addresses: ['192.168.1.20'],
  );
}

class _Discovery extends DiscoveryResponder {
  _Discovery({
    required super.diagnostics,
    required super.readIdentity,
    required super.readServerPort,
    required super.readPairingOpen,
  });

  @override
  bool get isRunning => true;
}

/// Names the system font outright. The app leaves it to the platform, but in a
/// test that means a placeholder font that draws every letter as a box.
class _Type extends SlateTypography {
  const _Type({required super.color, required super.secondaryColor});

  @override
  TextStyle get caption => super.caption.copyWith(fontFamily: 'Segoe UI');
}

class _Theme extends SlateThemeData {
  _Theme({required super.colors});

  @override
  SlateTypography get text =>
      _Type(color: colors.textPrimary, secondaryColor: colors.textSecondary);
}

Future<void> _font(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final file in files) {
    loader.addFont(
      File(file).readAsBytes().then((b) => ByteData.sublistView(b)),
    );
  }
  await loader.load();
}

void main() {
  testWidgets('render', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final key = GlobalKey();

    final directory = (await tester.runAsync(() async {
      const fonts = r'C:\Windows\Fonts';
      final root = Platform.environment['FLUTTER_ROOT'] ?? r'C:\flutter';
      final text = ['segoeui', 'seguisb', 'segoeuib'].map((f) => '$fonts\\$f.ttf');
      await _font('Segoe UI', text.toList());
      await _font('Consolas', ['$fonts\\consola.ttf']);
      await _font('MaterialIcons', [
        '$root/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
      ]);
      final d = await Directory.systemTemp.createTemp('slate_shots');
      await File('${d.path}/settings.json').writeAsString(
        '{"serverId":"screenshot","computerName":"Studio PC"}',
      );
      return d;
    }))!;

    final diagnostics = Diagnostics();
    final settings = DesktopSettings(File('${directory.path}/settings.json'));
    final pairing = PairingService(
      PairedDeviceStore(File('${directory.path}/devices.json')),
    );
    final injector = InputInjector();
    await tester.runAsync(settings.load);
    pairing.openPairing();

    final host = CompanionHost(
      settings: settings,
      pairing: pairing,
      diagnostics: diagnostics,
      injector: injector,
      server: _Server(
        pairing: pairing,
        injector: injector,
        diagnostics: diagnostics,
        readServerIdentity: () => settings.identity,
        readSettings: () => settings.trackpad,
      ),
      discovery: _Discovery(
        diagnostics: diagnostics,
        readIdentity: () => settings.identity,
        readServerPort: () => 45770,
        readPairingOpen: () => pairing.isOpen,
      ),
    );

    tester.view.physicalSize = const Size(1880, 1240);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    for (final (name, page) in const [
      ('windows-pairing', DashboardPage()),
      ('windows-settings', SettingsPage()),
    ]) {
      final colors = SlateThemeBuilder.colorsFor(
        Brightness.light,
        SlateAccent.ember,
      );
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: ProviderScope(
            overrides: [hostProvider.overrideWithValue(host)],
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: SlateThemeBuilder.material(colors),
              home: SlateTheme(
                data: _Theme(colors: colors),
                child: Scaffold(
                  backgroundColor: colors.canvas,
                  body: DefaultTextStyle.merge(
                    style: const TextStyle(fontFamily: 'Segoe UI'),
                    child: page,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        final out = File('../docs/images/$name.png');
        await out.create(recursive: true);
        await out.writeAsBytes(png!.buffer.asUint8List());
      });
    }

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => directory.delete(recursive: true));
    debugDefaultTargetPlatformOverride = null;
  });
}
