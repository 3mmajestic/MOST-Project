part of 'main.dart';

// Everything only the Linux app needs. It is the app of windows/ with its own
// native window (MOST-Project/linux). The other files call this one behind
// Platform.isLinux or linuxApp, so Windows keeps its own paths.

// Numbers of the Linux app. CI builds and publishes with them.
const linuxVersion = '0.4.0-beta';
const linuxBuild = 5;

// Shows the Linux screens in tests, where the app is not live.
@visibleForTesting
bool linuxScreens = false;

const linuxChangelog = <ChangeEntry>[
  ChangeEntry('0.4.0-beta', '26.12.2026', [
    ('Flit przechodzi z wersji „dev” do bety. To nadal wersja do testów, bez niezależnego audytu bezpieczeństwa.',
      'Flit moves from “dev” versions to a beta. It is still a version for testing, without an independent security audit.'),
    ('Windows, Android i Linux mają teraz ten sam numer wersji.',
      'Windows, Android and Linux now have the same version number.'),
    ('Szyfrowanie i sposób przesyłania się nie zmieniły, więc Flit łączy się też z ostatnimi wersjami „dev”.',
      'The encryption and the way files are sent have not changed, so Flit also connects to the latest “dev” versions.'),
  ]),
  ChangeEntry('0.1.3-dev', '25.12.2026', [
    ('Wysyłanie do kilku urządzeń: zaznacz kółko na każdym z nich, a te same pliki i tekst pójdą do nich po kolei. Flit za każdym razem sprawdza klucz albo prosi o porównanie kodu. „Ponów nieudane” wysyła jeszcze raz tylko tam, gdzie nie ma potwierdzenia, że wszystko doszło. Odbiorcy nie muszą mieć nowej wersji.',
      'Sending to several devices: select the circle on each of them, and the same files and text go to them one after another. Flit checks the key or asks you to compare the code every time. “Try the rest again” sends only where there is no confirmation that everything arrived. The recipients do not need the new version.'),
    ('Flit zostaje widoczny, gdy sieć na chwilę zniknie, i sam wraca do szukania urządzeń. Szuka ich też bez routera, na przykład gdy dwa komputery łączy kabel. Zanik sieci nie kończy się już komunikatem „Błąd UDP”.',
      'Flit stays visible when the network disappears for a moment and goes back to looking for devices by itself. It also looks for them without a router, for example when a cable connects two computers. Losing the network no longer ends with “UDP error”.'),
    ('Gdy wybierzesz z listy urządzenie, a inne ma tę samą nazwę, Flit prosi o porównanie kodu przy każdym nowym połączeniu, także gdy wysyłasz tylko do jednego. Po zmianie nazwy zaufanego urządzenia pyta raz i zapamiętuje nową, jeśli zostawisz zaznaczone „Zapamiętaj to urządzenie”. Nadaj urządzeniom różne nazwy albo usuń stary wpis (Ustawienia → Bezpieczeństwo → Zaufane urządzenia), a przestanie pytać.',
      'When you pick a device from the list and another one has the same name, Flit asks you to compare the code on every new connection, also when you send to a single one. After a trusted device gets a new name it asks once and remembers it if “Remember this device” stays selected. Give the devices different names or remove the old entry (Settings → Security → Trusted devices), and it stops asking.'),
    ('Ekran „Odebrane!” nie znika już, gdy nadawca się rozłączy.',
      'The “Received!” screen no longer disappears when the sender disconnects.'),
    ('Naprawione: gdy druga osoba potwierdziła kod pierwsza, wybrane pliki i tekst czekały na liście zamiast ruszyć.',
      'Fixed: when the other person confirmed the code first, the chosen files and text stayed on the list instead of going.'),
  ]),
  ChangeEntry('0.1.2-dev', '24.12.2026', [
    ('Ctrl+V: skopiuj pliki w menedżerze plików albo zrób zrzut ekranu do schowka i wklej je do Flita. Na ekranie połączonego urządzenia pliki idą od razu do niego. Skopiowany tekst trafi do okna „Wyślij tekst”. Nic nie wyjdzie, dopóki nie potwierdzisz.',
      'Ctrl+V: copy files in the file manager or take a screenshot to the clipboard and paste them into Flit. On the screen of a connected device the files go to it right away. Copied text goes into the “Send text” window. Nothing is sent until you confirm.'),
    ('Miniatury zdjęć na liście do wysłania i po odebraniu zdjęcia. Flit robi je tylko w pamięci, a samego pliku nie zmienia.',
      'Photo previews on the list to send and after a photo arrives. Flit makes them in memory only and does not change the file.'),
    ('Odbiór bez pytania od Twoich zaufanych urządzeń. Włączasz go osobno przy każdym: Ustawienia → Bezpieczeństwo → Zaufane urządzenia. O programy, skrypty i inne pliki, które mogą coś uruchomić, Flit i tak zapyta. Rozpoznaje je po nazwie.',
      'Receiving without asking from your trusted devices. You turn it on for each one separately: Settings → Security → Trusted devices. Flit still asks about programs, scripts and other files that can run something. It recognises them by their name.'),
    ('Więcej rodzajów plików wymaga osobnego „Odbierz”, bo mogą coś uruchomić, na przykład programy dla Linuksa i skrypty popularnych programów.',
      'More kinds of files need an “Accept” of their own because they can run something, for example programs for Linux and scripts of popular programs.'),
  ]),
  ChangeEntry('0.1.1-dev', '24.12.2026', [
    ('Archiwum TAR.GZ rozpakowuje się do folderu „flit-transfer”, a nie „Flit”. Program nie zmiesza się z folderem na odebrane pliki, jeśli też nazywa się „Flit”.',
      'The TAR.GZ archive unpacks to the folder “flit-transfer” instead of “Flit”. The program does not mix with your folder for received files if that one is called “Flit” too.'),
  ]),
  ChangeEntry('0.1.0-dev', '24.12.2026', [
    ('Pierwsza wersja testowa dla Linuksa. Ma te same ekrany, szyfrowanie i protokół co wersja dla Windows, więc łączy się z komputerami i telefonami, które już mają Flit.',
      'The first test version for Linux. It has the same screens, encryption and protocol as the Windows version, so it connects to the computers and phones that already have Flit.'),
    ('Klucz urządzenia jest zaszyfrowany, a hasło do niego leży w pęku kluczy systemu.',
      'The device key is encrypted, and what opens it is kept in the system keyring.'),
    ('Ikona w zasobniku i powiadomienia bez nazw plików. Włączysz je w Ustawieniach.',
      'A tray icon and notifications without file names. Turn them on in Settings.'),
    ('Flit na Linuksie nie instaluje aktualizacji sam: pokazuje, że jest nowa wersja, i otwiera stronę pobierania.',
      'Flit for Linux does not install updates by itself: it shows that there is a new version and opens the download page.'),
  ]),
];
const linuxNext = <NewsLine>[
  ('Poprawki po testach na różnych dystrybucjach i pulpitach', 'Fixes after tests on different distributions and desktops'),
];

