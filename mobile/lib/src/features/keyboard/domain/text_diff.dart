/// What changed between two states of the capture field.
class TextEdit {
  const TextEdit({required this.backspaces, required this.inserted});

  static const TextEdit none = TextEdit(backspaces: 0, inserted: '');

  /// How many characters to delete before typing [inserted].
  final int backspaces;

  /// Text to type, already stripped of anything the backspaces cover.
  final String inserted;

  bool get isEmpty => backspaces == 0 && inserted.isEmpty;

  @override
  bool operator ==(Object other) =>
      other is TextEdit &&
      other.backspaces == backspaces &&
      other.inserted == inserted;

  @override
  int get hashCode => Object.hash(backspaces, inserted);

  @override
  String toString() =>
      'TextEdit(backspaces: $backspaces, inserted: "$inserted")';
}

/// Works out what a user did to a text field, so it can be replayed on the PC.
///
/// A phone keyboard does not report keystrokes. It reports the new contents of
/// a field, and the difference between one report and the next can be anything:
/// a typed character, a held backspace, or — because of autocorrect and
/// predictive text — a whole word silently swapped for another. Turning that
/// into keystrokes is the only way a soft keyboard can drive a PC.
///
/// The rule is to keep the longest common prefix, delete the rest, and type the
/// replacement. That handles all three cases with one piece of logic, and it is
/// what makes autocorrect work on the far end: swapping "teh" for "the"
/// arrives as three backspaces and three characters.
///
/// Pure, and separated from the widget on purpose — the awkward cases here are
/// emoji, combining accents, and a keyboard that rewrites a word two characters
/// back, none of which are pleasant to reproduce by hand in a widget test.
abstract final class TextDiff {
  /// Computes the edit that turns [previous] into [next].
  static TextEdit between(String previous, String next) {
    if (identical(previous, next) || previous == next) return TextEdit.none;

    final previousUnits = previous.runes.toList(growable: false);
    final nextUnits = next.runes.toList(growable: false);

    // Compare by rune rather than by code unit. An emoji is a surrogate pair,
    // and splitting one in half would send two meaningless halves to Windows.
    var shared = 0;
    final limit = previousUnits.length < nextUnits.length
        ? previousUnits.length
        : nextUnits.length;
    while (shared < limit && previousUnits[shared] == nextUnits[shared]) {
      shared++;
    }

    return TextEdit(
      backspaces: previousUnits.length - shared,
      inserted: String.fromCharCodes(nextUnits.skip(shared)),
    );
  }
}
