part of 'main.dart';

// What differs on iPhone. The rest of the app is the same code as on Android
// (ios/README.md). The native side is ios/app/AppDelegate.swift and answers
// on the same channel.
bool get onIphone => Platform.isIOS;
String get mobileSystem => onIphone ? 'iPhone' : 'Android';

// The app's Documents folder, shown in Files as "On My iPhone › MOST".
Future<String> iosDocuments() async {
  final folder = Directory('${Directory.systemTemp.parent.path}/Documents');
  await folder.create(recursive: true);
  return folder.path;
}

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

// Discovery without broadcasts, which iOS allows only with a special
// permission from Apple. MOST asks each address of the network directly
// (every 15 s) and keeps in touch with the devices that answered (every
// 3 s). They answer to this phone alone.
extension IosDiscovery on MostHomeState {
  static const _beatsPerSweep = 5;

  void iosSend(String kind, List<String> hosts) {
    if (hosts.isEmpty) return;
    unawaited(androidChannel.invokeMethod<int>('udpSend', {
      'data': Uint8List.fromList(discoveryPacket(kind)), 'hosts': hosts, 'port': 45873,
    }).then((count) {
      sentPackets += count ?? 0;
    }).catchError((Object error) {
      networkLog('UDP: $error');
    }));
  }

  void iosAnnounce({bool sweep = false}) {
    if (sweep || iosBeat % _beatsPerSweep == 0) {
      iosBeat = 0;
      final hosts = neighbourAddresses(addresses);
      networkLog('TX hello → ${hosts.length}');
      iosSend('hello', hosts);
    } else {
      iosSend('hello', [for (final peer in peers.values) peer.$2]);
    }
    iosBeat++;
  }

  // iOS stops the app soon after it leaves the screen and closes its ports.
  void iosLifecycle(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && socket != null && connection == null && !delivering) {
      iosResume = true;
      stopDiscovery();
    } else if (state == AppLifecycleState.resumed && iosResume) {
      iosResume = false;
      if (socket == null && !starting) unawaited(startDiscovery());
    }
  }

  // Photos and videos as they are: no conversion to JPG.
  Future<void> pickPhotos() async {
    if (picking) return;
    update(() => picking = true);
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.media, allowMultiple: true,
        withData: false, allowCompression: false, compressionQuality: 0);
      if (result != null) addFiles(result.files);
    } catch (_) {
      if (mounted) error('Nie udało się wybrać plików.');
    } finally {
      update(() => picking = false);
    }
  }
}
