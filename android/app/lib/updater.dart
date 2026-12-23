part of 'main.dart';

// Development updates are published as pre-releases of the public
// MOST-Project repository (until 0.1.28 / 0.3.30: MOST-Website). MOST asks GitHub for the release list only when
// the user checks for updates or enables the startup check. Android installs
// an update only if the APK carries the same signing key as this app.
const updateFeed = 'https://api.github.com/repos/3mmajestic/MOST-Project/releases?per_page=30';
const updateDownloads = 'https://github.com/3mmajestic/MOST-Project/releases/download/';
const maxUpdateBytes = 300 * 1024 * 1024;
final _updateTag = RegExp(r'^android-(\d{1,3}\.\d{1,3}\.\d{1,3}(?:-[a-z0-9]{1,12})?)-b(\d{1,9})$');

class UpdateRelease {
  const UpdateRelease({required this.version, required this.build, required this.tag,
    required this.apk, required this.checksum, required this.size});
  final String version, tag;
  final int build, size;
  final Uri apk, checksum;
}

// Picks the newest release with a higher build number, from GitHub's
// release list. Anything unexpected is skipped rather than trusted.
UpdateRelease? pickUpdate(Object? releases, int currentBuild) {
  if (releases is! List) return null;
  UpdateRelease? best;
  for (final item in releases) {
    if (item is! Map || item['draft'] == true) continue;
    final tag = item['tag_name'];
    if (tag is! String) continue;
    final match = _updateTag.firstMatch(tag);
    if (match == null) continue;
    final version = match.group(1)!;
    final build = int.parse(match.group(2)!);
    if (build <= currentBuild || (best != null && build <= best.build)) continue;
    final assets = item['assets'];
    if (assets is! List) continue;
    final apkName = 'MOST-Android-$version-b$build.apk';
    Uri? apk, checksum;
    int size = 0;
    for (final asset in assets) {
      if (asset is! Map) continue;
      final name = asset['name'], url = asset['browser_download_url'];
      if (name is! String || url is! String || url != '$updateDownloads$tag/$name') continue;
      if (name == apkName && asset['size'] is int) {
        size = asset['size'] as int;
        apk = Uri.parse(url);
      } else if (name == '$apkName.sha256') {
        checksum = Uri.parse(url);
      }
    }
    if (apk == null || checksum == null || size <= 0 || size > maxUpdateBytes) continue;
    best = UpdateRelease(version: version, build: build, tag: tag, apk: apk, checksum: checksum, size: size);
  }
  return best;
}

// Accepts the sha256sum format ("hex" or "hex  name") and returns Base64,
// the encoding FileDigest produces.
String? parseChecksum(String text) {
  final hex = text.trim().split(RegExp(r'\s+')).first.toLowerCase();
  if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(hex)) return null;
  return base64Encode([for (var i = 0; i < 64; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)]);
}

enum UpdatePhase { idle, checking, current, available, downloading, installing, confirm, failed }

class UpdateController extends ChangeNotifier {
  UpdatePhase phase = UpdatePhase.idle;
  UpdateRelease? release;
  int received = 0, installed = 0;
  String problem = '', detail = '';

  bool get busy => phase == UpdatePhase.checking || phase == UpdatePhase.downloading ||
      phase == UpdatePhase.installing;

