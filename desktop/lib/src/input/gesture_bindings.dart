import 'package:slate_protocol/slate_protocol.dart';
import 'package:win32/win32.dart';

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

/// The keystroke a [SystemAction] resolves to on Windows.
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
    'swipeUp_3': SystemAction.taskView,
    'swipeDown_3': SystemAction.showDesktop,
    'swipeLeft_3': SystemAction.previousDesktop,
    'swipeRight_3': SystemAction.nextDesktop,
    'swipeUp_4': SystemAction.volumeUp,
    'swipeDown_4': SystemAction.volumeDown,
    'swipeLeft_4': SystemAction.back,
    'swipeRight_4': SystemAction.forward,
  });

  final Map<String, SystemAction> _bindings;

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

  SystemAction actionFor(GestureKind kind, int fingers) =>
      _bindings[GestureTrigger(kind, fingers).wireName] ?? SystemAction.none;

  SystemAction actionForTrigger(GestureTrigger trigger) =>
      _bindings[trigger.wireName] ?? SystemAction.none;

  GestureBindings withBinding(GestureTrigger trigger, SystemAction action) =>
      GestureBindings({..._bindings, trigger.wireName: action});

  Map<String, Object?> toJson() => {
    for (final entry in _bindings.entries) entry.key: entry.value.wireName,
  };

  static GestureBindings fromJson(Map<String, Object?> json) {
    final bindings = <String, SystemAction>{};
    for (final trigger in configurableTriggers) {
      final raw = json[trigger.wireName];
      bindings[trigger.wireName] = raw is String
          ? SystemAction.fromWire(raw)
          : defaults.actionForTrigger(trigger);
    }
    return GestureBindings(bindings);
  }

  /// The Windows keystroke for an action, or `null` when there is no keystroke
  /// that does it.
  ///
  /// `null` is not "unsupported" — it means this action is not a key press at
  /// all. Locking the session and changing the panel brightness both have real
  /// APIs behind them and no virtual key whatsoever, so they are dispatched by
  /// the injector instead. See [needsSideEffect].
  static KeyChord? chordFor(SystemAction action) => switch (action) {
    SystemAction.none => null,

    // Navigation. Alt+Left and Alt+Right rather than VK_BROWSER_BACK, because
    // they also work in File Explorer and in apps that never thought about
    // browser keys.
    SystemAction.back => const KeyChord(VK_LEFT, modifiers: [VK_LMENU]),
    SystemAction.forward => const KeyChord(VK_RIGHT, modifiers: [VK_LMENU]),

    /*
      Seeking is a bare arrow key, and this is the one binding worth explaining.

      Windows has no "seek" input. The media keys next to Play/Pause are
      track-level — on YouTube they load a different video, which is about the
      worst thing a button labelled "back ten seconds" could do. Alt+arrow is
      browser navigation, so it would leave the page mid-video. Ctrl and Shift
      with arrows move the caret and select text.

      A bare arrow seeks in the right direction in every player worth naming,
      and its worst case is seeking a different *number of seconds* rather than
      doing something destructive. How far it goes is up to the player: ten
      seconds in Netflix, Twitch, Plex and Jellyfin, five in YouTube, three in
      VLC. That is why nothing in this app promises a number.
    */
    SystemAction.seekBackward => const KeyChord(VK_LEFT),
    SystemAction.seekForward => const KeyChord(VK_RIGHT),

    SystemAction.playPause => const KeyChord(VK_MEDIA_PLAY_PAUSE),
    SystemAction.previousTrack => const KeyChord(VK_MEDIA_PREV_TRACK),
    SystemAction.nextTrack => const KeyChord(VK_MEDIA_NEXT_TRACK),

    SystemAction.volumeUp => const KeyChord(VK_VOLUME_UP),
    SystemAction.volumeDown => const KeyChord(VK_VOLUME_DOWN),
    SystemAction.mute => const KeyChord(VK_VOLUME_MUTE),

    // No keystroke exists for either of these.
    SystemAction.brightnessUp => null,
    SystemAction.brightnessDown => null,
    SystemAction.lockScreen => null,

    // Win+Shift+S opens the snip overlay and leaves the shot on the clipboard.
    // Plain PrintScreen is less predictable: what it does now depends on a
    // Windows setting the user may have changed.
    SystemAction.screenshot => const KeyChord(0x53, modifiers: [VK_LWIN, VK_LSHIFT]),

    SystemAction.taskView => const KeyChord(VK_TAB, modifiers: [VK_LWIN]),
    SystemAction.switchApp => const KeyChord(VK_TAB, modifiers: [VK_LMENU]),
    SystemAction.showDesktop => const KeyChord(0x44, modifiers: [VK_LWIN]),
    SystemAction.previousDesktop => const KeyChord(
      VK_LEFT,
      modifiers: [VK_LWIN, VK_LCONTROL],
    ),
    SystemAction.nextDesktop => const KeyChord(
      VK_RIGHT,
      modifiers: [VK_LWIN, VK_LCONTROL],
    ),

    SystemAction.copy => const KeyChord(0x43, modifiers: [VK_LCONTROL]),
    SystemAction.paste => const KeyChord(0x56, modifiers: [VK_LCONTROL]),
  };

  /// Actions the injector has to carry out itself, because no key press does
  /// them.
  static bool needsSideEffect(SystemAction action) =>
      action == SystemAction.lockScreen ||
      action == SystemAction.brightnessUp ||
      action == SystemAction.brightnessDown;
}
