import 'dart:math' as math;
import 'dart:ui';

import 'package:slate_protocol/slate_protocol.dart';

import 'pointer_filter.dart';

/// Turns filtered finger movement into cursor movement.
///
/// This is the part that decides whether the trackpad feels like a real one.
/// The naive version — multiply the finger delta by a sensitivity number — is
/// the reason most phone-as-trackpad apps feel wrong: either the cursor is too
/// slow to cross the screen or too fast to land on a checkbox, and there is no
/// setting that fixes both.
///
/// What a real trackpad does, and what this does, is vary the gain with speed:
///
///  * Below [_precisionSpeed] the gain is exactly 1. Move the finger slowly and
///    the cursor tracks it one to one, which is what makes fine positioning
///    possible at all.
///  * Above it the gain ramps smoothly toward the profile's maximum, so a quick
///    flick crosses a 4K desktop without lifting and re-planting.
///  * The ramp is a smoothstep rather than a straight line, so there is no
///    detectable moment where the cursor "changes gear".
///
/// Everything runs on the phone. The desktop receives movement that is already
/// exactly what the user asked for, which keeps the Windows side dumb, fast,
/// and identical for every client.
class PointerDynamics {
  PointerDynamics({this.settings = TrackpadSettings.defaults});

  /// Finger speed, in logical pixels per second, below which the gain is
  /// pinned to 1. This is the precision zone.
  static const double _precisionSpeed = 55;

  /// Speed at which the gain reaches the profile maximum.
  static const double _fullGainSpeed = 1500;

  /// Movement smaller than this, after processing, is held back rather than
  /// sent. It exists so a resting finger produces no packets at all.
  static const double _deadZone = 0.02;

  /// Live settings. Reassigned when the user changes them mid-gesture.
  TrackpadSettings settings;

  final OneEuroFilter _filter = OneEuroFilter();

  Offset? _lastFiltered;
  int _lastTimestampMicros = 0;

  /// Sub-pixel remainder held back by the dead zone, added to the next sample.
  Offset _residue = Offset.zero;

  double _lastSpeed = 0;

  /// Finger speed of the most recent sample, in logical pixels per second.
  /// Surfaced so the trackpad surface can respond to how fast the user moves.
  double get lastSpeed => _lastSpeed;

  /// Largest multiplier each profile will apply at full speed.
  ///
  /// `off` is exactly 1 rather than nearly 1: a user who turns acceleration off
  /// wants a plain multiplier, and anything else would be a lie.
  static double maxGainFor(AccelerationProfile profile) => switch (profile) {
    AccelerationProfile.off => 1.0,
    AccelerationProfile.low => 1.7,
    AccelerationProfile.medium => 2.6,
    AccelerationProfile.high => 3.8,
  };

  /// Starts a new stroke at [position].
  ///
  /// Called on finger-down. Resets the filter so the first movement of a touch
  /// is not blended with wherever the previous touch ended, which would show up
  /// as the cursor lurching when the user re-plants their finger.
  void begin(Offset position, int timestampMicros) {
    _filter.reset();
    _lastFiltered = _filter.filter(position, 0);
    _lastTimestampMicros = timestampMicros;
    _residue = Offset.zero;
    _lastSpeed = 0;
  }

  /// Feeds a movement sample and returns the cursor delta to send, or `null`
  /// when the movement was too small to be worth a packet.
  Offset? update(Offset position, int timestampMicros) {
    final previous = _lastFiltered;
    if (previous == null) {
      begin(position, timestampMicros);
      return null;
    }

    final dt = (timestampMicros - _lastTimestampMicros) / 1e6;
    _lastTimestampMicros = timestampMicros;

    final filtered = _filter.filter(position, dt);
    final rawDelta = filtered - previous;
    _lastFiltered = filtered;

    final safeDt = (dt.isFinite && dt > 0.0005) ? math.min(dt, 0.1) : 1 / 60;
    final distance = rawDelta.distance;
    _lastSpeed = distance / safeDt;

    final gain = _gainForSpeed(_lastSpeed) * settings.cursorSensitivity;
    final scaled = Offset(rawDelta.dx * gain, rawDelta.dy * gain) + _residue;

    if (scaled.dx.abs() < _deadZone && scaled.dy.abs() < _deadZone) {
      // Hold it rather than dropping it: a stream of tiny movements has to add
      // up to real travel, or moving the cursor slowly would be impossible.
      _residue = scaled;
      return null;
    }

    _residue = Offset.zero;
    return scaled;
  }

  /// Ends the stroke and clears carried state.
  void end() {
    _lastFiltered = null;
    _residue = Offset.zero;
    _lastSpeed = 0;
    _filter.reset();
  }

  /// The speed-dependent multiplier.
  double _gainForSpeed(double speed) {
    final maxGain = maxGainFor(settings.acceleration);
    if (maxGain <= 1.0) return 1;
    if (speed <= _precisionSpeed) return 1;

    final t = ((speed - _precisionSpeed) / (_fullGainSpeed - _precisionSpeed))
        .clamp(0.0, 1.0);
    return 1 + (maxGain - 1) * _smoothStep(t);
  }

  /// Hermite smoothstep. Zero slope at both ends, so the gain eases in and out
  /// instead of switching on at a threshold the user can feel.
  static double _smoothStep(double t) => t * t * (3 - 2 * t);
}
