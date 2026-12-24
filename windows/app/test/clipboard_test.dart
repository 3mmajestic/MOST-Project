import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

// Ctrl+V in the window, with a stand-in for the native clipboard.

final _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

class _Udp extends Fake implements RawDatagramSocket {
  @override
  void close() {}
}

class _Peer extends Fake implements Socket {
  @override
  InternetAddress get remoteAddress => InternetAddress('192.168.1.24');
  @override
  void destroy() {}
}

void main() {
  final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('pl.majestic.most/desktop');
  Object? native;
  String? text;
  var reads = 0;

  setUp(() {
    native = text = null;
    reads = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'clipboard') return null;
      reads++;
      if (native is Exception) throw native as Exception;
      return native;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async =>
        call.method == 'Clipboard.getData' && text != null ? {'text': text} : null);
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });

  Future<void> press(WidgetTester tester, [LogicalKeyboardKey held = LogicalKeyboardKey.control,
      LogicalKeyboardKey key = LogicalKeyboardKey.keyV]) async {
    final state = tester.state<MostHomeState>(find.byType(MostApp));
    // Files are read in real time.
    await tester.runAsync(() async {
      await tester.sendKeyDownEvent(held);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(held);
      for (var i = 0; i < 500 && state.pasting; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    expect(state.pasting, isFalse);
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> close(WidgetTester tester) async {
    tester.state<MostHomeState>(find.byType(MostApp)).closeConnectionTransport();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 10));
  }

  test('The name of a pasted image', () {
    final at = DateTime(2026, 1, 5, 7, 8, 9);
    expect(pastedImageName(at, english: false), 'Obraz 2026-01-05 07.08.09.png');
    expect(pastedImageName(at, english: true), 'Image 2026-01-05 07.08.09.png');
    expect(validTransferName(pastedImageName(at, english: false)), isTrue);
    expect(isPng(_png), isTrue);
    expect(isPng(_png.sublist(0, 8)), isFalse);
    expect(isPng(utf8.encode('GIF89a and more')), isFalse);
  });

  testWidgets('Copied files wait on the list', (tester) async {
    final folder = Directory.systemTemp.createTempSync('most-paste-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final paths = [for (final name in ['a.txt', 'ż #1 %20.txt'])
      (File('${folder.path}${Platform.pathSeparator}$name')..writeAsStringSync(name)).path];
    await tester.pumpWidget(const MostApp());
    final state = tester.state<MostHomeState>(find.byType(MostApp));
    native = {'paths': paths};
    await press(tester);
    expect([for (final file in state.files) (file.name, file.path)], [('a.txt', paths[0]), ('ż #1 %20.txt', paths[1])]);
    // The same files again change nothing; Shift+Insert does the same.
    await press(tester, LogicalKeyboardKey.shift, LogicalKeyboardKey.insert);
    expect(reads, 2);
    expect(state.files, hasLength(2));
    // A path that cannot be opened adds nothing at all.
    native = {'paths': [paths[0], '']};
    state.update(state.files.clear);
    await press(tester);
    expect(state.files, isEmpty);
    await close(tester);
  });

  testWidgets('A screenshot becomes a PNG file with the same bytes', (tester) async {
    await tester.pumpWidget(const MostApp());
    final state = tester.state<MostHomeState>(find.byType(MostApp));
    native = {'image': _png};
    await press(tester);
    final file = state.files.single;
    addTearDown(() => File(file.path!).parent.deleteSync(recursive: true));
    expect(file.name, matches(r'^Obraz \d{4}-\d\d-\d\d \d\d\.\d\d\.\d\d\.png$'));
    expect(File(file.path!).readAsBytesSync(), _png);
    expect(file.path, startsWith(folderPackRoot.path));
    // Something else under the name of an image is refused.
    state.update(state.files.clear);
    native = {'image': Uint8List.fromList(utf8.encode('not a picture'))};
    await press(tester);
    expect(state.files, isEmpty);
    await close(tester);
  });

  testWidgets('A text opens the window for text and is not sent', (tester) async {
    await tester.pumpWidget(const MostApp());
    final state = tester.state<MostHomeState>(find.byType(MostApp));
    // An office program adds a picture of the copied text.
    native = {'image': _png};
    text = 'Długa 12';
    await press(tester);
    expect(state.files, isEmpty);
    expect(state.composingText, isTrue);
    expect(state.waitingText, isNull);
    expect(tester.widget<TextField>(find.byKey(const ValueKey('text-compose'))).controller!.text, 'Długa 12');
    // The window for text takes the keys itself.
    final before = reads;
    await press(tester);
    expect(reads, before);
    // A browser adds the address of a copied picture.
    state.closeComposer(discard: true);
    await tester.pump(const Duration(seconds: 1));
    text = 'https://example.com/a.png';
    await press(tester);
    addTearDown(() => File(state.files.single.path!).parent.deleteSync(recursive: true));
    expect(state.files, hasLength(1));
    expect(state.composingText, isFalse);
    await close(tester);
  });

  testWidgets('Without the native part a text still works', (tester) async {
    await tester.pumpWidget(const MostApp());
    final state = tester.state<MostHomeState>(find.byType(MostApp));
    // An empty answer is what Dart gets for a method nobody handles.
    messenger.setMockMessageHandler(channel.name, (_) async => null);
    text = 'Długa 12';
    await press(tester);
    expect(state.composingText, isTrue);
    expect(tester.widget<TextField>(find.byKey(const ValueKey('text-compose'))).controller!.text, 'Długa 12');
    state.closeComposer(discard: true);
    await tester.pump(const Duration(seconds: 1));
    // Files or a picture may be there: it does not say that there are none.
    text = null;
    await press(tester);
    expect(find.textContaining('Nie udało się odczytać schowka'), findsOneWidget);
    expect(state.files, isEmpty);
    await close(tester);
  });

  testWidgets('The clipboard is read only for Ctrl+V on a page for files', (tester) async {
    await tester.pumpWidget(const MostApp());
    final state = tester.state<MostHomeState>(find.byType(MostApp));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.alt);
    await press(tester);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.alt);
    for (final page in ['settings', 'history', 'security']) {
      state.update(() => state.page = page);
      await tester.pump(const Duration(seconds: 1));
      await press(tester);
    }
    state.update(() { state.page = ''; state.riskPending = true; });
    await tester.pump(const Duration(seconds: 1));
    await press(tester);
    expect(reads, 0);
    state.update(() => state.riskPending = false);
    await tester.pump(const Duration(seconds: 1));
    // Nothing to paste, and a window that cannot read it: only a message.
    await press(tester);
    expect(find.text('W schowku nie ma pliku, obrazu ani tekstu.'), findsOneWidget);
    native = PlatformException(code: 'too-large');
    await press(tester);
    expect(find.textContaining('za duży'), findsOneWidget);
    expect(state.files, isEmpty);
    await close(tester);
  });

  testWidgets('On an open device pasted files are offered at once', (tester) async {
    final folder = Directory.systemTemp.createTempSync('most-paste-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final path = (File('${folder.path}${Platform.pathSeparator}a.txt')..writeAsStringSync('a')).path;
    await tester.pumpWidget(const MostApp());
    final state = tester.state<MostHomeState>(find.byType(MostApp));
    final sent = <Object?>[];
    void link() => state.update(() {
      state.socket = _Udp();
      state.connection = _Peer();
      state.approval.local = state.approval.remote = true;
      state.sendFrame = (message) async => sent.add(message['type']);
      state.page = 'device';
    });
    link();
    await tester.pump(const Duration(seconds: 1));
    // The session ends while another program hands over its clipboard.
    await tester.runAsync(() async {
      final slow = Completer<Object?>();
      messenger.setMockMethodCallHandler(channel, (_) => slow.future);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      expect(state.pasting, isTrue);
      link();
      slow.complete({'paths': [path]});
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    expect(state.pasting, isFalse);
    expect(state.files, isEmpty);
    expect(sent, isEmpty);
    messenger.setMockMethodCallHandler(channel, (_) async => {'paths': [path]});
    await press(tester);
    await tester.runAsync(() async {
      for (var i = 0; i < 200 && sent.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    expect(sent, ['offer']);
    await close(tester);
  });
}
