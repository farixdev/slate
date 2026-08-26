import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:slate_client/slate_client.dart';
import 'package:slate_mobile/src/features/trackpad/domain/gesture_engine.dart';
import 'package:slate_mobile/src/features/trackpad/presentation/connection_header.dart';
import 'package:slate_mobile/src/features/trackpad/presentation/trackpad_buttons.dart';
import 'package:slate_mobile/src/features/trackpad/presentation/trackpad_pad.dart';
import 'package:slate_mobile/src/features/trackpad/presentation/trackpad_surface.dart';
import 'package:slate_protocol/slate_protocol.dart';
import 'package:slate_ui/slate_ui.dart';

/// The phone's touch surface and status strip, as widgets.
///
/// The gesture engine has its own exhaustive suite; what these cover is the
/// layer between a real pointer event and that engine, plus the promise that
/// every connection state produces a sentence a person can act on rather than
/// a spinner.
Widget _wrap(Widget child, {Brightness brightness = Brightness.dark}) {
  final colors = SlateThemeBuilder.colorsFor(brightness, SlateAccent.iris);

  return MaterialApp(
    theme: SlateThemeBuilder.material(colors),
    home: SlateTheme(
      data: SlateThemeData(colors: colors),
      child: Scaffold(
        backgroundColor: colors.canvas,
        body: SlateBackdrop(child: child),
      ),
    ),
  );
}

