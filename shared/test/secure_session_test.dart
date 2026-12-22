import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

// The shared session code: approval (also by QR proof) and frames. Same test
// on Windows and Android.
Future<(SecureSession, SecureSession)> _pair() async {
  final toA = StreamController<String>(), toB = StreamController<String>();
  final fromB = StreamIterator(toA.stream), fromA = StreamIterator(toB.stream);
  Future<String?> read(StreamIterator<String> lines) async => await lines.moveNext() ? lines.current : null;
  final keys = await Future.wait([
    exchangeKeys(initiator: true, nextLine: () => read(fromB), sendLine: toB.add, active: () => true),
    exchangeKeys(initiator: false, nextLine: () => read(fromA), sendLine: toA.add, active: () => true),
  ]);
  return (await SecureSession.start(keys[0]!, initiator: true), await SecureSession.start(keys[1]!, initiator: false));
}

Future<List<TransferFrame>> _frames(List<int> bytes) => transferFrames(Stream.value(bytes)).toList();

TransferFrame _line(String text) => TransferFrame(Uint8List.fromList(utf8.encode(text)), false);

void main() {
  test('Messages and binary chunks arrive intact and in order', () async {
    final (a, b) = await _pair();
    final first = await _frames(await a.seal({'type': 'offer', 'name': 'zdjęcie.jpg'}, binaryChunks: true));
    final chunk = await _frames(await a.seal({'type': 'chunk', 'offset': 0, 'data': List<int>.filled(1000, 7)}, binaryChunks: true));
    expect(first.single.binary, isFalse);
    expect(chunk.single.binary, isTrue);
    expect((await b.open(first.single))['name'], 'zdjęcie.jpg');
    final opened = await b.open(chunk.single);
    expect(opened['type'], 'chunk');
    expect((opened['data'] as List<int>).length, 1000);
  });

  test('A replayed, reordered or reflected frame is rejected', () async {
    final (a, b) = await _pair();
    final one = (await _frames(await a.seal({'type': 'wait'}, binaryChunks: false))).single;
    final two = (await _frames(await a.seal({'type': 'wait'}, binaryChunks: false))).single;
    // Reordered: the second frame first.
    await expectLater(b.open(two), throwsA(anything));
    final (c, d) = await _pair();
    final first = (await _frames(await c.seal({'type': 'wait'}, binaryChunks: false))).single;
    expect((await d.open(first))['type'], 'wait');
    // Replayed: the same frame again.
    await expectLater(d.open(first), throwsA(anything));
    // Reflected: a device's own frame sent back to it.
    final own = (await _frames(await d.seal({'type': 'wait'}, binaryChunks: false))).single;
    await expectLater(d.open(own), throwsA(anything));
    expect(one.binary, isFalse);
  });

  test('Approval: plain, by QR proof, and rejected when forged or expired', () async {
    final (a, b) = await _pair();
    final plain = await b.readApproval(_line(await a.approvalLine()));
    expect(plain.viaQr, isFalse);
    final token = List<int>.generate(16, (i) => i);
    final qr = await a.readApproval(_line(await b.approvalLine(qrToken: token)), qrTokens: [token]);
    expect(qr.viaQr, isTrue);
    expect(qr.qrToken, token);
    await expectLater(a.readApproval(_line(await b.approvalLine(qrToken: token)), qrTokens: [List<int>.filled(16, 9)]),
        throwsA(isA<FormatException>().having((e) => e.message, 'message', 'QR expired')));
    // An approval from another session is not accepted.
    final (c, _) = await _pair();
    await expectLater(b.readApproval(_line(await c.approvalLine())),
        throwsA(isA<FormatException>().having((e) => e.message, 'message', 'Invalid approval')));
  });

  test('QR codes carry the address, the key and a one-time token', () {
    final key = List<int>.generate(32, (i) => i), token = List<int>.generate(16, (i) => 200 + i);
    final text = pairingQrText('192.168.1.20', key: key, token: token)!;
    expect(text, startsWith('most://connect/192.168.1.20?k='));
    final code = parsePairingQr(text)!;
    expect(code.address, '192.168.1.20');
    expect(code.key, key);
    expect(code.token, token);
    expect(code.verifiable, isTrue);
    // The older form still connects, with the code comparison.
    final legacy = parsePairingQr('most://connect/10.0.0.5')!;
    expect(legacy.verifiable, isFalse);
    for (final bad in [
      'most://connect/8.8.8.8', 'https://example.com', 'most://connect/192.168.1.20?k=AAAA',
      'most://connect/192.168.1.20?k=${base64Url.encode(key)}', '$text&x=1',
      'most://connect/192.168.1.20?k=${base64Url.encode(key)}&t=${base64Url.encode(key)}',
    ]) {
      expect(parsePairingQr(bad), isNull, reason: bad);
    }
    expect(pairingQrText('8.8.8.8'), isNull);
  });

  test('A QR token lasts 10 minutes and one connection', () {
    final tokens = PairingTokens();
    final start = DateTime(2026, 12, 18, 20);
    final first = tokens.current(start);
    expect(tokens.current(start.add(const Duration(minutes: 7))), first);
    expect(tokens.refreshIn(start.add(const Duration(minutes: 7))), const Duration(minutes: 1));
    // The screen shows a new code after 8 minutes; the old one, perhaps just
    // scanned, still works until its 10 minutes are over.
    final shown = tokens.current(start.add(const Duration(minutes: 9)));
    expect(shown, isNot(first));
    expect(tokens.valid(start.add(const Duration(minutes: 9))), [first, shown]);
    expect(tokens.valid(start.add(const Duration(minutes: 11))), [shown]);
    // After use, the next code gets its own full time on screen.
    tokens.consume(shown);
    tokens.current(start.add(const Duration(minutes: 11)));
    expect(tokens.refreshIn(start.add(const Duration(minutes: 11))), PairingTokens.shownFor);
  });

  test('A used QR token is gone', () {
    final tokens = PairingTokens();
    final start = DateTime(2026, 12, 18, 20);
    final first = tokens.current(start);
    expect(tokens.valid(start.add(const Duration(minutes: 11))), isEmpty);
    final second = tokens.current(start.add(const Duration(minutes: 11)));
    expect(second, isNot(first));
    tokens.consume(second);
    expect(tokens.valid(start.add(const Duration(minutes: 11))), isEmpty);
  });
}
