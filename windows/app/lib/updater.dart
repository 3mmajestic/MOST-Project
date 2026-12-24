part of 'main.dart';

// Development updates are published as pre-releases of the public
// MOST-Project repository (until 0.1.28 / 0.3.30: MOST-Website). Every package is signed in CI with the MOST
// upload key (RSA, PKCS#1 v1.5, SHA-256). The app installs a package only
// when the signature matches the public key below and the SHA-256 matches
// the published checksum. A signed release manifest (.release) binds the
// package to its version and build, so an older signed package can never be
// offered as a newer one. The check runs only on request or, if enabled,
// once at startup, and contacts only GitHub.
const updateFeed = 'https://api.github.com/repos/3mmajestic/MOST-Project/releases?per_page=30';
const updateDownloads = 'https://github.com/3mmajestic/MOST-Project/releases/download/';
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
// starts it again. ASCII only: Windows PowerShell reads a script without a
// byte order mark in the local code page.
//
// 1. 'running' is open for as long as the script works, so there is never a
//    second one, and MOST leaves the folder alone. 'started' tells MOST that
//    it can exit.
// 2. The script takes MOST's own instance.lock. It never replaces files
//    under a running MOST, and MOST cannot be started half way.
// 3. Files the package replaces are copied to previous\, and plan.txt lists
//    every change with its checksums. Only then does the folder change.
// 4. New files are first written next to the old ones with a unique suffix. The
//    replacement itself is then a series of quick renames.
// 5. After an error the previous files come back and the added ones go.
//    -Recover does the same after a power cut, as often as needed.
//
// Data\, portable.flag and any file that is not in the package are never
// touched. The first word of update.log tells the next start what happened:
// replaced, unchanged, restored or incomplete.
String updateScript() => r'''
param([int]$ProcessId, [string]$Package, [string]$Target, [string]$Exe, [int]$From, [int]$To, [switch]$Recover, [switch]$NoStart)
$ErrorActionPreference = 'Stop'
$work = [System.IO.Path]::GetDirectoryName($Package)
$log = Join-Path $work 'update.log'
$plan = Join-Path $work 'plan.txt'
$stage = Join-Path $work 'files'
$backup = Join-Path $work 'previous'
$suffix = '.flit-' + [Guid]::NewGuid().ToString('N')
$prepared = @{}
$utf8 = New-Object System.Text.UTF8Encoding($false)

try {
  $running = New-Object System.IO.FileStream((Join-Path $work 'running'), 'OpenOrCreate', 'ReadWrite', 'None')
} catch { exit 3 }
# A second script that comes late finds the attempt finished.
if ((Test-Path -LiteralPath $log) -or ((Test-Path -LiteralPath $plan) -ne [bool]$Recover)) { exit 3 }
$word = if ($Recover) { 'recover' } else { 'started' }
[System.IO.File]::WriteAllText((Join-Path $work 'started'), $word)

# Written to the disk itself before the name appears.
function Write-Durable([string]$path, [string]$text) {
  $bytes = $utf8.GetBytes($text)
  $temp = "$path." + [Guid]::NewGuid().ToString('N')
  $stream = New-Object System.IO.FileStream($temp, 'CreateNew', 'Write', 'None')
  try { $stream.Write($bytes, 0, $bytes.Length); $stream.Flush($true) } finally { $stream.Dispose() }
  [System.IO.File]::Move($temp, $path)
}

function Copy-Durable([string]$source, [string]$copy) {
  $null = [System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($copy))
  $reader = New-Object System.IO.FileStream($source, 'Open', 'Read', 'ReadWrite, Delete')
  try {
    $writer = New-Object System.IO.FileStream($copy, 'CreateNew', 'Write', 'None')
    $prepared[$copy] = $true
    try { $reader.CopyTo($writer); $writer.Flush($true) } finally { $writer.Dispose() }
  } finally { $reader.Dispose() }
}

# SHA-256 in hex, or an empty text when there is no such file.
function Get-Sum([string]$path) {
  if (-not [System.IO.File]::Exists($path)) { return '' }
  $sha = [System.Security.Cryptography.SHA256]::Create()
  $reader = New-Object System.IO.FileStream($path, 'Open', 'Read', 'ReadWrite, Delete')
  try { return [System.BitConverter]::ToString($sha.ComputeHash($reader)).Replace('-', '') }
  finally { $reader.Dispose(); $sha.Dispose() }
}

# An antivirus may hold a file for a moment.
function Invoke-Retry([int]$times, [scriptblock]$action) {
  for ($attempt = 1; ; $attempt++) {
    try { $null = & $action; return } catch {
      if ($attempt -ge $times) { throw }
      Start-Sleep -Milliseconds 700
    }
  }
}

# Moves the prepared file over the old one in a single step. File.Replace
# would keep the "from the internet" mark of the old file.
function Move-Over([string]$path) {
  if ([System.IO.File]::Exists($path)) {
    $attributes = [System.IO.File]::GetAttributes($path)
    if ($attributes -band [System.IO.FileAttributes]::ReadOnly) { [System.IO.File]::SetAttributes($path, 'Normal') }
  }
  [Microsoft.VisualBasic.FileIO.FileSystem]::MoveFile("$path$suffix", $path, $true)
  $prepared.Remove("$path$suffix")
}

function Remove-Prepared([string]$path) {
  $temp = "$path$suffix"
  if ($prepared.ContainsKey($temp)) {
    [System.IO.File]::Delete($temp)
    $prepared.Remove($temp)
  }
}

# Returns the files that could not be brought back.
function Restore-Previous($rows) {
  $failed = @()
  foreach ($row in $rows) {
    if ($row.Kind -ne 'file') { continue }
    $path = Join-Path $Target $row.Name
    try {
      Invoke-Retry 6 {
        Remove-Prepared $path
        $now = Get-Sum $path
        if ($row.Old) {
          if ($now -ne $row.Old) {
            $copy = Join-Path $backup $row.Name
            if ((Get-Sum $copy) -ne $row.Old) { throw 'The saved copy is damaged.' }
            # A partial copy from a previous recovery has no verifiable
            # owner. Keep it and use a free slot under the plan nonce.
            $base = $suffix
            for ($slot = 1; [IO.File]::Exists("$path$suffix"); $slot++) {
              $suffix = "$base.$slot"
            }
            try {
              Copy-Durable $copy "$path$suffix"
              Move-Over $path
            } finally { Remove-Prepared $path }
            if ((Get-Sum $path) -ne $row.Old) { throw 'The restored file differs.' }
          }
        } elseif ($now -and $now -eq $row.New) {
          # Only a file this update added. Anything else is not ours.
          [System.IO.File]::Delete($path)
        }
      }
    } catch { $failed += $row.Name }
  }
  # Folders this update created, inner ones first, and only when empty.
  $folders = @($rows | Where-Object { $_.Kind -eq 'dir' } | Sort-Object { $_.Name.Length } -Descending)
  foreach ($row in $folders) {
    try { [System.IO.Directory]::Delete((Join-Path $Target $row.Name)) } catch {}
  }
  return ,$failed
}

function Get-FreeSpace([string]$path) {
  try { return (New-Object System.IO.DriveInfo([System.IO.Path]::GetPathRoot($path))).AvailableFreeSpace } catch { return [long]::MaxValue }
}

$start = -not $NoStart
$result = ''
$reason = 'error'
$rows = $null
$guard = $null
try {
  Add-Type -AssemblyName Microsoft.VisualBasic
  $Target = [System.IO.Path]::GetFullPath($Target)
  try { Wait-Process -Id $ProcessId -Timeout 60 -ErrorAction SilentlyContinue } catch {}
  $guard = New-Object System.IO.FileStream((Join-Path ([System.IO.Path]::GetDirectoryName($work)) 'instance.lock'),
    'OpenOrCreate', 'ReadWrite', 'ReadWrite, Delete')
  $reason = 'busy'
  try { Invoke-Retry 15 { $guard.Lock(0, 1) } } catch {
    # MOST is still open, so there is nothing to start either.
    $start = $false
    throw
  }
  $reason = 'error'
  if ($Recover) {
    $lines = [System.IO.File]::ReadAllLines($plan, $utf8)
    # 0.1.31 had no nonce. Restore its backups, never assume a fixed
    # .flit-new file belongs to us.
    $nonce = $lines | Where-Object { $_ -cmatch '^suffix=\.flit-[0-9a-f]{32}$' } | Select-Object -First 1
    if ($nonce) { $suffix = $nonce.Substring(7) }
    $rows = @(foreach ($line in $lines) {
      $part = $line.Split('|')
      if ($part.Count -eq 4) { [pscustomobject]@{ Kind = $part[0]; Old = $part[1]; New = $part[2]; Name = $part[3] } }
    })
    if ($nonce) {
      foreach ($row in $rows) {
        if ($row.Kind -eq 'file' -and $row.Old -ne $row.New) {
          $temp = (Join-Path $Target $row.Name) + $suffix
          $sum = Get-Sum $temp
          if ($sum -and ($sum -eq $row.New -or $sum -eq $row.Old)) { $prepared[$temp] = $true }
        }
      }
    }
    $left = @($rows | Where-Object { $_.Kind -eq 'file' -and (Get-Sum (Join-Path $Target $_.Name)) -ne $_.New })
    if ($left.Count -gt 0) { throw 'The update was interrupted.' }
    foreach ($row in $rows) { if ($row.Kind -eq 'file') { Remove-Prepared (Join-Path $Target $row.Name) } }
    $result = 'replaced'
  } else {
    foreach ($old in @($stage, $backup)) {
      if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Recurse -Force }
    }
    # .NET directly: the Archive module breaks when PowerShell 7 modules leak
    # into Windows PowerShell through PSModulePath.
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [long]$unpacked = 0
    [long]$saved = 0
    $zip = [System.IO.Compression.ZipFile]::OpenRead($Package)
    try {
      foreach ($entry in $zip.Entries) {
        $unpacked += $entry.Length
        $current = Join-Path $Target $entry.FullName
        if ([System.IO.File]::Exists($current)) { $saved += (New-Object System.IO.FileInfo($current)).Length }
      }
    } finally { $zip.Dispose() }
    [long]$needWork = $unpacked + $saved + 16MB
    [long]$needTarget = $unpacked + 16MB
    if ([System.IO.Path]::GetPathRoot($work) -eq [System.IO.Path]::GetPathRoot($Target)) { $needWork += $unpacked }
    if ((Get-FreeSpace $work) -lt $needWork -or (Get-FreeSpace $Target) -lt $needTarget) {
      $reason = 'space'
      throw 'Not enough free space.'
    }
    [System.IO.Compression.ZipFile]::ExtractToDirectory($Package, $stage)
    $stage = [System.IO.Path]::GetFullPath($stage).TrimEnd('\')
    if (-not (Test-Path -LiteralPath (Join-Path $stage $Exe))) { throw 'The package has no application file.' }
    $null = [System.IO.Directory]::CreateDirectory($backup)
    $list = @()
    # .NET keeps the exact prefix it was given (short 8.3 names included),
    # so cutting it off always leaves the path inside the package.
    foreach ($folder in [System.IO.Directory]::EnumerateDirectories($stage, '*', 'AllDirectories')) {
      $name = $folder.Substring($stage.Length).TrimStart('\')
      if (-not [System.IO.Directory]::Exists((Join-Path $Target $name))) {
        $list += [pscustomobject]@{ Kind = 'dir'; Old = ''; New = ''; Name = $name }
      }
    }
    foreach ($file in [System.IO.Directory]::EnumerateFiles($stage, '*', 'AllDirectories')) {
      $name = $file.Substring($stage.Length).TrimStart('\')
      $current = Join-Path $Target $name
      if ([System.IO.Directory]::Exists($current)) { throw "A folder has the name of a file: $name" }
      $sum = ''
      if ([System.IO.File]::Exists($current)) {
        $copy = Join-Path $backup $name
        Copy-Durable $current $copy
        $sum = Get-Sum $copy
      }
      $list += [pscustomobject]@{ Kind = 'file'; Old = $sum; New = (Get-Sum $file); Name = $name }
    }
    $text = "flit-update 1`nfrom=$From`nto=$To`ntarget=$Target`nsuffix=$suffix`n"
    foreach ($row in $list) { $text += "$($row.Kind)|$($row.Old)|$($row.New)|$($row.Name)`n" }
    Write-Durable $plan $text
    # From here on an error means: put everything back.
    $rows = $list
    $files = @($rows | Where-Object { $_.Kind -eq 'file' -and $_.Old -ne $_.New })
    foreach ($row in $files) {
      $path = Join-Path $Target $row.Name
      Invoke-Retry 10 { Remove-Prepared $path; Copy-Durable (Join-Path $stage $row.Name) "$path$suffix" }
    }
    foreach ($row in $files) {
      $path = Join-Path $Target $row.Name
      Invoke-Retry 10 { Move-Over $path }
    }
    foreach ($row in $files) {
      if ((Get-Sum (Join-Path $Target $row.Name)) -ne $row.New) { throw "The new file differs: $($row.Name)" }
    }
    $result = 'replaced'
  }
} catch {
  $problem = ($_ | Out-String)
  if ($null -ne $rows) {
    $failed = Restore-Previous $rows
    if ($failed.Count -eq 0) { $result = "restored`r`n$problem" }
    else { $result = "incomplete`r`n$($failed -join "`r`n")`r`n$problem" }
  } elseif (-not $Recover) {
    $result = "unchanged $reason`r`n$problem"
  } elseif ($reason -ne 'busy') {
    $result = "incomplete`r`n$problem"
  }
} finally {
  if ($result) { try { Write-Durable $log $result } catch {} }
  # MOST opens both files as soon as it starts.
  if ($null -ne $guard) { $guard.Dispose() }
  $running.Dispose()
  if ($start) {
    try { Start-Process -FilePath (Join-Path $Target $Exe) -WorkingDirectory $Target } catch {
      # Nothing else would tell the user why MOST did not come back.
      $help = Join-Path $work 'help.txt'
      if (Test-Path -LiteralPath $help) {
        $null = (New-Object -ComObject WScript.Shell).Popup([System.IO.File]::ReadAllText($help, $utf8), 0, 'Flit', 48)
      }
    }
  }
}
''';

