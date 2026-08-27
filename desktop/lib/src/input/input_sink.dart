/// Result of an input call.
///
/// `SendInput` can legitimately fail on a real machine — most often when the
/// foreground window belongs to a more privileged process, or at a secure
/// desktop such as the lock screen, where Windows deliberately refuses
/// injection. Those are ordinary runtime conditions rather than bugs, so they
/// are reported rather than thrown.
class InputResult {
  const InputResult.ok() : injected = true, errorCode = 0;
  const InputResult.blocked(this.errorCode) : injected = false;

  final bool injected;
  final int errorCode;

  bool get isBlocked => !injected;

  /// Windows refused because the target window is more privileged. Worth
  /// surfacing, because from the user's side it just looks like the trackpad
  /// stopped working over one particular window.
  bool get isPrivilegeBlock => errorCode == 5; // ERROR_ACCESS_DENIED
}

/// Everything the injector needs from the operating system.
///
/// An interface rather than a direct dependency on the Win32 wrapper, for two
/// reasons. It keeps the injector — where the sub-pixel accumulation, the wheel
/// maths, and the held-button bookkeeping live — testable without moving the
/// developer's real cursor. And it is the seam a future platform would slot
/// into without touching a line of the logic above it.
abstract interface class InputSink {
  /// Moves the cursor by whole pixels, the way a physical mouse would.
  InputResult moveRelative(int dx, int dy);

  /// The current cursor position in virtual-screen coordinates, or `null` if
  /// the system refuses to report it.
  ({int x, int y})? cursorPosition();

  /// Places the cursor at an absolute virtual-screen position.
  InputResult setCursorPosition(int x, int y);

  InputResult buttonDown(int button);
  InputResult buttonUp(int button);
  InputResult click(int button);
  InputResult doubleClick(int button);

  /// Vertical wheel, in wheel units where 120 is one detent.
  InputResult wheel(int delta);

  /// Horizontal wheel. Positive scrolls right.
  InputResult horizontalWheel(int delta);

  InputResult key(int virtualKey, {required bool down});

  InputResult keyChord(int virtualKey, {List<int> modifiers});

  /// Types one UTF-16 code unit, independent of the keyboard layout.
  InputResult unicodeChar(int codeUnit);

  /// Locks the session. An API call rather than a keystroke — Win+L never
  /// reaches injected input, so sending it would quietly do nothing.
  InputResult lockWorkStation();

  void dispose();
}
