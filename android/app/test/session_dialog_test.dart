import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Uint8List;
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _hash = '47DEQpj8HBSa+/TImW+5JCeuQeRkm5NMpJWZG3hSuFU=';
const _code = '12AB34CD56EF7890';
const _parts = ['12AB', '34CD', '56EF', '7890'];
const _question = 'Ten sam\nkod?', _yes = 'Tak, taki sam', _no = 'Różni się, rozłącz';
final _asks = find.byType(SessionQuestion);

class _Client extends Fake implements Socket {
  bool closed = false;
  @override
  InternetAddress get remoteAddress => InternetAddress('192.168.1.24');
  @override
  void destroy() => closed = true;
}

class _Udp extends Fake implements RawDatagramSocket {
  @override
  void close() {}
}

class _Phone extends MostHome {
  const _Phone({required super.key});
  @override
  State<MostHome> createState() => _PhoneState();
}

class _PhoneState extends MostHomeState {
  @override
  bool get androidTransfers => true;

  bool legacy = false;
  @override
  bool get supportsBinaryChunks => !legacy;
  final sent = <String>[];
  int accepts = 0;
  // What the file dialog returns.
  List<PlatformFile> picked = const [];
  @override
  Future<void> pick({bool more = false}) async => addFiles(picked);

  int taps = 0;
  @override
  Future<void> connectPeer([String? direct]) async {
    taps++;
    connect(codeReady: false);
  }
  // Another device connected to this one.
  void attachIncoming() {
    connect(approved: true);
    sendOnConnect = null;
  }

  _Client connect({bool approved = false, bool codeReady = true}) {
    final client = _Client();
    setState(() {
      connection = client;
      verificationCode = codeReady ? _code : null;
      approval.local = approval.remote = approved;
      if (approved) { // whose session it is
        peerIdentity = PeerIdentity('AAAA', 'A1B2 C3D4 E5F6 0718 9A0B');
        sessionName = sessionPeer.name;
      }
      sendFrame = (message) async => sent.add(message['type'] as String);
      approveSession = () async {
        accepts++;
        setState(() {
          approval.begin();
          approval.finish(true);
          finishApproval();
        });
      };
    });
    return client;
  }

  void peerApproves() => setState(() {
    approval.remote = true;
    finishApproval();
  });

  Future<void> offer(String filename, {int bytes = 0}) => handleTransfer({
    'type': 'offer', 'name': filename, 'size': bytes, 'hash': _hash,
    'repeat': true, 'index': 1, 'count': 2,
  }, connection!, sendFrame!);
}

