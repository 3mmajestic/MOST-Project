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
