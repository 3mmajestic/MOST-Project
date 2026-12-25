// Screenshots of the main screens for visual review. Runs only with
// MOST_SNAPSHOTS=1 (manual CI run with "snapshots"), never in normal tests.
import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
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

class _Peer extends Fake implements Socket {
  _Peer([this.host = '192.168.1.182']);
  final String host;
  @override
  InternetAddress get remoteAddress => InternetAddress(host);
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

void _nearby(MostHomeState s) {
  s.socket = _Udp();
  s.addresses = ['192.168.1.112'];
  s.peers['a'] = ('Laptop salon', '192.168.1.182', DateTime.now());
  s.peers['b'] = ('Pixel 9', '192.168.1.40', DateTime.now());
  s.phones['b'] = const PhoneProfile('Google Pixel 9');
  s.peers['c'] = ('DESKTOP-KUBA', '192.168.1.41', DateTime.now());
  s.trust.remember(PeerIdentity('k', '1A2B 3C4D 5E6F 7081 92A3'), 'Laptop salon');
}

void _files(MostHomeState s) => s.files.addAll([
  PlatformFile(name: 'wakacje.zip', size: 1326291000),
  PlatformFile(name: 'raport-2026.pdf', size: 412000),
  PlatformFile(name: 'zdjecie.jpg', size: 3200000),
]);

void _linked(MostHomeState s) {
  _nearby(s);
  s.connection = _Peer();
  s.approval.local = s.approval.remote = true;
  s.peerTrusted = true;
  s.peerIdentity = PeerIdentity('k', '1A2B 3C4D 5E6F 7081 92A3');
  s.sendFrame = (_) async {};
  s.history = true;
  final now = DateTime.now();
  s.recent.addAll([
    TransferEntry('wakacje.zip', 1288490188, false, now, device: 'Laptop salon'),
    TransferEntry('zdjecia-domek.zip', 88080384, true, now.subtract(const Duration(days: 1)), device: 'Laptop salon'),
    TransferEntry('faktura-12.pdf', 317440, false, DateTime(2026, 12, 20, 10, 12), device: 'Laptop salon'),
    TransferEntry('muzyka.mp3', 9317440, true, DateTime(2026, 12, 18, 9, 5), device: 'Pixel 9'),
  ]);
  s.sentFiles[s.recent.first] = PlatformFile(name: 'wakacje.zip', path: '/x', size: 1);
}

// The same screens on an iPhone.
void Function(MostHomeState s) _iphone(void Function(MostHomeState s) setup) => (s) {
  iphoneForTests = '/x';
  addTearDown(() => iphoneForTests = null);
  setup(s);
};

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
  const phone = Size(412, 880);
  final scenarios = <String, (Size, void Function(MostHomeState s))>{
    '01_start': (phone, (s) { _nearby(s); s.history = true; s.recent.add(TransferEntry('wakacje.zip', 5, false, DateTime.now())); }),
    '02_start_files': (phone, (s) { _nearby(s); _files(s); }),
    '03_start_empty': (phone, (s) {}),
    '03b_no_network': (phone, (s) { s.socket = _Udp(); s.noAddress = true; }),
    '03c_no_network_small': (const Size(320, 568), (s) { s.socket = _Udp(); s.noAddress = true; }),
    '04_start_small': (const Size(320, 568), (s) { _nearby(s); }),
    '05_start_side': (const Size(860, 400), (s) { _nearby(s); }),
    '06_start_tablet': (const Size(1100, 760), (s) { _nearby(s); }),
    '07_device': (phone, (s) { _linked(s); s.page = 'device'; }),
    '08_device_files': (phone, (s) { _linked(s); _files(s); s.page = 'device'; }),
    '09_sending': (phone, (s) {
      _linked(s);
      _files(s);
      s.page = 'transfer';
      s.batch = List.of(s.files);
      s.batchSent = 1;
      s.outgoingName = 'raport-2026.pdf';
      s.transferPhase = 'sending';
      s.transferTotal = 50331648;
      s.transferBytes = 32505856;
      s.meter..sample(1000, 12000000)..sample(2000, 24500000);
    }),
    '10_waiting': (phone, (s) {
      _linked(s);
      _files(s);
      s.page = 'transfer';
      s.batch = List.of(s.files);
      s.outgoingName = 'wakacje.zip';
      s.transferPhase = 'offered';
      s.transferTotal = 1326291000;
    }),
    '11_sent': (phone, (s) {
      _linked(s);
      s.page = 'transfer';
      s.batch = [PlatformFile(name: 'raport-2026.pdf', size: 50331648)];
      s.batchSent = 1;
      s.repeatAllowed = true;
      s.outgoingName = 'raport-2026.pdf';
      s.transferPhase = 'done';
      s.transferTotal = s.transferBytes = 50331648;
    }),
    '12_offer': (phone, (s) {
      _linked(s);
      s.incomingName = 'zdjecia-domek.zip';
      s.transferTotal = 88080384;
      s.transferPhase = 'incoming';
    }),
    '13_offer_many': (phone, (s) {
      _linked(s);
      s.incomingName = 'IMG_0001.jpg';
      s.incomingCount = 4;
      s.incomingIndex = 1;
      s.manifest = [('IMG_0001.jpg', 4200000), ('IMG_0002.jpg', 3900000), ('film z wakacji nad morzem.mp4', 420000000), ('lista.txt', 1200)];
      s.acceptGroup = true;
      s.transferTotal = 4200000;
      s.transferPhase = 'incoming';
    }),
    '14_offer_risky': (phone, (s) {
      _linked(s);
      s.incomingName = 'instalator.apk';
      s.transferTotal = 48080384;
      s.transferPhase = 'incoming';
    }),
    '15_code': (phone, (s) {
      _nearby(s);
      s.connection = _Peer();
      s.verificationCode = '4F2A91C7D03E7B58';
      s.approveSession = () async {};
      s.peerIdentity = PeerIdentity('AAAA', 'A1B2 C3D4 E5F6 0718 9A0B');
    }),
    '16_code_warning': (phone, (s) {
      _nearby(s);
      s.connection = _Peer();
      s.verificationCode = '4F2A91C7D03E7B58';
      s.approveSession = () async {};
      s.peerIdentity = PeerIdentity('AAAA', 'A1B2 C3D4 E5F6 0718 9A0B');
      s.identityWarning = true;
    }),
    '17_queue': (phone, (s) { _files(s); s.waitingText = 'Spotkanie: Długa 12, godz. 17:30'; s.page = 'queue'; }),
    '18_link': (const Size(412, 1180), (s) { _nearby(s); s.page = 'link'; }),
    '19_history': (phone, (s) { _linked(s); s.page = 'history'; }),
    '20_settings': (const Size(412, 2700), (s) => s.page = 'settings'),
    '21_security': (const Size(412, 1500), (s) => s.page = 'security'),
    '21b_trusted': (const Size(412, 2700), (s) {
      _nearby(s);
      s.trust.remember(PeerIdentity('m', '9F8E 7D6C 5B4A 3928 1706'), 'Laptop w pracy');
      s.trust.receiveAlone('k', true);
      s.folderLabel = 'Pobrane/Flit';
      s.page = 'security';
    }),
    '22_about': (const Size(412, 1500), (s) => s.page = 'about'),
    '23_welcome': (phone, (s) => s.welcome = true),
    '24_risk': (phone, (s) => s.riskPending = true),
    '25_news': (phone, (s) => s.showNews = true),
    '26_text_out': (phone, (s) => s.composingText = true),
    '27_text_in': (phone, (s) { _linked(s); s.incomingText = 'https://example.com/zdjecia-z-wakacji'; s.incomingTextFrom = 'Laptop salon'; }),
    '28_light_start': (phone, (s) { _nearby(s); s.appearance = 'light'; }),
    '29_light_device': (phone, (s) { _linked(s); s.appearance = 'light'; s.page = 'device'; }),
    '30_light_settings': (const Size(412, 1400), (s) { s.appearance = 'light'; s.page = 'settings'; }),
    '31_moving': (phone, (s) {
      _linked(s);
      s.outgoingName = 'raport-2026.pdf';
      s.batch = [PlatformFile(name: 'raport-2026.pdf', size: 50331648)];
      s.transferPhase = 'sending';
      s.transferTotal = 50331648;
      s.transferBytes = 32505856;
    }),
    '33_tablet_offer': (const Size(1100, 760), (s) {
      _linked(s);
      s.incomingName = 'zdjecia-domek.zip';
      s.transferTotal = 88080384;
      s.transferPhase = 'incoming';
    }),
    '34_side_sending': (const Size(860, 400), (s) {
      _linked(s);
      s.page = 'transfer';
      s.batch = [PlatformFile(name: 'raport-2026.pdf', size: 50331648)];
      s.outgoingName = 'raport-2026.pdf';
      s.transferPhase = 'sending';
      s.transferTotal = 50331648;
      s.transferBytes = 32505856;
    }),
    '35_side_code': (const Size(860, 400), (s) {
      _nearby(s);
      s.connection = _Peer();
      s.verificationCode = '4F2A91C7D03E7B58';
      s.approveSession = () async {};
      s.peerIdentity = PeerIdentity('AAAA', 'A1B2 C3D4 E5F6 0718 9A0B');
    }),
    '36_device_moving': (phone, (s) {
      _linked(s);
      s.page = 'device';
      s.outgoingName = 'raport-2026.pdf';
      s.batch = [PlatformFile(name: 'raport-2026.pdf', size: 50331648)];
      s.transferPhase = 'sending';
      s.transferTotal = 50331648;
      s.transferBytes = 32505856;
    }),
    '37_side_device': (const Size(860, 400), (s) { _linked(s); s.page = 'device'; }),
    '38_toast': (phone, (s) { _nearby(s); s.error('Skopiowano do schowka'); }),
    '39_toast_error': (phone, (s) {
      _linked(s);
      s.page = 'device';
      s.error('Nie udało się połączyć. Otwórz Flit na drugim urządzeniu i sprawdź, czy oba są w tej samej sieci.');
    }),
    '40_model': (phone, (s) { s.profile = const PhoneProfile('Google Pixel 9'); s.shareModel = true; s.page = 'profile'; }),
    '41_changelog': (phone, (s) => s.page = 'changelog'),
    '42_advanced': (phone, (s) => s.page = 'advanced'),
    '43_history_off': (phone, (s) => s.page = 'history'),
    '44_queue_empty': (phone, (s) => s.page = 'queue'),
    '45_small_code': (const Size(320, 568), (s) {
      _nearby(s);
      s.connection = _Peer();
      s.verificationCode = '4F2A91C7D03E7B58';
      s.approveSession = () async {};
      s.peerIdentity = PeerIdentity('AAAA', 'A1B2 C3D4 E5F6 0718 9A0B');
    }),
    '46_english': (phone, (s) { _nearby(s); _files(s); s.language = 'en'; }),
    '47_text_waits': (phone, (s) { _nearby(s); s.waitingText = 'https://example.com'; }),
    '48_mark': (phone, (s) { _nearby(s); _files(s); ['a', 'b'].forEach(s.toggleMark); }),
    '49_mark_small': (const Size(320, 568), (s) { _nearby(s); _files(s); ['a', 'b'].forEach(s.toggleMark); }),
    '50_several': (phone, (s) { _several(s); s.page = 'several'; }),
    '51_several_over': (phone, (s) { _several(s, over: true); s.page = 'several'; }),
    '52_several_small': (const Size(320, 568), (s) { _several(s); s.page = 'several'; }),
    '53_several_side': (const Size(860, 400), (s) { _several(s); s.page = 'several'; }),
    '54_several_start': (phone, _several),
    '55_several_tablet': (const Size(1100, 760), (s) { _several(s, over: true); s.page = 'several'; }),
    '56_code_other_name': (phone, (s) => _doubt(s, ['Telefon służbowy'])),
    '57_code_same_name': (phone, (s) => _doubt(s, ['Pixel 9', 'Pixel 9'])),
    '58_code_taken_small': (const Size(320, 568), (s) => _doubt(s, ['Telefon służbowy', 'Pixel 9'], warning: true)),
    '59_iphone_start': (phone, _iphone((s) { _nearby(s); _files(s); })),
    '60_iphone_blocked': (phone, _iphone((s) {
      s.socket = _Udp();
      s.addresses = ['192.168.1.112'];
      s.discoveryStatus = iosNetworkDenied;
    })),
    '61_iphone_received': (phone, _iphone((s) {
      _linked(s);
      s.page = 'transfer';
      s.incomingName = 'IMG_4127.HEIC';
      s.receivedPaths.add(s.lastSavedPath = '/x/Documents/IMG_4127 (2).HEIC');
      s.transferPhase = 'done';
      s.transferTotal = s.transferBytes = 3145728;
    })),
    '62_iphone_settings': (const Size(412, 2300), _iphone((s) => s.page = 'settings')),
    '63_iphone_security': (const Size(412, 1500), _iphone((s) => s.page = 'security')),
    '32_transferdiag': (const Size(412, 1300), (s) {
      s.page = 'transferdiag';
      s.transferDiag.records.add(TransferRecord(sent: false, size: 1326291000, at: DateTime(2026, 12, 17))
        ..binary = true ..ok = true ..chunks = 20237 ..peak = 64000000
        ..waitMs = 3100 ..transferMs = 22400 ..finishMs = 1900 ..totalMs = 27400);
    }),
  };

  setUpAll(() async {
    if (enabled) await _fonts();
  });

  for (final entry in scenarios.entries) {
    testWidgets('snapshot ${entry.key}', (tester) async {
      final (size, setup) = entry.value;
      tester.view.devicePixelRatio = 1.5;
      tester.view.physicalSize = size * 1.5;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({'onboarded': true, 'newsSeen': appVersion});
      await tester.pumpWidget(MaterialApp(debugShowCheckedModeBanner: false, theme: flitTheme(Look.night), home: const MostHome()));
      await tester.pumpAndSettle();
      final state = tester.state<MostHomeState>(find.byType(MostHome));
      state.update(() => setup(state));
      await tester.pumpAndSettle();
      await expectLater(find.byType(MostHome), matchesGoldenFile('snapshots/${entry.key}.png'));
      await tester.pumpWidget(const SizedBox.shrink());
    }, skip: !enabled);
  }
}
