import 'dart:math' as math;
import 'dart:ui';

import 'package:slate_protocol/slate_protocol.dart';

/// Turns two-finger movement into scroll, including the flick that coasts.
///
/// Momentum is the detail that separates a scroll that feels like a trackpad
/// from one that feels like a scrollbar. When the fingers lift with speed, the
/// content keeps going and decays — so a long page is one flick rather than
/// eight drags.
///
/// The decay is applied per frame with a fixed friction, and normalised by the
/// actual frame time so a 120Hz phone and a 60Hz phone coast for the same
/// duration rather than the fast one stopping twice as quickly.
class ScrollDynamics {
  ScrollDynamics({this.settings = TrackpadSettings.defaults});

  /// Fraction of velocity retained per 60Hz frame while coasting.
  ///
  /// 0.94 gives roughly a second of glide from a hard flick: long enough to
  /// feel like real momentum, short enough that it never feels out of control.
  static const double _friction = 0.94;

  /// Below this speed, in pixels per second, coasting stops.
  static const double _restingSpeed = 24;

  /// Velocity is capped so an accidental fling cannot send a document flying.
  static const double _maxLaunchSpeed = 4200;

  /// Finger speed below which scrolling stays exactly one to one.
  static const double _precisionSpeed = 90;

  /// Speed at which the acceleration profile reaches its maximum gain.
  static const double _fullGainSpeed = 2200;

  /// Two-finger travel needed before scrolling begins, in logical pixels.
  ///
  /// Larger than the cursor slop because two fingers landing together are never
  /// perfectly simultaneous, and the tiny relative shift as the second one
  /// settles should not register as a scroll.
  static const double slop = 10;

  /// Live settings. Reassigned when the user changes them mid-gesture.
  TrackpadSettings settings;

  Offset _velocity = Offset.zero;
  bool _coasting = false;

  /// Sub-pixel remainder, so slow scrolling still accumulates into movement.
  Offset _residue = Offset.zero;

  bool get isCoasting => _coasting;

  Offset get velocity => _velocity;

  /// Begins a scroll gesture.
  void begin() {
    _coasting = false;
    _velocity = Offset.zero;
    _residue = Offset.zero;
  }

  /// Converts a two-finger movement sample into a scroll delta.
  ///
  /// [delta] is the centroid movement in logical pixels, with positive `dy`
  /// meaning the fingers moved down the screen. The returned value is already
  /// in the wire convention, natural scrolling applied.
  Offset? update(Offset delta, double deltaSeconds) {
    final dt = (deltaSeconds.isFinite && deltaSeconds > 0.0005)
        ? math.min(deltaSeconds, 0.1)
        : 1 / 60;

    final scaled = _applySettings(delta, dt) + _residue;

    if (scaled.dx.abs() < 0.05 && scaled.dy.abs() < 0.05) {
      _residue = scaled;
      return null;
    }
    _residue = Offset.zero;

    // Track velocity with a heavy weighting toward recent samples, so the flick
    // that launches momentum reflects the last instant of the gesture rather
    // than its average.
    final instant = Offset(scaled.dx / dt, scaled.dy / dt);
    _velocity = _velocity == Offset.zero
        ? instant
        : Offset(
            _velocity.dx * 0.35 + instant.dx * 0.65,
            _velocity.dy * 0.35 + instant.dy * 0.65,
          );

    return scaled;
  }

  /// Called when the fingers lift.
  ///
  /// Returns whether momentum should run. It will not when momentum is turned
  /// off, or when the gesture ended slowly — releasing a slow, deliberate
  /// scroll should stop exactly where the fingers stopped.
  bool release() {
    if (!settings.scrollMomentum) {
      _velocity = Offset.zero;
      return false;
    }

    final speed = _velocity.distance;
    if (speed < _restingSpeed * 4) {
      _velocity = Offset.zero;
      return false;
    }

    if (speed > _maxLaunchSpeed) {
      _velocity = _velocity * (_maxLaunchSpeed / speed);
    }

    _coasting = true;
    return true;
  }

  /// Advances coasting by [deltaSeconds] and returns the delta to send, or
  /// `null` once it has come to rest.
  Offset? tickMomentum(double deltaSeconds) {
    if (!_coasting) return null;

    final dt = (deltaSeconds.isFinite && deltaSeconds > 0)
        ? math.min(deltaSeconds, 0.05)
        : 1 / 60;

    // Normalise friction to the real frame time so the glide lasts the same
    // wall-clock duration at 60Hz and at 120Hz.
    final decay = math.pow(_friction, dt * 60).toDouble();
    _velocity = _velocity * decay;

    if (_velocity.distance < _restingSpeed) {
      stop();
      return null;
    }

    final step = Offset(_velocity.dx * dt, _velocity.dy * dt) + _residue;
    if (step.dx.abs() < 0.05 && step.dy.abs() < 0.05) {
      _residue = step;
      return null;
    }
    _residue = Offset.zero;
    return step;
  }

  /// Halts coasting immediately. Called when a finger touches down again,
  /// which is how a user catches a scrolling page.
  void stop() {
    _coasting = false;
    _velocity = Offset.zero;
    _residue = Offset.zero;
  }

  /// Applies sensitivity, acceleration, and the natural scrolling direction.
  ///
  /// Sign convention: the wire expects positive `dy` to mean a wheel-forward
  /// notch. With natural scrolling on, dragging fingers down should pull the
  /// content down, which is a wheel-forward notch, so `dy` passes through. With
  /// it off, the axis inverts.
  Offset _applySettings(Offset delta, double dt) {
    final gain = settings.scrollSensitivity * _accelerationFor(delta, dt);
    final direction = settings.naturalScrolling ? 1.0 : -1.0;
    return Offset(delta.dx * gain * direction, delta.dy * gain * direction);
  }

  /// Speed-dependent gain, on the same principle as the pointer curve.
  ///
  /// A slow, deliberate two-finger drag stays one to one, so a line of text can
  /// be nudged into view; a fast swipe covers a long document without repeating
  /// the gesture eight times.
  ///
  /// The ceiling is deliberately lower than the pointer's. Scrolling has no
  /// equivalent of a small target to land on, but overshooting a page is still
  /// disorienting, so the curve stays gentler than the cursor's.
  double _accelerationFor(Offset delta, double dt) {
    final maxGain = switch (settings.acceleration) {
      AccelerationProfile.off => 1.0,
      AccelerationProfile.low => 1.3,
      AccelerationProfile.medium => 1.7,
      AccelerationProfile.high => 2.2,
    };
    if (maxGain <= 1.0) return 1;

    final speed = delta.distance / dt;
    if (speed <= _precisionSpeed) return 1;

    final t = ((speed - _precisionSpeed) / (_fullGainSpeed - _precisionSpeed))
        .clamp(0.0, 1.0);
    // Smoothstep, so there is no point where the scroll changes gear.
    return 1 + (maxGain - 1) * (t * t * (3 - 2 * t));
  }
}
