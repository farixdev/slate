import 'package:flutter/services.dart';

import '../features/trackpad/domain/gesture_engine.dart';

/// Turns the engine's cues into something the user can feel or hear.
///
/// The haptic mapping is deliberately understated. Vibration on a trackpad is a
/// confirmation, not a reward: a tap gets the lightest impulse the platform
/// offers, and only the events a user might otherwise miss — a right click, a
/// drag latching, a gesture committing — get anything stronger.
///
/// Cursor movement and scrolling produce nothing at all. Continuous feedback
/// during a gesture would be both irritating and a genuine drain, since the
/// motor would run for as long as the finger does.
///
/// Sound is off by default and stays off unless the user asks for it. A
/// trackpad that clicks audibly is a trackpad nobody uses in a meeting.
class FeedbackService {
  FeedbackService({required this.hapticsEnabled, this.soundEnabled = false});

  /// Mirrors the user's haptics setting; flipped as soon as they change it.
  bool hapticsEnabled;

  /// Mirrors the user's sound setting.
  bool soundEnabled;

  /// Plays the feedback for a cue.
  ///
  /// Fire and forget: the platform calls are asynchronous, and awaiting one
  /// inside a gesture callback would put a channel round trip on the path that
  /// has to stay under a frame.
  void play(HapticCue cue) {
    if (hapticsEnabled) {
      switch (cue) {
        case HapticCue.light:
          HapticFeedback.lightImpact();
        case HapticCue.medium:
          HapticFeedback.mediumImpact();
        case HapticCue.heavy:
          HapticFeedback.heavyImpact();
        case HapticCue.selection:
          HapticFeedback.selectionClick();
      }
    }

    // Only discrete actions make a sound. A cue that can repeat rapidly would
    // turn into a rattle.
    if (soundEnabled && cue != HapticCue.selection) {
      SystemSound.play(SystemSoundType.click);
    }
  }

  /// A short confirmation for something that succeeded outside a gesture: a
  /// computer connecting, a pairing completing.
  void success() {
    if (hapticsEnabled) HapticFeedback.mediumImpact();
    if (soundEnabled) SystemSound.play(SystemSoundType.click);
  }

  /// Feedback for something that failed, such as a rejected pairing code.
  void failure() {
    if (hapticsEnabled) HapticFeedback.heavyImpact();
    if (soundEnabled) SystemSound.play(SystemSoundType.alert);
  }
}
