/// Defensive readers for JSON that arrived over the network.
///
/// Every one of these takes an `Object?` and returns a usable value. None of
/// them throw.
///
/// The reason is spelled out in the error handling requirements: an invalid
/// packet must never crash the app. A plain `as String?` cast looks harmless
/// but throws the moment a peer, a proxy, or a fuzzer puts a number where a
/// string was expected. Routing every field through these helpers turns that
/// entire class of failure into a fallback value.
library;

/// Returns [value] if it is a string, otherwise `null`.
String? readStringOrNull(Object? value) => value is String ? value : null;

/// Returns [value] if it is a string, otherwise [fallback].
String readString(Object? value, [String fallback = '']) =>
    value is String ? value : fallback;

/// Returns [value] if it is a bool, otherwise [fallback].
bool readBool(Object? value, [bool fallback = false]) =>
    value is bool ? value : fallback;

/// Returns [value] if it is an int, otherwise [fallback].
int readInt(Object? value, [int fallback = 0]) =>
    value is int ? value : fallback;

/// Returns [value] as an int within [min] and [max], otherwise [fallback].
int readIntInRange(
  Object? value, {
  required int min,
  required int max,
  required int fallback,
}) {
  if (value is int && value >= min && value <= max) return value;
  return fallback;
}

/// Returns [value] as a finite double, otherwise [fallback].
///
/// Rejects infinities and NaN as well as wrong types: an infinite sensitivity
/// would poison every later multiplication.
double readDouble(Object? value, [double fallback = 0]) =>
    value is num && value.isFinite ? value.toDouble() : fallback;

/// Returns [value] as a string-keyed map, otherwise an empty map.
Map<String, Object?> readMap(Object? value) =>
    value is Map ? value.cast<String, Object?>() : const <String, Object?>{};

/// Returns the string elements of [value], skipping anything else.
Set<String> readStringSet(Object? value) {
  if (value is! List) return const <String>{};
  return <String>{
    for (final entry in value)
      if (entry is String) entry,
  };
}
