part of 'main.dart';

Future<bool> _prepareWindow() async {
  if (!Platform.isWindows) return false;
  try {
    await windowManager.ensureInitialized();
    await windowManager.waitUntilReadyToShow(const WindowOptions(
      minimumSize: Size(440, 560),
      title: 'Flit',
    ));
    await windowManager.setTitleBarStyle(TitleBarStyle.hidden, windowButtonVisibility: false);
    return true;
  } catch (_) {
    // Keep the system frame when desktop window controls are unavailable.
    return false;
  }
}

// How far the transfer is, on the taskbar button: visible also when the
// window is minimised. Cosmetic, so a failure is ignored.
class TaskbarProgress {
  TaskbarProgress(this._set);
  // 0..1 draws the bar, a negative value removes it.
  final Future<void> Function(double value) _set;
  int? _percent;

  void show(int done, int total) {
    final percent = total <= 0 ? 0 : min(100, done * 100 ~/ total);
    if (percent == _percent) return;
    _percent = percent;
    unawaited(_send(percent / 100));
  }

  void clear() {
    if (_percent == null) return;
    _percent = null;
    unawaited(_send(-1));
  }

  Future<void> _send(double value) async {
    try { await _set(value); } catch (_) { /* The transfer matters more. */ }
  }
}

class _WindowLayout {
  bool changing = false;

  Future<void> toggleMaximize() async {
    if (changing) return;
    if (await windowManager.isMaximized()) {
      await windowManager.unmaximize();
    } else {
      await windowManager.maximize();
    }
  }
}

extension DesktopActions on MostHomeState {
  // Free bytes for the current user on the volume of [path], or null.
  static Future<int?> freeSpace(String path) async {
    if (Platform.isLinux) return linuxFreeSpace(path);
    if (!Platform.isWindows) return null;
    try {
      return using((arena) {
        final free = arena<ffi.Uint64>();
        final total = arena<ffi.Uint64>();
        final all = arena<ffi.Uint64>();
        final query = ffi.DynamicLibrary.open('kernel32.dll').lookupFunction<
            ffi.Int32 Function(ffi.Pointer<Utf16>, ffi.Pointer<ffi.Uint64>, ffi.Pointer<ffi.Uint64>, ffi.Pointer<ffi.Uint64>),
            int Function(ffi.Pointer<Utf16>, ffi.Pointer<ffi.Uint64>, ffi.Pointer<ffi.Uint64>, ffi.Pointer<ffi.Uint64>)>(
            'GetDiskFreeSpaceExW');
        final ok = query(path.toNativeUtf16(allocator: arena), free, total, all);
        return ok == 0 ? null : free.value;
      });
    } catch (_) {
      return null;
    }
  }

  // Kept partial downloads stay out of sight in the download folder.
  static void hideFolder(Directory folder, bool hidden) {
    if (!Platform.isWindows) return;
    try {
      using((arena) {
        final kernel = ffi.DynamicLibrary.open('kernel32.dll');
        final read = kernel.lookupFunction<ffi.Uint32 Function(ffi.Pointer<Utf16>),
            int Function(ffi.Pointer<Utf16>)>('GetFileAttributesW');
        final write = kernel.lookupFunction<ffi.Int32 Function(ffi.Pointer<Utf16>, ffi.Uint32),
            int Function(ffi.Pointer<Utf16>, int)>('SetFileAttributesW');
        final path = folder.path.toNativeUtf16(allocator: arena);
        final now = read(path);
        if (now == 0xFFFFFFFF) return;
        write(path, hidden ? now | 0x2 : now & ~0x2);
      });
    } catch (_) {
      // Hiding is cosmetic.
    }
  }

  // Dropped or pasted files and folders, checked like files chosen in the picker.
  Future<List<PlatformFile>?> _checked(List<String> paths) async {
    try {
      final selection = <PlatformFile>[];
      for (final path in paths) {
        if (await FileSystemEntity.type(path) == FileSystemEntityType.directory) {
          // A folder travels as one ZIP, like on Android.
          final zip = await addFolder(path);
          if (zip == null) return null;
          selection.add(zip);
          continue;
        }
        final file = File(path), name = path.split(Platform.pathSeparator).last;
        if (!await file.exists()) throw const FormatException();
        final bytes = await file.length();
        if (!validTransferName(name) || !validTransferSize(bytes)) {
          if (mounted) error(tr('Sprawdź nazwy i rozmiary plików.', 'Check the file names and sizes.'));
          return null;
        }
        selection.add(PlatformFile(name: name, path: path, size: bytes));
      }
      return selection;
    } catch (_) {
      if (mounted) error(tr('Nie można otworzyć pliku.', 'Could not open this file.'));
      return null;
    }
  }

  // On the start tile the files wait for a device. On the tile of a device
  // they go to it: a connection first, with the code or key check as always.
  // On the open device they go at once, or after the file that is moving.
  // The recipient still accepts or declines them.
  Future<void> dropped(DropDoneDetails details, {String? peer, bool session = false}) async {
    update(() {
      dragging = false;
      hoverPeer = null;
    });
    if (details.files.isEmpty) return;
    await _give(() => _checked([for (final item in details.files) item.path]), peer: peer, session: session);
  }

