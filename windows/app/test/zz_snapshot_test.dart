// Screenshots of chosen screens for visual review. Runs only with
// MOST_SNAPSHOTS=1 (manual CI run with "snapshots"), never in normal tests.
import 'dart:io';

import 'package:flutter/material.dart';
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
  if (root == null) throw StateError('FLUTTER_ROOT is not set');
  final dir = Directory('$root/bin/cache/artifacts/material_fonts');
  Future<void> load(String family, bool Function(String) pick) async {
    final loader = FontLoader(family);
    final files = dir.listSync().whereType<File>().where((f) => pick(f.uri.pathSegments.last)).toList();
    debugPrint('snapshot fonts: $family ${files.map((f) => f.uri.pathSegments.last).join(' ')}');
    if (files.isEmpty) throw StateError('No font for $family in ${dir.path}: ${dir.listSync().map((f) => f.uri.pathSegments.last).join(' ')}');
    for (final f in files) {
      loader.addFont(Future.value(ByteData.sublistView(Uint8List.fromList(await f.readAsBytes()))));
    }
    await loader.load();
  }
  // The names' case differs between Flutter's archives.
  bool roboto(String n) => n.toLowerCase().startsWith('roboto-') && n.toLowerCase().endsWith('.ttf');
  await load('Roboto', roboto);
  await load('Segoe UI', roboto);
  await load('monospace', (n) => n.toLowerCase() == 'roboto-medium.ttf');
  await load('MaterialIcons', (n) => n.toLowerCase().startsWith('materialicons-regular'));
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
    '10_security_devices': (s) {
      s.tab = 3;
      s.security = true;
      s.trust.remember(PeerIdentity('a', '1A2B 3C4D 5E6F 7081 92A3'), 'Google Pixel 9');
      s.trust.remember(PeerIdentity('b', 'B1C2 D3E4 F506 1728 394A'), 'Laptop salon');
    },
    '08_text_in': (s) { s.incomingText = 'Hasło do Wi-Fi w biurze: zielona-łódka-42\nPokój 3, drugie piętro'; },
    '09_text_out': (s) { s.tab = 1; s.composingText = true; },
  };

  setUpAll(() async {
    if (enabled) await _fonts();
  });

  for (final entry in scenarios.entries) {
    testWidgets('snapshot ${entry.key}', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(1280, entry.key == '10_security_devices' ? 2400 : 900);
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
      // Not pumpAndSettle: some screens animate for as long as they are open.
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      if (entry.key == '10_security_devices') {
        await tester.tap(find.byKey(const ValueKey('identity-renew')));
        await tester.pump(const Duration(milliseconds: 300));
      }
      await expectLater(find.byType(MostApp), matchesGoldenFile('snapshots/${entry.key}.png'));
    }, skip: !enabled);
  }
}
