import 'package:meta/meta.dart';

import '../json_read.dart';

/// How aggressively pointer speed scales with finger speed.
///
/// Acceleration is what separates a trackpad from a laser pointer: a slow,
/// deliberate drag should be near 1:1 for precision, while a fast flick should
/// cross the whole desktop. The profile picks how steep that curve is.
enum AccelerationProfile {
  off('off', 0),
  low('low', 1),
  medium('medium', 2),
  high('high', 3);

  const AccelerationProfile(this.wireName, this.level);

  final String wireName;
  final int level;

  static AccelerationProfile fromWire(String? value) {
    for (final profile in AccelerationProfile.values) {
      if (profile.wireName == value) return profile;
    }
    return AccelerationProfile.medium;
  }
}

/// What a long press on the surface does.
enum LongPressAction {
  none('none'),
  rightClick('rightClick'),
  dragLock('dragLock'),
  middleClick('middleClick');

  const LongPressAction(this.wireName);

  final String wireName;

  static LongPressAction fromWire(String? value) {
    for (final action in LongPressAction.values) {
      if (action.wireName == value) return action;
    }
    return LongPressAction.rightClick;
  }
}

/// How the desktop pushes motion into Windows.
enum PointerInjectionMode {
  /// `SendInput` with relative motion. Travels the same path as a physical
  /// mouse, so it works everywhere including games and remote sessions, but
  /// inherits whatever pointer speed and "enhance pointer precision" settings
  /// the machine already has.
  compatible('compatible'),

  /// `SetCursorPos` against the current position. Bypasses the Windows
  /// pointer ballistics entirely, so the feel is identical on every machine
  /// and exactly matches the curve configured in this app.
  precision('precision');

  const PointerInjectionMode(this.wireName);

  final String wireName;

  static PointerInjectionMode fromWire(String? value) {
    for (final mode in PointerInjectionMode.values) {
      if (mode.wireName == value) return mode;
    }
    return PointerInjectionMode.compatible;
  }
}

/// Named sensitivity steps, plus an escape hatch for anything in between.
enum SensitivityPreset {
  low('low', 0.55),
  medium('medium', 1.0),
  high('high', 1.75),
  custom('custom', double.nan);

  const SensitivityPreset(this.wireName, this.value);

  final String wireName;
  final double value;

  /// Maps a raw multiplier back onto a preset, tolerating float drift.
  static SensitivityPreset forValue(double value) {
    for (final preset in SensitivityPreset.values) {
      if (preset == SensitivityPreset.custom) continue;
      if ((preset.value - value).abs() < 0.005) return preset;
    }
    return SensitivityPreset.custom;
  }
}

/// Lowest and highest multipliers the sliders allow.
const double kMinSensitivity = 0.2;
const double kMaxSensitivity = 3.0;

double _clampSensitivity(double value) {
  if (value.isNaN || !value.isFinite) return 1;
  return value.clamp(kMinSensitivity, kMaxSensitivity);
}

/// Settings that both ends of the link must agree on.
///
/// These are synced in both directions: the phone owns the touch feel and the
/// desktop dashboard exposes the same knobs, so whichever screen the user is
/// looking at is the one they can adjust. [revision] resolves the race — a
/// peer only adopts an incoming payload whose revision is strictly newer than
/// its own, which stops two edits from ping-ponging forever.
///
/// Purely local preferences (haptics, theme, accent) deliberately live outside
/// this class; there is no reason for a phone's vibration setting to travel to
/// a PC.
@immutable
class TrackpadSettings {
  const TrackpadSettings({
    this.cursorSensitivity = 1.0,
    this.scrollSensitivity = 1.0,
    this.acceleration = AccelerationProfile.medium,
    this.naturalScrolling = true,
    this.tapToClick = true,
    this.twoFingerTapRightClick = true,
    this.scrollMomentum = true,
    this.longPressAction = LongPressAction.rightClick,
    this.pointerMode = PointerInjectionMode.compatible,
    this.revision = 0,
  });

  static const TrackpadSettings defaults = TrackpadSettings();

  /// Multiplier applied to pointer travel, 0.2 to 3.0.
  final double cursorSensitivity;

  /// Multiplier applied to scroll travel, 0.2 to 3.0.
  final double scrollSensitivity;

  final AccelerationProfile acceleration;

  /// When true, content follows the fingers (the modern trackpad convention).
  final bool naturalScrolling;

  final bool tapToClick;
  final bool twoFingerTapRightClick;

  /// Whether a scroll flick coasts to a stop after the fingers lift.
  final bool scrollMomentum;

