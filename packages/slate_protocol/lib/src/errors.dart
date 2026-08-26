/// Base class for every error this package raises.
///
/// Having a single root lets the session layer catch protocol problems
/// specifically, and treat anything else as a genuine bug worth logging.
sealed class SlateProtocolException implements Exception {
  const SlateProtocolException(this.message);

  final String message;

  @override
  String toString() => '$runtimeType: $message';
}

/// A frame could not be decoded: truncated, unknown opcode, or malformed JSON.
///
/// Always recoverable — the receiver drops the frame and carries on.
class SlateDecodeException extends SlateProtocolException {
  const SlateDecodeException(super.message);
}

/// A frame decoded cleanly but is not valid in the current session state,
/// for example input arriving before authentication completed.
class SlateStateException extends SlateProtocolException {
  const SlateStateException(super.message);
}

/// The peer speaks a protocol version this build cannot serve.
class SlateVersionException extends SlateProtocolException {
  const SlateVersionException(super.message, {required this.peerVersion});

  final int peerVersion;
}
