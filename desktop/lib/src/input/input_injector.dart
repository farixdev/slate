import 'package:slate_protocol/slate_protocol.dart';

import '../windows/win_input.dart';
import '../windows/win_system.dart';
import 'gesture_bindings.dart';
import '../windows/brightness_controller.dart';
import 'input_sink.dart';

/// How much finger travel, in phone pixels, equals one wheel detent.
///
/// A Windows detent is three lines, which lands around sixty pixels of content
/// in most applications. Matching that makes a scroll gesture move roughly the
/// distance the finger moved, which is the thing that makes trackpad scrolling
/// feel physical rather than geared.
const double kPixelsPerWheelNotch = 60.0;

/// Counters surfaced on the diagnostics page.
class InjectionStats {
  int eventsApplied = 0;
  int eventsBlocked = 0;
  int unknownEvents = 0;

  /// Set when Windows refused injection because a more privileged window has
  /// focus. Worth surfacing, because from the user's side it just looks like
  /// the trackpad stopped working.
  bool lastBlockWasPrivilege = false;

  void reset() {
    eventsApplied = 0;
    eventsBlocked = 0;
    unknownEvents = 0;
    lastBlockWasPrivilege = false;
  }
}

/// Turns protocol events into real Windows input.
///
/// This is the only place in the desktop app that touches [WinInput]. Keeping
/// it in one class means button state, sub-pixel carry, and wheel accumulation
/// all live together, which is what lets the app guarantee it never leaves a
/// button stuck down.
///
/// Everything here is synchronous and allocation-free on the hot path. An
/// event arriving from the socket reaches `SendInput` without an await, a
/// stream hop, or a map lookup.
class InputInjector {
  InputInjector({
    InputSink? input,
    TrackpadSettings settings = TrackpadSettings.defaults,
    GestureBindings bindings = GestureBindings.defaults,
    BrightnessController? brightness,
  }) : _input = input ?? WinInput(),
       _settings = settings,
       _bindings = bindings,
       // Optional so a test can construct an injector without one. Brightness
       // is the only action that reaches outside this process, and a test has
       // no business shelling out to PowerShell to prove a button works.
       _brightness = brightness {
    _screen = WinSystem.virtualScreen();
  }

  final InputSink _input;
  final BrightnessController? _brightness;
  TrackpadSettings _settings;
  GestureBindings _bindings;
  late VirtualScreen _screen;

  /// When [_screen] was last read.
  ///
  /// Monitors get plugged in, unplugged, and rearranged while the companion is
  /// running, and a snapshot taken at launch would pin precision mode to a
  /// desktop that no longer exists — clamping the cursor inside the old bounds
  /// so a whole monitor becomes unreachable. Re-reading on a short interval
  /// tracks that without putting four syscalls on every motion event.
  DateTime _screenReadAt = DateTime.now();

  /// How long a cached desktop geometry stays good enough.
  static const Duration _screenCacheTtl = Duration(seconds: 2);

  final InjectionStats stats = InjectionStats();

  /// Sub-pixel remainder carried between motion events.
  ///
  /// Windows only accepts whole pixels, so without this a steady stream of
  /// half-pixel movements would round to zero forever and the cursor would
  /// simply refuse to move slowly.
  double _carryX = 0;
  double _carryY = 0;

  /// Fractional wheel units carried between scroll events, same idea.
  double _wheelCarryY = 0;
  double _wheelCarryX = 0;

  /// Buttons currently held down by this app.
  final Set<MouseButton> _heldButtons = {};

  /// Virtual keys the phone is holding down — its latching modifiers, mostly.
  /// Tracked so a system action can clear them before it fires.
  final Set<int> _heldKeys = {};

  bool get hasHeldButtons => _heldButtons.isNotEmpty;

  TrackpadSettings get settings => _settings;

  void updateSettings(TrackpadSettings settings) => _settings = settings;

  void updateBindings(GestureBindings bindings) => _bindings = bindings;

  /// Re-reads the desktop bounds immediately.
  void refreshScreenMetrics() {
    _screen = WinSystem.virtualScreen();
    _screenReadAt = DateTime.now();
  }

