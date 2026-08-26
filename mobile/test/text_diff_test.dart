import 'package:flutter_test/flutter_test.dart';
import 'package:slate_mobile/src/features/keyboard/domain/text_diff.dart';

/// Turning "what the field says now" into keystrokes.
///
/// This is the whole trick behind typing on a PC from a soft keyboard, and it
/// has to survive everything a phone keyboard does on its own: autocorrect
/// rewriting a word two characters back, predictive text swapping a whole word,
/// emoji arriving as surrogate pairs, and a held backspace deleting a run.
void main() {
  group('typing', () {
    test('a single character is one insertion', () {
      expect(
        TextDiff.between('hell', 'hello'),
        const TextEdit(backspaces: 0, inserted: 'o'),
      );
    });

    test('typing from empty inserts everything', () {
      expect(
        TextDiff.between('', 'hi'),
        const TextEdit(backspaces: 0, inserted: 'hi'),
      );
    });

    test('no change produces no keystrokes', () {
      expect(TextDiff.between('same', 'same'), TextEdit.none);
      expect(TextDiff.between('', ''), TextEdit.none);
      expect(TextDiff.between('same', 'same').isEmpty, isTrue);
    });

    test('a pasted run is one insertion, not one per character', () {
      expect(
        TextDiff.between('', 'a whole pasted sentence'),
        const TextEdit(backspaces: 0, inserted: 'a whole pasted sentence'),
      );
    });
  });

  group('deleting', () {
    test('one backspace deletes one character', () {
      expect(
        TextDiff.between('hello', 'hell'),
        const TextEdit(backspaces: 1, inserted: ''),
      );
    });

    test('a held backspace deletes a run in one edit', () {
      expect(
        TextDiff.between('hello', 'he'),
        const TextEdit(backspaces: 3, inserted: ''),
      );
    });

    test('clearing the field deletes everything', () {
      expect(
        TextDiff.between('hello', ''),
        const TextEdit(backspaces: 5, inserted: ''),
      );
    });
  });

  group('autocorrect and prediction', () {
    test('a corrected word becomes backspaces plus the replacement', () {
      // The case that makes this worth having: the keyboard silently swaps
      // "teh" for "the ", and the PC has to see the same correction.
      expect(
        TextDiff.between('teh', 'the '),
        const TextEdit(backspaces: 2, inserted: 'he '),
      );
    });

    test('a predicted word replacing a prefix works', () {
      expect(
        TextDiff.between('conn', 'connection '),
        const TextEdit(backspaces: 0, inserted: 'ection '),
      );
    });

    test('a replacement mid-string keeps the common prefix', () {
      expect(
        TextDiff.between('hello world', 'hello there'),
        const TextEdit(backspaces: 5, inserted: 'there'),
      );
    });

    test('a completely different string replaces the lot', () {
      expect(
        TextDiff.between('abc', 'xyz'),
        const TextEdit(backspaces: 3, inserted: 'xyz'),
      );
    });
  });

  group('unicode', () {
    test('an emoji is one unit, not two halves', () {
      // Emoji are surrogate pairs. Counting code units would report two
      // backspaces for one visible character, and could split a pair across
      // two events — sending Windows two meaningless halves.
      expect(
        TextDiff.between('hi 🎯', 'hi '),
        const TextEdit(backspaces: 1, inserted: ''),
      );
    });

    test('inserting an emoji sends it whole', () {
      final edit = TextDiff.between('hi ', 'hi 🎯');
      expect(edit.backspaces, 0);
      expect(edit.inserted, '🎯');
    });

    test('accented and non-latin characters round trip', () {
      // Shares only "na": the plain i and the i-with-diaeresis are different
      // runes, so the i and the v both go.
      expect(
        TextDiff.between('naiv', 'naïve'),
        const TextEdit(backspaces: 2, inserted: 'ïve'),
      );
      expect(
        TextDiff.between('', 'こんにちは'),
        const TextEdit(backspaces: 0, inserted: 'こんにちは'),
      );
    });

    test('deleting a run of emoji counts them individually', () {
      expect(
        TextDiff.between('🎯🎪🎨', '🎯'),
        const TextEdit(backspaces: 2, inserted: ''),
      );
    });
  });

  group('replaying an edit reproduces the text', () {
    test('any pair of strings round trips through the edit', () {
      // The property that actually matters: applying the edit to the old text
      // must produce the new text. If that ever fails, the PC and the phone
      // silently disagree about what was typed.
      const samples = [
        '',
        'a',
        'hello',
        'hello world',
        'teh',
        'the ',
        'naiv',
        'naïve',
        'hi 🎯',
        '🎯🎪🎨',
        'こんにちは',
        'a longer sentence with punctuation, and numbers 12345.',
      ];

      for (final from in samples) {
        for (final to in samples) {
          final edit = TextDiff.between(from, to);

          final runes = from.runes.toList();
          final kept = runes.take(runes.length - edit.backspaces);
          final replayed = String.fromCharCodes(kept) + edit.inserted;

          expect(
            replayed,
            to,
            reason: 'replaying "$from" -> "$to" produced "$replayed"',
          );
        }
      }
    });
  });
}
