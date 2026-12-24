import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _DiscoverySocket extends Fake implements RawDatagramSocket {
  @override
  void close() {}
}

class _PeerSocket extends Fake implements Socket {
  @override
  InternetAddress get remoteAddress => InternetAddress('192.168.1.24');
  @override
  void destroy() {}
}

class _PairingHome extends MostHome {
  const _PairingHome();
  @override
  State<MostHome> createState() => _PairingState();
}

class _PairingState extends MostHomeState {
  int starts = 0;
  bool failDiscovery = false, failConnect = false;
  final ready = Completer<void>();
  final attempts = <String?>[];

  @override
  Future<void> startDiscovery() async {
    starts++;
    update(() => starting = true);
    await ready.future;
    update(() {
      starting = false;
      if (!failDiscovery) socket = _DiscoverySocket();
    });
  }

  @override
  Future<void> connectPeer([String? direct]) async {
    attempts.add(direct);
    if (failConnect) return;
    update(() {
      connection = _PeerSocket();
      verificationCode = '0123456789ABCDEF';
      approveSession = () async {};
    });
  }
}

Future<_PairingState> _pairing(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(const MaterialApp(home: _PairingHome()));
  await tester.pumpAndSettle();
  final state = tester.state<_PairingState>(find.byType(_PairingHome));
  // Drive the detection callback without starting the platform camera.
  state.page = 'scan';
  state.addresses = ['192.168.1.11'];
  return state;
}

