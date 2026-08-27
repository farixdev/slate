import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

import '../input/input_sink.dart';

/// Number of wheel units in one detent. Windows defines this as 120; sending
/// a fraction of it is how smooth (pixel) scrolling is expressed.
const int kWheelDelta = 120;

/// Tag stamped into `dwExtraInfo` on every event this app injects.
///
/// It lets us recognise our own synthetic input later — useful for a low level
/// hook that must not process what it just sent — and it shows up in input
/// tracing tools, which makes debugging far less mysterious.
const int kSlateInputSignature = 0x534C4154; // 'SLAT'

/// Thin, allocation-free wrapper over the Windows input APIs.
///
/// This is where the phone's gestures become real cursor movement. Nothing
/// here simulates a cursor inside the app: every call goes through `SendInput`
/// or `SetCursorPos`, so the system pointer itself moves and every application
/// on the machine sees ordinary mouse input.
///
/// The `INPUT` buffer is allocated once and reused. At 120 events per second a
/// per-call `calloc` would be pure garbage-collector pressure on the exact path
/// that must stay smooth.
class WinInput implements InputSink {
  WinInput() {
    _buffer = calloc<INPUT>(_maxBatch);
    _point = calloc<POINT>();
    _inputSize = sizeOf<INPUT>();
  }

  /// The largest batch we ever send.
  ///
  /// Eight, because the widest chord is a modifier pair plus a key — Win, Ctrl,
  /// Left, and their three releases is six — and a double click is four. The
  /// buffer is allocated once, so the headroom costs nothing.
  static const int _maxBatch = 8;

  late final Pointer<INPUT> _buffer;
  late final Pointer<POINT> _point;
  late final int _inputSize;

  bool _disposed = false;

  /// Moves the cursor by a whole number of pixels, the way a physical mouse
  /// would.
  ///
  /// The motion travels the normal mouse path, so it inherits the machine's
  /// pointer speed and "enhance pointer precision" settings and works in
  /// full-screen games and remote sessions. Use [setCursorPosition] when the
  /// feel must be identical regardless of system settings.
  @override
  InputResult moveRelative(int dx, int dy) {
    if (_disposed) return const InputResult.blocked(0);
    if (dx == 0 && dy == 0) return const InputResult.ok();

    _writeMouse(0, dx: dx, dy: dy, flags: MOUSEEVENTF_MOVE);
    return _send(1);
  }

  /// Reads the current cursor position in virtual-screen coordinates.
  ///
  /// Returns `null` if Windows refuses, which happens on a secure desktop.
  @override
  ({int x, int y})? cursorPosition() {
    if (_disposed) return null;
    if (GetCursorPos(_point) == 0) return null;
    return (x: _point.ref.x, y: _point.ref.y);
  }

  /// Places the cursor at an absolute virtual-screen position.
  ///
  /// Bypasses the Windows pointer ballistics entirely, which is what makes the
  /// precision mode feel identical on every machine.
  @override
  InputResult setCursorPosition(int x, int y) {
    if (_disposed) return const InputResult.blocked(0);
    if (SetCursorPos(x, y) == 0) {
      return InputResult.blocked(GetLastError());
    }
    return const InputResult.ok();
  }

  /// Presses a button and leaves it held. Pairs with [buttonUp] for dragging.
  @override
  InputResult buttonDown(int button) {
    if (_disposed) return const InputResult.blocked(0);
    _writeMouse(0, flags: _downFlagFor(button));
    return _send(1);
  }

  /// Releases a held button.
  @override
  InputResult buttonUp(int button) {
    if (_disposed) return const InputResult.blocked(0);
    _writeMouse(0, flags: _upFlagFor(button));
    return _send(1);
  }

  /// A complete press and release, delivered as one atomic batch.
  ///
  /// Batching matters: a down and an up sent as two separate calls can be
  /// interleaved with real mouse input, which occasionally produces a stuck
  /// button or a drag the user never asked for.
  @override
  InputResult click(int button) {
    if (_disposed) return const InputResult.blocked(0);
    _writeMouse(0, flags: _downFlagFor(button));
    _writeMouse(1, flags: _upFlagFor(button));
    return _send(2);
  }

  /// Two press-release pairs in one batch.
  ///
  /// Sent together so the interval between them is effectively zero and always
  /// falls inside whatever double-click time the user has configured.
  @override
  InputResult doubleClick(int button) {
    if (_disposed) return const InputResult.blocked(0);
    _writeMouse(0, flags: _downFlagFor(button));
    _writeMouse(1, flags: _upFlagFor(button));
    _writeMouse(2, flags: _downFlagFor(button));
    _writeMouse(3, flags: _upFlagFor(button));
    return _send(4);
  }

  /// Vertical wheel. [delta] is in wheel units; [kWheelDelta] is one detent.
  ///
  /// Positive scrolls away from the user, matching the Windows convention.
  @override
  InputResult wheel(int delta) {
    if (_disposed) return const InputResult.blocked(0);
    if (delta == 0) return const InputResult.ok();

    _writeMouse(0, flags: MOUSEEVENTF_WHEEL, mouseData: delta);
    return _send(1);
  }

