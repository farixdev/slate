import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:slate_mobile/src/app/slate_app.dart';
import 'package:slate_mobile/src/features/connection/presentation/connect_screen.dart';
import 'package:slate_mobile/src/features/onboarding/presentation/onboarding_screen.dart';

/// Leaving the introduction used to build the connect screen twice: once
/// because the app's home changed, and once because the introduction pushed it.
/// Both started a search, and the phone froze when a computer answered.
void main() {
  Future<void> openApp(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const ProviderScope(child: SlateApp()));
    await tester.pump();
    await tester.pump();
    expect(find.byType(OnboardingScreen), findsOneWidget);
  }

  Future<void> expectOneConnectScreen(WidgetTester tester) async {
    for (var frame = 0; frame < 30; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(
        find.byType(ConnectScreen, skipOffstage: false).evaluate().length,
        lessThanOrEqualTo(1),
        reason: 'frame $frame',
      );
    }
    expect(find.byType(ConnectScreen), findsOneWidget);
    expect(find.byType(OnboardingScreen), findsNothing);

    // Let the screen's five second hint timer finish before the test ends.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpWidget(const SizedBox());
  }

  testWidgets('skipping the introduction opens one connect screen', (
    tester,
  ) async {
    await openApp(tester);
    await tester.tap(find.text('Skip'));
    await expectOneConnectScreen(tester);
  });

  testWidgets('finishing the introduction opens one connect screen', (
    tester,
  ) async {
    await openApp(tester);
    for (var page = 0; page < 3; page++) {
      await tester.tap(find.text('Continue'));
      for (var frame = 0; frame < 60; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }
    await tester.tap(find.text('Find my computer'));
    await expectOneConnectScreen(tester);
  });
}
