part of 'main.dart';

String? localAddress(String value, {bool qr = false}) {
  const prefix = 'most://connect/';
  if (qr && !value.startsWith(prefix)) return null;
  final raw = qr ? value.substring(prefix.length) : value.trim();
  final addr = InternetAddress.tryParse(raw);
  if (addr == null || addr.type != InternetAddressType.IPv4 || raw != addr.address) return null;
  final b = addr.rawAddress;
  if (b[0] == 10 || (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
      (b[0] == 192 && b[1] == 168) || (b[0] == 169 && b[1] == 254)) {
    return raw;
  }
  return null;
}

extension _Tools on MostHomeState {
  void pulse() {
    if (haptic && widget.live) unawaited(HapticFeedback.lightImpact());
  }

  Future<void> persist(String key, Object value) async {
    try {
      final store = await SharedPreferences.getInstance();
      final ok = switch (value) {
        bool flag => await store.setBool(key, flag),
        int n => await store.setInt(key, n),
        String s => await store.setString(key, s),
        List<String> rows => await store.setStringList(key, rows),
        _ => false,
      };
      if (!ok) throw StateError('save');
    } catch (_) {
      if (mounted) error(tr('Błąd zapisu ustawień', 'Could not save preferences'));
    }
  }

  void change(String key, Object value, VoidCallback action) {
    pulse();
    update(action);
    unawaited(persist(key, value));
  }

  void trimHistory() {
    if (!history) recent.clear();
    if (retention > 0) {
      final cutoff = DateTime.now().subtract(Duration(days: retention));
      recent.removeWhere((e) => e.at.isBefore(cutoff));
    }
    if (recent.length > capacity) recent.removeRange(capacity, recent.length);
    sentFiles.removeWhere((entry, _) => !recent.contains(entry));
    unawaited(persist('recent', recent.map((e) => e.encode()).toList()));
  }

  void record(String filename, int bytes, bool received) {
    pulse();
    if (!history) return;
    recent.insert(0, TransferEntry(filename, bytes, received, DateTime.now()));
    trimHistory();
  }

  void measure(int bytes) {
    transferBytes = bytes;
    final ms = transferClock.elapsedMilliseconds;
    if (ms - sampleAt < 300 && bytes < transferTotal) return;
    speeds.add(1000 * (bytes - sampledBytes) / max(1, ms - sampleAt));
    if (speeds.length > 32) speeds.removeAt(0);
    sampleAt = ms;
    sampledBytes = bytes;
    if (progressNotice && Platform.isAndroid && transferTotal > 0) {
      unawaited(androidChannel.invokeMethod<void>('progress', bytes * 100 ~/ transferTotal)
        .catchError((Object _) {}));
    }
  }

  Future<dynamic> onNative(MethodCall call) async {
    if (call.method == 'shared') await importShared();
    if (call.method == 'updateStatus') updates.nativeStatus(call.arguments);
    if (call.method == 'hashProgress') {
      final args = call.arguments;
      if (args is Map && args['id'] is int && args['done'] is int) {
        hashProgressListeners[args['id'] as int]?.call(args['done'] as int);
      }
    }
  }

  Future<void> importShared() async {
    try {
      final rows = await androidChannel.invokeListMethod<dynamic>('sharedItems');
      if (!mounted || rows == null || rows.isEmpty) return;
      final items = <PlatformFile>[];
      for (final r in rows) {
        if (r is Map && r['path'] is String && r['name'] is String && r['size'] is int) {
          items.add(PlatformFile(name:r['name'], path:r['path'], size:r['size']));
        }
      }
      addFiles(items);
      if (items.isNotEmpty && !_hasPrompt) update(() { tab = 1; page = ''; });
      if (items.length != rows.length) {
        error(tr('Pominięto za duże lub niedostępne pliki.', 'Skipped large or unavailable files.'));
      }
    } catch (_) {
      if (mounted) error(tr('Błąd udostępniania', 'Share failed'));
    }
  }

  Future<void> folderAction(String action) async {
    if (picking) return;
    update(() => picking = true);
    try {
      if (action == 'zipFolder') {
        final row = await androidChannel.invokeMapMethod<String,dynamic>(action);
        if (row != null && mounted) {
          addFiles([PlatformFile(name: row['name'], path: row['path'], size: row['size'])]);
        }
      } else {
        final label = await androidChannel.invokeMethod<String>(action);
        if (label != null) update(() => folderLabel = label);
      }
    } catch (_) {
      if (mounted) error(tr('Sprawdź dostęp do folderu i wolne miejsce.', 'Check folder access and free space.'));
    } finally { update(() => picking = false); }
  }

  void navigate(String value) {
    if (_hasPrompt) return;
    FocusManager.instance.primaryFocus?.unfocus();
    pulse();
    update(() {
      page = value;
      if (page == 'history') trimHistory();
    });
  }
}

extension Pairing on MostHomeState {
  bool get pairingBusy => starting || connecting || connection != null;

  Future<void> handlePairingScan(Iterable<String?> values) async {
    if (!mounted || currentPage != 'scan' || pairingBusy) return;
    final codes = <String, PairingCode>{};
    for (final raw in values) {
      final code = parsePairingQr(raw ?? '');
      if (code != null && !addresses.contains(code.address)) codes[code.address] = code;
    }
    // Never pick a device at random when two different codes are in view.
    if (codes.length != 1) return;

    // Leave the scanner before any await. The camera can still deliver
    // callbacks during the outgoing page animation.
    final code = codes.values.single;
    ip.text = code.address;
    // A code with a key and a token pairs without comparing the code.
    if (code.verifiable) expectPairing(code);
    navigate('link');
    await directConnect();
  }

  Future<void> directConnect() async {
    if (!mounted || currentPage != 'link' || pairingBusy) return;
    final address = localAddress(ip.text);
    if (address == null || addresses.contains(address)) {
      error(tr('Wpisz lokalny adres IPv4 drugiego urządzenia.', 'Enter the other device’s local IPv4 address.'));
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    if (socket == null) await startDiscovery();
    if (!mounted || currentPage != 'link' || pairingBusy) return;
    if (socket == null) {
      error(tr('Nie udało się włączyć wykrywania. Sprawdź Wi-Fi i spróbuj ponownie.',
          'Could not start discovery. Check Wi-Fi and try again.'));
      return;
    }
    if (addresses.contains(address)) {
      error(tr('To adres tego telefonu.', 'This is this phone’s address.'));
      return;
    }
    await connectPeer(address);
    if (!mounted || currentPage != 'link') return;
    if (connection != null) {
      update(() => page = '');
    } else {
      error(tr('Nie udało się połączyć. Sprawdź, czy oba urządzenia są w tej samej sieci.',
          'Could not connect. Check that both devices are on the same network.'));
    }
  }
}

class _Rates extends CustomPainter {
  _Rates(this.points, this.color);
  final List<double> points;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    final peak = points.fold<double>(1, (a,b) => max(a,b));
    final curve = Path()..moveTo(0, size.height);
    for (var i = 0; i < points.length; i++) {
      curve.lineTo((i+1)*size.width/points.length, size.height*(1-.92*points[i]/peak));
    }
    canvas.drawPath(curve, Paint()..color = color..strokeWidth = 2..style = PaintingStyle.stroke);
    curve.lineTo(size.width, size.height);
    canvas.drawPath(curve, Paint()..color = color.withValues(alpha:.12));
  }
  @override
  bool shouldRepaint(_Rates oldDelegate) => true;
}