final _libc = ffi.DynamicLibrary.process();

String _xdg(String variable, String fallback) {
  final value = Platform.environment[variable] ?? '';
  return value.startsWith('/') ? value : '${Platform.environment['HOME'] ?? Directory.systemTemp.path}/$fallback';
}

// The same folder shared_preferences uses, so settings and lock stay together.
Directory get linuxDataFolder => Directory('${_xdg('XDG_DATA_HOME', '.local/share')}/most');
// Not /tmp: another account could prepare a folder with a known name there.
Directory get linuxCacheFolder => Directory('${_xdg('XDG_CACHE_HOME', '.cache')}/most');

// A folder and its files stay closed to other accounts on this computer.
Future<void> makePrivate(Directory folder) async {
  await folder.create(recursive: true);
  final chmod = _libc.lookupFunction<ffi.Int32 Function(ffi.Pointer<Utf8>, ffi.Uint32),
      int Function(ffi.Pointer<Utf8>, int)>('chmod');
  final ok = using((arena) => chmod(folder.path.toNativeUtf8(allocator: arena), 0x1c0 /* 0700 */));
  if (ok != 0) throw FileSystemException('chmod', folder.path);
}

String linuxStartupError(bool running, String locale) {
  final polish = locale.toLowerCase().split(RegExp('[-_.]')).first == 'pl';
  if (running) {
    return polish ? 'Flit jest już uruchomiony. Sprawdź otwarte okna i ikonę w zasobniku.'
        : 'Flit is already running. Check the open windows and the tray icon.';
  }
  return polish
      ? 'Nie udało się uruchomić Flit. Sprawdź dostęp do folderu ${linuxDataFolder.path} i spróbuj ponownie.'
      : 'Flit could not start. Check access to ${linuxDataFolder.path} and try again.';
}

