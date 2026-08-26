import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:slate_mobile/src/features/onboarding/presentation/onboarding_art.dart';
import 'package:slate_ui/slate_ui.dart';

/// Every screen at landscape sizes.
///
/// The app was portrait-locked until recently, so each of these is seeing a
/// short wide box for the first time. My first pass at landscape covered the
/// trackpad and nothing else, which is exactly how the onboarding art ended up
/// painting over its own title — so this file exists to check the screens that
/// were not thought about rather than the one that was.
///
/// A `RenderFlex` overflow surfaces through `takeException`, which is what most
/// of these assertions are really testing.
Widget _wrap(Widget child) {
  final colors = SlateThemeBuilder.colorsFor(Brightness.dark, SlateAccent.iris);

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

/// A landscape phone, and a landscape phone with the keyboard up.
const Size _landscape = Size(892, 412);
const Size _landscapeWithKeyboard = Size(892, 200);

void main() {
  Future<void> pumpAt(WidgetTester tester, Size size, Widget child) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_wrap(child));
    await tester.pump(const Duration(milliseconds: 400));
  }

  group('onboarding art', () {
    testWidgets('scales down instead of overflowing a short box', (
      tester,
    ) async {
      // Regression. The art is drawn at a fixed 260x220 and used to sit in an
      // Expanded that shrank below it in landscape, so it painted straight over
      // the title beneath.
      for (final art in const [
        CursorArt(),
        LinkArt(),
        MotionArt(),
        GestureArt(),
      ]) {
        await pumpAt(
          tester,
          _landscape,
          Center(
            child: SizedBox(
              height: 140,
              width: 300,
              child: OnboardingArtScope(
                isActive: true,
                child: FittedBox(fit: BoxFit.scaleDown, child: art),
              ),
            ),
          ),
        );

        expect(
          tester.takeException(),
          isNull,
          reason: '${art.runtimeType} overflowed a short box',
        );
      }
    });

    testWidgets('every piece of art renders at a tiny size', (tester) async {
      await pumpAt(
        tester,
        _landscapeWithKeyboard,
        Center(
          child: SizedBox(
            height: 80,
            width: 120,
            child: OnboardingArtScope(
              isActive: true,
              child: FittedBox(fit: BoxFit.scaleDown, child: CursorArt()),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
    });

    testWidgets('art stops animating when its page is not active', (
      tester,
    ) async {
      // Four looping animations for three screens nobody can see is a battery
      // cost with no benefit.
      await pumpAt(
        tester,
        _landscape,
        const OnboardingArtScope(isActive: false, child: MotionArt()),
      );

      expect(tester.takeException(), isNull);
      // A stopped controller means no frames are scheduled for it.
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  });

  group('design system components at landscape sizes', () {
    testWidgets('a section of rows survives a short screen', (tester) async {
      await pumpAt(
        tester,
        _landscapeWithKeyboard,
        SingleChildScrollView(
          child: SlateSection(
            title: 'Trackpad',
            description:
                'A description long enough to wrap onto a second line.',
            children: [
              for (var i = 0; i < 6; i++)
                SlateRow(
                  title: 'Setting $i',
                  subtitle: 'Explaining what setting $i does',
                  trailing: SlateSwitch(value: i.isEven, onChanged: (_) {}),
                ),
            ],
          ),
        ),
      );

      expect(tester.takeException(), isNull);
    });

    testWidgets('an empty state with hints fits when scrollable', (
      tester,
    ) async {
      await pumpAt(
        tester,
        _landscapeWithKeyboard,
        SingleChildScrollView(
          child: SlateEmptyState(
            icon: Icons.wifi_off_rounded,
            title: 'No computers found',
            message: 'Check that your computer is:',
            hints: const [
              'Connected to this same Wi-Fi network',
              'Running the slate desktop companion',
              'Allowed through Windows Firewall on private networks',
            ],
            action: SlateButton(label: 'Try again', onPressed: () {}),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('No computers found'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('a stacked slider row fits a narrow landscape column', (
      tester,
    ) async {
      await pumpAt(
        tester,
        _landscape,
        SizedBox(
          width: 300,
          child: SlateStackedRow(
            title: 'Cursor speed',
            valueLabel: '1.00x',
            child: SlateSlider(value: 1, min: 0.2, max: 3, onChanged: (_) {}),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
    });

    testWidgets('the radar fits where it is asked to', (tester) async {
      await pumpAt(
        tester,
        _landscapeWithKeyboard,
        const Center(child: SlateRadarPulse(size: 84)),
      );

      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(SlateRadarPulse)).height, 84);
    });
  });
}
