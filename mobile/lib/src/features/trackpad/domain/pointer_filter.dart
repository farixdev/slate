import 'dart:math' as math;
import 'dart:ui';

/// A One Euro filter, applied to the finger position before deltas are taken.
///
/// The problem it solves is the one every touch trackpad has: a finger resting
/// on glass reports a position that wanders by a pixel or two, and the
/// capacitive centroid jitters as the contact patch changes shape. Send those
/// deltas straight through and the cursor visibly shivers when the user is
/// trying to hold still on a small target.
///
/// A fixed low-pass filter would remove the shiver but add lag to every fast
/// movement, which is worse — lag is the one thing a trackpad cannot have. The
/// One Euro filter fixes that by making its cutoff frequency a function of
/// speed: nearly still means heavy smoothing, moving fast means almost none. So
/// the cursor is rock steady when parked and completely unfiltered when flicked.
///
/// Casiez, Roussel and Vogel, CHI 2012.
class OneEuroFilter {
  OneEuroFilter({
    this.minCutoff = defaultMinCutoff,
    this.beta = defaultBeta,
    this.derivativeCutoff = defaultDerivativeCutoff,
  });

  /// Cutoff in hertz when the finger is stationary.
  ///
  /// Lower means steadier at rest. Tuned by hand against a finger held still on
  /// a phone screen: below about 1Hz the cursor starts to feel like it is
  /// wading, above 3Hz the jitter comes back.
  static const double defaultMinCutoff = 1.6;

  /// How aggressively the cutoff opens up with speed.
  ///
  /// This is the lag-versus-jitter dial. Too low and fast movement drags behind
  /// the finger; too high and the filter stops doing anything useful.
  static const double defaultBeta = 0.035;

  /// Cutoff for the speed estimate itself, so a noisy velocity does not make
  /// the main cutoff flap around.
  static const double defaultDerivativeCutoff = 1.0;

  final double minCutoff;
  final double beta;
  final double derivativeCutoff;

  final _LowPass _x = _LowPass();
  final _LowPass _y = _LowPass();
  final _LowPass _dx = _LowPass();
  final _LowPass _dy = _LowPass();

  bool _hasPrevious = false;
  Offset _previous = Offset.zero;

  /// Feeds a raw position sample and returns the filtered position.
  ///
  /// [deltaSeconds] is the time since the previous sample. A non-positive or
  /// absurd value — which happens on the first event, and after the app is
  /// resumed — falls back to a nominal frame so the filter cannot divide by
  /// zero or take a wild step.
  Offset filter(Offset position, double deltaSeconds) {
    if (!_hasPrevious) {
      _hasPrevious = true;
      _previous = position;
      _x.reset(position.dx);
      _y.reset(position.dy);
      return position;
    }

    final dt = (deltaSeconds.isFinite && deltaSeconds > 0.0005)
        ? math.min(deltaSeconds, 0.1)
        : 1 / 60;
    final rate = 1 / dt;

    final rawVelocityX = (position.dx - _previous.dx) * rate;
    final rawVelocityY = (position.dy - _previous.dy) * rate;
    _previous = position;

    final derivativeAlpha = _alpha(derivativeCutoff, dt);
    final velocityX = _dx.apply(rawVelocityX, derivativeAlpha);
    final velocityY = _dy.apply(rawVelocityY, derivativeAlpha);

    // One shared cutoff driven by overall speed, rather than a separate one per
    // axis. Filtering the axes independently makes a fast diagonal flick smooth
    // on one axis and sharp on the other, which shows up as the cursor bending.
    final speed = math.sqrt(velocityX * velocityX + velocityY * velocityY);
    final cutoff = minCutoff + beta * speed;
    final alpha = _alpha(cutoff, dt);

    return Offset(_x.apply(position.dx, alpha), _y.apply(position.dy, alpha));
  }

  /// Clears all history. Call when a finger lifts, so the next touch starts
  /// clean instead of interpolating from wherever the last one ended.
  void reset() {
    _hasPrevious = false;
    _previous = Offset.zero;
    _x.reset(0);
    _y.reset(0);
    _dx.reset(0);
    _dy.reset(0);
  }

  static double _alpha(double cutoff, double dt) {
    final tau = 1 / (2 * math.pi * cutoff);
    return 1 / (1 + tau / dt);
  }
}

class _LowPass {
  double _value = 0;
  bool _initialised = false;

  double apply(double sample, double alpha) {
    if (!_initialised) {
      _initialised = true;
      _value = sample;
      return sample;
    }
    _value = alpha * sample + (1 - alpha) * _value;
    return _value;
  }

  void reset(double value) {
    _value = value;
    _initialised = false;
  }
}
