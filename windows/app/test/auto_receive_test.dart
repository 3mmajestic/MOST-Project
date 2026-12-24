import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

// Receiving without a question (auto_receive.dart): when it happens, and
// every case in which Flit still asks.

class _Peer extends Fake implements Socket {
  @override
  InternetAddress get remoteAddress => InternetAddress('192.168.1.24');
  @override
  void destroy() {}
}

const _empty = '47DEQpj8HBSa+/TImW+5JCeuQeRkm5NMpJWZG3hSuFU=';
final _key = base64Encode(List<int>.filled(32, 7));

class _Session {
  _Session(this.state, this.client, this.frames);
  final MostHomeState state;
  final Socket client;
  final List<String> frames;

  Future<void> offer(List<String> names, {int index = 1, bool manifest = true}) => state.handleTransfer({
    'type': 'offer', 'name': names[index - 1], 'size': 0, 'hash': _empty,
    'repeat': true, 'index': index, 'count': names.length,
    if (manifest && names.length > 1 && index == 1) 'manifest': [for (final name in names) [name, 0]],
  }, client, state.sendFrame!);

  // One file with exactly these fields about a list.
  Future<void> offerWith(Map<String, Object?> list) => state.handleTransfer(
    {'type': 'offer', 'name': 'a.jpg', 'size': 0, 'hash': _empty, ...list}, client, state.sendFrame!);

  // The files here are empty, so the end is all that follows an offer.
  Future<void> finish() async {
    await state.handleTransfer({'type': 'end'}, client, state.sendFrame!);
    expect(state.transferPhase, 'done');
    expect(frames, ['accept', 'complete']);
    frames.clear();
  }

  bool get asked => state.transferPhase == 'incoming' && frames.isEmpty && !state.arrivesAlone;
  bool get taken => state.transferPhase == 'receiving' && frames.join() == 'accept' && state.arrivesAlone;
}

Future<void> _run(WidgetTester tester, Future<void> Function(_Session session) body, {String? folder}) async {
  await tester.pumpWidget(const MostApp());
  final state = tester.state<MostHomeState>(find.byType(MostApp));
  final done = await tester.runAsync(() async {
    final root = await Directory.systemTemp.createTemp('flit-auto-');
    try {
      final client = _Peer();
      final frames = <String>[];
      state.trust.remember(PeerIdentity(_key, 'AAAA BBBB'), 'Laptop');
      state.trust.receiveAlone(_key, true);
      state.update(() {
        state.connection = client;
        state.approval.local = state.approval.remote = true;
        state.peerIdentity = PeerIdentity(_key, 'AAAA BBBB');
        state.peerTrusted = true;
        state.downloadDir = folder ?? root.path;
        state.sendFrame = (message) async => frames.add(message['type'] as String);
      });
      await body(_Session(state, client, frames));
      state.closeConnectionTransport();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      return true;
    } finally {
      await root.delete(recursive: true);
    }
  });
  expect(done, isTrue);
  await tester.pumpWidget(const SizedBox.shrink());
}

