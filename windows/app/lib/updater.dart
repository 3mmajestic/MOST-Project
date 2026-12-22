part of 'main.dart';

// Development updates are published as pre-releases of the public
// MOST-Website repository. Every package is signed in CI with the MOST
// upload key (RSA, PKCS#1 v1.5, SHA-256). The app installs a package only
// when the signature matches the public key below and the SHA-256 matches
// the published checksum. A signed release manifest (.release) binds the
// package to its version and build, so an older signed package can never be
// offered as a newer one. The check runs only on request or, if enabled,
// once at startup, and contacts only GitHub.
const updateFeed = 'https://api.github.com/repos/3mmajestic/MOST-Website/releases?per_page=30';
const updateDownloads = 'https://github.com/3mmajestic/MOST-Website/releases/download/';
const maxUpdateBytes = 300 * 1024 * 1024;
// SubjectPublicKeyInfo (DER, hex) of the update signing key. CI refuses to
// publish a package that this key cannot verify.
const updatePublicKey = '30820222300d06092a864886f70d01010105000382020f003082020a0282020100f9d8d3691e36b65d54882bf8154c0ff96fc0bafaba1fb954e5cffb8894edd52afe56d645e5547b5787bc794362dff3e76c8e6769a29400a6af2584c2294f426e3187fd8246f310d356dfc105b2e2f60aa73f8da86014d4ba6753ec44a45bc2dadf4e71457a2116172c164f08817e4375c74837c9365e3f859979ac3deb5cf229e50b76f2c208449962ed32f991fd9507cde63a8b17b636356428018e5536965a990e5282dc386d516df7a1cfd60fdf6b6013b7c6b641add55e87acc9086cc56513db5254afcdafbef48c0252b00aa1fdbb1de96783e1d34ba090fad974e8560e276596101e9597084b290389267dc29a4ac93b542969cef112203128ea726c0ffe1f516a6d1cc0ce420cdaf27545d100ab20a1d1e4b332068334e9bcb1db202869442a96d95b82bd704e9f9e33f7f2a1293f43716065ad6879430392daeea8f1a744a7b251d4877c2ccd160646d354d99d755c766d9de53ca3f9cdf78d26a31c6c9db8236b1c237553ac33a2521e95491033bb0e01b0b483f92c985d97198b4050098ba8c2df88e7395808228081ee1c0fdc82f5a1edda68eea83531006e1ef2b3b0bf7ead9a8d68d8299c4ad86d3c6c713d54234f0435f84bed418e46e944ff90d9f5295599c72472fb7ea1370ec6b154fa321aaeafd0f8d713d22c8cf054851fb018cb1a58672a249e4392266468cc4f226223c4de7827ee93f4b37d2414af0203010001';
final _updateTag = RegExp(r'^windows-(\d{1,3}\.\d{1,3}\.\d{1,3}(?:-[a-z0-9]{1,12})?)-b(\d{1,9})$');

class UpdateRelease {
  const UpdateRelease({required this.version, required this.build, required this.tag,
    required this.package, required this.checksum, required this.signature, required this.size,
    required this.manifest, required this.manifestSignature});
  final String version, tag;
  final int build, size;
  final Uri package, checksum, signature, manifest, manifestSignature;
}

// Checks the signed release manifest written by CI:
//   product=MOST-Windows, version, build, file and sha256 (hex).
// Returns the package SHA-256 in Base64, or null when anything differs.
String? checkReleaseManifest(String text, UpdateRelease release) {
  final values = <String, String>{};
  for (final line in const LineSplitter().convert(text)) {
    if (line.isEmpty) continue;
    final split = line.indexOf('=');
    if (split <= 0 || values.containsKey(line.substring(0, split))) return null;
    values[line.substring(0, split)] = line.substring(split + 1);
  }
  if (values.length != 5 || values['product'] != 'MOST-Windows' ||
      values['version'] != release.version || values['build'] != '${release.build}' ||
      values['file'] != updateZipName(release.version, release.build)) {
    return null;
  }
  return parseChecksum(values['sha256'] ?? '');
}

// Package name in a Windows release.
String updateZipName(String version, int build) => 'MOST-Windows-$version-b$build.zip';

