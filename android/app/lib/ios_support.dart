part of 'main.dart';

// What differs on iPhone. The rest of the app is the same code as on Android
// (ios/README.md). The native side is ios/app/AppDelegate.swift and answers
// on the same channel.

// Tests on a computer play an iPhone whose app folder is this one.
String? iphoneForTests;
bool get onIphone => iphoneForTests != null || Platform.isIOS;
String get mobileSystem => onIphone ? 'iPhone' : 'Android';
String get _iosHome => iphoneForTests ?? Directory.systemTemp.parent.path;

// Unfinished files, out of sight of the Files app and of backups.
String get iosParts => '$_iosHome/Library/Application Support/Parts';

// The app's Documents folder, shown in Files as "On My iPhone › Flit".
Future<String> iosDocuments() async {
  await Directory(iosParts).create(recursive: true);
  final folder = Directory('$_iosHome/Documents');
  await folder.create(recursive: true);
  return folder.path;
}

// "iPhone15,4" is what iOS calls an iPhone 15.
const _iphones = {
  '8,1': '6s', '8,2': '6s Plus', '8,4': 'SE', '9,1': '7', '9,3': '7', '9,2': '7 Plus', '9,4': '7 Plus',
  '10,1': '8', '10,4': '8', '10,2': '8 Plus', '10,5': '8 Plus', '10,3': 'X', '10,6': 'X',
  '11,2': 'XS', '11,6': 'XS Max', '11,8': 'XR', '12,1': '11', '12,3': '11 Pro', '12,5': '11 Pro Max', '12,8': 'SE (2nd)',
  '13,1': '12 mini', '13,2': '12', '13,3': '12 Pro', '13,4': '12 Pro Max',
  '14,2': '13 Pro', '14,3': '13 Pro Max', '14,4': '13 mini', '14,5': '13', '14,6': 'SE (3rd)', '14,7': '14', '14,8': '14 Plus',
  '15,2': '14 Pro', '15,3': '14 Pro Max', '15,4': '15', '15,5': '15 Plus', '16,1': '15 Pro', '16,2': '15 Pro Max',
  '17,1': '16 Pro', '17,2': '16 Pro Max', '17,3': '16', '17,4': '16 Plus', '17,5': '16e',
  '18,1': '17 Pro', '18,2': '17 Pro Max', '18,3': '17', '18,4': 'Air', '18,5': '17e',
  '19,2': '18 Pro', '19,3': '18 Pro Max', '19,7': '18 Pro Max', '19,4': 'Duo',
};
String iphoneModel(Object? id) {
  final value = id is String ? id : '';
  if (value.startsWith('iPad')) return 'iPad';
  final name = value.startsWith('iPhone') ? _iphones[value.substring(6)] : null;
  return name == null ? 'iPhone' : 'iPhone $name';
}

// A file handed over by the native side.
PlatformFile? nativeFile(Object? row) =>
    row is Map && row['path'] is String && row['name'] is String && row['size'] is int
        ? PlatformFile(name: row['name'] as String, path: row['path'] as String, size: row['size'] as int) : null;

// Wi-Fi and the personal hotspot; not mobile data, whose 10.x address would
// look like a local network.
Iterable<NetworkInterface> localInterfaces(Iterable<NetworkInterface> all) =>
    onIphone ? all.where((i) => i.name.startsWith('en') || i.name.startsWith('bridge')) : all;

// Every other address of the /24 networks of [own]: iOS does not tell apps
// the mask, and home networks are nearly always this size.
List<String> neighbourAddresses(Iterable<String> own) {
  final mine = own.where((a) => localAddress(a) != null).toSet();
  final result = <String>{};
  for (final address in mine) {
    final prefix = address.substring(0, address.lastIndexOf('.') + 1);
    for (var i = 1; i < 255; i++) {
      final host = '$prefix$i';
      if (!mine.contains(host)) result.add(host);
    }
  }
  return result.toList();
}

const iosNetworkDenied = 'Nie udało się przeszukać sieci: iPhone blokuje ją dla Flit. Włącz: Ustawienia → Prywatność i ochrona → Sieć lokalna → Flit.';

// Discovery without broadcasts, which iOS allows only with a special
// permission from Apple. Flit asks each address of the network directly
// (every 15 s) and keeps in touch with the devices that answered (every
// 3 s). They answer to this phone alone.
extension IosDiscovery on MostHomeState {
  static const _beatsPerSweep = 5;

  void iosSend(String kind, List<String> hosts, {void Function(int sent)? done}) {
    if (hosts.isEmpty) return;
    unawaited(androidChannel.invokeMethod<int>('udpSend', {
      'data': Uint8List.fromList(discoveryPacket(kind)), 'hosts': hosts, 'port': 45873,
    }).then((count) {
      sentPackets += count ?? 0;
      done?.call(count ?? 0);
    }).catchError((Object error) {
      networkLog('UDP: $error');
    }));
  }