// One running copy per account. The runner already hands a second start over
// to the first window; this lock also holds when there is no session bus.
// Returns null when the app may start, otherwise the message to show.
Future<String?> linuxLock() async {
  try {
    await makePrivate(linuxDataFolder);
    instanceLock = await File('${linuxDataFolder.path}/instance.lock').open(mode: FileMode.append);
    await instanceLock!.lock(FileLock.exclusive, 0, 1);
    return null;
  } catch (error) {
    final code = error is FileSystemException ? error.osError?.errorCode : null;
    // EAGAIN and EACCES: another process holds the lock.
    return linuxStartupError(code == 11 || code == 13 && instanceLock != null, Platform.localeName);
  }
}

class LinuxStartupError extends StatelessWidget {
  const LinuxStartupError(this.message, {super.key});
  final String message;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData.dark(),
    home: Scaffold(body: Center(child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(message, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18)),
        const SizedBox(height: 24),
        FilledButton(onPressed: () => exit(1), child: const Text('OK')),
      ]),
    ))),
  );
}

// Broadcast addresses of the directly connected IPv4 networks, from the text
// of /proc/net/route (addresses are little-endian hex).
Set<String> routeBroadcasts(String table) {
  final targets = <String>{};
  int reversed(int v) => (v & 0xff) << 24 | (v & 0xff00) << 8 | (v >> 8) & 0xff00 | (v >> 24) & 0xff;
  for (final line in const LineSplitter().convert(table).skip(1)) {
    final cells = line.trim().split(RegExp(r'\s+'));
    if (cells.length < 8 || cells[0] == 'lo') continue;
    final network = int.tryParse(cells[1], radix: 16), gateway = int.tryParse(cells[2], radix: 16);
    final flags = int.tryParse(cells[3], radix: 16), rawMask = int.tryParse(cells[7], radix: 16);
    if (network == null || gateway != 0 || flags == null || flags & 1 == 0 || rawMask == null) continue;
    final mask = reversed(rawMask);
    // /1 to /30, like on Windows. Link-local 169.254.x.x is often a stray route.
    if (mask == 0 || mask >= 0xfffffffe) continue;
    final broadcast = reversed(network) | (~mask & 0xffffffff);
    targets.add([for (var shift = 24; shift >= 0; shift -= 8) broadcast >> shift & 255].join('.'));
  }
  return targets;
}

// Free bytes for this account on the volume of [path], from statvfs.
int? linuxFreeSpace(String path) {
  if (ffi.sizeOf<ffi.Long>() != 8) return null;
  try {
    final statvfs = _libc.lookupFunction<ffi.Int32 Function(ffi.Pointer<Utf8>, ffi.Pointer<ffi.Uint64>),
        int Function(ffi.Pointer<Utf8>, ffi.Pointer<ffi.Uint64>)>('statvfs');
    return using((arena) {
      final info = arena<ffi.Uint64>(64); // struct statvfs is 112 bytes
      if (statvfs(path.toNativeUtf8(allocator: arena), info) != 0) return null;
      return info[1] * info[4]; // f_frsize * f_bavail
    });
  } catch (_) {
    return null;
  }
}

// Opens a local folder or a fixed page of the project in the default program.
// Never a name or address received from another device.
Future<void> linuxOpen(String target) =>
    Process.start('/usr/bin/xdg-open', [target], mode: ProcessStartMode.detached);

// Packs a folder with Python's zipfile, which every Mint and Ubuntu desktop
// has. The paths are separate arguments, never part of a command line. Links
// are skipped (nothing outside the folder), empty folders are kept. Flit's
// own ZIPs are skipped too: the home folder would otherwise pack itself.
const _linuxPackScript = r'''
import os, stat, sys, zipfile
source, target, base, packs = sys.argv[1:5]
packs = os.stat(packs)
def add(path, prefix):
    entries = sorted(os.scandir(path), key=lambda e: e.name)
    if not entries:
        out.writestr(zipfile.ZipInfo(prefix + '/'), b'')
    for entry in entries:
        info = entry.stat(follow_symlinks=False)
        if os.path.samestat(info, packs): continue
        mode = info.st_mode
        name = prefix + '/' + entry.name
        if stat.S_ISDIR(mode): add(entry.path, name)
        elif stat.S_ISREG(mode): out.write(entry.path, name)
with zipfile.ZipFile(target, 'x', zipfile.ZIP_DEFLATED, compresslevel=1, strict_timestamps=False) as out:
    add(source, base)
''';

