import '../model/system_action.dart';
import 'package:meta/meta.dart';

/// Opcode byte that leads every binary input frame.
///
/// Values are frozen once shipped. New capabilities take a new opcode; a
/// receiver that does not recognise one drops the frame and keeps the session
/// alive, which is what allows a newer phone to talk to an older desktop.
enum InputOpcode {
  cursorMove(0x01),
  scroll(0x02),
  button(0x03),
  ping(0x04),
  pong(0x05),
  key(0x06),
  gesture(0x07),
  scrollEnd(0x08),
  text(0x09),
  systemAction(0x0A);

  const InputOpcode(this.value);

  final int value;

  static InputOpcode? fromValue(int value) {
    for (final opcode in InputOpcode.values) {
      if (opcode.value == value) return opcode;
    }
    return null;
  }
}

/// Which physical mouse button an event refers to.
enum MouseButton {
  left(0),
  right(1),
  middle(2);

  const MouseButton(this.value);

  final int value;

  static MouseButton? fromValue(int value) {
    for (final button in MouseButton.values) {
      if (button.value == value) return button;
    }
    return null;
  }
}

/// What happened to a button.
///
/// [click] and [doubleClick] are sent as single events rather than as
/// down/up pairs so the press and release cannot be split across two network
/// round trips, which is what makes taps feel instant.
enum ButtonAction {
  up(0),
  down(1),
  click(2),
  doubleClick(3);

  const ButtonAction(this.value);

  final int value;

  static ButtonAction? fromValue(int value) {
    for (final action in ButtonAction.values) {
      if (action.value == value) return action;
    }
    return null;
  }
}

/// Key press semantics for the on-phone keyboard.
enum KeyAction {
  up(0),
  down(1),
  press(2);

  const KeyAction(this.value);

  final int value;

  static KeyAction? fromValue(int value) {
    for (final action in KeyAction.values) {
      if (action.value == value) return action;
    }
    return null;
  }
}

/// Modifier bitmask carried alongside a key event.
abstract final class KeyModifiers {
  static const int none = 0;
  static const int shift = 1 << 0;
  static const int control = 1 << 1;
  static const int alt = 1 << 2;
  static const int meta = 1 << 3;
}

/// High-level gestures that map to a system action rather than to raw input.
///
/// The desktop decides how to realise these, typically as a synthetic keyboard
/// shortcut. Declared up front so three-finger support is a desktop
/// implementation detail rather than a protocol change.
enum GestureKind {
  none(0),
  swipeUp(1),
  swipeDown(2),
  swipeLeft(3),
  swipeRight(4),
  pinchIn(5),
  pinchOut(6);

  const GestureKind(this.value);

  final int value;

  static GestureKind? fromValue(int value) {
    for (final kind in GestureKind.values) {
      if (kind.value == value) return kind;
    }
    return null;
  }
}

/// Flags packed into the scroll frame.
abstract final class ScrollFlags {
  static const int none = 0;

  /// Frame was produced by inertia rather than by a finger on the glass.
  static const int momentum = 1 << 0;

  /// Deltas are in pixels (smooth scrolling) rather than wheel notches.
  static const int precise = 1 << 1;
}

/// An event bound for the Windows input queue.
///
/// Every subclass is immutable and cheap to construct; the trackpad emits one
/// per pointer frame, so anything expensive here would show up as jitter.
@immutable
sealed class InputEvent {
  const InputEvent();

  InputOpcode get opcode;
}

/// Relative pointer motion, already shaped by the phone pointer pipeline.
///
/// Deltas are in logical desktop pixels. Sending relative rather than absolute
/// coordinates is what makes the phone a trackpad instead of a drawing tablet:
/// the surface can be lifted and re-planted without teleporting the cursor.
@immutable
final class CursorMoveEvent extends InputEvent {
  const CursorMoveEvent(this.dx, this.dy);

  final double dx;
  final double dy;

  @override
  InputOpcode get opcode => InputOpcode.cursorMove;

  @override
  bool operator ==(Object other) =>
      other is CursorMoveEvent && other.dx == dx && other.dy == dy;

  @override
  int get hashCode => Object.hash(dx, dy);

  @override
  String toString() =>
      'CursorMoveEvent(dx: ${dx.toStringAsFixed(3)}, '
      'dy: ${dy.toStringAsFixed(3)})';
}

/// Two-axis scroll.
///
/// Signs follow the Windows wheel convention, because that is where these end
/// up: positive [dy] is a wheel-forward notch (content moves toward the top of
/// the document) and positive [dx] scrolls right.
///
/// Natural scrolling is applied on the phone, not here. The phone owns gesture
/// interpretation, so by the time a scroll reaches the wire it already means
/// exactly what the user configured, and the desktop never has to second-guess
/// a sign.
@immutable
final class ScrollEvent extends InputEvent {
  const ScrollEvent(this.dx, this.dy, {this.flags = ScrollFlags.none});

  final double dx;
  final double dy;
  final int flags;

  bool get isMomentum => flags & ScrollFlags.momentum != 0;
  bool get isPrecise => flags & ScrollFlags.precise != 0;

  @override
  InputOpcode get opcode => InputOpcode.scroll;

  @override
  bool operator ==(Object other) =>
      other is ScrollEvent &&
      other.dx == dx &&
      other.dy == dy &&
      other.flags == flags;

  @override
  int get hashCode => Object.hash(dx, dy, flags);

  @override
  String toString() =>
      'ScrollEvent(dx: ${dx.toStringAsFixed(2)}, '
      'dy: ${dy.toStringAsFixed(2)}, flags: $flags)';
}