  final LongPressAction longPressAction;
  final PointerInjectionMode pointerMode;

  /// Monotonic counter used to settle simultaneous edits.
  final int revision;

  SensitivityPreset get cursorPreset =>
      SensitivityPreset.forValue(cursorSensitivity);

  SensitivityPreset get scrollPreset =>
      SensitivityPreset.forValue(scrollSensitivity);

  TrackpadSettings copyWith({
    double? cursorSensitivity,
    double? scrollSensitivity,
    AccelerationProfile? acceleration,
    bool? naturalScrolling,
    bool? tapToClick,
    bool? twoFingerTapRightClick,
    bool? scrollMomentum,
    LongPressAction? longPressAction,
    PointerInjectionMode? pointerMode,
    int? revision,
  }) {
    return TrackpadSettings(
      cursorSensitivity: _clampSensitivity(
        cursorSensitivity ?? this.cursorSensitivity,
      ),
      scrollSensitivity: _clampSensitivity(
        scrollSensitivity ?? this.scrollSensitivity,
      ),
      acceleration: acceleration ?? this.acceleration,
      naturalScrolling: naturalScrolling ?? this.naturalScrolling,
      tapToClick: tapToClick ?? this.tapToClick,
      twoFingerTapRightClick:
          twoFingerTapRightClick ?? this.twoFingerTapRightClick,
      scrollMomentum: scrollMomentum ?? this.scrollMomentum,
      longPressAction: longPressAction ?? this.longPressAction,
      pointerMode: pointerMode ?? this.pointerMode,
      revision: revision ?? this.revision,
    );
  }

  /// Returns a copy with the revision advanced, marking a local edit.
  TrackpadSettings bumped() => copyWith(revision: revision + 1);

  Map<String, Object?> toJson() => {
    'cursorSensitivity': cursorSensitivity,
    'scrollSensitivity': scrollSensitivity,
    'acceleration': acceleration.wireName,
    'naturalScrolling': naturalScrolling,
    'tapToClick': tapToClick,
    'twoFingerTapRightClick': twoFingerTapRightClick,
    'scrollMomentum': scrollMomentum,
    'longPressAction': longPressAction.wireName,
    'pointerMode': pointerMode.wireName,
    'revision': revision,
  };

  /// Reads settings from an untrusted map, falling back to the default for any
  /// field that is missing, of the wrong type, or out of range.
  static TrackpadSettings fromJson(Map<String, Object?> json) {
    return TrackpadSettings(
      cursorSensitivity: _clampSensitivity(
        readDouble(json['cursorSensitivity'], 1),
      ),
      scrollSensitivity: _clampSensitivity(
        readDouble(json['scrollSensitivity'], 1),
      ),
      acceleration: AccelerationProfile.fromWire(
        readStringOrNull(json['acceleration']),
      ),
      naturalScrolling: readBool(json['naturalScrolling'], true),
      tapToClick: readBool(json['tapToClick'], true),
      twoFingerTapRightClick: readBool(json['twoFingerTapRightClick'], true),
      scrollMomentum: readBool(json['scrollMomentum'], true),
      longPressAction: LongPressAction.fromWire(
        readStringOrNull(json['longPressAction']),
      ),
      pointerMode: PointerInjectionMode.fromWire(
        readStringOrNull(json['pointerMode']),
      ),
      revision: readIntInRange(
        json['revision'],
        min: 0,
        max: 0x7FFFFFFFFFFFFFF,
        fallback: 0,
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TrackpadSettings &&
      other.cursorSensitivity == cursorSensitivity &&
      other.scrollSensitivity == scrollSensitivity &&
      other.acceleration == acceleration &&
      other.naturalScrolling == naturalScrolling &&
      other.tapToClick == tapToClick &&
      other.twoFingerTapRightClick == twoFingerTapRightClick &&
      other.scrollMomentum == scrollMomentum &&
      other.longPressAction == longPressAction &&
      other.pointerMode == pointerMode &&
      other.revision == revision;

  @override
  int get hashCode => Object.hash(
    cursorSensitivity,
    scrollSensitivity,
    acceleration,
    naturalScrolling,
    tapToClick,
    twoFingerTapRightClick,
    scrollMomentum,
    longPressAction,
    pointerMode,
    revision,
  );

  @override
  String toString() =>
      'TrackpadSettings(cursor: ${cursorSensitivity.toStringAsFixed(2)}, '
      'scroll: ${scrollSensitivity.toStringAsFixed(2)}, '
      'accel: ${acceleration.wireName}, natural: $naturalScrolling, '
      'rev: $revision)';
}
