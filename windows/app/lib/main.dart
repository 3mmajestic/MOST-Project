import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' show ImageFilter;

import 'package:cryptography/cryptography.dart';
import 'package:webcrypto/webcrypto.dart' as native;
import 'package:desktop_drop/desktop_drop.dart';
import 'package:ffi/ffi.dart' show StringUtf16Pointer, Utf16, using;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData, MethodChannel;
import 'package:window_manager/window_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qr_flutter/qr_flutter.dart';
import 'device_profile.dart';

part 'phone_cards.dart';
part 'artwork.dart';
part 'queue_consent.dart';
part 'streaming.dart';
part 'wire_frames.dart';
part 'metrics.dart';
part 'receipt_safety.dart';
part 'desktop.dart';
part 'preferences.dart';
part 'interface.dart';
part 'transfers.dart';
part 'updater.dart';
part 'diagnostics.dart';
part 'news.dart';
part 'reliability.dart';
part 'file_kinds.dart';
part 'dev_warning.dart';
part 'toast.dart';
part 'handshake.dart';
part 'veil.dart';
part 'security_center.dart';
part 'trust.dart';
part 'text_share.dart';
part 'secure_session.dart';
part 'session_flow.dart';
part 'vault.dart';
part 'folders.dart';
part 'messages.dart';

typedef _MessageBoxW = ffi.Int32 Function(
  ffi.Pointer<ffi.Void>,
  ffi.Pointer<Utf16>,
  ffi.Pointer<Utf16>,
  ffi.Uint32,
);
typedef _ShowMessage = int Function(
  ffi.Pointer<ffi.Void>,
  ffi.Pointer<Utf16>,
  ffi.Pointer<Utf16>,
  int,
);

String startupErrorText(int? windowsError, String locale) {
  final polish = locale.toLowerCase().split(RegExp('[-_]')).first == 'pl';
  // ERROR_LOCK_VIOLATION identifies an exclusive byte-range lock conflict.
  if (windowsError == 33) {
    return polish
        ? 'MOST jest już uruchomiony. Sprawdź otwarte okno lub ikonę w zasobniku.'
        : 'MOST is already running. Check the existing window or system tray.';
  }
  return polish
      ? 'Nie udało się uruchomić MOST. Sprawdź dostęp do folderu danych aplikacji i spróbuj ponownie.'
      : 'MOST could not start. Check access to the application data folder and try again.';
}

void _showStartupError(String message) {
  final show = ffi.DynamicLibrary.open('user32.dll')
      .lookupFunction<_MessageBoxW, _ShowMessage>('MessageBoxW');
  const okWithErrorIcon = 0x00000010; // MB_OK | MB_ICONERROR
  using<void>((arena) {
    show(
      ffi.nullptr,
      message.toNativeUtf16(allocator: arena),
      'MOST'.toNativeUtf16(allocator: arena),
      okWithErrorIcon,
    );
  });
}

RandomAccessFile? instanceLock;
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows) {
    try {
      final folder = Directory('${Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path}/MOST');
      await folder.create(recursive: true);
      instanceLock = await File('${folder.path}/instance.lock').open(mode: FileMode.append);
      await instanceLock!.lock(FileLock.exclusive, 0, 1);
    } catch (error) {
      final code = error is FileSystemException ? error.osError?.errorCode : null;
      try {
        await instanceLock?.close();
      } on FileSystemException {
        // Process exit below also closes any remaining lock handle.
      }
      try {
        _showStartupError(startupErrorText(code, Platform.localeName));
      } catch (_) {
        // A missing Windows API must never start a second application.
        debugPrint('MOST startup failed.');
      }
      exit(1);
    }
  }
  freeSpaceProbe = _DesktopActions.freeSpace;
  if (Platform.isWindows) nativeFileHash = windowsFileHash;
  final frame = await _prepareWindow();
  SharedPreferences? preferences;
  try {
    preferences = await SharedPreferences.getInstance();
  } catch (_) {
    // When preferences are unavailable, ask before starting discovery.
  }
  runApp(MostApp(live: true, preferences: preferences, customFrame: frame));
}

// Largest exactly representable integer across JSON implementations.
const maxFileBytes = 0x1fffffffffffff;
const chunkBytes = 16 * 1024;
const appVersion = '0.1.29-dev';
// Build number of this version. CI builds and publishes with it.
const appBuild = 44;

bool validTransferName(String name) =>
    name.isNotEmpty &&
    name.length <= 180 &&
    !_unsafeDisplay.hasMatch(name) &&
    !name.endsWith('.') &&
    !name.endsWith(' ') &&
    // MOST's own staging name: a received file must never look like one.
    name.toLowerCase() != '.most-part' &&
    !name.contains(RegExp(r'[<>:"/\\|?*\x00-\x1f]')) &&
    !RegExp(r'^(CON|PRN|AUX|NUL|COM[1-9¹²³]|LPT[1-9¹²³]) *(\.|$)',
            caseSensitive: false)
        .hasMatch(name);

// Optional metadata, sent only in the first encrypted offer. Keep space
// for the offer, base64 expansion, authentication tag and frame delimiter.
List<List<Object>>? offerManifest(List<PlatformFile> files, int position) {
  if (position != 0 || files.length < 2 || files.length > 100) return null;
  final rows = <List<Object>>[];
  for (final item in files) {
    if (!validTransferName(item.name) || !validTransferSize(item.size)) return null;
    rows.add([item.name, item.size]);
  }
  return utf8.encode(jsonEncode(rows)).length < 18000 ? rows : null;
}

bool validTransferSize(int size) => size >= 0 && size <= maxFileBytes;

bool hasOfferCollision(String phase) => phase == 'preparing' || phase == 'offered';

// One instance per connection. Never wait for a user decision on an early frame.
class SessionApproval {
  bool local = false;
  bool remote = false;
  Completer<bool>? _pending;

  bool get verified => local && remote;
  bool get sending => _pending != null;

  void begin() {
    if (sending || local) throw StateError('Duplicate approval');
    _pending = Completer<bool>();
  }

  void finish(bool sent) {
    final pending = _pending;
    if (pending == null) return;
    _pending = null;
    local = sent;
    pending.complete(sent);
  }

  Future<bool> allowFrame() async {
    if (!remote) return false;
    if (local) return true;
    final pending = _pending;
    if (pending == null) return false;
    return pending.future;
  }
}

// Keep encryption, counter assignment and socket writes in the same order.
class FrameQueue {
  Future<void> _tail = Future<void>.value();

  Future<void> add(Future<void> Function() write) {
    _tail = _tail.then((_) => write());
    return _tail;
  }
}

String sizeLabel(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1048576) return '${(bytes / 1024).toStringAsFixed(1)} KiB';
  if (bytes < 1073741824) return '${(bytes / 1048576).toStringAsFixed(2)} MiB';
  return '${(bytes / 1073741824).toStringAsFixed(2)} GiB';
}

class MostApp extends StatefulWidget {
  const MostApp({super.key, this.preferences, this.live = false, this.customFrame = false});
  final SharedPreferences? preferences;
  final bool live;
  final bool customFrame;
  @override
  State<MostApp> createState() => MostHomeState();
}