  /// The desktop bounds, refreshed if the cached copy has gone stale.
  VirtualScreen get screen {
    if (DateTime.now().difference(_screenReadAt) > _screenCacheTtl) {
      refreshScreenMetrics();
    }
    return _screen;
  }

  /// Applies one event.
  ///
  /// Never throws. A failure to inject is recorded in [stats] and otherwise
  /// ignored: dropping one frame of cursor motion is invisible, whereas an
  /// exception escaping here would take down the socket that carries it.
  void apply(InputEvent event) {
    switch (event) {
      case CursorMoveEvent(:final dx, :final dy):
        _applyMove(dx, dy);
      case ScrollEvent(:final dx, :final dy):
        _applyScroll(dx, dy);
      case ScrollEndEvent():
        _wheelCarryX = 0;
        _wheelCarryY = 0;
      case ButtonEvent(:final button, :final action):
        _applyButton(button, action);
      case KeyEvent(:final virtualKey, :final action, :final modifiers):
        _applyKey(virtualKey, action, modifiers);
      case SystemActionEvent(:final action):
        _applySystemAction(action);
      case GestureEvent(:final kind, :final fingers):
        _applyGesture(kind, fingers);
      case TextInputEvent(:final text):
        _applyText(text);
      case PingEvent() || PongEvent():
        // Handled by the session layer, not by the input layer.
        break;
    }
  }

  void _applyMove(double dx, double dy) {
    if (!dx.isFinite || !dy.isFinite) {
      stats.unknownEvents++;
      return;
    }

    switch (_settings.pointerMode) {
      case PointerInjectionMode.compatible:
        // Feed whole pixels to SendInput and keep the remainder for next time.
        final x = accumulateWhole(dx, _carryX);
        final y = accumulateWhole(dy, _carryY);
        _carryX = x.carry;
        _carryY = y.carry;
        if (x.whole == 0 && y.whole == 0) return;
        _record(_input.moveRelative(x.whole, y.whole));

      case PointerInjectionMode.precision:
        // Read the live position each time rather than tracking our own, so a
        // physical mouse moved at the same time is respected instead of being
        // yanked back to where we last thought the cursor was.
        final current = _input.cursorPosition();
        if (current == null) {
          stats.eventsBlocked++;
          return;
        }

        final x = accumulateWhole(dx, _carryX);
        final y = accumulateWhole(dy, _carryY);
        _carryX = x.carry;
        _carryY = y.carry;
        if (x.whole == 0 && y.whole == 0) return;

        final target = screen.clamp(current.x + x.whole, current.y + y.whole);
        _record(_input.setCursorPosition(target.x, target.y));
    }
  }

  void _applyScroll(double dx, double dy) {
    if (!dx.isFinite || !dy.isFinite) {
      stats.unknownEvents++;
      return;
    }

    final scale = kWheelDelta / kPixelsPerWheelNotch;

    final vertical = accumulateWhole(dy * scale, _wheelCarryY);
    _wheelCarryY = vertical.carry;
    if (vertical.whole != 0) _record(_input.wheel(vertical.whole));

    final horizontal = accumulateWhole(dx * scale, _wheelCarryX);
    _wheelCarryX = horizontal.carry;
    if (horizontal.whole != 0) {
      _record(_input.horizontalWheel(horizontal.whole));
    }
  }

  void _applyButton(MouseButton button, ButtonAction action) {
    switch (action) {
      case ButtonAction.down:
        if (_heldButtons.contains(button)) return;
        // Only record it as held once Windows has actually accepted the press.
        // Marking first would leave the app believing it holds a button it
        // never managed to press, and swallow the next attempt.
        final pressed = _input.buttonDown(button.value);
        _record(pressed);
        if (pressed.injected) _heldButtons.add(button);

      case ButtonAction.up:
        if (!_heldButtons.contains(button)) return;
        // Symmetrically, keep it marked as held if the release was refused —
        // Windows blocks injection over an elevated window, and forgetting it
        // here would strand the button down with nothing left to release it.
        final released = _input.buttonUp(button.value);
        _record(released);
        if (released.injected) _heldButtons.remove(button);
      case ButtonAction.click:
        _record(_input.click(button.value));
      case ButtonAction.doubleClick:
        _record(_input.doubleClick(button.value));
    }
  }

