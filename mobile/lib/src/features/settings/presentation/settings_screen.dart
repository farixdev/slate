import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:slate_ui/slate_ui.dart';

import '../../../app/providers.dart';
import '../../keyboard/presentation/keyboard_screen.dart';
import 'appearance_settings.dart';
import 'connection_settings.dart';
import 'diagnostics_screen.dart';
import 'trackpad_settings_screen.dart';

/// The settings index.
///
/// Four destinations rather than one very long scroll. A single page would put
/// the accent picker next to the packet counters, which tells the user nothing
/// about where to look for what — grouping by what someone is trying to do is
/// what makes settings findable.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = SlateTheme.of(context);
    final preferences = ref.watch(preferencesProvider);
    final connection = ref.watch(connectionProvider);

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
                  title: 'Settings',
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
                      title: 'Feel',
                      children: [
                        _NavRow(
                          icon: Icons.touch_app_outlined,
                          title: 'Trackpad',
                          subtitle: 'Sensitivity, acceleration, gestures',
                          onTap: () =>
                              _open(context, const TrackpadSettingsScreen()),
                        ),
                        // A second, discoverable route to the keyboard. The
                        // header icon is faster once you know it is there;
                        // settings is where someone looks when they do not.
                        _NavRow(
                          icon: Icons.keyboard_alt_outlined,
                          title: 'Keyboard',
                          subtitle: 'Type on your computer from the phone',
                          onTap: () => _open(context, const KeyboardScreen()),
                        ),
                        SlateRow(
                          leading: _RowIcon(icon: Icons.vibration_rounded),
                          title: 'Haptic feedback',
                          subtitle: 'A gentle tap when you click',
                          trailing: SlateSwitch(
                            value: preferences.hapticsEnabled,
                            semanticLabel: 'Haptic feedback',
                            onChanged: preferences.setHapticsEnabled,
                          ),
                        ),
                        SlateRow(
                          leading: _RowIcon(
                            icon: Icons.brightness_high_rounded,
                          ),
                          title: 'Keep screen awake',
                          subtitle: 'While the trackpad is open',
                          trailing: SlateSwitch(
                            value: preferences.keepAwake,
                            semanticLabel: 'Keep screen awake',
                            onChanged: preferences.setKeepAwake,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: SlateSpacing.xxl),
                    SlateSection(
                      title: 'Connection',
                      children: [
                        _NavRow(
                          icon: Icons.devices_rounded,
                          title: 'Computers',
                          subtitle: preferences.computers.isEmpty
                              ? 'None paired yet'
                              : '${preferences.computers.length} paired',
                          onTap: () =>
                              _open(context, const ConnectionSettingsScreen()),
                        ),
                        SlateRow(
                          leading: _RowIcon(icon: Icons.bolt_rounded),
                          title: 'Connect automatically',
                          subtitle: 'Reconnect to the last computer on open',
                          trailing: SlateSwitch(
                            value: preferences.autoConnect,
                            semanticLabel: 'Connect automatically',
                            onChanged: preferences.setAutoConnect,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: SlateSpacing.xxl),
                    SlateSection(
                      title: 'Appearance',
                      children: [
                        _NavRow(
                          icon: Icons.palette_outlined,
                          title: 'Theme and accent',
                          subtitle: switch (preferences.themeMode) {
                            ThemeMode.light =>
                              'Light · ${preferences.accent.label}',
                            ThemeMode.dark =>
                              'Dark · ${preferences.accent.label}',
                            ThemeMode.system =>
                              'System · ${preferences.accent.label}',
                          },
                          onTap: () =>
                              _open(context, const AppearanceSettingsScreen()),
                        ),
                      ],
                    ),
                    const SizedBox(height: SlateSpacing.xxl),
                    SlateSection(
                      title: 'Advanced',
                      description:
                          'slate only talks to computers on your local network. '
                          'Nothing is sent to the internet.',
                      children: [
                        _NavRow(
                          icon: Icons.monitor_heart_outlined,
                          title: 'Diagnostics',
                          subtitle: connection.isConnected
                              ? 'Connected · ${connection.status.roundTripMillis.round()} ms'
                              : 'Connection details and logs',
                          onTap: () =>
                              _open(context, const DiagnosticsScreen()),
                        ),
                      ],
                    ),
                    const SizedBox(height: SlateSpacing.xxxl),
                    Center(
                      child: Text(
                        'slate 1.0.0',
                        style: theme.text.caption.copyWith(
                          color: theme.colors.textTertiary,
                        ),
                      ),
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

  void _open(BuildContext context, Widget screen) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }
}

class _NavRow extends StatelessWidget {
  const _NavRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    return SlateRow(
      leading: _RowIcon(icon: icon),
      title: title,
      subtitle: subtitle,
      onTap: onTap,
      trailing: Icon(
        Icons.chevron_right_rounded,
        size: 20,
        color: theme.colors.textTertiary,
      ),
    );
  }
}

/// The tinted square that leads every settings row.
class _RowIcon extends StatelessWidget {
  const _RowIcon({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: theme.colors.accentWash(theme.isDark ? 0.12 : 0.09),
        borderRadius: SlateRadius.allSm,
      ),
      child: Icon(icon, size: 17, color: theme.colors.accent),
    );
  }
}
