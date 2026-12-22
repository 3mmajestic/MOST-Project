import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

// The Windows CNG checksum must equal the Dart digest byte for byte: the
// receiver checks every file against it.
void main() {
  test('Windows CNG SHA-256 equals the Dart digest', () async {
    final dir = await Directory.systemTemp.createTemp('most-hash-');
    addTearDown(() => dir.delete(recursive: true));
    for (final size in [0, 1, 1 << 20, (1 << 20) + 1, 33 * 1024 * 1024 + 17]) {
      final data = Uint8List.fromList(List<int>.generate(size, (i) => (i * 131 + 7) & 255));
      final file = File('${dir.path}${Platform.pathSeparator}$size.bin')..writeAsBytesSync(data);
      final dart = FileDigest(size: size);
      await dart.add(data);
      final expected = await dart.base64();
      var last = -1;
      final native = await windowsFileHash(file.path, (done) => last = done);
      expect(native, expected, reason: 'size $size');
      expect(last, size);
    }
  }, skip: !Platform.isWindows);

  test('A missing file fails cleanly, so the Dart digest takes over', () async {
    await expectLater(windowsFileHash('${Directory.systemTemp.path}${Platform.pathSeparator}brak-pliku.bin', (_) {}),
        throwsFormatException);
  }, skip: !Platform.isWindows);
}