  // [read] gives the files once it is clear that they can go there.
  Future<void> _give(Future<List<PlatformFile>?> Function() read, {String? peer, bool session = false}) async {
    // Files on their way to several devices: these wait for a tap of their own.
    if (delivering) {
      if (pickerBusy) return;
      final selection = await read();
      if (selection != null && mounted) addFiles(selection);
      return;
    }
    if (pickerBusy || decisionPending || connecting) return;
    putAway();
    // The device of this page already left: they wait on the start screen.
    if (connection == null) session = false;
    final sending = sendingNow;
    // On its page or on its tile of the start screen.
    final here = session || _linkedWith(peer);
    if (here && sending) {
      final link = connection;
      final selection = await read();
      if (selection == null || !mounted) return;
      addFiles(selection);
      await follow([for (final file in selection) if (files.any((item) => identical(item, file))) file], link);
      return;
    }
    // On the start tile they can wait for the end of a transfer.
    if (transferPhase != 'idle' && (peer != null || session)) {
      error(tr('Poczekaj, aż skończy się bieżący transfer.', 'Wait until the current transfer ends.'));
      return;
    }
    // openDevice also sends pending text. An open session only offers files.
    bool conflicts() {
      if (peer != null && waitingText != null) {
        error(tr('Najpierw wyślij lub usuń oczekujący tekst.',
            'Send or remove the pending text first.'));
        return true;
      }
      if ((!session && peer == null) || files.isEmpty) return false;
      error(tr('Najpierw wyślij lub wyczyść bieżącą listę.',
          'Send or clear the current list first.'));
      return true;
    }
    if (conflicts()) return;
    final link = connection, target = peers[peer];
    final choice = target == null ? null : _choiceOf(peer!); // as the tiles stand now
    final selection = await read();
    // Reading metadata or packing a folder can take time.
    if (selection == null || selection.isEmpty || !mounted || conflicts()) return;
    addFiles(selection);
    final now = peers[peer];
    if (session) {
      // A lost session leaves them waiting on the start screen.
      if (link != null && identical(connection, link) && verified) await offerFile();
    } else if (peer != null && target != null && now?.$1 == target.$1 && now?.$2 == target.$2) {
      await openDevice(peer, choice); // still the device they were dropped on
    }
  }

  static const _channel = MethodChannel('pl.majestic.most/desktop');

  Future<void> configureShell() async {
    final revision = ++_shellRevision;
    final options = (toTray ? 1 : 0) | (notices ? 2 : 0) | (polish ? 4 : 0);
    try {
      if (await _channel.invokeMethod<bool>('configure', options) == true) return;
    } catch (_) {
      // The portable app is usable even when the shell is unavailable.
    }
    if (!mounted || revision != _shellRevision) return;
    // On Linux notifications work without a tray icon.
    update(() { toTray = false; if (!linuxApp) notices = false; });
    unawaited(persist('toTray', false));
    if (!linuxApp) unawaited(persist('notices', false));
    final message = linuxApp
        ? tr('Ten pulpit nie pokazuje ikon w zasobniku. Flit pozostanie w oknie.',
            'This desktop shows no tray icons. Flit will stay in a window.')
        : tr('Zasobnik Windows jest niedostępny. Flit pozostanie w oknie.',
            'Windows tray unavailable. Flit will stay in a window.');
    if (messenger.currentState == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) error(message); });
    } else {
      error(message);
    }
  }

  Future<void> notifyShell(String kind) async {
    if (!notices) return;
    try {
      if (await _channel.invokeMethod<bool>('notice', kind) == true) return;
    } catch (_) {
      // Delivery is optional, including when Explorer is restarting.
    }
    if (mounted && kind == 'test') {
      error(linuxApp
          ? tr('System nie przyjął powiadomienia.', 'The system did not accept the notification.')
          : tr('Windows nie przyjął powiadomienia.', 'Windows did not accept the notification.'));
    }
  }

  Future<void> copyAddress(String address) async {
    try {
      await Clipboard.setData(ClipboardData(text: address));
      if (mounted) error(tr('Skopiowano adres IP.', 'IP address copied.'));
    } catch (_) {
      if (mounted) error(tr('Nie udało się skopiować adresu.', 'Could not copy the address.'));
    }
  }

  Future<void> openDirectory(String path) async {
    try {
      final folder = Directory(path);
      if (Platform.isLinux) {
        if (path.isEmpty || !folder.isAbsolute || !await folder.exists()) throw const FileSystemException();
        await linuxOpen(folder.path);
        return;
      }
      final windows = Platform.environment['SystemRoot'];
      if (path.isEmpty || !folder.isAbsolute || windows == null ||
          !await folder.exists()) {
        throw const FileSystemException();
      }
      // Only a directory picked locally or created by IncomingFile.save.
      // No shell command and no remote filename passed to Explorer.
      await Process.start('$windows/Explorer.exe', [folder.path], mode: ProcessStartMode.detached);
    } catch (_) {
      if (mounted) {
        error(tr('Nie można otworzyć folderu. Sprawdź, czy nadal istnieje.',
            'Could not open the folder. Check that it still exists.'));
      }
    }
  }

}