  /// Horizontal wheel. Positive scrolls right.
  @override
  InputResult horizontalWheel(int delta) {
    if (_disposed) return const InputResult.blocked(0);
    if (delta == 0) return const InputResult.ok();

    _writeMouse(0, flags: MOUSEEVENTF_HWHEEL, mouseData: delta);
    return _send(1);
  }

  /// Presses or releases a virtual key.
  @override
  InputResult key(int virtualKey, {required bool down}) {
    if (_disposed) return const InputResult.blocked(0);
    _writeKey(0, virtualKey, down: down);
    return _send(1);
  }

  /// Presses [virtualKey] while [modifiers] are held, then releases
  /// everything in reverse order.
  ///
  /// Modifiers are released in reverse so the shortcut is never observed with
  /// a partially released chord, which some applications react to.
  @override
  InputResult keyChord(int virtualKey, {List<int> modifiers = const []}) {
    if (_disposed) return const InputResult.blocked(0);

    /*
      The whole chord goes out in a single SendInput call.

      Sending each key separately looks equivalent and is not. Windows treats
      one call as one atomic block of input, and between two calls the user's
      own keyboard can interleave — but the reason that matters here is the
      Windows key. A Win press that the shell sees go down and up without
      recognising a hotkey in between *is* the Start menu gesture. Issuing
      Win+Shift+S as six separate calls gives the shell six chances to decide it
      saw a bare Win tap, and the screenshot becomes the Start menu opening over
      whatever the user was doing.

      Modifiers are released in reverse order, which is what a real keyboard
      does and what applications watching key state expect.
    */
    final needed = modifiers.length * 2 + 2;
    if (needed > _maxBatch) {
      // Not reachable with any chord this app defines, but a silent overflow
      // would corrupt memory rather than fail a keystroke.
      return const InputResult.blocked(0);
    }

    var index = 0;
    for (final modifier in modifiers) {
      _writeKey(index++, modifier, down: true);
    }
    _writeKey(index++, virtualKey, down: true);
    _writeKey(index++, virtualKey, down: false);
    for (final modifier in modifiers.reversed) {
      _writeKey(index++, modifier, down: false);
    }

    return _send(index);
  }

  /// Locks the session, as Win+L does.
  ///
  /// Deliberately the API and not the keystroke. Win+L is intercepted by the
  /// operating system before any injected input reaches it, so sending it with
  /// SendInput does nothing at all — one of those cases where the obvious
  /// implementation looks right and silently is not.
  @override
  InputResult lockWorkStation() {
    final ok = LockWorkStation();
    if (ok == 0) {
      return InputResult.blocked(GetLastError());
    }
    return const InputResult.ok();
  }

  /// Types a single character by its UTF-16 code unit, using a scan code so it
  /// does not depend on the active keyboard layout.
  @override
  InputResult unicodeChar(int codeUnit) {
    if (_disposed) return const InputResult.blocked(0);

    _writeUnicode(0, codeUnit, down: true);
    _writeUnicode(1, codeUnit, down: false);
    return _send(2);
  }


  void _writeMouse(
    int index, {
    int dx = 0,
    int dy = 0,
    int mouseData = 0,
    required int flags,
  }) {
    // Every field is written on every call. The buffer is shared between mouse
    // and keyboard events, so leaving a field untouched would silently inherit
    // whatever the previous event put there.
    _buffer[index]
      ..type = INPUT_MOUSE
      ..mi.dx = dx
      ..mi.dy = dy
      ..mi.mouseData = mouseData
      ..mi.dwFlags = flags
      ..mi.time = 0
      ..mi.dwExtraInfo = kSlateInputSignature;
  }

  void _writeKey(int index, int virtualKey, {required bool down}) {
    _buffer[index]
      ..type = INPUT_KEYBOARD
      ..ki.wVk = virtualKey
      ..ki.wScan = 0
      ..ki.dwFlags = down ? 0 : KEYEVENTF_KEYUP
      ..ki.time = 0
      ..ki.dwExtraInfo = kSlateInputSignature;
  }

  void _writeUnicode(int index, int codeUnit, {required bool down}) {
    _buffer[index]
      ..type = INPUT_KEYBOARD
      ..ki.wVk = 0
      ..ki.wScan = codeUnit
      ..ki.dwFlags = down
          ? KEYEVENTF_UNICODE
          : KEYEVENTF_UNICODE | KEYEVENTF_KEYUP
      ..ki.time = 0
      ..ki.dwExtraInfo = kSlateInputSignature;
  }

  InputResult _send(int count) {
    final sent = SendInput(count, _buffer, _inputSize);
    if (sent != count) {
      return InputResult.blocked(GetLastError());
    }
    return const InputResult.ok();
  }

  static int _downFlagFor(int button) => switch (button) {
    1 => MOUSEEVENTF_RIGHTDOWN,
    2 => MOUSEEVENTF_MIDDLEDOWN,
    _ => MOUSEEVENTF_LEFTDOWN,
  };

  static int _upFlagFor(int button) => switch (button) {
    1 => MOUSEEVENTF_RIGHTUP,
    2 => MOUSEEVENTF_MIDDLEUP,
    _ => MOUSEEVENTF_LEFTUP,
  };

  /// Releases the native buffers. Safe to call more than once.
  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    calloc.free(_buffer);
    calloc.free(_point);
  }
}