Future<_PhoneState> _mount(WidgetTester tester, {
  Size size = const Size(390, 844),
  double scale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  SharedPreferences.setMockInitialValues({});
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(androidChannel, (_) async => null);
  final key = GlobalKey<_PhoneState>();
  await tester.pumpWidget(MaterialApp(
    theme: flitTheme(Look.night),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: _Phone(key: key),
  ));
  await tester.pumpAndSettle();
  return key.currentState!;
}

void main() {
  testWidgets('Installer warning replaces batch consent before acceptance', (tester) async {
    final state = await _mount(tester, size: const Size(360, 640));
    final client = state.connect(approved: true);
    await state.handleTransfer({
      'type':'offer','name':'zdjęcie.jpg.APK','size':0,
      'hash':'47DEQpj8HBSa+/TImW+5JCeuQeRkm5NMpJWZG3hSuFU=',
      'index':1,'count':2,'repeat':true,'manifest':[['zdjęcie.jpg.APK',0],['b',1]],
    }, client, state.sendFrame!);
    await tester.pumpAndSettle();
    expect(find.textContaining('Plik .apk'), findsOneWidget);
    expect(find.textContaining('Odbierz wszystkie'), findsNothing);
    expect(find.text('Odbierz .apk').hitTestable(), findsOneWidget);
    expect(state.incomingFile, isNull);
    state.closeConnectionTransport();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Code question over settings, waiting for peer and no accidental dismissal', (tester) async {
    final state = await _mount(tester);
    await tester.tap(find.byTooltip('Ustawienia'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField));
    await tester.pump();
    state.connect();
    await tester.pumpAndSettle();
    expect(_asks, findsOneWidget);
    for (final part in _parts) {
      expect(find.text(part).hitTestable(), findsOneWidget);
    }
    expect(find.text('192.168.1.24'), findsOneWidget);
    expect(find.text('90 s'), findsOneWidget);
    await tester.tapAt(const Offset(4, 4));
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(_asks, findsOneWidget);
    expect(state.accepts, 0);
    await tester.tap(find.text(_yes));
    await tester.pump();
    expect(state.verified, isFalse);
    expect(state.accepts, 1);
    expect(find.text(_yes), findsNothing);
    expect(find.text('Czekam na drugie urządzenie'), findsOneWidget);
    // The code stays on screen: the other side may still be comparing it.
    expect(find.text(_parts.first), findsOneWidget);
    state.peerApproves();
    await tester.pumpAndSettle();
    expect(_asks, findsNothing);
    expect(state.shownPage, 'device');
    expect(state.verified, isTrue);
    // Back leads to where the question came up.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(state.shownPage, 'settings');
    state.closeConnectionTransport();
  });

  testWidgets('No approval before key exchange, disconnecting closes only this connection', (tester) async {
    final state = await _mount(tester);
    final client = state.connect(codeReady: false);
    state.openPage('device');
    await tester.pumpAndSettle();
    expect(_asks, findsNothing);
    expect(find.text(_yes), findsNothing);
    expect(find.text('Łączenie…'), findsOneWidget);
    await tester.tap(find.byTooltip('Rozłącz'));
    await tester.pump();
    expect(client.closed, isTrue);
    expect(state.shownPage, isEmpty);
    expect(state.verified, isFalse);
  });

  testWidgets('With another key behind a known name, disconnecting comes first', (tester) async {
    final state = await _mount(tester);
    final client = state.connect();
    state.update(() {
      state.peerIdentity = PeerIdentity('AAAA', 'A1B2 C3D4 E5F6 0718 9A0B');
      state.identityWarning = true;
    });
    await tester.pumpAndSettle();
    expect(find.textContaining('inny klucz'), findsWidgets);
    final no = find.byKey(const ValueKey('code-differs')), yes = find.byKey(const ValueKey('code-same'));
    expect(tester.getTopLeft(no).dy, lessThan(tester.getTopLeft(yes).dy));
    expect(tester.getSize(no).height, greaterThan(tester.getSize(yes).height));
    await tester.tap(no);
    await tester.pumpAndSettle();
    expect(client.closed, isTrue);
    expect(state.accepts, 0);
  });

  for (final (page, after) in [('link', 'device'), ('settings', 'settings')]) {
    testWidgets('A device that confirms itself while the $page page is open', (tester) async {
      final state = await _mount(tester);
      state.openPage(page);
      state.connect();
      state.codeHeld = true;
      state.approval.local = true;
      state.peerApproves();
      await tester.pumpAndSettle();
      expect(state.verified, isTrue);
      expect(state.shownPage, after);
      state.closeConnectionTransport();
    });
  }

  testWidgets('A code held back for a trusted device is not flashed on screen', (tester) async {
    final state = await _mount(tester);
    state.codeHeld = true;
    state.connect();
    await tester.pumpAndSettle();
    expect(_asks, findsNothing);
    state.update(() => state.codeHeld = false);
    await tester.pumpAndSettle();
    expect(_asks, findsOneWidget);
    state.closeConnectionTransport();
  });

  testWidgets('Expiry removes the question and stale callbacks cannot control a new session', (tester) async {
    final state = await _mount(tester);
    state.connect();
    await tester.pumpAndSettle();
    final oldYes = tester.widget<FilledButton>(find.widgetWithText(FilledButton, _yes)).onPressed!;
    final oldNo = tester.widget<FilledButton>(find.widgetWithText(FilledButton, _no)).onPressed!;
    state.disconnectConnection(reason: 'Czas weryfikacji minął · połącz ponownie');
    await tester.pumpAndSettle();
    expect(_asks, findsNothing);
    final next = state.connect();
    await tester.pumpAndSettle();
    oldYes();
    oldNo();
    expect(next.closed, isFalse);
    expect(state.accepts, 0);
    state.peerApproves();
    await tester.pump();
    await tester.tap(find.text(_yes));
    await tester.pumpAndSettle();
    expect(state.verified, isTrue);
    expect(_asks, findsNothing);
    state.closeConnectionTransport();
  });

  for (final size in [const Size(320, 568), const Size(640, 320), const Size(800, 640)]) {
    testWidgets('Decisions above scrolled workspace and long file name at $size', (tester) async {
      final state = await _mount(tester, size: size, scale: size.width == 320 ? 1.4 : 1);
      await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -180));
      await tester.pumpAndSettle();
      state.connect();
      await tester.pumpAndSettle();
      expect(find.text(_no).hitTestable(), findsOneWidget);
      for (final part in _parts) {
        expect(find.text(part).hitTestable(), findsOneWidget);
      }
      await tester.tap(find.text(_yes).hitTestable());
      state.peerApproves();
      final name = '${'ż' * 170}.txt';
      await state.offer(name, bytes: 2048);
      await tester.pumpAndSettle();
      expect(_asks, findsOneWidget);
      expect(find.text(name), findsOneWidget);
      expect(find.textContaining('2 KB'), findsOneWidget);
      expect(find.text('Odbierz').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Odrzuć').hitTestable());
      await tester.pumpAndSettle();
      expect(state.sent, ['reject']);
      expect(state.verified, isTrue);
      expect(_asks, findsNothing);
      state.closeConnectionTransport();
    });
  }

  for (final size in [const Size(360, 792), const Size(320, 568), const Size(640, 320)]) {
    testWidgets('Sending from the device screen, actions stay visible at $size', (tester) async {
      final state = await _mount(tester, size: size, scale: size.width == 320 ? 1.4 : 1);
      final client = state.connect(approved: true);
      state.clearTransfer();
      final file = PlatformFile(name: '${'x' * 84}.txt', size: 1024);
      state.addFiles([file]);
      state.openPage('device');
      await tester.pumpAndSettle();
      expect(find.text('Wyślij 1 plik').hitTestable(), findsOneWidget);
      state.update(() {
        state.page = 'transfer';
        state.batch = [file];
        state.transferPhase = 'sending';
        state.transferTotal = file.size;
        state.transferBytes = 512;
      });
      await tester.pumpAndSettle();
      expect(find.text('50%'), findsOneWidget);
      expect(find.text('Zatrzymaj').hitTestable(), findsOneWidget);
      await tester.tap(find.byTooltip('Wstrzymaj').hitTestable());
      await tester.pumpAndSettle();
      expect(state.paused, isTrue);
      expect(find.text('Pauza'), findsOneWidget);
      await tester.tap(find.byTooltip('Wznów').hitTestable());
      await tester.pumpAndSettle();
      expect(state.paused, isFalse);
      state.update(() => state.transferPhase = 'awaiting');
      await state.handleTransfer({'type':'complete', 'repeat':true}, client, state.sendFrame!);
      await tester.pumpAndSettle();
      expect(find.text('Wysłane!'), findsOneWidget);
      await tester.tap(find.text('Gotowe').hitTestable());
      await tester.pumpAndSettle();
      expect(state.verified, isTrue);
      expect(state.shownPage, 'device');
      expect(find.text('Wyślij pliki').hitTestable(), findsOneWidget);
      state.closeConnectionTransport();
    });
  }

  testWidgets('Back closes a window without leaving the page under it', (tester) async {
    final state = await _mount(tester);
    state.connect(approved: true);
    state.openPage('device');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('text-open')));
    await tester.pumpAndSettle();
    expect(find.text('Wyślij tekst'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(state.composingText, isFalse);
    expect(state.shownPage, 'device');
    state.closeConnectionTransport();
  });

  testWidgets('A link shared from another app waits for a device', (tester) async {
    final state = await _mount(tester);
    var rows = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(androidChannel,
        (call) async => call.method == 'sharedItems' ? rows : null);
    Future<void> share(List<Object?> items) async {
      rows = items;
      await state.importShared();
      await tester.pumpAndSettle();
    }

    await share([{'text': 'https://example.com/a'}]);
    expect(state.waitingText, 'https://example.com/a');
    expect(find.text('Tekst\ngotowy'), findsOneWidget);
    expect(find.textContaining('Pominięto'), findsNothing);
    // The same link again changes nothing; another one joins it.
    await share([{'text': 'https://example.com/a'}]);
    await share([{'text': 'druga\u0000 linia'}]);
    expect(state.waitingText, 'https://example.com/a\ndruga linia');
    // Too long for one message: a file on the list, the text stays.
    await share([{'text': 'x' * (maxSharedTextBytes + 1)}]);
    expect(state.waitingText, 'https://example.com/a\ndruga linia');
    expect(state.files.single.name, endsWith('.txt'));
    expect(state.files.single.size, maxSharedTextBytes + 1);
    expect(find.text('1 plik\ni tekst'), findsOneWidget);
    expect(state.sent, isEmpty);
    // Nothing usable came: the user is told.
    await share([<String, Object>{}, {'text': '  '}]);
    expect(find.textContaining('Pominięto'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A long text goes to the connected device as a file', (tester) async {
    final state = await _mount(tester);
    state.connect(approved: true);
    state.openPage('device');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('text-open')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('text-compose')), 'y' * (maxSharedTextBytes + 5));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('text-send')));
    await tester.tap(find.byKey(const ValueKey('text-send')));
    await tester.pumpAndSettle();
    expect(state.composingText, isFalse);
    expect(state.textDraft, isEmpty);
    expect(state.sent, ['offer']);
    expect(state.outgoingName, endsWith('.txt'));
    expect(state.shownPage, 'transfer');
    state.closeConnectionTransport();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A tap on a device sends what waits there, and only after a tap', (tester) async {
    final state = await _mount(tester);
    state.socket = _Udp();
    state.peers['a'] = ('Laptop salon', '192.168.1.24', DateTime.now());
    state.waitingText = 'adres: Długa 12';
    state.addFiles([PlatformFile(name: 'a.txt', size: 1, bytes: Uint8List(1))]);
    await tester.pumpAndSettle();
    expect(find.text('1 plik\ni tekst'), findsOneWidget);
    // Someone else connects: nothing goes out by itself.
    state.attachIncoming();
    state.sessionReady();
    await tester.pumpAndSettle();
    expect(state.sent, isEmpty);
    state.disconnectConnection();
    await tester.pumpAndSettle();
    // The user picks the device.
    await tester.tap(find.byKey(const ValueKey('peer-a')));
    await tester.pumpAndSettle();
    expect(state.taps, 1);
    expect(state.shownPage, 'device');
    expect(state.sent, isEmpty);
    state.update(() => state.approval.local = state.approval.remote = true);
    state.sessionReady();
    await tester.pumpAndSettle();
    expect(state.sent, ['text', 'offer']);
    expect(state.waitingText, isNull);
    expect(state.shownPage, 'transfer');
    state.closeConnectionTransport();
    await tester.pumpAndSettle();
    expect(state.files, hasLength(1));
    expect(state.shownPage, isEmpty);
  });

  testWidgets('What is added after the tap never goes to that device', (tester) async {
    final state = await _mount(tester);
    PlatformFile file(String name) => PlatformFile(name: name, size: 1, bytes: Uint8List(1));
    var rows = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(androidChannel,
        (call) async => call.method == 'sharedItems' ? rows : null);
    state.socket = _Udp();
    state.peers['a'] = ('Laptop salon', '192.168.1.24', DateTime.now());
    // Records what goes out, not only its kind.
    final texts = <Object?>[];
    void confirm() {
      final plain = state.sendFrame!;
      state.update(() {
        state.approval.local = state.approval.remote = true;
        state.sendFrame = (message) {
          if (message['type'] == 'text') texts.add(message['text']);
          return plain(message);
        };
      });
      state.sessionReady();
    }

    // Only a file waits. Before the code is confirmed another app shares a text.
    final first = file('a.txt'), second = file('b.txt');
    state.addFiles([first]);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('peer-a')));
    await tester.pumpAndSettle();
    rows = [{'text': 'prywatna notatka'}];
    await state.importShared();
    state.addFiles([second]);
    await tester.pumpAndSettle();
    confirm();
    await tester.pumpAndSettle();
    expect(texts, isEmpty);
    expect(state.sent, ['offer']);
    expect(state.batch, [first]);
    expect(state.waitingText, 'prywatna notatka');
    expect(state.waitingFiles, [second]);
    state.closeConnectionTransport();
    await tester.pumpAndSettle();

    // A text waits and another one joins it: only the first one goes.
    state.sent.clear();
    state.update(() { state.files.clear(); state.waitingText = 'jeden'; });
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('peer-a')));
    await tester.pumpAndSettle();
    rows = [{'text': 'dwa'}];
    await state.importShared();
    expect(state.waitingText, 'jeden\ndwa');
    confirm();
    await tester.pumpAndSettle();
    expect(texts, ['jeden']);
    expect(state.waitingText, 'dwa');
    state.closeConnectionTransport();
    await tester.pumpAndSettle();

    // Taken back before the confirmation: nothing goes.
    texts.clear();
    state.sent.clear();
    state.addFiles([first]);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('peer-a')));
    await tester.pumpAndSettle();
    state.update(() { state.files.clear(); state.waitingText = null; });
    confirm();
    await tester.pumpAndSettle();
    expect(state.sent, isEmpty);

    // A text shared while the first one is on its way is kept.
    final gate = Completer<void>();
    state.update(() {
      state.waitingText = 'jeden';
      state.sendFrame = (message) => gate.future;
    });
    final sending = state.sendWaiting(state.waitingNow!);
    state.putText('dwa');
    gate.complete();
    await sending;
    expect(state.waitingText, 'dwa');

    // Taken back while it is on its way: a new text that begins the same
    // stays whole.
    final later = Completer<void>();
    state.update(() {
      state.waitingText = null;
      state.waitingText = 'jeden';
      state.sendFrame = (message) => later.future;
    });
    final again = state.sendWaiting(state.waitingNow!);
    state.update(() => state.waitingText = null);
    state.putText('jeden\ndwa');
    later.complete();
    await again;
    expect(state.waitingText, 'jeden\ndwa');
    state.closeConnectionTransport();
    await tester.pumpAndSettle();

    // Taken back before the confirmation and a new one written, which begins
    // the same or is the same: neither goes, and both stay whole.
    for (final fresh in ['jeden\ndwa', 'jeden']) {
      texts.clear();
      state.update(() { state.files.clear(); state.waitingText = null; state.waitingText = 'jeden'; });
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('peer-a')));
      await tester.pumpAndSettle();
      state.update(() => state.waitingText = null);
      state.putText(fresh);
      confirm();
      await tester.pumpAndSettle();
      expect(texts, isEmpty);
      expect(state.waitingText, fresh);
      state.closeConnectionTransport();
      await tester.pumpAndSettle();
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Files added on the way follow, others wait for a tap of their own', (tester) async {
    final state = await _mount(tester);
    final client = state.connect(approved: true);
    PlatformFile file(String name) => PlatformFile(name: name, size: 1, bytes: Uint8List(1));
    state.addFiles([file('a.txt')]);
    state.openPage('device');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wyślij 1 plik'));
    await tester.pumpAndSettle();
    expect(state.batch.single.name, 'a.txt');
    expect(state.shownPage, 'transfer');
    state.picked = [file('b.txt')];
    await tester.tap(find.text('Dorzuć'));
    await tester.pumpAndSettle();
    expect(find.textContaining('potem 1 plik'), findsOneWidget);
    // Shared from another app meanwhile: never sent without a tap.
    state.addFiles([file('c.txt')]);
    state.update(() => state.transferPhase = 'awaiting');
    await state.handleTransfer({'type':'complete', 'repeat':true}, client, state.sendFrame!);
    await tester.pumpAndSettle();
    expect(state.sent, ['offer', 'offer']);
    expect(state.batch.single.name, 'b.txt');
    expect(state.files.map((f) => f.name), ['b.txt', 'c.txt']);
    state.update(() => state.transferPhase = 'awaiting');
    await state.handleTransfer({'type':'complete', 'repeat':true}, client, state.sendFrame!);
    await tester.pumpAndSettle();
    expect(state.sent, ['offer', 'offer']);
    expect(find.text('Wysłane!'), findsOneWidget);
    // Back puts the finished transfer away, and then leads home.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(state.shownPage, 'device');
    expect(state.transferPhase, 'idle');
    expect(find.text('Wyślij 1 plik'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(state.shownPage, isEmpty);
    state.closeConnectionTransport();
  });

  testWidgets('A finished transfer does not stand in the way of a new one', (tester) async {
    final state = await _mount(tester);
    state.connect(approved: true);
    state.update(() {
      state.incomingName = 'zdjecie.jpg';
      state.incomingCount = state.incomingIndex = 1;
      state.repeatAllowed = true;
      state.transferPhase = 'done';
    });
    state.picked = [PlatformFile(name: 'a.txt', size: 1, bytes: Uint8List(1))];
    await tester.pumpAndSettle();
    expect(find.textContaining('Odebrane!'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('start-files')));
    await tester.pumpAndSettle();
    expect(state.transferPhase, 'idle');
    expect(find.text('1 plik'), findsOneWidget);
    expect(find.byKey(const ValueKey('moving')), findsNothing);
    state.closeConnectionTransport();
  });

  testWidgets('A transfer goes on behind the start screen, and its device cannot be swapped', (tester) async {
    final state = await _mount(tester);
    state.socket = _Udp();
    state.peers['a'] = ('Laptop salon', '192.168.1.24', DateTime.now());
    state.peers['b'] = ('Pixel 9', '192.168.1.25', DateTime.now());
    final client = state.connect(approved: true);
    final file = PlatformFile(name: 'film.mp4', size: 1000);
    state.addFiles([file]);
    state.update(() {
      state.page = 'transfer';
      state.batch = [file];
      state.outgoingName = file.name;
      state.transferPhase = 'sending';
      state.transferTotal = 1000;
      state.transferBytes = 250;
    });
    await tester.pumpAndSettle();
    expect(find.text('25%'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('moving')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('peer-b')));
    await tester.pumpAndSettle();
    expect(client.closed, isFalse);
    expect(state.taps, 0);
    // Its own device leads to it too.
    await tester.tap(find.byKey(const ValueKey('peer-a')));
    await tester.pumpAndSettle();
    expect(state.shownPage, 'device');
    await tester.ensureVisible(find.byKey(const ValueKey('moving')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('moving')));
    await tester.pumpAndSettle();
    expect(state.shownPage, 'transfer');
    state.closeConnectionTransport();
  });

  testWidgets('During a transfer files wait on the start screen until their device is tapped', (tester) async {
    final state = await _mount(tester);
    state.socket = _Udp();
    state.peers['a'] = ('Laptop salon', '192.168.1.24', DateTime.now());
    state.connect(approved: true);
    PlatformFile file(String name) => PlatformFile(name: name, size: 1, bytes: Uint8List(1));
    final moving = file('film.mp4');
    void start({required bool receiving}) => state.update(() {
      state.files..clear()..addAll([if (!receiving) moving]);
      state.batch = [if (!receiving) moving];
      state.outgoingName = receiving ? null : 'film.mp4';
      state.incomingName = receiving ? 'film.mp4' : null;
      state.transferPhase = receiving ? 'receiving' : 'sending';
      state.transferTotal = 1000;
      state.transferBytes = 250;
    });
    start(receiving: false);
    await tester.pumpAndSettle();
    expect(find.text('Co\nwysyłamy?'), findsOneWidget);
    // A cleared list keeps the file that is on its way.
    state.picked = [file('a.txt'), file('b.txt')];
    await tester.tap(find.byKey(const ValueKey('start-files')));
    await tester.pumpAndSettle();
    expect(find.text('2 pliki'), findsOneWidget);
    expect(state.following, isEmpty);
    await tester.tap(find.byKey(const ValueKey('start-clear')));
    await tester.pumpAndSettle();
    expect(state.files, [moving]);
    // A tap on the device: the text goes at once, the files next.
    await tester.tap(find.byKey(const ValueKey('start-files')));
    state.update(() => state.waitingText = 'adres: Długa 12');
    await tester.pumpAndSettle();
    expect(state.sent, isEmpty);
    await tester.tap(find.byKey(const ValueKey('peer-a')));
    await tester.pumpAndSettle();
    expect(state.shownPage, 'device');
    expect(state.sent, ['text']);
    expect(state.waitingText, isNull);
    expect(state.following.map((item) => item.name), ['a.txt', 'b.txt']);
    expect(state.waitingFiles, isEmpty);
    // While this side receives they stay on the list, and a text still goes.
    state.goBack();
    state.update(state.following.clear);
    start(receiving: true);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('start-files')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('peer-a')));
    await tester.pumpAndSettle();
    expect(state.sent, ['text']);
    expect(state.following, isEmpty);
    expect(state.waitingFiles, hasLength(2));
    final send = tester.widget<ActionTile>(find.byKey(const ValueKey('device-send')));
    final text = tester.widget<ActionTile>(find.byKey(const ValueKey('text-open')));
    expect(send.onPressed, isNull);
    expect(text.onPressed, isNotNull);
    state.closeConnectionTransport();
    await tester.pumpAndSettle();
  });

  for (final action in ['timeout', 'resume twice', 'cancel']) {
    testWidgets('Pause during a pending chunk write: $action', (tester) async {
      final state = await _mount(tester);
      final client = state.connect(approved: true);
      final bytes = Uint8List(chunkBytes + 1);
      final file = PlatformFile(name: 'two.bin', size: bytes.length, bytes: bytes);
      state.addFiles([file]);
      state.update(() {
        state.page = 'transfer';
        state.batch = [file];
        state.transferPhase = 'offered';
        state.outgoingSource = TransferSource(file);
        state.transferTotal = bytes.length;
      });
      final firstWrite = Completer<void>();
      final sent = <Object>[];
      final pending = state.handleTransfer({'type':'accept'}, client, (frame) async {
        sent.add(frame['offset'] ?? frame['type']);
        if (frame['offset'] == 0) await firstWrite.future;
      });
      await tester.pumpAndSettle();
      expect(sent, [0]);
      final pause = tester.widget<RoundButton>(
          find.byKey(const ValueKey('transfer-pause'))).onPressed!;
      pause();
      pause();
      await tester.pump(const Duration(seconds: 60));
      expect(state.paused, isTrue);
      expect(state.transferClock.isRunning, isFalse);
      firstWrite.complete();
      await tester.pump();
      await tester.pump(const Duration(seconds: 14));
      expect(sent, [0]);
      if (action == 'cancel') {
        await tester.tap(find.text('Zatrzymaj').hitTestable());
        await tester.pump();
        expect(client.closed, isTrue);
        expect(state.files, [file]);
        expect(state.outgoingSource, isNull);
        expect(state.transferClock.isRunning, isFalse);
        state.connect(approved: true);
        await tester.pump(const Duration(seconds: 76));
        expect(state.verified, isTrue);
        expect(sent, [0]);
      } else if (action == 'resume twice') {
        state.update(state.resumeSending);
        state.update(state.pauseSending);
        await tester.pump(const Duration(seconds: 2));
        expect(sent, [0]);
        expect(state.paused, isTrue);
        await tester.tap(find.byTooltip('Wznów').hitTestable());
        await tester.pump();
      } else {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(state.paused, isFalse);
      await pending;
      if (action != 'cancel') {
        expect(sent, [0, chunkBytes, 'end']);
        expect(state.transferPhase, 'awaiting');
      }
      expect(state.pauseTimer, isNull);
      state.closeConnectionTransport();
    });
  }

  for (final timeout in [true, false]) {
    testWidgets('Unconfirmed save warns before retry, timeout: $timeout', (tester) async {
      final state = await _mount(tester);
      final client = state.connect(approved: true);
      final file = PlatformFile(name: 'sent.txt', size: 12);
      state.addFiles([file]);
      state.update(() {
        state.history = true;
        state.language = timeout ? 'en' : 'pl';
        state.page = 'transfer';
        state.batch = [file];
        state.transferPhase = 'awaiting';
        state.transferBytes = state.transferTotal = file.size;
      });
      state.armTransferTimeout(client);
      await tester.pumpAndSettle();
      if (timeout) {
        await tester.pump(const Duration(minutes: 2, seconds: 1));
      } else {
        await tester.tap(find.text('Rozłącz').hitTestable());
      }
      await tester.pumpAndSettle();
      expect(client.closed, isTrue);
      expect(state.shownPage, isEmpty);
      expect(find.textContaining(timeout ? 'Check with the recipient' : 'Sprawdź u odbiorcy'), findsOneWidget);
      expect(state.recent, isEmpty);
      expect(state.files, [file]);
      expect(state.sent, isEmpty);
    });
  }

  for (final cause in ['reject', 'busy', 'missing source']) {
    testWidgets('Queue retains just the unsent files after $cause', (tester) async {
      final state = await _mount(tester);
      final client = state.connect(approved: true);
      final first = PlatformFile(name: 'confirmed.txt', size: 1);
      final second = PlatformFile(name: 'second.txt', size: 1);
      final last = PlatformFile(name: 'third.txt', size: 2);
      state.addFiles([first, second, last]);
      state.update(() {
        state.batch = List.of(state.files);
        state.transferPhase = 'awaiting';
        state.transferTotal = 1;
        state.pauseAfter = cause != 'missing source';
      });
      await state.handleTransfer({'type':'complete', 'repeat':true}, client, state.sendFrame!);
      if (cause != 'missing source') {
        state.update(() => state.transferPhase = 'offered');
        await state.handleTransfer({'type':'reject', if (cause == 'busy') 'reason':'busy'},
            client, state.sendFrame!);
      }
      await tester.pumpAndSettle();
      expect(state.verified, isTrue);
      expect(state.files, [second, last]);
      expect(state.batch, isEmpty);
      expect(state.batchSent, 0);
      expect(state.pauseAfter, isFalse);
      expect(state.sent, isEmpty);
      expect(_asks, findsNothing);
      expect(find.descendant(of: find.byType(SnackBar), matching: find.text(state.transferStatus)),
          findsOneWidget);
      state.closeConnectionTransport();
    });
  }

  testWidgets('Identical names require a fresh decision and only one accept frame', (tester) async {
    final state = await _mount(tester);
    state.connect(approved: true);
    await state.offer('Łódź.zip');
    await tester.pumpAndSettle();
    final accept = find.widgetWithText(FilledButton, 'Odbierz');
    final stale = tester.widget<FilledButton>(accept).onPressed!;
    await tester.tap(find.text('Odrzuć'));
    await state.offer('Łódź.zip');
    await tester.pumpAndSettle();
    stale();
    expect(state.sent, ['reject']);
    final current = tester.widget<FilledButton>(accept).onPressed!;
    current();
    current();
    await tester.pumpAndSettle();
    expect(state.sent, ['reject', 'accept']);
    expect(state.shownPage, 'transfer');
    expect(find.text('Od: Drugie urządzenie'), findsOneWidget);
    await tester.tap(find.text('Zatrzymaj'));
    await tester.pump();
    expect(state.shownPage, isEmpty);
    expect(state.connection, isNull);
  });

  testWidgets('File offer times out over settings, never opens a picker', (tester) async {
    final state = await _mount(tester);
    await tester.tap(find.byTooltip('Ustawienia'));
    await tester.pumpAndSettle();
    final client = state.connect(approved: true);
    await state.offer('test.txt');
    await tester.pumpAndSettle();
    expect(find.text('Leci do\nCiebie plik'), findsOneWidget);
    await tester.pump(const Duration(minutes: 2, seconds: 1));
    expect(client.closed, isTrue);
    expect(_asks, findsNothing);
    expect(state.shownPage, 'settings');
    expect(state.sent, isEmpty);
  });

  for (final reason in ['revoke','timeout','disconnect','rename']) {
    testWidgets('Approved queue returns to manual decisions after $reason', (tester) async {
      final state = await _mount(tester);
      final original = state.connect(approved:true);
      Future<void> offer(String name, int index) => state.handleTransfer({
        'type':'offer','name':name,'size':0,'hash':_hash,'repeat':true,
        'index':index,'count':2,
        if (index==1) 'manifest':[['a',0],['b',0]],
      },state.connection!,state.sendFrame!);
      await offer('a',1);
      await tester.pumpAndSettle();
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value,isFalse);
      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Odbierz 2 pliki'));
      await tester.pumpAndSettle();
      expect(state.sent,['accept']);
      // Complete the first item using the test clock so expiry is deterministic.
      state.update(()=>state.finishQueueItem(original));
      await tester.pumpAndSettle();
      expect(state.waitingForQueue,isTrue);
      if (reason=='timeout') {
        await tester.pump(const Duration(minutes:2,seconds:1));
        expect(state.verified,isTrue);
      } else if (reason=='revoke') {
        await tester.tap(find.text('Pytaj osobno').hitTestable());
        await tester.pumpAndSettle();
      } else if (reason=='disconnect') {
        state.disconnectConnection();
        state.connect(approved:true);
      }
      await offer(reason=='rename'?'different':'b',2);
      await tester.pumpAndSettle();
      expect(state.sent,['accept']);
      expect(state.consent,isNull);
      expect(state.incomingFile,isNull);
      expect(find.text('Odbierz').hitTestable(),findsOneWidget);
      await tester.tap(find.text('Odrzuć'));
      await tester.pumpAndSettle();
      expect(state.sent,['accept','reject']);
      state.closeConnectionTransport();
    });
  }

  for (final reconnect in [false, true]) {
    testWidgets('Android document save and acknowledgement, reconnect=$reconnect', (tester) async {
      final state = await _mount(tester);
      final original = state.connect(approved: true);
      await state.offer('pusty.txt');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Odbierz'));
      await tester.pumpAndSettle();
      expect(state.sent, ['accept']);
      final completed = await tester.runAsync(() async {
        final opened = Completer<void>();
        final picker = Completer<String?>();
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(androidChannel, (call) async {
          if (call.method != 'saveFile') return null;
          opened.complete();
          return picker.future;
        });
        final pending = state.handleTransfer({'type': 'end'}, original, state.sendFrame!);
        await opened.future.timeout(const Duration(seconds: 5));
        if (reconnect) {
          state.disconnectConnection();
          state.connect();
        }
        picker.complete(reconnect ? null : 'content://sample/result');
        await pending;
        return true;
      });
      expect(completed, isTrue);
      await tester.pumpAndSettle();
      if (reconnect) {
        expect(find.text(_question), findsOneWidget);
        expect(state.sent, ['accept']);
        expect(state.lastSavedPath, isNull);
      } else {
        expect(find.text('Odebrane!'), findsOneWidget);
        expect(state.sent, ['accept', 'complete']);
        await tester.tap(find.text('Gotowe').hitTestable());
        await tester.pumpAndSettle();
        expect(state.transferPhase, 'idle');
        expect(state.shownPage, 'device');
      }
      state.closeConnectionTransport();
    });
  }

  // Drive the actual production handshake and send path through TCP. Only
  // Android's OS service and storage provider are replaced on the CI host.
  for (final (phoneStarts, pauseQueue) in [(true, false), (false, false), (true, true)]) {
    testWidgets('TCP dialogs on both peers, receiver initiates: $phoneStarts, pause: $pauseQueue', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(780, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final a = GlobalKey<_PhoneState>();
      final b = GlobalKey<_PhoneState>();
      final saved = <List<int>>[];
      String? stagedPath;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(androidChannel, (call) async {
        if (call.method != 'saveFile') return null;
        final path = call.arguments['stagedPath'] as String?;
        if (path == null) {
          saved.add(call.arguments['bytes'] as List<int>);
        } else {
          stagedPath = path;
          expect(call.arguments['bytes'], isNull);
          final staged = File(path);
          expect(await staged.length(), call.arguments['size']);
          saved.add(await staged.readAsBytes());
        }
        return 'content://sample/document/1';
      });
      await tester.pumpWidget(Row(textDirection: TextDirection.ltr, children: [
        Expanded(child: MaterialApp(home: _Phone(key: a))),
        Expanded(child: MaterialApp(home: _Phone(key: b))),
      ]));
      final receiver = a.currentState!;
      final sender = b.currentState!;
      sender.legacy = !phoneStarts;
      Finder button(GlobalKey<_PhoneState> key, String text) =>
          find.descendant(of: find.byKey(key), matching: find.widgetWithText(FilledButton, text));

      Future<void> run(Future<void> Function() work) async {
        final ok = await tester.runAsync(() async {
          await work().timeout(const Duration(seconds: 15));
          return true;
        });
        expect(ok, isTrue);
        await tester.pumpAndSettle();
      }

      Future<void> until(bool Function() ready) async {
        while (!ready()) {
          if (sender.connection == null || receiver.connection == null) {
            fail('${sender.connectionStatus} / ${receiver.connectionStatus}');
          }
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      }

      try {
        await run(() async {
          final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
          try {
            final accepted = server.first;
            final outgoing = await Socket.connect(server.address, server.port);
            final incoming = await accepted;
            receiver.attachConnection(phoneStarts ? outgoing : incoming, initiator: phoneStarts);
            sender.attachConnection(phoneStarts ? incoming : outgoing, initiator: !phoneStarts);
            await until(() => receiver.asksCode && sender.asksCode);
          } finally {
            await server.close();
          }
        });
        expect(find.text(_question), findsNWidgets(2));
        expect(receiver.verificationCode, sender.verificationCode);
        final approveReceiver = tester.widget<FilledButton>(button(a, _yes)).onPressed!;
        final approveSender = tester.widget<FilledButton>(button(b, _yes)).onPressed!;
        await run(() async {
          approveReceiver();
          await until(() => receiver.localApproved && sender.remoteApproved);
        });
        expect(receiver.verified || sender.verified, isFalse);
        expect(_asks, findsNWidgets(2));
        final bytes = Uint8List.fromList(List.generate((pauseQueue ? IncomingFile.memoryThreshold : chunkBytes) + 17, (i) => i % 251));
        await run(() async {
          approveSender();
          await until(() => receiver.verified && sender.verified &&
              sender.sendFrame != null && receiver.sendFrame != null);
          sender.addFiles([
            PlatformFile(name: 'Łódź.bin', bytes: bytes, size: bytes.length),
            if (phoneStarts) PlatformFile(name: 'second.bin', bytes: Uint8List(0), size: 0),
          ]);
          await sender.offerFile();
          await until(() => receiver.transferPhase == 'incoming');
        });
        expect(_asks, findsOneWidget);
        expect(find.text('Czekam\nna zgodę'), findsOneWidget);
        expect(find.text(phoneStarts ? 'Leci do Ciebie\n2 pliki' : 'Leci do\nCiebie plik'), findsOneWidget);
        expect(saved, isEmpty);
        if (phoneStarts) {
          expect(find.textContaining('Odbierz wszystkie'), findsOneWidget);
          await tester.tap(find.byType(Checkbox));
          await tester.pumpAndSettle();
        }
        final accept = tester.widget<FilledButton>(button(a, phoneStarts ? 'Odbierz 2 pliki' : 'Odbierz')).onPressed!;
        if (pauseQueue) {
          await tester.tap(find.text('Pauza po tym pliku'));
          await tester.pumpAndSettle();
          expect(sender.pauseAfter, isTrue);
          await run(() async {
            accept();
            await until(() => receiver.transferPhase == 'done' && sender.transferPhase == 'done');
          });
          expect(saved, hasLength(1));
          expect(sender.files.single.name, 'second.bin');
          expect(receiver.waitingForQueue, isTrue);
        }
        final proceed = pauseQueue
            ? tester.widget<FilledButton>(button(b, 'Wyślij dalej')).onPressed!
            : accept;
        await run(() async {
          proceed();
          if (pauseQueue) proceed();
          await until(() => receiver.transferPhase == 'done' && sender.transferPhase == 'done' && sender.files.isEmpty);
        });
        if (pauseQueue) {
          expect(stagedPath, isNotNull);
          expect(await tester.runAsync(() => File(stagedPath!).exists()), isFalse);
        }
        expect(sender.binaryChunks, phoneStarts);
        expect(receiver.binaryChunks, phoneStarts);
        expect(saved.first, orderedEquals(bytes));
        expect(saved.length, phoneStarts ? 2 : 1);
        if (phoneStarts) expect(saved.last, isEmpty);
        expect(find.text('Odebrane!'), findsOneWidget);
        expect(find.text('Wysłane!'), findsOneWidget);
        expect(button(b, 'Gotowe').hitTestable(), findsOneWidget);
      } finally {
        receiver.closeConnectionTransport();
        sender.closeConnectionTransport();
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });
  }
}
