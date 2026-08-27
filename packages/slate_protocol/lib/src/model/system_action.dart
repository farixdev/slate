/// Something the phone can ask the computer to do, named by intent.
///
/// This is the vocabulary shared by two quite different ways of asking. A
/// multi-finger gesture is resolved to one of these on the computer, where the
/// user's binding lives; a button on the phone sends one directly. Having both
/// speak the same words is what stops "back" meaning one thing when you swipe
/// and another when you tap.
///
/// Actions are named for what the user wants, not for the keystroke that
/// happens to produce it. `back` is "go back", not "Alt+Left" — so the day a
/// shortcut has to change, every binding a user has saved keeps working.
///
/// Numbers are the wire encoding and must never be reused or renumbered. A
/// computer running an older build decodes an unfamiliar value to `null` and
/// ignores that frame, which is why a newer phone can talk to it at all.
enum SystemAction {
  none(0, 'none', 'Do nothing'),

  // Navigation
  back(1, 'back', 'Back'),
  forward(2, 'forward', 'Forward'),

  /*
    Playback. `seek` moves within the thing that is playing; `previousTrack` and
    `nextTrack` move between things. Conflating them is the usual mistake — the
    media keys everyone reaches for skip the whole track, which on YouTube means
    loading a different video.

    Note what the seek labels do NOT say. There is no seek input in Windows, so
    the desktop sends an arrow key, and how far that goes is the player's
    business: ten seconds in Netflix, Twitch, Plex and Jellyfin, five in
    YouTube, three in VLC. A label promising ten seconds would be wrong on the
    two most likely targets, so nothing here promises a number.
  */
  seekBackward(3, 'seekBackward', 'Seek back'),
  seekForward(4, 'seekForward', 'Seek forward'),
  playPause(5, 'playPause', 'Play / pause'),
  previousTrack(6, 'previousTrack', 'Previous track'),
  nextTrack(7, 'nextTrack', 'Next track'),

  // Sound
  volumeUp(8, 'volumeUp', 'Volume up'),
  volumeDown(9, 'volumeDown', 'Volume down'),
  mute(10, 'mute', 'Mute'),

  // Display. Not a keystroke on Windows — see the desktop's brightness
  // controller — and not available on every machine.
  brightnessUp(11, 'brightnessUp', 'Brightness up'),
  brightnessDown(12, 'brightnessDown', 'Brightness down'),

  // Windows and the desktop
  lockScreen(13, 'lockScreen', 'Lock the PC'),
  screenshot(14, 'screenshot', 'Screenshot'),
  taskView(15, 'taskView', 'Task view'),
  switchApp(16, 'switchApp', 'Switch app'),
  showDesktop(17, 'showDesktop', 'Show desktop'),
  previousDesktop(18, 'previousDesktop', 'Previous desktop'),
  nextDesktop(19, 'nextDesktop', 'Next desktop'),

  // Editing
  copy(20, 'copy', 'Copy'),
  paste(21, 'paste', 'Paste');

  const SystemAction(this.value, this.wireName, this.label);

  /// Binary encoding. Stable forever.
  final int value;

  /// Stable string used in saved settings, where a number would be unreadable.
  final String wireName;

  /// What a person sees next to the control.
  final String label;

  static SystemAction? fromValue(int value) {
    for (final action in SystemAction.values) {
      if (action.value == value) return action;
    }
    return null;
  }

  /// Falls back to [none] rather than throwing: a settings file written by a
  /// newer build should leave the app usable, not refuse to load.
  static SystemAction fromWire(String? value) {
    for (final action in SystemAction.values) {
      if (action.wireName == value) return action;
    }
    return SystemAction.none;
  }
}
