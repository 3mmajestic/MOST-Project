import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

// The folder chosen on the phone can be gone: deleted, on a card that was
// taken out, or without access. Then Flit asks before the file arrives and
// lets the user pick a place, instead of losing the file at its end.

const _hash = '47DEQpj8HBSa+/TImW+5JCeuQeRkm5NMpJWZG3hSuFU=';
const _folder = 'Pobrane/Flit';
final _peer = PeerIdentity('klucz', 'AAAA BBBB');

class _Client extends Fake implements Socket {
  @override
  InternetAddress get remoteAddress => InternetAddress('192.168.1.24');
  @override
  void destroy() {}
}

class _Phone extends MostHome {
  const _Phone();
  @override
  State<MostHome> createState() => _PhoneState();
}

class _PhoneState extends MostHomeState {
  @override
  bool get androidTransfers => true;
}

// What Android answers about the folder, and what it was asked to save.
late FutureOr<bool?> Function() _ready;
final _saves = <Map<Object?, Object?>>[];

Future<_PhoneState> _mount(WidgetTester tester) async {
  tester.view.physicalSize = const Size(412, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({'language': 'pl'});
  _ready = () => true;
  _saves.clear();
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(androidChannel, (call) async {
    switch (call.method) {
      case 'folderReady':
        return _ready();
      case 'saveFile':
        _saves.add(call.arguments as Map);
        return 'content://zapisany/${_saves.length}';
      case 'chooseFolder':
        return 'Dokumenty';
      case 'forgetFolder':
        return '';
    }
    return null;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(androidChannel, null));
  await tester.pumpWidget(MaterialApp(theme: flitTheme(Look.night), home: const _Phone()));
  await tester.pumpAndSettle();
  final state = tester.state<_PhoneState>(find.byType(_Phone));
  state.trust.remember(_peer, 'Laptop');
  state.trust.receiveAlone(_peer.key, true);
  state.update(() => state.folderLabel = _folder);
  await tester.pumpAndSettle();
  return state;
}

// A session with the trusted laptop; the returned list is what the phone sent.
List<String> _connect(_PhoneState state) {
  final sent = <String>[];
  state.update(() {
    state.connection = _Client();
    state.approval.local = state.approval.remote = true;
    state.peerIdentity = _peer;
    state.peerTrusted = true;
    state.sendFrame = (message) async => sent.add(message['type'] as String);
  });
  return sent;
}

Future<void> _offer(_PhoneState state, {int index = 1, int count = 1}) => state.handleTransfer({
  'type': 'offer', 'name': '$index.jpg', 'size': 0, 'hash': _hash, 'repeat': true, 'index': index, 'count': count,
  if (index == 1 && count > 1) 'manifest': [for (var i = 1; i <= count; i++) ['$i.jpg', 0]],
}, state.connection!, state.sendFrame!);

Future<void> _finish(_PhoneState state) =>
    state.handleTransfer({'type': 'end'}, state.connection!, state.sendFrame!);

Future<void> _leave(WidgetTester tester, _PhoneState state) async {
  state.closeConnectionTransport();
  await tester.pumpAndSettle();
  await tester.pumpWidget(const SizedBox.shrink());
}

void main() {
  testWidgets('With the folder in place a file is taken and saved there', (tester) async {
    final state = await _mount(tester);
    final sent = _connect(state);
    await _offer(state);
    expect((state.transferPhase, state.arrivesAlone, state.folderMissing), ('receiving', true, false));
    await _finish(state);
    expect(sent, ['accept', 'complete']);
    expect(_saves.single.containsKey('ask'), isFalse);
    expect(state.savedWhere, 'Zapisano w: $_folder');
    await _leave(tester, state);
  });

  for (final (why, answer) in <(String, FutureOr<bool?> Function())>[
    ('the folder is gone', () => false),
    ('Android cannot tell', () => throw PlatformException(code: 'X')),
    ('Android says nothing', () => null),
  ]) {
    testWidgets('Asks before the file arrives when $why', (tester) async {
      final state = await _mount(tester);
      final sent = _connect(state);
      _ready = answer;
      await _offer(state);
      await tester.pumpAndSettle();
      expect((state.transferPhase, state.arrivesAlone, state.folderMissing), ('incoming', false, true));
      expect(sent, isEmpty);
      expect(find.textContaining('Folder „$_folder” jest niedostępny.'), findsOneWidget);
      // "Yes" works: the place is chosen in the system window.
      await tester.tap(find.text('Odbierz'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(sent, ['accept']);
      await _finish(state);
      expect(sent, ['accept', 'complete']);
      expect(_saves.single['ask'], isTrue);
      expect(state.savedWhere, 'Plik jest tam, gdzie go zapisano.');
      await _leave(tester, state);
    });
  }

  testWidgets('A folder that never answers does not hold the offer', (tester) async {
    final state = await _mount(tester);
    final sent = _connect(state);
    final never = Completer<bool>();
    _ready = () => never.future;
    final pending = _offer(state);
    await tester.pump(const Duration(seconds: 4));
    expect(state.transferPhase, 'choosing');
    await tester.pump(const Duration(seconds: 2));
    await pending;
    expect((state.transferPhase, state.folderMissing), ('incoming', true));
    // A late answer changes nothing.
    never.complete(true);
    await tester.pump(const Duration(milliseconds: 300));
    expect((state.transferPhase, state.folderMissing), ('incoming', true));
    expect(sent, isEmpty);
    await _leave(tester, state);
  });

  testWidgets('A folder that goes away in the middle of a list stops it at a question', (tester) async {
    final state = await _mount(tester);
    final sent = _connect(state);
    await _offer(state, count: 3);
    await _finish(state);
    _ready = () => false;
    await _offer(state, index: 2, count: 3);
    expect((state.transferPhase, state.arrivesAlone, state.consent), ('incoming', false, null));
    expect(sent, ['accept', 'complete']);
    expect(_saves, hasLength(1));
    // Back in time for the answer: saved there, without a window.
    _ready = () => true;
    await state.answerOffer(true);
    await _finish(state);
    expect(_saves.last.containsKey('ask'), isFalse);
    expect(state.folderMissing, isFalse);
    await _leave(tester, state);
  });

  testWidgets('A list accepted by hand goes on and asks for the place', (tester) async {
    final state = await _mount(tester);
    final sent = _connect(state);
    state.trust.receiveAlone(_peer.key, false);
    await _offer(state, count: 2);
    state.update(() => state.acceptGroup = true);
    await state.answerOffer(true);
    await _finish(state);
    _ready = () => false;
    await _offer(state, index: 2, count: 2);
    expect(state.transferPhase, 'receiving');
    await _finish(state);
    expect(sent, ['accept', 'complete', 'accept', 'complete']);
    expect([for (final save in _saves) save['ask']], [null, true]);
    await _leave(tester, state);
  });

  testWidgets('The settings tell about a missing folder until another is chosen', (tester) async {
    final state = await _mount(tester);
    _ready = () => false;
    state.openPage('settings');
    await tester.pumpAndSettle();
    expect(find.text('$_folder: folder niedostępny. Wybierz go ponownie.'), findsOneWidget);
    // The permission cannot be turned on without a folder, only off.
    state.trust.remember(PeerIdentity('inny', 'CCCC DDDD'), 'Telefon');
    state.openPage('security');
    await tester.pumpAndSettle();
    expect(find.text('Najpierw wybierz folder pobierania w ustawieniach.'), findsNWidgets(2));
    SwitchListTile auto(String fingerprint) =>
        tester.widget(find.byKey(ValueKey('trust-auto-$fingerprint')));
    expect(auto('CCCC DDDD').onChanged, isNull);
    expect(auto('AAAA BBBB').onChanged, isNotNull);
    // The card is back in the phone.
    _ready = () => true;
    state.openPage('settings');
    await tester.pumpAndSettle();
    expect(find.text(_folder), findsOneWidget);
    // Gone again, and another one is chosen.
    _ready = () => false;
    state.openPage('settings');
    await tester.pumpAndSettle();
    expect(state.folderMissing, isTrue);
    await tester.tap(find.text('Wybierz folder'));
    await tester.pumpAndSettle();
    expect((state.folderLabel, state.folderMissing), ('Dokumenty', false));
    expect(find.text('Dokumenty'), findsOneWidget);
    await _leave(tester, state);
  });

  testWidgets('Nothing is asked about a folder that is not set', (tester) async {
    final state = await _mount(tester);
    var asked = 0;
    _ready = () {
      asked++;
      return false;
    };
    state.update(() => state.folderLabel = '');
    final sent = _connect(state);
    await _offer(state);
    expect((state.transferPhase, state.folderMissing, asked), ('incoming', false, 0));
    await state.answerOffer(true);
    await _finish(state);
    expect(sent, ['accept', 'complete']);
    // No folder is set, so Android opens its window by itself.
    expect(_saves.single.containsKey('ask'), isFalse);
    await _leave(tester, state);
  });
}
