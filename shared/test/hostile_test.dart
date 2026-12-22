import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

import 'attacker.dart';

// Whatever arrives from the network or a damaged preference must be refused
// in a controlled way: a FormatException or null, never another error.
void main() {
  test('Random bytes never break the frame reader', () async {
    for (var round = 0; round < 400; round++) {
      final bytes = randomBytes(hostileRandom.nextInt(3000));
      if (bytes.isNotEmpty && round.isEven) bytes[0] = 0;
      final packets = <List<int>>[];
      for (var i = 0; i < bytes.length;) {
        final n = 1 + hostileRandom.nextInt(200);
        packets.add(bytes.sublist(i, i + n > bytes.length ? bytes.length : i + n));
        i += n;
      }
      try {
        await for (final frame in transferFrames(Stream.fromIterable(packets))) {
          expect(frame.data.length, lessThanOrEqualTo(70000));
        }
      } on FormatException {
        // Refused.
      }
    }
  });

  test('A frame is read the same however the network splits it', () async {
    final line = utf8.encode('${base64Encode(randomBytes(900))}\n');
    final body = randomBytes(500);
    final binary = Uint8List(5 + body.length)..setRange(5, 5 + body.length, body);
    ByteData.sublistView(binary).setUint32(1, body.length);
    final all = [...line, ...binary, ...line];
    for (final size in [1, 2, 3, 7, 64, 501, all.length]) {
      final packets = [for (var i = 0; i < all.length; i += size)
        all.sublist(i, i + size > all.length ? all.length : i + size)];
      final frames = await transferFrames(Stream.fromIterable(packets)).toList();
      expect(frames.map((f) => f.binary), [false, true, false], reason: 'packets of $size');
      expect(frames[1].data, body);
      expect(frames[2].data, line.sublist(0, line.length - 1));
    }
  });

  test('Random text is no QR code, trusted device or list of files', () {
    for (var round = 0; round < 500; round++) {
      final junk = String.fromCharCodes(randomBytes(hostileRandom.nextInt(200)));
      expect(parsePairingQr(junk), isNull);
      expect(parsePairingQr('most://connect/192.168.1.2?$junk'), isNull);
      expect(TrustedDevice.decode(junk), isNull);
      expect(parseManifest([[junk, 1], junk, null], 3, junk, 1), isEmpty);
    }
    for (final row in ['null', '[]', '{}', '{"key":1}', '{"key":"AAAA","name":"a"}', '"text"', '7']) {
      expect(TrustedDevice.decode(row), isNull, reason: row);
    }
  });

  test('A changed bit anywhere in a frame is noticed', () async {
    final keys = await _keys();
    final sender = await SecureSession.start(keys.$1, initiator: true);
    final sealed = await sender.seal({'type': 'offer', 'name': 'a'}, binaryChunks: false);
    final box = base64Decode(utf8.decode(sealed).trim());
    // The receiving end is opened again for every try: a session that saw a
    // false frame is over.
    Future<Map<String, dynamic>> open(List<int> bytes) async =>
        (await SecureSession.start(keys.$2, initiator: false))
            .open(TransferFrame(Uint8List.fromList(utf8.encode(base64Encode(bytes))), false));
    for (var i = 0; i < box.length; i++) {
      final changed = Uint8List.fromList(box);
      changed[i] ^= 1 << hostileRandom.nextInt(8);
      await expectLater(open(changed), throwsA(anything), reason: 'byte $i');
    }
    expect((await open(box))['name'], 'a');
  });
}

Future<(HandshakeKeys, HandshakeKeys)> _keys() async {
  final toA = StreamController<String>(), toB = StreamController<String>();
  final fromB = StreamIterator(toA.stream), fromA = StreamIterator(toB.stream);
  Future<String?> read(StreamIterator<String> lines) async => await lines.moveNext() ? lines.current : null;
  final keys = await Future.wait([
    exchangeKeys(initiator: true, nextLine: () => read(fromB), sendLine: toB.add, active: () => true),
    exchangeKeys(initiator: false, nextLine: () => read(fromA), sendLine: toA.add, active: () => true),
  ]);
  return (keys[0]!, keys[1]!);
}