class MostHomeState extends State<MostApp> with WidgetsBindingObserver {
  final messenger = GlobalKey<ScaffoldMessengerState>();
  final scroll = ScrollController();
  SharedPreferences? get prefs => widget.preferences;
  bool get live => widget.live;
  bool get customFrame => widget.customFrame;
  bool welcome = false, autoDiscover = false, motion = false;
  bool keepHistory = false, sound = false, quick = false;
  String language = 'pl', appearance = 'dark', downloadDir = '';
  String savedName = Platform.localHostname;
  String? outgoingName, hoverPeer;
  final recent = <TransferEntry>[];
  final searchHistory = TextEditingController();
  final searchFocus = FocusNode();
  bool? historyDirection;
  bool toTray = false, notices = false, updateCheck = false;
  final updates = UpdateController();
  final transferDiag = TransferDiagnostics();
  int _shellRevision = 0;
  // What's new panel and the advanced settings page.
  bool showNews = false, newsNever = false, newsLogOpen = false, advanced = false, security = false;
  // The changelog was opened from Settings → About, not after an update.
  bool newsFromAbout = false;
  // The development-build warning has not been accepted for this version.
  bool riskPending = false;
  // Forces the 16 KiB Base64 frames of older versions, for troubleshooting.
  bool legacyMode = false;
  // Interrupted downloads kept for resuming, metadata only.
  final partials = PartialStore();
  Timer? purgeTimer;
  int partialBytes = 0;
  // resumedFrom: bytes the recipient already had. peerResume: the other side
  // can resume and understands 'cancel'. discardPartial: the user cancelled.
  int resumedFrom = 0;
  bool peerResume = false, discardPartial = false, _cancelling = false;
  String _cancelReason = '';
  Timer? _keepAlive;
  // The download in progress, remembered in [partials] from its start.
  PartialRecord? _activePartial;
  // Off only in tests, to act exactly like versions without resuming
  // (Windows before 0.1.14, Android before 0.3.18).
  bool resumeProtocol = true;
  bool get decisionPending => connection != null &&
      (!verified || transferPhase == 'incoming' || transferPhase == 'choosing');

  Iterable<TransferEntry> get historyMatches {
    final query = searchHistory.text.trim().toLowerCase();
    return recent.where((row) =>
        (historyDirection == null || historyDirection == row.received) &&
        row.filename.toLowerCase().contains(query));
  }

  void _syncDesktop() {
    if (live && Platform.isWindows) unawaited(_DesktopActions(this).configureShell());
  }

  void _notify(String kind) {
    if (live && Platform.isWindows && notices) unawaited(_DesktopActions(this).notifyShell(kind));
  }

