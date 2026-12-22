// Screenshots of the main screens for visual review. Runs only with
// MOST_SNAPSHOTS=1 (manual CI run with "snapshots"), never in normal tests.
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Udp extends Fake implements RawDatagramSocket {
  @override
  void close() {}
}

class _Peer extends Fake implements Socket {
  @override
  InternetAddress get remoteAddress => InternetAddress('192.168.1.182');
  @override
  void destroy() {}
}

Future<void> _fonts() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) return;
  final dir = Directory('$root/bin/cache/artifacts/material_fonts');
  Future<void> load(String family, bool Function(String) pick) async {
    final loader = FontLoader(family);
    for (final f in dir.listSync().whereType<File>().where((f) => pick(f.uri.pathSegments.last))) {
      final bytes = await f.readAsBytes();
      loader.addFont(Future.value(ByteData.sublistView(Uint8List.fromList(bytes))));
    }
    await loader.load();
  }
  bool roboto(String n) => n.startsWith('Roboto-') && n.endsWith('.ttf');
  await load('Roboto', roboto);
  await load('monospace', (n) => n == 'Roboto-Medium.ttf');
  await load('MaterialIcons', (n) => n.startsWith('MaterialIcons-Regular'));
}

void main() {
  final enabled = Platform.environment['MOST_SNAPSHOTS'] == '1';
  if (enabled) autoUpdateGoldenFiles = true;
  final scenarios = <String, (double, Future<void> Function(MostHomeState s))>{
    '01_send_empty': (915, (s) async => s.update(() => s.tab = 1)),
    '02_send_peers': (1250, (s) async => s.update(() {
      s.tab = 1;
      s.socket = _Udp();
      s.peers['a'] = ('DESKTOP-KUBA', '192.168.1.182', DateTime.now());
      s.peers['b'] = ('Laptop salon', '192.168.1.40', DateTime.now());
      s.files.addAll([
        PlatformFile(name: '3dicons-png-dynamic-1.0.0.zip', size: 1326291000),
        PlatformFile(name: 'Screenshot_2026-12-17-15-09-02.jpg', size: 412000),
      ]);
    })),
    '03_receive': (915, (s) async => s.update(() {
      s.tab = 0;
      s.addresses = ['192.168.1.112'];
    })),
    '04_settings': (2400, (s) async => s.update(() => s.tab = 2)),
    '05_advanced': (915, (s) async => s.update(() { s.tab = 2; s.page = 'advanced'; })),
    '06_about': (1100, (s) async => s.update(() { s.tab = 2; s.page = 'about'; })),
    '07_link': (1250, (s) async => s.update(() { s.tab = 1; s.page = 'link'; })),
    '08_code': (915, (s) async => s.update(() {
      s.tab = 1;
      s.connection = _Peer();
      s.verificationCode = '9F8E647CBCB15B53';
      s.approveSession = () async {};
    })),
    '15_code_trusted': (1000, (s) async => s.update(() {
      s.tab = 1;
      s.connection = _Peer();
      s.verificationCode = '9F8E647CBCB15B53';
      s.approveSession = () async {};
      s.peerIdentity = PeerIdentity('AAAA', 'A1B2 C3D4 E5F6 0718 9A0B');
      s.identityWarning = true;
    })),
    '16_text_in': (915, (s) async => s.update(() {
      s.tab = 1;
      s.incomingText = 'https://example.com/zdjecia-z-wakacji';
    })),
    '17_text_out': (915, (s) async => s.update(() { s.tab = 1; s.composingText = true; })),
    '09_news': (1100, (s) async => s.update(() { s.tab = 1; s.showNews = true; })),
    '12_transferdiag': (1500, (s) async => s.update(() {
      s.tab = 2;
      s.page = 'transferdiag';
      final a = TransferRecord(sent: false, size: 1326291000, at: DateTime(2026, 12, 17))
        ..binary = true ..ok = true ..chunks = 20237 ..peak = 64000000
        ..waitMs = 3100 ..transferMs = 22400 ..finishMs = 1900 ..totalMs = 27400;
      final b = TransferRecord(sent: true, size: 1326291000, at: DateTime(2026, 12, 17))
        ..binary = true ..ok = true ..chunks = 20237 ..peak = 68000000
        ..prepareMs = 21000 ..waitMs = 4000 ..transferMs = 20100 ..finishMs = 900 ..totalMs = 46000;
      s.transferDiag.records.addAll([a, b]);
    })),
    '11_changelog': (1300, (s) async => s.update(() { s.tab = 2; s.page = 'changelog'; })),
    '14_security': (1600, (s) async => s.update(() { s.tab = 2; s.page = 'security'; })),
    '18_security_devices': (3300, (s) async => s.update(() {
      s.tab = 2;
      s.page = 'security';
      s.trust.remember(PeerIdentity('a', '1A2B 3C4D 5E6F 7081 92A3'), 'DESKTOP-SALON');
      s.trust.remember(PeerIdentity('b', 'B1C2 D3E4 F506 1728 394A'), 'Laptop z bardzo długą nazwą w sieci');
    })),
    '13_risk': (915, (s) async => s.update(() { s.tab = 1; s.riskPending = true; })),
    '10_news_log': (1400, (s) async => s.update(() { s.tab = 1; s.showNews = true; s.newsLogOpen = true; })),
  };

  setUpAll(() async {
    if (enabled) await _fonts();
  });

  for (final entry in scenarios.entries) {
    testWidgets('snapshot ${entry.key}', (tester) async {
      final (height, setup) = entry.value;
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = Size(412 * 2, height * 2);
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({'onboarded': true, 'newsSeen': appVersion});
      await tester.pumpWidget(const MaterialApp(debugShowCheckedModeBanner: false, home: MostHome()));
      await tester.pumpAndSettle();
      final state = tester.state<MostHomeState>(find.byType(MostHome));
      await setup(state);
      await tester.pumpAndSettle();
      if (entry.key == '18_security_devices') {
        await tester.tap(find.byKey(const ValueKey('identity-renew')));
        await tester.pumpAndSettle();
      }
      await expectLater(find.byType(MostHome), matchesGoldenFile('snapshots/${entry.key}.png'));
    }, skip: !enabled);
  }
}
