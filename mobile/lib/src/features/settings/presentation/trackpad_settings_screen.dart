import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:slate_protocol/slate_protocol.dart';
import 'package:slate_ui/slate_ui.dart';

import '../../../app/providers.dart';
import '../../connection/domain/connection_controller.dart';

/// How the trackpad feels.
///
/// Every change is applied instantly and pushed to the computer, so the user
/// can leave this screen open, slide a control, and feel the difference on the
/// pad rather than having to guess and go back and forth.
class TrackpadSettingsScreen extends ConsumerWidget {
  const TrackpadSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = SlateTheme.of(context);
    final preferences = ref.watch(preferencesProvider);
    final connection = ref.watch(connectionProvider);
    final settings = preferences.trackpad;

    Future<void> update(TrackpadSettings next) async {
      await preferences.updateTrackpad(next);
      // Push straight away so the desktop's own sliders stay in step.
      connection.pushSettings(preferences.trackpad);
    }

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
                  title: 'Trackpad',
                  subtitle: 'Changes apply immediately',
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
                      title: 'Cursor',
                      description:
                          'Acceleration makes a quick flick travel further '
                          'while a slow, deliberate movement stays precise.',
                      children: [
                        _SensitivityControl(
                          title: 'Cursor speed',
                          value: settings.cursorSensitivity,
                          onChanged: (value) => update(
                            settings.copyWith(cursorSensitivity: value),
                          ),
                        ),
                        SlateStackedRow(
                          title: 'Acceleration',
                          child: SlateSegmented<AccelerationProfile>(
                            options: AccelerationProfile.values,
                            selected: settings.acceleration,
                            labelOf: _accelerationLabel,
                            onChanged: (value) =>
                                update(settings.copyWith(acceleration: value)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: SlateSpacing.xxl),
                    SlateSection(
                      title: 'Scrolling',
                      children: [
                        _SensitivityControl(
                          title: 'Scroll speed',
                          value: settings.scrollSensitivity,
                          onChanged: (value) => update(
                            settings.copyWith(scrollSensitivity: value),
                          ),
                        ),
                        SlateRow(
                          title: 'Natural scrolling',
                          subtitle: 'Content follows your fingers',
                          trailing: SlateSwitch(
                            value: settings.naturalScrolling,
                            semanticLabel: 'Natural scrolling',
                            onChanged: (value) => update(
                              settings.copyWith(naturalScrolling: value),
                            ),
                          ),
                        ),
                        SlateRow(
                          title: 'Momentum',
                          subtitle: 'A flick keeps scrolling and slows down',
                          trailing: SlateSwitch(
                            value: settings.scrollMomentum,
                            semanticLabel: 'Scroll momentum',
                            onChanged: (value) => update(
                              settings.copyWith(scrollMomentum: value),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: SlateSpacing.xxl),
                    SlateSection(
                      title: 'Clicking',
                      children: [
                        SlateRow(
                          title: 'Tap to click',
                          subtitle: 'A tap anywhere is a left click',
                          trailing: SlateSwitch(
                            value: settings.tapToClick,
                            semanticLabel: 'Tap to click',
                            onChanged: (value) =>
                                update(settings.copyWith(tapToClick: value)),
                          ),
                        ),
                        SlateRow(
                          title: 'Two-finger tap',
                          subtitle: 'Right click with two fingers',
                          trailing: SlateSwitch(
                            value: settings.twoFingerTapRightClick,
                            semanticLabel: 'Two finger tap to right click',
                            onChanged: (value) => update(
                              settings.copyWith(twoFingerTapRightClick: value),
                            ),
                          ),
                        ),
                        SlateStackedRow(
                          title: 'Long press',
                          subtitle: 'Hold one finger still',
                          child: SlateSegmented<LongPressAction>(
                            options: LongPressAction.values,
                            selected: settings.longPressAction,
                            labelOf: _longPressLabel,
                            onChanged: (value) => update(
                              settings.copyWith(longPressAction: value),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: SlateSpacing.xxl),
                    SlateSection(
                      title: 'Pointer mode',
                      description:
                          settings.pointerMode == PointerInjectionMode.precision
                          ? 'Precision ignores your PC’s own pointer speed, so '
                                'the feel is identical on every computer.'
                          : 'Standard uses Windows pointer settings, which '
                                'works everywhere including games.',
                      children: [
                        SlateStackedRow(
                          title: 'Cursor control',
                          child: SlateSegmented<PointerInjectionMode>(
                            options: PointerInjectionMode.values,
                            selected: settings.pointerMode,
                            labelOf: (mode) =>
                                mode == PointerInjectionMode.compatible
                                ? 'Standard'
                                : 'Precision',
                            onChanged: (value) =>
                                update(settings.copyWith(pointerMode: value)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: SlateSpacing.xxl),
                    _GestureReference(connection: connection),
                    const SizedBox(height: SlateSpacing.xxl),
                    SlateButton(
                      label: 'Reset to defaults',
                      style: SlateButtonStyle.ghost,
                      expand: true,
                      onPressed: () => update(
                        TrackpadSettings.defaults.copyWith(
                          revision: settings.revision,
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

  static String _accelerationLabel(AccelerationProfile profile) =>
      switch (profile) {
        AccelerationProfile.off => 'Off',
        AccelerationProfile.low => 'Low',
        AccelerationProfile.medium => 'Medium',
        AccelerationProfile.high => 'High',
      };

  static String _longPressLabel(LongPressAction action) => switch (action) {
    LongPressAction.none => 'Nothing',
    LongPressAction.rightClick => 'Right click',
    LongPressAction.dragLock => 'Drag',
    LongPressAction.middleClick => 'Middle',
  };
}

/// A preset row plus a fine slider.
///
/// Both are offered because they answer different questions. Most people want
/// "a bit faster" and are done in one tap; the few who want exactly 1.35 can
/// have that too, and the presets light up when the slider happens to land on
/// one so the two controls never disagree.
class _SensitivityControl extends StatelessWidget {
  const _SensitivityControl({
    required this.title,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final preset = SensitivityPreset.forValue(value);

    return Column(
      children: [
        SlateStackedRow(
          title: title,
          valueLabel: '${value.toStringAsFixed(2)}×',
          child: SlateSlider(
            value: value,
            min: kMinSensitivity,
            max: kMaxSensitivity,
            onChanged: onChanged,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            SlateSpacing.xl,
            0,
            SlateSpacing.xl,
            SlateSpacing.lg,
          ),
          child: SlateSegmented<SensitivityPreset>(
            options: SensitivityPreset.values,
            selected: preset,
            labelOf: (option) => switch (option) {
              SensitivityPreset.low => 'Low',
              SensitivityPreset.medium => 'Medium',
              SensitivityPreset.high => 'High',
              SensitivityPreset.custom => 'Custom',
            },
            onChanged: (option) {
              // Custom is a readout, not a destination — there is no value to
              // jump to, so selecting it does nothing.
              if (option == SensitivityPreset.custom) return;
              onChanged(option.value);
            },
          ),
        ),
      ],
    );
  }
}

/// What the multi-finger gestures currently do.
///
/// Read-only here on purpose: the actions they map to are Windows shortcuts, so
/// the computer owns that mapping and its dashboard is where it is edited. A
/// phone-side editor would let a user configure gestures for a PC that is not
/// even connected.
class _GestureReference extends StatelessWidget {
  const _GestureReference({required this.connection});

  final ConnectionController connection;

  @override
  Widget build(BuildContext context) {
    return SlateSection(
      title: 'Gestures',
      description: connection.isConnected
          ? 'Change what these do in the slate companion on your computer.'
          : 'Connect a computer to change what these do.',
      children: const [
        SlateRow(title: 'One finger', subtitle: 'Move the cursor'),
        SlateRow(title: 'Tap', subtitle: 'Left click'),
        SlateRow(title: 'Double tap', subtitle: 'Double click'),
        SlateRow(title: 'Tap, then hold and move', subtitle: 'Drag'),
        SlateRow(title: 'Two fingers', subtitle: 'Scroll'),
        SlateRow(title: 'Two-finger tap', subtitle: 'Right click'),
        SlateRow(title: 'Three fingers', subtitle: 'Switch desktops and apps'),
        SlateRow(title: 'Four fingers', subtitle: 'Volume and navigation'),
      ],
    );
  }
}
