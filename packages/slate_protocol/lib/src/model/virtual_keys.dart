/// Windows virtual key codes, and the keys the phone offers as buttons.
///
/// Lives in the protocol package rather than in either app because both ends
/// have to agree on the numbers: the phone puts a code on the wire and the
/// desktop hands it straight to `SendInput`. A private copy on either side
/// would be a silent divergence waiting to happen.
///
/// Ordinary characters do not come through here. They travel as text and are
/// injected with `KEYEVENTF_UNICODE`, which is layout-independent — so a phone
/// with a German keyboard produces the right character on a PC set to US, and
/// emoji work without a key code existing for them at all. Virtual keys are for
/// the keys that have no character: modifiers, arrows, function keys, editing.
library;

import '../messages/input_events.dart';

/// Windows `VK_*` constants, named the way a Dart caller would expect.
abstract final class VirtualKeys {
  static const int backspace = 0x08;
  static const int tab = 0x09;
  static const int enter = 0x0D;
  static const int shift = 0x10;
  static const int control = 0x11;
  static const int alt = 0x12; // VK_MENU
  static const int capsLock = 0x14;
  static const int escape = 0x1B;
  static const int space = 0x20;
  static const int pageUp = 0x21;
  static const int pageDown = 0x22;
  static const int end = 0x23;
  static const int home = 0x24;
  static const int arrowLeft = 0x25;
  static const int arrowUp = 0x26;
  static const int arrowRight = 0x27;
  static const int arrowDown = 0x28;
  static const int printScreen = 0x2C;
  static const int insert = 0x2D;
  static const int delete = 0x2E;

  /// Left Windows key.
  static const int meta = 0x5B; // VK_LWIN

  static const int f1 = 0x70;
  static const int f2 = 0x71;
  static const int f3 = 0x72;
  static const int f4 = 0x73;
  static const int f5 = 0x74;
  static const int f6 = 0x75;
  static const int f7 = 0x76;
  static const int f8 = 0x77;
  static const int f9 = 0x78;
  static const int f10 = 0x79;
  static const int f11 = 0x7A;
  static const int f12 = 0x7B;

  static const int volumeMute = 0xAD;
  static const int volumeDown = 0xAE;
  static const int volumeUp = 0xAF;
  static const int mediaNext = 0xB0;
  static const int mediaPrevious = 0xB1;
  static const int mediaPlayPause = 0xB3;

  /// Letter keys, for shortcuts like Ctrl+C. `A` is 0x41 and the rest follow.
  static int letter(String character) {
    final upper = character.toUpperCase();
    if (upper.length != 1) return 0;

    final code = upper.codeUnitAt(0);
    return (code >= 0x41 && code <= 0x5A) ? code : 0;
  }
}

/// A key the phone shows as a button.
///
/// Grouped so the on-screen keyboard can lay itself out from the data rather
/// than hard-coding rows, which keeps adding a key to one line of this file.
enum KeyGroup { modifier, navigation, editing, function, shortcut }

/// One button on the phone's key bar.
class KeyDefinition {
  const KeyDefinition({
    required this.id,
    required this.label,
    required this.virtualKey,
    required this.group,
    this.modifiers = 0,
    this.wide = false,
  });

  /// Stable identifier, so a layout preference could be stored later.
  final String id;

  /// What the button says. Short — these sit in a crowded bar.
  final String label;

  final int virtualKey;
  final KeyGroup group;

  /// Modifiers sent with this key, for the one-tap shortcuts.
  final int modifiers;

  /// Needs more than its share of the row.
  final bool wide;
}

/// The keys the phone offers, in display order.
///
/// Deliberately not a full keyboard. The system keyboard already handles every
/// key that produces a character, so duplicating it would be a worse version of
/// something the user already has. What is missing from a phone keyboard is
/// exactly this: modifiers that stay down, arrows, function keys, and the
/// editing keys — plus a handful of shortcuts that would otherwise be a
/// three-finger chord on a touchscreen.
abstract final class KeyboardLayout {
  static const List<KeyDefinition> modifiers = [
    KeyDefinition(
      id: 'ctrl',
      label: 'Ctrl',
      virtualKey: VirtualKeys.control,
      group: KeyGroup.modifier,
    ),
    KeyDefinition(
      id: 'shift',
      label: 'Shift',
      virtualKey: VirtualKeys.shift,
      group: KeyGroup.modifier,
    ),
    KeyDefinition(
      id: 'alt',
      label: 'Alt',
      virtualKey: VirtualKeys.alt,
      group: KeyGroup.modifier,
    ),
    KeyDefinition(
      id: 'win',
      label: 'Win',
      virtualKey: VirtualKeys.meta,
      group: KeyGroup.modifier,
    ),
  ];