void main() {
  testWidgets('A plain file is taken without a question', (tester) => _run(tester, (session) async {
    securityLog.clear();
    await session.offer(['zdjęcie.jpg']);
    expect(session.taken, isTrue);
    expect(session.state.shownPage, 'transfer');
    expect(securityLog.events.first.pl, 'Przyjęto bez pytania od zaufanego urządzenia „Laptop”');
  }));

  testWidgets('A list of plain files is taken as one', (tester) => _run(tester, (session) async {
    await session.offer(['a.jpg', 'b.pdf']);
    expect(session.taken, isTrue);
    expect(session.state.consent!.rows, hasLength(2));
  }));

  testWidgets('Someone reading the settings is not moved away', (tester) => _run(tester, (session) async {
    session.state.update(() => session.state.page = 'settings');
    await session.offer(['a.jpg']);
    expect(session.taken, isTrue);
    expect(session.state.shownPage, 'settings');
  }));

  for (final (why, names) in [
    ('an installer', ['setup.exe']),
    ('a script', ['porządki.SH']),
    ('a package for the phone', ['zdjęcie.jpg.apk']),
    ('a file that acts on its folder', ['desktop.ini']),
    ('a list with an installer at its end', ['a.jpg', 'b.pdf', 'setup.msi']),
    ('a list with a theme inside', ['a.jpg', 'b.theme']),
    ('a launcher', ['Flit.desktop']),
    ('a program for Linux', ['Program.AppImage']),
    ('a file read at the next login', ['.bash_profile']),
  ]) {
    testWidgets('Still asks: $why', (tester) => _run(tester, (session) async {
      await session.offer(names);
      expect(session.asked, isTrue);
      expect(session.state.asksOffer, isTrue);
    }));
  }

  testWidgets('Still asks: a list that was not shown up front', (tester) => _run(tester, (session) async {
    await session.offer(['a.jpg', 'setup.exe'], manifest: false);
    expect(session.asked, isTrue);
  }));

  testWidgets('Still asks: a list picked up in the middle', (tester) => _run(tester, (session) async {
    await session.offer(['a.jpg', 'b.jpg', 'c.exe'], index: 2);
    expect(session.asked, isTrue);
  }));

  for (final (why, change) in <(String, void Function(MostHomeState))>[
    ('turned off', (s) => s.trust.receiveAlone(_key, false)),
    ('the device was forgotten during the session', (s) => s.trust.remove(_key)),
    ('a new device', (s) => s.peerTrusted = false),
    ('the name of a trusted device with another key', (s) => s.identityWarning = true),
    ('another key', (s) => s.peerIdentity = PeerIdentity(base64Encode(List<int>.filled(32, 8)), 'CCCC')),
    ('no identity', (s) => s.peerIdentity = null),
    ('no folder set', (s) => s.downloadDir = ''),
  ]) {
    testWidgets('Still asks: $why', (tester) => _run(tester, (session) async {
      session.state.update(() => change(session.state));
      await session.offer(['a.jpg']);
      expect(session.asked, isTrue);
    }));
  }

  for (final (why, list) in <(String, Map<String, Object?>)>[
    ('a number without a count', {'repeat': true, 'index': 1}),
    ('a count without a number', {'repeat': true, 'count': 3}),
    ('a place in a list that is not announced', {'index': 2, 'count': 3}),
    ('the first of a list that is not announced', {'index': 1, 'count': 2}),
    ('no files at all', {'repeat': true, 'index': 0, 'count': 0}),
    ('numbers as text', {'repeat': true, 'index': '1', 'count': '1'}),
    ('a list for a single file', {'repeat': true, 'index': 1, 'count': 1, 'manifest': [['a.jpg', 0]]}),
    ('a list alone', {'manifest': [['a.jpg', 0], ['b.exe', 0]]}),
    ('a list that begins with another file',
      {'repeat': true, 'index': 1, 'count': 2, 'manifest': [['b.jpg', 0], ['a.jpg', 0]]}),
    ('a list that is too short', {'repeat': true, 'index': 1, 'count': 3, 'manifest': [['a.jpg', 0], ['b.jpg', 0]]}),
    ('an unreadable list', {'repeat': true, 'index': 1, 'count': 2, 'manifest': 'b.exe'}),
  ]) {
    testWidgets('Still asks: $why', (tester) => _run(tester, (session) async {
      await session.offerWith(list);
      expect(session.asked, isTrue);
    }));
  }

  for (final (what, list) in <(String, Map<String, Object?>)>[
    ('of a version without lists', {}),
    ('sent alone', {'repeat': true, 'index': 1, 'count': 1}),
  ]) {
    testWidgets('Taken without a question: a file $what', (tester) => _run(tester, (session) async {
      await session.offerWith(list);
      expect(session.taken, isTrue);
    }));
  }

  const three = ['a.jpg', 'b.pdf', 'c.txt'];

  testWidgets('The rest of a list follows without a question', (tester) => _run(tester, (session) async {
    await session.offer(three);
    for (final index in [2, 3]) {
      await session.finish();
      await session.offer(three, index: index);
      expect(session.taken, isTrue, reason: '$index');
    }
    await session.finish();
    expect(session.state.consent, isNull);
  }));

  for (final (why, change) in <(String, void Function(MostHomeState))>[
    ('was turned off', (s) => s.trust.receiveAlone(_key, false)),
    ('went away with the device', (s) => s.trust.remove(_key)),
    ('has no folder any more', (s) => s.downloadDir = '${s.downloadDir}-nie-ma'),
  ]) {
    testWidgets('Asks in the middle of a list: the permission $why', (tester) => _run(tester, (session) async {
      final state = session.state, folder = session.state.downloadDir;
      await session.offer(three);
      await session.finish();
      change(state);
      await session.offer(three, index: 2);
      expect(session.asked, isTrue);
      expect(state.asksOffer, isTrue);
      expect(state.consent, isNull);
      // "Yes" covers this one file only.
      state.downloadDir = folder;
      await state.answerOffer(true);
      expect(state.arrivesAlone, isFalse);
      await session.finish();
      state.trust.receiveAlone(_key, false);
      await session.offer(three, index: 3);
      expect(session.asked, isTrue);
    }));
  }

  testWidgets('Asks when the permission goes while the folder is checked', (tester) => _run(tester, (session) async {
    securityLog.clear();
    final pending = session.offer(['a.jpg']);
    await Future<void>.value();
    expect((session.state.transferPhase, session.state.arrivesAlone), ('choosing', true));
    session.state.trust.receiveAlone(_key, false);
    await pending;
    expect(session.asked, isTrue);
    expect(securityLog.events.where((event) => event.pl.startsWith('Przyjęto bez pytania')), isEmpty);
  }));

  testWidgets('A list accepted by hand goes on whatever the permission is', (tester) => _run(tester, (session) async {
    final state = session.state;
    state.trust.receiveAlone(_key, false);
    await session.offer(three);
    expect(session.asked, isTrue);
    state.update(() => state.acceptGroup = true);
    await state.answerOffer(true);
    for (final (index, allowed) in [(2, true), (3, false)]) {
      await session.finish();
      state.trust.receiveAlone(_key, allowed);
      await session.offer(three, index: index);
      expect((state.transferPhase, state.arrivesAlone), ('receiving', false), reason: '$index');
    }
  }));

  testWidgets('Too little space: declined as always, and not logged as accepted', (tester) => _run(tester, (session) async {
    final previous = freeSpaceProbe;
    addTearDown(() => freeSpaceProbe = previous);
    freeSpaceProbe = (_) async => 0;
    securityLog.clear();
    await session.offer(['a.jpg']);
    expect(session.frames, ['reject']);
    expect(session.state.transferPhase, 'idle');
    expect(securityLog.events.where((event) => event.pl.startsWith('Przyjęto bez pytania')), isEmpty);
  }));

  testWidgets('Still asks: the folder is gone, and "yes" works afterwards', (tester) async {
    final gone = '${Directory.systemTemp.path}${Platform.pathSeparator}flit-nie-ma-takiego';
    await _run(tester, folder: gone, (session) async {
      await session.offer(['a.jpg', 'b.jpg']);
      expect(session.asked, isTrue);
      expect(session.state.acceptGroup, isFalse);
      expect(session.state.manifest, hasLength(2));
      final now = await Directory.systemTemp.createTemp('flit-auto-');
      session.state.downloadDir = now.path;
      await session.state.answerOffer(true);
      expect(session.frames, ['accept']);
      expect(session.state.arrivesAlone, isFalse);
      session.state.closeConnectionTransport();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await now.delete(recursive: true);
    });
  });
}