// Picks the newest release with a higher build number from GitHub's list.
// Anything unexpected is skipped rather than trusted.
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
    final name = updateZipName(version, build);
    Uri? package, checksum, signature, manifest, manifestSignature;
    var size = 0;
    for (final asset in assets) {
      if (asset is! Map) continue;
      final file = asset['name'], url = asset['browser_download_url'];
      if (file is! String || url is! String || url != '$updateDownloads$tag/$file') continue;
      if (file == name && asset['size'] is int) {
        size = asset['size'] as int;
        package = Uri.parse(url);
      } else if (file == '$name.sha256') {
        checksum = Uri.parse(url);
      } else if (file == '$name.sig') {
        signature = Uri.parse(url);
      } else if (file == '$name.release') {
        manifest = Uri.parse(url);
      } else if (file == '$name.release.sig') {
        manifestSignature = Uri.parse(url);
      }
    }
    if (package == null || checksum == null || signature == null || manifest == null ||
        manifestSignature == null || size <= 0 || size > maxUpdateBytes) {
      continue;
    }
    best = UpdateRelease(version: version, build: build, tag: tag, package: package,
      checksum: checksum, signature: signature, size: size,
      manifest: manifest, manifestSignature: manifestSignature);
  }
  return best;
}

// Accepts the sha256sum format ("hex" or "hex  name") and returns Base64,
// the encoding FileDigest produces.
String? parseChecksum(String text) {
  final hex = text.trim().split(RegExp(r'\s+')).first.toLowerCase();
  if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(hex)) return null;
  return base64Encode(hexBytes(hex));
}

List<int> hexBytes(String hex) =>
    [for (var i = 0; i + 1 < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)];

Future<bool> verifyUpdateSignature(List<int> spki, List<int> signature, List<int> data) async {
  if (spki.isEmpty || signature.isEmpty) return false;
  try {
    final key = await native.RsassaPkcs1V15PublicKey.importSpkiKey(spki, native.Hash.sha256);
    return await key.verifyBytes(signature, data);
  } catch (_) {
    return false;
  }
}

// Replaces the files of a portable or unpacked MOST after it exits, then
// starts it again. The first line writes a marker, so MOST exits only when
// the script runs. Every file the package replaces is copied first; if the
// copy fails, the previous files come back. Data\, portable.flag and any
// file that is not in the package are never touched. update.log tells the
// next start what happened.
String updateScript() => r'''
param([int]$ProcessId, [string]$Package, [string]$Target, [string]$Exe, [switch]$NoStart)
$work = [System.IO.Path]::GetDirectoryName($Package)
$log = Join-Path $work 'update.log'
'started' | Set-Content -LiteralPath (Join-Path $work 'started') -Encoding ascii
$ErrorActionPreference = 'Stop'
$backup = Join-Path $work 'previous'
$replacing = $false
try {
  try { Wait-Process -Id $ProcessId -Timeout 60 -ErrorAction SilentlyContinue } catch {}
  Start-Sleep -Milliseconds 700
  $stage = Join-Path $work 'files'
  foreach ($old in @($stage, $backup)) {
    if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Recurse -Force }
  }
  # .NET directly: the Archive module breaks when PowerShell 7 modules leak
  # into Windows PowerShell through PSModulePath.
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  [System.IO.Compression.ZipFile]::ExtractToDirectory($Package, $stage)
  $stage = [System.IO.Path]::GetFullPath($stage).TrimEnd('\')
  if (-not (Test-Path -LiteralPath (Join-Path $stage $Exe))) { throw 'The package has no application file.' }
  $null = New-Item -ItemType Directory -Path $backup
  $saved = @()
  # .NET keeps the exact prefix it was given (short 8.3 names included),
  # so cutting it off always leaves the path inside the package.
  foreach ($file in [System.IO.Directory]::EnumerateFiles($stage, '*', 'AllDirectories')) {
    $relative = $file.Substring($stage.Length).TrimStart('\')
    $current = Join-Path $Target $relative
    if (Test-Path -LiteralPath $current -PathType Leaf) {
      $copy = Join-Path $backup $relative
      $null = New-Item -ItemType Directory -Path ([System.IO.Path]::GetDirectoryName($copy)) -Force
      Copy-Item -LiteralPath $current -Destination $copy -Force
      $saved += $relative
    }
  }
  $replacing = $true
  # /IS /IT: copy every file, even one with the same size and time.
  robocopy $stage $Target /E /IS /IT /R:10 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null
  if ($LASTEXITCODE -ge 8) { throw "Copy failed ($LASTEXITCODE)." }
  if (-not (Test-Path -LiteralPath (Join-Path $Target $Exe))) { throw 'The application file is missing after the copy.' }
  'ok' | Set-Content -LiteralPath $log -Encoding utf8
} catch {
  $problem = ($_ | Out-String)
  if ($replacing) {
    # Put back every saved file, one by one, retrying briefly.
    $missing = @()
    foreach ($relative in $saved) {
      $done = $false
      for ($attempt = 0; $attempt -lt 10 -and -not $done; $attempt++) {
        try {
          Copy-Item -LiteralPath (Join-Path $backup $relative) -Destination (Join-Path $Target $relative) -Force
          $done = $true
        } catch { Start-Sleep -Milliseconds 500 }
      }
      if (-not $done) { $missing += $relative }
    }
    $problem = "restored $($saved.Count - $missing.Count)/$($saved.Count) $($missing -join ', ')`r`n$problem"
  }
  try { $problem | Set-Content -LiteralPath $log -Encoding utf8 } catch {}
} finally {
  if (-not $NoStart) { Start-Process -FilePath (Join-Path $Target $Exe) -WorkingDirectory $Target }
}
''';

