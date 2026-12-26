import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/device_profile.dart';
import 'package:most/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

// What the app does differently on an iPhone, played on a computer. Prepared
// answers stand in for the native side (ios/app/AppDelegate.swift).

class _Udp extends Fake implements RawDatagramSocket {
  bool closed = false;
  @override
  void close() => closed = true;
}

class _Peer extends Fake implements Socket {
  @override
  InternetAddress get remoteAddress => InternetAddress('192.168.1.182');
  @override
  void destroy() {}
}

class _Phone extends MostHome {
  const _Phone();
  @override
  State<MostHome> createState() => _PhoneState();
}

class _PhoneState extends MostHomeState {
  int starts = 0;
  @override
  Future<void> startDiscovery() async => starts++;
}

typedef _Answers = Map<String, Object? Function(dynamic arguments)>;

Future<void> _onIphone(WidgetTester tester, _Answers answers,
    Future<void> Function(_PhoneState state, List<String> calls) body) async {
  iphoneForTests = '/telefon';
  addTearDown(() => iphoneForTests = null);
  final calls = <String>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(androidChannel, (call) async {
    calls.add(call.method);
    return answers[call.method]?.call(call.arguments);
  });
  addTearDown(() => messenger.setMockMethodCallHandler(androidChannel, null));
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(412, 880);
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({'onboarded': true, 'newsSeen': appVersion});
  await tester.pumpWidget(const MaterialApp(home: _Phone()));
  await tester.pumpAndSettle();
  calls.clear();
  await body(tester.state<_PhoneState>(find.byType(_Phone)), calls);
  await tester.pumpWidget(const SizedBox.shrink());
}

