import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:slate_ui/slate_ui.dart';

import '../core/app_preferences.dart';
import '../features/connection/presentation/connect_screen.dart';
import '../features/onboarding/presentation/onboarding_screen.dart';
import '../features/trackpad/presentation/trackpad_screen.dart';
import 'providers.dart';

/// The root of the phone app.
///
/// Holds three responsibilities and nothing else: wait for services to load,
/// build the theme from the user's preferences, and pick the first screen.
class SlateApp extends ConsumerWidget {
  const SlateApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final services = ref.watch(appServicesProvider);

    return services.when(
      // A brief, deliberately quiet splash. Preferences load in a few
      // milliseconds; a spinner here would flash and look broken.
      loading: () => const _BootScreen(),
      error: (error, stack) => const _BootScreen(failed: true),
      data: (services) => ListenableBuilder(
        listenable: services.preferences,
        builder: (context, _) => _ThemedApp(preferences: services.preferences),
      ),
    );
  }
}

class _ThemedApp extends StatelessWidget {
  const _ThemedApp({required this.preferences});

  final AppPreferences preferences;

  @override
  Widget build(BuildContext context) {
    final light = SlateThemeBuilder.colorsFor(
      Brightness.light,
      preferences.accent,
    );
    final dark = SlateThemeBuilder.colorsFor(
      Brightness.dark,
      preferences.accent,
    );

    return MaterialApp(
      title: 'slate',
      debugShowCheckedModeBanner: false,
      themeMode: preferences.themeMode,
      theme: SlateThemeBuilder.material(light),
      darkTheme: SlateThemeBuilder.material(dark),
      builder: (context, child) {
        final brightness = Theme.of(context).brightness;
        final colors = brightness == Brightness.dark ? dark : light;

        return SlateTheme(
          data: SlateThemeData(colors: colors),
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            // The system bars sit on our canvas, so their icons have to be
            // tinted against it rather than against whatever Material assumed.
            value: SystemUiOverlayStyle(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: Colors.transparent,
              statusBarIconBrightness: colors.isDark
                  ? Brightness.light
                  : Brightness.dark,
              statusBarBrightness: colors.isDark
                  ? Brightness.dark
                  : Brightness.light,
              systemNavigationBarIconBrightness: colors.isDark
                  ? Brightness.light
                  : Brightness.dark,
            ),
            child: MediaQuery.withNoTextScaling(child: child!),
          ),
        );
      },
      home: preferences.hasOnboarded
          ? const _HomeGate()
          : const OnboardingScreen(),
    );
  }
}

/// Chooses between the trackpad and the connect screen on launch.
///
/// A returning user with a remembered computer goes straight to the trackpad,
/// which auto-connects behind the header — that is the whole point of storing a
/// pairing token. A user with nothing paired goes to the connect screen,
/// because a trackpad with nothing on the other end would be a dead end.
class _HomeGate extends ConsumerWidget {
  const _HomeGate();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preferences = ref.watch(preferencesProvider);

    if (preferences.computers.isEmpty) {
      return const ConnectScreen(isFirstRun: true);
    }
    return const TrackpadScreen();
  }
}

/// Shown for the few milliseconds before preferences resolve.
class _BootScreen extends StatelessWidget {
  const _BootScreen({this.failed = false});

  final bool failed;

  @override
  Widget build(BuildContext context) {
    final colors = SlateColors.dark;

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: SlateThemeBuilder.material(colors),
      home: SlateTheme(
        data: SlateThemeData(colors: colors),
        child: Scaffold(
          backgroundColor: colors.canvas,
          body: SlateBackdrop(
            child: Center(
              child: failed
                  ? Padding(
                      padding: const EdgeInsets.all(SlateSpacing.xxxl),
                      child: Text(
                        'slate could not start up properly. Closing and '
                        'reopening the app usually fixes it.',
                        textAlign: TextAlign.center,
                        style: SlateTypography(
                          color: colors.textPrimary,
                          secondaryColor: colors.textSecondary,
                        ).bodyMuted,
                      ),
                    )
                  : const _Wordmark(),
            ),
          ),
        ),
      ),
    );
  }
}

/// The slate mark: a rounded surface with a single lit point on it.
///
/// Reads as a trackpad with a finger on it at any size, which is exactly what
/// the product is, and it needs no bundled asset.
class _Wordmark extends StatelessWidget {
  const _Wordmark({this.size = 64});

  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);
    final colors = theme.colors;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: size,
          height: size * 0.78,
          decoration: BoxDecoration(
            color: colors.surfaceRaised,
            borderRadius: SlateRadius.allMd,
            border: Border.all(color: colors.hairline),
            boxShadow: theme.restingShadow,
          ),
          child: Align(
            alignment: const Alignment(0.35, -0.2),
            child: Container(
              width: size * 0.2,
              height: size * 0.2,
              decoration: BoxDecoration(
                gradient: colors.accentGradient,
                shape: BoxShape.circle,
                boxShadow: theme.accentBloom,
              ),
            ),
          ),
        ),
        const SizedBox(height: SlateSpacing.lg),
        Text('slate', style: theme.text.headline.copyWith(letterSpacing: 2)),
      ],
    );
  }
}

/// The mark, reusable on the onboarding and connect screens.
class SlateWordmark extends StatelessWidget {
  const SlateWordmark({this.size = 64, super.key});

  final double size;

  @override
  Widget build(BuildContext context) => _Wordmark(size: size);
}
