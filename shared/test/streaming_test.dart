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

  // Files saved straight into the chosen folder.
  Future<String> digestOf(Uint8List data) =>
      TransferSource(PlatformFile(name: 'x', size: data.length, bytes: data)).prepare((_) {});

  Future<List<String>> names() async => [
    await for (final entry in root.list()) entry.path.split(Platform.pathSeparator).last,
  ]..sort();

  Future<File> saveFlat(String name, Uint8List data, {Directory? folder, Directory? staging}) async {
    final target = folder ?? root;
    final file = IncomingFile(data.length, staging: staging ?? target);
    for (var at = 0; at < data.length; at += chunkBytes) {
      await file.appendChunk(at, Uint8List.sublistView(data, at, min(data.length, at + chunkBytes)));
    }
    late File result;
    await file.save(destination: target, name: name, expectedHash: await digestOf(data), flat: true,
      active: () => true, onSaved: (saved) async { result = saved; });
    return result;
  }

  test('A received file lands in the chosen folder itself, never over another one', () async {
    final slash = Platform.pathSeparator;
    final mine = await File('${root.path}${slash}raport.pdf').writeAsBytes([9, 9]);
    await Directory('${root.path}${slash}raport (2).pdf').create();
    final small = Uint8List.fromList([1, 2, 3]);
    final large = Uint8List(IncomingFile.memoryThreshold + 5)..fillRange(0, 9, 7);
    // Small files come from memory, large ones from the staging file.
    expect((await saveFlat('raport.pdf', small)).path, '${root.path}${slash}raport (3).pdf');
    final second = await saveFlat('raport.pdf', large);
    expect(second.path, '${root.path}${slash}raport (4).pdf');
    expect(await second.readAsBytes(), large);
    expect(await mine.readAsBytes(), [9, 9]);
    await saveFlat('.gitignore', small);
    await saveFlat('.gitignore', small);
    await saveFlat('LICENSE', small);
    await saveFlat('LICENSE', small);
    await saveFlat('kopia.tar.gz', small, folder: Directory('${root.path}$slash'));
    expect(await names(), ['.gitignore', '.gitignore (2)', 'LICENSE', 'LICENSE (2)', 'kopia.tar.gz',
      'raport (2).pdf', 'raport (3).pdf', 'raport (4).pdf', 'raport.pdf']..sort());
  });

  // An iPhone keeps unfinished files where the Files app does not show them.
  test('A file goes from a staging folder elsewhere straight into the chosen one', () async {
    final slash = Platform.pathSeparator;
    final parts = await Directory('${root.path}${slash}parts').create();
    final chosen = await Directory('${root.path}${slash}chosen').create();
    final small = Uint8List.fromList([1, 2, 3]);
    final large = Uint8List(IncomingFile.memoryThreshold + 5)..fillRange(0, 9, 7);
    final first = await saveFlat('IMG_1.HEIC', small, folder: chosen, staging: parts);
    expect(first.path, '${chosen.path}${slash}IMG_1.HEIC');
    expect(await first.readAsBytes(), small);
    final second = await saveFlat('IMG_1.HEIC', large, folder: chosen, staging: parts);
    expect(second.path, '${chosen.path}${slash}IMG_1 (2).HEIC');
    expect(await second.readAsBytes(), large);
    expect(await parts.list().isEmpty, isTrue);

    // A session that ends while saving leaves nothing in either folder.
    final digest = await digestOf(small);
    var saved = 0;
    for (var allowed = 0; saved == 0; allowed++) {
      expect(allowed, lessThan(20));
      final file = IncomingFile(small.length, staging: parts)..append(0, small);
      var asked = 0;
      try {
        await file.save(destination: chosen, name: 'IMG_2.HEIC', expectedHash: digest, flat: true,
          active: () => asked++ < allowed, onSaved: (_) async => saved++);
      } on FormatException { /* Cancelled. */ }
      expect(await parts.list().isEmpty, isTrue);
      expect(await chosen.list().length, 2 + saved);
    }

    // Every name is taken: a folder of its own, but inside the chosen one.
    for (var i = 1; i < 1000; i++) {
      await File('${chosen.path}$slash${i == 1 ? 'a.txt' : 'a ($i).txt'}').create();
    }
    final last = await saveFlat('a.txt', small, folder: chosen, staging: parts);
    expect(last.path, endsWith('${slash}a.txt'));
    expect(last.parent.parent.path, chosen.path);
    expect(await last.readAsBytes(), small);
    expect(await parts.list().isEmpty, isTrue);
  });

  test('A session that ends while saving leaves the folder as it was', () async {
    final mine = await File('${root.path}${Platform.pathSeparator}a.txt').writeAsBytes([9]);
    final data = Uint8List.fromList([1, 2, 3]);
    final digest = await digestOf(data);
    var saved = 0;
    for (var allowed = 0; saved == 0; allowed++) {
      expect(allowed, lessThan(20));
      final file = IncomingFile(data.length)..append(0, data);
      var asked = 0;
      try {
        await file.save(destination: root, name: 'a.txt', expectedHash: digest, flat: true,
          active: () => asked++ < allowed, onSaved: (_) async => saved++);
      } on FormatException {
        // Cancelled between the checks and the final name.
      }
      expect(await names(), saved == 0 ? ['a.txt'] : ['a (2).txt', 'a.txt']);
      expect(await mine.readAsBytes(), [9]);
    }
  });

  test('A file that another program put under the reserved name is kept', () async {
    final data = Uint8List.fromList([1, 2, 3]);
    final digest = await digestOf(data);
    final taken = File('${root.path}${Platform.pathSeparator}a.txt');
    // First the session goes on, then it ends at that moment.
    for (final goesOn in [true, false]) {
      final file = IncomingFile(data.length)..append(0, data);
      File? result;
      try {
        await file.save(destination: root, name: 'a.txt', expectedHash: digest, flat: true, active: () {
          if (!taken.existsSync()) return true;
          if (taken.lengthSync() == 0) taken.writeAsBytesSync([9, 9]);
          return goesOn;
        }, onSaved: (saved) async => result = saved);
      } on FormatException { /* Cancelled. */ }
      expect(await taken.readAsBytes(), [9, 9]);
      expect(await names(), goesOn ? ['a (2).txt', 'a.txt'] : ['a.txt']);
      if (goesOn) expect(await result!.readAsBytes(), data);
      for (final name in await names()) {
        await File('${root.path}${Platform.pathSeparator}$name').delete();
      }
    }
  });

  test('A continued download lands in the chosen folder too', () async {
    const size = resumeMinimumBytes + 2 * chunkBytes;
    final data = Uint8List(size)..fillRange(100, 5000, 3);
    final first = IncomingFile(size, staging: root);
    for (var at = 0; at < resumeMinimumBytes; at += chunkBytes) {
      await first.appendChunk(at, Uint8List.sublistView(data, at, at + chunkBytes));
    }
    final part = await first.keep();
    final next = IncomingFile(size, resume: File(part!));
    expect(await next.restore(), resumeMinimumBytes);
    for (var at = resumeMinimumBytes; at < size; at += chunkBytes) {
      await next.appendChunk(at, Uint8List.sublistView(data, at, at + chunkBytes));
    }
    late File result;
    await next.save(destination: root, name: 'film.mkv', expectedHash: await digestOf(data), flat: true,
      active: () => true, onSaved: (saved) async { result = saved; });
    expect(await names(), ['film.mkv']);
    expect(await result.readAsBytes(), data);
  });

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