// Lets the prepared answers arrive and the screen follow.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  test('The neighbours are the /24 of each local address, without this phone', () {
    final hosts = neighbourAddresses(['192.168.1.20', '100.70.1.2', '8.8.8.8']);
    expect(hosts, hasLength(253));
    expect(hosts, containsAll(['192.168.1.1', '192.168.1.254']));
    expect(hosts, isNot(contains('192.168.1.20')));
    expect(hosts, isNot(contains('192.168.1.255')));
    expect(neighbourAddresses(const []), isEmpty);
  });

  test('The names that iOS gives to phones become the ones people know', () {
    expect(iphoneModel('iPhone15,4'), 'iPhone 15');
    expect(iphoneModel('iPhone18,4'), 'iPhone Air');
    expect(iphoneModel('iPad14,1'), 'iPad');
    for (final unknown in ['iPhone99,1', 'iPhone', 'arm64', '', null]) {
      expect(iphoneModel(unknown), 'iPhone');
    }
    // Other devices accept such a name.
    expect(PhoneProfile.clean(iphoneModel('iPhone12,8')), 'iPhone SE (2nd)');
  });

  test('Only a complete answer of the native side is a file', () {
    final file = nativeFile({'path': '/telefon/a.txt', 'name': 'a.txt', 'size': 3})!;
    expect((file.path, file.name, file.size), ('/telefon/a.txt', 'a.txt', 3));
    for (final wrong in [null, 'a.txt', <String, Object>{}, {'path': '/a', 'name': 'a'}, {'path': '/a', 'name': 'a', 'size': '3'}]) {
      expect(nativeFile(wrong), isNull);
    }
  });

  testWidgets('A blocked local network is named and leads to the settings', (tester) async {
    var sent = 0;
    var denied = true;
    await _onIphone(tester, {'udpSend': (_) => sent, 'localNetworkDenied': (_) => denied}, (state, calls) async {
      state.update(() {
        state.socket = _Udp();
        state.addresses = ['192.168.1.20'];
      });
      state.announce();
      await _settle(tester);
      expect(calls, ['udpSend', 'localNetworkDenied']);
      expect(state.discoveryStatus, iosNetworkDenied);
      final settings = find.byKey(const ValueKey('network-settings'));
      // Said once: on the large tile, or under the devices that are still heard.
      final line = find.textContaining('Prywatność i ochrona');
      expect((settings.evaluate().length, line.evaluate().length), (1, 0));
      state.update(() => state.peers['a'] = ('Laptop', '192.168.1.30', DateTime.now()));
      await _settle(tester);
      expect((settings.evaluate().length, line.evaluate().length), (1, 1));
      state.update(() => state.peers.clear());
      await _settle(tester);
      await tester.ensureVisible(settings);
      await tester.tap(settings);
      await _settle(tester);
      expect(calls.last, 'openSettings');

      // Allowed there: the next question to the whole network goes out at
      // once, not after the usual fifteen seconds.
      sent = 253;
      denied = false;
      calls.clear();
      state.announce();
      await _settle(tester);
      expect(calls, ['udpSend', 'localNetworkDenied']);
      expect(state.discoveryStatus, 'Wyszukiwanie aktywne');
      expect(settings, findsNothing);

      // With a device around there is nothing to ask about.
      state.update(() => state.peers['a'] = ('Laptop', '192.168.1.30', DateTime.now()));
      calls.clear();
      state.iosAnnounce(sweep: true);
      await _settle(tester);
      expect(calls, ['udpSend']);
    });
  });

  testWidgets('After a break the ports open again, unless discovery was turned off', (tester) async {
    await _onIphone(tester, {}, (state, calls) async {
      final first = _Udp();
      state.socket = first;
      state.iosLifecycle(AppLifecycleState.paused);
      expect(first.closed, isTrue);
      state.iosLifecycle(AppLifecycleState.resumed);
      expect(state.starts, 1);

      state.socket = _Udp();
      state.iosLifecycle(AppLifecycleState.paused);
      state.setVisible(false);
      state.iosLifecycle(AppLifecycleState.resumed);
      expect(state.starts, 1);

      // A session keeps its ports, and they open again when it is over.
      final second = _Udp();
      state.socket = second;
      state.connection = _Peer();
      state.iosLifecycle(AppLifecycleState.paused);
      state.iosLifecycle(AppLifecycleState.resumed);
      expect(second.closed, isFalse);
      expect(state.starts, 1);
      state.connection = null;
      unawaited(state.iosRestart());
      expect(second.closed, isTrue);
      await tester.pump(const Duration(milliseconds: 300));
      expect(state.starts, 2);
      expect(state.iosResume, isFalse);

      // The return falls into a start that is still going: not forgotten.
      state.starting = true;
      state.iosLifecycle(AppLifecycleState.paused);
      state.iosLifecycle(AppLifecycleState.resumed);
      expect(state.starts, 2);
      expect(state.iosResume, isTrue);
      state.starting = false;
      await state.iosRestart();
      expect(state.starts, 3);

      // Turned off in the short wait for the ports: stays off.
      state.socket = _Udp();
      state.iosResume = true;
      unawaited(state.iosRestart());
      state.setVisible(false);
      await tester.pump(const Duration(milliseconds: 300));
      expect(state.starts, 3);

      // Turned off between the end of a session and the restart it asked for.
      await state.iosRestart();
      expect(state.starts, 3);

      // Away again in that wait: the ports open after the next return.
      state.socket = _Udp();
      state.iosResume = true;
      unawaited(state.iosRestart());
      state.appVisible = false;
      await tester.pump(const Duration(milliseconds: 300));
      expect(state.starts, 3);
      state.appVisible = true;
      state.iosLifecycle(AppLifecycleState.resumed);
      expect(state.starts, 4);
      expect(state.iosResume, isFalse);
    });
  });

  testWidgets('A delivery to several devices goes on after a break', (tester) async {
    await _onIphone(tester, {}, (state, calls) async {
      final files = [PlatformFile(name: 'a.txt', path: '/telefon/a.txt', size: 3)];
      final stop = Stop('a', '192.168.1.182', PeerLook('Laptop', Glyph.laptop, toneBook.of('Laptop')), files, null);
      final job = state.delivery = Delivery([stop], files, null);
      job..moving = true ..current = stop ..ended = Completer<String?>();

      // Away while connecting to one of them: nothing is broken off.
      final port = _Udp();
      state.socket = port;
      state.connecting = true;
      state.iosLifecycle(AppLifecycleState.paused);
      state.iosLifecycle(AppLifecycleState.resumed);
      expect(port.closed, isFalse);
      expect(job.ended!.isCompleted, isFalse);
      expect(state.iosResume, isTrue);

      // The ports open again when that device is done, before the next one.
      state.connecting = false;
      state.connection = _Peer();
      state.disconnectConnection();
      await tester.pump(const Duration(milliseconds: 1));
      expect(port.closed, isTrue);
      await tester.pump(const Duration(milliseconds: 300));
      expect(state.starts, 1);
      expect(state.iosResume, isFalse);
      state.delivery = null;
    });
  });

  testWidgets('Without a network the iPhone does not blame its settings', (tester) async {
    await _onIphone(tester, {}, (state, calls) async {
      state.update(() {
        state.socket = _Udp();
        state.discoveryStatus = iosNetworkDenied;
        state.noAddress = true;
      });
      await _settle(tester);
      expect(find.text('Brak sieci'), findsWidgets);
      expect(find.text('Sieć jest zablokowana'), findsNothing);
    });
  });

  testWidgets('Photos and files come as copies, and a missing one is reported', (tester) async {
    Object? rows;
    final asked = <Object?>[];
    await _onIphone(tester, {'pickFiles': (arguments) {
      asked.add(arguments['photos']);
      return rows;
    }}, (state, calls) async {
      rows = [{'path': '/telefon/tmp/outgoing/1/IMG_1.HEIC', 'name': 'IMG_1.HEIC', 'size': 5}, <String, Object>{}];
      unawaited(state.pickFolder());
      expect(state.picking, isTrue);
      await _settle(tester);
      expect(state.picking, isFalse);
      expect(state.files.single.path, '/telefon/tmp/outgoing/1/IMG_1.HEIC');
      expect(find.text('Pominięto za duże lub niedostępne pliki.'), findsOneWidget);
      // Closed without a choice.
      rows = null;
      unawaited(state.pick());
      await _settle(tester);
      expect(state.picking, isFalse);
      expect(state.files, hasLength(1));
      expect(asked, [true, false]);
    });
  });

  testWidgets('The share menu holds one group from one device', (tester) async {
    await _onIphone(tester, {}, (state, calls) async {
      final root = (await tester.runAsync(() => Directory.systemTemp.createTemp('flit-test-')))!;
      final data = Uint8List.fromList([1, 2, 3]);
      final digest = (await tester.runAsync(() =>
          TransferSource(PlatformFile(name: 'x', size: 3, bytes: data)).prepare((_) {})))!;
      Future<List<String>> receive(Socket client, int index, int count, String name) async {
        state.connection = client;
        state.destination = root.path;
        state.incomingHash = digest;
        state.transferTotal = 3;
        state.incomingIndex = index;
        state.incomingCount = count;
        await tester.runAsync(() => state.saveIncoming(
            IncomingFile(3)..append(0, data), client, name, (path, {bool marked = false}) async {}));
        return [for (final path in state.receivedPaths) path.split(Platform.pathSeparator).last];
      }
      final one = _Peer(), two = _Peer();
      expect(await receive(one, 1, 3, 'a'), ['a']);
      expect(await receive(one, 2, 3, 'b'), ['a', 'b']);
      // The next group of the same session, also when it does not say 1.
      expect(await receive(one, 1, 2, 'c'), ['c']);
      expect(await receive(one, 2, 2, 'd'), ['c', 'd']);
      expect(await receive(one, 2, 2, 'e'), ['e']);
      expect(await receive(one, 0, 0, 'f'), ['f']);
      expect(await receive(one, 0, 0, 'g'), ['g']);
      expect(await receive(one, 1, 2, 'h'), ['h']);
      // Another device.
      expect(await receive(two, 2, 2, 'i'), ['i']);
      state.connection = null;
      await tester.runAsync(() => root.delete(recursive: true));
    });
  });

  testWidgets('A received file can go on to Photos or another app', (tester) async {
    Object? shared;
    var opens = true;
    await _onIphone(tester, {'shareFiles': (arguments) {
      shared = arguments['paths'];
      return opens;
    }}, (state, calls) async {
      state.update(() {
        state.socket = _Udp();
        state.connection = _Peer();
        state.approval.local = state.approval.remote = true;
        state.sendFrame = (_) async {};
        state.page = 'transfer';
        state.incomingName = 'zdjęcie.heic';
        state.receivedPaths.add(state.lastSavedPath = '/telefon/Documents/zdjęcie (2).heic');
        state.transferPhase = 'done';
        state.transferTotal = state.transferBytes = 5;
      });
      await _settle(tester);
      expect(find.textContaining('zdjęcie (2).heic'), findsOneWidget);
      final button = find.byKey(const ValueKey('open-saved'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await _settle(tester);
      expect(shared, ['/telefon/Documents/zdjęcie (2).heic']);
      expect(find.textContaining('Nie udało się otworzyć menu'), findsNothing);
      opens = false;
      await tester.tap(button);
      await _settle(tester);
      expect(find.textContaining('Nie udało się otworzyć menu'), findsOneWidget);
    });
  });
}
