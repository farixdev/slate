/// Fixed-point helpers for the binary hot path.
///
/// Pointer deltas travel as Q4 fixed point (4 fractional bits) packed into an
/// `int16`. That buys 1/16th of a pixel of precision across a +/-2047px range
/// in two bytes, which is far finer than a finger can resolve and far wider
/// than any single frame's travel. Keeping sub-pixel precision on the wire is
/// what stops slow, deliberate cursor movement from quantising into visible
/// steps.
library;

import 'dart:math' as math;

/// Number of fractional bits in the Q4 representation.
const int kFixedPointBits = 4;

/// Scale factor implied by [kFixedPointBits]. Kept as a literal because
/// `1 << kFixedPointBits` is an `int` and cannot be a `const double`.
const double kFixedPointScale = 16.0;

const int _kInt16Min = -32768;
const int _kInt16Max = 32767;

/// Largest magnitude representable, in whole units.
const double kFixedPointMaxValue = _kInt16Max / kFixedPointScale;

/// Converts a floating point value to Q4, saturating rather than wrapping.
///
/// Saturation matters: a wrapped value would send the cursor flying to the
/// opposite corner of the screen, whereas a saturated one merely caps an
/// implausibly fast flick.
int toFixed16(double value) {
  if (value.isNaN) return 0;
  final scaled = (value * kFixedPointScale).round();
  return scaled.clamp(_kInt16Min, _kInt16Max);
}

/// Converts a Q4 value back to floating point.
double fromFixed16(int fixed) => fixed / kFixedPointScale;

/// The residual left over after [toFixed16] quantised [value].
///
/// Callers carry this forward into the next frame so that motion slower than
/// one quantum still accumulates into real movement instead of being dropped.
double fixedPointResidual(double value) {
  if (value.isNaN) return 0;
  final quantised = fromFixed16(toFixed16(value));
  return value - quantised;
}

/// Clamps [value] into the representable range without quantising it.
double clampToFixedRange(double value) =>
    value.isNaN ? 0 : value.clamp(-kFixedPointMaxValue, kFixedPointMaxValue);

/// Splits [value] into a whole part and the fraction that could not be
/// expressed, given an accumulated [carry] from previous calls.
///
/// Used on the Windows side, where `SendInput` only accepts whole pixels.
({int whole, double carry}) accumulateWhole(double value, double carry) {
  final total = value + carry;
  if (!total.isFinite) return (whole: 0, carry: 0);
  final whole = total.truncate();
  return (whole: whole, carry: total - whole);
}

/// Vector length without the intermediate `Point` allocation.
double magnitude(double x, double y) => math.sqrt(x * x + y * y);
