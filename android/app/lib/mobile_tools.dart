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

extension PhoneTools on MostHomeState {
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
    dropUnusedCopies();
    unawaited(persist('recent', recent.map((e) => e.encode()).toList()));
  }

  void record(String filename, int bytes, bool received) {
    pulse();
    if (!history) return;
    recent.insert(0, TransferEntry(filename, bytes, received, DateTime.now(), device: sessionName));
    trimHistory();
  }

  void measure(int bytes) {
    transferBytes = bytes;
    final ms = transferClock.elapsedMilliseconds;
    if (ms - _noticeAt < 300 && bytes < transferTotal) return;
    _noticeAt = ms;
    if (progressNotice && Platform.isAndroid && transferTotal > 0) {
      final percent = delivering ? (severalLevel * 100).floor() : bytes * 100 ~/ transferTotal;
      unawaited(androidChannel.invokeMethod<void>('progress', percent)
        .catchError((Object _) {}));
    }
  }

  Future<dynamic> onNative(MethodCall call) async {
    if (call.method == 'shared') await importShared();
    if (call.method == 'pickFiles') await pickFromTile();
    if (call.method == 'updateStatus') updates.nativeStatus(call.arguments);
    if (call.method == 'hashProgress') {
      final args = call.arguments;
      if (args is Map && args['id'] is int && args['done'] is int) {
        hashProgressListeners[args['id'] as int]?.call(args['done'] as int);
      }
    }
  }

  // The Flit tile in quick settings: straight to the list of files. During
  // the start load() asks again, once there is a screen. A question or a
  // window over the app comes first; the tap is then only a way in.
  Future<void> pickFromTile() async {
    if (booting) return;
    try {
      if (await androidChannel.invokeMethod<bool>('takePick') != true) return;
    } catch (_) {
      return;
    }
    // Coming back through the tile closed a list opened before.
    for (var i = 0; i < 20 && mounted && picking; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    if (!mounted || welcome || _Mobile(this)._covered) return;
    putAway();
    final before = Set<PlatformFile>.identity()..addAll(files);
    await pick(more: transferBusy || delivering);
    if (!mounted || transferPhase != 'idle' || delivering || files.every(before.contains)) return;
    update(showQueue);
  }

  Future<void> importShared() async {
    try {
      final rows = await androidChannel.invokeListMethod<dynamic>('sharedItems');
      if (!mounted || rows == null || rows.isEmpty) return;
      final items = <PlatformFile>[];
      var texts = 0, failed = 0, skipped = 0;
      for (final r in rows) {
        if (r is! Map) continue;
        if (r['path'] is String && r['name'] is String && r['size'] is int) {
          items.add(PlatformFile(name:r['name'], path:r['path'], size:r['size']));
        } else if (r['text'] is String) {
          // A link or a text, never sent before a tap on a device. The other
          // side refuses a text with a NUL character.
          final text = (r['text'] as String).replaceAll('\u0000', '');
          if (text.trim().isEmpty) {
            failed++;
            continue;
          }
          putText(text);
          texts++;
        } else if (r['skipped'] is int) {
          skipped += r['skipped'] as int;
        } else {
          failed++;
        }
      }
      addFiles(items);
      // What was shared to Flit waits on the start screen for a device. It
      // takes the place of what a device sent before it left.
      if (items.length + texts > 0 && connection == null) putAway();
      if (items.length + texts > 0 && transferPhase == 'idle' && !delivering) update(showQueue);
      if (skipped > 0) {
        // More than one approval on the other device can cover.
        final unread = failed == 0 ? '' : tr(' Nie udało się też odczytać: $failed.', ' Could not read: $failed.');
        error(tr('Za dużo plików naraz. Pominięto: $skipped. Udostępnij je osobno albo wyślij cały folder.$unread',
            'Too many files at once. Skipped: $skipped. Share them separately or send the whole folder.$unread'));
      } else if (failed > 0) {
        error(tr('Pominięto za duże lub niedostępne pliki.', 'Skipped large or unavailable files.'));
      } else if (texts > 0 && (transferPhase != 'idle' || delivering)) {
        error(tr('Tekst czeka na ekranie startowym.', 'The text waits on the start screen.'));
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
        if (label != null) {
          update(() {
            folderLabel = label;
            folderMissing = false;
          });
        }
      }
    } on PlatformException catch (problem) {
      if (mounted) {
        error(problem.code == 'TREE_TOO_MANY'
            ? tr('Ten folder ma ponad 65 000 plików i folderów. Wyślij jego podfoldery osobno.',
                'This folder has more than 65,000 files and folders. Send its subfolders separately.')
            : tr('Sprawdź dostęp do folderu i wolne miejsce.', 'Check folder access and free space.'));
      }
    } catch (_) {
      if (mounted) error(tr('Sprawdź dostęp do folderu i wolne miejsce.', 'Check folder access and free space.'));
    } finally { update(() => picking = false); }
  }

  // The system keeps the address of a folder that was deleted since, is on a
  // card that was taken out, or may no longer be written to. Asked before a
  // file is accepted: otherwise all of it arrives and only then is it lost.
  Future<void> checkFolder() async {
    if (!androidTransfers || folderLabel.isEmpty) return;
    final label = folderLabel;
    var there = false;
    try {
      there = await androidChannel.invokeMethod<bool>('folderReady').timeout(const Duration(seconds: 5)) ?? false;
    } catch (_) { /* No answer is a reason to ask. */ }
    if (mounted && folderLabel == label && folderMissing == there) update(() => folderMissing = !there);
  }
}

extension Pairing on MostHomeState {
  bool get pairingBusy => starting || connecting || connection != null || delivering;

  Future<void> handlePairingScan(Iterable<String?> values) async {
    if (!mounted || shownPage != 'scan' || pairingBusy) return;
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
    pulse();
    update(() {
      trail.remove('link');
      page = 'link';
    });
    await directConnect();
  }

  Future<void> directConnect() async {
    if (!mounted || shownPage != 'link' || pairingBusy) return;
    final address = localAddress(ip.text);
    if (address == null || addresses.contains(address)) {
      error(tr('Wpisz lokalny adres IPv4 drugiego urządzenia.', 'Enter the other device’s local IPv4 address.'));
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    // What waits on the start screen goes to the device behind the code.
    final waiting = waitingNow;
    if (socket == null) await startDiscovery();
    if (!mounted || shownPage != 'link' || pairingBusy) return;
    if (socket == null) {
      error(tr('Nie udało się włączyć wykrywania. Sprawdź Wi-Fi i spróbuj ponownie.',
          'Could not start discovery. Check Wi-Fi and try again.'));
      return;
    }
    if (addresses.contains(address)) {
      error(tr('To adres tego telefonu.', 'This is this phone’s address.'));
      return;
    }
    sendOnConnect = waiting;
    await connectPeer(address);
    if (!mounted || shownPage != 'link') return;
    if (connection != null) {
      update(() {
        trail.clear();
        page = 'device';
      });
    } else {
      sendOnConnect = null;
      error(tr('Nie udało się połączyć. Sprawdź, czy oba urządzenia są w tej samej sieci.',
          'Could not connect. Check that both devices are on the same network.'));
    }
  }
}
