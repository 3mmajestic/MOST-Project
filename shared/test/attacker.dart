// Not a test itself: a hostile device for hostile_app_test.dart of each app.
// It speaks the real protocol (keys, identity, approval, encrypted frames),
// so what it sends passes every signature and reaches the message handling.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

class Attacker {
  Attacker._(this.socket, this._frames, this.secure);
  final Socket socket;
  final StreamIterator<TransferFrame> _frames;
  final SecureSession secure;

  static Future<Attacker> connect(Socket socket) async {
    // The victim closes on purpose here: that is no error of the test.
    socket.done.ignore();
    final frames = StreamIterator(transferFrames(socket));
    Future<String?> nextLine() async => await frames.moveNext() ? frames.current.text : null;
    final keys = (await exchangeKeys(initiator: true, nextLine: nextLine, sendLine: socket.writeln, active: () => true))!;
    final secure = await SecureSession.start(keys, initiator: true);
    await exchangeIdentity(initiator: true, shared: keys.shared, transcript: keys.transcript,
        own: await DeviceIdentity.fromSeed(List<int>.filled(32, 66)), nextLine: nextLine,
        sendLine: socket.writeln, active: () => true);
    socket.writeln(await secure.approvalLine());
    if (!await frames.moveNext()) throw StateError('not approved');
    await secure.readApproval(frames.current);
    return Attacker._(socket, frames, secure);
  }

  Future<List<int>> send(Map<String, dynamic> message) async {
    final bytes = await secure.seal(message, binaryChunks: false);
    await raw(bytes);
    return bytes;
  }

  Future<void> raw(List<int> bytes) async {
    socket.add(bytes);
    try {
      await socket.flush();
    } catch (_) {
      // The victim already closed the connection.
    }
  }

  Future<Map<String, dynamic>> read() async {
    if (!await _frames.moveNext()) throw StateError('closed');
    return secure.open(_frames.current);
  }

  void close() => socket.destroy();
}

