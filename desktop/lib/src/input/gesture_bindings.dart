import 'package:slate_protocol/slate_protocol.dart';
import 'package:win32/win32.dart';

/// A system action a multi-finger gesture can be bound to.
///
/// Actions are named by intent rather than by keystroke so the binding a user
/// picks keeps working if the underlying shortcut ever has to change.
enum GestureAction {
  none('none', 'Do nothing'),
  taskView('taskView', 'Task view'),
  showDesktop('showDesktop', 'Show desktop'),
  previousDesktop('previousDesktop', 'Previous desktop'),
  nextDesktop('nextDesktop', 'Next desktop'),
  switchApp('switchApp', 'Switch app'),
  back('back', 'Back'),
  forward('forward', 'Forward'),
  volumeUp('volumeUp', 'Volume up'),
  volumeDown('volumeDown', 'Volume down'),
  mute('mute', 'Mute'),
  playPause('playPause', 'Play / pause'),
  copy('copy', 'Copy'),
  paste('paste', 'Paste');

  const GestureAction(this.wireName, this.label);

  final String wireName;
  final String label;

  static GestureAction fromWire(String? value) {
    for (final action in GestureAction.values) {
      if (action.wireName == value) return action;
    }
    return GestureAction.none;
  }
}

/// Identifies a gesture by its direction and how many fingers made it.
///
/// Finger count is part of the key so that a two-finger swipe and a
/// three-finger swipe in the same direction can mean different things.
class GestureTrigger {
  const GestureTrigger(this.kind, this.fingers);

  final GestureKind kind;
  final int fingers;

  String get wireName => '${kind.name}_$fingers';

  /// Label for the settings UI, e.g. `Three-finger swipe up`.
  String get label {
    final count = switch (fingers) {
      2 => 'Two-finger',
      3 => 'Three-finger',
      4 => 'Four-finger',
      _ => '$fingers-finger',
    };
    final direction = switch (kind) {
      GestureKind.swipeUp => 'swipe up',
      GestureKind.swipeDown => 'swipe down',
      GestureKind.swipeLeft => 'swipe left',
      GestureKind.swipeRight => 'swipe right',
      GestureKind.pinchIn => 'pinch in',
      GestureKind.pinchOut => 'pinch out',
      GestureKind.none => 'gesture',
    };
    return '$count $direction';
  }

  @override
  bool operator ==(Object other) =>
      other is GestureTrigger && other.kind == kind && other.fingers == fingers;

  @override
  int get hashCode => Object.hash(kind, fingers);

  @override
  String toString() => label;
}

/// The keystroke a [GestureAction] resolves to on Windows.
class KeyChord {
  const KeyChord(this.virtualKey, {this.modifiers = const []});

  final int virtualKey;
  final List<int> modifiers;
}

/// Maps gestures to actions, and actions to Windows keystrokes.
///
/// Kept as data rather than as a switch inside the injector so the whole set is
/// serialisable, user-editable, and extendable without touching input code.
///
/// Keyed by [GestureTrigger.wireName] rather than by the trigger object: Dart
/// forbids a `const` map whose key type overrides `==`, and a string key is
/// also exactly what gets persisted, so there is no translation step.
class GestureBindings {
  const GestureBindings(this._bindings);

  /// The set a fresh install starts with, chosen to match what a Windows
  /// precision touchpad already does, so the gestures feel familiar rather
  /// than invented.
  static const GestureBindings defaults = GestureBindings({
    'swipeUp_3': GestureAction.taskView,
    'swipeDown_3': GestureAction.showDesktop,
    'swipeLeft_3': GestureAction.previousDesktop,
    'swipeRight_3': GestureAction.nextDesktop,
    'swipeUp_4': GestureAction.volumeUp,
    'swipeDown_4': GestureAction.volumeDown,
    'swipeLeft_4': GestureAction.back,
    'swipeRight_4': GestureAction.forward,
  });

  final Map<String, GestureAction> _bindings;

  /// Every trigger the settings UI should offer, in display order.
  static const List<GestureTrigger> configurableTriggers = [
    GestureTrigger(GestureKind.swipeUp, 3),
    GestureTrigger(GestureKind.swipeDown, 3),
    GestureTrigger(GestureKind.swipeLeft, 3),
    GestureTrigger(GestureKind.swipeRight, 3),
    GestureTrigger(GestureKind.swipeUp, 4),
    GestureTrigger(GestureKind.swipeDown, 4),
    GestureTrigger(GestureKind.swipeLeft, 4),
    GestureTrigger(GestureKind.swipeRight, 4),
  ];

  GestureAction actionFor(GestureKind kind, int fingers) =>
      _bindings[GestureTrigger(kind, fingers).wireName] ?? GestureAction.none;

  GestureAction actionForTrigger(GestureTrigger trigger) =>
      _bindings[trigger.wireName] ?? GestureAction.none;

  GestureBindings withBinding(GestureTrigger trigger, GestureAction action) =>
      GestureBindings({..._bindings, trigger.wireName: action});

  Map<String, Object?> toJson() => {
    for (final entry in _bindings.entries) entry.key: entry.value.wireName,
  };

  static GestureBindings fromJson(Map<String, Object?> json) {
    final bindings = <String, GestureAction>{};
    for (final trigger in configurableTriggers) {
      final raw = json[trigger.wireName];
      bindings[trigger.wireName] = raw is String
          ? GestureAction.fromWire(raw)
          : defaults.actionForTrigger(trigger);
    }
    return GestureBindings(bindings);
  }

  /// The Windows keystroke for an action, or `null` when there is nothing to
  /// press.
  static KeyChord? chordFor(GestureAction action) => switch (action) {
    GestureAction.none => null,
    GestureAction.taskView => const KeyChord(VK_TAB, modifiers: [VK_LWIN]),
    GestureAction.showDesktop => const KeyChord(0x44, modifiers: [VK_LWIN]),
    GestureAction.previousDesktop => const KeyChord(
      VK_LEFT,
      modifiers: [VK_LWIN, VK_LCONTROL],
    ),
    GestureAction.nextDesktop => const KeyChord(
      VK_RIGHT,
      modifiers: [VK_LWIN, VK_LCONTROL],
    ),
    GestureAction.switchApp => const KeyChord(VK_TAB, modifiers: [VK_LMENU]),
    GestureAction.back => const KeyChord(VK_LEFT, modifiers: [VK_LMENU]),
    GestureAction.forward => const KeyChord(VK_RIGHT, modifiers: [VK_LMENU]),
    GestureAction.volumeUp => const KeyChord(VK_VOLUME_UP),
    GestureAction.volumeDown => const KeyChord(VK_VOLUME_DOWN),
    GestureAction.mute => const KeyChord(VK_VOLUME_MUTE),
    GestureAction.playPause => const KeyChord(VK_MEDIA_PLAY_PAUSE),
    GestureAction.copy => const KeyChord(0x43, modifiers: [VK_LCONTROL]),
    GestureAction.paste => const KeyChord(0x56, modifiers: [VK_LCONTROL]),
  };
}
