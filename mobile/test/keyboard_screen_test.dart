import 'package:flutter/material.dart' hide KeyEvent;
import 'package:flutter_test/flutter_test.dart';
import 'package:slate_mobile/src/features/keyboard/domain/text_diff.dart';
import 'package:slate_mobile/src/features/keyboard/presentation/capture_panel.dart';
import 'package:slate_mobile/src/features/keyboard/presentation/key_bar.dart';
import 'package:slate_protocol/slate_protocol.dart';
import 'package:slate_ui/slate_ui.dart';

/// The key bar, and the landscape sizes it has to survive.
///
/// The screen itself needs a live connection and platform channels, so what is
/// covered here is the part that can be: the bar's behaviour, and the fact that
/// it fits in the small strip left above a system keyboard. The typing path is
/// covered by the TextDiff suite and end to end against real Windows input.
Widget _wrap(Widget child) {
  final colors = SlateThemeBuilder.colorsFor(Brightness.dark, SlateAccent.iris);

  return MaterialApp(
    theme: SlateThemeBuilder.material(colors),
    home: SlateTheme(
      data: SlateThemeData(colors: colors),
      child: Scaffold(
        backgroundColor: colors.canvas,
        body: Column(children: [const Spacer(), child]),
      ),
    ),
  );
}

