import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

// Connects to a fake device instead of the network.
class _Desk extends MostApp {
  const _Desk();
  @override
  State<MostApp> createState() => _DeskState();
}

class _DeskState extends MostHomeState {
  final sent = <String>[];
  @override
  Future<void> connectPeer() async => update(() {
    connection = _Peer();
    sendFrame = (message) async => sent.add(message['type'] as String);
  });
  void confirm() {
    update(() => approval.local = approval.remote = true);
    sessionReady();
  }
}

DropDoneDetails _drop(List<String> paths) => DropDoneDetails(
  files: [for (final path in paths) DropItemFile(path)],
  localPosition: Offset.zero, globalPosition: Offset.zero);

void main() {
  testWidgets('Find in history, combine direction and name, clear the query', (tester) async {
    SharedPreferences.setMockInitialValues({
      'language': 'en',
      'recent': [
        TransferEntry('Łódź.txt', 12, true, DateTime.utc(2026)).encode(),
        TransferEntry('Other.txt', 14, false, DateTime.utc(2026)).encode(),
      ],
    });
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(MostApp(preferences: prefs));
    await tester.ensureVisible(find.byKey(const ValueKey('open-history')));
    await tester.tap(find.byKey(const ValueKey('open-history')));
    await tester.pumpAndSettle();
    final state = tester.state<MostHomeState>(find.byType(MostApp));
    expect(state.shownPage, 'history');
    await tester.enterText(find.byType(TextField), ' łÓDŹ ');
    await tester.pumpAndSettle();
    expect(find.text('Łódź.txt'), findsOneWidget);
    expect(find.text('Other.txt'), findsNothing);
    await tester.ensureVisible(find.text('Sent'));
    await tester.tap(find.text('Sent'));
    await tester.pumpAndSettle();
    expect(find.text('No matching entries'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Clear search'));
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(find.text('Other.txt'), findsOneWidget);
    expect(find.text('Łódź.txt'), findsNothing);
    expect(prefs.getStringList('recent'), hasLength(2));
  });

  testWidgets('A device drop never takes text waiting for another device', (tester) async {
    final folder = (await tester.runAsync(() => Directory.systemTemp.createTemp('most-drop-')))!;
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}${Platform.pathSeparator}a.txt')..writeAsStringSync('a');
    await tester.pumpWidget(const _Desk());
    final state = tester.state<_DeskState>(find.byType(_Desk));
    state.update(() {
      state.socket = _Udp();
      state.rememberPeer('a', 'Laptop', '192.168.1.24', {});
    });
    for (final duringDrop in [false, true]) {
      state.update(() => state.waitingText = duringDrop ? null : 'For another device');
      await tester.runAsync(() async {
        final drop = state.dropped(_drop([file.path]), peer: 'a');
        if (duringDrop) state.update(() => state.waitingText = 'For another device');
        await drop;
      });
      expect(state.connection, isNull);
      expect(state.sendOnConnect, isNull);
      expect(state.files, isEmpty);
      expect(state.waitingText, 'For another device');
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Dropped files wait on the start tile, or go straight to a device', (tester) async {
    late Directory folder;
    late String first, second;
    await tester.runAsync(() async {
      folder = await Directory.systemTemp.createTemp('most-drop-');
      first = (await File('${folder.path}${Platform.pathSeparator}a.txt').writeAsBytes([1])).path;
      second = (await File('${folder.path}${Platform.pathSeparator}b.txt').writeAsBytes([2, 3])).path;
    });
    addTearDown(() => folder.deleteSync(recursive: true));
    await tester.pumpWidget(const _Desk());
    final state = tester.state<_DeskState>(find.byType(_Desk));
    state.update(() {
      state.socket = _Udp();
      state.rememberPeer('a', 'Laptop salon', '192.168.1.24', {});
    });
    // On the start tile they wait for a device.
    await tester.runAsync(() => state.dropped(_drop([first])));
    await tester.pumpAndSettle();
    expect(state.files.single.name, 'a.txt');
    expect(state.connection, isNull);
    expect(find.text('1 plik'), findsOneWidget);
    // What already waits is never swept along with a drop on a device.
    await tester.runAsync(() => state.dropped(_drop([second]), peer: 'a'));
    await tester.pumpAndSettle();
    expect(state.files.single.name, 'a.txt');
    expect(state.connection, isNull);
    // Another name or address on that tile since the drop: they wait.
    for (final (name, address) in [('Dom', '192.168.1.24'), ('Laptop salon', '192.168.1.25')]) {
      state.update(state.files.clear);
      await tester.runAsync(() async {
        final drop = state.dropped(_drop([second]), peer: 'a');
        state.rememberPeer('a', name, address, {});
        await drop;
      });
      expect((state.files.single.name, state.connection, state.shownPage), ('b.txt', null, ''));
      state.rememberPeer('a', 'Laptop salon', '192.168.1.24', {});
    }
    // On a device: a connection, and the files only once it is confirmed.
    state.update(state.files.clear);
    await tester.runAsync(() => state.dropped(_drop([first, second]), peer: 'a'));
    await tester.pumpAndSettle();
    expect(state.shownPage, 'device');
    expect(state.files, hasLength(2));
    expect(state.sent, isEmpty);
    await tester.runAsync(() async {
      state.confirm();
      for (var i = 0; i < 200 && state.sent.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    expect(state.sent, ['offer']);
    // During a transfer another drop follows it, once.
    final third = await tester.runAsync(() async =>
        (await File('${folder.path}${Platform.pathSeparator}c.txt').writeAsBytes([4])).path);
    await tester.runAsync(() => state.dropped(_drop([first, third!]), session: true));
    expect(state.files, hasLength(3));
    expect(state.following.single.name, 'c.txt');
    expect(state.sent, ['offer']);
    // On the start tile it only waits.
    final fourth = await tester.runAsync(() async =>
        (await File('${folder.path}${Platform.pathSeparator}d.txt').writeAsBytes([5])).path);
    await tester.runAsync(() => state.dropped(_drop([fourth!])));
    expect(state.waitingFiles.single.name, 'd.txt');
    expect(state.following.single.name, 'c.txt');
    state.closeConnectionTransport();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Files dropped on what a device sent before it left join the ones that wait', (tester) async {
    final folder = (await tester.runAsync(() => Directory.systemTemp.createTemp('most-drop-')))!;
    addTearDown(() => folder.deleteSync(recursive: true));
    String file(String name) =>
        (File('${folder.path}${Platform.pathSeparator}$name')..writeAsStringSync(name)).path;
    await tester.pumpWidget(const _Desk());
    final state = tester.state<_DeskState>(find.byType(_Desk));
    await tester.runAsync(() => state.dropped(_drop([file('a.txt')])));
    state.update(() {
      state.partedFrom = PeerLook('Laptop salon', Glyph.laptop, toneBook.of('Laptop salon'));
      state.incomingName = 'raport.pdf';
      state.transferPhase = 'done';
      state.page = 'transfer';
    });
    await tester.pump();
    expect(find.text('Od: Laptop salon'), findsOneWidget);
    await tester.runAsync(() => state.dropped(_drop([file('b.txt')]), session: true));
    await tester.pump();
    expect([for (final item in state.waitingFiles) item.name], ['a.txt', 'b.txt']);
    expect((state.shownPage, state.transferPhase, state.partedFrom), ('', 'idle', null));
    expect(state.connection, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Advanced settings hold diagnostics and the compatibility mode', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1240, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({'language': 'pl'});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(MostApp(preferences: prefs));
    await tester.tap(find.byTooltip('Ustawienia'));
    await tester.pumpAndSettle();
    expect(find.text('Skróty klawiaturowe'), findsNothing);
    expect(find.text('Diagnostyka transferu'), findsNothing);
    await tester.ensureVisible(find.byKey(const ValueKey('open-advanced')));
    await tester.tap(find.byKey(const ValueKey('open-advanced')));
    await tester.pumpAndSettle();
    expect(find.text('Diagnostyka transferu'), findsOneWidget);
    final state = tester.state<MostHomeState>(find.byType(MostApp));
    expect(state.supportsBinaryChunks, isTrue);
    await tester.tap(find.text('Tryb zgodności'));
    await tester.pumpAndSettle();
    expect(state.supportsBinaryChunks, isFalse);
    expect(prefs.getBool('legacyMode'), isTrue);
    await tester.tap(find.byKey(const ValueKey('back')));
    await tester.pumpAndSettle();
    expect(find.text('Nazwa urządzenia'), findsOneWidget);
  });

  testWidgets('Interrupted transfers: choose how long the received part is kept', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1240, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({'language': 'pl'});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(MostApp(preferences: prefs));
    await tester.tap(find.byTooltip('Ustawienia'));
    await tester.pumpAndSettle();
    final state = tester.state<MostHomeState>(find.byType(MostApp));
    expect(state.partials.hours, 24);
    await tester.ensureVisible(find.text('Przerwane transfery'));
    expect(find.text('Brak niedokończonych plików'), findsOneWidget);
    await tester.tap(find.text('1 godzinę'));
    await tester.pumpAndSettle();
    expect(state.partials.hours, 1);
    expect(prefs.getInt('resumeHours'), 1);
    await tester.tap(find.text('Nie'));
    await tester.pumpAndSettle();
    expect(state.partials.enabled, isFalse);
    expect(prefs.getInt('resumeHours'), 0);
  });

  testWidgets('What is new opens from About as a reminder; only after an update can it be dismissed for this version', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1240, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({'language': 'pl'});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(MostApp(preferences: prefs));
    await tester.tap(find.byTooltip('Ustawienia'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('about-news')));
    await tester.tap(find.byKey(const ValueKey('about-news')));
    await tester.pumpAndSettle();
    expect(find.text('Co nowego\nwe Flit'), findsOneWidget);
    expect(find.textContaining(appVersion), findsWidgets);
    // From About: no "don't show again", and closing remembers nothing.
    expect(find.byKey(const ValueKey('news-never')), findsNothing);
    expect(find.text('Wcześniejsze wersje'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('news-close')));
    await tester.tap(find.byKey(const ValueKey('news-close')));
    await tester.pumpAndSettle();
    expect(find.text('Co nowego\nwe Flit'), findsNothing);
    expect(prefs.getString('newsSeen'), isNull);
    // After an update the app opens it by itself, with the checkbox.
    final state = tester.state<MostHomeState>(find.byType(MostApp));
    state.update(() => state.showNews = true);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('news-never')));
    await tester.tap(find.byKey(const ValueKey('news-never')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('news-close')));
    await tester.tap(find.byKey(const ValueKey('news-close')));
    await tester.pumpAndSettle();
    expect(find.text('Co nowego\nwe Flit'), findsNothing);
    expect(prefs.getString('newsSeen'), appVersion);
  });

  testWidgets('Tray and notification settings are independent and opt in', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pl'});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(MostApp(preferences: prefs));
    final state = tester.state<MostHomeState>(find.byType(MostApp));
    expect(state.notices || state.toTray, isFalse);
    await tester.tap(find.byTooltip('Ustawienia'));
    await tester.pumpAndSettle();
    for (final label in ['Zamykaj do zasobnika', 'Powiadomienia Windows', 'Zamykaj do zasobnika']) {
      final item = find.text(label);
      await tester.ensureVisible(item);
      await tester.pumpAndSettle();
      await tester.tap(item);
      await tester.pumpAndSettle();
    }
    expect(prefs.getBool('toTray'), isFalse);
    expect(prefs.getBool('notices'), isTrue);
    expect(find.text('Wyślij powiadomienie testowe'), findsOneWidget);
  });

  testWidgets('Copy only the chosen local IP address', (tester) async {
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = call.arguments['text'] as String;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(const MostApp());
    final state = tester.state<MostHomeState>(find.byType(MostApp));
    state.addresses = ['192.0.2.1', '192.0.2.2'];
    state.openPage('link');
    await tester.pumpAndSettle();
    final button = find.byTooltip('Kopiuj adres IP').last;
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(copied, '192.0.2.2');
  });

  for (final size in [const Size(1200, 800), const Size(440, 500)]) {
    testWidgets('The pairing page shows the code of the chosen address at $size', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MostApp());
      final state = tester.state<MostHomeState>(find.byType(MostApp));
      state.update(() {
        state.socket = _Udp();
        state.addresses = ['192.168.1.5', '10.0.0.5'];
      });
      state.openPage('link');
      await tester.pumpAndSettle();
      expect(find.byType(QrImageView), findsOneWidget);
      await tester.ensureVisible(find.text('Pokaż kod'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pokaż kod'));
      await tester.pumpAndSettle();
      expect(state.shownQr, '10.0.0.5');
      expect(find.text('Pokazany'), findsOneWidget);
    });
  }

  testWidgets('In a wide window the usual answer is large, unless the file can run code', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const _Desk());
    final state = tester.state<_DeskState>(find.byType(_Desk));
    double height(String key) => tester.getSize(find.byKey(ValueKey(key))).height;
    for (final (name, large, small) in [
      ('zdjecie.jpg', 'offer-accept', 'offer-decline'),
      ('instalator.exe', 'offer-decline', 'offer-accept'),
    ]) {
      state.update(() {
        state.connection = _Peer();
        state.approval.local = state.approval.remote = true;
        state.incomingName = name;
        state.transferPhase = 'incoming';
      });
      await tester.pumpAndSettle();
      expect(height(large), greaterThan(300), reason: name);
      expect(height(small), lessThan(100), reason: name);
    }
    // A transfer has the whole width, with the buttons under it.
    state.update(() {
      state.incomingName = null;
      state.batch = [for (final name in ['a.txt', 'b.txt', 'c.txt']) PlatformFile(name: name, size: 1)];
      state.batchSent = 1;
      state.outgoingName = 'b.txt';
      state.transferPhase = 'sending';
      state.page = 'transfer';
    });
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(LevelTile)).width, 1240);
    for (final name in ['a.txt', 'c.txt']) {
      expect(find.text(name), findsOneWidget);
    }
    expect(find.text('b.txt'), findsNWidgets(2));
    expect(tester.getTopLeft(find.byKey(const ValueKey('transfer-stop'))).dy,
        greaterThan(tester.getBottomLeft(find.byType(LevelTile)).dy));
    state.closeConnectionTransport();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('File queue supports multiple items and removal in a narrow window', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(440, 500);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const MostApp());
    final state = tester.state<MostHomeState>(find.byType(MostApp));
    state.addFiles([for (final name in ['a.txt', 'b.txt', 'a.txt'])
      PlatformFile(name: name, path: name, size: 12)]);
    await tester.pumpAndSettle();
    expect(find.text('2 pliki'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('start-list')));
    await tester.pumpAndSettle();
    expect(find.text('2 pliki, 24 B'), findsOneWidget);
    final remove = find.byTooltip('Usuń z listy').first;
    await tester.ensureVisible(remove);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(state.files.single.name, 'b.txt');
  });
}
