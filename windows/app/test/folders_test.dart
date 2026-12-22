import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

bool _contains(List<int> haystack, List<int> needle) {
  for (var i = 0; i + needle.length <= haystack.length; i++) {
    var match = true;
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) { match = false; break; }
    }
    if (match) return true;
  }
  return false;
}

// Windows sends a folder as one ZIP, like Android.
void main() {
  test('Folder ZIP names are safe to send', () {
    expect(folderZipName(r'C:\Users\Ola\Wakacje 2026'), 'Wakacje 2026.zip');
    expect(folderZipName(r'C:\Users\Ola\Zdjęcia\'), 'Zdjęcia.zip');
    expect(folderZipName(r'C:\'), 'Folder.zip');
    expect(folderZipName(r'D:\CON'), 'Folder.zip');
    expect(folderZipName('D:\\faktura\u202Egpj.exe'), 'Folder.zip');
  });

  test('A folder is packed with forward slashes, empty folders kept', () async {
    if (!Platform.isWindows) return;
    final root = await Directory.systemTemp.createTemp('most-folder-');
    addTearDown(() async {
      await removeFolderPacks();
      await root.delete(recursive: true);
    });
    final folder = Directory('${root.path}\\Wakacje 2026');
    await Directory('${folder.path}\\sub').create(recursive: true);
    await Directory('${folder.path}\\pusty').create();
    await File('${folder.path}\\a.txt').writeAsString('A');
    await File('${folder.path}\\sub\\zdjęcie.txt').writeAsString('B' * 5000);
    final zip = await packFolder(folder.path);
    expect(zip.path, endsWith('Wakacje 2026.zip'));
    final bytes = await zip.readAsBytes();
    expect(bytes.sublist(0, 4), [0x50, 0x4b, 0x03, 0x04]);
    expect(_contains(bytes, utf8.encode('Wakacje 2026/a.txt')), isTrue);
    expect(_contains(bytes, utf8.encode('Wakacje 2026/sub/zdjęcie.txt')), isTrue);
    expect(_contains(bytes, utf8.encode('Wakacje 2026/pusty/')), isTrue);
    expect(_contains(bytes, utf8.encode('Wakacje 2026\\')), isFalse);
    // The helper files of the packer are gone.
    expect(await zip.parent.list().length, 1);
  });
}
