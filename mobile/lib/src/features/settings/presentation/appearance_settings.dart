import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:slate_ui/slate_ui.dart';

import '../../../app/providers.dart';

/// Theme and accent.
///
/// The accent is the only saturated colour in the whole system, which is what
/// makes it safe to let a user change it: swapping it cannot break a layout or
/// take a contrast ratio below the line, because every other colour in the
/// palette is fixed.
class AppearanceSettingsScreen extends ConsumerWidget {
  const AppearanceSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = SlateTheme.of(context);
    final preferences = ref.watch(preferencesProvider);

    return Scaffold(
      backgroundColor: theme.colors.canvas,
      body: SlateBackdrop(
        intensity: 0.6,
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  SlateSpacing.pageMobile,
                  SlateSpacing.lg,
                  SlateSpacing.pageMobile,
                  SlateSpacing.xl,
                ),
                child: SlateHeader(
                  title: 'Appearance',
                  leading: SlateIconButton(
                    icon: Icons.arrow_back_rounded,
                    tooltip: 'Back',
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                    SlateSpacing.pageMobile,
                    0,
                    SlateSpacing.pageMobile,
                    SlateSpacing.xxxl,
                  ),
                  children: [
                    SlateSection(
                      title: 'Theme',
                      children: [
                        SlateStackedRow(
                          title: 'Appearance',
                          child: SlateSegmented<ThemeMode>(
                            options: const [
                              ThemeMode.light,
                              ThemeMode.dark,
                              ThemeMode.system,
                            ],
                            selected: preferences.themeMode,
                            labelOf: (mode) => switch (mode) {
                              ThemeMode.light => 'Light',
                              ThemeMode.dark => 'Dark',
                              ThemeMode.system => 'System',
                            },
                            onChanged: preferences.setThemeMode,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: SlateSpacing.xxl),
                    SlateSection(
                      title: 'Accent',
                      description:
                          'Used for the light under your finger and for the '
                          'one action on each screen that matters most.',
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(SlateSpacing.xl),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              for (final accent in SlateAccent.values)
                                _AccentSwatch(
                                  accent: accent,
                                  isSelected: preferences.accent == accent,
                                  isDark: theme.isDark,
                                  onTap: () => preferences.setAccent(accent),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: SlateSpacing.xxl),
                    SlateSection(
                      title: 'Sound',
                      description:
                          'Off by default. A trackpad that clicks audibly is '
                          'a trackpad nobody uses in a meeting.',
                      children: [
                        SlateRow(
                          title: 'Sound effects',
                          subtitle: 'A soft click on tap',
                          trailing: SlateSwitch(
                            value: preferences.soundEnabled,
                            semanticLabel: 'Sound effects',
                            onChanged: preferences.setSoundEnabled,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AccentSwatch extends StatelessWidget {
  const _AccentSwatch({
    required this.accent,
    required this.isSelected,
    required this.isDark,
    required this.onTap,
  });

  final SlateAccent accent;
  final bool isSelected;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);
    final primary = isDark ? accent.darkPrimary : accent.lightPrimary;
    final secondary = isDark ? accent.darkSecondary : accent.lightSecondary;

    return Column(
      children: [
        GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: SlateMotion.normal,
            curve: SlateMotion.spring,
            width: 52,
            height: 52,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: isSelected ? primary : theme.colors.hairline,
                width: isSelected ? 2 : 1,
              ),
            ),
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: [primary, secondary],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                boxShadow: isSelected
                    ? [
                        BoxShadow(
                          color: primary.withValues(alpha: 0.45),
                          blurRadius: 16,
                          spreadRadius: -2,
                        ),
                      ]
                    : SlateElevation.none,
              ),
              child: isSelected
                  ? Icon(
                      Icons.check_rounded,
                      size: 18,
                      color: isDark ? Colors.black87 : Colors.white,
                    )
                  : null,
            ),
          ),
        ),
        const SizedBox(height: SlateSpacing.sm),
        Text(
          accent.label,
          style: theme.text.caption.copyWith(
            color: isSelected
                ? theme.colors.textPrimary
                : theme.colors.textTertiary,
          ),
        ),
      ],
    );
  }
}
