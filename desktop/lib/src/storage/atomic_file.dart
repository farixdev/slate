import 'dart:convert';
import 'dart:io';

/// Writes JSON so that a crash can never produce a half-written file.
///
/// The content goes to a sibling temporary file, is flushed, and is then
/// renamed over the target. Rename is atomic on NTFS, so a reader either sees
/// the previous complete file or the new complete one — never a truncated
/// blend of the two.
///
/// This matters more than it looks: the file it protects holds pairing tokens
/// and settings, and a truncated read would silently unpair every device.
///
/// Returns whether the write succeeded. Failures are reported rather than
/// thrown, because losing persistence should not interrupt a running session.
Future<bool> writeJsonAtomically(File file, Object? content) async {
  try {
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(jsonEncode(content), flush: true);
    await temporary.rename(file.path);
    return true;
  } on FileSystemException {
    return false;
  }
}

/// Reads and decodes JSON, returning `null` for a missing or damaged file.
///
/// Never throws: a hand-edited config should cost the user their settings, not
/// the ability to launch the app.
Future<Object?> readJsonSafely(File file) async {
  try {
    if (!await file.exists()) return null;
    return jsonDecode(await file.readAsString());
  } on FormatException {
    return null;
  } on FileSystemException {
    return null;
  }
}
