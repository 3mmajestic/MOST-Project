part of 'main.dart';

// Windows sends a folder the way Android does: packed into one ZIP, which
// then travels like any other file (SHA-256, encryption, resuming). The
// receiving side gets one file and decides about it like about any other.
//
// .NET's ZipArchive packs it in PowerShell, without a window. The folder and
// the target go in a JSON file next to a fixed script, never into a command
// line, so no folder name can become a command. Entry names use forward
// slashes (readable everywhere), links and junctions are skipped (no loops,
// nothing outside the folder), empty folders are kept.

const folderPackScript = r'''
$ErrorActionPreference = 'Stop'
$job = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'job.json') -Raw -Encoding UTF8 | ConvertFrom-Json
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
# Keep the trailing separator: D: is relative to the current directory on D.
$source = (Get-Item -LiteralPath $job.source -Force).FullName
$level = [System.IO.Compression.CompressionLevel]::Fastest
$stream = [System.IO.File]::Open($job.target, [System.IO.FileMode]::CreateNew)
try {
  $zip = New-Object System.IO.Compression.ZipArchive($stream, [System.IO.Compression.ZipArchiveMode]::Create)
  try {
    function Add-Folder([string]$path, [string]$prefix) {
      $items = @(Get-ChildItem -LiteralPath $path -Force)
      if ($items.Count -eq 0) { [void]$zip.CreateEntry("$prefix/"); return }
      foreach ($item in $items) {
        if ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) { continue }
        $name = "$prefix/$($item.Name)"
        if ($item.PSIsContainer) { Add-Folder $item.FullName $name }
        else { [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $item.FullName, $name, $level) }
      }
    }
    Add-Folder $source $job.base
  } finally { $zip.Dispose() }
} finally { $stream.Dispose() }
''';

// Name of the ZIP for a folder: "<folder>.zip", or "Folder.zip" when the
// folder's name cannot travel (reserved name, hidden direction marks…).
String folderZipName(String folderPath) {
  final parts = folderPath.replaceAll('\\', '/').split('/').where((p) => p.isNotEmpty).toList();
  final base = parts.isEmpty ? '' : parts.last;
  final name = '$base.zip';
  return base.isNotEmpty && !base.contains(':') && validTransferName(name) ? name : 'Folder.zip';
}

Directory get folderPackRoot => Platform.isLinux ? Directory('${linuxCacheFolder.path}/MOST-zip')
    : Directory('${Directory.systemTemp.path}${Platform.pathSeparator}MOST-zip');

// Packs [folder] into a new ZIP in MOST's temporary folder. Throws when the
// folder cannot be packed, for example when a file is open in another program.
Future<File> packFolder(String folder) async {
  if (Platform.isLinux) return linuxPackFolder(folder);
  final source = Directory(folder);
  if (!await source.exists()) throw const FileSystemException('No folder');
  await folderPackRoot.create(recursive: true);
  final work = await folderPackRoot.createTemp('pack-');
  final sep = Platform.pathSeparator;
  final name = folderZipName(folder);
  final target = File('${work.path}$sep$name');
  final script = File('${work.path}${sep}pack.ps1');
  await script.writeAsString(folderPackScript);
  await File('${work.path}${sep}job.json').writeAsString(jsonEncode({
    'source': source.absolute.path, 'target': target.path, 'base': name.substring(0, name.length - 4),
  }));
  final shell = '${Platform.environment['SystemRoot'] ?? r'C:\Windows'}\\System32\\WindowsPowerShell\\v1.0\\powershell.exe';
  final command = '"$shell" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "${script.path}"';
  final code = await _packHidden(shell, command);
  if (code != 0 || !await target.exists()) {
    try {
      await work.delete(recursive: true);
    } catch (_) {
      // Removed at the next start anyway.
    }
    throw FileSystemException('Packing failed ($code)');
  }
  await script.delete();
  await File('${work.path}${sep}job.json').delete();
  return target;
}

// Top level, so the isolate receives only the two strings.
Future<int?> _packHidden(String shell, String command) =>
    Isolate.run(() => runWithoutWindow(shell, command, 60 * 60 * 1000));

// ZIPs of folders from earlier sessions. Only at startup, when nothing can
// still be sending one of them.
Future<void> removeFolderPacks() async {
  try {
    if (await folderPackRoot.exists()) await folderPackRoot.delete(recursive: true);
  } catch (_) {
    // A file still open somewhere; tried again at the next start.
  }
}

extension Folders on MostHomeState {
  // Packs a folder and adds the ZIP to the queue. Returns the ZIP, or null
  // when it could not be packed (the reason is shown).
  Future<PlatformFile?> addFolder(String folder) async {
    if (packing) return null;
    update(() => packing = true);
    try {
      final zip = await packFolder(folder);
      final file = PlatformFile(name: zip.uri.pathSegments.last, path: zip.path, size: await zip.length());
      if (!validTransferSize(file.size)) throw const FileSystemException('Too large');
      securityLog.add(SecurityLevel.info, 'Spakowano folder do ZIP (${sizeLabel(file.size)}), bez skrótów i dowiązań',
          'Packed a folder into a ZIP (${sizeLabel(file.size)}), without links or junctions');
      return file;
    } catch (_) {
      if (mounted) {
        error(tr('Nie udało się spakować folderu. Zamknij pliki otwarte w innych programach i spróbuj ponownie.',
            'Could not pack the folder. Close files that are open in other programs and try again.'));
      }
      return null;
    } finally {
      update(() => packing = false);
    }
  }

  // [more]: during a transfer, for the next one.
  Future<void> pickFolder({bool more = false}) async {
    if (picking || packing || decisionPending || (!more && transferPhase != 'idle')) return;
    String? folder;
    update(() => picking = true);
    try {
      folder = await FilePicker.platform.getDirectoryPath(
        dialogTitle: tr('Wybierz folder do wysłania', 'Choose a folder to send'));
    } catch (_) {
      if (mounted) error(tr('Nie udało się wybrać folderu.', 'Could not choose a folder.'));
    } finally {
      update(() => picking = false);
    }
    if (folder == null || !mounted) return;
    final zip = await addFolder(folder);
    if (zip != null) addFiles([zip]);
  }
}
