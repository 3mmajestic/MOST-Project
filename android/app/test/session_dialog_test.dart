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

class _Client extends Fake implements Socket {
  bool closed = false;
  @override
  InternetAddress get remoteAddress => InternetAddress('192.168.1.24');
  @override
  void destroy() => closed = true;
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
  _Client connect({bool approved = false, bool codeReady = true}) {
    final client = _Client();
    setState(() {
      connection = client;
      verificationCode = codeReady ? _code : null;
      approval.local = approval.remote = approved;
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
    theme: ThemeData.dark(useMaterial3: true),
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
    expect(find.textContaining('Akceptuj wszystkie'), findsNothing);
    expect(find.text('Akceptuj .apk').hitTestable(), findsOneWidget);
    expect(state.incomingFile, isNull);
    state.closeConnectionTransport();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Code dialog over settings, waiting for peer and no accidental dismissal', (tester) async {
    final state = await _mount(tester);
    await tester.tap(find.text('Ustawienia'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField));
    await tester.pump();
    state.connect();
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('12AB 34CD 56EF 7890').hitTestable(), findsOneWidget);
    expect(find.text('192.168.1.24'), findsOneWidget);
    expect(find.text('Pozostało: 90 s'), findsOneWidget);
    await tester.tapAt(const Offset(4, 4));
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byType(Dialog), findsOneWidget);
    expect(state.accepts, 0);
    await tester.tap(find.text('Potwierdź'));
    await tester.pump();
    expect(state.verified, isFalse);
    expect(state.accepts, 1);
    expect(find.text('Potwierdź'), findsNothing);
    expect(find.textContaining('Czekam na potwierdzenie'), findsOneWidget);
    state.peerApproves();
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(state.tab, 2);
    expect(state.verified, isTrue);
    state.closeConnectionTransport();
  });

  testWidgets('No approval before key exchange, reject closes only this connection', (tester) async {
    final state = await _mount(tester);
    final client = state.connect(codeReady: false);
    await tester.pump();
    expect(find.text('Potwierdź'), findsNothing);
    await tester.tap(find.text('Odrzuć'));
    await tester.pump();
    expect(client.closed, isTrue);
    expect(find.byType(Dialog), findsNothing);
    expect(state.verified, isFalse);
  });

  testWidgets('Expiry removes the prompt and stale callbacks cannot control a new session', (tester) async {
    final state = await _mount(tester);
    state.connect();
    await tester.pump();
    final oldYes = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Potwierdź')).onPressed!;
    final oldNo = tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Odrzuć')).onPressed!;
    state.disconnectConnection(reason: 'Czas weryfikacji minął · połącz ponownie');
    await tester.pump();
    expect(find.byType(Dialog), findsNothing);
    final next = state.connect();
    await tester.pump();
    oldYes();
    oldNo();
    expect(next.closed, isFalse);
    expect(state.accepts, 0);
    state.peerApproves();
    await tester.pump();
    await tester.tap(find.text('Potwierdź'));
    await tester.pump();
    expect(state.verified, isTrue);
    expect(find.byType(Dialog), findsNothing);
    state.closeConnectionTransport();
  });

  for (final size in [const Size(320, 568), const Size(640, 320), const Size(800, 640)]) {
    testWidgets('Decisions above scrolled workspace and long file name at $size', (tester) async {
      final state = await _mount(tester, size: size, scale: size.width == 320 ? 1.4 : 1);
      await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -180));
      await tester.pumpAndSettle();
      state.connect();
      await tester.pumpAndSettle();
      expect(find.text('Potwierdź').hitTestable(), findsOneWidget);
      expect(find.text('Odrzuć').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Potwierdź'));
      state.peerApproves();
      final name = '${'ż' * 170}.txt';
      await state.offer(name, bytes: 2048);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text(name), findsOneWidget);
      expect(find.text('2.0 KiB'), findsOneWidget);
      expect(find.text('Akceptuj').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Odrzuć'));
      await tester.pumpAndSettle();
      expect(state.sent, ['reject']);
      expect(state.verified, isTrue);
      expect(find.byType(Dialog), findsNothing);
      state.closeConnectionTransport();
    });
  }

  for (final size in [const Size(360, 792), const Size(320, 568), const Size(640, 320)]) {
    testWidgets('Send stays centered and actions stay visible at $size', (tester) async {
      final state = await _mount(tester, size: size, scale: size.width == 320 ? 1.4 : 1);
      final client = state.connect(approved: true);
      state.clearTransfer();
      final file = PlatformFile(name: '${'x' * 84}.txt', size: 1024);
      state.addFiles([file]);
      await tester.pumpAndSettle();
      final send = find.text('Wyślij · 1').hitTestable();
      expect(send, findsOneWidget);
      expect(tester.getCenter(send).dy, greaterThan(size.height / 2));
      state.update(() {
        state.batch = [file];
        state.transferPhase = 'sending';
        state.transferTotal = file.size;
        state.transferBytes = 512;
      });
      await tester.pumpAndSettle();
      final panel = find.byKey(const ValueKey('session-content'));
      expect(tester.getCenter(panel).dy, closeTo(size.height / 2, 1));
      expect(find.text('Anuluj').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Wstrzymaj').hitTestable());
      await tester.pumpAndSettle();
      expect(state.paused, isTrue);
      await tester.tap(find.text('Wznów').hitTestable());
      await tester.pumpAndSettle();
      expect(state.paused, isFalse);
      state.update(() => state.transferPhase = 'awaiting');
      await state.handleTransfer({'type':'complete', 'repeat':true}, client, state.sendFrame!);
      await tester.pumpAndSettle();
      expect(tester.getCenter(panel).dy, closeTo(size.height / 2, 1));
      expect(find.text('Wysłano pomyślnie'), findsOneWidget);
      await tester.tap(find.text('Kolejny transfer').hitTestable());
      await tester.pumpAndSettle();
      expect(state.verified, isTrue);
      expect(find.byType(Dialog), findsNothing);
      expect(find.textContaining('SHA-256'), findsNothing);
      state.closeConnectionTransport();
    });
  }

  for (final action in ['timeout', 'resume twice', 'cancel']) {
    testWidgets('Pause during a pending chunk write: $action', (tester) async {
      final state = await _mount(tester);
      final client = state.connect(approved: true);
      final bytes = Uint8List(chunkBytes + 1);
      final file = PlatformFile(name: 'two.bin', size: bytes.length, bytes: bytes);
      state.addFiles([file]);
      state.update(() {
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
      final pause = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Wstrzymaj')).onPressed!;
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
        await tester.tap(find.text('Anuluj').hitTestable());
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
        await tester.tap(find.text('Wznów').hitTestable());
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
      expect(find.byType(Dialog), findsNothing);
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
      expect(find.byType(Dialog), findsNothing);
      expect(find.descendant(of: find.byType(SnackBar), matching: find.text(state.transferStatus)),
          findsOneWidget);
      state.closeConnectionTransport();
    });
  }

  testWidgets('Shared background spans tabs and settings without a transfer card', (tester) async {
    final state = await _mount(tester, size: const Size(360, 792));
    final waves = find.byKey(const ValueKey('most-background'));
    state.connect(approved: true);
    state.clearTransfer();
    await tester.pumpAndSettle();
    final surface = tester.element(waves);
    expect(tester.getSize(waves).height, greaterThan(550));
    for (final tab in ['Odbierz', 'Ustawienia']) {
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      expect(tester.element(waves), same(surface));
    }
    for (final page in ['profile', 'advanced', 'about']) {
      state.update(() => state.page = page);
      await tester.pumpAndSettle();
      expect(tester.element(waves), same(surface));
      expect(find.textContaining('192.168.1.24'), findsNothing);
      expect(find.byTooltip('Rozłącz'), findsNothing);
      expect(find.text('Kolejny transfer'), findsNothing);
    }
    state.update(() => state.motion = false);
    await tester.pumpAndSettle();
    expect(waves, findsNothing);
    state.closeConnectionTransport();
  });

  testWidgets('Identical names require a fresh decision and only one accept frame', (tester) async {
    final state = await _mount(tester);
    await tester.tap(find.text('Odbierz'));
    await tester.pumpAndSettle();
    state.connect(approved: true);
    await state.offer('Łódź.zip');
    await tester.pump();
    final accept = find.widgetWithText(FilledButton, 'Akceptuj');
    final stale = tester.widget<FilledButton>(accept).onPressed!;
    await tester.tap(find.text('Odrzuć'));
    await state.offer('Łódź.zip');
    await tester.pump();
    stale();
    expect(state.sent, ['reject']);
    final current = tester.widget<FilledButton>(accept).onPressed!;
    current();
    current();
    await tester.pumpAndSettle();
    expect(state.sent, ['reject', 'accept']);
    expect(find.text('Odbieranie pliku'), findsOneWidget);
    await tester.tap(find.text('Anuluj odbiór'));
    await tester.pump();
    expect(find.byType(Dialog), findsNothing);
    expect(state.connection, isNull);
  });

  testWidgets('File offer times out over settings, never opens a picker', (tester) async {
    final state = await _mount(tester);
    await tester.tap(find.text('Ustawienia'));
    await tester.pumpAndSettle();
    final client = state.connect(approved: true);
    await state.offer('test.txt');
    await tester.pump();
    expect(find.text('Odebrać plik?'), findsOneWidget);
    await tester.pump(const Duration(minutes: 2, seconds: 1));
    expect(client.closed, isTrue);
    expect(find.byType(Dialog), findsNothing);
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
      await tester.tap(find.text('Akceptuj (2)'));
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
        await tester.tap(find.text('Pytaj osobno'));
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
      expect(find.text('Akceptuj').hitTestable(),findsOneWidget);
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
      await tester.pump();
      await tester.tap(find.text('Akceptuj'));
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
        expect(find.text('Porównaj kody'), findsOneWidget);
        expect(state.sent, ['accept']);
        expect(state.lastSavedPath, isNull);
      } else {
        expect(find.text('Plik zapisany'), findsOneWidget);
        expect(state.sent, ['accept', 'complete']);
        await tester.tap(find.text('Zakończ sesję').hitTestable());
        await tester.pump();
        expect(find.byType(Dialog), findsNothing);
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
            await until(() => receiver.verificationCode != null && sender.verificationCode != null);
          } finally {
            await server.close();
          }
        });
        expect(find.text('Porównaj kody'), findsNWidgets(2));
        expect(receiver.verificationCode, sender.verificationCode);
        final approveReceiver = tester.widget<FilledButton>(button(a, 'Potwierdź')).onPressed!;
        final approveSender = tester.widget<FilledButton>(button(b, 'Potwierdź')).onPressed!;
        await run(() async {
          approveReceiver();
          await until(() => receiver.localApproved && sender.remoteApproved);
        });
        expect(receiver.verified || sender.verified, isFalse);
        expect(find.byType(Dialog), findsNWidgets(2));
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
        expect(find.byType(Dialog), findsNWidgets(2));
        expect(find.text('Oczekiwanie na odbiorcę'), findsOneWidget);
        expect(find.text('Odebrać plik?'), findsOneWidget);
        expect(saved, isEmpty);
        if (phoneStarts) {
          expect(find.textContaining('Akceptuj wszystkie'), findsOneWidget);
          await tester.tap(find.byType(Checkbox));
          await tester.pumpAndSettle();
        }
        final accept = tester.widget<FilledButton>(button(a, phoneStarts ? 'Akceptuj (2)' : 'Akceptuj')).onPressed!;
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
            ? tester.widget<FilledButton>(button(b, 'Wznów kolejkę')).onPressed!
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
        expect(find.text('Plik zapisany'), findsOneWidget);
        expect(find.text('Wysłano pomyślnie'), findsOneWidget);
        expect(button(b, 'Kolejny transfer').hitTestable(), findsOneWidget);
      } finally {
        receiver.closeConnectionTransport();
        sender.closeConnectionTransport();
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });
  }
}