  void _applyKey(int virtualKey, KeyAction action, int modifiers) {
    final chordModifiers = _modifierKeys(modifiers);

    switch (action) {
      case KeyAction.down:
        _record(_input.key(virtualKey, down: true));
        // Remembered so a later system action can let go of it. The phone
        // latches modifiers, and it is the only thing that knows they are down.
        _heldKeys.add(virtualKey);
      case KeyAction.up:
        _record(_input.key(virtualKey, down: false));
        _heldKeys.remove(virtualKey);
      case KeyAction.press:
        _record(_input.keyChord(virtualKey, modifiers: chordModifiers));
    }
  }

  void _applyGesture(GestureKind kind, int fingers) {
    _applySystemAction(_bindings.actionFor(kind, fingers));
  }

  /// Carries out a named action, however it happens to be done.
  ///
  /// Most are a keystroke. Two are not: locking the session is an API call, and
  /// brightness has no keyboard path on Windows at all, so it goes to a
  /// controller that talks to the display and is deliberately allowed to be
  /// slow — it runs well away from the cursor path.
  void _applySystemAction(SystemAction action) {
    if (action == SystemAction.none) return;

    /*
      Anything the phone is holding down is released first.

      The phone's key bar latches Ctrl, Shift, Alt and Win, and those stay held
      on this end until it says otherwise. Without this, tapping Play/Pause
      while Shift happens to be latched sends Shift+Play/Pause, and tapping
      Screenshot sends Ctrl+Win+Shift+S. The user sees a button that works
      sometimes.
    */
    _releaseHeldKeys();

    switch (action) {
      case SystemAction.lockScreen:
        _record(_input.lockWorkStation());
        return;
      case SystemAction.brightnessUp:
        _brightness?.nudge(1);
        return;
      case SystemAction.brightnessDown:
        _brightness?.nudge(-1);
        return;
      default:
        break;
    }

    final chord = GestureBindings.chordFor(action);
    if (chord == null) return;
    _record(_input.keyChord(chord.virtualKey, modifiers: chord.modifiers));
  }

  /// Lets go of every key the phone is currently holding.
  void _releaseHeldKeys() {
    if (_heldKeys.isEmpty) return;
    for (final key in _heldKeys.toList(growable: false)) {
      _record(_input.key(key, down: false));
    }
    _heldKeys.clear();
  }

  void _applyText(String text) {
    for (final codeUnit in text.codeUnits) {
      _record(_input.unicodeChar(codeUnit));
    }
  }

  static List<int> _modifierKeys(int modifiers) {
    if (modifiers == KeyModifiers.none) return const [];
    return [
      if (modifiers & KeyModifiers.control != 0) 0x11, // VK_CONTROL
      if (modifiers & KeyModifiers.alt != 0) 0x12, // VK_MENU
      if (modifiers & KeyModifiers.shift != 0) 0x10, // VK_SHIFT
      if (modifiers & KeyModifiers.meta != 0) 0x5B, // VK_LWIN
    ];
  }

  void _record(InputResult result) {
    if (result.injected) {
      stats.eventsApplied++;
      return;
    }
    stats.eventsBlocked++;
    if (result.isPrivilegeBlock) stats.lastBlockWasPrivilege = true;
  }

  /// Releases every button this app is holding and clears carried state.
  ///
  /// Called whenever a session ends for any reason, including a socket that
  /// simply vanished. Without it, a phone that goes out of range mid-drag
  /// would leave the left button held down and the PC effectively unusable —
  /// this is the single most important piece of cleanup in the app.
  void releaseAll() {
    for (final button in _heldButtons.toList(growable: false)) {
      _input.buttonUp(button.value);
    }
    _heldButtons.clear();
    _releaseHeldKeys();
    _carryX = 0;
    _carryY = 0;
    _wheelCarryX = 0;
    _wheelCarryY = 0;
  }

  void dispose() {
    releaseAll();
    _input.dispose();
  }
}
