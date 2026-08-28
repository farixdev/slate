import 'package:flutter/material.dart';
import 'package:slate_protocol/slate_protocol.dart';
import 'package:slate_ui/slate_ui.dart';

/// One button in the strip.
class _Control {
  const _Control(this.action, this.icon, {this.label});

  final SystemAction action;
  final IconData icon;

  /// Overrides [SystemAction.label] where a shorter word reads better under a
  /// small icon.
  final String? label;

  String get title => label ?? action.label;
}

/// A row of related controls, drawn together and separated from its neighbours
/// by a hairline.
class _Group {
  const _Group(this.name, this.controls);

  final String name;
  final List<_Control> controls;
}

/*
  The controls, grouped the way someone reaches for them.

  Grouping is not decoration here: the strip scrolls, so the rules are the only
  thing telling you that Back and Forward belong together and are not simply the
  two buttons nearest the volume ones. It also gives the screen reader something
  honest to announce.
*/
const List<_Group> _groups = [
  _Group('Navigation', [
    _Control(SystemAction.back, Icons.chevron_left_rounded, label: 'Back'),
    _Control(SystemAction.forward, Icons.chevron_right_rounded, label: 'Forward'),
  ]),
  _Group('Playback', [
    _Control(SystemAction.seekBackward, Icons.fast_rewind_rounded),
    _Control(SystemAction.playPause, Icons.play_arrow_rounded, label: 'Play or pause'),
    _Control(SystemAction.seekForward, Icons.fast_forward_rounded),
  ]),
  _Group('Sound', [
    _Control(SystemAction.volumeDown, Icons.volume_down_rounded),
    _Control(SystemAction.mute, Icons.volume_off_rounded),
    _Control(SystemAction.volumeUp, Icons.volume_up_rounded),
  ]),
  _Group('Display', [
    _Control(SystemAction.brightnessDown, Icons.brightness_low_rounded),
    _Control(SystemAction.brightnessUp, Icons.brightness_high_rounded),
  ]),
  _Group('Windows', [
    _Control(SystemAction.taskView, Icons.grid_view_rounded, label: 'Task view'),
    _Control(SystemAction.screenshot, Icons.crop_free_rounded),
    _Control(SystemAction.lockScreen, Icons.lock_outline_rounded, label: 'Lock the PC'),
  ]),
];

/// The row of system controls under the trackpad.
///
/// Everything here is also reachable as a gesture, and that is the point rather
/// than a redundancy. A gesture is faster once you know it and invisible until
/// then, and a three-finger swipe is not available to someone who cannot make
/// one. Buttons are the discoverable path and the accessible path at once —
/// which is what WCAG's rule about not requiring multi-point gestures actually
/// asks for.
class ControlStrip extends StatelessWidget {
  const ControlStrip({
    required this.enabled,
    required this.onAction,
    this.compact = false,
    this.brightnessAvailable = true,
    super.key,
  });

  final bool enabled;
  final void Function(SystemAction action) onAction;

  /// Landscape. Tighter, because the pad matters more than the strip does.
  final bool compact;

  /// Whether the computer reported that it can change its brightness.
  ///
  /// Most desktops cannot — there is no keyboard path and the WMI interface is
  /// a laptop panel thing. Showing the buttons anyway and having them do
  /// nothing is worse than not offering them.
  final bool brightnessAvailable;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);
    final size = compact ? 40.0 : 46.0;

    final groups = _groups
        .map(
          (group) => _Group(
            group.name,
            group.controls
                .where(
                  (c) =>
                      brightnessAvailable ||
                      (c.action != SystemAction.brightnessUp &&
                          c.action != SystemAction.brightnessDown),
                )
                .toList(growable: false),
          ),
        )
        .where((group) => group.controls.isNotEmpty)
        .toList(growable: false);

    return Semantics(
      container: true,
      label: 'Computer controls',
      child: SizedBox(
        height: size + (compact ? 6 : 10),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          // Scrolling rather than wrapping or shrinking. A strip that shrinks
          // its buttons to fit ends up below the size anyone can reliably hit,
          // and one that wraps steals a second row from the pad in landscape.
          padding: EdgeInsets.symmetric(horizontal: compact ? 2 : 4),
          physics: const BouncingScrollPhysics(),
          itemCount: groups.length,
          separatorBuilder: (context, _) => Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: SlateSpacing.sm,
              vertical: SlateSpacing.xs,
            ),
            child: VerticalDivider(
              width: 1,
              thickness: 1,
              color: theme.colors.hairline,
            ),
          ),
          itemBuilder: (context, index) {
            final group = groups[index];
            return Semantics(
              container: true,
              label: group.name,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final control in group.controls)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 1),
                      child: SlateIconButton(
                        icon: control.icon,
                        size: size,
                        // Doubles as the screen reader's label, which is why it
                        // is a sentence a person would say rather than an
                        // abbreviation.
                        tooltip: control.title,
                        onPressed: enabled
                            ? () => onAction(control.action)
                            : null,
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
