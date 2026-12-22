import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

void main() {
  test('Native binary frames interoperate with Dart AES-GCM both ways', () async {
    final dart = AesGcm.with256bits();
    final key = await dart.newSecretKey();
    final fast = BinaryCipher(key);
    final data = Uint8List(binaryChunkBytes + 8)..last = 123;
    final aad = [1, 2, 3];
    final packet = await fast.packet(data, aad);
    final body = (await transferFrames(Stream.value(packet)).single).data;
    final box = SecretBox.fromConcatenation(body, nonceLength: 12, macLength: 16);
    expect(await dart.decrypt(box, secretKey: key, aad: aad), orderedEquals(data));
    final old = await dart.encrypt(data, secretKey: key, aad: aad);
    final bytes = Uint8List.fromList(old.concatenation());
    expect(await fast.open(bytes, aad), orderedEquals(data));
    await expectLater(fast.open(bytes, [1, 2, 4]), throwsA(anything));
    bytes.last ^= 1;
    await expectLater(fast.open(bytes, aad), throwsA(anything));
  });

  test('Mixed text and binary frames survive every TCP split boundary', () async {
    final body = List.generate(73, (i) => i % 11);
    final wire = [65, 10, 0, 0, 0, 0, body.length, ...body, 66, 10];
    for (var split = 0; split <= wire.length; split++) {
      final frames = await transferFrames(Stream.fromIterable([
        wire.sublist(0, split), wire.sublist(split),
      ])).toList();
      expect(frames, hasLength(3));
      expect(frames.first.text, 'A');
      expect(frames[1].binary, isTrue);
      expect(frames[1].data, orderedEquals(body));
      expect(() => frames[1].text, throwsFormatException);
      expect(frames.last.text, 'B');
    }
  });

  test('Rejects partial, empty and oversized binary frames', () async {
    for (final data in [
      [0], [0, 0, 0], [0, 0, 0, 0, 36], [0, 0, 0, 0, 37, 10],
      [0, 0, 1, 0, 37], [0, 255, 255, 255, 255],
    ]) {
      await expectLater(transferFrames(Stream.value(data)).toList(), throwsFormatException);
    }
  });

  test('A full 64 KiB chunk requires explicit agreement', () async {
    final data = Uint8List(binaryChunkBytes);
    final legacy = IncomingFile(data.length);
    await expectLater(legacy.appendChunk(0, data), throwsFormatException);
    final modern = IncomingFile(data.length, binary: true);
    await expectLater(modern.appendChunk(0, Uint8List(binaryChunkBytes + 1)), throwsFormatException);
    await modern.appendChunk(0, data);
    expect(modern.length, binaryChunkBytes);
    await expectLater(modern.appendChunk(0, data), throwsFormatException);
  });
}
