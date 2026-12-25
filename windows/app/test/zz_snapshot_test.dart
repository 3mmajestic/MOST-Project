// Screenshots of chosen screens for visual review. Runs only with
// MOST_SNAPSHOTS=1 (manual CI run with "snapshots"), never in normal tests.
import 'dart:async';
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
  // The app's own letters.
  for (final (family, start) in [(displayFont, 'Bricolage'), (textFont, 'DMSans')]) {
    final loader = FontLoader(family);
    for (final f in Directory('fonts').listSync().whereType<File>()
        .where((f) => f.uri.pathSegments.last.startsWith(start) && f.path.endsWith('.ttf'))) {
      loader.addFont(Future.value(ByteData.sublistView(await f.readAsBytes())));
    }
    await loader.load();
  }
}

class _Peer extends Fake implements Socket {
  _Peer([this.host = '192.168.1.24']);
  final String host;
  @override
  InternetAddress get remoteAddress => InternetAddress(host);
  @override
  void destroy() {}
}

void _nearby(MostHomeState s) {
  s.socket = _Udp();
  s.addresses = ['192.168.1.32', '172.20.0.1'];
  s.rememberPeer('a', 'Laptop salon', '192.168.1.24', {});
  s.rememberPeer('b', 'Pixel 9', '192.168.1.112', {'device': 'android', 'model': 'Google Pixel 9'});
  s.rememberPeer('c', 'DESKTOP-BIURO', '192.168.1.33', {});
  s.trust.remember(PeerIdentity('k', '1A2B 3C4D 5E6F 7081 92A3'), 'Laptop salon');
}

void _files(MostHomeState s) => s.files.addAll([
  PlatformFile(name: 'wakacje.zip', path: 'a', size: 1326291000),
  PlatformFile(name: 'raport-2026.pdf', path: 'b', size: 412000),
  PlatformFile(name: 'zdjecie.jpg', path: 'c', size: 3200000),
]);

void _linked(MostHomeState s) {
  _nearby(s);
  s.connection = _Peer();
  s.approval.local = s.approval.remote = true;
  s.peerTrusted = true;
  s.peerIdentity = PeerIdentity('k', '1A2B 3C4D 5E6F 7081 92A3');
  s.sendFrame = (_) async {};
  s.keepHistory = true;
  final now = DateTime.now();
  s.recent.addAll([
    TransferEntry('wakacje.zip', 1288490188, false, now, device: 'Laptop salon'),
    TransferEntry('zdjecia-domek.zip', 88080384, true, now.subtract(const Duration(days: 1)), device: 'Laptop salon'),
    TransferEntry('faktura-12.pdf', 317440, false, DateTime(2026, 12, 20, 10, 12), device: 'Laptop salon'),
  ]);
  s.sentFiles[s.recent.first] = PlatformFile(name: 'wakacje.zip', path: '/x', size: 1);
}

void _sending(MostHomeState s) {
  _linked(s);
  s.batch = [for (final name in ['wakacje.zip', 'raport-2026.pdf', 'zdjecie z wycieczki.jpg', 'lista.txt'])
    PlatformFile(name: name, size: 50331648)];
  s.batchSent = 1;
  s.outgoingName = 'raport-2026.pdf';
  s.transferPhase = 'sending';
  s.transferTotal = 50331648;
  s.transferBytes = 32505856;
  s.meter..sample(1000, 12000000)..sample(2000, 24500000);
}

// The same files for three devices. The first has them all and the second is
// getting them; [over]: the last one did not want them.
void _several(MostHomeState s, {bool over = false, bool code = false}) {
  _nearby(s);
  final files = [
    PlatformFile(name: 'wakacje.zip', path: 'a', size: 60331648),
    PlatformFile(name: 'raport-2026.pdf', path: 'b', size: 50331648),
    PlatformFile(name: 'zdjecie.jpg', path: 'c', size: 3200000),
  ];
  Stop to(String id, Glyph glyph) {
    final (name, address, _) = s.peers[id]!;
    return Stop(id, address, PeerLook(name, glyph, toneBook.of(name)), files, null);
  }
  final job = Delivery([to('a', Glyph.laptop), to('b', Glyph.phone), to('c', Glyph.computer)], files, null);
  s.delivery = job;
  job.stops.first..state = StopState.done ..files.clear();
  final now = job.stops[1];
  if (over) {
    now..state = StopState.done ..files.clear();
    job.stops.last..state = StopState.failed ..reason = 'Odbiorca odrzucił plik';
    return;
  }
  job..moving = true ..current = now ..ended = Completer<String?>();
  now.state = StopState.active;
  s.connection = _Peer(now.address);
  if (code) {
    s.verificationCode = '4F2A91C7D03E7B58';
    s.approveSession = () async {};
    s.peerIdentity = PeerIdentity('AAAA', 'A1B2 C3D4 E5F6 0718 9A0B');
    return;
  }
  now.files.removeAt(0);
  s.approval.local = s.approval.remote = true;
  s.sendFrame = (_) async {};
  s.batch = files;
  s.batchSent = 1;
  s.outgoingName = 'raport-2026.pdf';
  s.transferPhase = 'sending';
  s.transferTotal = 50331648;
  s.transferBytes = 32505856;
  s.meter..sample(1000, 12000000)..sample(2000, 24500000);
}