  static const List<KeyDefinition> editing = [
    KeyDefinition(
      id: 'esc',
      label: 'Esc',
      virtualKey: VirtualKeys.escape,
      group: KeyGroup.editing,
    ),
    KeyDefinition(
      id: 'tab',
      label: 'Tab',
      virtualKey: VirtualKeys.tab,
      group: KeyGroup.editing,
    ),
    KeyDefinition(
      id: 'del',
      label: 'Del',
      virtualKey: VirtualKeys.delete,
      group: KeyGroup.editing,
    ),
    KeyDefinition(
      id: 'home',
      label: 'Home',
      virtualKey: VirtualKeys.home,
      group: KeyGroup.editing,
    ),
    KeyDefinition(
      id: 'end',
      label: 'End',
      virtualKey: VirtualKeys.end,
      group: KeyGroup.editing,
    ),
    KeyDefinition(
      id: 'pgup',
      label: 'PgUp',
      virtualKey: VirtualKeys.pageUp,
      group: KeyGroup.editing,
    ),
    KeyDefinition(
      id: 'pgdn',
      label: 'PgDn',
      virtualKey: VirtualKeys.pageDown,
      group: KeyGroup.editing,
    ),
  ];

  static const List<KeyDefinition> arrows = [
    KeyDefinition(
      id: 'left',
      label: '←',
      virtualKey: VirtualKeys.arrowLeft,
      group: KeyGroup.navigation,
    ),
    KeyDefinition(
      id: 'up',
      label: '↑',
      virtualKey: VirtualKeys.arrowUp,
      group: KeyGroup.navigation,
    ),
    KeyDefinition(
      id: 'down',
      label: '↓',
      virtualKey: VirtualKeys.arrowDown,
      group: KeyGroup.navigation,
    ),
    KeyDefinition(
      id: 'right',
      label: '→',
      virtualKey: VirtualKeys.arrowRight,
      group: KeyGroup.navigation,
    ),
  ];

  /// One-tap chords. On a touchscreen these are otherwise a two-handed
  /// operation: hold a sticky modifier, then find the letter.
  static const List<KeyDefinition> shortcuts = [
    KeyDefinition(
      id: 'copy',
      label: 'Copy',
      virtualKey: 0x43, // C
      group: KeyGroup.shortcut,
      modifiers: KeyModifiers.control,
    ),
    KeyDefinition(
      id: 'paste',
      label: 'Paste',
      virtualKey: 0x56, // V
      group: KeyGroup.shortcut,
      modifiers: KeyModifiers.control,
    ),
    KeyDefinition(
      id: 'cut',
      label: 'Cut',
      virtualKey: 0x58, // X
      group: KeyGroup.shortcut,
      modifiers: KeyModifiers.control,
    ),
    KeyDefinition(
      id: 'undo',
      label: 'Undo',
      virtualKey: 0x5A, // Z
      group: KeyGroup.shortcut,
      modifiers: KeyModifiers.control,
    ),
    KeyDefinition(
      id: 'selectAll',
      label: 'All',
      virtualKey: 0x41, // A
      group: KeyGroup.shortcut,
      modifiers: KeyModifiers.control,
    ),
    KeyDefinition(
      id: 'save',
      label: 'Save',
      virtualKey: 0x53, // S
      group: KeyGroup.shortcut,
      modifiers: KeyModifiers.control,
    ),
  ];

  static const List<KeyDefinition> functionKeys = [
    KeyDefinition(
      id: 'f1',
      label: 'F1',
      virtualKey: VirtualKeys.f1,
      group: KeyGroup.function,
    ),
    KeyDefinition(
      id: 'f2',
      label: 'F2',
      virtualKey: VirtualKeys.f2,
      group: KeyGroup.function,
    ),
    KeyDefinition(
      id: 'f3',
      label: 'F3',
      virtualKey: VirtualKeys.f3,
      group: KeyGroup.function,
    ),
    KeyDefinition(
      id: 'f4',
      label: 'F4',
      virtualKey: VirtualKeys.f4,
      group: KeyGroup.function,
    ),
    KeyDefinition(
      id: 'f5',
      label: 'F5',
      virtualKey: VirtualKeys.f5,
      group: KeyGroup.function,
    ),
    KeyDefinition(
      id: 'f6',
      label: 'F6',
      virtualKey: VirtualKeys.f6,
      group: KeyGroup.function,
    ),
    KeyDefinition(
      id: 'f7',
      label: 'F7',
      virtualKey: VirtualKeys.f7,
      group: KeyGroup.function,
    ),
    KeyDefinition(
      id: 'f8',
      label: 'F8',
      virtualKey: VirtualKeys.f8,
      group: KeyGroup.function,
    ),
    KeyDefinition(
      id: 'f9',
      label: 'F9',
      virtualKey: VirtualKeys.f9,
      group: KeyGroup.function,
    ),
    KeyDefinition(
      id: 'f10',
      label: 'F10',
      virtualKey: VirtualKeys.f10,
      group: KeyGroup.function,
    ),
    KeyDefinition(
      id: 'f11',
      label: 'F11',
      virtualKey: VirtualKeys.f11,
      group: KeyGroup.function,
    ),
    KeyDefinition(
      id: 'f12',
      label: 'F12',
      virtualKey: VirtualKeys.f12,
      group: KeyGroup.function,
    ),
  ];
}