Future<void> until(String what, MostHomeState victim, bool Function() ready) async {
  final watch = Stopwatch()..start();
  while (!ready()) {
    if (watch.elapsed > const Duration(seconds: 15)) {
      fail('$what: ${victim.connectionStatus} / ${victim.transferPhase} / ${victim.transferStatus}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

// A verified session between [victim] and a hostile device.
Future<Attacker> attack(MostHomeState victim) async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final accepted = server.first;
  final socket = await Socket.connect(server.address, server.port);
  victim.attachConnection(await accepted, initiator: false);
  await server.close();
  final attacker = Attacker.connect(socket);
  await until('code', victim, () => victim.verificationCode != null && victim.approveSession != null);
  await victim.approveSession!();
  final ready = await attacker;
  await until('session', victim, () => victim.verified && victim.sendFrame != null);
  return ready;
}

Future<String> _sha(List<int> bytes) async => base64Encode((await Sha256().hash(bytes)).bytes);

Future<List<String>> _files(Directory folder) async {
  for (var attempt = 0; ; attempt++) {
    try {
      return [await for (final e in folder.list(recursive: true)) if (e is File) e.path];
    } on FileSystemException {
      // The app is deleting a partial file right now.
      if (attempt == 20) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
  }
}

// Every hostile message must end the session and leave no file behind,
// neither in [target] nor beside it. [target] is where the app saves.
Future<void> hostileScenarios(MostHomeState victim, Directory target) async {
  final around = target.parent;
  final empty = await _sha(const []);
  Map<String, dynamic> offer(Object? name, Object? size, {Object? hash, Map<String, dynamic> more = const {}}) =>
      {'type': 'offer', 'name': name, 'size': size, 'hash': hash ?? empty, 'repeat': true, ...more};

  Future<void> expectClean(String what) async {
    final watch = Stopwatch()..start();
    var left = await _files(around);
    while (left.isNotEmpty && watch.elapsed < const Duration(seconds: 5)) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
      left = await _files(around);
    }
    expect(left, isEmpty, reason: what);
  }

  final messages = <String, Map<String, dynamic>>{
    'no type': {},
    'type is a number': {'type': 42},
    'unknown type': {'type': 'format-disk'},
    'path in the name': offer('../../evil.txt', 1),
    'Windows path in the name': offer(r'..\..\evil.txt', 1),
    'absolute path': offer('/tmp/evil.txt', 1),
    'reserved name': offer('CON', 1),
    'alternate stream': offer('a.txt:evil.exe', 1),
    'control characters in the name': offer('a\u0000b.txt', 1),
    'direction marks in the name': offer('faktura\u202efdp.exe', 1),
    'empty name': offer('', 1),
    'name is a list': offer(['a'], 1),
    'negative size': offer('a.txt', -1),
    'huge size': offer('a.txt', 0x7fffffffffffffff),
    'size is text': offer('a.txt', '1'),
    'short hash': offer('a.txt', 1, hash: base64Encode([1, 2, 3])),
    'hash is not Base64': offer('a.txt', 1, hash: '???'),
    'chunk without an offer': {'type': 'chunk', 'offset': 0, 'data': 'AAAA'},
    'end without an offer': {'type': 'end'},
    'accept without an offer': {'type': 'accept', 'from': 0},
    'complete without an offer': {'type': 'complete'},
    'text is missing': {'type': 'text'},
    'text is too long': {'type': 'text', 'text': 'x' * (maxSharedTextBytes + 1)},
  };
  for (final MapEntry(key: what, value: message) in messages.entries) {
    final attacker = await attack(victim);
    await attacker.send(message);
    await until(what, victim, () => victim.connection == null);
    expect(victim.incomingName, isNull, reason: what);
    expect(victim.incomingText, isNull, reason: what);
    await expectClean(what);
    attacker.close();
  }

  // The user accepted a file; then its data misbehaves.
  final content = Uint8List.fromList(List<int>.generate(100000, (i) => (i * 7 + (i >> 8)) & 255));
  final hash = await _sha(content);
  String part(int from, int to) => base64Encode(content.sublist(from, to));
  Future<Attacker> receiving() async {
    final attacker = await attack(victim);
    await attacker.send(offer('raport.bin', content.length, hash: hash));
    await until('offer', victim, () => victim.transferPhase == 'incoming');
    unawaited(victim.answerOffer(true));
    expect((await attacker.read())['type'], 'accept');
    return attacker;
  }
  Map<String, dynamic> chunk(int from, int to) => {'type': 'chunk', 'offset': from, 'data': part(from, to)};
  final data = <String, Future<void> Function(Attacker)>{
    'a gap in the data': (a) async { await a.send(chunk(0, 1000)); await a.send(chunk(2000, 3000)); },
    'the same part twice': (a) async { await a.send(chunk(0, 1000)); await a.send(chunk(0, 1000)); },
    'offset is text': (a) => a.send({'type': 'chunk', 'offset': '0', 'data': part(0, 10)}),
    'negative offset': (a) => a.send({'type': 'chunk', 'offset': -1, 'data': part(0, 10)}),
    'data is not Base64': (a) => a.send({'type': 'chunk', 'offset': 0, 'data': '%%%'}),
    'an early end': (a) async { await a.send(chunk(0, 1000)); await a.send({'type': 'end'}); },
    'more data than offered': (a) async {
      for (var i = 0; i < content.length; i += 10000) {
        await a.send(chunk(i, i + 10000));
      }
      await a.send({'type': 'chunk', 'offset': content.length, 'data': 'AAAA'});
    },
    'other content than the hash': (a) async {
      for (var i = 0; i < content.length; i += 10000) {
        final bytes = Uint8List.fromList(content.sublist(i, i + 10000));
        if (i == 40000) bytes[5] ^= 1;
        await a.send({'type': 'chunk', 'offset': i, 'data': base64Encode(bytes)});
      }
      await a.send({'type': 'end'});
    },
    'a second offer in the middle': (a) => a.send(offer('b.txt', 1)),
    'a repeated frame': (a) async => a.raw(await a.send(chunk(0, 1000))),
    'random bytes instead of a frame': (a) => a.raw([...List<int>.generate(300, (i) => 1 + (i * 7) % 250), 10]),
    'an oversized binary frame': (a) => a.raw([0, 255, 255, 255, 255, 1, 2, 3]),
    'an endless line': (a) => a.raw(List<int>.filled(60000, 65)),
  };
  for (final MapEntry(key: what, value: act) in data.entries) {
    final attacker = await receiving();
    try {
      await act(attacker);
    } catch (_) {
      // Closed by the victim before everything was sent.
    }
    await until(what, victim, () => victim.connection == null);
    expect(victim.lastSavedPath, isNull, reason: what);
    await expectClean(what);
    attacker.close();
  }

  // After all that, an honest transfer still works.
  final honest = await receiving();
  for (var i = 0; i < content.length; i += 10000) {
    await honest.send(chunk(i, i + 10000));
  }
  await honest.send({'type': 'end'});
  expect((await honest.read())['type'], 'complete');
  expect(await File(victim.lastSavedPath!).readAsBytes(), content);
  honest.close();
  await until('end', victim, () => victim.connection == null);
}

// A busy Flit closes a new connection before saying anything. The one that
// called is told so; a silent caller is only an interrupted connection.
Future<void> refusalScenarios(MostHomeState app) async {
  // Closed while the app's first message is still unread, the system answers
  // with a reset instead of a clean end.
  for (final (initiator, reset) in [(true, false), (false, false), (true, true), (false, true)]) {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final accepted = server.first;
    final link = await Socket.connect(server.address, server.port);
    app.attachConnection(link, initiator: initiator);
    final other = await accepted;
    if (reset) await Future<void>.delayed(const Duration(milliseconds: 100));
    other.destroy();
    await server.close();
    await until('refused', app, () => app.connection == null);
    expect(app.connectionStatus, initiator ? startsWith('Drugie urządzenie nie przyjęło połączenia')
        : 'Połączenie zostało przerwane');
  }
}

// The other device leaves, here a friendly one. What it sent stays on screen
// until it is put away; everything else ends in words that fit.
Future<void> leavingScenarios(WidgetTester tester, MostHomeState app) async {
  const left = 'Druga strona zakończyła sesję';
  final done = find.byKey(const ValueKey('transfer-done'));
  // The first frame starts a change of pages, the second one is after it.
  Future<void> look() async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<Attacker> offers(String name, {bool older = false, Map<String, dynamic> more = const {}}) async {
    app.peers['ola'] = ('Laptop Oli', InternetAddress.loopbackIPv4.address, DateTime.now());
    final device = await attack(app);
    await device.send({'type': 'offer', 'name': name, 'size': 3, 'hash': await _sha([1, 2, 3]),
      if (!older) 'repeat': true, ...more});
    await until('offer', app, () => app.transferPhase == 'incoming');
    return device;
  }
  // The person here takes it with the button, and it is saved. [group]: with
  // everything that comes after it.
  Future<Attacker> gives(String name, {bool older = false, bool group = false, Map<String, dynamic> more = const {}}) async {
    final device = await offers(name, older: older, more: more);
    app.update(() {
      app.acceptGroup = group;
      app.showTransfer();
    });
    unawaited(app.answerOffer(true));
    expect((await device.read())['type'], 'accept');
    await device.send({'type': 'chunk', 'offset': 0, 'data': base64Encode([1, 2, 3])});
    await device.send({'type': 'end'});
    expect((await device.read())['type'], 'complete');
    await until('saved', app, () => app.transferPhase == 'done');
    await look();
    return device;
  }
  Future<void> leaves(Attacker device) async {
    device.close();
    await until('end', app, () => app.connection == null);
    app.peers.clear(); // its name is remembered, not looked up again
    await look();
  }
  void expectKept(String name) {
    expect(app.shownPage, 'transfer', reason: name);
    expect(app.connectionStatus, anyOf(left, 'Brak połączenia'), reason: name);
    expect(find.text('Od: Laptop Oli'), findsOneWidget, reason: name);
    expect(find.text(name), findsOneWidget);
    expect(find.descendant(of: done, matching: find.text('Gotowe')), findsOneWidget, reason: name);
    expect(find.textContaining('starszą wersję'), findsNothing, reason: name);
  }
  void expectGone(String why, [String status = left]) {
    expect(app.partedFrom, isNull, reason: why);
    expect((app.shownPage, app.transferPhase, app.connectionStatus), ('', 'idle', status), reason: why);
  }

  // An older version closes after each file, a new one when it is done.
  for (final older in [true, false]) {
    final device = await gives('zdjęcie $older.txt', older: older);
    expect(find.textContaining('starszą wersję'), older ? findsOneWidget : findsNothing);
    await leaves(device);
    expect(find.byType(SnackBar), findsNothing);
    expectKept('zdjęcie $older.txt');
    await tester.tap(done);
    await look();
    expectGone('put away');
  }

  // It is still there after a look at another page. Going back closes it.
  await leaves(await gives('umowa.txt'));
  app.openPage('history');
  await look();
  app.goBack();
  await look();
  expectKept('umowa.txt');
  app.goBack();
  await look();
  expectGone('back');

  // Nothing is lost when the connection breaks at that moment, or when this
  // device starts to listen anew.
  final broken = await gives('plan.txt');
  await broken.raw(utf8.encode('{"half a'));
  await leaves(broken);
  expectKept('plan.txt');
  app.closeConnectionTransport();
  await look();
  expectKept('plan.txt');

  // The next session takes its place, also behind another page.
  app.openPage('history');
  final next = await attack(app);
  expect((app.partedFrom, app.transferPhase), (null, 'idle'));
  app.goBack();
  expect(app.shownPage, '');
  await leaves(next);
  expectGone('idle');

  // So does a device that is opened here (without a network, no connection).
  await leaves(await gives('lista.txt'));
  app.peers['biuro'] = ('Komputer biuro', '192.0.2.1', DateTime.now());
  await app.openDevice('biuro');
  expectGone('another device');

  // Refused, and a text alone: the text stays.
  final refused = await offers('nie.txt');
  await app.answerOffer(false);
  expect((await refused.read())['type'], 'reject');
  await leaves(refused);
  expectGone('refused');
  final writes = await attack(app);
  await writes.send({'type': 'text', 'text': 'Kod: 4512'});
  await until('text', app, () => app.incomingText != null);
  await leaves(writes);
  expectGone('text');
  expect(app.incomingText, 'Kod: 4512');
  app.closeIncomingText();

  // Not everything came, or it ended with an error: no page that says all is well.
  for (final (group, manifest) in [(true, true), (false, true), (false, false)]) {
    await leaves(await gives('pierwszy.txt', group: group, more: {'index': 1, 'count': 2,
      if (manifest) 'manifest': [['pierwszy.txt', 3], ['drugi.txt', 3]]}));
    expectGone('half a list, group: $group, manifest: $manifest');
  }
  await leaves(await gives('drugi.txt', more: {'index': 2, 'count': 2}));
  expectKept('drugi.txt');
  for (final (what, status) in [('unknown', 'Niepoprawny komunikat protokołu'), ('repeated', 'Połączenie zostało przerwane')]) {
    final rude = await gives('ostatni.txt');
    final frame = await rude.send({'type': what == 'unknown' ? 'format-disk' : 'text', 'text': 'Tekst'});
    if (what == 'repeated') await rude.raw(frame);
    await until(what, app, () => app.connection == null);
    rude.close();
    expectGone(what, status);
    if (what == 'repeated') app.closeIncomingText();
  }
}

// Random input for the parsers of hostile_test.dart, the same every run.
final hostileRandom = Random(20261222);
Uint8List randomBytes(int length) =>
    Uint8List.fromList(List<int>.generate(length, (_) => hostileRandom.nextInt(256)));