/// Marks the end of a scroll sequence so the desktop can settle any state.
@immutable
final class ScrollEndEvent extends InputEvent {
  const ScrollEndEvent();

  @override
  InputOpcode get opcode => InputOpcode.scrollEnd;

  @override
  bool operator ==(Object other) => other is ScrollEndEvent;

  @override
  int get hashCode => opcode.value;

  @override
  String toString() => 'ScrollEndEvent()';
}

/// A mouse button transition.
@immutable
final class ButtonEvent extends InputEvent {
  const ButtonEvent(this.button, this.action);

  const ButtonEvent.leftClick() : this(MouseButton.left, ButtonAction.click);
  const ButtonEvent.rightClick() : this(MouseButton.right, ButtonAction.click);
  const ButtonEvent.doubleClick()
    : this(MouseButton.left, ButtonAction.doubleClick);
  const ButtonEvent.dragStart() : this(MouseButton.left, ButtonAction.down);
  const ButtonEvent.dragEnd() : this(MouseButton.left, ButtonAction.up);

  final MouseButton button;
  final ButtonAction action;

  @override
  InputOpcode get opcode => InputOpcode.button;

  @override
  bool operator ==(Object other) =>
      other is ButtonEvent && other.button == button && other.action == action;

  @override
  int get hashCode => Object.hash(button, action);

  @override
  String toString() => 'ButtonEvent(${button.name}, ${action.name})';
}

/// Latency probe. Either peer may send one; the receiver echoes it verbatim as
/// a [PongEvent], so both ends can measure round-trip time independently.
@immutable
final class PingEvent extends InputEvent {
  const PingEvent(this.sequence, this.originMicros);

  final int sequence;

  /// Sender own monotonic clock reading. Never interpreted by the receiver,
  /// only echoed, so the two clocks never need to agree.
  final int originMicros;

  @override
  InputOpcode get opcode => InputOpcode.ping;

  @override
  bool operator ==(Object other) =>
      other is PingEvent &&
      other.sequence == sequence &&
      other.originMicros == originMicros;

  @override
  int get hashCode => Object.hash(sequence, originMicros);

  @override
  String toString() => 'PingEvent(seq: $sequence)';
}

/// Reply to a [PingEvent].
@immutable
final class PongEvent extends InputEvent {
  const PongEvent(this.sequence, this.originMicros);

  final int sequence;
  final int originMicros;

  @override
  InputOpcode get opcode => InputOpcode.pong;

  @override
  bool operator ==(Object other) =>
      other is PongEvent &&
      other.sequence == sequence &&
      other.originMicros == originMicros;

  @override
  int get hashCode => Object.hash(sequence, originMicros);

  @override
  String toString() => 'PongEvent(seq: $sequence)';
}

/// A virtual-key event, addressed by Windows virtual key code.
@immutable
final class KeyEvent extends InputEvent {
  const KeyEvent(
    this.virtualKey, {
    this.action = KeyAction.press,
    this.modifiers = KeyModifiers.none,
  });

  final int virtualKey;
  final KeyAction action;
  final int modifiers;

  @override
  InputOpcode get opcode => InputOpcode.key;

  @override
  bool operator ==(Object other) =>
      other is KeyEvent &&
      other.virtualKey == virtualKey &&
      other.action == action &&
      other.modifiers == modifiers;

  @override
  int get hashCode => Object.hash(virtualKey, action, modifiers);

  @override
  String toString() =>
      'KeyEvent(vk: 0x${virtualKey.toRadixString(16)}, ${action.name}, '
      'mods: $modifiers)';
}

/// A recognised multi-finger gesture, with the magnitude that triggered it.
@immutable
final class GestureEvent extends InputEvent {
  const GestureEvent(
    this.kind, {
    required this.fingers,
    this.magnitudeX = 0,
    this.magnitudeY = 0,
  });

  final GestureKind kind;
  final int fingers;
  final double magnitudeX;
  final double magnitudeY;

  @override
  InputOpcode get opcode => InputOpcode.gesture;

  @override
  bool operator ==(Object other) =>
      other is GestureEvent &&
      other.kind == kind &&
      other.fingers == fingers &&
      other.magnitudeX == magnitudeX &&
      other.magnitudeY == magnitudeY;

  @override
  int get hashCode => Object.hash(kind, fingers, magnitudeX, magnitudeY);

  @override
  String toString() => 'GestureEvent(${kind.name}, fingers: $fingers)';
}

/// A run of text to type on the desktop.
@immutable
final class TextInputEvent extends InputEvent {
  const TextInputEvent(this.text);

  final String text;

  @override
  InputOpcode get opcode => InputOpcode.text;

  @override
  bool operator ==(Object other) =>
      other is TextInputEvent && other.text == text;

  @override
  int get hashCode => text.hashCode;

  @override
  String toString() => 'TextInputEvent(${text.length} chars)';
}

/// A request to perform a named action on the computer.
///
/// The counterpart to [GestureEvent], for the times when the phone already
/// knows what it wants rather than describing a finger movement and letting
/// the computer decide. A button labelled "Lock" means lock, on any binding.
///
/// It carries no keystroke. What a `screenshot` turns into is the computer's
/// business, which is what keeps the two ends independent — and is the only
/// way to express the things that are not keystrokes at all, like locking the
/// session or changing the panel brightness.
final class SystemActionEvent extends InputEvent {
  const SystemActionEvent(this.action);

  final SystemAction action;

  @override
  InputOpcode get opcode => InputOpcode.systemAction;

  @override
  bool operator ==(Object other) =>
      other is SystemActionEvent && other.action == action;

  @override
  int get hashCode => action.hashCode;

  @override
  String toString() => 'SystemActionEvent(${action.wireName})';
}
