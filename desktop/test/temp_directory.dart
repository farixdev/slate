import 'dart:io';

/// Deletes a test's temporary folder, waiting if Windows still has it open.
///
/// Virus scanners and just-closed files can hold a folder for a moment. That
/// says nothing about the code under test, so it should not fail one.
Future<void> deleteTemporaryDirectory(Directory directory) async {
  for (var attempt = 1; ; attempt++) {
    try {
      await directory.delete(recursive: true);
      return;
    } on FileSystemException {
      if (attempt == 20) rethrow;
      // Blocking on purpose: widget tests run in a zone where timers are fake.
      sleep(const Duration(milliseconds: 100));
    }
  }
}