void main() {
  const qr = 'most://connect/192.168.1.24';
  for (final discoveryOn in [true, false]) {
    testWidgets('QR starts one connection and requires confirmation, discovery: $discoveryOn', (tester) async {
      final state = await _pairing(tester);
      if (discoveryOn) state.socket = _DiscoverySocket();
      final pending = state.handlePairingScan([null, 'unrelated', qr, qr]);
      expect(state.page, 'link');
      await state.handlePairingScan([qr]);
      await state.handlePairingScan(['most://connect/192.168.1.25']);
      state.ready.complete();
      await pending;
      await tester.pumpAndSettle();
      expect(state.starts, discoveryOn ? 0 : 1);
      expect(state.attempts, ['192.168.1.24']);
      expect(state.page, 'device');
      expect(find.text('Ten sam\nkod?'), findsOneWidget);
      expect(find.text('Tak, taki sam').hitTestable(), findsOneWidget);
      expect(state.verified, isFalse);
      expect(state.localApproved, isFalse);
      expect(state.remoteApproved, isFalse);
      await tester.tap(find.text('Różni się, rozłącz'));
      await tester.pumpAndSettle();
      expect(state.connection, isNull);
      expect(state.attempts, hasLength(1));
    });
  }

  testWidgets('Invalid, self, ambiguous and late scans never start discovery', (tester) async {
    final state = await _pairing(tester);
    await state.handlePairingScan([null, '192.168.1.24', 'https://example.com',
      'most://connect/8.8.8.8', 'most://connect/192.168.1.11']);
    await state.handlePairingScan([qr, 'most://connect/10.0.0.8']);
    expect(state.page, 'scan');
    state.page = 'link';
    await state.handlePairingScan([qr]);
    expect(state.ip.text, isEmpty);
    expect(state.starts, 0);
    expect(state.attempts, isEmpty);
  });

  testWidgets('Leaving while discovery starts cancels the pending QR connection', (tester) async {
    final state = await _pairing(tester);
    final pending = state.handlePairingScan([qr]);
    state.page = '';
    state.ready.complete();
    await pending;
    await tester.pumpAndSettle();
    expect(state.attempts, isEmpty);
    expect(state.page, isEmpty);
  });

  for (final udpFailure in [true, false]) {
    testWidgets('Failed QR leaves editable address for manual retry, UDP: $udpFailure', (tester) async {
      final state = await _pairing(tester);
      state.failDiscovery = udpFailure;
      state.failConnect = !udpFailure;
      state.ready.complete();
      await state.handlePairingScan([qr]);
      await tester.pumpAndSettle();
      expect(state.page, 'link');
      expect(state.ip.text, '192.168.1.24');
      expect(state.attempts, hasLength(udpFailure ? 0 : 1));
      expect(find.byType(SnackBar), findsOneWidget);
      state.failDiscovery = state.failConnect = false;
      await tester.enterText(find.byType(TextField), '192.168.1.26');
      tester.widget<FilledButton>(find.widgetWithText(FilledButton,
          udpFailure ? 'Włącz widoczność i połącz' : 'Połącz')).onPressed!();
      await tester.pumpAndSettle();
      expect(state.attempts.last, '192.168.1.26');
      expect(find.text('Ten sam\nkod?'), findsOneWidget);
    });
  }


  testWidgets('Only a successful explicit save changes UDP hello and reply', (tester) async {
    SharedPreferences.setMockInitialValues({'deviceName':'Laptop','history':false});
    await tester.pumpWidget(const MostApp());
    await tester.pumpAndSettle();
    final s = tester.state<MostHomeState>(find.byType(MostHome));
    String sent(String kind) => jsonDecode(utf8.decode(s.discoveryPacket(kind)))['name'];
    expect(sent('hello'),'Laptop');
    await tester.tap(find.byTooltip('Ustawienia'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField),'Telefon');
    expect(sent('hello'),'Laptop');
    expect(sent('reply'),'Laptop');
    await tester.ensureVisible(find.text('Zapisz nazwę'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Zapisz nazwę'));
    await tester.pumpAndSettle();
    expect(sent('reply'),'Telefon');
    await tester.enterText(find.byType(TextField),'  ');
    await s.save();
    expect(sent('hello'),'Telefon');
  });
  test('QR accepts only MOST private IPv4 addresses', () {
    expect(localAddress('most://connect/192.168.0.5',qr:true),'192.168.0.5');
    for (final s in ['https://192.168.0.5','most://connect/127.0.0.1','most://connect/8.8.8.8',
        'most://connect/10.0.0.1:99','most://connect/10.0.0.1/extra']) {
      expect(localAddress(s,qr:true),isNull);
    }
  });
  test('Batch decision requires complete matching metadata',(){
    final rows = [['x',1],['y',2]];
    expect(parseManifest(rows,2,'x',1),[('x',1),('y',2)]);
    expect(parseManifest(rows,3,'x',1),isEmpty);
    expect(parseManifest(rows,2,'x',2),isEmpty);
    expect(parseManifest([['x',1],['../bad',1]],2,'x',1),isEmpty);
  });
  test('History stores only name, size, status, date and the device',(){
    final record=TransferEntry('plik.jpg',15,true,DateTime.utc(2026));
    expect(jsonDecode(record.encode()),['plik.jpg',15,'received','2026-01-01T00:00:00.000Z']);
    expect(TransferEntry.decode(record.encode())!.received,isTrue);
    expect(TransferEntry.decode('["bad",1,"sent","bad date"]'),isNull);
    final named=TransferEntry('plik.jpg',15,false,DateTime.utc(2026),device:'Laptop');
    expect(jsonDecode(named.encode()),['plik.jpg',15,'sent','2026-01-01T00:00:00.000Z','Laptop']);
    expect(TransferEntry.decode(named.encode())!.device,'Laptop');
    expect(TransferEntry.decode('["a",1,"sent","2026-01-01T00:00:00.000Z","x\\u202Ey"]')!.device,isEmpty);
  });
  testWidgets('A received photo is shown only when saved, in its own colours', (tester) async {
    SharedPreferences.setMockInitialValues({'onboarded': true, 'newsSeen': appVersion});
    await tester.pumpWidget(const MaterialApp(home: MostHome()));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawColor(const Color(0xff3366cc), BlendMode.src);
      Thumbnails.remember('content://saved/foto', await recorder.endRecording().toImage(60, 60));
    });
    final state = tester.state<MostHomeState>(find.byType(MostHome));
    state.update(() {
      state.connection = _PeerSocket();
      state.approval.local = state.approval.remote = true;
      state.page = 'transfer';
      state.incomingName = 'foto.jpg';
      state.transferTotal = state.transferBytes = 100;
      state.transferPhase = 'receiving';
      state.lastSavedPath = 'content://saved/foto';
    });
    await tester.pump();
    expect(find.byType(FilePicture), findsNothing);
    state.update(() => state.transferPhase = 'done');
    for (var i = 0; i < 40 && find.byType(RawImage).evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    final picture = find.descendant(of: find.byType(FilePicture), matching: find.byType(RawImage));
    expect(picture, findsOneWidget);
    // The words of this tile are painted in one colour: a photo would be a black square.
    expect(find.ancestor(of: picture, matching: find.byType(ShaderMask)), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