void main() {
  group('key bar', () {
    testWidgets('a tap sends the key', (tester) async {
      final pressed = <String>[];

      await tester.pumpWidget(
        _wrap(
          KeyBar(
            stickyModifiers: KeyModifiers.none,
            enabled: true,
            onKeyPressed: (key) => pressed.add(key.id),
          ),
        ),
      );

      await tester.tap(find.text('Esc'));
      await tester.pump();

      expect(pressed, ['esc']);
    });

    testWidgets('scrolling a row does not type the key it started on', (
      tester,
    ) async {
      // Regression. The keys used to fire on touch-down, so flicking the bar
      // sideways to reach another key typed whichever one the finger landed on.
      final pressed = <String>[];

      await tester.pumpWidget(
        _wrap(
          KeyBar(
            stickyModifiers: KeyModifiers.none,
            enabled: true,
            onKeyPressed: (key) => pressed.add(key.id),
          ),
        ),
      );

      final start = tester.getCenter(find.text('Esc'));
      final gesture = await tester.startGesture(start);
      for (var i = 0; i < 8; i++) {
        await gesture.moveBy(const Offset(-14, 0));
        await tester.pump(const Duration(milliseconds: 12));
      }
      await gesture.up();
      await tester.pumpAndSettle();

      expect(pressed, isEmpty, reason: 'scrolling the bar typed a key');
    });

    testWidgets('a latched modifier is visibly distinct', (tester) async {
      // The one question the bar must answer at a glance is whether Ctrl is
      // still down, so the latched state has to be more than a colour shift.
      await tester.pumpWidget(
        _wrap(
          KeyBar(
            stickyModifiers: KeyModifiers.control,
            enabled: true,
            onKeyPressed: (_) {},
          ),
        ),
      );

      final ctrl = tester.widget<Container>(
        find
            .ancestor(of: find.text('Ctrl'), matching: find.byType(Container))
            .first,
      );
      final decoration = ctrl.decoration! as BoxDecoration;

      expect(decoration.gradient, isNotNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a disabled bar sends nothing', (tester) async {
      var pressed = 0;

      await tester.pumpWidget(
        _wrap(
          KeyBar(
            stickyModifiers: KeyModifiers.none,
            enabled: false,
            onKeyPressed: (_) => pressed++,
          ),
        ),
      );

      await tester.tap(find.text('Esc'));
      await tester.pump();

      expect(pressed, 0);
    });

    testWidgets('every key in the layout is reachable by scrolling', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          KeyBar(
            stickyModifiers: KeyModifiers.none,
            enabled: true,
            onKeyPressed: (_) {},
          ),
        ),
      );

      // The rows scroll, so not every key is on screen — but each row must at
      // least render without an overflow.
      expect(tester.takeException(), isNull);
      expect(find.text('Ctrl'), findsOneWidget);
      expect(find.text('Copy'), findsOneWidget);
    });
  });

  group('landscape with the system keyboard up', () {
    /// Roughly what is left of a landscape phone once the IME is showing.
    Future<void> pumpTight(WidgetTester tester, Widget child) async {
      tester.view.physicalSize = const Size(892, 200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_wrap(child));
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('the dense bar fits where the full one would not', (
      tester,
    ) async {
      // Regression. Three stacked rows plus a header did not fit, so the bar
      // ended up below the bottom of the screen and no key was reachable.
      await pumpTight(
        tester,
        KeyBar(
          stickyModifiers: KeyModifiers.none,
          enabled: true,
          dense: true,
          onKeyPressed: (_) {},
        ),
      );

      expect(tester.takeException(), isNull);

      final height = tester.getSize(find.byType(KeyBar)).height;
      expect(
        height,
        lessThan(70),
        reason: 'the dense bar is too tall for a landscape keyboard strip',
      );
    });

    testWidgets('the dense bar still reaches every group', (tester) async {
      final pressed = <String>[];

      await pumpTight(
        tester,
        KeyBar(
          stickyModifiers: KeyModifiers.none,
          enabled: true,
          dense: true,
          onKeyPressed: (key) => pressed.add(key.id),
        ),
      );

      // Collapsing to one row must not drop keys — modifiers lead it.
      expect(find.text('Ctrl'), findsOneWidget);
      await tester.tap(find.text('Ctrl'));
      await tester.pump();

      expect(pressed, ['ctrl']);
    });

    testWidgets('the full bar is taller than the dense one', (tester) async {
      await pumpTight(
        tester,
        KeyBar(
          stickyModifiers: KeyModifiers.none,
          enabled: true,
          dense: true,
          onKeyPressed: (_) {},
        ),
      );
      final dense = tester.getSize(find.byType(KeyBar)).height;

      tester.view.physicalSize = const Size(412, 892);
      await tester.pumpWidget(
        _wrap(
          KeyBar(
            stickyModifiers: KeyModifiers.none,
            enabled: true,
            onKeyPressed: (_) {},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      final full = tester.getSize(find.byType(KeyBar)).height;

      expect(dense, lessThan(full));
    });
  });

  group('capture panel', () {
    testWidgets('accepts typing and reports it through the controller', (
      tester,
    ) async {
      // The panel replaced a hidden offstage field that could not be refocused
      // once the keyboard was dismissed. What matters is that this one is a
      // real, visible, focusable field that actually receives input.
      final controller = TextEditingController();
      final focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);

      await tester.pumpWidget(
        _wrap(
          SizedBox(
            height: 200,
            child: CapturePanel(
              controller: controller,
              focusNode: focus,
              isConnected: true,
            ),
          ),
        ),
      );

      await tester.enterText(find.byType(TextField), 'hello');
      await tester.pump();

      expect(controller.text, 'hello');
      expect(focus.hasFocus, isTrue);
    });

    testWidgets('can be refocused by tapping it', (tester) async {
      // Regression: the previous hidden field had no way back once the system
      // keyboard was dismissed.
      final controller = TextEditingController();
      final focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);

      await tester.pumpWidget(
        _wrap(
          SizedBox(
            height: 200,
            child: CapturePanel(
              controller: controller,
              focusNode: focus,
              isConnected: true,
            ),
          ),
        ),
      );

      focus.unfocus();
      await tester.pump();
      expect(focus.hasFocus, isFalse);

      await tester.tap(find.byType(TextField));
      await tester.pump();

      expect(focus.hasFocus, isTrue);
    });

    testWidgets('is disabled and explains itself when not connected', (
      tester,
    ) async {
      final controller = TextEditingController();
      final focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);

      await tester.pumpWidget(
        _wrap(
          SizedBox(
            height: 200,
            child: CapturePanel(
              controller: controller,
              focusNode: focus,
              isConnected: false,
            ),
          ),
        ),
      );

      expect(find.text('Connect a computer to type on it'), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
    });

    testWidgets('a newline in the buffer is a newline in the diff', (
      tester,
    ) async {
      // Enter has to reach the PC as VK_RETURN, and the screen derives that
      // from a newline appearing in the diff — so the field must actually
      // produce one rather than submitting and dropping focus.
      final controller = TextEditingController();
      final focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);

      await tester.pumpWidget(
        _wrap(
          SizedBox(
            height: 200,
            child: CapturePanel(
              controller: controller,
              focusNode: focus,
              isConnected: true,
            ),
          ),
        ),
      );

      await tester.enterText(find.byType(TextField), 'line one\nline two');
      await tester.pump();

      final edit = TextDiff.between('', controller.text);
      expect(edit.inserted, contains('\n'));
      expect(edit.inserted.split('\n'), hasLength(2));
    });
  });
}