  void changeShell({bool? tray, bool? notifications}) {
    if (tray != null) preference('toTray', tray, () => toTray = tray);
    if (notifications != null) preference('notices', notifications, () => notices = notifications);
    _syncDesktop();
  }
  bool get polish => language == 'pl' || (language == 'auto' &&
      WidgetsBinding.instance.platformDispatcher.locale.languageCode == 'pl');
  bool get light => appearance == 'light' || (appearance == 'auto' &&
      WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.light);
  bool get animate => motion && !WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations;
  String tr(String pl, String en) => polish ? pl : en;
  String translated(String value) => polish ? value : translateStatus(value);
  void update(VoidCallback action) {
    if (mounted) setState(action);
  }
  void top() {
    if (scroll.hasClients) scroll.jumpTo(0);
  }
  void navigate(int value) {
    top();
    update(() { tab = value; advanced = false; security = false; });
  }
  void error(String message) {
    final bar = messenger.currentState;
    final context = messenger.currentContext;
    if (bar == null || context == null) return;
    bar.hideCurrentSnackBar();
    bar.showSnackBar(mostToast(context, translated(message), light: light, accent: accent));
  }
  Future<void> persist(String key, Object value) async {
    final store = prefs;
    if (store == null) return;
    try {
      final ok = switch (value) {
        bool flag => await store.setBool(key, flag),
        int number => await store.setInt(key, number),
        String label => await store.setString(key, label),
        List<String> rows => await store.setStringList(key, rows),
        _ => false,
      };
      if (!ok && mounted) error(tr('Nie zapisano ustawień.', 'Could not save preferences.'));
    } catch (_) {
      if (mounted) error(tr('Nie zapisano ustawień.', 'Could not save preferences.'));
    }
  }
  void preference(String key, Object value, VoidCallback apply) {
    update(apply);
    unawaited(persist(key, value));
  }
  void chooseLanguage(String value) {
    preference('language', value, () => language = value);
    if (toTray || notices) _syncDesktop();
  }
  void chooseTheme(String value) => preference('appearance', value, () => appearance = value);
  void finishWelcome(bool enabled) {
    update(() { welcome = false; autoDiscover = enabled; });
    unawaited(persist('autoDiscover', enabled));
    unawaited(persist('onboarded', true));
    if (enabled && live) unawaited(startDiscovery());
  }
  void changeDiscovery(bool enabled) {
    if (starting || connection != null || connecting) return;
    if (enabled) {
      if (live) unawaited(startDiscovery());
    } else {
      stopDiscovery();
    }
  }
  void saveName() {
    final value = name.text.trim();
    if (!validDeviceLabel(value)) {
      error(tr('Podaj od 1 do 64 znaków bez znaków sterujących.', 'Use 1–64 characters without control characters.'));
      return;
    }
    preference('deviceName', value, () { savedName = value; name.text = value; });
    if (socket != null) announce();
    error(tr('Zmieniono nazwę urządzenia.', 'Device name updated.'));
  }
  Future<void> chooseDirectory() async {
    try {
      final folder = await FilePicker.platform.getDirectoryPath();
      if (mounted && folder != null) {
        preference('downloadDir', folder, () => downloadDir = folder);
      }
    } catch (_) {
      if (mounted) error('Błąd wyboru folderu');
    }
  }
  void recordTransfer(String filename, int bytes, bool received) {
    if (sound && live && Platform.isWindows) {
      try {
        final beep = ffi.DynamicLibrary.open('user32.dll')
            .lookupFunction<ffi.Int32 Function(ffi.Uint32), int Function(int)>('MessageBeep');
        beep(0x40);
      } catch (_) {
        // Sound is optional and must never interrupt the acknowledgement.
      }
    }
    if (!keepHistory) return;
    final entry = TransferEntry(filename, bytes, received, DateTime.now());
    update(() {
      recent.insert(0, entry);
      if (recent.length > 50) recent.removeLast();
    });
    unawaited(persist('recent', recent.map((e) => e.encode()).toList()));
  }
  void clearHistory() {
    update(() {
      recent.clear();
      searchHistory.clear();
      historyDirection = null;
    });
    unawaited(persist('recent', <String>[]));
  }
  Future<void> cleanPartials({bool all = false}) async {
    try {
      await partials.purge(all: all);
      final bytes = await partials.bytes();
      update(() => partialBytes = bytes);
    } catch (_) {
      // Cleaning is retried on the next timer tick.
    }
  }
  void chooseResume(int hours) {
    preference('resumeHours', hours, () => partials.hours = hours);
    unawaited(cleanPartials());
  }
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final config = prefs;
    welcome = !(config?.getBool('onboarded') ?? !live);
    language = config?.getString('language') ?? (live ? 'auto' : 'pl');
    appearance = config?.getString('appearance') ?? 'dark';
    motion = config?.getBool('motion') ?? live;
    savedName = config?.getString('deviceName') ?? Platform.localHostname;
    name.text = savedName;
    autoDiscover = config?.getBool('autoDiscover') ?? false;
    // Retire cached thumbnails only. No user file paths are touched.
    if (config != null && config.containsKey('modelPictures')) {
      unawaited(config.remove('modelPictures').catchError((Object _) => false));
    }
    downloadDir = config?.getString('downloadDir') ?? '';
    sound = config?.getBool('sound') ?? false;
    toTray = config?.getBool('toTray') ?? false;
    notices = config?.getBool('notices') ?? false;
    updateCheck = config?.getBool('updateCheck') ?? false;
    if (toTray || notices) _syncDesktop();
    keepHistory = config?.getBool('keepHistory') ?? false;
    legacyMode = config?.getBool('legacyMode') ?? false;
    final hours = config?.getInt('resumeHours') ?? 24;
    partials.hours = resumeHourChoices.contains(hours) ? hours : 24;
    partials.load(config?.getStringList('partials') ?? const <String>[]);
    partials.persist = (rows) => unawaited(persist('partials', rows));
    // The identity key, sealed by Windows (vault.dart) in the real app.
    identities.load(config?.getString('identitySeed'),
        save: (seed) => unawaited(persist('identitySeed', seed)),
        sealed: config?.getString('identitySealed'),
        vault: live && Platform.isWindows ? const DpapiVault() : null,
        saveSealed: (sealed) => unawaited(persist('identitySealed', sealed)),
        dropPlain: () => unawaited(config?.remove('identitySeed').catchError((Object _) => false)),
        dropSealed: () => unawaited(config?.remove('identitySealed').catchError((Object _) => false)));
    trust.load(config?.getStringList('trustedDevices') ?? const <String>[]);
    trust.persist = (rows) => unawaited(persist('trustedDevices', rows));
    // The list's HMAC (trust.dart); an older list is accepted once, on the
    // start that moves the key into the vault.
    if (live) {
      trust.protect(identities.trustKey, acceptLegacy: () => identities.fromPlain,
        keyLost: () => identities.sealedLost, keyTemporary: () => identities.temporary);
    }
    // Loaded early: the QR code carries the identity key.
    if (live) unawaited(identities.identity.then((_) => update(() {})));
    partials.hide = _DesktopActions.hideFolder;
    unawaited(cleanPartials());
    // Leftovers of a crash or a forced close in the usual download folder.
    if (live && downloadDir.isNotEmpty) {
      unawaited(removeOrphanParts(Directory(downloadDir), partials).catchError((Object _) => 0));
    }
    if (live) purgeTimer = Timer.periodic(const Duration(minutes: 30), (_) => unawaited(cleanPartials()));
    // ZIPs of folders from earlier sessions.
    if (live) unawaited(removeFolderPacks());
    showNews = live && !welcome && config?.getString('newsSeen') != appVersion;
    riskPending = live && config?.getString('riskAccepted') != appVersion;
    for (final item in (config?.getStringList('recent') ?? <String>[]).take(50)) {
      final row = TransferEntry.decode(item);
      if (row != null) recent.add(row);
    }
    if (live && Platform.isWindows) {
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) unawaited(_Updates(this).startupUpdates()); });
    }
    if (live) {
      unawaited(refreshNetwork());
      if (!welcome && !riskPending && autoDiscover) unawaited(startDiscovery());
    }
  }
  @override
  void didChangePlatformBrightness() => update(() {});
  @override
  void didChangeLocales(List<Locale>? locales) {
    update(() {});
    if (language == 'auto' && (toTray || notices)) _syncDesktop();
  }
  @override
  void didChangeAccessibilityFeatures() => update(() {});
  @override
  void dispose() {
    _qrRefresh?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    updates.dispose();
    purgeTimer?.cancel();
    sayGoodbye();
    closeConnectionTransport();
    beacon?.cancel();
    sweep?.cancel();
    subscription?.cancel();
    socket?.close();
    searchFocus.dispose();
    searchHistory.dispose();
    name.dispose();
    scroll.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => _Interface(this).application();

  Color get bg => light ? const Color(0xfff7f8fb) : const Color(0xff111215);
  Color get panel => light ? Colors.white : const Color(0xff1b1d22);
  Color get side => light ? Colors.white : const Color(0xff17181d);
  Color get edge => light ? const Color(0xffdedfe6) : const Color(0xff303239);
  Color get accent => light ? const Color(0xffab400e) : const Color(0xffffab7b);
  Color get muted => light ? const Color(0xff626573) : const Color(0xffb3b5bd);
  Color get good => light ? const Color(0xff216c49) : const Color(0xff77dbac);
  Color get tint => light ? const Color(0xffffe8d9) : const Color(0xff382a25);
  Duration get speed => Duration(milliseconds: animate ? 220 : 0);

  final _layout = _WindowLayout();
  int tab = 1;
  ServerSocket? connectionServer;
  Socket? connection;
  bool connecting = false;
  int connectionGeneration = 0;
  String connectionStatus = 'Brak połączenia';
  // Incoming connections are accepted only from local network addresses.
  final replyLimiter = ReplyLimiter();
  bool _fromLocalNetwork(Socket client) {
    try {
      return localNetworkAddress(client.remoteAddress);
    } catch (_) {
      return false;
    }
  }
  Future<void> startConnectionListener() async {
    final generation = connectionGeneration;
    try {
      final server = await ServerSocket.bind(InternetAddress.anyIPv4, 45874, shared: false);
      if (!mounted || socket == null || generation != connectionGeneration) { await server.close(); return; }
      connectionServer = server;
      server.listen((client) {
        if (!mounted || connection != null || connecting) { client.destroy(); return; }
        if (!_fromLocalNetwork(client)) {
          String address;
          try { address = client.remoteAddress.address; } catch (_) { address = '?'; }
          securityLog.add(SecurityLevel.blocked, 'Odrzucono połączenie spoza sieci lokalnej ($address)',
              'Refused a connection from outside the local network ($address)');
          client.destroy();
          networkLog('Połączenie spoza sieci lokalnej zostało odrzucone');
          return;
        }
        // Too many failed handshakes from this address (session_flow.dart).
        if (refusedAfterFailures(client)) { client.destroy(); return; }
        attachConnection(client, initiator: false);
      }, onError: (Object e) {
        if (mounted) setState(() => connectionStatus = 'Błąd nasłuchiwania TCP: $e');
      });
      setState(() => connectionStatus = 'TCP gotowe · port 45874');
    } catch (e) {
      if (mounted && generation == connectionGeneration) {
        setState(() => connectionStatus = portInUse(e) ? 'Port połączeń 45874 jest zajęty przez inny program.' : 'Błąd portu TCP: $e');
      }
    }
  }
  Future<void> Function(Map<String, dynamic>)? sendFrame;
  String transferStatus = 'Gotowy do transferu';
  String transferPhase = 'idle';
  int transferBytes = 0, transferTotal = 0;
  final transferClock = Stopwatch();
  bool get supportsBinaryChunks => !legacyMode;
  bool binaryChunks = false;
  final meter = TransferMeter();
  int _lastProgressMs = 0;
  String get transportLabel => binaryChunks
      ? tr('Tryb binarny', 'Binary mode') : tr('Tryb zgodności', 'Compatibility mode');

  void _reportProgress(int count) {
    final elapsed = transferClock.elapsedMilliseconds;
    if (count < transferTotal && elapsed - _lastProgressMs < 100) return;
    _lastProgressMs = elapsed;
    meter.sample(elapsed, count);
    transferDiag.speed(meter.recent);
    setState(() => transferBytes = count);
  }

  TransferSource? outgoingSource;
  IncomingFile? incomingFile;
  String? lastSavedPath;
  String? incomingName, incomingHash, destination;
  Timer? transferTimer;
  Completer<void>? _preparation;

  void _finishPreparation() {
    _preparation?.complete();
    _preparation = null;
  }

  // The user's selection may change while a file dialog is open. Only send
  // entries captured by an explicit click, never later additions.
  List<PlatformFile> _batch = const [];
  int batchSent = 0;
  bool repeatAllowed = false;
  int incomingIndex = 0, incomingCount = 0;
  QueueConsent? consent;
  List<(String,int)> manifest = const [];
  bool acceptGroup = false;
  // Monotonic across sessions, even when two consecutive names match.
  int offerSerial = 0;
  int get batchCount => _batch.length;
  bool get canContinue => transferPhase == 'done' && repeatAllowed && verified;

  void prepareNext() {
    if (!canContinue) return;
    top();
    update(() {
      clearTransfer();
      tab = 1;
    });
  }

  void cancelTransfer() {
    final client = connection;
    final send = sendFrame;
    if (client == null || !verified || transferPhase == 'idle' || transferPhase == 'done' || _cancelling) return;
    final reason = transferPhase == 'awaiting'
        ? 'Nie otrzymano potwierdzenia zapisu'
        : 'Anulowano transfer i rozłączono';
    // A cancelled download is never kept for resuming.
    discardPartial = true;
    if (!peerResume || send == null) {
      disconnectConnection(reason: reason);
      return;
    }
    // Tell the other side first, so it shows a cancellation instead of a
    // broken connection and deletes its partial file too.
    _cancelling = true;
    _cancelReason = reason;
    // Let the other side close first. Closing while its data is still
    // unread would reset the connection and could swallow the message.
    void close() {
      if (mounted && identical(connection, client)) disconnectConnection(reason: reason);
    }
    unawaited(send({'type': 'cancel'})
        .timeout(const Duration(seconds: 1))
        .then((_) => Future<void>.delayed(const Duration(milliseconds: 1500)), onError: (Object _) {})
        .whenComplete(close));
  }

  // Keeps the partial file of an interrupted download, unless the user
  // cancelled, the sender cannot resume or resuming is off.
  void _releaseIncoming() {
    _keepAlive?.cancel();
    _keepAlive = null;
    final tracked = _activePartial;
    _activePartial = null;
    final file = incomingFile;
    incomingFile = null;
    if (file == null) {
      if (tracked != null) partials.untrack(tracked);
      return;
    }
    final hash = incomingHash, name = incomingName, root = file.stagingRoot, size = transferTotal;
    // 'choosing': a resumed part was just restored; it is kept again.
    if ((transferPhase != 'receiving' && transferPhase != 'choosing') || !peerResume || discardPartial ||
        !partials.enabled || hash == null || name == null || root == null) {
      if (tracked != null) partials.untrack(tracked);
      unawaited(file.discard());
      return;
    }
    unawaited(file.keep().then((path) {
      if (path == null) return;
      partials.keep(PartialRecord(hash: hash, size: size, name: name, path: path,
          root: root.path, saved: DateTime.now().toUtc()));
      unawaited(cleanPartials());
    }, onError: (Object _) {}));
  }

  void clearTransfer({String status = 'Gotowy do transferu', bool continueBatch = false}) {
    if (!continueBatch) {
      _batch = const [];
      batchSent = 0;
    }
    repeatAllowed = false;
    forgetQueue();
    binaryChunks = false;
    _releaseIncoming();
    resumedFrom = 0;
    peerResume = discardPartial = _cancelling = false;
    _lastProgressMs = 0;
    transferDiag.abort();
    meter.reset();
    incomingIndex = incomingCount = 0;
    _finishPreparation();
    transferTimer?.cancel();
    transferClock.stop();
    transferPhase = 'idle';
    transferStatus = status;
    final unfinished = outgoingSource?.file.path;
    if (unfinished != null && (transferPhase == 'sending' || transferPhase == 'awaiting')) {
      FileHashes.forget(unfinished);
    }
    unawaited(outgoingSource?.dispose());
    outgoingSource = null;
    outgoingName = null;
    incomingName = incomingHash = destination = null;
    transferBytes = transferTotal = 0;
  }
  void armTransferTimeout(Socket client) {
    transferTimer?.cancel();
    transferTimer = Timer(const Duration(minutes: 2), () {
      if (mounted && identical(connection, client)) {
        disconnectConnection(reason: transferPhase == 'confirming'
            ? 'Zapisano plik. Upłynął czas wysyłania potwierdzenia.'
            : 'Limit czasu transferu');
      }
    });
  }
  Future<void> offerFile() async {
    if (!verified || connection == null || sendFrame == null || files.isEmpty ||
        picking || transferPhase != 'idle') {
      return;
    }
    for (final item in files) {
      if (item.path == null || !validTransferSize(item.size)) {
        error(tr('Usuń niedostępne pliki lub pliki o nieprawidłowym rozmiarze.',
            'Remove unavailable files or files with invalid sizes.'));
        return;
      }
      if (!validTransferName(item.name)) {
        error('Nazwa pliku jest niedozwolona lub za długa');
        return;
      }
    }
    top();
    _batch = List<PlatformFile>.unmodifiable(files);
    batchSent = 0;
    await _offerNext();
  }

  Future<void> _offerNext() async {
    final client = connection;
    final send = sendFrame;
    if (!verified || client == null || send == null || batchSent >= batchCount) return;
    final file = _batch[batchSent];
    bool active() => mounted && identical(connection, client);
    _preparation = Completer<void>();
    setState(() {
      outgoingName = file.name;
      transferTotal = file.size;
      transferBytes = 0;
      transferPhase = 'preparing';
      transferStatus = 'Przygotowanie pliku…';
    });
    transferDiag.begin(sent: true, size: file.size);
    armTransferTimeout(client);
    final source = TransferSource(file);
    outgoingSource = source;
    final String digest;
    final tick = Stopwatch()..start();
    try {
      digest = await source.prepare((count) {
        if (!active() || (count != file.size && tick.elapsedMilliseconds < 200)) return;
        tick.reset();
        setState(() => transferBytes = count);
        armTransferTimeout(client);
      });
    } on FileSystemException {
      if (active()) setState(() => clearTransfer(status: 'Nie udało się odczytać pliku. Wybierz go ponownie.'));
      return;
    } on FormatException {
      if (active()) setState(() => clearTransfer(status: 'Rozmiar pliku uległ zmianie. Wybierz go ponownie.'));
      return;
    } catch (_) {
      if (active()) setState(() => clearTransfer(status: 'Błąd przygotowania pliku'));
      return;
    }
    if (!active()) return;
    transferDiag.prepared();
    setState(() {
      outgoingName = file.name;
      transferTotal = file.size;
      transferBytes = 0;
      transferPhase = 'offered';
      transferStatus = 'Oczekiwanie na odbiorcę';
    });
    armTransferTimeout(client);
    try {
      final rows = offerManifest(_batch, batchSent);
      final queued = send({
        'type': 'offer', 'name': file.name, 'size': file.size,
        'hash': digest, 'repeat': true,
        'index': batchSent + 1, 'count': batchCount,
        if (supportsBinaryChunks) 'binary64': true,
        // This version can continue from an offset and understands 'cancel'.
        if (resumeProtocol) 'resume': true,
        if (rows != null) 'manifest': rows,
      });
      _finishPreparation();
      await queued;
    } catch (_) {
      if (active()) disconnectConnection(reason: 'Nie udało się wysłać oferty pliku');
    }
  }

  Future<void> answerOffer(bool accept, {int? serial}) async {
    if (serial != null && serial != offerSerial) return;
    final client = connection;
    final send = sendFrame;
    if (client == null || send == null || transferPhase != 'incoming') return;
    setState(() => transferPhase = 'choosing');
    try {
      String? folder;
      if (accept) {
        final grant = consent;
        final saved = grant?.folder ?? downloadDir;
        if (saved.isNotEmpty && await Directory(saved).exists()) {
          folder = saved;
        } else if (grant == null) {
          if (!mounted || !identical(connection, client)) return;
          folder = await FilePicker.platform.getDirectoryPath();
        }
      }
      if (!mounted || !identical(connection, client)) return;
      if (folder == null) {
        setState(() => clearTransfer(status: 'Transfer odrzucony'));
        await send({'type':'reject'});
      } else {
        final chosenFolder = folder;
        final prepared = await _prepareIncoming(client, send, chosenFolder);
        if (prepared == null) return;
        final (file, from) = prepared;
        // From here a drop releases the file through clearTransfer.
        incomingFile = file;
        await _trackIncoming(file);
        if (!mounted || !identical(connection, client) || transferPhase != 'choosing') return;
        setState(() {
          if (acceptGroup && canApproveTogether(manifest)) {
            consent = QueueConsent(manifest, chosenFolder);
          }
          manifest = const [];
          acceptGroup = false;
          destination = chosenFolder;
          incomingFile = file;
          resumedFrom = from;
          transferBytes = from;
          meter.start(from);
          transferPhase = 'receiving';
          transferStatus = 'Odbieranie…';
          transferClock.reset();
          transferClock.start();
        });
        armTransferTimeout(client);
        transferDiag.accepted(binary: binaryChunks, resumedFrom: from);
        await send({'type':'accept', if (binaryChunks) 'binary64':true,
          if (partials.enabled && resumeProtocol) 'resume': true, if (from > 0) 'from': from});
      }
    } catch (_) {
      if (mounted && identical(connection, client)) {
        disconnectConnection(reason: transferPhase == 'choosing'
            ? 'Błąd wyboru folderu' : 'Nie udało się wysłać decyzji o odbiorze');
      }
    }
  }

  // Checks free space and continues a kept partial file of the same offer.
  // Returns null after rejecting or when the session ended meanwhile.
  Future<(IncomingFile, int)?> _prepareIncoming(Socket client,
      Future<void> Function(Map<String,dynamic>) send, String folder) async {
    bool active() => mounted && identical(connection, client) && transferPhase == 'choosing';
    final size = transferTotal;
    final kept = peerResume && size > IncomingFile.memoryThreshold
        ? partials.find(incomingHash!, size, incomingName!, folder) : null;
    var keptBytes = 0;
    if (kept != null) {
      try {
        keptBytes = await kept.file.length();
      } on FileSystemException {
        await partials.forget(kept);
      }
    }
    // Only a part that will really be continued saves space.
    final resumable = kept != null && keptBytes >= resumeMinimumBytes && keptBytes <= size;
    final free = await freeSpaceProbe(folder);
    if (!active()) return null;
    final need = requiredSpace(size, resumable ? keptBytes : 0);
    if (free != null && free < need) {
      final reason = tr('Za mało miejsca na dysku: potrzeba ${sizeLabel(need)}, wolne ${sizeLabel(free)}.',
          'Not enough disk space: ${sizeLabel(need)} needed, ${sizeLabel(free)} free.');
      setState(() => clearTransfer(status: reason));
      error(reason);
      await send({'type': 'reject', 'reason': 'space'});
      return null;
    }
    if (resumable) {
      final file = IncomingFile(size, binary: binaryChunks, resume: kept.file);
      // Re-reading a large part can take a while: keep both timeouts alive.
      _holdOpen(client, send, active);
      var shown = 0;
      try {
        final from = await file.restore(progress: (done, total) {
          final percent = done * 100 ~/ max(1, total);
          if (percent == shown || !active()) return;
          shown = percent;
          setState(() => transferStatus = tr('Sprawdzanie odebranej części… $percent%',
              'Checking the received part… $percent%'));
        });
        _keepAlive?.cancel();
        if (!active()) {
          unawaited(file.keep());
          return null;
        }
        partials.take(kept);
        networkLog('Wznawianie od ${sizeLabel(from)}');
        return (file, from);
      } catch (_) {
        _keepAlive?.cancel();
        await file.discard();
        await partials.forget(kept);
        if (!active()) return null;
      }
    }
    return (IncomingFile(size, binary: binaryChunks, staging: Directory(folder)), 0);
  }

  // Remembers the download before its first byte, so a crash or a forced
  // close still leaves a part to continue. Only when the sender can resume.
  Future<void> _trackIncoming(IncomingFile file) async {
    final hash = incomingHash, name = incomingName, root = file.stagingRoot;
    if (!peerResume || !partials.enabled || transferTotal < resumeMinimumBytes ||
        hash == null || name == null || root == null) {
      return;
    }
    try {
      final path = await file.stagedPath();
      // The session may have ended meanwhile; clearTransfer handled the file.
      if (path == null || !identical(incomingFile, file)) return;
      final row = PartialRecord(hash: hash, size: transferTotal, name: name, path: path,
          root: root.path, saved: DateTime.now().toUtc());
      partials.track(row);
      _activePartial = row;
    } catch (_) {
      // Not remembered: an interruption then starts over, as before.
    }
  }

  // The download was saved: nothing is left to continue.
  void _untrackIncoming() {
    final tracked = _activePartial;
    _activePartial = null;
    if (tracked != null) partials.untrack(tracked);
  }

  // Keeps both transfer timeouts alive while this side works on something
  // long: checking a kept part, verifying, or the Android save dialog. Only
  // a peer that announced 'resume' understands 'wait'. Stops after 30 min.
  void _holdOpen(Socket client, Future<void> Function(Map<String,dynamic>) send, bool Function() still) {
    _keepAlive?.cancel();
    var ticks = 0;
    _keepAlive = Timer.periodic(const Duration(seconds: 20), (timer) {
      if (!still() || ++ticks > 90) {
        timer.cancel();
        return;
      }
      armTransferTimeout(client);
      if (peerResume) unawaited(send({'type': 'wait'}).catchError((Object _) {}));
    });
  }

  Future<void> _streamFile(Socket client, Future<void> Function(Map<String,dynamic>) send,
      TransferSource source, int from) async {
    bool active() => mounted && identical(connection, client);
    var offset = from;
    await for (final data in source.chunks(binary: binaryChunks, start: from)) {
      if (!active() || _cancelling) return;
      final end = offset + data.length;
      await send({'type':'chunk','offset':offset,'data':binaryChunks ? data : base64Encode(data)});
      transferDiag.chunk();
      offset = end;
      if (!active()) return;
      _reportProgress(end);
      armTransferTimeout(client);
    }
    if (!active()) return;
    transferDiag.transferred(transferClock.elapsedMilliseconds);
    transferClock.stop();
    setState(() { transferPhase = 'awaiting'; transferStatus = 'Oczekiwanie na potwierdzenie zapisu'; });
    await send({'type':'end'});
  }

  Future<void> handleTransfer(Map<String,dynamic> message, Socket client, Future<void> Function(Map<String,dynamic>) send) async {
    bool active() => mounted && identical(connection, client);
    if (!active() || !verified) throw const FormatException('Unverified session');
    final type = message['type'];
    if ((type == 'cancel' || type == 'wait') && !resumeProtocol) {
      throw const FormatException('Unexpected transfer message');
    }
    if (type == 'cancel') {
      // The other side cancelled: never keep its partial file.
      final receiving = incomingFile != null || const ['incoming', 'choosing', 'saving'].contains(transferPhase);
      discardPartial = true;
      disconnectConnection(reason: receiving ? 'Nadawca anulował transfer' : 'Odbiorca anulował transfer');
      return;
    }
    if (type == 'text') {
      final text = receivedSharedText(message['text']);
      if (text == null) throw const FormatException('Invalid text');
      String address;
      try { address = client.remoteAddress.address; } catch (_) { address = '?'; }
      final count = text.characters.length;
      securityLog.add(SecurityLevel.info, 'Odebrano tekst od ${sessionPeerName(address)} ($count znaków)',
          'Received a text from ${sessionPeerName(address)} ($count characters)');
      setState(() {
        incomingText = text;
        composingText = false;
      });
      _notify('text');
      return;
    }
    if (type == 'wait') {
      // The recipient is checking a kept part, verifying or saving.
      if (transferPhase == 'offered' || transferPhase == 'awaiting') armTransferTimeout(client);
      return;
    }
    if (type == 'offer' && hasOfferCollision(transferPhase)) {
      // A slow file read must not let 'busy' reach the other side first.
      // Wait only until our offer enters FrameQueue, never for a peer reply.
      // clearTransfer also releases the wait on failure or disconnection.
      final preparing = _preparation;
      if (preparing != null) await preparing.future;
      if (!active()) return;
      await send({'type': 'reject', 'reason': 'busy'});
    } else if (type == 'offer' && (transferPhase == 'idle' || canContinue)) {
      final filename = message['name'], size = message['size'], hash = message['hash'];
      if (filename is! String || !validTransferName(filename) ||
          size is! int || !validTransferSize(size) ||
          hash is! String || base64Decode(hash).length != 32) {
        throw const FormatException('Invalid offer');
      }
      top();
      final next = canContinue ? consent?.advance(message, filename, size) : null;
      setState(() {
        clearTransfer();
        consent = next;
        binaryChunks = supportsBinaryChunks && message['binary64'] == true;
        peerResume = resumeProtocol && message['resume'] == true;
        final index = message['index'], count = message['count'];
        repeatAllowed = message['repeat'] == true;
        if (repeatAllowed && index is int && count is int && index > 0 && index <= count) {
          incomingIndex = index;
          incomingCount = count;
          if (index == 1) manifest = parseManifest(message['manifest'], count, filename, size);
        }
        if (!quick) tab = 0;
        offerSerial++;
        final risky = reviewExtension(filename);
        if (risky != null) {
          securityLog.add(SecurityLevel.warning, 'Plik .$risky może uruchomić kod: wymaga osobnego potwierdzenia',
              'A .$risky file may run code: it needs a separate confirmation');
        }
        incomingName = filename;
        incomingHash = hash;
        transferTotal = size;
        transferBytes = 0;
        transferPhase = 'incoming';
        transferStatus = 'Przychodzący plik: $filename';
      });
      transferDiag.begin(sent: false, size: size);
      armTransferTimeout(client);
      if (next != null) {
        await answerOffer(true, serial: offerSerial);
      } else {
        _notify('offer');
      }
    } else if (type == 'reject' && transferPhase == 'offered') {
      final reason = switch (message['reason']) {
        'busy' => 'Oba urządzenia wysyłają. Ponów próbę z jednego urządzenia.',
        'space' => 'Odbiorca ma za mało wolnego miejsca na ten plik',
        _ => 'Odbiorca odrzucił plik',
      };
      setState(() => clearTransfer(status: reason));
      if (message['reason'] == 'space') error(reason);
      _notify('stopped');
    } else if (type == 'accept' && transferPhase == 'offered') {
      binaryChunks = supportsBinaryChunks && message['binary64'] == true;
      peerResume = resumeProtocol && message['resume'] == true;
      final from = resumeProtocol ? message['from'] ?? 0 : 0;
      if (from is! int || from < 0 || from > transferTotal) throw const FormatException('Invalid offer');
      transferDiag.accepted(binary: binaryChunks, resumedFrom: from);
      final source = outgoingSource!;
      setState(() {
        resumedFrom = transferBytes = from;
        meter.start(from);
        transferPhase = 'sending';
        transferStatus = 'Wysyłanie…';
        transferClock.reset();
        transferClock.start();
      });
      if (from > 0) networkLog('Wznawianie od ${sizeLabel(from)}');
      armTransferTimeout(client);
      // Sent on its own, so the reader still sees 'cancel' from the recipient.
      final failed = _sessionError;
      unawaited(_streamFile(client, send, source, from).catchError((Object error) {
        if (active()) failed?.call(error);
      }));
    } else if (type == 'chunk' && transferPhase == 'receiving') {
      final data = message['data'];
      final List<int> bytes;
      if (binaryChunks && data is Uint8List) {
        bytes = data;
      } else if (!binaryChunks && data is String) {
        bytes = base64Decode(data);
      } else {
        throw const FormatException('Invalid chunk');
      }
      final buffer = incomingFile!;
      await buffer.appendChunk(message['offset'], bytes);
      transferDiag.chunk();
      if (!active()) return;
      _reportProgress(buffer.length);
      armTransferTimeout(client);
    } else if (type == 'end' && transferPhase == 'receiving') {
      final buffer = incomingFile!;
      final receivedName = incomingName!;
      transferDiag.transferred(transferClock.elapsedMilliseconds);
      setState(() {
        transferClock.stop();
        transferPhase = 'saving';
        transferStatus = 'Weryfikacja SHA-256 i zapis…';
      });
      armTransferTimeout(client);
      _holdOpen(client, send, () => active() && transferPhase == 'saving');
      await buffer.save(
        destination: Directory(destination!),
        name: receivedName,
        expectedHash: incomingHash!,
        active: active,
        onSaved: (file) async {
          // Before anyone can open it: treat the file like a download.
          final marked = await markFromNetwork(file);
          if (!mounted) return;
          setState(() => lastSavedPath = file.path);
          recordTransfer(receivedName, buffer.length, true);
          if (!active()) return;
          setState(() {
            incomingFile = null;
            _untrackIncoming();
            transferClock.stop();
            transferPhase = 'confirming';
            securityLog.add(SecurityLevel.ok,
                'Plik odebrany: SHA-256 zgodna, zapisano${marked ? ' z oznaczeniem „pobrano z sieci”' : ''}',
                'File received: SHA-256 matched, saved${marked ? ' with the Mark of the Web' : ''}');
            transferStatus = 'Plik zapisany. Wysyłanie potwierdzenia…';
          });
          if (incomingCount <= incomingIndex) _notify('saved');
          await send({'type':'complete', if (repeatAllowed) 'repeat': true});
          if (!active()) return;
          transferDiag.finish();
          setState(() {
            finishQueueItem(client);
            transferStatus = 'SHA-256 OK · zapisano plik i wysłano potwierdzenie';
          });
        },
      );
    } else if (type == 'complete' && transferPhase == 'awaiting') {
      final confirmed = _batch[batchSent];
      transferDiag.finish();
      recordTransfer(confirmed.name, transferTotal, false);
      setState(() {
        transferTimer?.cancel();
        transferClock.stop();
        unawaited(outgoingSource?.dispose());
        outgoingSource = null;
        files.removeWhere((item) => identical(item, confirmed));
        batchSent++;
        repeatAllowed = message['repeat'] == true;
        transferPhase = 'done';
        transferStatus = 'Odbiorca potwierdził zapis i SHA-256';
      });
      if (batchSent < batchCount && repeatAllowed) {
        clearTransfer(continueBatch: true);
        await _offerNext();
      } else {
        _notify(batchSent < batchCount ? 'stopped' : 'sent');
      }
    } else {
      throw const FormatException('Unexpected transfer message');
    }
  }
  String? verificationCode;
  SessionApproval approval = SessionApproval();
  bool get localApproved => approval.local;
  bool get remoteApproved => approval.remote;
  Future<void> Function()? approveSession;
  // Turns an error of the active session into a clear status.
  void Function(Object error)? _sessionError;
  Timer? handshakeTimer;
  final handshakeClock = Stopwatch();
  int secondsLeft = 90;
  bool get approvalSending => approval.sending;
  bool get verified => approval.verified;
  // Text sharing (text_share.dart, sendText in session_flow.dart).
  String? incomingText;
  bool composingText = false;
  // Pairing by QR (secure_session.dart, session_flow.dart): tokens of the QR
  // codes this device shows, and the code this device scanned.
  final pairingTokens = PairingTokens();
  PairingCode? pendingPairing;
  DateTime? _pairingAt;
  // Redraws the QR code when its token expires (pairingCodeFor).
  Timer? _qrRefresh;
  // Trusted devices (trust.dart).
  final connectionGuard = AttemptGuard();
  final identities = IdentityStore();
  final trust = TrustStore();
  PeerIdentity? peerIdentity;
  bool peerTrusted = false, identityWarning = false;
  // "Remember this device" in the code dialog.
  late bool trustOnApprove = live;
  String sessionPeerName(String address) {
    for (final peer in peers.values) {
      if (peer.$2 == address) return peer.$1;
    }
    return address;
  }
  void finishApproval() {
    if (!verified) return;
    _rememberPeer();
    handshakeTimer?.cancel();
    handshakeClock.stop();
    top();
    connectionStatus = 'Obie strony potwierdziły kod';
  }
  void resetHandshake() {
    clearTransfer();
    sendFrame = null;
    handshakeTimer?.cancel();
    handshakeTimer = null;
    handshakeClock.stop();
    handshakeClock.reset();
    secondsLeft = 90;
    approval.finish(false);
    approval = SessionApproval();
    verificationCode = null;
    approveSession = null;
    peerIdentity = null;
    peerTrusted = false;
    composingText = false;
    identityWarning = false;
    trustOnApprove = live;
  }
  void attachConnection(Socket client, {required bool initiator}) {
    connection = client;
    resetHandshake();
    top();
    setState(() {
      connectionStatus = 'Uzgadnianie kluczy…';
      if (!initiator && !quick) tab = 0;
    });
    unawaited(runHandshake(client, initiator));
  }
  // The handshake and the encrypted session (shared/session_flow.dart).
  Future<void> runHandshake(Socket client, bool initiator) => runSessionHandshake(client, initiator);
  // The code to compare is on screen.
  int codeNotices = 0; // counted for the stability tests
  void sessionReachedCode(bool initiator) {
    codeNotices++;
    _notify('verify');
  }
  Future<void> connectPeer() async {
    final peer = peers[selectedPeer];
    if (peer == null || connecting || connection != null || socket == null) return;
    final generation = connectionGeneration;
    top();
    setState(() { connecting = true; connectionStatus = 'Łączenie…'; });
    try {
      final client = await Socket.connect(peer.$2, 45874, timeout: const Duration(seconds: 5));
      if (!mounted || generation != connectionGeneration || socket == null) { client.destroy(); return; }
      attachConnection(client, initiator: true);
    } catch (e) {
      if (mounted && generation == connectionGeneration) {
        setState(() => connectionStatus = 'Nie udało się połączyć TCP: $e');
        error(connectionStatus);
      }
    } finally {
      if (mounted && generation == connectionGeneration) setState(() => connecting = false);
    }
  }
  void disconnectConnection({String reason = 'Rozłączono'}) {
    if (transferPhase != 'idle' && transferPhase != 'done') _notify('stopped');
    resetHandshake();
    connection?.destroy();
    connection = null;
    if (mounted) {
      setState(() => connectionStatus = reason);
      error(reason);
    }
  }
  void closeConnectionTransport() {
    resetHandshake();
    connectionGeneration++;
    connecting = false;
    connection?.destroy();
    connection = null;
    connectionServer?.close();
    connectionServer = null;
    connectionStatus = 'Brak połączenia';
  }
  RawDatagramSocket? socket;
  Timer? beacon, sweep;
  StreamSubscription<RawSocketEvent>? subscription;
  final peers = <String, (String, String, DateTime)>{};
  final phones = <String, PhoneProfile>{};
  String? shownQr;

  void rememberPeer(String id, String label, String address, Map packet) {
    final phone = PhoneProfile.parse(packet);
    if (phone == null) { phones.remove(id); } else { phones[id] = phone; }
    peers[id] = (label,address,DateTime.now());
  }

  // Beacons go out every 3 s. A device that stayed silent for longer than
  // two of them is gone; one that says goodbye disappears at once.
  static const peerTimeout = Duration(seconds: 8);
  // The device of the active session stays listed with its name, even if
  // its announcements pause (phone asleep, lost broadcasts).
  String? get linkedAddress {
    try {
      return connection?.remoteAddress.address;
    } catch (_) {
      return null;
    }
  }

  bool expirePeers(DateTime now) {
    final before = peers.length;
    final linked = linkedAddress;
    peers.removeWhere((_, p) => p.$2 != linked && now.difference(p.$3) > peerTimeout);
    phones.removeWhere((id, _) => !peers.containsKey(id));
    if (!peers.containsKey(selectedPeer)) selectedPeer = null;
    return peers.length != before;
  }

  void forgetPeer(String id) {
    peers.remove(id);
    phones.remove(id);
    if (selectedPeer == id) selectedPeer = null;
  }
  final identity = List.generate(4, (_) => Random.secure().nextInt(1 << 30).toRadixString(16)).join('-');
  String? selectedPeer;
  String discoveryStatus = 'Wyłączone';
  bool starting = false;
  final networkLogs = <String>[];
  int sentPackets = 0, receivedPackets = 0;
  Set<String> broadcastTargets = {'255.255.255.255'};
  bool refreshingTargets = false;
  void networkLog(String message) {
    message = translated(message);
    networkLogs.insert(0, '${DateTime.now().toLocal().toString().substring(11,19)}  $message');
    if (networkLogs.length > 40) networkLogs.removeLast();
  }
  Future<void> refreshTargets() async {
    if (refreshingTargets) return;
    refreshingTargets = true;
    try {
      final targets = <String>{'255.255.255.255'};
      if (Platform.isWindows) {
        final result = await Process.run('powershell.exe', ['-NoProfile','-NonInteractive','-Command', 'Get-NetIPAddress -AddressFamily IPv4 | Where-Object { \$_.AddressState -eq "Preferred" } | Select-Object IPAddress,PrefixLength | ConvertTo-Json -Compress']);
        if (result.exitCode == 0) {
          final decoded = jsonDecode(result.stdout.toString());
          final rows = decoded is List ? decoded : [decoded];
          for (final row in rows) {
            if (row is! Map) continue;
            final ip = InternetAddress.tryParse(row['IPAddress'].toString());
            final prefix = row['PrefixLength'];
            if (ip == null || ip.type != InternetAddressType.IPv4 || ip.isLoopback || prefix is! int || prefix < 1 || prefix > 30) continue;
            final bytes = ip.rawAddress;
            final value = bytes.fold<int>(0, (a,b) => (a << 8) | b);
            final broadcast = value | ((1 << (32-prefix))-1);
            targets.add(List.generate(4,(i)=>(broadcast >> (24-i*8)) & 255).join('.'));
          }
        }
      }
      if (mounted && socket != null) setState(() { broadcastTargets = targets; networkLog('Broadcast: ${targets.join(", ")}'); });
    } catch (_) {
      if (mounted && socket != null) setState(() => networkLog('Nie udało się odczytać masek podsieci; używam ogólnego broadcastu.'));
    } finally { refreshingTargets = false; }
  }
  List<int> discoveryPacket(String kind) {
    final label = savedName.trim();
    return utf8.encode(jsonEncode({'protocol':'most-discovery-1','id':identity,'kind':kind,'device':'windows','name':validDeviceLabel(label) ? label : 'MOST'}));
  }
  void sendDiscovery(RawDatagramSocket s, InternetAddress address, int port, String kind) {
    try {
      final bytes = s.send(discoveryPacket(kind), address, port);
      if (bytes > 0) { sentPackets++; networkLog('TX $kind → ${address.address}:$port'); }
      else { networkLog('TX $kind → ${address.address}: 0 B'); }
    } catch (e) { networkLog('Błąd TX → ${address.address}: $e'); }
  }
  Future<void> refreshDiscovery() async {
    await refreshNetwork();
    await refreshTargets();
    if (mounted) announce();
  }
  Future<void> startDiscovery() async {
    if (starting || socket != null) return;
    setState(() { starting = true; networkLog('Start UDP 0.0.0.0:45873'); });
    var stage = 'bind';
    try {
      final s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 45873, reuseAddress: false);
      if (!mounted) { s.close(); return; }
      socket = s;
      stage = 'broadcast';
      s.broadcastEnabled = true;
      stage = 'listen';
      subscription = s.listen((event) {
        if (event != RawSocketEvent.read || !mounted) return;
        Datagram? d;
        while ((d = s.receive()) != null) {
          final packet = d!;
          if (packet.data.length > 1024 || !localNetworkAddress(packet.address)) continue;
          try {
            final v = jsonDecode(utf8.decode(packet.data));
            if (v is! Map || v['protocol'] != 'most-discovery-1' || v['id'] is! String || v['name'] is! String) continue;
            final id = v['id'] as String;
            final label = v['name'] as String;
            if (id == identity || id.isEmpty || id.length > 100 || !validDeviceLabel(label)) continue;
            if (!peers.containsKey(id) && peers.length >= 100) continue;
            final kind = v['kind'];
            if (kind == 'bye') {
              // The other device turned discovery off or closed MOST.
              if (peers.containsKey(id) && peers[id]!.$2 != linkedAddress) setState(() => forgetPeer(id));
              continue;
            }
            if (kind != null && kind != 'hello' && kind != 'reply') continue;
            setState(() {
              rememberPeer(id,label,packet.address.address,v);
              receivedPackets++;
              networkLog('RX ${kind ?? "legacy"} ← ${packet.address.address}');
              if (kind == 'hello' && packet.port == 45873 &&
                  replyLimiter.allow(packet.address.address, DateTime.now())) {
                sendDiscovery(s, packet.address, packet.port, 'reply');
              }
            });
          } catch (_) { /* Ignore malformed packets. */ }
        }
      }, onError: (Object e) { if (mounted) { stopDiscovery(); setState(() { discoveryStatus = 'Błąd UDP'; networkLog('UDP stream: $e'); }); } });
      setState(() { discoveryStatus = 'Wyszukiwanie aktywne'; networkLog('UDP uruchomione na porcie ${s.port}'); });
      stage = 'announce';
      announce();
      unawaited(refreshDiscovery());
      unawaited(startConnectionListener());
      beacon = Timer.periodic(const Duration(seconds: 3), (_) => announce());
      // Silent devices leave the list within a second of their timeout.
      sweep = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted && socket != null && expirePeers(DateTime.now())) setState(() {});
      });
    } catch (e) {
      if (mounted) {
        stopDiscovery();
        setState(() {
          discoveryStatus = portInUse(e) ? 'Port wykrywania 45873 jest zajęty przez inny program.' : 'Nie udało się uruchomić UDP ($stage)';
          networkLog('UDP $stage: $e');
        });
      }
    } finally { if (mounted) setState(() => starting = false); }
  }
  void announce() {
    final s = socket;
    if (s == null || !mounted) return;
    setState(() {
      for (final target in broadcastTargets) {
        sendDiscovery(s, InternetAddress(target), 45873, 'hello');
      }
      expirePeers(DateTime.now());
    });
    unawaited(watchNetwork());
  }

  // Notices a new Wi-Fi network, a new address or a lost connection.
  // Devices from the old network disappear at once, the broadcast targets
  // are read again, and a session whose local address is gone ends with a
  // clear message instead of hanging until the timeout.
  Set<String>? _knownAddresses;
  bool _watchingNetwork = false;
  Future<void> watchNetwork() async {
    if (_watchingNetwork || socket == null) return;
    _watchingNetwork = true;
    try {
      final current = localAddresses(await NetworkInterface.list(type: InternetAddressType.IPv4));
      final before = _knownAddresses;
      _knownAddresses = current;
      if (before == null || sameAddresses(before, current) || !mounted || socket == null) return;
      // A new address alone (VPN, WSL, a second adapter) keeps the list.
      // A lost one drops the devices seen so far, except the one this
      // session is connected to: the rest answer the next announcement.
      final lost = before.difference(current);
      final linked = linkedAddress;
      setState(() {
        networkLog(tr('Zmiana sieci: ${current.isEmpty ? "brak adresu" : current.join(", ")}',
            'Network changed: ${current.isEmpty ? "no address" : current.join(", ")}'));
        if (lost.isNotEmpty) {
          for (final id in peers.keys.where((id) => peers[id]!.$2 != linked).toList()) {
            forgetPeer(id);
          }
        }
      });
      final link = connection;
      if (link != null && !connectionStillLocal(link, current)) {
        disconnectConnection(reason: 'Zmieniono sieć. Połączenie zostało zakończone.');
      }
      await refreshNetwork();
      await refreshTargets();
      if (mounted) announce();
    } catch (_) {
      // Checked again with the next announcement.
    } finally {
      _watchingNetwork = false;
    }
  }
  // Tells nearby devices to remove this one now, not after the timeout.
  // Sent twice because broadcasts can be lost. Older versions ignore it.
  void sayGoodbye() {
    final s = socket;
    if (s == null) return;
    for (var i = 0; i < 2; i++) {
      for (final target in broadcastTargets) {
        try {
          s.send(discoveryPacket('bye'), InternetAddress(target), 45873);
        } catch (_) {
          // Best effort: the others still drop this device after the timeout.
        }
      }
    }
  }

  void stopDiscovery() {
    sayGoodbye();
    _knownAddresses = null;
    closeConnectionTransport();
    sweep?.cancel();
    beacon?.cancel();
    subscription?.cancel();
    socket?.close();
    socket = null;
    setState(() { peers.clear(); phones.clear(); shownQr = null; selectedPeer = null; discoveryStatus = 'Wyłączone'; });
  }
  bool picking = false, dragging = false, packing = false;
  final files = <PlatformFile>[];
  final name = TextEditingController(text: Platform.localHostname);
  List<String> addresses = [];
  Future<void> refreshNetwork() async {
    try {
      final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
      if (mounted) setState(() => addresses = interfaces.expand((i) => i.addresses).map((a) => a.address).toSet().toList());
    } catch (_) { if (mounted) setState(() => addresses = []); }
  }
  void addFiles(List<PlatformFile> incoming) {
    if (!mounted) return;
    // Large files start hashing now, while a device is chosen and verified.
    for (final file in incoming) {
      FileHashes.warm(file.path, file.size);
    }
    setState(() {
      for (final f in incoming) {
        if (!files.any((old) => old.path == f.path && old.name == f.name)) files.add(f);
      }
    });
  }
  Future<void> pick() async {
    if (picking || decisionPending || transferPhase != 'idle') return;
    setState(() => picking = true);
    try {
      final result = await FilePicker.platform.pickFiles(allowMultiple: true, withData: false);
      if (result != null) addFiles(result.files);
    } catch (_) { if (mounted) error('Nie udało się wybrać plików.'); }
    finally { if (mounted) setState(() => picking = false); }
  }
  Future<void> drop(DropDoneDetails details) async {
    if (!mounted || decisionPending || transferPhase != 'idle' || packing) return;
    setState(() => dragging = false);
    final incoming = <PlatformFile>[];
    bool skipped = false;
    for (final f in details.files) {
      try {
        final type = await FileSystemEntity.type(f.path);
        if (type == FileSystemEntityType.directory) {
          // A dropped folder travels as one ZIP, like on Android.
          final zip = await _Folders(this).addFolder(f.path);
          if (zip == null) { skipped = true; } else { incoming.add(zip); }
          continue;
        }
        if (type != FileSystemEntityType.file) { skipped = true; continue; }
        incoming.add(PlatformFile(name: f.name, path: f.path, size: await f.length()));
      } catch (_) { skipped = true; }
    }
    addFiles(incoming);
    if (skipped && mounted) error('Pominięto niedostępne pliki.');
  }
}
