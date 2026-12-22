import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cryptography/cryptography.dart';
import 'package:webcrypto/webcrypto.dart' as native;
import 'package:file_picker/file_picker.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qr_flutter/qr_flutter.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'device_profile.dart';

part 'profile_editor.dart';
part 'session_dialog.dart';
part 'artwork.dart';
part 'queue_consent.dart';
part 'streaming.dart';
part 'wire_frames.dart';
part 'metrics.dart';
part 'receipt_safety.dart';
part 'records.dart';
part 'history_view.dart';
part 'mobile_ui.dart';
part 'mobile_tools.dart';
part 'updater.dart';
part 'news.dart';
part 'diagnostics.dart';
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
part 'android_save.dart';
part 'ios_support.dart';
part 'messages.dart';

const muted = Color(0xffb3b5bd);
const accent = Color(0xffffab7b);
const androidChannel = MethodChannel('pl.majestic.most/android');

RandomAccessFile? instanceLock;
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows) {
    try {
      final folder = Directory('${Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path}/MOST');
      await folder.create(recursive: true);
      instanceLock = await File('${folder.path}/instance.lock').open(mode: FileMode.append);
      await instanceLock!.lock(FileLock.exclusive, 0, 1);
    } catch (_) {
      await instanceLock?.close();
      runApp(const MaterialApp(home: Scaffold(body: Center(child: Text('MOST jest już uruchomiony lub blokada instancji jest niedostępna. Zamknij to okno.')))));
      return;
    }
  }
  runApp(const MostApp(live: true));
}

// Largest exactly representable integer across JSON implementations.
const maxFileBytes = 0x1fffffffffffff;
const chunkBytes = 16 * 1024;
const appVersion = '0.3.31-dev';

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

class MostApp extends StatelessWidget {
  const MostApp({super.key, this.live = false});
  final bool live;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'MOST', debugShowCheckedModeBanner: false,
    theme: ThemeData.dark(useMaterial3: true), home: MostHome(live: live));
}

class MostHome extends StatefulWidget {
  const MostHome({super.key, this.live = false});
  final bool live;
  @override
  State<MostHome> createState() => MostHomeState();
}

