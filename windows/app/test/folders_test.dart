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

  test('Packing a drive passes its absolute root to the directory listing', () async {
    final root = await Directory.systemTemp.createTemp('most-root-');
    addTearDown(() => root.delete(recursive: true));
    final script = File.fromUri(root.uri.resolve('pack.ps1'));
    final zip = File.fromUri(root.uri.resolve('Folder.zip'));
    await File.fromUri(root.uri.resolve('job.json')).writeAsString(jsonEncode({
      'source': r'D:\', 'target': zip.path, 'base': 'Folder',
    }));
    // Stub both filesystem commands. Never enumerate a real drive, even
    // when the script incorrectly turns the root into a drive-relative path.
    await script.writeAsString(r"""
function Get-Item([string]$LiteralPath, [switch]$Force) {
  [pscustomobject]@{ FullName = $LiteralPath }
}
function Get-ChildItem([string]$LiteralPath, [switch]$Force) {
  if ($LiteralPath -cne 'D:\') { throw "Wrong root: $LiteralPath" }
}
""" + folderPackScript);
    final shell = Platform.isWindows
        ? '${Platform.environment['SystemRoot']}\\System32\\WindowsPowerShell\\v1.0\\powershell.exe'
        : 'pwsh';
    final result = await Process.run(shell, [
      '-NoProfile', '-NonInteractive', if (Platform.isWindows) ...['-ExecutionPolicy', 'Bypass'],
      '-File', script.path,
    ]);
    expect(result.exitCode, 0, reason: result.stderr.toString());
    expect(_contains(await zip.readAsBytes(), utf8.encode('Folder/')), isTrue);
  }, skip: !Platform.isWindows && Platform.environment['MOST_TEST_PWSH'] != '1');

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