// SHA-256 of a whole file with Windows CNG (bcrypt.dll), which uses the
// CPU's SHA instructions where present. Runs on its own isolate and reads
// straight into native memory. Any failure falls back to the Dart digest.
Future<String> windowsFileHash(String path, void Function(int done) progress) async {
  final updates = ReceivePort();
  final result = Completer<String>();
  updates.listen((message) {
    if (message is int) {
      progress(message);
    } else if (message is String) {
      if (!result.isCompleted) result.complete(message);
    } else if (!result.isCompleted) {
      // An error from the isolate, or its exit without a digest.
      result.completeError(const FormatException('Hash failed'));
    }
  });
  Isolate? worker;
  try {
    worker = await Isolate.spawn(_cngHashMain, (path, updates.sendPort),
        onError: updates.sendPort, onExit: updates.sendPort);
    final digest = await result.future;
    if (base64Decode(digest).length != 32) throw const FormatException('Hash failed');
    return digest;
  } finally {
    updates.close();
    worker?.kill();
  }
}

typedef _Handle = ffi.Pointer<ffi.Void>;

void _cngHashMain((String, SendPort) args) {
  final (path, out) = args;
  final bcrypt = ffi.DynamicLibrary.open('bcrypt.dll');
  final open = bcrypt.lookupFunction<
      ffi.Int32 Function(ffi.Pointer<_Handle>, ffi.Pointer<Utf16>, ffi.Pointer<Utf16>, ffi.Uint32),
      int Function(ffi.Pointer<_Handle>, ffi.Pointer<Utf16>, ffi.Pointer<Utf16>, int)>('BCryptOpenAlgorithmProvider');
  final create = bcrypt.lookupFunction<
      ffi.Int32 Function(_Handle, ffi.Pointer<_Handle>, ffi.Pointer<ffi.Uint8>, ffi.Uint32, ffi.Pointer<ffi.Uint8>, ffi.Uint32, ffi.Uint32),
      int Function(_Handle, ffi.Pointer<_Handle>, ffi.Pointer<ffi.Uint8>, int, ffi.Pointer<ffi.Uint8>, int, int)>('BCryptCreateHash');
  final hashData = bcrypt.lookupFunction<
      ffi.Int32 Function(_Handle, ffi.Pointer<ffi.Uint8>, ffi.Uint32, ffi.Uint32),
      int Function(_Handle, ffi.Pointer<ffi.Uint8>, int, int)>('BCryptHashData');
  final finish = bcrypt.lookupFunction<
      ffi.Int32 Function(_Handle, ffi.Pointer<ffi.Uint8>, ffi.Uint32, ffi.Uint32),
      int Function(_Handle, ffi.Pointer<ffi.Uint8>, int, int)>('BCryptFinishHash');
  final destroy = bcrypt.lookupFunction<ffi.Int32 Function(_Handle), int Function(_Handle)>('BCryptDestroyHash');
  final close = bcrypt.lookupFunction<ffi.Int32 Function(_Handle, ffi.Uint32), int Function(_Handle, int)>(
      'BCryptCloseAlgorithmProvider');
  using((arena) {
    final algorithm = arena<_Handle>();
    if (open(algorithm, 'SHA256'.toNativeUtf16(allocator: arena), ffi.nullptr, 0) != 0) {
      throw StateError('BCryptOpenAlgorithmProvider');
    }
    try {
      final hash = arena<_Handle>();
      if (create(algorithm.value, hash, ffi.nullptr, 0, ffi.nullptr, 0, 0) != 0) throw StateError('BCryptCreateHash');
      try {
        const block = 1 << 20;
        final buffer = arena<ffi.Uint8>(block);
        final view = buffer.asTypedList(block);
        final file = File(path).openSync();
        try {
          var total = 0, reported = 0;
          while (true) {
            final count = file.readIntoSync(view);
            if (count <= 0) break;
            if (hashData(hash.value, buffer, count, 0) != 0) throw StateError('BCryptHashData');
            total += count;
            if (total - reported >= 32 << 20) {
              reported = total;
              out.send(total);
            }
          }
          out.send(total);
        } finally {
          file.closeSync();
        }
        final digest = arena<ffi.Uint8>(32);
        if (finish(hash.value, digest, 32, 0) != 0) throw StateError('BCryptFinishHash');
        out.send(base64Encode(Uint8List.fromList(digest.asTypedList(32))));
      } finally {
        destroy(hash.value);
      }
    } finally {
      close(algorithm.value, 0);
    }
  });
}

// Mark of the Web, the same as for a file downloaded from the internet:
// SmartScreen checks a received program before it runs, and Office opens a
// received document in Protected View. Never changes the file itself.
Future<bool> markFromNetwork(File file) async {
  if (!Platform.isWindows) return false;
  try {
    await File('${file.path}:Zone.Identifier')
        .writeAsString('[ZoneTransfer]\r\nZoneId=3\r\n', flush: true);
    return true;
  } catch (_) {
    // FAT and exFAT drives have no alternate data streams.
    return false;
  }
}
