// Renders the phone app's real trackpad to PNG for the README and the website.
//
//   cd mobile && flutter test tool/screenshots_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:slate_client/slate_client.dart';
import 'package:slate_mobile/src/features/trackpad/domain/gesture_engine.dart';
import 'package:slate_mobile/src/features/trackpad/presentation/connection_header.dart';
import 'package:slate_mobile/src/features/trackpad/presentation/control_strip.dart';
import 'package:slate_mobile/src/features/trackpad/presentation/trackpad_buttons.dart';
import 'package:slate_mobile/src/features/trackpad/presentation/trackpad_pad.dart';
import 'package:slate_mobile/src/features/trackpad/presentation/trackpad_surface.dart';
import 'package:slate_protocol/slate_protocol.dart';
import 'package:slate_ui/slate_ui.dart';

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
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final key = GlobalKey();
    final visual = SurfaceVisualState();
    final engine = GestureEngine(
      callbacks: GestureCallbacks(
        onCursorMove: (_, _) {},
        onButton: (_, _) {},
        onScroll: (_, _, _) {},
        onScrollEnd: () {},
        onGesture: (_, _) {},
        onHaptic: (_) {},
      ),
    );

    await tester.runAsync(() async {
      final root = Platform.environment['FLUTTER_ROOT'] ?? r'C:\flutter';
      final fonts = '$root/bin/cache/artifacts/material_fonts';
      await _font('Roboto', [
        for (final w in ['regular', 'medium', 'bold']) '$fonts/roboto-$w.ttf',
      ]);
      await _font('MaterialIcons', ['$fonts/materialicons-regular.otf']);
    });

    tester.view.physicalSize = const Size(1170, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final colors = SlateThemeBuilder.colorsFor(
      Brightness.light,
      SlateAccent.ember,
    );
    const status = LinkStatus(
      state: LinkState.connected,
      computer: DeviceIdentity(
        id: 'screenshot',
        name: 'Studio PC',
        platform: DevicePlatform.windows,
        osLabel: 'Windows 11',
      ),
      roundTripMillis: 4,
    );

    final screen = RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: SlateThemeBuilder.material(colors),
        home: SlateTheme(
          data: SlateThemeData(colors: colors),
          child: Scaffold(
            backgroundColor: colors.canvas,
            body: Padding(
              padding: const EdgeInsets.fromLTRB(16, 44, 16, 24),
              child: Column(
                children: [
                  ConnectionHeader(
                    status: status,
                    onTap: () {},
                    onSettings: () {},
                    onKeyboard: () {},
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: TrackpadPad(
                      engine: engine,
                      visual: visual,
                      enabled: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ControlStrip(enabled: true, onAction: (_) {}),
                  const SizedBox(height: 8),
                  TrackpadButtons(
                    enabled: true,
                    onLeft: () {},
                    onRight: () {},
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pumpWidget(screen);
    visual.touchDown(1, const Offset(215, 250));
    await tester.pump(const Duration(milliseconds: 60));

    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 3);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      final out = File('../docs/images/phone-trackpad.png');
      await out.create(recursive: true);
      await out.writeAsBytes(png!.buffer.asUint8List());
    });

    visual.clearTouches();
    await tester.pumpWidget(const SizedBox());
    visual.dispose();
    debugDefaultTargetPlatformOverride = null;
  });
}