Future<File> linuxPackFolder(String folder) async {
  final source = Directory(folder);
  if (!await source.exists()) throw const FileSystemException('No folder');
  await makePrivate(linuxCacheFolder);
  await folderPackRoot.create(recursive: true);
  final packs = await folderPackRoot.resolveSymbolicLinks(), real = await source.resolveSymbolicLinks();
  if (real == packs || real.startsWith('$packs/')) throw const FileSystemException('A folder of Flit itself');
  final work = await folderPackRoot.createTemp('pack-');
  final name = folderZipName(folder);
  final target = File('${work.path}/$name');
  var code = -1;
  try {
    final result = await Process.run('/usr/bin/python3', ['-I', '-c', _linuxPackScript,
      source.absolute.path, target.path, name.substring(0, name.length - 4),
      folderPackRoot.path]);
    code = result.exitCode;
  } on ProcessException {
    // No Python: reported below like any other failure.
  }
  if (code != 0 || !await target.exists()) {
    try {
      await work.delete(recursive: true);
    } catch (_) {
      // Removed at the next start anyway.
    }
    throw FileSystemException('Packing failed ($code)');
  }
  return target;
}

// The identity key sealed with a random key kept in the system keyring
// (GNOME Keyring or KWallet through libsecret). The keyring is opened by
// logging in to this account; a copy of Flit's settings alone is useless.
class KeyringVault implements SeedVault {
  const KeyringVault();
  static final _cipher = AesGcm.with256bits();
  static final _bound = utf8.encode('MOST-identity-v1');
  // The system may ask for the keyring password first.
  static const _patience = Duration(seconds: 90);

  @override
  String get name => polishLocale ? 'pęk kluczy systemu' : 'the system keyring';
  static bool get polishLocale => Platform.localeName.toLowerCase().startsWith('pl');

  @override
  Future<String?> seal(List<int> seed) async {
    var key = await Isolate.run(_readKey).timeout(_patience);
    if (key == null) {
      final random = Random.secure();
      final fresh = base64Encode(List<int>.generate(32, (_) => random.nextInt(256)));
      await Isolate.run(() => _writeKey(fresh)).timeout(_patience);
      key = await Isolate.run(_readKey).timeout(_patience);
      if (key != fresh) return null;
    }
    final box = await _cipher.encrypt(seed, secretKey: SecretKey(base64Decode(key!)), aad: _bound);
    return base64Encode(box.concatenation());
  }

  @override
  Future<List<int>?> open(String sealed) async {
    final SecretBox box;
    try {
      box = SecretBox.fromConcatenation(base64Decode(sealed), nonceLength: 12, macLength: 16);
    } catch (_) {
      return null;
    }
    // Throws when the keyring cannot be read now, null when it has no key.
    final key = await Isolate.run(_readKey).timeout(_patience);
    if (key == null) return null;
    try {
      return await _cipher.decrypt(box, secretKey: SecretKey(base64Decode(key)), aad: _bound);
    } catch (_) {
      return null;
    }
  }

