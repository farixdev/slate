import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:slate_protocol/slate_protocol.dart';
import 'package:slate_ui/slate_ui.dart';

import '../../input/gesture_bindings.dart';
import '../providers.dart';
import '../widgets/page_scaffold.dart';

/// The same trackpad controls the phone has, plus the things only a PC has.
///
/// Both ends expose the same knobs on purpose. A user adjusting sensitivity is
/// usually sitting at the computer with the phone in hand, and making them pick
/// up the other device to change a slider would be the kind of small friction
/// that makes software feel unfinished. Changes sync in both directions.
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final host = ref.watch(hostProvider);
    final settings = ref.watch(settingsProvider);

    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final trackpad = settings.trackpad;

        void update(TrackpadSettings next) => host.applyTrackpadSettings(next);

        return PageScaffold(
          title: 'Settings',
          subtitle: 'Shared with the connected phone',
          children: [
            SlateSection(
              title: 'Cursor',
              description:
                  'Acceleration makes a quick flick travel further while a '
                  'slow, deliberate movement stays precise.',
              children: [
                SlateStackedRow(
                  title: 'Cursor speed',
                  valueLabel:
                      '${trackpad.cursorSensitivity.toStringAsFixed(2)}×',
                  child: SlateSlider(
                    value: trackpad.cursorSensitivity,
                    min: kMinSensitivity,
                    max: kMaxSensitivity,
                    onChanged: (value) =>
                        update(trackpad.copyWith(cursorSensitivity: value)),
                  ),
                ),
                SlateStackedRow(
                  title: 'Acceleration',
                  child: SlateSegmented<AccelerationProfile>(
                    options: AccelerationProfile.values,
                    selected: trackpad.acceleration,
                    labelOf: (profile) => switch (profile) {
                      AccelerationProfile.off => 'Off',
                      AccelerationProfile.low => 'Low',
                      AccelerationProfile.medium => 'Medium',
                      AccelerationProfile.high => 'High',
                    },
                    onChanged: (value) =>
                        update(trackpad.copyWith(acceleration: value)),
                  ),
                ),
                SlateStackedRow(
                  title: 'Cursor control',
                  subtitle:
                      trackpad.pointerMode == PointerInjectionMode.precision
                      ? 'Bypasses this PC’s pointer speed, so the feel is the '
                            'same on every computer'
                      : 'Uses Windows pointer settings, so it works everywhere '
                            'including games',
                  child: SlateSegmented<PointerInjectionMode>(
                    options: PointerInjectionMode.values,
                    selected: trackpad.pointerMode,
                    labelOf: (mode) => mode == PointerInjectionMode.compatible
                        ? 'Standard'
                        : 'Precision',
                    onChanged: (value) =>
                        update(trackpad.copyWith(pointerMode: value)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: SlateSpacing.xxl),
            SlateSection(
              title: 'Scrolling',
              children: [
                SlateStackedRow(
                  title: 'Scroll speed',
                  valueLabel:
                      '${trackpad.scrollSensitivity.toStringAsFixed(2)}×',
                  child: SlateSlider(
                    value: trackpad.scrollSensitivity,
                    min: kMinSensitivity,
                    max: kMaxSensitivity,
                    onChanged: (value) =>
                        update(trackpad.copyWith(scrollSensitivity: value)),
                  ),
                ),
                SlateRow(
                  title: 'Natural scrolling',
                  subtitle: 'Content follows the fingers',
                  trailing: SlateSwitch(
                    value: trackpad.naturalScrolling,
                    semanticLabel: 'Natural scrolling',
                    onChanged: (value) =>
                        update(trackpad.copyWith(naturalScrolling: value)),
                  ),
                ),
                SlateRow(
                  title: 'Momentum',
                  subtitle: 'A flick keeps scrolling and slows down',
                  trailing: SlateSwitch(
                    value: trackpad.scrollMomentum,
                    semanticLabel: 'Scroll momentum',
                    onChanged: (value) =>
                        update(trackpad.copyWith(scrollMomentum: value)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: SlateSpacing.xxl),
            _GestureSection(
              bindings: settings.gestures,
              onChanged: host.applyGestureBindings,
            ),
            const SizedBox(height: SlateSpacing.xxl),
            SlateSection(
              title: 'This computer',
              children: [
                SlateRow(
                  title: 'Computer name',
                  subtitle: 'How this PC appears on your phone',
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        settings.computerName,
                        style: SlateTheme.of(context).text.bodyStrong,
                      ),
                      const SizedBox(width: SlateSpacing.md),
                      SlateButton(
                        label: 'Rename',
                        size: SlateButtonSize.small,
                        style: SlateButtonStyle.ghost,
                        onPressed: () async {
                          final name = await _askForName(
                            context,
                            settings.computerName,
                          );
                          if (name == null) return;
                          settings.renameComputer(name);
                        },
                      ),
                    ],
                  ),
                ),
                SlateRow(
                  title: 'Start with Windows',
                  subtitle: 'Launch to the tray when you sign in',
                  trailing: SlateSwitch(
                    value: settings.startWithWindows,
                    semanticLabel: 'Start with Windows',
                    onChanged: (value) {
                      final ok = settings.setStartWithWindows(value);
                      if (!ok && context.mounted) {
                        _showStartupFailure(context);
                      }
                    },
                  ),
                ),
                SlateRow(
                  title: 'Close to the tray',
                  subtitle: settings.minimiseToTray
                      ? 'Closing the window keeps slate running'
                      : 'Closing the window quits slate',
                  trailing: SlateSwitch(
                    value: settings.minimiseToTray,
                    semanticLabel: 'Close to tray',
                    onChanged: settings.setMinimiseToTray,
                  ),
                ),
              ],
            ),
            const SizedBox(height: SlateSpacing.xxl),
            SlateButton(
              label: 'Reset trackpad settings',
              style: SlateButtonStyle.ghost,
              onPressed: () => update(
                TrackpadSettings.defaults.copyWith(revision: trackpad.revision),
              ),
            ),
          ],
        );
      },
    );
  }

  Future<String?> _askForName(BuildContext context, String current) {
    final controller = TextEditingController(text: current);
    final theme = SlateTheme.of(context);

    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: theme.colors.surfaceRaised,
        shape: const RoundedRectangleBorder(borderRadius: SlateRadius.allLg),
        title: Text('Rename this computer', style: theme.text.headline),
        content: SizedBox(
          width: 320,
          child: TextField(
            controller: controller,
            autofocus: true,
            style: theme.text.body,
          ),
        ),
        actions: [
          SlateButton(
            label: 'Cancel',
            style: SlateButtonStyle.ghost,
            onPressed: () => Navigator.of(context).pop(),
          ),
          SlateButton(
            label: 'Save',
            style: SlateButtonStyle.primary,
            onPressed: () => Navigator.of(context).pop(controller.text),
          ),
        ],
      ),
    );
  }

  /// Writing to the Run key can be blocked by group policy on a managed
  /// machine. Saying so is better than a switch that silently springs back.
  void _showStartupFailure(BuildContext context) {
    final theme = SlateTheme.of(context);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: theme.colors.surfaceRaised,
        behavior: SnackBarBehavior.floating,
        shape: const RoundedRectangleBorder(borderRadius: SlateRadius.allMd),
        content: Text(
          'Windows would not let slate change its startup setting. This is '
          'usually a policy on a managed computer.',
          style: theme.text.body,
        ),
      ),
    );
  }
}