  bool _disposed = false;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _set(UpdatePhase next, {String problem = '', String detail = ''}) {
    phase = next;
    this.problem = problem;
    this.detail = detail;
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<List<int>> _get(HttpClient client, Uri uri, int limit) async {
    final request = await client.getUrl(uri);
    if (uri.host == 'api.github.com') request.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
    final response = await request.close();
    if (response.statusCode != 200) throw HttpException('HTTP ${response.statusCode}', uri: uri);
    final body = BytesBuilder(copy: false);
    await for (final part in response) {
      body.add(part);
      if (body.length > limit) throw const FormatException('Response too large');
    }
    return body.takeBytes();
  }

  HttpClient _client() => HttpClient()
    ..connectionTimeout = const Duration(seconds: 15)
    ..userAgent = 'MOST-Android/$appVersion';

  Future<bool> check() async {
    if (busy) return false;
    _set(UpdatePhase.checking);
    final client = _client();
    try {
      final build = await androidChannel.invokeMethod<int>('appBuild') ?? 0;
      installed = build;
      final list = jsonDecode(utf8.decode(await _get(client, Uri.parse(updateFeed), 1 << 20)));
      release = pickUpdate(list, build);
      _set(release == null ? UpdatePhase.current : UpdatePhase.available);
      return release != null;
    } catch (_) {
      _set(UpdatePhase.failed, problem: 'check');
      return false;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> install() async {
    final target = release;
    if (target == null || busy) return;
    received = 0;
    _set(UpdatePhase.downloading);
    final client = _client();
    final folder = Directory('${Directory.systemTemp.path}${Platform.pathSeparator}most-update');
    try {
      final expected = parseChecksum(utf8.decode(await _get(client, target.checksum, 4096)));
      if (expected == null) throw const FormatException('Invalid checksum');
      if (await folder.exists()) await folder.delete(recursive: true);
      await folder.create(recursive: true);
      final file = File('${folder.path}${Platform.pathSeparator}MOST-${target.build}.apk');
      final request = await client.getUrl(target.apk);
      final response = await request.close();
      if (response.statusCode != 200) throw HttpException('HTTP ${response.statusCode}');
      final digest = FileDigest(size: target.size);
      final sink = file.openWrite();
      var lastNotice = 0;
      try {
        await for (final part in response) {
          received += part.length;
          if (received > target.size) throw const FormatException('Unexpected size');
          sink.add(part);
          await digest.add(part);
          if (received - lastNotice >= 1 << 20) {
            lastNotice = received;
            _notify();
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      if (received != target.size) throw const FormatException('Unexpected size');
      if (await digest.base64() != expected) throw const FormatException('Checksum mismatch');
      securityLog.add(SecurityLevel.ok, 'Aktualizacja ${target.version}: SHA-256 zgodna; Android sprawdzi klucz podpisu',
          'Update ${target.version}: SHA-256 matches; Android checks the signing key');
      _set(UpdatePhase.installing);
      await androidChannel.invokeMethod<void>('installUpdate', {'path': file.path});
    } on PlatformException catch (error) {
      _set(UpdatePhase.failed, problem: error.code == 'UPDATE_PERMISSION' ? 'permission' : 'install',
        detail: error.code);
    } on FormatException catch (error) {
      if (error.message == 'Checksum mismatch') {
        securityLog.add(SecurityLevel.blocked, 'Odrzucono aktualizację: niezgodna suma SHA-256',
            'Update rejected: SHA-256 did not match');
      }
      _set(UpdatePhase.failed, problem: error.message == 'Checksum mismatch' ? 'checksum' : 'download',
        detail: error.message);
    } catch (error) {
      _set(UpdatePhase.failed, problem: 'download', detail: error.runtimeType.toString());
    } finally {
      client.close(force: true);
    }
  }

  // Reported by the Android installer through MainActivity.
  void nativeStatus(Object? status) {
    switch (status) {
      case 'confirm':
        _set(UpdatePhase.confirm);
      case 'aborted':
        _set(UpdatePhase.available);
      case 'success':
        _set(UpdatePhase.current);
      default:
        _set(UpdatePhase.failed, problem: 'install', detail: '$status');
    }
  }
}

extension _Updates on MostHomeState {
  Future<void> startupUpdateCheck() async {
    if (!await updates.check() || !mounted) return;
    final next = updates.release!;
    ScaffoldMessenger.of(context).showSnackBar(mostToast(context,
      tr('Dostępna aktualizacja ${next.version}', 'Update ${next.version} is available'),
      look: look, kind: ToastKind.info,
      actionLabel: tr('Ustawienia', 'Settings'), onAction: () => openPage('settings')));
  }

  String updateText(UpdateController u) {
    final next = u.release;
    final size = next == null ? '' : sizeLabel(next.size);
    final label = next == null ? '' : '${next.version} (build ${next.build})';
    return switch (u.phase) {
      UpdatePhase.idle => tr('Wersje testowe z GitHuba (MOST-Project).', 'Test builds from GitHub (MOST-Project).'),
      UpdatePhase.checking => tr('Sprawdzanie…', 'Checking…'),
      UpdatePhase.current => tr('Masz najnowszą wersję.', 'You have the latest version.'),
      UpdatePhase.available => tr('Dostępna $label · $size', '$label is available · $size'),
      UpdatePhase.downloading => '${tr('Pobieranie', 'Downloading')} ${sizeLabel(u.received)} / $size',
      UpdatePhase.installing => tr('Otwieranie instalatora Androida…', 'Opening the Android installer…'),
      UpdatePhase.confirm => tr('Potwierdź instalację w oknie systemowym.', 'Confirm the installation in the system dialog.'),
      UpdatePhase.failed => switch (u.problem) {
        'permission' => tr('Zezwól Flit na instalowanie aplikacji w ustawieniach, które się otworzyły, i spróbuj ponownie.',
          'Allow Flit to install apps in the settings that opened, then try again.'),
        'checksum' => tr('Pobrany plik jest uszkodzony (niezgodna suma SHA-256). Nic nie zainstalowano.',
          'The download is damaged (SHA-256 mismatch). Nothing was installed.'),
        'install' => tr('Instalacja nie powiodła się.', 'Installation failed.'),
        'check' => tr('Nie udało się sprawdzić aktualizacji. Sprawdź połączenie z internetem.',
          'Could not check for updates. Check your internet connection.'),
        _ => tr('Nie udało się pobrać aktualizacji.', 'Could not download the update.'),
      },
    };
  }

  Widget updatesCard() => card([ListenableBuilder(listenable: updates, builder: (context, _) {
    final u = updates;
    final next = u.release;
    final canInstall = next != null && !u.busy &&
        (u.phase == UpdatePhase.available || u.phase == UpdatePhase.confirm || u.phase == UpdatePhase.failed);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      cardTitle(tr('Aktualizacje', 'Updates')),
      Text('${tr('Zainstalowana', 'Installed')}: $appVersion${u.installed > 0 ? ' (build ${u.installed})' : ''}',
        style: TextStyle(color: look.muted)),
      const SizedBox(height: 10),
      Text(updateText(u), style: const TextStyle(height: 1.35)),
      if (u.phase == UpdatePhase.failed && u.detail.isNotEmpty) ...[
        const SizedBox(height: 4),
        SelectableText('${tr('Kod', 'Code')}: ${u.detail}', style: TextStyle(color: look.muted, fontSize: 13)),
      ],
      if (u.phase == UpdatePhase.downloading && next != null) ...[
        const SizedBox(height: 10),
        LinearProgressIndicator(value: next.size == 0 ? null : u.received / next.size),
      ],
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        if (canInstall)
          FilledButton(onPressed: () { pulse(); unawaited(u.install()); },
            child: Text(tr('Pobierz i zainstaluj', 'Download and install'))),
        OutlinedButton(onPressed: u.busy ? null : () { pulse(); unawaited(u.check()); },
          child: Text(tr('Sprawdź aktualizacje', 'Check for updates'))),
      ]),
      const SizedBox(height: 8),
      toggle(tr('Sprawdzaj przy uruchomieniu', 'Check on startup'), updateCheck,
        (v) => change('updateCheck', v, () => updateCheck = v),
        hint: tr('Łączy się tylko z api.github.com. Flit nie wysyła przy tym danych o urządzeniu ani plikach.',
          'Contacts only api.github.com. Flit sends no device or file data.')),
    ]);
  })]);
}