  static T _call<T>(T Function(ffi.DynamicLibrary secret, ffi.Allocator arena, ffi.Pointer<ffi.Void> schema,
      ffi.Pointer<ffi.Void> attributes, void Function(ffi.Pointer<ffi.Pointer<ffi.Void>> error) check) body) {
    final secret = ffi.DynamicLibrary.open('libsecret-1.so.0');
    final glib = ffi.DynamicLibrary.open('libglib-2.0.so.0');
    return using((arena) {
      ffi.Pointer<ffi.Void> text(String value) => value.toNativeUtf8(allocator: arena).cast();
      // SecretSchema: name, flags, then pairs of attribute name and type
      // (0 = string), ended by an empty pair. The arena is zeroed.
      final schema = arena<ffi.Uint64>(128);
      schema[0] = text('pl.majestic.most.identity').address;
      schema[2] = text('application').address;
      schema[4] = text('purpose').address;
      final table = glib.lookupFunction<
          ffi.Pointer<ffi.Void> Function(ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Void>),
          ffi.Pointer<ffi.Void> Function(ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Void>)>('g_hash_table_new')(
          glib.lookup<ffi.Void>('g_str_hash'), glib.lookup<ffi.Void>('g_str_equal'));
      final insert = glib.lookupFunction<
          ffi.Int32 Function(ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Void>),
          int Function(ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Void>)>('g_hash_table_insert');
      insert(table, text('application'), text('pl.majestic.most'));
      insert(table, text('purpose'), text('identity-key'));
      try {
        return body(secret, arena, schema.cast(), table, (error) {
          if (error.value == ffi.nullptr) return;
          glib.lookupFunction<ffi.Void Function(ffi.Pointer<ffi.Void>), void Function(ffi.Pointer<ffi.Void>)>(
              'g_error_free')(error.value);
          throw StateError('Keyring unavailable');
        });
      } finally {
        glib.lookupFunction<ffi.Void Function(ffi.Pointer<ffi.Void>), void Function(ffi.Pointer<ffi.Void>)>(
            'g_hash_table_unref')(table);
      }
    });
  }

  // The key, or null when the keyring surely has none. Throws when it has
  // one that cannot be read now (locked, or the question was dismissed).
  static String? _readKey() => _call((secret, arena, schema, attributes, check) {
    final error = arena<ffi.Pointer<ffi.Void>>();
    final value = secret.lookupFunction<
        ffi.Pointer<Utf8> Function(ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Pointer<ffi.Void>>),
        ffi.Pointer<Utf8> Function(ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Pointer<ffi.Void>>)>(
        'secret_password_lookupv_sync')(schema, attributes, ffi.nullptr, error);
    check(error);
    if (value != ffi.nullptr) {
      final key = value.toDartString();
      secret.lookupFunction<ffi.Void Function(ffi.Pointer<Utf8>), void Function(ffi.Pointer<Utf8>)>(
          'secret_password_free')(value);
      if (base64Decode(key).length != 32) throw const FormatException('Keyring key');
      return key;
    }
    // 2 = SECRET_SEARCH_ALL, without unlocking: locked items are listed too.
    // The few bytes of a non-empty list are not freed; the caller throws.
    final found = secret.lookupFunction<
        ffi.Pointer<ffi.Void> Function(ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Void>, ffi.Int32, ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Pointer<ffi.Void>>),
        ffi.Pointer<ffi.Void> Function(ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Void>, int, ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Pointer<ffi.Void>>)>(
        'secret_password_searchv_sync')(schema, attributes, 2, ffi.nullptr, error);
    check(error);
    if (found != ffi.nullptr) throw StateError('Keyring locked');
    return null;
  });

  static void _writeKey(String key) => _call((secret, arena, schema, attributes, check) {
    final error = arena<ffi.Pointer<ffi.Void>>();
    final ok = secret.lookupFunction<
        ffi.Int32 Function(ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Void>, ffi.Pointer<Utf8>, ffi.Pointer<Utf8>, ffi.Pointer<Utf8>,
            ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Pointer<ffi.Void>>),
        int Function(ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Void>, ffi.Pointer<Utf8>, ffi.Pointer<Utf8>, ffi.Pointer<Utf8>,
            ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Pointer<ffi.Void>>)>('secret_password_storev_sync')(
        schema, attributes, ffi.nullptr /* the default collection */, 'Flit'.toNativeUtf8(allocator: arena),
        key.toNativeUtf8(allocator: arena), ffi.nullptr, error);
    check(error);
    if (ok == 0) throw StateError('Keyring refused');
  });
}

// Linux packages are installed by the user, so the app only tells that a newer
// one is published. It downloads nothing and opens a page with a fixed address.
const linuxDownloadPage = 'https://3mmajestic.github.io/MOST-Website/download/';
final _linuxTag = RegExp(r'^linux-(\d{1,3}\.\d{1,3}\.\d{1,3}(?:-[a-z0-9]{1,12})?)-b(\d{1,9})$');

typedef LinuxRelease = ({String version, int build});