// The question about a trusted key that may belong to another device than the
// chosen one. [trusted]: names on the list, the first one belongs to that key.
void _doubt(MostHomeState s, List<String> trusted, {bool warning = false}) {
  _several(s, code: true);
  for (final (index, name) in trusted.indexed) {
    s.trust.remember(PeerIdentity(index == 0 ? 'AAAA' : 'other', 'A1B2 C3D4 E5F6 0718 9A0B'), name);
  }
  s.identityWarning = warning;
  s.page = 'several';
}

void main() {
  final enabled = Platform.environment['MOST_SNAPSHOTS'] == '1';
  if (enabled) autoUpdateGoldenFiles = true;
  const wide = Size(1280, 800);
  final scenarios = <String, (Size, void Function(MostHomeState s))>{
    '01_start': (wide, (s) { _nearby(s); s.keepHistory = true; s.recent.add(TransferEntry('wakacje.zip', 5, false, DateTime.now())); }),
    '02_start_files': (wide, (s) { _nearby(s); _files(s); }),
    '03_start_empty': (wide, (s) {}),
    '03b_no_network': (wide, (s) { s.socket = _Udp(); s.noAddress = true; }),
    '03c_no_network_small': (const Size(440, 640), (s) { s.socket = _Udp(); s.noAddress = true; }),
    '04_start_small': (const Size(440, 640), _nearby),
    '05_start_default': (const Size(1264, 681), _nearby),
    '06_device': (wide, (s) { _linked(s); s.page = 'device'; }),
    '07_drop': (wide, (s) { _linked(s); s.page = 'device'; s.dragging = true; }),
    '08_drop_start': (wide, (s) { _nearby(s); s.hoverPeer = 'b'; }),
    '09_sending': (wide, (s) { _sending(s); s.page = 'transfer'; }),
    '10_moving': (wide, _sending),
    '24_sending_one': (const Size(1264, 681), (s) {
      _sending(s);
      s.page = 'transfer';
      s.batch = [s.batch[1]];
      s.batchSent = 0;
      s.transferBytes = 11505856;
    }),
    '25_device_moving': (wide, (s) { _sending(s); s.page = 'device'; }),
    '26_offer_risky': (wide, (s) {
      _linked(s);
      s.incomingName = 'instalator.exe';
      s.transferTotal = 88080384;
      s.transferPhase = 'incoming';
    }),
    '27_offer_many': (const Size(1264, 681), (s) {
      _linked(s);
      s.incomingName = 'IMG_0001.jpg';
      s.incomingCount = 4;
      s.incomingIndex = 1;
      s.manifest = [('IMG_0001.jpg', 4200000), ('IMG_0002.jpg', 3900000), ('film z wakacji nad morzem.mp4', 420000000), ('lista.txt', 1200)];
      s.acceptGroup = true;
      s.transferTotal = 4200000;
      s.transferPhase = 'incoming';
    }),
    '28_queue': (wide, (s) { _nearby(s); _files(s); s.waitingText = 'Spotkanie: Długa 12, godz. 17:30'; s.page = 'queue'; }),
    '29_advanced': (const Size(1280, 1500), (s) => s.page = 'advanced'),
    '30_small_sending': (const Size(440, 640), (s) { _sending(s); s.page = 'transfer'; }),
    '11_received': (wide, (s) {
      _linked(s);
      s.page = 'transfer';
      s.incomingName = 'zdjecia-domek.zip';
      s.incomingCount = s.incomingIndex = 1;
      s.repeatAllowed = true;
      s.lastSavedPath = '/home/kuba/Pobrane/zdjecia-domek.zip';
      s.transferPhase = 'done';
      s.transferTotal = s.transferBytes = 88080384;
    }),
    '12_offer': (wide, (s) {
      _linked(s);
      s.incomingName = 'zdjecia-domek.zip';
      s.transferTotal = 88080384;
      s.transferPhase = 'incoming';
    }),
    '13_code': (wide, (s) {
      _nearby(s);
      s.connection = _Peer();
      s.verificationCode = '4F2A91C7D03E7B58';
      s.approveSession = () async {};
      s.peerIdentity = PeerIdentity('AAAA', 'A1B2 C3D4 E5F6 0718 9A0B');
    }),
    '31_code_warning': (wide, (s) {
      _nearby(s);
      s.connection = _Peer();
      s.verificationCode = '4F2A91C7D03E7B58';
      s.approveSession = () async {};
      s.peerIdentity = PeerIdentity('AAAA', 'A1B2 C3D4 E5F6 0718 9A0B');
      s.identityWarning = true;
    }),
    '32_toast': (wide, (s) { _nearby(s); s.error('Zmieniono nazwę urządzenia.'); }),
    '33_small_code': (const Size(440, 560), (s) {
      _nearby(s);
      s.connection = _Peer();
      s.verificationCode = '4F2A91C7D03E7B58';
      s.approveSession = () async {};
      s.peerIdentity = PeerIdentity('AAAA', 'A1B2 C3D4 E5F6 0718 9A0B');
      s.identityWarning = true;
    }),
    '34_english': (wide, (s) { _linked(s); s.language = 'en'; s.page = 'device'; }),
    '35_light_sending': (wide, (s) { _sending(s); s.appearance = 'light'; s.page = 'transfer'; }),
    '14_link': (const Size(1280, 900), (s) { _nearby(s); s.page = 'link'; }),
    '15_history': (wide, (s) { _linked(s); s.page = 'history'; }),
    '16_settings': (const Size(1280, 2400), (s) => s.page = 'settings'),
    '17_security': (const Size(1280, 1500), (s) => s.page = 'security'),
    '17b_trusted': (const Size(1280, 2300), (s) {
      _nearby(s);
      s.trust.remember(PeerIdentity('m', '9F8E 7D6C 5B4A 3928 1706'), 'Laptop w pracy');
      s.trust.receiveAlone('k', true);
      s.downloadDir = '/home/anna/Pobrane';
      s.page = 'security';
    }),
    '18_welcome': (wide, (s) => s.welcome = true),
    '19_risk': (wide, (s) => s.riskPending = true),
    '20_news': (const Size(1280, 1100), (s) { _nearby(s); s.showNews = true; }),
    '21_text_out': (wide, (s) { _nearby(s); s.composingText = true; }),
    '22_light_start': (wide, (s) { _nearby(s); s.appearance = 'light'; }),
    '36_mark': (wide, (s) { _nearby(s); _files(s); ['a', 'b'].forEach(s.toggleMark); }),
    '37_mark_small': (const Size(440, 640), (s) { _nearby(s); _files(s); ['a', 'b'].forEach(s.toggleMark); }),
    '38_several': (wide, (s) { _several(s); s.page = 'several'; }),
    '39_several_code': (wide, (s) { _several(s, code: true); s.page = 'several'; }),
    '40_several_over': (wide, (s) { _several(s, over: true); s.page = 'several'; }),
    '41_several_small': (const Size(440, 640), (s) { _several(s); s.page = 'several'; }),
    '42_several_start': (wide, _several),
    '43_code_other_name': (wide, (s) => _doubt(s, ['Telefon służbowy'])),
    '44_code_same_name': (wide, (s) => _doubt(s, ['Pixel 9', 'Pixel 9'])),
    '45_code_taken_small': (const Size(440, 560), (s) => _doubt(s, ['Telefon służbowy', 'Pixel 9'], warning: true)),
    '23_light_device': (wide, (s) { _linked(s); s.appearance = 'light'; s.page = 'device'; }),
  };

  setUpAll(() async {
    if (enabled) await _fonts();
  });

  for (final entry in scenarios.entries) {
    testWidgets('snapshot ${entry.key}', (tester) async {
      final (size, setup) = entry.value;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({'language': 'pl', 'onboarded': true});
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(MostApp(preferences: prefs, customFrame: true));
      await tester.pumpAndSettle();
      final state = tester.state<MostHomeState>(find.byType(MostApp));
      state.update(() => setup(state));
      await tester.pumpAndSettle();
      await expectLater(find.byType(MostApp), matchesGoldenFile('snapshots/${entry.key}.png'));
      await tester.pumpWidget(const SizedBox.shrink());
    }, skip: !enabled);
  }
}