  void iosAnnounce({bool sweep = false}) {
    if (sweep || iosBeat % _beatsPerSweep == 0) {
      iosBeat = 0;
      final hosts = neighbourAddresses(addresses);
      networkLog('TX hello → ${hosts.length}');
      iosSend('hello', hosts, done: (sent) => iosSwept(sent, hosts.first));
    } else {
      iosSend('hello', [for (final peer in peers.values) peer.$2]);
    }
    iosBeat++;
  }

  // Nothing went out: iOS is asking about the local network right now, or the
  // answer was no. Look again soon and find out which. The same when nobody
  // answers, in case the packets vanish without an error.
  void iosSwept(int sent, String host) {
    if (!mounted || socket == null) return;
    if (sent == 0) iosBeat = 0;
    if (sent > 0 && peers.isNotEmpty) return iosBlocked(false);
    if (iosAsking) return;
    iosAsking = true;
    unawaited(androidChannel.invokeMethod<bool>('localNetworkDenied', {'host': host})
        .then((denied) => iosBlocked(denied ?? false))
        .catchError((Object _) {}).whenComplete(() => iosAsking = false));
  }
  void iosBlocked(bool denied) {
    if (!mounted || socket == null || denied == (discoveryStatus == iosNetworkDenied)) return;
    update(() => discoveryStatus = denied ? iosNetworkDenied : 'Wyszukiwanie aktywne');
  }
  void iosSettings() => unawaited(androidChannel.invokeMethod<void>('openSettings').catchError((Object _) {}));

  // iOS stops the app soon after it leaves the screen and may close its
  // ports. A session gets the last half minute; the ports open again later.
  void iosLifecycle(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      if (socket == null && !starting) return;
      iosResume = true;
      if (connection == null && !delivering) stopDiscovery();
    } else if (state == AppLifecycleState.resumed) {
      if (iosResume && connection == null) {
        unawaited(iosRestart());
      } else if (socket != null) {
        // Also back from a system question, such as the one about the network.
        iosBeat = 0;
        announce();
      }
    }
  }
  Future<void> iosRestart() async {
    // Again after this session, or when the present start is over. Between two
    // devices of one delivery is a good moment too, but not while connecting.
    if (!mounted || !iosResume || connection != null || connecting || starting || iosRestarting) return;
    if (socket != null) {
      iosRestarting = true;
      stopDiscovery(quiet: true);
      // Dart closes sockets on another thread: the ports are free a moment later.
      await Future<void>.delayed(const Duration(milliseconds: 300));
      iosRestarting = false;
      // Turned off meanwhile, or away again: then the next return does it.
      if (!mounted || !iosResume || !appVisible) return;
    }
    iosResume = false;
    await startDiscovery();
  }

  // Photos and videos as they are, without a conversion to JPG, or any files.
  // Flit gets copies of what was chosen, and nothing else.
  Future<void> iosPick({required bool photos}) async {
    if (picking) return;
    update(() => picking = true);
    try {
      final rows = await androidChannel.invokeListMethod<dynamic>('pickFiles', {'photos': photos});
      if (!mounted || rows == null) return;
      final chosen = [for (final row in rows) if (nativeFile(row) case final file?) file];
      addFiles(chosen);
      if (chosen.length != rows.length) error(tr('Pominięto za duże lub niedostępne pliki.', 'Skipped large or unavailable files.'));
    } catch (_) {
      if (mounted) error('Nie udało się wybrać plików.');
    } finally {
      update(() => picking = false);
    }
  }

  String get iosSavedWhere {
    final name = lastSavedPath?.split('/').last ?? '';
    return name.isEmpty || name == incomingName
        ? tr('Plik jest w aplikacji Pliki, w folderze Flit.', 'The file is in the Files app, in the Flit folder.')
        : tr('Zapisano jako „$name” w aplikacji Pliki, w folderze Flit.', 'Saved as “$name” in the Files app, in the Flit folder.');
  }
  // The system menu: Photos, other apps, AirDrop.
  Future<void> iosShare() async {
    var shown = false;
    try {
      shown = await androidChannel.invokeMethod<bool>('shareFiles', {'paths': receivedPaths}) ?? false;
    } catch (_) { /* Said below. */ }
    if (mounted && !shown) {
      error(tr('Nie udało się otworzyć menu udostępniania. Plik jest w aplikacji Pliki, w folderze Flit.',
          'Could not open the share menu. The file is in the Files app, in the Flit folder.'));
    }
  }
}
