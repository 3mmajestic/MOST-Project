import 'dart:io';

// Deletes the folder of a test. After a broken connection the app may still be
// removing its own partial files there, so a file can vanish meanwhile.
Future<void> removeTestFolder(Directory folder) async {
  for (var attempt = 0; ; attempt++) {
    try {
      if (await folder.exists()) await folder.delete(recursive: true);
      return;
    } on FileSystemException {
      if (attempt >= 40) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }
}