// A path that ends with a backslash (a drive root such as E:\) would
// escape the closing quote on the command line.
String _commandPath(String path) => path.endsWith(r'\') ? '$path.' : path;

// Starts the update script through WMI, so it is not a child of MOST and
// keeps running after MOST exits, even when MOST runs inside a job object.
// ShowWindow 0 keeps the PowerShell console hidden from the first moment.
String launcherScript({required String script, required int processId, required String package,
    required String target, required String exe, int from = 0, int to = 0, bool recover = false}) {
  String quoted(String value) => value.replaceAll("'", "''");
  final shell = '${Platform.environment['SystemRoot'] ?? r'C:\Windows'}\\System32\\WindowsPowerShell\\v1.0\\powershell.exe';
  final command = '"$shell" -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden '
      '-File "${_commandPath(script)}" -ProcessId $processId -Package "${_commandPath(package)}" '
      '-Target "${_commandPath(target)}" -Exe "$exe" -From $from -To $to${recover ? ' -Recover' : ''}';
  return '''\ufeff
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

enum UpdatePhase { idle, checking, current, available, downloading, ready, installing, failed }

// What the update script writes down before it changes anything (plan.txt).
class UpdatePlan {
  const UpdatePlan(this.from, this.to, this.target);
  final int from, to;
  final String target;

  static UpdatePlan? parse(String text) {
    final lines = const LineSplitter().convert(text);
    if (lines.isEmpty || lines.first != 'flit-update 1') return null;
    String? value(String key) {
      for (final line in lines) {
        if (line.startsWith('$key=')) return line.substring(key.length + 1);
      }
      return null;
    }
    final from = int.tryParse(value('from') ?? ''), to = int.tryParse(value('to') ?? '');
    final target = value('target');
    return from == null || to == null || target == null || target.isEmpty ? null : UpdatePlan(from, to, target);
  }

  // Another copy of MOST, in another folder, is not this one's business.
  bool isFor(String folder) {
    if (target.toLowerCase() == folder.toLowerCase()) return true;
    try {
      return FileSystemEntity.identicalSync(target, folder);
    } catch (_) {
      return false;
    }
  }
}

class _Cancelled implements Exception {
  const _Cancelled();
}

class UpdateController extends ChangeNotifier {
  UpdatePhase phase = UpdatePhase.idle;
  UpdateRelease? release;
  // The Linux app only points to a newer version (linux.dart).
  LinuxRelease? linuxRelease;
  int received = 0;
  String problem = '', detail = '';
  File? package;
  // SHA-256 (Base64) the package had when it was verified.
  String? _verified;
  bool _disposed = false, _cancel = false;
  HttpClient? _download;

  bool get busy => phase == UpdatePhase.checking || phase == UpdatePhase.downloading || phase == UpdatePhase.installing;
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
    ..userAgent = Platform.isLinux ? 'MOST-Linux/$linuxVersion' : 'MOST-Windows/$appVersion';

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
      if (await scriptRunning(dir)) throw const FileSystemException('An update is still running');
      final blocked = await prepareDownload(dir, File(Platform.resolvedExecutable).parent.path);
      pendingTarget = blocked == 'pending' ? (await readPlan(dir))?.target : null;
      if (blocked != null) {
        _set(UpdatePhase.failed, problem: blocked);
        return;
      }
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

  // Starts the update script. Returns null when MOST must exit now, or a
  // problem code when the update cannot start. [help] is what the script
  // shows when MOST cannot be started again.
  Future<String?> install({String help = ''}) async {
    final file = package, next = release;
    if (file == null || next == null || phase != UpdatePhase.ready) return 'state';
    // Before the first await, so a second click finds the work under way.
    _set(UpdatePhase.installing);
    final problem = await _install(file, next, help);
    if (problem != null) _set(problem == 'changed' ? UpdatePhase.available : UpdatePhase.ready);
    return problem;
  }

  Future<String?> _install(File file, UpdateRelease next, String help) async {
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
    try {
      await probeWrite(File(Platform.resolvedExecutable).parent);
    } catch (_) {
      return 'readonly';
    }
    try {
      if (help.isNotEmpty) await File(_inside(file.parent, 'help.txt')).writeAsString(help);
    } catch (_) {
      // Only a hint for the worst case.
    }
    return _launch(file, from: appBuild, to: next.build);
  }

  static Future<void> probeWrite(Directory target) async {
    final random = Random.secure();
    final id = List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    final probe = File(_inside(target, '.most-write-$id'));
    await probe.create(exclusive: true);
    await probe.delete();
  }

  static String _inside(Directory dir, String name) => '${dir.path}${Platform.pathSeparator}$name';

  // Runs the update script next to [package] and waits until it says that it
  // works. Null means that this process must exit now.
  static Future<String?> _launch(File package, {required int from, required int to, bool recover = false}) async {
    final exe = File(Platform.resolvedExecutable);
    final dir = package.parent;
    final marker = File(_inside(dir, 'started'));
    final script = File(_inside(dir, 'apply-update.ps1'));
    try {
      if (await marker.exists()) await marker.delete();
      await script.writeAsString(updateScript());
      final launcher = File(_inside(dir, 'start-update.ps1'));
      await launcher.writeAsString(launcherScript(script: script.path, processId: pid,
        package: package.path, target: exe.parent.path, exe: exe.uri.pathSegments.last,
        from: from, to: to, recover: recover));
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
      // Exit only after the script confirms that it runs.
      for (var i = 0; i < 50; i++) {
        if (await marker.exists()) return null;
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      // MOST stays open. A script that has not begun must not begin later.
      await script.delete();
      await Future<void>.delayed(const Duration(milliseconds: 500));
      return await marker.exists() ? null : 'start:no-marker';
    } catch (error) {
      return 'start:${error.runtimeType}';
    }
  }

  // The script keeps this file open, without sharing, for as long as it works.
  static Future<bool> scriptRunning(Directory dir) async {
    final file = File(_inside(dir, 'running'));
    try {
      if (!await file.exists()) return false;
      await (await file.open(mode: FileMode.append)).close();
      return false;
    } catch (_) {
      return true;
    }
  }

  static Future<UpdatePlan?> readPlan(Directory dir) async {
    final file = File(_inside(dir, 'plan.txt'));
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes(); // Let an I/O failure stop cleanup.
    try {
      return UpdatePlan.parse(utf8.decode(bytes));
    } on FormatException {
      return null;
    }
  }

  // Keep the entire workspace when recovery is no longer possible.
  static Future<void> _archive(Directory dir) async {
    final archive = await dir.parent.createTemp('update-backup-');
    await dir.rename(_inside(archive, 'update'));
  }

  String? pendingTarget;

  // Every portable copy uses the same workspace. Never infer that a target
  // is gone just because the drive is offline or the folder is inaccessible.
  static Future<String?> prepareDownload(Directory dir, String target) async {
    if (!await dir.exists()) return null;
    final planFile = File(_inside(dir, 'plan.txt'));
    if (await planFile.exists()) {
      final plan = await readPlan(dir);
      if (plan == null) {
        await _archive(dir);
        return null;
      }
      final log = File(_inside(dir, 'update.log'));
      final status = await log.exists() ? (await log.readAsString()).trim().split(RegExp(r'\s+')).first : '';
      if (status != 'restored' && status != 'replaced') {
        if (plan.isFor(target)) return 'incomplete';
        if (!await _removed(Directory(plan.target))) return 'pending';
      }
    }
    await dir.delete(recursive: true);
    return null;
  }

  static Future<bool> _removed(Directory folder) async {
    try {
      while (!await folder.exists()) {
        final parent = folder.parent;
        if (parent.path == folder.path) return false;
        if (await parent.exists()) {
          return !await parent.list(followLinks: false).any((entry) =>
              entry.path.toLowerCase() == folder.path.toLowerCase());
        }
        folder = parent;
      }
    } on FileSystemException {
      return false;
    }
    return false;
  }

  // The plan goes first: without it nothing is left to recover.
  static Future<void> _clear(Directory dir) async {
    try {
      final plan = File(_inside(dir, 'plan.txt'));
      if (await plan.exists()) await plan.delete();
      await dir.delete(recursive: true);
    } catch (_) {
      // The next download empties the folder anyway.
    }
  }

  // An update stopped half way, for example by a power cut: the files may be
  // a mix of two versions. Starts the script that puts the previous ones
  // back. True means that this process must exit now.
  static Future<bool> recoverInterrupted() async {
    try {
      final dir = folder;
      final plan = await readPlan(dir);
      if (plan == null || await File(_inside(dir, 'update.log')).exists()) return false;
      if (!plan.isFor(File(Platform.resolvedExecutable).parent.path) || await scriptRunning(dir)) return false;
      // A recovery that has just ended without a result must not run in circles.
      final marker = File(_inside(dir, 'started'));
      if (await marker.exists() && (await marker.readAsString()).trim() == 'recover'
          && DateTime.now().difference(await marker.lastModified()).abs() < const Duration(minutes: 2)) {
        return false;
      }
      if (appBuild != plan.from && appBuild != plan.to) {
        // A different build cannot safely settle the previous plan.
        return false;
      }
      return await _launch(File(_inside(dir, 'MOST-${plan.to}.zip')), from: plan.from, to: plan.to, recover: true) == null;
    } catch (_) {
      return false;
    }
  }

  // Reads the result left by the update script, once. Null when no update
  // ran, or when it concerns another copy of MOST.
  //   ok          this is the new version
  //   unchanged   nothing was replaced; also: space, busy
  //   restored    the previous version is back
  //   unfinished  an older script was interrupted, its result is unknown
  //   incomplete  some previous files are missing; the next start tries again
  //   failed      anything else
  static Future<String?> lastResult({Directory? dir, String? target, int build = appBuild}) async {
    final work = dir ?? folder;
    try {
      if (await scriptRunning(work)) return null;
      final log = File(_inside(work, 'update.log'));
      final plan = await readPlan(work);
      if (plan == null && await File(_inside(work, 'plan.txt')).exists()) {
        await _archive(work);
        return 'failed';
      }
      if (plan != null && !plan.isFor(target ?? File(Platform.resolvedExecutable).parent.path)) return null;
      if (!await log.exists()) {
        if (plan != null) {
          if (build == plan.from || build == plan.to) return 'incomplete';
          await _archive(work);
          return 'failed';
        }
        final marker = File(_inside(work, 'started'));
        if (!await marker.exists()) return null;
        // The script of MOST 0.1.30 and older has no 'running' and no plan. It
        // may still be at work, and later nobody knows how far it came.
        final old = !await File(_inside(work, 'running')).exists();
        if (old && DateTime.now().difference(await marker.lastModified()).abs() < const Duration(minutes: 10)) return null;
        await _clear(work);
        return old ? 'unfinished' : 'unchanged';
      }
      final words = (await log.readAsString()).trim().split(RegExp(r'\s+'));
      final result = switch (words.first) {
        // 'ok' comes from the script of MOST 0.1.30 and older.
        'ok' => 'ok',
        'replaced' => plan?.to == build ? 'ok' : 'failed',
        'unchanged' => words.length > 1 && (words[1] == 'space' || words[1] == 'busy') ? words[1] : 'unchanged',
        'restored' || 'incomplete' || 'cancelled' => words.first,
        _ => 'failed',
      };
      if (plan != null && result == 'failed' && words.first != 'replaced') {
        await _archive(work);
        return result;
      }
      if (result == 'incomplete') {
        // The saved files stay, and so does the log for whoever looks into it.
        await log.rename(_inside(work, 'update-failed.log'));
      } else {
        await _clear(work);
      }
      return result;
    } catch (_) {
      return null;
    }
  }

  // Keeps the advice in Settings after the message is gone.
  void showIncomplete() {
    final log = File(_inside(folder, 'update-failed.log'));
    _set(UpdatePhase.failed, problem: 'incomplete', detail: log.existsSync() ? log.path : '');
  }
}

extension _Updates on MostHomeState {
  Future<void> startupUpdates() async {
    if (linuxApp) return linuxStartupCheck();
    final result = await UpdateController.lastResult();
    if (!mounted) return;
    switch (result) {
      case null:
        break;
      case 'ok':
        error(tr('Zaktualizowano Flit do wersji $appVersion.', 'Flit was updated to $appVersion.'));
      case 'cancelled':
        error(tr('Aktualizacja została anulowana. Flit działa w dotychczasowej wersji.',
          'The update was cancelled. Flit runs the previous version.'));
      case 'space':
        error(tr('Za mało miejsca na dysku na aktualizację. Nic nie zmieniono.',
          'Not enough disk space for the update. Nothing was changed.'));
      case 'busy':
        error(tr('Nie zaktualizowano, bo Flit był nadal otwarty. Nic nie zmieniono.',
          'Not updated, because Flit was still open. Nothing was changed.'));
      case 'unchanged':
        error(tr('Aktualizacja się nie powiodła. Nic nie zmieniono.', 'The update failed. Nothing was changed.'));
      case 'restored':
        error(tr('Aktualizacja się nie powiodła. Przywrócono poprzednią wersję.',
          'The update failed. The previous version was restored.'));
      case 'unfinished':
        error(tr('Poprzednia aktualizacja nie została dokończona. Jeśli Flit działa źle, pobierz ZIP ze strony i rozpakuj go do nowego folderu.',
          'The last update did not finish. If Flit misbehaves, download the ZIP from the website and unpack it to a new folder.'));
      case 'incomplete':
        updates.showIncomplete();
        error(updateHelp());
        // A check would replace the advice in Settings.
        return;
      default:
        error(tr('Aktualizacja się nie powiodła. Działa Flit $appVersion.',
          'The update failed. Flit $appVersion is running.'));
    }
    if (!updateCheck || !await updates.check() || !mounted) return;
    error(tr('Dostępna aktualizacja ${updates.release!.version}. Zobacz Ustawienia.',
      'Update ${updates.release!.version} is available. See Settings.'));
  }

  String updateHelp() => tr('Aktualizacja się nie powiodła i nie wszystkie pliki udało się przywrócić. '
      'Pobierz ZIP ze strony Flit i rozpakuj go do nowego folderu. Ustawienia zostaną.',
      'The update failed and not every file could be restored. '
      'Download the ZIP from the Flit website and unpack it to a new folder. Your settings stay.');

  Future<void> installUpdate() async {
    if (connection != null || connecting || delivering) {
      error(tr('Zakończ połączenie przed aktualizacją.', 'Disconnect before updating.'));
      return;
    }
    final problem = await updates.install(help: updateHelp());
    if (problem == 'state') return;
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
      UpdatePhase.idle => tr('Wersje testowe z GitHuba (MOST-Project), podpisane kluczem Flit.',
        'Test builds from GitHub (MOST-Project), signed with the Flit key.'),
      UpdatePhase.checking => tr('Sprawdzanie…', 'Checking…'),
      UpdatePhase.current => tr('Masz najnowszą wersję.', 'You have the latest version.'),
      UpdatePhase.available => u.problem == 'cancelled'
        ? tr('Przerwano pobieranie. Dostępna $label', 'Download stopped. $label is available')
        : tr('Dostępna $label', '$label is available'),
      UpdatePhase.downloading => '${tr('Pobieranie', 'Downloading')} ${sizeLabel(u.received)} / ${sizeLabel(next?.size ?? 0)}',
      UpdatePhase.ready => tr('Pobrano i sprawdzono podpis $label. Flit zamknie się na chwilę i uruchomi ponownie.',
          'Downloaded $label and verified its signature. Flit will close briefly and restart.'),
      UpdatePhase.installing => tr('Uruchamianie instalacji…', 'Starting the installation…'),
      UpdatePhase.failed => switch (u.problem) {
        'pending' => tr('Otwórz Flit w folderze poprzedniej aktualizacji: ${u.pendingTarget}. '
            'Jeśli ta kopia nie jest już potrzebna, zabezpiecz swoje pliki, w tym Data, zmień nazwę starego folderu i spróbuj ponownie.',
            'Open Flit in the previous update folder: ${u.pendingTarget}. '
            'If you no longer need that copy, back up your files including Data, rename the old folder and try again.'),
        'incomplete' => updateHelp(),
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

  Widget updatesCard() => card([ListenableBuilder(listenable: updates, builder: (context, _) {
    final u = updates;
    final next = u.release;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      cardTitle(tr('Aktualizacje', 'Updates')),
      Text('${tr('Zainstalowana', 'Installed')}: $appVersion (build $appBuild)', style: TextStyle(color: look.muted)),
      const SizedBox(height: 10),
      Text(updateText(u), style: const TextStyle(height: 1.35)),
      if (u.phase == UpdatePhase.failed && u.detail.isNotEmpty) ...[
        const SizedBox(height: 4),
        SelectableText('${u.problem == 'incomplete' ? tr('Dziennik', 'Log') : tr('Kod', 'Code')}: ${u.detail}', style: TextStyle(color: look.muted, fontSize: 13)),
      ],
      if (u.phase == UpdatePhase.downloading && next != null) ...[
        const SizedBox(height: 10),
        LinearProgressIndicator(value: next.size == 0 ? null : u.received / next.size),
      ],
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        if (next != null && (u.phase == UpdatePhase.available || u.phase == UpdatePhase.failed))
          FilledButton(onPressed: () => unawaited(u.download()), child: Text(tr('Pobierz', 'Download'))),
        if (u.phase == UpdatePhase.downloading)
          OutlinedButton(onPressed: u.cancel, child: Text(tr('Przerwij pobieranie', 'Stop download'))),
        if (u.phase == UpdatePhase.ready || u.phase == UpdatePhase.installing)
          FilledButton(onPressed: u.busy ? null : () => unawaited(installUpdate()),
            child: Text(tr('Zainstaluj i uruchom ponownie', 'Install and restart'))),
        OutlinedButton(onPressed: u.busy || !u.available ? null : () => unawaited(u.check()),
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