// A path that ends with a backslash (a drive root such as E:\) would
// escape the closing quote on the command line.
String _commandPath(String path) => path.endsWith(r'\') ? '$path.' : path;

// Starts the update script through WMI, so it is not a child of MOST and
// keeps running after MOST exits, even when MOST runs inside a job object.
// ShowWindow 0 keeps the PowerShell console hidden from the first moment.
String launcherScript({required String script, required int processId, required String package,
    required String target, required String exe, String? scope}) {
  String quoted(String value) => value.replaceAll("'", "''");
  final shell = '${Platform.environment['SystemRoot'] ?? r'C:\Windows'}\\System32\\WindowsPowerShell\\v1.0\\powershell.exe';
  final command = '"$shell" -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden '
      '-File "${_commandPath(script)}" -ProcessId $processId -Package "${_commandPath(package)}" '
      '-Target "${_commandPath(target)}" -Exe "$exe"${scope == null ? '' : ' -Scope $scope'}';
  return '''
\$startup = New-CimInstance -CimClass (Get-CimClass -ClassName Win32_ProcessStartup) -ClientOnly -Property @{ ShowWindow = [uint16]0 }
\$result = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = '${quoted(command)}'; ProcessStartupInformation = \$startup }
exit [int]\$result.ReturnValue
''';
}

final class _StartupInfo extends ffi.Struct {
  @ffi.Uint32()
  external int cb;
  external ffi.Pointer<Utf16> lpReserved;
  external ffi.Pointer<Utf16> lpDesktop;
  external ffi.Pointer<Utf16> lpTitle;
  @ffi.Uint32()
  external int dwX;
  @ffi.Uint32()
  external int dwY;
  @ffi.Uint32()
  external int dwXSize;
  @ffi.Uint32()
  external int dwYSize;
  @ffi.Uint32()
  external int dwXCountChars;
  @ffi.Uint32()
  external int dwYCountChars;
  @ffi.Uint32()
  external int dwFillAttribute;
  @ffi.Uint32()
  external int dwFlags;
  @ffi.Uint16()
  external int wShowWindow;
  @ffi.Uint16()
  external int cbReserved2;
  external ffi.Pointer<ffi.Uint8> lpReserved2;
  @ffi.IntPtr()
  external int hStdInput;
  @ffi.IntPtr()
  external int hStdOutput;
  @ffi.IntPtr()
  external int hStdError;
}

final class _ProcessInfo extends ffi.Struct {
  @ffi.IntPtr()
  external int hProcess;
  @ffi.IntPtr()
  external int hThread;
  @ffi.Uint32()
  external int dwProcessId;
  @ffi.Uint32()
  external int dwThreadId;
}

typedef _CreateProcessC = ffi.Int32 Function(ffi.Pointer<Utf16>, ffi.Pointer<Utf16>, ffi.Pointer<ffi.Void>,
    ffi.Pointer<ffi.Void>, ffi.Int32, ffi.Uint32, ffi.Pointer<ffi.Void>, ffi.Pointer<Utf16>,
    ffi.Pointer<_StartupInfo>, ffi.Pointer<_ProcessInfo>);
typedef _CreateProcessDart = int Function(ffi.Pointer<Utf16>, ffi.Pointer<Utf16>, ffi.Pointer<ffi.Void>,
    ffi.Pointer<ffi.Void>, int, int, ffi.Pointer<ffi.Void>, ffi.Pointer<Utf16>,
    ffi.Pointer<_StartupInfo>, ffi.Pointer<_ProcessInfo>);
typedef _WaitC = ffi.Uint32 Function(ffi.IntPtr, ffi.Uint32);
typedef _WaitDart = int Function(int, int);
typedef _CloseC = ffi.Int32 Function(ffi.IntPtr);
typedef _CloseDart = int Function(int);
typedef _ExitCodeC = ffi.Int32 Function(ffi.IntPtr, ffi.Pointer<ffi.Uint32>);
typedef _ExitCodeDart = int Function(int, ffi.Pointer<ffi.Uint32>);

// Runs a console program without any window (CREATE_NO_WINDOW) and returns
// its exit code, or null when it could not start or did not finish in time.
// Blocks the calling thread: run it in a separate isolate.
int? runWithoutWindow(String executable, String commandLine, int timeoutMs) {
  try {
    final kernel = ffi.DynamicLibrary.open('kernel32.dll');
    final create = kernel.lookupFunction<_CreateProcessC, _CreateProcessDart>('CreateProcessW');
    final wait = kernel.lookupFunction<_WaitC, _WaitDart>('WaitForSingleObject');
    final exitCode = kernel.lookupFunction<_ExitCodeC, _ExitCodeDart>('GetExitCodeProcess');
    final close = kernel.lookupFunction<_CloseC, _CloseDart>('CloseHandle');
    return using((arena) {
      final startup = arena<_StartupInfo>();
      startup.ref.cb = ffi.sizeOf<_StartupInfo>();
      final process = arena<_ProcessInfo>();
      const noWindow = 0x08000000;
      final started = create(executable.toNativeUtf16(allocator: arena), commandLine.toNativeUtf16(allocator: arena),
          ffi.nullptr, ffi.nullptr, 0, noWindow, ffi.nullptr, ffi.nullptr, startup, process);
      if (started == 0) return null;
      try {
        if (wait(process.ref.hProcess, timeoutMs) != 0) return null;
        final code = arena<ffi.Uint32>();
        return exitCode(process.ref.hProcess, code) == 0 ? null : code.value;
      } finally {
        close(process.ref.hThread);
        close(process.ref.hProcess);
      }
    });
  } catch (_) {
    return null;
  }
}

// Top level, so the isolate receives only the two strings.
Future<int?> _runHidden(String shell, String command) =>
    Isolate.run(() => runWithoutWindow(shell, command, 30000));

enum UpdatePhase { idle, checking, current, available, downloading, ready, failed }

class _Cancelled implements Exception {
  const _Cancelled();
}

class UpdateController extends ChangeNotifier {
  UpdatePhase phase = UpdatePhase.idle;
  UpdateRelease? release;
  int received = 0;
  String problem = '', detail = '';
  File? package;
  // SHA-256 (Base64) the package had when it was verified.
  String? _verified;
  bool _disposed = false, _cancel = false;
  HttpClient? _download;

  bool get busy => phase == UpdatePhase.checking || phase == UpdatePhase.downloading;
  bool get available => updatePublicKey.isNotEmpty;

  static Directory get folder {
    final sep = Platform.pathSeparator;
    return Directory('${Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path}${sep}MOST${sep}update');
  }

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
    _download?.close(force: true);
    super.dispose();
  }

  HttpClient _client() => HttpClient()
    ..connectionTimeout = const Duration(seconds: 15)
    ..userAgent = 'MOST-Windows/$appVersion';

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

  Future<bool> check() async {
    if (busy || !available) return false;
    _set(UpdatePhase.checking);
    final client = _client();
    try {
      final list = jsonDecode(utf8.decode(await _get(client, Uri.parse(updateFeed), 1 << 20)));
      release = pickUpdate(list, appBuild);
      package = null;
      _set(release == null ? UpdatePhase.current : UpdatePhase.available);
      return release != null;
    } catch (error) {
      _set(UpdatePhase.failed, problem: 'check', detail: error.runtimeType.toString());
      return false;
    } finally {
      client.close(force: true);
    }
  }

  // Stops a running download. Nothing has been installed at that point.
  void cancel() {
    if (phase != UpdatePhase.downloading) return;
    _cancel = true;
    _download?.close(force: true);
  }

  // Downloads and verifies. Nothing is replaced until install().
  Future<void> download() async {
    final target = release;
    if (target == null || busy) return;
    received = 0;
    _cancel = false;
    _set(UpdatePhase.downloading);
    final client = _download = _client();
    File? file;
    try {
      final expected = parseChecksum(utf8.decode(await _get(client, target.checksum, 4096)));
      if (expected == null) throw const FormatException('Invalid checksum');
      final signature = await _get(client, target.signature, 4096);
      final manifest = await _get(client, target.manifest, 4096);
      final manifestSignature = await _get(client, target.manifestSignature, 4096);
      if (!await verifyUpdateSignature(hexBytes(updatePublicKey), manifestSignature, manifest) ||
          checkReleaseManifest(utf8.decode(manifest), target) != expected) {
        throw const FormatException('Signature mismatch');
      }
      final dir = folder;
      if (await dir.exists()) await dir.delete(recursive: true);
      await dir.create(recursive: true);
      file = File('${dir.path}${Platform.pathSeparator}MOST-${target.build}.zip');
      final request = await client.getUrl(target.package);
      final response = await request.close();
      if (response.statusCode != 200) throw HttpException('HTTP ${response.statusCode}');
      final digest = FileDigest(size: target.size);
      final sink = file.openWrite();
      var shown = 0;
      try {
        await for (final part in response) {
          if (_cancel) throw const _Cancelled();
          received += part.length;
          if (received > target.size) throw const FormatException('Unexpected size');
          sink.add(part);
          await digest.add(part);
          if (received - shown >= 1 << 20) {
            shown = received;
            _notify();
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      if (_cancel) throw const _Cancelled();
      if (received != target.size) throw const FormatException('Unexpected size');
      if (await digest.base64() != expected) throw const FormatException('Checksum mismatch');
      if (!await verifyUpdateSignature(hexBytes(updatePublicKey), signature, await file.readAsBytes())) {
        throw const FormatException('Signature mismatch');
      }
      package = file;
      _verified = expected;
      securityLog.add(SecurityLevel.ok, 'Aktualizacja ${target.version}: podpis, manifest i SHA-256 zgodne',
          'Update ${target.version}: signature, manifest and SHA-256 match');
      _set(UpdatePhase.ready);
    } catch (error) {
      try {
        if (file != null && await file.exists()) await file.delete();
      } catch (_) {
        // The next download empties the folder anyway.
      }
      if (_cancel) {
        _set(UpdatePhase.available, problem: 'cancelled');
      } else if (error is FormatException) {
        if (error.message == 'Checksum mismatch' || error.message == 'Signature mismatch') {
          securityLog.add(SecurityLevel.blocked, 'Odrzucono aktualizację: niezgodny podpis lub suma SHA-256',
              'Update rejected: signature or SHA-256 did not match');
        }
        _set(UpdatePhase.failed, problem: switch (error.message) {
          'Checksum mismatch' => 'checksum',
          'Signature mismatch' => 'signature',
          _ => 'download',
        }, detail: error.message);
      } else {
        _set(UpdatePhase.failed, problem: 'download', detail: error.runtimeType.toString());
      }
    } finally {
      _download = null;
      client.close(force: true);
    }
  }

  // Starts the update script and ends this process. Returns a problem code
  // when the update cannot start, without closing MOST.
  Future<String?> install() async {
    final file = package;
    if (file == null || phase != UpdatePhase.ready) return 'state';
    // The package waited on disk since its check: verify it once more.
    try {
      final again = FileDigest(size: await file.length());
      await for (final part in file.openRead()) {
        await again.add(part);
      }
      if (await again.base64() != _verified) throw const FormatException('changed');
    } catch (_) {
      securityLog.add(SecurityLevel.blocked, 'Zablokowano instalację: paczka zmieniła się po sprawdzeniu podpisu',
          'Installation blocked: the package changed after its signature check');
      return 'changed';
    }
    final exe = File(Platform.resolvedExecutable);
    final target = exe.parent;
    try {
      final probe = File('${target.path}${Platform.pathSeparator}.most-write-test');
      await probe.writeAsString('');
      await probe.delete();
    } catch (_) {
      return 'readonly';
    }
    final dir = file.parent.path;
    final sep = Platform.pathSeparator;
    final marker = File('$dir${sep}started');
    try {
      if (await marker.exists()) await marker.delete();
      final script = File('$dir${sep}apply-update.ps1');
      await script.writeAsString(updateScript());
      final launcher = File('$dir${sep}start-update.ps1');
      await launcher.writeAsString(launcherScript(script: script.path, processId: pid,
        package: file.path, target: target.path, exe: exe.uri.pathSegments.last));
      final shell = '${Platform.environment['SystemRoot'] ?? r'C:\Windows'}\\System32\\WindowsPowerShell\\v1.0\\powershell.exe';
      final command = '"$shell" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "${_commandPath(launcher.path)}"';
      final code = await _runHidden(shell, command);
      if (code == null) {
        // Fallback: the same launcher, started the way MOST 0.1.x did.
        final run = await Process.run(shell,
          ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', launcher.path])
          .timeout(const Duration(seconds: 30));
        if (run.exitCode != 0) return 'start:${run.exitCode}';
      } else if (code != 0) {
        return 'start:$code';
      }
    } catch (error) {
      return 'start:${error.runtimeType}';
    }
    // Exit only after the script confirms that it runs.
    for (var i = 0; i < 50; i++) {
      if (await marker.exists()) return null;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    return 'start:no-marker';
  }

  // Reads the result left by the update script, once: 'ok', 'cancelled' or
  // 'failed'. Null when no update ran.
  static Future<String?> lastResult() async {
    try {
      final dir = folder;
      final log = File('${dir.path}${Platform.pathSeparator}update.log');
      final marker = File('${dir.path}${Platform.pathSeparator}started');
      if (!await log.exists()) {
        // Started but never finished: report it once and clean up.
        if (!await marker.exists()) return null;
        await dir.delete(recursive: true);
        return 'failed';
      }
      final first = (await log.readAsString()).trim().split(RegExp(r'\s+')).first;
      await dir.delete(recursive: true);
      return switch (first) { 'ok' => 'ok', 'cancelled' => 'cancelled', _ => 'failed' };
    } catch (_) {
      return null;
    }
  }
}

extension _Updates on MostHomeState {
  Future<void> startupUpdates() async {
    final result = await UpdateController.lastResult();
    if (!mounted) return;
    if (result == 'ok') {
      error(tr('Zaktualizowano Flit do wersji $appVersion.', 'Flit was updated to $appVersion.'));
    } else if (result == 'cancelled') {
      error(tr('Aktualizacja została anulowana. Flit działa w dotychczasowej wersji.',
        'The update was cancelled. Flit runs the previous version.'));
    } else if (result == 'failed') {
      error(tr('Aktualizacja się nie powiodła. Uruchomiono poprzednią wersję.',
        'The update failed. The previous version was started.'));
    }
    if (!updateCheck || !await updates.check() || !mounted) return;
    error(tr('Dostępna aktualizacja ${updates.release!.version}. Zobacz Ustawienia.',
      'Update ${updates.release!.version} is available. See Settings.'));
  }

  Future<void> installUpdate() async {
    if (connection != null || connecting) {
      error(tr('Zakończ połączenie przed aktualizacją.', 'Disconnect before updating.'));
      return;
    }
    final problem = await updates.install();
    if (problem == null) {
      // The script waits for this process, then replaces the files.
      exit(0);
    }
    if (!mounted) return;
    error(problem == 'changed'
      ? tr('Pobrana paczka zmieniła się od sprawdzenia podpisu. Nic nie zainstalowano; pobierz aktualizację ponownie.',
          'The downloaded package changed after its signature check. Nothing was installed; download the update again.')
      : problem == 'readonly'
      ? tr('Folder Flit jest tylko do odczytu, np. w Program Files. Przenieś Flit do folderu użytkownika i spróbuj ponownie.',
          'The Flit folder is read-only, for example in Program Files. Move Flit to a user folder and try again.')
      : tr('Nie udało się uruchomić aktualizacji ($problem). Flit pozostaje otwarty.',
          'Could not start the update ($problem). Flit stays open.'));
  }

  String updateText(UpdateController u) {
    final next = u.release;
    final label = next == null ? '' : '${next.version} (build ${next.build}) · ${sizeLabel(next.size)}';
    if (!u.available) {
      return tr('Aktualizacje będą dostępne w kolejnej wersji.', 'Updates will be available in a later version.');
    }
    return switch (u.phase) {
      UpdatePhase.idle => tr('Wersje testowe z GitHuba (MOST-Website), podpisane kluczem Flit.',
        'Test builds from GitHub (MOST-Website), signed with the Flit key.'),
      UpdatePhase.checking => tr('Sprawdzanie…', 'Checking…'),
      UpdatePhase.current => tr('Masz najnowszą wersję.', 'You have the latest version.'),
      UpdatePhase.available => u.problem == 'cancelled'
        ? tr('Przerwano pobieranie. Dostępna $label', 'Download stopped. $label is available')
        : tr('Dostępna $label', '$label is available'),
      UpdatePhase.downloading => '${tr('Pobieranie', 'Downloading')} ${sizeLabel(u.received)} / ${sizeLabel(next?.size ?? 0)}',
      UpdatePhase.ready => tr('Pobrano i sprawdzono podpis $label. Flit zamknie się na chwilę i uruchomi ponownie.',
          'Downloaded $label and verified its signature. Flit will close briefly and restart.'),
      UpdatePhase.failed => switch (u.problem) {
        'checksum' => tr('Pobrany plik jest uszkodzony (niezgodna suma SHA-256). Nic nie zainstalowano.',
          'The download is damaged (SHA-256 mismatch). Nothing was installed.'),
        'signature' => tr('Podpis paczki jest nieprawidłowy. Nic nie zainstalowano.',
          'The package signature is invalid. Nothing was installed.'),
        'check' => tr('Nie udało się sprawdzić aktualizacji. Sprawdź połączenie z internetem.',
          'Could not check for updates. Check your internet connection.'),
        _ => tr('Nie udało się pobrać aktualizacji.', 'Could not download the update.'),
      },
    };
  }

  Widget updatesCard() => _Interface(this).card(ListenableBuilder(listenable: updates, builder: (context, _) {
    final u = updates;
    final next = u.release;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr('Aktualizacje', 'Updates'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
      const SizedBox(height: 4),
      Text('${tr('Zainstalowana', 'Installed')}: $appVersion (build $appBuild)', style: TextStyle(color: muted)),
      const SizedBox(height: 10),
      Text(updateText(u), style: const TextStyle(height: 1.35)),
      if (u.phase == UpdatePhase.failed && u.detail.isNotEmpty) ...[
        const SizedBox(height: 4),
        SelectableText('${tr('Kod', 'Code')}: ${u.detail}', style: TextStyle(color: muted, fontSize: 12)),
      ],
      if (u.phase == UpdatePhase.downloading && next != null) ...[
        const SizedBox(height: 10),
        LinearProgressIndicator(value: next.size == 0 ? null : u.received / next.size),
      ],
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        if (next != null && (u.phase == UpdatePhase.available || u.phase == UpdatePhase.failed))
          FilledButton.icon(onPressed: () => unawaited(u.download()),
            icon: const Icon(Icons.download_outlined), label: Text(tr('Pobierz', 'Download'))),
        if (u.phase == UpdatePhase.downloading)
          OutlinedButton.icon(onPressed: u.cancel,
            icon: const Icon(Icons.close), label: Text(tr('Przerwij pobieranie', 'Stop download'))),
        if (u.phase == UpdatePhase.ready)
          FilledButton.icon(onPressed: () => unawaited(installUpdate()),
            icon: const Icon(Icons.restart_alt),
            label: Text(tr('Zainstaluj i uruchom ponownie', 'Install and restart'))),
        OutlinedButton(onPressed: u.busy || !u.available ? null : () => unawaited(u.check()),
          child: Text(tr('Sprawdź aktualizacje', 'Check for updates'))),
      ]),
      const SizedBox(height: 4),
      SwitchListTile(contentPadding: EdgeInsets.zero, value: updateCheck,
        title: Text(tr('Sprawdzaj przy uruchomieniu', 'Check on startup')),
        subtitle: Text(tr('Łączy się tylko z api.github.com. Flit nie wysyła przy tym danych o urządzeniu ani plikach.',
          'Contacts only api.github.com. Flit sends no device or file data.')),
        onChanged: (v) => preference('updateCheck', v, () => updateCheck = v)),
    ]);
  }));
}
