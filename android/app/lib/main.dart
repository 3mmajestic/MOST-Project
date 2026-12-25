import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' show ImageFilter;
import 'dart:ui' as ui show Codec, Image, ImageDescriptor, ImmutableBuffer;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cryptography/cryptography.dart';
import 'package:webcrypto/webcrypto.dart' as native;
import 'package:file_picker/file_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qr_flutter/qr_flutter.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'device_profile.dart';

part 'look.dart';
part 'tiles.dart';
part 'screens.dart';
part 'profile_editor.dart';
part 'queue_consent.dart';
part 'auto_receive.dart';
part 'streaming.dart';
part 'wire_frames.dart';
part 'metrics.dart';
part 'receipt_safety.dart';
part 'records.dart';
part 'history_view.dart';
part 'mobile_ui.dart';
part 'mobile_tools.dart';
part 'phone_copies.dart';
part 'updater.dart';
part 'news.dart';
part 'diagnostics.dart';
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
part 'thumbnail.dart';
part 'transfer_flow.dart';
part 'vault.dart';
part 'android_save.dart';
part 'ios_support.dart';
part 'messages.dart';

const androidChannel = MethodChannel('pl.majestic.most/android');

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MostApp(live: true));
}

// Largest exactly representable integer across JSON implementations.
const maxFileBytes = 0x1fffffffffffff;
const chunkBytes = 16 * 1024;
const appVersion = '0.3.40-dev';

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
    title: 'Flit', debugShowCheckedModeBanner: false,
    theme: flitTheme(Look.night), home: MostHome(live: live));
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
    final frozenSoon = !backgroundListen && connection == null && !delivering && socket != null;
    if (state == AppLifecycleState.paused && frozenSoon) sayGoodbye();
    if (appVisible && !wasVisible && socket != null) {
      wakeDiscovery(); // in the background Android may have held the packets back
      announce();
    }
  }
  @override
  void didChangeLocales(List<Locale>? locales) => update(() {});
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
  String language = 'pl', appearance = 'dark', folderLabel = '';
  // The chosen folder was gone when it was last needed (checkFolder), so the
  // place is asked for, as if none was chosen.
  bool folderMissing = false;
  // Where the user is and how they got there (screens.dart).
  String page = '';
  final trail = <String>[];
  bool get english => language == 'en' || (language == 'auto' &&
      WidgetsBinding.instance.platformDispatcher.locale.languageCode != 'pl');
  String tr(String pl, String en) => english ? en : pl;
  String translate(String value) => english ? translateStatus(value) : value;
  bool get light => appearance == 'light' || (appearance == 'auto' &&
      MediaQuery.platformBrightnessOf(context) == Brightness.light);
  Look get look => Look.mode(light);
  bool get animate => motion && !MediaQuery.disableAnimationsOf(context);
  final ip = TextEditingController();
  int retention = 30, capacity = 100;
  final recent = <TransferEntry>[];
  // Where files sent since the start are, for "Send again" (send_again.dart).
  final sentFiles = <TransferEntry, PlatformFile>{};
  // Private copies of chosen files made since the start (phone_copies.dart).
  final copies = <String>{};
  late bool ownsCopies = (Platform.isAndroid || onIphone) && widget.live;
  Timer? purgeTimer;
  final phones = <String,PhoneProfile>{};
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
        if (page == 'profile') page = trail.isEmpty ? '' : trail.removeLast();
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
        hardwareModel = onIphone ? iphoneModel(hardware?['model'])
            : PhoneProfile.hardware(hardware?['brand'],hardware?['model']);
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
  // When the progress notification was last updated.
  int _noticeAt = 0;
  bool repeatAllowed = false, pauseAfter = false;
  String? outgoingName;
  // Pausing (transfer_flow.dart): now, or after the current file.
  Timer? pauseTimer;
  Completer<void>? resumeGate, preparation;
  List<PlatformFile> batch = const [];
  int batchSent = 0;
  int incomingIndex = 0, incomingCount = 0;
  QueueConsent? consent;
  List<(String,int)> manifest = const [];
  bool acceptGroup = false;
  // Accepted for a trusted device, without a question (auto_receive.dart).
  bool arrivesAlone = false;
  bool get canContinue => verified && repeatAllowed && transferPhase == 'done';
  bool get androidTransfers => Platform.isAndroid;
  // Only on iPhone (ios_support.dart).
  int iosBeat = 0;
  bool iosResume = false, iosRestarting = false, iosAsking = false;
  // The last received file or group, for the share menu, and the place of
  // the last file in it.
  final receivedPaths = <String>[];
  ({Socket client, int index, int count})? receivedLast;
  // Changes for each validated offer, including retries with the same name.
  int offerSerial = 0;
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
        setState(() => connectionStatus = !portInUse(e) ? 'Błąd portu TCP: $e'
            : onIphone ? 'Port połączeń jest zajęty. Zamknij Flit na liście aplikacji i otwórz ponownie.'
            : 'Port połączeń jest zajęty przez poprzednie uruchomienie Flit. Zamknij Flit przyciskiem Wstecz i otwórz ponownie.');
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
    // On the way to several devices the phone stays awake between them too.
    final running = active || delivering;
    final connected = connection != null || delivering;
    final keep = running || connected || (backgroundListen && socket != null);
    final state = (keep, running, active && receiving, connected);
    if (state == _serviceState || (!keep && _serviceState == null)) return;
    _serviceState = keep ? state : null;
    try {
      await androidChannel.invokeMethod<void>(
        keep ? 'startTransferService' : 'stopTransferService',
        {'english':english, 'progress':progressNotice, 'busy':running, 'receiving':active && receiving,
         'connected':connected},
      );
    } catch (_) {
      _serviceState = null;
      if (mounted && active) {
        error('Nie udało się uruchomić usługi transferu w tle. Pozostaw Flit na ekranie podczas przesyłania.');
      }
    }
  }

  // Android saves through the system picker after the transfer; other
  // platforms (and tests) choose a folder first.
  Future<String?> receiveFolder() async =>
      androidTransfers ? 'android-saf' : onIphone ? await iosDocuments() : await FilePicker.platform.getDirectoryPath();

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
    trustOnApprove = widget.live;
    codeHeld = false;
  }
  // Transfers run in shared/transfer_flow.dart.
  Future<void> handleTransfer(Map<String,dynamic> message, Socket client, SendMessage send) =>
      runTransferMessage(message, client, send);

  // Platform side of transfers.
  void transferCleared({required bool continuing}) {
    _noticeAt = 0;
    unawaited(setTransferService(false));
    dropUnusedCopies();
  }
  // The service keeps a moving file alive in the background.
  Future<void> transferActive(bool active, {bool receiving = false}) {
    if (!active) dropUnusedCopies();
    return setTransferService(active, receiving: receiving);
  }
  void measureFrom(int from) {}
  // The system save dialog copies the finished file, so Android briefly
  // needs room for the private copy and the saved one.
  bool get copiedAfterwards => androidTransfers;
  String spaceMessage(String need, String free) => tr('Za mało miejsca w telefonie: potrzeba $need, wolne $free.',
      'Not enough storage: $need needed, $free free.');
  void tell(String kind) {
    if (kind == 'offer') {
      notifyBackground('offer');
      pulse();
    }
    // Nobody was asked, so a phone in the pocket says that something came.
    if (kind == 'saved' && arrivesAlone) notifyBackground('saved');
  }
  void deliveryEnded(bool complete) => notifyBackground(complete ? 'delivered' : 'undelivered');
  void showTransfer({bool incoming = false}) {
    if (!incoming) _enter('transfer');
  }
  void showQueue() => page = '';
  void listTrimmed() => dropUnusedCopies();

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
  String? hoverPeer; // only where files can be dropped
  bool get pickerBusy => picking;
  bool get historyOn => history;
  String get thisDevice => tr('Ten telefon', 'This phone');
  String get dropHint => tr('Wybierz, a potem wskaż urządzenie.', 'Choose, then pick a device.');
  String get folderWord => onIphone ? tr('Zdjęcia', 'Photos') : 'Folder';
  Glyph get folderGlyph => onIphone ? Glyph.photo : Glyph.folder;
  // [more] as in [pick].
  Future<void> pickFolder({bool more = false}) => onIphone ? iosPick(photos: true) : folderAction('zipFolder');
  Widget dropZone({required Widget child, String? peer, bool session = false}) => child;
  String get deviceHint => '';
  // A system dialog for the folder is open while an accepted file starts.
  bool get asksFolder => !androidTransfers && !onIphone && consent == null;
  // What can be done with a received file: the words, the icon, the action.
  (String, Glyph, VoidCallback)? get savedAction => receivedPaths.isEmpty ? null
      : (tr('Udostępnij lub zapisz', 'Share or save'), Glyph.share, () => unawaited(iosShare()));
  // Opens the system settings when they stand in the way (iPhone only).
  VoidCallback? get networkFix => discoveryStatus == iosNetworkDenied ? iosSettings : null;
  String get savedWhere => onIphone ? iosSavedWhere
      : folderLabel.isEmpty || folderMissing ? tr('Plik jest tam, gdzie go zapisano.', 'The file is where you saved it.')
      : tr('Zapisano w: $folderLabel', 'Saved to: $folderLabel');
  String get receiveWhere => onIphone ? tr('Trafi do folderu Flit w aplikacji Pliki.', 'Goes to the Flit folder in the Files app.')
      : folderMissing ? tr('Folder „$folderLabel” jest niedostępny. Miejsce zapisu wybierzesz po odebraniu.',
          'The folder “$folderLabel” is not available. You choose where to save it after receiving.')
      : folderLabel.isNotEmpty ? tr('Trafi do: $folderLabel.', 'Goes to: $folderLabel.')
      : androidTransfers ? tr('Miejsce zapisu wybierzesz po odebraniu.', 'You choose where to save it after receiving.')
      : tr('Folder zapisu wybierzesz za chwilę.', 'You choose the folder next.');
  void pageOpened(String value) {
    if (value == 'history') trimHistory();
    // Both say whether files have a folder to go to.
    if (value == 'settings' || value == 'security') unawaited(checkFolder());
  }
  void setHistory(bool on) => change('history', on, () {
    history = on;
    trimHistory();
  });
  void setVisible(bool on) {
    pulse();
    if (on) {
      unawaited(startDiscovery());
    } else {
      iosResume = false;
      stopDiscovery();
    }
  }
  void flipLanguage() {
    final next = english ? 'pl' : 'en';
    change('language', next, () => language = next);
  }
  void finishWelcome(bool visible) {
    change('autoDiscover', visible, () {
      welcome = false;
      autoDiscover = visible;
    });
    unawaited(persist('language', language));
    unawaited(persist('onboarded', true));
    if (visible) unawaited(startDiscovery());
  }
  // Release the snapshot and tell the user why the queue stopped, even when
  // the list is scrolled.
  void stopOutgoing(String reason) {
    update(() => clearTransfer(status: reason));
    if (delivering) {
      stopEnded(reason);
    } else {
      error(reason);
    }
  }
  void recordTransfer(String name, int size, bool received) => record(name, size, received);
  Future<String?> chooseFolder(QueueConsent? grant) async {
    await checkFolder();
    return grant?.folder ?? await receiveFolder();
  }
  // The folder set for received files; null while none is set or it is gone.
  // (An iPhone has one of its own.)
  Future<String?> readyFolder() async {
    if (!hasReadyFolder) return null;
    await checkFolder();
    return folderMissing ? null : await receiveFolder();
  }
  bool get hasReadyFolder => onIphone || folderLabel.isNotEmpty;
  String stagingFolder(String chosen) => androidTransfers ? Directory.systemTemp.path : onIphone ? iosParts : chosen;
  Future<void> saveIncoming(IncomingFile buffer, Socket client, String name,
      Future<void> Function(String path, {bool marked}) saved) async {
    bool active() => mounted && identical(connection, client);
    final hash = incomingHash!, size = transferTotal;
    if (!androidTransfers) {
      final index = incomingIndex, count = incomingCount;
      await buffer.save(
        destination: Directory(destination!),
        name: name,
        expectedHash: hash,
        active: active,
        // On iPhone into the Flit folder itself, not a folder for each file.
        flat: onIphone,
        onSaved: (file) {
          if (onIphone) {
            // Together only with earlier files of the same group: another
            // device or a new group starts the list anew.
            final last = receivedLast;
            if (last == null || !identical(last.client, client) || last.count != count ||
                index <= last.index) {
              receivedPaths.clear();
            }
            receivedLast = (client: client, index: index, count: count);
            receivedPaths.add(file.path);
          }
          return saved(file.path);
        },
      );
      return;
    }
    final String? path;
    try {
      path = await buffer.saveWithPicker(
        name: name,
        expectedHash: hash,
        active: active,
        ask: folderMissing,
        keepWhenCancelled: peerResume && partials.enabled,
        // The one shown on the last screen.
        picture: lastIncoming,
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
    if (path != null) {
      // The system picker can outlive the session that opened it.
      await saved(path);
      return;
    }
    if (!active()) return;
    // The whole file is verified: keep it, so sending it again only checks
    // SHA-256 and opens the save dialog, without a new transfer.
    final root = buffer.stagingRoot;
    final kept = peerResume && partials.enabled && root != null ? await buffer.keep() : null;
    if (kept != null && root != null) {
      partials.keep(PartialRecord(hash: hash, size: size, name: name, path: kept,
          root: root.path, saved: DateTime.now().toUtc()));
      unawaited(cleanPartials());
    }
    incomingFile = null;
    disconnectConnection(reason: kept != null
        ? 'Anulowano zapis pliku. Wyślij go ponownie, aby zapisać bez ponownego przesyłania.'
        : 'Anulowano zapis pliku.');
  }

  void attachConnection(Socket client, {required bool initiator}) {
    connection = client;
    if (!initiator) sendOnConnect = null;
    // Keeps the session alive in the background and with the screen locked.
    unawaited(setTransferService(false));
    pulse();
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
    if (delivering) {
      notifyBackground('code');
    } else if (!initiator) {
      notifyBackground('connect');
    }
  }
  Future<void> connectPeer([String? direct]) async {
    final address = direct ?? peers[selectedPeer]?.$2;
    if (address == null || connecting || connection != null || socket == null) return;
    final generation = connectionGeneration;
    setState(() { connecting = true; connectionStatus = 'Łączenie…'; });
    try {
      await endedSessions.noticed(address);
      if (!mounted || generation != connectionGeneration) return;
      final client = await Socket.connect(address, 45874, timeout: const Duration(seconds: 5));
      if (!mounted || generation != connectionGeneration || socket == null) { client.destroy(); return; }
      attachConnection(client, initiator: true);
    } catch (e) {
      if (mounted && generation == connectionGeneration) {
        setState(() {
          networkLog('TCP → $address: $e');
          connectionStatus = 'Nie udało się połączyć. Otwórz Flit na drugim urządzeniu i sprawdź, czy oba są w tej samej sieci.';
        });
        if (!delivering) error(connectionStatus);
      }
    } finally {
      if (mounted && generation == connectionGeneration) {
        setState(() => connecting = false);
        // Put off while connecting; after a success the end of the session does it.
        if (iosResume && appVisible) unawaited(Future<void>(iosRestart));
      }
    }
  }
  // [parted]: see endSession.
  void disconnectConnection({String reason = 'Rozłączono', PeerLook? parted}) {
    final waitingForSave = transferPhase == 'awaiting';
    final notify = connection != null && transferPhase != 'done';
    if (notify) networkLog(translate(reason));
    endSession(parted);
    unawaited(setTransferService(false));
    if (mounted) {
      setState(() => connectionStatus = reason);
      if (notify && !delivering) {
        final message = translate(reason);
        final warning = tr('Plik mógł zostać zapisany. Sprawdź u odbiorcy przed ponowną wysyłką.',
            'The file may have been saved. Check with the recipient before resending.');
        error(waitingForSave ? '$message. $warning' : reason);
      }
    }
    stopEnded(reason);
    // The ports may be dead after a break in the background (ios_support.dart).
    if (iosResume && appVisible) unawaited(Future<void>(iosRestart));
  }
  void closeConnectionTransport() {
    endSession(partedFrom);
    connectionGeneration++;
    connecting = false;
    unawaited(setTransferService(false));
    connectionServer?.close();
    connectionServer = null;
    connectionStatus = 'Brak połączenia';
    stopEnded('Rozłączono');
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
      if (mounted && socket != null) setState(() { broadcastTargets = targets; networkLog('Broadcast: ${targets.join(", ")}'); });
    } catch (_) {
      if (mounted && socket != null) setState(() => networkLog('Nie udało się odczytać masek podsieci; używam ogólnego broadcastu.'));
    } finally { refreshingTargets = false; }
  }
  List<int> discoveryPacket(String kind) {
    final label = savedName.trim();
    return utf8.encode(jsonEncode({'protocol':'most-discovery-1','id':identity,'kind':kind,
      ...(shareModel ? profile : const PhoneProfile('')).packet(),
      'name':validDeviceLabel(label) ? label : 'Flit'}));
  }
  void sendDiscovery(RawDatagramSocket s, InternetAddress address, int port, String kind) {
    if (onIphone) {
      iosSend(kind, [address.address]);
      return;
    }
    if (s is DiscoveryPort && !s.takes(address.address)) return;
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
      final s = await openDiscovery(broadcast: !onIphone);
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
              final phone = PhoneProfile.parse(v);
              if (phone == null) { phones.remove(id); } else { phones[id] = phone; }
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
      unawaited(setTransferService(false));
    } catch (e) {
      if (mounted) {
        stopDiscovery();
        setState(() {
          discoveryStatus = udpProblem(e, 'Nie udało się uruchomić UDP ($stage)');
          networkLog('UDP $stage: $e');
        });
      }
    } finally {
      if (mounted) {
        setState(() => starting = false);
        // The app was away during the start (ios_support.dart).
        if (iosResume && appVisible) unawaited(iosRestart());
      }
    }
  }
  String udpProblem(Object e, String other) => !portInUse(e) ? other
    : onIphone ? 'Port wykrywania jest zajęty. Zamknij Flit na liście aplikacji i otwórz ponownie.'
    : 'Port wykrywania jest zajęty przez poprzednie uruchomienie Flit. Zamknij Flit przyciskiem Wstecz i otwórz ponownie.';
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
    phones.removeWhere((id, _) => !peers.containsKey(id));
    if (!peers.containsKey(selectedPeer)) selectedPeer = null;
    return peers.length != before;
  }

  void forgetPeer(String id) {
    peers.remove(id);
    phones.remove(id);
    if (selectedPeer == id) selectedPeer = null;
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

  void stopDiscovery({bool quiet = false}) {
    if (!quiet) sayGoodbye();
    _knownAddresses = null;
    noAddress = false;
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
    setState(() { peers.clear(); phones.clear(); selectedPeer = null; discoveryStatus = 'Wyłączone'; });
  }
  bool picking = false, dragging = false;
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
      // The host name of an iPhone says nothing.
      savedName = prefs.getString('deviceName') ??
          (onIphone && hardwareModel.isNotEmpty ? hardwareModel : Platform.localHostname);
      name.text = savedName;
      appearance = prefs.getString('appearance') ?? 'dark';
      // A new installation follows the phone; one from before 0.3.32 keeps
      // the Polish it started with.
      final fresh = widget.live && !(prefs.getBool('onboarded') ?? false);
      language = prefs.getString('language') ?? (fresh ? 'auto' : 'pl');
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
      if (widget.live && (androidTransfers || onIphone)) {
        unawaited(removeOrphanParts(onIphone ? Directory(iosParts) : Directory.systemTemp, partials)
            .catchError((Object _) => 0));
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
      if (onIphone) {
        await importShared();
      } else if (Platform.isAndroid) {
        try {
          folderLabel = await androidChannel.invokeMethod<String>('folderLabel') ?? '';
          await importShared();
        } catch (_) { /* Optional platform integration. */ }
      }
      await Future<void>.delayed(const Duration(milliseconds: 650));
    }
    if (!mounted) return;
    setState(() => booting = false);
    if (widget.live && Platform.isAndroid) unawaited(pickFromTile());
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
    bar.clearSnackBars(); // also those that wait: this one is newer
    bar.showSnackBar(mostToast(context, translate(message), look: look));
  }
  void hideMessage() => ScaffoldMessenger.of(context).clearSnackBars();
  void addFiles(List<PlatformFile> incoming) {
    if (!mounted) return;
    // Large files start hashing now, while a device is chosen and verified.
    for (final file in incoming) {
      FileHashes.warm(file.path, file.size);
      if (ownsCopies && file.path != null) copies.add(file.path!);
    }
    setState(() => addToList(files, incoming, moving: batch));
  }
  // [more]: during a transfer, for the next one.
  Future<void> pick({bool more = false}) async {
    if (picking || (!more && transferPhase != 'idle')) return;
    if (onIphone) return iosPick(photos: false);
    setState(() => picking = true);
    try {
      final result = await FilePicker.platform.pickFiles(allowMultiple: true, withData: false, withReadStream: Platform.isAndroid);
      if (result != null) addFiles(result.files);
    } catch (_) { if (mounted) error('Nie udało się wybrać plików.'); }
    finally { if (mounted) setState(() => picking = false); }
  }
  @override
  Widget build(BuildContext context) => _Mobile(this).screen();
}