void main() {
  group('connection header', () {
    Future<void> pumpWith(WidgetTester tester, LinkStatus status) {
      return tester.pumpWidget(
        _wrap(
          ConnectionHeader(
            status: status,
            onTap: () {},
            onSettings: () {},
            onKeyboard: () {},
          ),
        ),
      );
    }

    testWidgets('connected shows the computer name and latency', (
      tester,
    ) async {
      await pumpWith(
        tester,
        const LinkStatus(
          state: LinkState.connected,
          computer: DeviceIdentity(
            id: 'pc',
            name: 'Faris-PC',
            platform: DevicePlatform.windows,
          ),
          roundTripMillis: 8.4,
        ),
      );

      expect(find.text('Faris-PC'), findsOneWidget);
      expect(find.textContaining('8 ms'), findsOneWidget);
    });

    testWidgets('disconnected invites the user to connect', (tester) async {
      await pumpWith(tester, const LinkStatus(state: LinkState.disconnected));

      expect(find.text('No computer connected'), findsOneWidget);
      expect(find.text('Tap to connect a computer'), findsOneWidget);
    });

    testWidgets('every failure produces its own actionable sentence', (
      tester,
    ) async {
      // No state may fall through to a generic message: "could not connect"
      // tells a user nothing about whether to wait or go and check the PC.
      final seen = <String>{};

      for (final failure in LinkFailure.values) {
        await pumpWith(
          tester,
          LinkStatus(state: LinkState.disconnected, failure: failure),
        );

        final subtitle = tester
            .widgetList<Text>(find.byType(Text))
            .map((text) => text.data ?? '')
            .where((data) => data.isNotEmpty)
            .toList();

        expect(
          subtitle,
          isNotEmpty,
          reason: 'no text rendered for ${failure.name}',
        );
        seen.addAll(subtitle);
      }

      expect(seen.length, greaterThan(4));
    });

    testWidgets('reconnecting says which computer it is chasing', (
      tester,
    ) async {
      await pumpWith(
        tester,
        const LinkStatus(
          state: LinkState.reconnecting,
          computer: DeviceIdentity(
            id: 'pc',
            name: 'Faris-PC',
            platform: DevicePlatform.windows,
          ),
          reconnectAttempt: 2,
        ),
      );

      expect(find.text('Reconnecting'), findsOneWidget);
      expect(find.textContaining('Faris-PC'), findsOneWidget);
    });

    testWidgets('a long outage changes the wording', (tester) async {
      await pumpWith(
        tester,
        const LinkStatus(
          state: LinkState.reconnecting,
          computer: DeviceIdentity(
            id: 'pc',
            name: 'Faris-PC',
            platform: DevicePlatform.windows,
          ),
          reconnectAttempt: 6,
        ),
      );

      expect(find.text('Still trying to reach Faris-PC'), findsOneWidget);
    });

    testWidgets('tapping opens the connect flow', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        _wrap(
          ConnectionHeader(
            status: const LinkStatus(state: LinkState.disconnected),
            onTap: () => tapped = true,
            onSettings: () {},
            onKeyboard: () {},
          ),
        ),
      );

      await tester.tap(find.text('No computer connected'));
      expect(tapped, isTrue);
    });
  });

  group('trackpad surface', () {
    late List<InputEvent> sent;
    late GestureEngine engine;
    late SurfaceVisualState visual;

    setUp(() {
      sent = [];
      visual = SurfaceVisualState();
      engine = GestureEngine(
        callbacks: GestureCallbacks(
          onCursorMove: (dx, dy) => sent.add(CursorMoveEvent(dx, dy)),
          onButton: (button, action) => sent.add(ButtonEvent(button, action)),
          onScroll: (dx, dy, flags) =>
              sent.add(ScrollEvent(dx, dy, flags: flags)),
          onScrollEnd: () => sent.add(const ScrollEndEvent()),
          onGesture: (kind, fingers) =>
              sent.add(GestureEvent(kind, fingers: fingers)),
          onHaptic: (_) {},
          onDragChanged: visual.setDragging,
        ),
      );
    });

    tearDown(() => visual.dispose());

    Future<void> pumpPad(WidgetTester tester, {required bool enabled}) {
      return tester.pumpWidget(
        _wrap(
          SizedBox(
            width: 360,
            height: 500,
            child: TrackpadPad(
              engine: engine,
              visual: visual,
              enabled: enabled,
              disabledMessage: const Text('Not connected'),
            ),
          ),
        ),
      );
    }

    testWidgets('a real drag on the surface produces cursor movement', (
      tester,
    ) async {
      await pumpPad(tester, enabled: true);

      final gesture = await tester.startGesture(const Offset(180, 250));
      for (var i = 1; i <= 12; i++) {
        await gesture.moveBy(const Offset(10, 6));
        await tester.pump(const Duration(milliseconds: 10));
      }
      await gesture.up();
      await tester.pump();

      final moves = sent.whereType<CursorMoveEvent>().toList();
      expect(moves, isNotEmpty);
      expect(moves.fold(0.0, (sum, move) => sum + move.dx), greaterThan(0));
    });

    testWidgets('a tap on the surface is a left click', (tester) async {
      await pumpPad(tester, enabled: true);

      await tester.tapAt(const Offset(180, 250));
      await tester.pump();

      expect(
        sent.whereType<ButtonEvent>().single,
        const ButtonEvent.leftClick(),
      );
    });

    testWidgets('a disabled surface swallows every touch', (tester) async {
      // With nothing on the other end, a gesture must produce nothing at all
      // rather than being queued or half-processed.
      await pumpPad(tester, enabled: false);

      final gesture = await tester.startGesture(const Offset(180, 250));
      await gesture.moveBy(const Offset(80, 80));
      await tester.pump(const Duration(milliseconds: 20));
      await gesture.up();
      await tester.pump();

      expect(sent, isEmpty);
      expect(find.text('Not connected'), findsOneWidget);
    });

    testWidgets('the surface repaints without rebuilding on touch', (
      tester,
    ) async {
      // The performance contract: touch movement drives the painter through a
      // notifier, so it must not rebuild the widget tree.
      await pumpPad(tester, enabled: true);

      final before = tester.widget<CustomPaint>(find.byType(CustomPaint).first);

      final gesture = await tester.startGesture(const Offset(180, 250));
      await gesture.moveBy(const Offset(40, 40));
      await tester.pump(const Duration(milliseconds: 20));

      final after = tester.widget<CustomPaint>(find.byType(CustomPaint).first);
      expect(
        identical(before.painter, after.painter),
        isTrue,
        reason: 'the painter was rebuilt, so touch is going through setState',
      );

      await gesture.up();
      await tester.pump();
    });

    testWidgets('renders in the light theme too', (tester) async {
      await tester.pumpWidget(
        _wrap(
          SizedBox(
            width: 360,
            height: 500,
            child: TrackpadPad(engine: engine, visual: visual, enabled: true),
          ),
          brightness: Brightness.light,
        ),
      );

      expect(tester.takeException(), isNull);
    });
  });

  group('landscape', () {
    late GestureEngine engine;
    late SurfaceVisualState visual;

    setUp(() {
      visual = SurfaceVisualState();
      engine = GestureEngine(
        callbacks: GestureCallbacks(
          onCursorMove: (_, _) {},
          onButton: (_, _) {},
          onScroll: (_, _, _) {},
          onScrollEnd: () {},
          onGesture: (_, _) {},
          onHaptic: (_) {},
        ),
      );
    });

    tearDown(() => visual.dispose());

    /// A landscape phone: short, wide, and with very little vertical room.
    Future<void> pumpLandscape(WidgetTester tester, Widget child) async {
      tester.view.physicalSize = const Size(892, 412);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_wrap(child));
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('the header drops its second line when compact', (
      tester,
    ) async {
      await pumpLandscape(
        tester,
        ConnectionHeader(
          status: const LinkStatus(state: LinkState.disconnected),
          onTap: () {},
          onSettings: () {},
          onKeyboard: () {},
          compact: true,
        ),
      );

      expect(find.text('No computer connected'), findsOneWidget);
      expect(
        find.text('Tap to connect a computer'),
        findsNothing,
        reason: 'the subtitle should be dropped to give the pad its height',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the header keeps both lines when not compact', (tester) async {
      await pumpLandscape(
        tester,
        ConnectionHeader(
          status: const LinkStatus(state: LinkState.disconnected),
          onTap: () {},
          onSettings: () {},
          onKeyboard: () {},
        ),
      );

      expect(find.text('Tap to connect a computer'), findsOneWidget);
    });

    testWidgets('the keyboard button is reachable from the header', (
      tester,
    ) async {
      var opened = false;
      await pumpLandscape(
        tester,
        ConnectionHeader(
          status: const LinkStatus(state: LinkState.connected),
          onTap: () {},
          onSettings: () {},
          onKeyboard: () => opened = true,
        ),
      );

      await tester.tap(find.byIcon(Icons.keyboard_alt_outlined));
      await tester.pump();

      expect(opened, isTrue);
    });

    testWidgets('the pad and its buttons fit a short landscape screen', (
      tester,
    ) async {
      // A RenderFlex overflow shows up through takeException, so this is the
      // check that the whole column actually fits.
      await pumpLandscape(
        tester,
        Column(
          children: [
            ConnectionHeader(
              status: const LinkStatus(state: LinkState.connected),
              onTap: () {},
              onSettings: () {},
              onKeyboard: () {},
              compact: true,
            ),
            const SizedBox(height: SlateSpacing.sm),
            Expanded(
              child: TrackpadPad(engine: engine, visual: visual, enabled: true),
            ),
            const SizedBox(height: SlateSpacing.sm),
            TrackpadButtons(
              enabled: true,
              compact: true,
              onLeft: () {},
              onRight: () {},
            ),
          ],
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Left'), findsOneWidget);
      expect(find.text('Right'), findsOneWidget);
    });

    testWidgets('the compact button bar is shorter than the full one', (
      tester,
    ) async {
      // Aligned rather than filled: the backdrop stretches its child to the
      // whole screen, which would make both measurements the screen height.
      await pumpLandscape(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: TrackpadButtons(
            enabled: true,
            compact: true,
            onLeft: () {},
            onRight: () {},
          ),
        ),
      );
      final compact = tester.getSize(find.byType(TrackpadButtons)).height;

      await pumpLandscape(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: TrackpadButtons(enabled: true, onLeft: () {}, onRight: () {}),
        ),
      );
      final full = tester.getSize(find.byType(TrackpadButtons)).height;

      expect(compact, lessThan(full));
      expect(compact, greaterThan(0));
    });

    testWidgets('a drag still works on a wide short surface', (tester) async {
      // The pad is a very different shape in landscape; the gesture path must
      // not care.
      final moves = <Offset>[];
      final tracking = GestureEngine(
        callbacks: GestureCallbacks(
          onCursorMove: (dx, dy) => moves.add(Offset(dx, dy)),
          onButton: (_, _) {},
          onScroll: (_, _, _) {},
          onScrollEnd: () {},
          onGesture: (_, _) {},
          onHaptic: (_) {},
        ),
      );

      await pumpLandscape(
        tester,
        SizedBox(
          height: 260,
          child: TrackpadPad(engine: tracking, visual: visual, enabled: true),
        ),
      );

      final gesture = await tester.startGesture(const Offset(400, 130));
      for (var i = 1; i <= 10; i++) {
        await gesture.moveBy(const Offset(14, 4));
        await tester.pump(const Duration(milliseconds: 10));
      }
      await gesture.up();
      await tester.pump();

      expect(moves, isNotEmpty);
      expect(moves.fold(0.0, (sum, move) => sum + move.dx), greaterThan(0));
    });
  });

  group('click buttons', () {
    testWidgets('press fires immediately, not on release', (tester) async {
      // A physical trackpad button clicks when it goes down; waiting for the
      // finger to lift adds a delay the user can feel.
      var left = 0;
      var right = 0;

      await tester.pumpWidget(
        _wrap(
          TrackpadButtons(
            enabled: true,
            onLeft: () => left++,
            onRight: () => right++,
          ),
        ),
      );

      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Left')),
      );
      await tester.pump();
      expect(left, 1, reason: 'the click did not fire on press');

      await gesture.up();
      await tester.pump();
      expect(left, 1, reason: 'the click fired twice');

      await tester.tap(find.text('Right'));
      await tester.pump();
      expect(right, 1);
    });

    testWidgets('disabled buttons do nothing', (tester) async {
      var pressed = 0;

      await tester.pumpWidget(
        _wrap(
          TrackpadButtons(
            enabled: false,
            onLeft: () => pressed++,
            onRight: () => pressed++,
          ),
        ),
      );

      await tester.tap(find.text('Left'));
      await tester.pump();

      expect(pressed, 0);
    });
  });
}
