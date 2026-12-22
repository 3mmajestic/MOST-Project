import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('most-stream-test-');
  });
  tearDown(() async {
    await root.delete(recursive: true);
  });

  test('17 MiB + 19 B streams in bounded chunks with a known SHA-256', () async {
    const size = 17 * 1024 * 1024 + 19;
    const digest = 'uRJWnUNjiLZjgkSIrfKLC6nj7AW5JfpjqaepJV4taQ8=';
    final source = File('${root.path}${Platform.pathSeparator}input.bin');
    final block = Uint8List.fromList(List.generate(chunkBytes, (i) => i % 256));
    final writer = await source.open(mode: FileMode.writeOnly);
    try {
      for (var i = 0; i < size ~/ chunkBytes; i++) {
        await writer.writeFrom(block);
      }
      await writer.writeFrom(block, 0, size % chunkBytes);
    } finally {
      await writer.close();
    }
    final input = TransferSource(PlatformFile(name: 'input.bin', size: size, path: source.path));
    var processed = 0;
    expect(await input.prepare((n) => processed = n), digest);
    expect(processed, size);
    final file = IncomingFile(size, staging: root);
    expect(file.bytes, isEmpty);
    await for (final data in input.chunks()) {
      expect(data.length, inInclusiveRange(1, chunkBytes));
      await file.appendChunk(file.length, data);
    }
    expect(file.length, size);
    expect(file.bytes, isEmpty);
    await input.dispose();
    late File result;
    await file.save(destination: root, name: 'result.bin', expectedHash: digest,
      active: () => true, onSaved: (saved) async { result = saved; });
    expect(await result.length(), size);
    final check = TransferSource(PlatformFile(name: 'result.bin', size: size, path: result.path));
    expect(await check.prepare((_) {}), digest);
    expect(await result.parent.list().length, 1);
    await check.dispose();
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('One-shot input streams are replayed from disk, including the final short block', () async {
    final stream = Stream<List<int>>.fromIterable([[97], [98, 99]]);
    final source = TransferSource(PlatformFile(name: 'x', size: 3, readStream: stream));
    try {
      expect(await source.prepare((_) {}), 'ungWv48Bz+pBQUDeXa4iI7ADYaOWF3qctBD/YfIAFa0=');
      expect(await source.chunks().expand((c) => c).toList(), [97, 98, 99]);
    } finally {
      await source.dispose();
    }
  });

  for (final scenario in ['hash mismatch', 'truncation', 'cancel', 'write in flight']) {
    test('Partial file cleanup on $scenario', () async {
      const size = IncomingFile.memoryThreshold + 1;
      final file = IncomingFile(size, staging: root);
      final data = Uint8List(chunkBytes);
      final write = file.appendChunk(0, data);
      if (scenario == 'write in flight') {
        await Future.wait([write, file.discard()]);
      } else {
        await write;
        expect(await root.list().length, 1);
        await expectLater(file.appendChunk(0, data), throwsFormatException);
        if (scenario == 'cancel') {
          await file.discard();
        } else {
          if (scenario == 'hash mismatch') {
            while (file.length < size) {
              await file.appendChunk(file.length, Uint8List(min(size - file.length, chunkBytes)));
            }
          }
          await expectLater(file.save(destination: root, name: 'test.bin',
            expectedHash: 'invalid', active: () => true, onSaved: (_) async => fail('Unexpected save')),
            throwsFormatException);
        }
      }
      await file.discard();
      expect(await root.list().length, 0);
    });
  }

  test('Resizing a file after the first pass aborts the send', () async {
    final path = File('${root.path}${Platform.pathSeparator}source');
    await path.writeAsBytes([1, 2]);
    final input = TransferSource(PlatformFile(name: 'file.bin', path: path.path, size: 2));
    await input.prepare((_) {});
    await path.writeAsBytes([1]);
    await expectLater(input.chunks().drain<void>(), throwsFormatException);
    await input.dispose();
  });
}
