// Screenshots of chosen screens for visual review. Runs only with
// MOST_SNAPSHOTS=1 (manual CI run with "snapshots"), never in normal tests.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/device_profile.dart';
import 'package:most/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Udp extends Fake implements RawDatagramSocket {
  @override
  void close() {}
}

Future<void> _fonts() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) return;
  final dir = Directory('$root/bin/cache/artifacts/material_fonts');
  Future<void> load(String family, bool Function(String) pick) async {
    final loader = FontLoader(family);
    for (final f in dir.listSync().whereType<File>().where((f) => pick(f.uri.pathSegments.last))) {
      loader.addFont(Future.value(ByteData.sublistView(Uint8List.fromList(await f.readAsBytes()))));
    }
    await loader.load();
  }
  bool roboto(String n) => n.startsWith('Roboto-') && n.endsWith('.ttf');
  await load('Roboto', roboto);
  await load('Segoe UI', roboto);
  await load('monospace', (n) => n == 'Roboto-Medium.ttf');
  await load('MaterialIcons', (n) => n.startsWith('MaterialIcons-Regular'));
}

void withPeers(MostHomeState s) {
  s.tab = 1;
  s.socket = _Udp();
  s.peers['a'] = ('Laptop salon', '192.168.1.24', DateTime.now());
  s.peers['b'] = ('DESKTOP-KUBA', '192.168.1.32', DateTime.now());
  s.peers['c'] = ('Pixel', '192.168.1.112', DateTime.now());
  s.phones['c'] = const PhoneProfile('Google Pixel 9');
}

void main() {
  final enabled = Platform.environment['MOST_SNAPSHOTS'] == '1';
  if (enabled) autoUpdateGoldenFiles = true;
  final scenarios = <String, void Function(MostHomeState s)>{
    '01_quick': (s) { withPeers(s); s.quick = true; },
    '02_quick_empty': (s) { s.tab = 1; s.socket = _Udp(); s.quick = true; },
    '03_send': withPeers,
    '04_news_about': (s) { s.showNews = true; s.newsFromAbout = true; },
    '05_news_update': (s) { s.showNews = true; },
    '06_risk': (s) { s.riskPending = true; },
    '07_security': (s) { s.tab = 3; s.security = true; },
    '08_text_in': (s) { s.incomingText = 'Hasło do Wi-Fi w biurze: zielona-łódka-42\nPokój 3, drugie piętro'; },
    '09_text_out': (s) { s.tab = 1; s.composingText = true; },
  };

  setUpAll(() async {
    if (enabled) await _fonts();
  });

  for (final entry in scenarios.entries) {
    testWidgets('snapshot ${entry.key}', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 900);
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({'language': 'pl', 'welcomed': true});
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(MostApp(preferences: prefs));
      await tester.pumpAndSettle();
      final state = tester.state<MostHomeState>(find.byType(MostApp));
      state.update(() {
        state.welcome = false;
        entry.value(state);
      });
      await tester.pumpAndSettle();
      await expectLater(find.byType(MostApp), matchesGoldenFile('snapshots/${entry.key}.png'));
    }, skip: !enabled);
  }
}
