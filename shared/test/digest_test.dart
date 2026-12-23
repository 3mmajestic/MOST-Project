import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

// The digest must stay bit-for-bit identical to the Dart SHA-256 used by
// older versions: the value travels in the offer and is checked by peers.
// Inputs of at least FileDigest.backgroundBytes are hashed on an isolate.
Future<String> dartDigest(List<int> data) async =>
    base64Encode((await Sha256().hash(data)).bytes);

Future<String> fileDigest(List<int> data, List<int> splits, {bool fast = false}) async {
  final digest = FileDigest(size: data.length, fast: fast);
  var offset = 0, i = 0;
  while (offset < data.length) {
    final size = min(splits[i++ % splits.length], data.length - offset);
    await digest.add(Uint8List.fromList(data.sublist(offset, offset + size)));
    offset += size;
  }
  return digest.base64();
}

Future<bool> brokenLibrary() async => false;

void main() {
  test('Transfers use the native digest, and Dart takes over without it', () async {
    final data = Uint8List.fromList(List.generate(FileDigest.backgroundBytes + 5, (i) => (i * 11) & 255));
    final expected = await dartDigest(data);
    for (final (digest, isNative) in [
      (FileDigest(size: data.length, fast: true), true),
      (FileDigest(size: data.length, fast: true, probe: brokenLibrary), false),
      (FileDigest(size: data.length), false),
    ]) {
      expect(await digest.isNative, isNative);
      await digest.add(data);
      expect(await digest.base64(), expected);
    }
  });

  test('Abandoning a digest with a full queue releases the waiting writer', () async {
    for (final probe in [nativeDigestWorks, brokenLibrary]) {
      final digest = FileDigest(size: FileDigest.window * 4, fast: true, probe: probe);
      await digest.isNative;
      var released = false;
      final waiting = digest.add(Uint8List(FileDigest.window * 4)).then((_) => released = true);
      await Future<void>.value();
      expect(released, isFalse);
      digest.abandon();
      await waiting.timeout(const Duration(seconds: 5));
      await digest.add(Uint8List(1));
    }
  });

  test('Known SHA-256 vectors', () async {
    expect(await fileDigest(const [], const [1]),
        '47DEQpj8HBSa+/TImW+5JCeuQeRkm5NMpJWZG3hSuFU=');
    expect(await fileDigest(utf8.encode('abc'), const [1]),
        'ungWv48Bz+pBQUDeXa4iI7ADYaOWF3qctBD/YfIAFa0=');
  });

  test('Inline and background digests match the Dart digest for any chunk split', () async {
    final random = Random(45873);
    final data = Uint8List.fromList(List.generate(3 * 1024 * 1024 + 7, (_) => random.nextInt(256)));
    final expected = await dartDigest(data);
    for (final splits in const [
      [65536], [16384], [1], [65537, 3, 4096], [1048576, 13],
    ]) {
      final input = splits.first == 1 ? data.sublist(0, 70000) : data;
      final reference = splits.first == 1 ? await dartDigest(input) : expected;
      expect(await fileDigest(input, splits), reference, reason: 'splits $splits');
    }
  });

  test('The native digest of transfers equals the Dart digest for any size and split', () async {
    final random = Random(45875);
    final data = Uint8List.fromList(List.generate(2 * 1024 * 1024 + 4097, (_) => random.nextInt(256)));
    for (final size in [FileDigest.backgroundBytes, FileDigest.backgroundBytes + 1, data.length]) {
      final input = Uint8List.sublistView(data, 0, size);
      final expected = await dartDigest(input);
      for (final splits in const [[65536], [4096], [4095, 1, 4097], [65537, 3], [1048576, 13]]) {
        expect(await fileDigest(input, splits, fast: true), expected, reason: 'size $size, splits $splits');
      }
    }
  });

  test('The native digest covers a view into a larger buffer only', () async {
    final whole = Uint8List.fromList(List.generate(FileDigest.backgroundBytes + 16, (i) => (i * 7) & 255));
    final view = Uint8List.sublistView(whole, 8, whole.length - 8);
    final digest = FileDigest(size: view.length, fast: true);
    await digest.add(view);
    expect(await digest.base64(), await dartDigest(view));
  });

  test('HashBlock hands out the same bytes as the list it wraps', () {
    final data = Uint8List.fromList(List.generate(10000, (i) => (i * 13) & 255));
    final block = HashBlock(data);
    expect(block, data);
    for (final offset in [0, 1, 4096, 9999, 10000, 10001]) {
      final part = block.skip(offset).take(4096);
      expect(part, isA<Uint8List>(), reason: 'copied as a block, not byte by byte');
      expect(part, data.skip(offset).take(4096));
    }
    expect(() => block[0] = 1, throwsUnsupportedError);
  });

  test('More data than the queue window keeps a bounded queue and the same result', () async {
    final block = Uint8List.fromList(List.generate(65536, (i) => (i * 31) % 251));
    final digest = FileDigest(size: FileDigest.window * 3, fast: true);
    final reference = Sha256().newHashSink();
    final count = (FileDigest.window * 3) ~/ block.length + 5;
    for (var i = 0; i < count; i++) {
      await digest.add(block);
      reference.add(block);
    }
    reference.close();
    expect(await digest.base64(), base64Encode((await reference.hash()).bytes));
  });

  test('An abandoned or finished digest ignores late data without throwing', () async {
    for (final size in [1000, FileDigest.backgroundBytes]) {
      final digest = FileDigest(size: size, fast: true);
      await digest.add(Uint8List(1000));
      digest.abandon();
      digest.abandon();
      await digest.add(Uint8List(1));
    }
    final done = FileDigest();
    await done.add(utf8.encode('abc'));
    expect(await done.base64(), 'ungWv48Bz+pBQUDeXa4iI7ADYaOWF3qctBD/YfIAFa0=');
    await done.add(Uint8List(5));
    done.abandon();
  });

  test('Received file is verified with the background digest and saved intact', () async {
    final root = await Directory.systemTemp.createTemp('most-digest-test-');
    try {
      final random = Random(45874);
      final data = Uint8List.fromList(List.generate(5 * 1024 * 1024 + 11, (_) => random.nextInt(256)));
      final file = File('${root.path}${Platform.pathSeparator}input.bin');
      await file.writeAsBytes(data, flush: true);
      final incoming = IncomingFile(data.length, staging: root);
      var offset = 0;
      while (offset < data.length) {
        final end = min(offset + chunkBytes, data.length);
        await incoming.appendChunk(offset, Uint8List.sublistView(data, offset, end));
        offset = end;
      }
      final expected = await dartDigest(data);
      String? saved;
      await incoming.save(destination: root, name: 'copy.bin', expectedHash: expected,
          active: () => true, onSaved: (f) async => saved = f.path);
      expect(saved, isNotNull);
      expect(await dartDigest(await File(saved!).readAsBytes()), expected);
    } finally {
      await root.delete(recursive: true);
    }
  });
}
