import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' show AppExitResponse, ImageFilter;
import 'dart:ui' as ui show Codec, Image, ImageDescriptor, ImmutableBuffer;

import 'package:cryptography/cryptography.dart';
import 'package:webcrypto/webcrypto.dart' as native;
import 'package:desktop_drop/desktop_drop.dart';
import 'package:ffi/ffi.dart' show StringUtf16Pointer, StringUtf8Pointer, Utf16, Utf8, Utf8Pointer, using;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData, HardwareKeyboard, KeyDownEvent, KeyEvent, LogicalKeyboardKey,
    MethodChannel, MissingPluginException, PlatformException, SystemSound, SystemSoundType;
import 'package:window_manager/window_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qr_flutter/qr_flutter.dart';
import 'device_profile.dart';

part 'look.dart';
part 'tiles.dart';
part 'screens.dart';
part 'history_view.dart';
part 'pairing.dart';
part 'queue_consent.dart';
part 'auto_receive.dart';
part 'streaming.dart';
part 'wire_frames.dart';
part 'metrics.dart';
part 'receipt_safety.dart';
part 'desktop.dart';
part 'preferences.dart';
part 'interface.dart';
part 'updater.dart';
part 'diagnostics.dart';
part 'news.dart';
part 'reliability.dart';
part 'discovery.dart';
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
part 'brand.dart';
part 'send_again.dart';
part 'several.dart';
part 'transfer_flow.dart';
part 'vault.dart';
part 'folders.dart';
part 'linux.dart';
part 'thumbnail.dart';
part 'clipboard.dart';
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
        ? 'Flit jest już uruchomiony. Sprawdź otwarte okno lub ikonę w zasobniku.'
        : 'Flit is already running. Check the existing window or system tray.';
  }
  return polish
      ? 'Nie udało się uruchomić Flit. Sprawdź dostęp do folderu danych aplikacji i spróbuj ponownie.'
      : 'Flit could not start. Check access to the application data folder and try again.';
}

