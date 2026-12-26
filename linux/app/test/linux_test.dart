import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _downloads = 'https://github.com/3mmajestic/MOST-Project/releases/download/';

Map<String, Object?> _release(String tag, String file, {bool draft = false, String base = _downloads}) => {
  'tag_name': tag,
  'draft': draft,
  'assets': [{'name': file, 'browser_download_url': '$base$tag/$file'}],
};

void main() {
  test('Broadcast addresses come from connected networks only', () {
    const table = 'Iface\tDestination\tGateway\tFlags\tRefCnt\tUse\tMetric\tMask\tMTU\tWindow\tIRTT\n'
        'wlp3s0\t00000000\t0101A8C0\t0003\t0\t0\t600\t00000000\t0\t0\t0\n'
        'wlp3s0\t0001A8C0\t00000000\t0001\t0\t0\t600\t00FFFFFF\t0\t0\t0\n'
        'eth0\t0000000A\t00000000\t0001\t0\t0\t100\t0000F0FF\t0\t0\t0\n'
        'tun0\t0100080A\t00000000\t0005\t0\t0\t0\tFFFFFFFF\t0\t0\t0\n'
        'śmieci\n';
    expect(routeBroadcasts(table), {'192.168.1.255', '10.15.255.255'});
    expect(routeBroadcasts(''), isEmpty);
  });

  test('Free space matches df', () async {
    final df = await Process.run('df', ['--output=avail', '-B1', '/']);
    final expected = int.parse(df.stdout.toString().trim().split('\n').last);
    expect((linuxFreeSpace('/')! - expected).abs(), lessThan(200 << 20));
    expect(linuxFreeSpace('/nie/ma'), isNull);
  });

  test('A folder ZIP keeps names and empty folders, and skips links', () async {
    final root = await Directory.systemTemp.createTemp('most-linux-');
    addTearDown(() => root.delete(recursive: true));
    final folder = Directory('${root.path}/Zdjęcia \$(id) \'x\'');
    await Directory('${folder.path}/pusty').create(recursive: true);
    await File('${folder.path}/pod/ą.txt').create(recursive: true);
    await File('${folder.path}/pod/ą.txt').writeAsString('treść');
    await File('${folder.path}/.ukryty').writeAsString('h');
    await File('${root.path}/poza.txt').writeAsString('SEKRET');
    await Link('${folder.path}/link').create('${root.path}/poza.txt');
    await Link('${folder.path}/petla').create(folder.path);
    await Process.run('mkfifo', ['${folder.path}/fifo']);
    final zip = await packFolder(folder.path);
    addTearDown(() => zip.parent.delete(recursive: true));
    final out = '${root.path}/out';
    expect((await Process.run('unzip', ['-q', zip.path, '-d', out])).exitCode, 0);
    final names = [await for (final e in Directory(out).list(recursive: true, followLinks: false)) e.path.substring(out.length + 1)]..sort();
    final base = zip.uri.pathSegments.last.replaceAll('.zip', '');
    expect(names, [base, '$base/.ukryty', '$base/pod', '$base/pod/ą.txt', '$base/pusty']);
    expect(await File('$out/$base/pod/ą.txt').readAsString(), 'treść');
    expect(await zip.parent.list().length, 1);
    expect((await linuxCacheFolder.stat()).mode & 0x1ff, 0x1c0);
  });

  test('A folder that holds the ZIPs of Flit does not pack them', () async {
    await folderPackRoot.create(recursive: true);
    final beside = await linuxCacheFolder.createTemp('most-test-');
    addTearDown(() => beside.delete(recursive: true));
    await File('${beside.path}/a.txt').writeAsString('a');
    final zip = await packFolder(linuxCacheFolder.path);
    addTearDown(() => zip.parent.delete(recursive: true));
    final names = '${(await Process.run('unzip', ['-Z1', zip.path])).stdout}';
    expect(names, contains('${beside.uri.pathSegments.lastWhere((p) => p.isNotEmpty)}/a.txt'));
    expect(names, isNot(contains('MOST-zip')));
    await expectLater(packFolder(folderPackRoot.path), throwsA(isA<FileSystemException>()));
    await expectLater(packFolder(zip.parent.path), throwsA(isA<FileSystemException>()));
    final link = Link('${beside.path}/link');
    await link.create(folderPackRoot.path);
    await expectLater(packFolder(link.path), throwsA(isA<FileSystemException>()));
  });

  test('An unreadable file stops the packing and leaves nothing', () async {
    final root = await Directory.systemTemp.createTemp('most-linux-');
    addTearDown(() => root.delete(recursive: true));
    await File('${root.path}/a.txt').writeAsString('a');
    await Process.run('chmod', ['000', '${root.path}/a.txt']);
    await expectLater(packFolder(root.path), throwsA(isA<FileSystemException>()));
    // Other tests pack into the same place at the same time.
    final left = await folderPackRoot.list(recursive: true).map((e) => e.uri.pathSegments.last).toList();
    expect(left, isNot(contains(folderZipName(root.path))));
  });

  test('Only a newer Linux release with its package is announced', () {
    final good = [
      _release('windows-0.2.0-dev-b90', 'MOST-Windows-0.2.0-dev-b90.zip'),
      _release('linux-0.1.1-dev-b2', 'MOST-Linux-0.1.1-dev-b2-amd64.deb'),
      _release('linux-0.1.2-dev-b3', 'MOST-Linux-0.1.2-dev-b3-amd64.deb'),
      _release('linux-0.1.0-dev-b1', 'MOST-Linux-0.1.0-dev-b1-amd64.deb'),
    ];
    expect(pickLinuxRelease(good, 1), (version: '0.1.2-dev', build: 3));
    final beta = [_release('linux-0.4.0-beta-b5', 'MOST-Linux-0.4.0-beta-b5-amd64.deb'), ...good];
    expect(pickLinuxRelease(beta, 4), (version: '0.4.0-beta', build: 5));
    expect(pickLinuxRelease(beta, 5), isNull);
    expect(pickLinuxRelease(good, 3), isNull);
    for (final bad in <Object?>[
      _release('linux-0.1.2-dev-b3', 'MOST-Linux-0.1.2-dev-b3-amd64.deb', draft: true),
      _release('linux-0.1.2-dev-b3', 'MOST-Linux-0.1.2-dev-b3-x64.tar.gz'),
      _release('linux-0.1.2-dev-b3', 'MOST-Linux-0.1.2-dev-b3-amd64.deb', base: 'https://github.com/other/fork/releases/download/'),
      _release('linux-<b>-b3', 'MOST-Linux-<b>-b3-amd64.deb'),
      {'tag_name': 'linux-0.1.2-dev-b3', 'assets': 'x'},
      {'tag_name': 7},
      'x',
      null,
    ]) {
      expect(pickLinuxRelease([bad], 1), isNull, reason: '$bad');
    }
    expect(pickLinuxRelease({'message': 'rate limited'}, 1), isNull);
  });

  test('The published public key is the one the apps trust', () {
    final pem = File('../flit-public-key.pem').readAsLinesSync().where((line) => !line.startsWith('-')).join();
    expect(base64Decode(pem), hexBytes(updatePublicKey));
  });

  test('The newest changelog entry is this version', () {
    expect(linuxChangelog.first.version, linuxVersion);
  });

  testWidgets('Settings and news speak about Linux, not Windows', (tester) async {
    linuxScreens = true;
    addTearDown(() => linuxScreens = false);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 3200);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({'onboarded': true, 'language': 'pl', 'riskAccepted': linuxVersion, 'newsSeen': linuxVersion});
    await tester.pumpWidget(MostApp(preferences: await SharedPreferences.getInstance()));
    await tester.pumpAndSettle();
    final state = tester.state<MostHomeState>(find.byType(MostApp));
    state.openPage('settings');
    await tester.pumpAndSettle();
    expect(find.textContaining('Windows'), findsNothing);
    expect(find.text('Powiadomienia'), findsOneWidget);
    expect(find.textContaining('$linuxVersion (build $linuxBuild)'), findsOneWidget);
    expect(find.text('Otwórz stronę pobierania'), findsNothing);
    state.updates.linuxRelease = (version: '9.9.9', build: 99);
    state.updates.phase = UpdatePhase.available;
    state.openPage('settings');
    state.update(() {});
    await tester.pumpAndSettle();
    expect(find.text('Otwórz stronę pobierania'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('about-news')));
    await tester.tap(find.byKey(const ValueKey('about-news')));
    await tester.pumpAndSettle();
    expect(find.textContaining(linuxChangelog.first.items.first.$1), findsOneWidget);
    expect(find.textContaining('Wersja $linuxVersion'), findsOneWidget);
  });

  // Needs a keyring; run with dbus-run-session and an unlocked test keyring.
  final keyring = Platform.environment['MOST_TEST_KEYRING'] == '1';
  test('The keyring seals the key and refuses a changed box', () async {
    const vault = KeyringVault();
    expect(await vault.open(base64Encode(List.filled(60, 1))), isNull);
    final seed = List<int>.generate(32, (i) => i * 7 % 256);
    final sealed = await vault.seal(seed);
    expect(sealed, isNotNull);
    expect(await vault.open(sealed!), seed);
    expect(await vault.open((await vault.seal(seed))!), seed);
    final box = base64Decode(sealed);
    box[20] ^= 1;
    expect(await vault.open(base64Encode(box)), isNull);
    expect(await vault.open('nie base64'), isNull);
  }, skip: !keyring);

  test('A plain key moves into the keyring and stays the same identity', () async {
    String? sealed;
    var dropped = false;
    final store = IdentityStore()..load(base64Encode(List<int>.filled(32, 5)), sealed: null, vault: const KeyringVault(),
        saveSealed: (value) => sealed = value, dropPlain: () => dropped = true);
    final before = (await DeviceIdentity.fromSeed(List<int>.filled(32, 5))).publicKey;
    expect((await store.identity).publicKey, before);
    expect(dropped, isTrue);
    final again = IdentityStore()..load(null, sealed: sealed, vault: const KeyringVault());
    expect((await again.identity).publicKey, before);
    expect(again.protection, const KeyringVault().name);
  }, skip: !keyring);

  test('Without a keyring service opening fails for now, not forever', () async {
    await expectLater(const KeyringVault().open(base64Encode(List.filled(60, 1))), throwsA(anything));
  }, skip: Platform.environment['MOST_TEST_NO_KEYRING'] != '1');
}