class MostHomeState extends State<MostHome> with WidgetsBindingObserver {
  void update(VoidCallback f) { if (mounted) setState(f); }
  // Waiting for computers in the background: MOST stays reachable with the
  // screen off or after leaving the app, and notifies about requests.
  bool backgroundListen = true;
  bool appVisible = true;
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wasVisible = appVisible;
    appVisible = state == AppLifecycleState.resumed;
    if (onIphone && widget.live) {
      iosLifecycle(state);
      return;
    }
    if (appVisible && androidTransfers && widget.live) {
      unawaited(androidChannel.invokeMethod<void>('clearNotices').catchError((Object _) {}));
    }
    // Without background listening Android soon freezes MOST, so computers
    // drop the phone now instead of after the timeout, and see it again as
    // soon as MOST is back on screen.
    // The activity is going away and Flutter with it: release the ports now,
    // as far as there is time (the native side also ends the process).
    if (state == AppLifecycleState.detached) {
      stopDiscovery();
      return;
    }
    final frozenSoon = !backgroundListen && connection == null && socket != null;
    if (state == AppLifecycleState.paused && frozenSoon) sayGoodbye();
    if (appVisible && !wasVisible && socket != null) announce();
  }
  // Only a short, generic text: no names, addresses or codes on the lock screen.
  void notifyBackground(String kind) {
    if (appVisible || !androidTransfers || !widget.live) return;
    unawaited(androidChannel.invokeMethod<void>('notice', {'kind':kind, 'english':english})
        .catchError((Object _) {}));
  }
  String savedName = Platform.localHostname;
  bool savingName = false, autoDiscover = false, history = false, progressNotice = true;
  bool haptic = true, motion = true, booting = false, welcome = false, updateCheck = false;
  final updates = UpdateController();
  final transferDiag = TransferDiagnostics();
  bool showNews = false, newsLogOpen = false, newsNever = false;
  // The development-build warning has not been accepted for this version.
  bool riskPending = false;
  // Interrupted downloads kept for resuming, metadata only.
  final partials = PartialStore();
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

  Future<void> cleanPartials({bool all = false}) async {
    try {
      await partials.purge(all: all);
      final bytes = await partials.bytes();
      update(() => partialBytes = bytes);
    } catch (_) {
      // Cleaning is retried on the next timer tick.
    }
  }

  Future<void> chooseResume(int hours) async {
    setState(() => partials.hours = hours);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('resumeHours', hours);
    } catch (_) {
      if (mounted) error(tr('Błąd zapisu ustawień', 'Could not save preferences'));
    }
    await cleanPartials();
  }
  String language = 'pl', appearance = 'dark', page = '', folderLabel = '';
  String get currentPage => welcome ? 'welcome' : page;
  bool get english => language == 'en';
  String tr(String pl, String en) => english ? en : pl;
  String translate(String value) => english ? translateStatus(value) : value;
  bool get light => appearance == 'light' || (appearance == 'auto' &&
      MediaQuery.platformBrightnessOf(context) == Brightness.light);
  Color get bg => light ? const Color(0xfff7f8fb) : const Color(0xff111215);
  Color get panel => light ? Colors.white : const Color(0xff1b1d22);
  Color get accent => light ? const Color(0xffab400e) : const Color(0xffffab7b);
  Color get muted => light ? const Color(0xff626573) : const Color(0xffb3b5bd);
  Color get line => light ? const Color(0xffdedfe6) : const Color(0xff303239);
  final ip = TextEditingController();
  int retention = 30, capacity = 100;
  final recent = <TransferEntry>[];
  Timer? purgeTimer;
  final androidPeers = <String,PhoneProfile>{};
  String hardwareModel = '';
  PhoneProfile profile = const PhoneProfile('');
  bool shareModel = false;

  Future<bool> saveProfile(bool enabled, PhoneProfile draft) async {
    if (enabled && PhoneProfile.clean(draft.model).isEmpty) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final data = jsonEncode({...draft.packet(), 'enabled':enabled});
      if (!await prefs.setString('phoneProfile',data)) throw StateError('save');
      if (!mounted) return false;
      setState(() {
        shareModel = enabled;
        profile = draft;
        if (page == 'profile') page = '';
      });
      if (socket != null) announce();
      return true;
    } catch (_) {
      if (mounted) error(tr('Błąd zapisu ustawień','Could not save preferences'));
      return false;
    }
  }

  Future<void> loadProfile(SharedPreferences prefs) async {
    if (widget.live && (Platform.isAndroid || onIphone)) {
      try {
        final hardware = await androidChannel.invokeMapMethod<String,String>('hardwareModel');
        hardwareModel = PhoneProfile.hardware(hardware?['brand'],hardware?['model']);
      } catch (_) { /* A manual model can still be entered. */ }
    }
    profile = PhoneProfile(hardwareModel);
    // Shown by default, so computers see "Pixel 8" instead of a bare name.
    // An explicit choice saved in the profile always wins.
    shareModel = PhoneProfile.clean(hardwareModel).isNotEmpty;
    try {
      final data = jsonDecode(prefs.getString('phoneProfile') ?? 'null');
      if (data is! Map) return;
      final saved = PhoneProfile.parse(data);
      if (saved == null || saved.model.isEmpty) return;
      profile = saved;
      shareModel = data['enabled'] == true;
    } on FormatException { /* A damaged preference keeps the default. */ }
  }
  final speeds = <double>[];
  int sampleAt = 0, sampledBytes = 0;
  bool repeat = false, pauseAfter = false;
  bool get paused => resumeGate != null;
  Timer? pauseTimer;
  Completer<void>? resumeGate, preparation;
  List<PlatformFile> batch = [];
  int position = 0;
  int incomingIndex = 0, incomingCount = 0;
  QueueConsent? consent;
  List<(String,int)> manifest = const [];
  bool acceptGroup = false;
  bool get canContinue => verified && repeat && transferPhase == 'done';
  void releasePreparation() {
    preparation?.complete();
    preparation = null;
  }
  // Start the deadline at the tap, even if a chunk is still being flushed.
  void pauseSending() {
    if (paused || transferPhase != 'sending') return;
    final gate = Completer<void>();
    resumeGate = gate;
    transferClock.stop();
    pauseTimer = Timer(const Duration(seconds: 75), () {
      if (mounted && identical(gate, resumeGate)) setState(resumeSending);
    });
  }

  void resumeSending() {
    if (!paused) return;
    _releasePause();
    if (transferPhase == 'sending') transferClock.start();
  }

  void _releasePause() {
    pauseTimer?.cancel();
    pauseTimer = null;
    resumeGate?.complete();
    resumeGate = null;
  }

  bool get androidTransfers => Platform.isAndroid;
  // Only on iPhone (ios_support.dart).
  int iosBeat = 0;
  bool iosResume = false;
  // Changes for each validated offer, including retries with the same name.
  int offerSerial = 0;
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
        setState(() => connectionStatus = portInUse(e) ? 'Port połączeń jest zajęty przez poprzednie uruchomienie MOST. Zamknij MOST przyciskiem Wstecz i otwórz ponownie.' : 'Błąd portu TCP: $e');
      }
    }
  }
  Future<void> Function(Map<String, dynamic>)? sendFrame;
  String transferStatus = 'Wybierz pliki';
  String transferPhase = 'idle';
  int transferBytes = 0, transferTotal = 0;
  final transferClock = Stopwatch();
  bool get supportsBinaryChunks => true;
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
    setState(() => measure(count));
  }

  TransferSource? outgoingSource;
  IncomingFile? incomingFile;
  String? lastSavedPath;
  String? incomingName, incomingHash, destination;
  Timer? transferTimer;
  // The foreground service runs for the whole connected session, and while
  // MOST waits for computers in the background, not only while a file moves.
  // Without it Android freezes MOST in the background or with the screen
  // locked and closes its sockets.
  // active: a file is moving (wake lock); receiving: also keep Wi-Fi out of
  // power saving, only while the phone downloads.
  (bool, bool, bool, bool)? _serviceState;
  Future<void> setTransferService(bool active, {bool receiving = false}) async {
    if (!(androidTransfers || onIphone) || !widget.live) return;
    final connected = connection != null;
    final keep = active || connected || (backgroundListen && socket != null);
    final state = (keep, active, active && receiving, connected);
    if (state == _serviceState || (!keep && _serviceState == null)) return;
    _serviceState = keep ? state : null;
    try {
      await androidChannel.invokeMethod<void>(
        keep ? 'startTransferService' : 'stopTransferService',
        {'english':english, 'progress':progressNotice, 'busy':active, 'receiving':active && receiving,
         'connected':connected},
      );
    } catch (_) {
      _serviceState = null;
      if (mounted && active) {
        error('Nie udało się uruchomić usługi transferu w tle. Pozostaw MOST na ekranie podczas przesyłania.');
      }
    }
  }

  void clearTransfer({String status = 'Gotowy do transferu', bool continuing = false}) {
    releasePreparation();
    _releasePause();
    if (!continuing) {
      batch = [];
      position = 0;
      pauseAfter = false;
    }
    repeat = false;
    forgetQueue();
    binaryChunks = false;
    _releaseIncoming();
    resumedFrom = 0;
    peerResume = discardPartial = _cancelling = false;
    _lastProgressMs = 0;
    transferDiag.abort();
    meter.reset();
    incomingIndex = incomingCount = 0;
    speeds.clear();
    sampleAt = sampledBytes = 0;
    unawaited(setTransferService(false));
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
    incomingName = incomingHash = destination = null;
    transferBytes = transferTotal = 0;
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

  // Tells the other side first, so it shows a cancellation instead of a
  // broken connection and deletes its partial file too.
  void cancelWith(String reason) {
    final client = connection;
    final send = sendFrame;
    if (client == null || _cancelling) return;
    discardPartial = true;
    if (!peerResume || send == null || !verified) {
      disconnectConnection(reason: reason);
      return;
    }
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
    final client = connection;
    final send = sendFrame;
    if (!verified || client == null || send == null || files.isEmpty || picking || transferPhase != 'idle') return;
    if (files.any((f) => !validTransferSize(f.size) || !validTransferName(f.name))) {
      error(tr('Sprawdź nazwy i rozmiary wybranych plików.', 'Check the selected file names and sizes.'));
      return;
    }
    batch = List.of(files);
    position = 0;
    await offerNext();
  }

  // Only a confirmed save may remove an item. Release the snapshot and
  // tell the user why the queue stopped, even when the list is scrolled.
  void _stopOutgoing(String reason) {
    setState(() => clearTransfer(status: reason));
    error(reason);
  }

  Future<void> offerNext() async {
    final client = connection;
    final send = sendFrame;
    if (!verified || client == null || send == null || position >= batch.length) return;
    final file = batch[position];
    if (file.path == null && file.bytes == null && file.readStream == null) {
      _stopOutgoing('Nie udało się odczytać pliku. Wybierz go ponownie.');
      return;
    }
    if (!validTransferSize(file.size)) {
      _stopOutgoing('Nieprawidłowy rozmiar pliku');
      return;
    }
    if (!validTransferName(file.name)) {
      _stopOutgoing('Nazwa pliku jest niedozwolona lub za długa');
      return;
    }
    bool active() => mounted && identical(connection, client);
    setState(() {
      preparation = Completer<void>();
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
      if (active()) _stopOutgoing('Nie udało się odczytać pliku. Wybierz go ponownie.');
      return;
    } on FormatException {
      if (active()) _stopOutgoing('Rozmiar pliku uległ zmianie. Wybierz go ponownie.');
      return;
    } catch (_) {
      if (active()) _stopOutgoing('Błąd przygotowania pliku');
      return;
    }
    if (!active()) return;
    transferDiag.prepared();
    setState(() {
      transferTotal = file.size;
      transferBytes = 0;
      transferPhase = 'offered';
      transferStatus = 'Oczekiwanie na odbiorcę';
    });
    armTransferTimeout(client);
    try {
      final rows = offerManifest(batch, position);
      final queued = send({'type':'offer','name':file.name,'size':file.size,'hash':digest,
        'repeat':true, 'index':position+1, 'count':batch.length,
        if (supportsBinaryChunks) 'binary64': true,
        // This version can continue from an offset and understands 'cancel'.
        if (resumeProtocol) 'resume': true,
        if (rows != null) 'manifest':rows,
      });
      releasePreparation();
      await queued;
    } catch (_) {
      if (active()) disconnectConnection(reason: 'Nie udało się wysłać oferty pliku');
    }
  }

  // Android saves through the system picker after the transfer; other
  // platforms (and tests) choose a folder first.
  Future<String?> receiveFolder() async =>
      androidTransfers ? 'android-saf' : onIphone ? await iosDocuments() : await FilePicker.platform.getDirectoryPath();

  Future<void> answerOffer(bool accept) async {
    final client = connection;
    final send = sendFrame;
    if (client == null || send == null || transferPhase != 'incoming') return;
    setState(() => transferPhase = 'choosing');
    try {
      final folder = accept ? consent?.folder ?? await receiveFolder() : null;
      if (!mounted || !identical(connection, client)) return;
      if (folder == null) {
        setState(() => clearTransfer(status: 'Transfer odrzucony'));
        await send({'type':'reject'});
      } else {
        final chosenFolder = folder;
        final staging = androidTransfers ? Directory.systemTemp.path : chosenFolder;
        final prepared = await _prepareIncoming(client, send, staging);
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
          resumedFrom = transferBytes = sampledBytes = from;
          meter.start(from);
          transferPhase = 'receiving';
          transferStatus = 'Odbieranie…';
          transferClock.reset();
        });
        await setTransferService(true, receiving: true);
        if (!mounted || !identical(connection, client)) return;
        armTransferTimeout(client);
        transferClock.start();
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
    // The system save dialog copies the finished file, so Android briefly
    // needs room for the private copy and the saved one.
    final need = requiredSpace(size, resumable ? keptBytes : 0, copiedAfterwards: androidTransfers);
    if (free != null && free < need) {
      final reason = tr('Za mało miejsca w telefonie: potrzeba ${sizeLabel(need)}, wolne ${sizeLabel(free)}.',
          'Not enough storage: ${sizeLabel(need)} needed, ${sizeLabel(free)} free.');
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
        networkLog(tr('Wznawianie od ${sizeLabel(from)}', 'Resuming at ${sizeLabel(from)}'));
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
      // A second pause can be requested before the first wait resumes.
      while (active() && paused) {
        await resumeGate!.future;
      }
      if (!active()) return;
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
    setState(() {
      _releasePause();
      transferClock.stop();
      transferPhase = 'awaiting';
      transferStatus = 'Oczekiwanie na potwierdzenie zapisu';
    });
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
      receiveText(message['text'], client);
      return;
    }
    if (type == 'wait') {
      // The recipient is checking a kept part, verifying or saving.
      if (transferPhase == 'offered' || transferPhase == 'awaiting') armTransferTimeout(client);
      return;
    }
    if (type == 'offer' && hasOfferCollision(transferPhase)) {
      final pending = preparation;
      if (pending != null) await pending.future;
      if (!active()) return;
      await send({'type': 'reject', 'reason': 'busy'});
    } else if (type == 'offer' && (transferPhase == 'idle' || canContinue)) {
      final filename = message['name'], size = message['size'], hash = message['hash'];
      if (filename is! String || !validTransferName(filename) ||
          size is! int || !validTransferSize(size) ||
          hash is! String || base64Decode(hash).length != 32) {
        throw const FormatException('Invalid offer');
      }
      final next = canContinue ? consent?.advance(message, filename, size) : null;
      setState(() {
        clearTransfer();
        consent = next;
        binaryChunks = supportsBinaryChunks && message['binary64'] == true;
        peerResume = resumeProtocol && message['resume'] == true;
        final index = message['index'], count = message['count'];
        repeat = message['repeat'] == true;
        if (repeat && index is int && count is int && index > 0 && index <= count) {
          incomingIndex = index;
          incomingCount = count;
          if (index == 1) manifest = parseManifest(message['manifest'], count, filename, size);
        }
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
        await answerOffer(true);
      } else {
        notifyBackground('offer');
        pulse();
      }
    } else if (type == 'reject' && transferPhase == 'offered') {
      networkLog(tr('Odrzucono ofertę', 'Offer rejected'));
      _stopOutgoing(switch (message['reason']) {
        'busy' => 'Oba urządzenia wysyłają. Ponów próbę z jednego urządzenia.',
        'space' => 'Odbiorca ma za mało wolnego miejsca na ten plik',
        _ => 'Odbiorca odrzucił plik',
      });
    } else if (type == 'accept' && transferPhase == 'offered') {
      binaryChunks = supportsBinaryChunks && message['binary64'] == true;
      peerResume = resumeProtocol && message['resume'] == true;
      final from = resumeProtocol ? message['from'] ?? 0 : 0;
      if (from is! int || from < 0 || from > transferTotal) throw const FormatException('Invalid offer');
      transferDiag.accepted(binary: binaryChunks, resumedFrom: from);
      final source = outgoingSource!;
      setState(() {
        resumedFrom = transferBytes = sampledBytes = from;
        meter.start(from);
        transferPhase = 'sending';
        transferStatus = 'Wysyłanie…';
        transferClock.reset();
        transferClock.start();
      });
      if (from > 0) networkLog(tr('Wznawianie od ${sizeLabel(from)}', 'Resuming at ${sizeLabel(from)}'));
      await setTransferService(true);
      if (!active()) return;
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
      transferDiag.transferred(transferClock.elapsedMilliseconds);
      setState(() {
        transferClock.stop();
        transferPhase = 'saving';
        transferStatus = 'Weryfikacja SHA-256 i zapis…';
      });
      armTransferTimeout(client);
      _holdOpen(client, send, () => active() && transferPhase == 'saving');
      Future<void> completeSaved(String path) async {
        if (!active()) return;
        setState(() {
          lastSavedPath = path;
          record(incomingName!, transferTotal, true);
          incomingFile = null;
          _untrackIncoming();
          transferClock.stop();
          transferPhase = 'confirming';
          securityLog.add(SecurityLevel.ok, 'Plik odebrany: SHA-256 zgodna, zapisano',
              'File received: SHA-256 matched, saved');
          transferStatus = 'Plik zapisany. Wysyłanie potwierdzenia…';
        });
        await send({'type':'complete', if (repeat) 'repeat':true});
        if (!active()) return;
        transferDiag.finish();
        setState(() {
          finishQueueItem(client);
          transferStatus = 'SHA-256 OK · zapisano plik i wysłano potwierdzenie';
        });
        await setTransferService(false);
      }
      if (androidTransfers) {
        final String? savedPath;
        try {
          savedPath = await buffer.saveWithPicker(
            name: incomingName!,
            expectedHash: incomingHash!,
            active: active,
            keepWhenCancelled: peerResume && partials.enabled,
          );
        } on PlatformException catch (error) {
          if (!active()) return;
          disconnectConnection(reason: switch (error.code) {
            'SAVE_IN_PROGRESS' => 'Poprzednie okno zapisu jest nadal otwarte.',
            'SAVE_DIALOG_FAILED' => 'Nie udało się otworzyć okna zapisu.',
            _ => 'Błąd zapisu. Sprawdź uprawnienia i wolne miejsce.',
          });
          return;
        }
        // The system picker can outlive the session that opened it.
        if (!active()) return;
        if (savedPath == null) {
          // The whole file is verified: keep it, so sending it again only
          // checks SHA-256 and opens the save dialog, without a new transfer.
          final hash = incomingHash, name = incomingName, root = buffer.stagingRoot;
          final keep = peerResume && partials.enabled && hash != null && name != null && root != null;
          final path = keep ? await buffer.keep() : null;
          if (path != null && hash != null && name != null && root != null) {
            partials.keep(PartialRecord(hash: hash, size: transferTotal, name: name, path: path,
                root: root.path, saved: DateTime.now().toUtc()));
            unawaited(cleanPartials());
          }
          if (!active()) return;
          incomingFile = null;
          disconnectConnection(reason: path != null
              ? 'Anulowano zapis pliku. Wyślij go ponownie, aby zapisać bez ponownego przesyłania.'
              : 'Anulowano zapis pliku.');
          return;
        }
        await completeSaved(savedPath);
      } else {
        await buffer.save(
          destination: Directory(destination!),
          name: incomingName!,
          expectedHash: incomingHash!,
          active: active,
          onSaved: (file) => completeSaved(file.path),
        );
      }
    } else if (type == 'complete' && transferPhase == 'awaiting') {
      final item = batch[position];
      transferDiag.finish();
      setState(() {
        transferTimer?.cancel();
        transferClock.stop();
        transferPhase = 'done';
        transferStatus = 'Odbiorca potwierdził zapis i SHA-256';
        record(item.name, transferTotal, false);
        unawaited(outgoingSource?.dispose());
        outgoingSource = null;
        files.removeWhere((f) => identical(f, item));
        repeat = message['repeat'] == true;
        position++;
      });
      await setTransferService(false);
      if (active() && canContinue && position < batch.length && !pauseAfter) {
        clearTransfer(continuing: true);
        await offerNext();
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
  // Who sent [incomingText], the texts waiting behind it, and what was typed
  // into the composer: kept when a prompt or a lost connection closes it.
  String incomingTextFrom = '';
  final textQueue = <(String, String)>[];
  String textDraft = '';
  DateTime? textNoticeAt;
  void tellAboutText() => notifyBackground('text');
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
  late bool trustOnApprove = widget.live;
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
    if (incomingText == null) _nextText();
    identityWarning = false;
    trustOnApprove = widget.live;
  }
  void attachConnection(Socket client, {required bool initiator}) {
    connection = client;
    // Keeps the session alive in the background and with the screen locked.
    unawaited(setTransferService(false));
    pulse();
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
    if (!initiator) notifyBackground('connect');
  }
  Future<void> connectPeer([String? direct]) async {
    final address = direct ?? peers[selectedPeer]?.$2;
    if (address == null || connecting || connection != null || socket == null) return;
    final generation = connectionGeneration;
    setState(() { connecting = true; connectionStatus = 'Łączenie…'; });
    try {
      final client = await Socket.connect(address, 45874, timeout: const Duration(seconds: 5));
      if (!mounted || generation != connectionGeneration || socket == null) { client.destroy(); return; }
      attachConnection(client, initiator: true);
    } catch (e) {
      if (mounted && generation == connectionGeneration) setState(() => connectionStatus = 'Nie udało się połączyć TCP: $e');
    } finally {
      if (mounted && generation == connectionGeneration) setState(() => connecting = false);
    }
  }
  void disconnectConnection({String reason = 'Rozłączono'}) {
    final waitingForSave = transferPhase == 'awaiting';
    final notify = connection != null && transferPhase != 'done';
    if (notify) networkLog(translate(reason));
    resetHandshake();
    connection?.destroy();
    connection = null;
    unawaited(setTransferService(false));
    if (mounted) {
      setState(() => connectionStatus = reason);
      if (notify) {
        final message = translate(reason);
        final warning = tr('Plik mógł zostać zapisany. Sprawdź u odbiorcy przed ponowną wysyłką.',
            'The file may have been saved. Check with the recipient before resending.');
        error(waitingForSave ? '$message. $warning' : reason);
      }
    }
  }
  void closeConnectionTransport() {
    resetHandshake();
    connectionGeneration++;
    connecting = false;
    connection?.destroy();
    connection = null;
    unawaited(setTransferService(false));
    connectionServer?.close();
    connectionServer = null;
    connectionStatus = 'Brak połączenia';
  }
  RawDatagramSocket? socket;
  Timer? beacon, sweep;
  StreamSubscription<RawSocketEvent>? subscription;
  final peers = <String, (String, String, DateTime)>{};
  final identity = List.generate(4, (_) => Random.secure().nextInt(1 << 30).toRadixString(16)).join('-');
  String? selectedPeer;
  String discoveryStatus = 'Wyłączone';
  bool starting = false;
  final networkLogs = <String>[];
  int sentPackets = 0, receivedPackets = 0;
  Set<String> broadcastTargets = {'255.255.255.255'};
  bool refreshingTargets = false;
  void networkLog(String message) {
    networkLogs.insert(0, '${DateTime.now().toLocal().toString().substring(11,19)}  $message');
    if (networkLogs.length > 40) networkLogs.removeLast();
  }
  Future<void> refreshTargets() async {
    if (refreshingTargets) return;
    refreshingTargets = true;
    try {
      final targets = <String>{'255.255.255.255'};
      if (Platform.isAndroid) {
        try {
          final values = await androidChannel.invokeMethod<List<dynamic>>('getBroadcastAddresses');
          for (final value in values ?? const <dynamic>[]) {
            final address = InternetAddress.tryParse(value.toString());
            if (address != null && address.type == InternetAddressType.IPv4 && !address.isLoopback) {
              targets.add(address.address);
            }
          }
        } catch (_) { /* Keep the limited broadcast fallback. */ }
      }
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
    return utf8.encode(jsonEncode({'protocol':'most-discovery-1','id':identity,'kind':kind,
      ...(shareModel ? profile : const PhoneProfile('')).packet(),
      'name':validDeviceLabel(label) ? label : 'MOST'}));
  }
  void sendDiscovery(RawDatagramSocket s, InternetAddress address, int port, String kind) {
    if (onIphone) {
      iosSend(kind, [address.address]);
      return;
    }
    try {
      final bytes = s.send(discoveryPacket(kind), address, port);
      if (bytes > 0) { sentPackets++; networkLog('TX $kind → ${address.address}:$port'); }
      else { networkLog('TX $kind → ${address.address}: brak wysłania'); }
    } catch (e) { networkLog('Błąd TX → ${address.address}: $e'); }
  }
  Future<void> refreshDiscovery() async {
    await refreshNetwork();
    await refreshTargets();
    iosBeat = 0;
    if (mounted) announce();
  }
  Future<void> startDiscovery() async {
    if (starting || socket != null) return;
    setState(() { starting = true; networkLog('Start UDP 0.0.0.0:45873'); });
    var stage = 'bind';
    if (Platform.isAndroid) {
      try {
        await androidChannel.invokeMethod<void>('acquireMulticastLock');
      } catch (_) {
        networkLog('Nie udało się uzyskać blokady multicast Wi-Fi.');
      }
    }
    try {
      final s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 45873, reuseAddress: false);
      if (!mounted) { s.close(); return; }
      socket = s;
      stage = 'broadcast';
      if (!onIphone) s.broadcastEnabled = true;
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
              final phone = PhoneProfile.parse(v);
              if (phone == null) { androidPeers.remove(id); } else { androidPeers[id] = phone; }
              peers[id] = (label, packet.address.address, DateTime.now());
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
      unawaited(setTransferService(false));
    } catch (e) {
      if (mounted) {
        stopDiscovery();
        setState(() {
          discoveryStatus = portInUse(e) ? 'Port wykrywania jest zajęty przez poprzednie uruchomienie MOST. Zamknij MOST przyciskiem Wstecz i otwórz ponownie.' : 'Nie udało się uruchomić UDP ($stage)';
          networkLog('UDP $stage: $e');
        });
      }
    } finally { if (mounted) setState(() => starting = false); }
  }
  void announce() {
    final s = socket;
    if (s == null || !mounted) return;
    setState(() {
      if (onIphone) {
        iosAnnounce();
      } else {
        for (final target in broadcastTargets) {
          sendDiscovery(s, InternetAddress(target), 45873, 'hello');
        }
      }
      expirePeers(DateTime.now());
    });
    unawaited(watchNetwork());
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
    androidPeers.removeWhere((id, _) => !peers.containsKey(id));
    if (!peers.containsKey(selectedPeer)) selectedPeer = null;
    return peers.length != before;
  }

  void forgetPeer(String id) {
    peers.remove(id);
    androidPeers.remove(id);
    if (selectedPeer == id) selectedPeer = null;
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
      final current = localAddresses(localInterfaces(await NetworkInterface.list(type: InternetAddressType.IPv4)));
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
    if (onIphone) {
      iosSend('bye', [for (final peer in peers.values) peer.$2]);
      return;
    }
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
    unawaited(setTransferService(false));
    if (Platform.isAndroid) {
      unawaited(androidChannel.invokeMethod<void>('releaseMulticastLock').catchError((Object _) {}));
    }
    setState(() { peers.clear(); androidPeers.clear(); selectedPeer = null; discoveryStatus = 'Wyłączone'; });
  }
  bool picking = false, dragging = false;
  bool get supportsDesktopDrop => Platform.isWindows || Platform.isMacOS || Platform.isLinux;
  final files = <PlatformFile>[];
  final name = TextEditingController(text: Platform.localHostname);
  List<String> addresses = [];
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    booting = widget.live;
    if (widget.live && (Platform.isAndroid || onIphone)) {
      androidChannel.setMethodCallHandler(onNative);
      nativeFileHash = androidFileHash;
      freeSpaceProbe = (path) async {
        try {
          return await androidChannel.invokeMethod<int>('freeSpace', {'path': path});
        } catch (_) {
          return null;
        }
      };
    }
    load();
  }
  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      await loadProfile(prefs);
      if (!mounted) return;
      savedName = prefs.getString('deviceName') ?? Platform.localHostname;
      name.text = savedName;
      appearance = prefs.getString('appearance') ?? 'dark';
      language = prefs.getString('language') ?? 'pl';
      autoDiscover = prefs.getBool('autoDiscover') ?? false;
      motion = prefs.getBool('motion') ?? true;
      progressNotice = prefs.getBool('progressNotice') ?? true;
      backgroundListen = prefs.getBool('backgroundListen') ?? true;
      updateCheck = prefs.getBool('updateCheck') ?? false;
      haptic = prefs.getBool('haptic') ?? true;
      history = prefs.getBool('history') ?? false;
      capacity = prefs.getInt('capacity') ?? 100;
      retention = prefs.getInt('retention') ?? 30;
      final hours = prefs.getInt('resumeHours') ?? 24;
      partials.hours = resumeHourChoices.contains(hours) ? hours : 24;
      partials.load(prefs.getStringList('partials') ?? const <String>[]);
      partials.persist = (rows) => unawaited(prefs.setStringList('partials', rows).catchError((Object _) => false));
      // The identity key, sealed by Android Keystore in the real app.
      identities.load(prefs.getString('identitySeed'),
          save: (seed) => unawaited(prefs.setString('identitySeed', seed).catchError((Object _) => false)),
          sealed: prefs.getString('identitySealed'),
          vault: widget.live ? const KeystoreVault() : null,
          saveSealed: (sealed) => unawaited(prefs.setString('identitySealed', sealed).catchError((Object _) => false)),
          dropPlain: () => unawaited(prefs.remove('identitySeed').catchError((Object _) => false)),
          dropSealed: () => unawaited(prefs.remove('identitySealed').catchError((Object _) => false)));
      trust.load(prefs.getStringList('trustedDevices') ?? const <String>[]);
      trust.persist = (rows) => unawaited(prefs.setStringList('trustedDevices', rows).catchError((Object _) => false));
      // The list's HMAC (trust.dart); an older list is accepted once, on the
      // start that moves the key into the vault.
      if (widget.live) {
        trust.protect(identities.trustKey, acceptLegacy: () => identities.fromPlain,
          keyLost: () => identities.sealedLost, keyTemporary: () => identities.temporary);
      }
      // Loaded early: the QR code carries the identity key.
      if (widget.live) unawaited(identities.identity.then((_) => update(() {})));
      // Leftovers of a crash or a forced close in MOST's private folder.
      if (widget.live && androidTransfers) {
        unawaited(removeOrphanParts(Directory.systemTemp, partials).catchError((Object _) => 0));
      }
      welcome = widget.live && !(prefs.getBool('onboarded') ?? false);
      showNews = widget.live && !welcome && prefs.getString('newsSeen') != appVersion;
      riskPending = widget.live && prefs.getString('riskAccepted') != appVersion;
      final rows = prefs.getStringList('recent') ?? const <String>[];
      if (history) {
        recent.addAll(rows.map(TransferEntry.decode).whereType<TransferEntry>());
        trimHistory();
      } else if (rows.isNotEmpty) {
        // A previous shutdown may have interrupted clearing disabled history.
        trimHistory();
      }
    } catch (_) { welcome = widget.live; }
    if (!mounted) return;
    unawaited(cleanPartials());
    if (widget.live) {
      purgeTimer = Timer.periodic(const Duration(hours: 1), (_) {
        update(trimHistory);
        unawaited(cleanPartials());
      });
      if (Platform.isAndroid) {
        try {
          folderLabel = await androidChannel.invokeMethod<String>('folderLabel') ?? '';
          await importShared();
        } catch (_) { /* Optional platform integration. */ }
      }
      await Future<void>.delayed(const Duration(milliseconds: 650));
    }
    if (!mounted) return;
    setState(() => booting = false);
    await refreshNetwork();
    if (mounted && widget.live && Platform.isAndroid && updateCheck && !welcome) unawaited(startupUpdateCheck());
    if (mounted && widget.live && autoDiscover && !welcome && !riskPending) await startDiscovery();
  }
  Future<void> refreshNetwork() async {
    try {
      final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
      if (mounted) setState(() => addresses = localInterfaces(interfaces).expand((i) => i.addresses).map((a) => a.address).toSet().toList());
    } catch (_) { if (mounted) setState(() => addresses = []); }
  }
  Future<void> save() async {
    final value = name.text.trim();
    if (savingName || !validDeviceLabel(value)) {
      if (!savingName) error(tr('Podaj od 1 do 64 znaków bez znaków sterujących.', 'Use 1–64 characters without control characters.'));
      return;
    }
    setState(() => savingName = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString('deviceName', value)) throw StateError('save');
      if (!mounted) return;
      setState(() { savedName = value; name.text = value; });
      if (socket != null) announce();
      error(tr('Zapisano nazwę', 'Name saved'));
    } catch (_) {
      if (mounted) error(tr('Nie udało się zapisać nazwy.', 'Could not save name.'));
    } finally { if (mounted) setState(() => savingName = false); }
  }
  @override
  void dispose() {
    _qrRefresh?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    updates.dispose();
    unawaited(setTransferService(false));
    sayGoodbye();
    closeConnectionTransport();
    beacon?.cancel();
    sweep?.cancel();
    subscription?.cancel();
    socket?.close();
    if (Platform.isAndroid) {
      unawaited(androidChannel.invokeMethod<void>('releaseMulticastLock').catchError((Object _) {}));
    }
    purgeTimer?.cancel();
    if (widget.live && (Platform.isAndroid || onIphone)) androidChannel.setMethodCallHandler(null);
    ip.dispose();
    name.dispose();
    super.dispose();
  }
  void error(String message) {
    final bar = ScaffoldMessenger.of(context);
    bar.hideCurrentSnackBar();
    bar.showSnackBar(mostToast(context, translate(message), light: light, accent: accent));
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
    if (picking) return;
    setState(() => picking = true);
    try {
      final result = await FilePicker.platform.pickFiles(allowMultiple: true, withData: false, withReadStream: Platform.isAndroid);
      if (result != null) addFiles(result.files);
    } catch (_) { if (mounted) error('Nie udało się wybrać plików.'); }
    finally { if (mounted) setState(() => picking = false); }
  }
  Future<void> drop(DropDoneDetails details) async {
    setState(() => dragging = false);
    final incoming = <PlatformFile>[];
    bool skipped = false;
    for (final f in details.files) {
      try {
        if (await FileSystemEntity.type(f.path) != FileSystemEntityType.file) { skipped = true; continue; }
        incoming.add(PlatformFile(name: f.name, path: f.path, size: await f.length()));
      } catch (_) { skipped = true; }
    }
    addFiles(incoming);
    if (skipped && mounted) error('Pominięto foldery lub niedostępne pliki.');
  }
  @override
  Widget build(BuildContext context) => _Mobile(this).screen();
}
