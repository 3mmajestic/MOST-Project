import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

// Version 2 key exchange: a commitment fixes the initiator's key before the
// responder's key is known. Same test on Windows and Android.
class _Pipe {
  final toInitiator = StreamController<String>();
  final toResponder = StreamController<String>();
  late final fromResponder = StreamIterator(toInitiator.stream);
  late final fromInitiator = StreamIterator(toResponder.stream);

  Future<String?> read(StreamIterator<String> lines) async => await lines.moveNext() ? lines.current : null;
}

Future<HandshakeKeys?> _side(bool initiator, _Pipe pipe, {Duration timeout = const Duration(seconds: 5)}) =>
    exchangeKeys(
      initiator: initiator,
      nextLine: () => pipe.read(initiator ? pipe.fromResponder : pipe.fromInitiator),
      sendLine: initiator ? pipe.toResponder.add : pipe.toInitiator.add,
      active: () => true,
      stepTimeout: timeout,
    );

void main() {
  test('Both sides derive the same code and transcript', () async {
    final pipe = _Pipe();
    final results = await Future.wait([_side(true, pipe), _side(false, pipe)]);
    final a = results[0]!, b = results[1]!;
    expect(a.code, hasLength(16));
    expect(a.code, b.code);
    expect(a.transcript, b.transcript);
    expect(await a.shared.extractBytes(), await b.shared.extractBytes());
    expect(utf8.decode(a.transcript.take(17).toList()), 'MOST-handshake-v3');
  });

  test('Every connection gets a new code', () async {
    final first = _Pipe(), second = _Pipe();
    final one = await Future.wait([_side(true, first), _side(false, first)]);
    final two = await Future.wait([_side(true, second), _side(false, second)]);
    expect(one[0]!.code, isNot(two[0]!.code));
  });

  test('A key that does not match the commitment is rejected', () async {
    final pipe = _Pipe();
    final responder = _side(false, pipe);
    // A man in the middle commits to one key, then reveals another one.
    final committed = await (await X25519().newKeyPair()).extractPublicKey();
    final revealed = await (await X25519().newKeyPair()).extractPublicKey();
    pipe.toResponder.add('$handshakeCommitPrefix${base64Encode(await keyCommitment(committed.bytes))}');
    final key = await pipe.read(pipe.fromResponder);
    expect(key, startsWith(handshakeKeyPrefix));
    pipe.toResponder.add('$handshakeKeyPrefix${base64Encode(revealed.bytes)}');
    await expectLater(responder, throwsA(isA<FormatException>()
        .having((e) => e.message, 'message', 'Invalid commitment')));
  });

  test('A version 1 peer is told apart from a broken one', () async {
    final legacyKey = base64Encode((await (await X25519().newKeyPair()).extractPublicKey()).bytes);
    // Old initiator: sends its bare key at once.
    final asResponder = _Pipe();
    final responder = _side(false, asResponder);
    asResponder.toResponder.add(legacyKey);
    await expectLater(responder, throwsA(isA<FormatException>().having((e) => e.message, 'message', 'Old peer')));
    // Old responder: also sends its bare key at once.
    final asInitiator = _Pipe();
    final initiator = _side(true, asInitiator);
    asInitiator.toInitiator.add(legacyKey);
    await expectLater(initiator, throwsA(isA<FormatException>().having((e) => e.message, 'message', 'Old peer')));
    // Version 2 lines (0.1.24 – 0.1.26, 0.3.26 – 0.3.28) are an older peer too.
    expect(() => parseHandshakeLine('MOST2-key $legacyKey', handshakeKeyPrefix),
        throwsA(isA<FormatException>().having((e) => e.message, 'message', 'Old peer')));
    // Anything else is a protocol error.
    expect(() => parseHandshakeLine('hello', handshakeKeyPrefix),
        throwsA(isA<FormatException>().having((e) => e.message, 'message', 'Invalid handshake')));
    expect(() => parseHandshakeLine('MOST3-key AAAA', handshakeKeyPrefix),
        throwsA(isA<FormatException>().having((e) => e.message, 'message', 'Invalid public key')));
  });

  test('A silent peer cannot hold the connection', () async {
    final pipe = _Pipe();
    await expectLater(_side(false, pipe, timeout: const Duration(milliseconds: 200)),
        throwsA(isA<FormatException>().having((e) => e.message, 'message', 'Handshake timeout')));
  });

  test('Only local network addresses may connect', () {
    for (final ok in ['127.0.0.1', '10.1.2.3', '172.16.0.9', '172.31.255.1', '192.168.1.20',
        '169.254.10.10', '100.64.0.1', '100.127.255.254', 'fe80::1', 'fd12:3456::1', '::1']) {
      expect(localNetworkAddress(InternetAddress(ok)), isTrue, reason: ok);
    }
    for (final bad in ['8.8.8.8', '172.32.0.1', '172.15.255.255', '192.169.0.1', '100.128.0.1',
        '11.0.0.1', '2001:4860:4860::8888']) {
      expect(localNetworkAddress(InternetAddress(bad)), isFalse, reason: bad);
    }
  });

  test('Discovery replies are limited per address', () {
    final limiter = ReplyLimiter();
    final now = DateTime(2026);
    expect(limiter.allow('192.168.1.5', now), isTrue);
    expect(limiter.allow('192.168.1.5', now.add(const Duration(milliseconds: 300))), isFalse);
    expect(limiter.allow('192.168.1.6', now), isTrue);
    expect(limiter.allow('192.168.1.5', now.add(const Duration(seconds: 2))), isTrue);
  });

  test('Files that can run code need a separate confirmation', () {
    for (final name in ['setup.EXE', 'invoice.pdf.exe', 'page.html', 'icon.svg', 'macro.xlsm',
        'link.url', 'shortcut.lnk', 'cert.cer', 'script.ps1', 'app.apk']) {
      expect(reviewExtension(name), isNotNull, reason: name);
    }
    for (final name in ['photo.jpg', 'notes.txt', 'data.bin', 'movie.mp4', 'archive.zip', 'README']) {
      expect(reviewExtension(name), isNull, reason: name);
    }
  });
}