/// What the multi-finger gestures do.
///
/// Editable here rather than on the phone because the actions are Windows
/// shortcuts — this machine is the one that knows what a virtual desktop is.
class _GestureSection extends StatelessWidget {
  const _GestureSection({required this.bindings, required this.onChanged});

  final GestureBindings bindings;
  final ValueChanged<GestureBindings> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    return SlateSection(
      title: 'Gestures',
      description:
          'Three and four finger swipes on the phone trigger these actions '
          'here.',
      children: [
        for (final trigger in GestureBindings.configurableTriggers)
          SlateRow(
            title: trigger.label,
            trailing: _ActionPicker(
              value: bindings.actionForTrigger(trigger),
              onChanged: (action) =>
                  onChanged(bindings.withBinding(trigger, action)),
              theme: theme,
            ),
          ),
      ],
    );
  }
}

class _ActionPicker extends StatelessWidget {
  const _ActionPicker({
    required this.value,
    required this.onChanged,
    required this.theme,
  });

  final GestureAction value;
  final ValueChanged<GestureAction> onChanged;
  final SlateThemeData theme;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: SlateSpacing.md),
      decoration: BoxDecoration(
        color: theme.colors.surfaceSunken,
        borderRadius: SlateRadius.allSm,
        border: Border.all(color: theme.colors.hairline),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<GestureAction>(
          value: value,
          isDense: true,
          borderRadius: SlateRadius.allSm,
          dropdownColor: theme.colors.surfaceRaised,
          icon: Icon(
            Icons.expand_more_rounded,
            size: 17,
            color: theme.colors.textTertiary,
          ),
          style: theme.text.caption.copyWith(color: theme.colors.textPrimary),
          items: [
            for (final action in GestureAction.values)
              DropdownMenuItem(value: action, child: Text(action.label)),
          ],
          onChanged: (action) {
            if (action != null) onChanged(action);
          },
        ),
      ),
    );
  }
}