// The newest Linux release above [currentBuild] in GitHub's list, once its
// .deb package is there. Anything unexpected is skipped.
LinuxRelease? pickLinuxRelease(Object? releases, int currentBuild) {
  if (releases is! List) return null;
  LinuxRelease? best;
  for (final item in releases) {
    if (item is! Map || item['draft'] == true) continue;
    final tag = item['tag_name'], assets = item['assets'];
    final match = tag is String ? _linuxTag.firstMatch(tag) : null;
    if (match == null || assets is! List) continue;
    final version = match.group(1)!, build = int.parse(match.group(2)!);
    if (build <= currentBuild || (best != null && build <= best.build)) continue;
    final package = '$updateDownloads$tag/MOST-Linux-$version-b$build-amd64.deb';
    if (assets.any((asset) => asset is Map && asset['browser_download_url'] == package)) {
      best = (version: version, build: build);
    }
  }
  return best;
}

extension LinuxUpdateCheck on UpdateController {
  Future<bool> checkLinux() async {
    if (busy) return false;
    _set(UpdatePhase.checking);
    final client = _client();
    try {
      final list = jsonDecode(utf8.decode(await _get(client, Uri.parse(updateFeed), 1 << 20)));
      linuxRelease = pickLinuxRelease(list, linuxBuild);
      _set(linuxRelease == null ? UpdatePhase.current : UpdatePhase.available);
      return linuxRelease != null;
    } catch (error) {
      _set(UpdatePhase.failed, problem: 'check', detail: error.runtimeType.toString());
      return false;
    } finally {
      client.close(force: true);
    }
  }
}

extension LinuxUpdateNotice on MostHomeState {
  Future<void> linuxStartupCheck() async {
    if (!updateCheck || !await updates.checkLinux() || !mounted) return;
    final version = updates.linuxRelease!.version;
    error(tr('Jest nowa wersja Flit: $version. Zobacz Ustawienia.', 'A new version of Flit is out: $version. See Settings.'));
  }

  Future<void> openDownloadPage() async {
    try {
      await linuxOpen(linuxDownloadPage);
    } catch (_) {
      error(tr('Nie udało się otworzyć przeglądarki.', 'Could not open the browser.'));
    }
  }

  Widget linuxUpdatesCard() => card([ListenableBuilder(listenable: updates, builder: (context, _) {
    final next = updates.linuxRelease;
    final text = switch (updates.phase) {
      UpdatePhase.checking => tr('Sprawdzanie…', 'Checking…'),
      UpdatePhase.current => tr('Masz najnowszą wersję.', 'You have the latest version.'),
      UpdatePhase.available when next != null => tr(
        'Jest nowa wersja: ${next.version} (build ${next.build}). Pobierz ją ze strony i zainstaluj tak jak poprzednią. Ustawienia zostaną.',
        'There is a new version: ${next.version} (build ${next.build}). Download it from the website and install it like the last one. Your settings stay.'),
      UpdatePhase.failed => tr('Nie udało się sprawdzić aktualizacji. Sprawdź połączenie z internetem.',
        'Could not check for updates. Check your internet connection.'),
      _ => tr('Flit pokaże, że jest nowa wersja. Instalujesz ją samodzielnie ze strony pobierania.',
        'Flit shows when there is a new version. You install it yourself from the download page.'),
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      cardTitle(tr('Aktualizacje', 'Updates')),
      Text('${tr('Zainstalowana', 'Installed')}: $ownVersion (build $ownBuild)', style: TextStyle(color: look.muted)),
      const SizedBox(height: 10),
      Text(text, style: const TextStyle(height: 1.35)),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        if (next != null) FilledButton(onPressed: () => unawaited(openDownloadPage()),
          child: Text(tr('Otwórz stronę pobierania', 'Open the download page'))),
        OutlinedButton(onPressed: updates.busy ? null : () => unawaited(updates.checkLinux()),
          child: Text(tr('Sprawdź aktualizacje', 'Check for updates'))),
      ]),
      const SizedBox(height: 8),
      toggle(tr('Sprawdzaj przy uruchomieniu', 'Check on startup'), updateCheck,
        (v) => preference('updateCheck', v, () => updateCheck = v),
        hint: tr('Łączy się tylko z api.github.com. Flit nie wysyła przy tym danych o urządzeniu ani plikach.',
          'Contacts only api.github.com. Flit sends no device or file data.')),
    ]);
  })]);
}
