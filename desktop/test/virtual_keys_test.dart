@TestOn('windows')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:slate_protocol/slate_protocol.dart';
import 'package:win32/win32.dart';

/// Cross-checks the shared key table against the real Windows constants.
///
/// The phone puts a number on the wire and the desktop hands it straight to
/// `SendInput`, so a wrong constant is not a compile error — it is a key that
/// does the wrong thing on someone's PC, and only on the key nobody tested.
///
/// This lives in the desktop package because that is where `package:win32` is a
/// dependency, and its constants are generated from the Windows SDK headers.
/// Comparing our table against them is as close to checking the source of truth
/// as is possible without a Windows machine in the loop.
void main() {
  group('virtual keys match the Windows SDK', () {
    test('editing and navigation keys', () {
      expect(VirtualKeys.backspace, VK_BACK);
      expect(VirtualKeys.tab, VK_TAB);
      expect(VirtualKeys.enter, VK_RETURN);
      expect(VirtualKeys.escape, VK_ESCAPE);
      expect(VirtualKeys.space, VK_SPACE);
      expect(VirtualKeys.pageUp, VK_PRIOR);
      expect(VirtualKeys.pageDown, VK_NEXT);
      expect(VirtualKeys.end, VK_END);
      expect(VirtualKeys.home, VK_HOME);
      expect(VirtualKeys.insert, VK_INSERT);
      expect(VirtualKeys.delete, VK_DELETE);
      expect(VirtualKeys.printScreen, VK_SNAPSHOT);
      expect(VirtualKeys.capsLock, VK_CAPITAL);
    });

    test('arrows', () {
      expect(VirtualKeys.arrowLeft, VK_LEFT);
      expect(VirtualKeys.arrowUp, VK_UP);
      expect(VirtualKeys.arrowRight, VK_RIGHT);
      expect(VirtualKeys.arrowDown, VK_DOWN);
    });

    test('modifiers', () {
      expect(VirtualKeys.shift, VK_SHIFT);
      expect(VirtualKeys.control, VK_CONTROL);
      expect(VirtualKeys.alt, VK_MENU);
      expect(VirtualKeys.meta, VK_LWIN);
    });

    test('function keys', () {
      expect(VirtualKeys.f1, VK_F1);
      expect(VirtualKeys.f2, VK_F2);
      expect(VirtualKeys.f3, VK_F3);
      expect(VirtualKeys.f4, VK_F4);
      expect(VirtualKeys.f5, VK_F5);
      expect(VirtualKeys.f6, VK_F6);
      expect(VirtualKeys.f7, VK_F7);
      expect(VirtualKeys.f8, VK_F8);
      expect(VirtualKeys.f9, VK_F9);
      expect(VirtualKeys.f10, VK_F10);
      expect(VirtualKeys.f11, VK_F11);
      expect(VirtualKeys.f12, VK_F12);
    });

    test('media keys', () {
      expect(VirtualKeys.volumeMute, VK_VOLUME_MUTE);
      expect(VirtualKeys.volumeDown, VK_VOLUME_DOWN);
      expect(VirtualKeys.volumeUp, VK_VOLUME_UP);
      expect(VirtualKeys.mediaNext, VK_MEDIA_NEXT_TRACK);
      expect(VirtualKeys.mediaPrevious, VK_MEDIA_PREV_TRACK);
      expect(VirtualKeys.mediaPlayPause, VK_MEDIA_PLAY_PAUSE);
    });
  });

  group('letter keys', () {
    test('map to their uppercase ASCII value, as Windows defines them', () {
      expect(VirtualKeys.letter('a'), 0x41);
      expect(VirtualKeys.letter('A'), 0x41);
      expect(VirtualKeys.letter('c'), 0x43);
      expect(VirtualKeys.letter('z'), 0x5A);
    });

    test('anything that is not a single letter is refused', () {
      // Returning a plausible-looking code for a digit or a symbol would send
      // the wrong key rather than falling back to typing the character.
      expect(VirtualKeys.letter('1'), 0);
      expect(VirtualKeys.letter('!'), 0);
      expect(VirtualKeys.letter(''), 0);
      expect(VirtualKeys.letter('ab'), 0);
      expect(VirtualKeys.letter('🎯'), 0);
      expect(VirtualKeys.letter('é'), 0);
    });
  });

  group('the phone key bar', () {
    test('every shortcut names a real letter key', () {
      for (final key in KeyboardLayout.shortcuts) {
        expect(
          key.virtualKey,
          inInclusiveRange(0x41, 0x5A),
          reason: '${key.id} is not a letter key',
        );
        expect(
          key.modifiers,
          isNot(0),
          reason: '${key.id} is a shortcut with no modifier',
        );
      }
    });

    test('modifier keys use the modifier virtual keys', () {
      final expected = {VK_CONTROL, VK_SHIFT, VK_MENU, VK_LWIN};
      expect(
        KeyboardLayout.modifiers.map((k) => k.virtualKey).toSet(),
        expected,
      );
    });

    test('no key in the bar is a plain character key', () {
      // Characters go as text, not as key codes — that is what makes the
      // keyboard layout-independent. A letter key in the arrows or editing
      // groups would bypass that.
      for (final key in [
        ...KeyboardLayout.arrows,
        ...KeyboardLayout.editing,
        ...KeyboardLayout.functionKeys,
      ]) {
        expect(
          key.virtualKey,
          isNot(inInclusiveRange(0x30, 0x5A)),
          reason: '${key.id} uses a character key code',
        );
      }
    });
  });
}