void _showStartupError(String message) {
  final show = ffi.DynamicLibrary.open('user32.dll')
      .lookupFunction<_MessageBoxW, _ShowMessage>('MessageBoxW');
  const okWithErrorIcon = 0x00000010; // MB_OK | MB_ICONERROR
  using<void>((arena) {
    show(
      ffi.nullptr,
      message.toNativeUtf16(allocator: arena),
      'Flit'.toNativeUtf16(allocator: arena),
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
      // The update script holds the lock and starts the new version itself.
      // A message box here would keep the old file in use.
      if (code == 33 && await UpdateController.scriptRunning(UpdateController.folder)) exit(0);
      try {
        _showStartupError(startupErrorText(code, Platform.localeName));
      } catch (_) {
        // A missing Windows API must never start a second application.
        debugPrint('Flit startup failed.');
      }
      exit(1);
    }
    if (await UpdateController.recoverInterrupted()) exit(0);
  }
  if (Platform.isLinux) {
    final problem = await linuxLock();
    if (problem != null) {
      runApp(LinuxStartupError(problem));
      return;
    }
  }
  freeSpaceProbe = DesktopActions.freeSpace;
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
// The Linux app has numbers of its own (linux.dart).
const appVersion = '0.1.37-dev';
// Build number of this version. CI builds and publishes with it.
const appBuild = 52;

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
  SharedPreferences? get prefs => widget.preferences;
  bool get live => widget.live;
  bool get customFrame => widget.customFrame;
  bool welcome = false, autoDiscover = false, motion = false;
  bool keepHistory = false, sound = false;
  String language = 'pl', appearance = 'dark', downloadDir = '';
  String savedName = Platform.localHostname;
  String? outgoingName, hoverPeer;
  final recent = <TransferEntry>[];
  // Where files sent since the start are, for "Send again" (send_again.dart).
  final sentFiles = <TransferEntry, PlatformFile>{};
  // Where the user is and how they got there (screens.dart).
  String page = '';
  final trail = <String>[];
  bool toTray = false, notices = false, updateCheck = false;
  final updates = UpdateController();
  final transferDiag = TransferDiagnostics();
  int _shellRevision = 0;
  bool showNews = false, newsNever = false, newsLogOpen = false;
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
  bool get decisionPending => !delivering && connection != null &&
      (!verified || transferPhase == 'incoming' || transferPhase == 'choosing');

  // The same app on Linux (linux.dart). Tests can ask for its screens.
  bool get linuxApp => live ? Platform.isLinux : linuxScreens;
  String get ownVersion => linuxApp ? linuxVersion : appVersion;
  int get ownBuild => linuxApp ? linuxBuild : appBuild;
  bool get _hasShell => live && (Platform.isWindows || Platform.isLinux);

  void _syncDesktop() {
    if (_hasShell) unawaited(DesktopActions(this).configureShell());
  }

  void _notify(String kind) {
    if (_hasShell && notices) unawaited(DesktopActions(this).notifyShell(kind));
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
  bool get english => !polish;
  String translate(String value) => polish ? value : translateStatus(value);
  void update(VoidCallback action) {
    if (mounted) setState(action);
  }
  void error(String message) {
    final bar = messenger.currentState;
    final context = messenger.currentContext;
    if (bar == null || context == null) return;
    bar.clearSnackBars(); // also those that wait: this one is newer
    bar.showSnackBar(mostToast(context, translate(message), look: look));
  }
  void hideMessage() => messenger.currentState?.clearSnackBars();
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
    if (starting || connection != null || connecting || delivering) return;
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
    if (sound && live && linuxApp) unawaited(SystemSound.play(SystemSoundType.alert));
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
    final entry = TransferEntry(filename, bytes, received, DateTime.now(), device: sessionName);
    update(() {
      recent.insert(0, entry);
      if (recent.length > 50) recent.removeLast();
    });
    unawaited(persist('recent', recent.map((e) => e.encode()).toList()));
  }
  // One entry, or all of them.
  void forgetHistory([TransferEntry? entry]) {
    update(() {
      if (entry == null) {
        recent.clear();
      } else {
        recent.removeWhere((row) => identical(row, entry));
      }
      sentFiles.removeWhere((row, _) => !recent.contains(row));
    });
    unawaited(persist('recent', recent.map((e) => e.encode()).toList()));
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
    HardwareKeyboard.instance.addHandler(pasteKey);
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
    // The identity key, sealed by the system in the real app: DPAPI
    // (vault.dart) or the Linux keyring (linux.dart).
    identities.load(config?.getString('identitySeed'),
        save: (seed) => unawaited(persist('identitySeed', seed)),
        sealed: config?.getString('identitySealed'),
        vault: !live ? null : Platform.isWindows ? const DpapiVault() : linuxApp ? const KeyringVault() : null,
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
    if (live && customFrame && Platform.isWindows) taskbar = TaskbarProgress(windowManager.setProgressBar);
    partials.hide = DesktopActions.hideFolder;
    unawaited(cleanPartials());
    // Leftovers of a crash or a forced close in the usual download folder.
    if (live && downloadDir.isNotEmpty) {
      unawaited(removeOrphanParts(Directory(downloadDir), partials).catchError((Object _) => 0));
    }
    if (live) purgeTimer = Timer.periodic(const Duration(minutes: 30), (_) => unawaited(cleanPartials()));
    // ZIPs of folders and pasted pictures from earlier sessions.
    if (live) unawaited(removeFolderPacks());
    showNews = live && !welcome && config?.getString('newsSeen') != ownVersion;
    riskPending = live && config?.getString('riskAccepted') != ownVersion;
    for (final item in (config?.getStringList('recent') ?? <String>[]).take(50)) {
      final row = TransferEntry.decode(item);
      if (row != null) recent.add(row);
    }
    if (_hasShell) {
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) unawaited(_Updates(this).startupUpdates()); });
    }
    if (live) {
      unawaited(refreshNetwork());
      if (!welcome && !riskPending && autoDiscover) unawaited(startDiscovery());
    }
  }
  // Linux: the window is closing. Nearby devices drop this one at once.
  // Windows does this in its own title bar.
  @override
  Future<AppExitResponse> didRequestAppExit() async {
    if (linuxApp) sayGoodbye();
    return AppExitResponse.exit;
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
    HardwareKeyboard.instance.removeHandler(pasteKey);
    updates.dispose();
    purgeTimer?.cancel();
    sayGoodbye();
    closeConnectionTransport();
    beacon?.cancel();
    sweep?.cancel();
    subscription?.cancel();
    socket?.close();
    name.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => _Interface(this).application();

  Look get look => Look.mode(light);
  Duration get speed => Duration(milliseconds: animate ? 220 : 0);

  final _layout = _WindowLayout();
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
        if (!mounted || connection != null || connecting || delivering) { client.destroy(); return; }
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
  // Progress on the taskbar button; null where there is none (desktop.dart).
  TaskbarProgress? taskbar;
  final meter = TransferMeter();
  int _lastProgressMs = 0;
  String get transportLabel => binaryChunks
      ? tr('Tryb binarny', 'Binary mode') : tr('Tryb zgodności', 'Compatibility mode');

  TransferSource? outgoingSource;
  IncomingFile? incomingFile;
  String? lastSavedPath;
  String? incomingName, incomingHash, destination;
  Timer? transferTimer;
  Completer<void>? preparation;

  // The user's selection may change while a file dialog is open. Only send
  // entries captured by an explicit click, never later additions.
  List<PlatformFile> batch = const [];
  int batchSent = 0;
  bool repeatAllowed = false;
  int incomingIndex = 0, incomingCount = 0;
  QueueConsent? consent;
  List<(String,int)> manifest = const [];
  bool acceptGroup = false;
  // Accepted for a trusted device, without a question (auto_receive.dart).
  bool arrivesAlone = false;
  // Pausing (transfer_flow.dart): now, or after the current file.
  Completer<void>? resumeGate;
  Timer? pauseTimer;
  bool pauseAfter = false;
  // Monotonic across sessions, even when two consecutive names match.
  int offerSerial = 0;
  bool get canContinue => transferPhase == 'done' && repeatAllowed && verified;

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
  // Who sent [incomingText], the texts waiting behind it, and what was typed
  // into the composer: kept when a prompt or a lost connection closes it.
  String incomingTextFrom = '';
  final textQueue = <(String, String)>[];
  String textDraft = '';
  DateTime? textNoticeAt;
  void tellAboutText() => _notify('text');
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
  void finishApproval() {
    if (!verified) return;
    _rememberPeer();
    sessionConfirmed();
    handshakeTimer?.cancel();
    handshakeClock.stop();
    connectionStatus = 'Obie strony potwierdziły kod';
  }
  void resetHandshake() {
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
    // A window that is open over a delivery belongs to none of its devices.
    if (!delivering) {
      composingText = false;
      if (incomingText == null) _nextText();
    }
    identityWarning = false;
    trustOnApprove = live;
    codeHeld = false;
  }
  // Transfers run in shared/transfer_flow.dart.
  Future<void> handleTransfer(Map<String,dynamic> message, Socket client, SendMessage send) =>
      runTransferMessage(message, client, send);

  // Platform side of transfers.
  void _updateTaskbar({bool clear = false}) {
    final bar = taskbar;
    if (bar == null) return;
    if (delivering) {
      // A connection ends between devices, but the delivery continues.
      bar.show((severalLevel * 1000).round(), 1000);
    } else if (clear) {
      bar.clear();
    } else {
      bar.show(transferBytes, transferTotal);
    }
  }
  void transferCleared({required bool continuing}) => _updateTaskbar(clear: true);
  Future<void> transferActive(bool active, {bool receiving = false}) async {
    if (!active || delivering) _updateTaskbar(clear: !active);
  }
  void measure(int bytes) {
    transferBytes = bytes;
    _updateTaskbar();
  }
  void measureFrom(int from) {}
  bool get copiedAfterwards => false;
  String spaceMessage(String need, String free) => tr('Za mało miejsca na dysku: potrzeba $need, wolne $free.',
      'Not enough disk space: $need needed, $free free.');
  void tell(String kind) => _notify(kind);
  void deliveryEnded(bool complete) => _notify(complete ? 'delivered' : 'undelivered');
  void showTransfer({bool incoming = false}) {
    if (!incoming) _enter('transfer');
  }
  void showQueue() => page = '';
  void listTrimmed() {} // Windows sends the user's own files, not copies
  void stopOutgoing(String reason) {
    update(() => clearTransfer(status: reason));
    if (delivering) {
      stopEnded(reason);
    } else {
      error(reason);
    }
  }

  // Platform side of the screens (screens.dart).
  // The code is known but not shown yet (session_flow.dart).
  bool codeHeld = false;
  // Tapped a device while something waited: this goes there once confirmed.
  Waiting? sendOnConnect;
  // The device whose tile opened this session (several.dart).
  Choice? tapped;
  final endedSessions = EndedSessions(); // session_flow.dart
  // Files added during a transfer follow it.
  final following = <PlatformFile>[];
  // A text written before a device was chosen (waitingText in screens.dart).
  final heldText = HeldText();
  // The other device of this session, for the history.
  String sessionName = '';
  // A device that left once its files were saved here: their page stays on
  // screen until it is put away. Only while there is no connection.
  PeerLook? partedFrom;
  // Devices marked on the start screen, and the way of the same files to
  // each of them (several.dart).
  final marked = <String, Choice>{};
  Delivery? delivery;
  bool get pickerBusy => picking || packing;
  bool pasting = false; // clipboard.dart
  bool get historyOn => keepHistory;
  void pulse() {} // no haptics on a computer
  void pageOpened(String value) {}
  String get thisDevice => tr('Ten komputer', 'This computer');
  String get dropHint => tr('Upuść pliki lub folder, wklej (Ctrl+V) albo kliknij.', 'Drop files or a folder, paste (Ctrl+V) or click.');
  String get deviceHint => tr('Upuść lub wklej (Ctrl+V) pliki, a polecą od razu do niego.', 'Drop or paste (Ctrl+V) files to send them right away.');
  // A system dialog for the folder is open while an accepted file starts.
  bool get asksFolder => downloadDir.isEmpty && consent == null;
  String get folderWord => 'Folder';
  Glyph get folderGlyph => Glyph.folder;
  // Files can be dropped on the start tile, on any device and on the open
  // device. Nothing is taken while a question or a window is in front.
  Widget dropZone({required Widget child, String? peer, bool session = false}) {
    if (!live) return child;
    return DropTarget(
      enable: !covered,
      onDragEntered: (_) => update(() {
        if (peer == null) {
          dragging = true;
        } else {
          hoverPeer = peer;
        }
      }),
      onDragExited: (_) => update(() {
        if (peer == null) {
          dragging = false;
        } else if (hoverPeer == peer) {
          hoverPeer = null;
        }
      }),
      onDragDone: (details) => unawaited(dropped(details, peer: peer, session: session)),
      child: child,
    );
  }
  String get _savedFolder => lastSavedPath == null ? '' : File(lastSavedPath!).parent.path;
  // What can be done with a received file: the words, the icon, the action.
  (String, Glyph, VoidCallback)? get savedAction => _savedFolder.isEmpty ? null
      : (tr('Pokaż w folderze', 'Show in folder'), Glyph.folder, () => unawaited(openDirectory(_savedFolder)));
  // Opens the system settings when they stand in the way (iPhone only).
  VoidCallback? get networkFix => null;
  String get savedWhere {
    final path = lastSavedPath;
    if (path == null) return tr('Plik zapisany.', 'File saved.');
    // A taken name got a number, so say which file it is.
    final name = path.split(Platform.pathSeparator).last;
    return name == incomingName ? tr('Zapisano w: $_savedFolder', 'Saved to: $_savedFolder')
        : tr('Zapisano jako „$name” w: $_savedFolder', 'Saved as “$name” in: $_savedFolder');
  }
  String get receiveWhere => downloadDir.isEmpty ? tr('Folder zapisu wybierzesz za chwilę.', 'You choose the folder next.')
      : tr('Trafi do: $downloadDir.', 'Goes to: $downloadDir.');
  void setHistory(bool on) {
    preference('keepHistory', on, () => keepHistory = on);
    if (!on) forgetHistory();
  }
  void setVisible(bool on) => changeDiscovery(on);
  void flipLanguage() => chooseLanguage(english ? 'pl' : 'en');
  // The folder of an approved queue, the saved download folder, or a dialog.
  Future<String?> chooseFolder(QueueConsent? grant) async {
    final client = connection;
    final saved = grant?.folder ?? downloadDir;
    if (saved.isNotEmpty && await Directory(saved).exists()) return saved;
    if (grant != null || !mounted || !identical(connection, client)) return null;
    return FilePicker.platform.getDirectoryPath();
  }
  // The folder set for received files; null while none is set or it is gone.
  Future<String?> readyFolder() async =>
      downloadDir.isNotEmpty && await Directory(downloadDir).exists() ? downloadDir : null;
  bool get hasReadyFolder => downloadDir.isNotEmpty;
  String stagingFolder(String chosen) => chosen;
  Future<void> saveIncoming(IncomingFile buffer, Socket client, String name,
      Future<void> Function(String path, {bool marked}) saved) =>
    buffer.save(
      destination: Directory(destination!),
      name: name,
      expectedHash: incomingHash!,
      flat: !needsOwnFolder(name),
      active: () => mounted && identical(connection, client),
      onSaved: (file) async {
        // Before anyone can open it: treat the file like a download.
        final marked = await markFromNetwork(file);
        await saved(file.path, marked: marked);
      },
    );

  void attachConnection(Socket client, {required bool initiator}) {
    connection = client;
    if (!initiator) sendOnConnect = null;
    clearTransfer();
    resetHandshake();
    setState(() => connectionStatus = 'Uzgadnianie kluczy…');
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
    setState(() { connecting = true; connectionStatus = 'Łączenie…'; });
    try {
      await endedSessions.noticed(peer.$2);
      if (!mounted || generation != connectionGeneration) return;
      final client = await Socket.connect(peer.$2, 45874, timeout: const Duration(seconds: 5));
      if (!mounted || generation != connectionGeneration || socket == null) { client.destroy(); return; }
      attachConnection(client, initiator: true);
    } catch (e) {
      if (mounted && generation == connectionGeneration) {
        setState(() {
          networkLog('TCP → ${peer.$2}: $e');
          connectionStatus = 'Nie udało się połączyć. Otwórz Flit na drugim urządzeniu i sprawdź, czy oba są w tej samej sieci.';
        });
        if (!delivering) error(connectionStatus);
      }
    } finally {
      if (mounted && generation == connectionGeneration) setState(() => connecting = false);
    }
  }
  // [parted]: see endSession.
  void disconnectConnection({String reason = 'Rozłączono', PeerLook? parted}) {
    if (!delivering && transferPhase != 'idle' && transferPhase != 'done') _notify('stopped');
    endSession(parted);
    if (mounted) {
      setState(() => connectionStatus = reason);
      // The page of what was received says enough.
      if (!delivering && shownPage != 'transfer') error(reason);
    }
    stopEnded(reason);
  }
  void closeConnectionTransport() {
    endSession(partedFrom);
    connectionGeneration++;
    connecting = false;
    connectionServer?.close();
    connectionServer = null;
    connectionStatus = 'Brak połączenia';
    stopEnded('Rozłączono');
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
    message = translate(message);
    networkLogs.insert(0, '${DateTime.now().toLocal().toString().substring(11,19)}  $message');
    if (networkLogs.length > 40) networkLogs.removeLast();
  }
  Future<void> refreshTargets() async {
    if (refreshingTargets) return;
    refreshingTargets = true;
    try {
      final targets = <String>{'255.255.255.255'};
      if (Platform.isLinux) targets.addAll(routeBroadcasts(await File('/proc/net/route').readAsString()));
      if (Platform.isWindows) {
        // The full path: never a powershell.exe from another folder.
        final shell = '${Platform.environment['SystemRoot'] ?? r'C:\Windows'}\\System32\\WindowsPowerShell\\v1.0\\powershell.exe';
        final result = await Process.run(shell, ['-NoProfile','-NonInteractive','-Command', 'Get-NetIPAddress -AddressFamily IPv4 | Where-Object { \$_.AddressState -eq "Preferred" } | Select-Object IPAddress,PrefixLength | ConvertTo-Json -Compress']);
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
    return utf8.encode(jsonEncode({'protocol':'most-discovery-1','id':identity,'kind':kind,'device':linuxApp ? 'linux' : 'windows','name':validDeviceLabel(label) ? label : 'Flit'}));
  }
  void sendDiscovery(RawDatagramSocket s, InternetAddress address, int port, String kind) {
    if (s is DiscoveryPort && !s.takes(address.address)) return;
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
      final s = await openDiscovery();
      if (!mounted) { s.close(); return; }
      socket = s;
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
              // An iPhone asks from another port; the answer always goes to
              // the discovery port.
              if (kind == 'hello' && replyLimiter.allow(packet.address.address, DateTime.now())) {
                sendDiscovery(s, packet.address, 45873, 'reply');
              }
            });
          } catch (_) { /* Ignore malformed packets. */ }
        }
      }, onError: (Object e) { if (mounted) { stopDiscovery(); setState(() { discoveryStatus = udpProblem(e, 'Błąd UDP'); networkLog('UDP stream: $e'); }); } });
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
          discoveryStatus = udpProblem(e, 'Nie udało się uruchomić UDP ($stage)');
          networkLog('UDP $stage: $e');
        });
      }
    } finally { if (mounted) setState(() => starting = false); }
  }
  String udpProblem(Object e, String other) =>
    portInUse(e) ? 'Port wykrywania 45873 jest zajęty przez inny program.' : other;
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
  bool noAddress = false; // see noNetwork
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
      wakeDiscovery();
      await refreshNetwork();
      await refreshTargets();
      if (mounted) announce();
    } catch (_) {
      // Checked again with the next announcement.
    } finally {
      _watchingNetwork = false;
      noteNetwork(hasAddress: _knownAddresses?.isNotEmpty ?? true);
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
    noAddress = false;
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
    setState(() => addToList(files, incoming, moving: batch));
  }
  // [more]: during a transfer, for the next one.
  Future<void> pick({bool more = false}) async {
    if (picking || decisionPending || (!more && transferPhase != 'idle')) return;
    setState(() => picking = true);
    try {
      final result = await FilePicker.platform.pickFiles(allowMultiple: true, withData: false);
      if (result != null) addFiles(result.files);
    } catch (_) { if (mounted) error('Nie udało się wybrać plików.'); }
    finally { if (mounted) setState(() => picking = false); }
  }
}
