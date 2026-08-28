import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:slate_protocol/slate_protocol.dart';
import 'package:slate_ui/slate_ui.dart';

import 'package:slate_mobile/src/features/trackpad/presentation/control_strip.dart';

Widget _host(Widget child, {Size size = const Size(400, 800)}) {
  final colors = SlateThemeBuilder.colorsFor(Brightness.dark, SlateAccent.iris);

  return MediaQuery(
    data: MediaQueryData(size: size),
    child: MaterialApp(
      theme: SlateThemeBuilder.material(colors),
      home: SlateTheme(
        data: SlateThemeData(colors: colors),
        child: Scaffold(backgroundColor: colors.canvas, body: child),
      ),
    ),
  );
}

void main() {
  group('control strip', () {
    testWidgets('a tap sends exactly the action on the button', (tester) async {
      final handle = tester.ensureSemantics();
      final sent = <SystemAction>[];
      await tester.pumpWidget(
        _host(ControlStrip(enabled: true, onAction: sent.add)),
      );

      await tester.tap(find.bySemanticsLabel('Lock the PC'));
      await tester.pump();

      expect(sent, [SystemAction.lockScreen]);
      handle.dispose();
    });

    testWidgets('every button is reachable to a screen reader', (tester) async {
      // A row of unlabelled icons is unusable without sight. Each control has
      // to announce what it does, not what it looks like.
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _host(ControlStrip(enabled: true, onAction: (_) {})),
      );

      for (final label in const [
        'Back',
        'Forward',
        'Seek back',
        'Seek forward',
        'Play or pause',
        'Volume up',
        'Mute',
        'Screenshot',
        'Lock the PC',
      ]) {
        expect(
          find.bySemanticsLabel(label),
          findsOneWidget,
          reason: '"$label" should be announced',
        );
      }
      handle.dispose();
    });

    testWidgets('nothing is sent while disconnected', (tester) async {
      final handle = tester.ensureSemantics();
      final sent = <SystemAction>[];
      await tester.pumpWidget(
        _host(ControlStrip(enabled: false, onAction: sent.add)),
      );

      await tester.tap(find.bySemanticsLabel('Volume up'), warnIfMissed: false);
      await tester.pump();

      expect(sent, isEmpty);
      handle.dispose();
    });

    testWidgets('brightness is hidden when the computer cannot do it', (
      tester,
    ) async {
      // Most desktops cannot change brightness at all. A button that looks
      // live and silently does nothing is worse than no button.
      await tester.pumpWidget(
        _host(
          ControlStrip(
            enabled: true,
            onAction: (_) {},
            brightnessAvailable: false,
          ),
        ),
      );

      final handle = tester.ensureSemantics();
      expect(find.bySemanticsLabel('Brightness up'), findsNothing);
      expect(find.bySemanticsLabel('Volume up'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('targets stay large enough to hit, even compact', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      // WCAG 2.2 asks for at least 24 by 24; anything a thumb uses wants more.
      await tester.pumpWidget(
        _host(
          ControlStrip(enabled: true, compact: true, onAction: (_) {}),
          size: const Size(800, 360),
        ),
      );

      final size = tester.getSize(find.bySemanticsLabel('Mute'));
      expect(size.width, greaterThanOrEqualTo(40));
      expect(size.height, greaterThanOrEqualTo(40));
      handle.dispose();
    });

    testWidgets('it never overflows, however narrow the phone', (tester) async {
      await tester.pumpWidget(
        _host(
          ControlStrip(enabled: true, onAction: (_) {}),
          size: const Size(280, 640),
        ),
      );

      expect(tester.takeException(), isNull);
    });
  });
}
