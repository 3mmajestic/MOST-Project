import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';
import 'package:webcrypto/webcrypto.dart' as native;

const _base = 'https://github.com/3mmajestic/MOST-Project/releases/download/';

Map<String, Object?> release(String tag, {bool draft = false, bool signature = true, bool manifest = true, String? zip,
    int size = 15000000, String base = _base}) {
  final match = RegExp(r'^windows-(.+)-b(\d+)$').firstMatch(tag);
  final names = match == null ? ['x.zip'] : [
    zip ?? updateZipName(match.group(1)!, int.parse(match.group(2)!)),
  ];
  return {
    'tag_name': tag,
    'draft': draft,
    'assets': [
      for (final name in names) ...[
        {'name': name, 'size': size, 'browser_download_url': '$base$tag/$name'},
        {'name': '$name.sha256', 'size': 90, 'browser_download_url': '$base$tag/$name.sha256'},
        if (signature) {'name': '$name.sig', 'size': 512, 'browser_download_url': '$base$tag/$name.sig'},
        if (manifest) {'name': '$name.release', 'size': 200, 'browser_download_url': '$base$tag/$name.release'},
        if (manifest) {'name': '$name.release.sig', 'size': 512, 'browser_download_url': '$base$tag/$name.release.sig'},
      ],
    ],
  };
}

void main() {
  test('Picks the newest Windows build above the installed one', () {
    final picked = pickUpdate([
      release('windows-0.1.8-dev-b23'),
      release('windows-0.1.10-dev-b25'),
      release('android-0.3.14-dev-b26'),
      release('windows-0.1.9-dev-b24'),
    ], 23)!;
    expect(picked.build, 25);
    expect(picked.version, '0.1.10-dev');
    expect(picked.package.toString(), '${_base}windows-0.1.10-dev-b25/MOST-Windows-0.1.10-dev-b25.zip');
    expect(picked.signature.path, endsWith('.zip.sig'));
  });

  test('Unsigned, foreign or malformed releases are skipped', () {
    for (final bad in [
      release('windows-0.1.9-dev-b30', draft: true),
      release('windows-0.1.9-dev-b30', signature: false),
      // Releases without a signed manifest (before 0.1.24) are never offered.
      release('windows-0.1.9-dev-b30', manifest: false),
      release('windows-0.1.9-dev-b30', zip: 'other.zip'),
      release('windows-0.1.9-dev-b30', size: 0),
      release('windows-0.1.9-dev-b30', size: maxUpdateBytes + 1),
      release('windows-0.1.9-dev-b30', base: 'https://github.com/someone/fork/releases/download/'),
      release('android-0.3.14-dev-b30'),
      release('windows-../x-b30'),
    ]) {
      expect(pickUpdate([bad], 1), isNull, reason: '$bad');
    }
    expect(pickUpdate([release('windows-0.1.8-dev-b23')], 23), isNull);
    expect(pickUpdate({'message': 'rate limited'}, 1), isNull);
  });

  test('The signed release manifest must name exactly this package', () {
    final target = pickUpdate([release('windows-0.1.24-dev-b39')], 38)!;
    const hex = 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad';
    String text({String product = 'MOST-Windows', String version = '0.1.24-dev', String build = '39',
        String file = 'MOST-Windows-0.1.24-dev-b39.zip', String extra = ''}) =>
        'product=$product\nversion=$version\nbuild=$build\nfile=$file\nsha256=$hex\n$extra';
    expect(checkReleaseManifest(text(), target), 'ungWv48Bz+pBQUDeXa4iI7ADYaOWF3qctBD/YfIAFa0=');
    // An older signed package relabelled as a newer build is rejected.
    expect(checkReleaseManifest(text(build: '35'), target), isNull);
    expect(checkReleaseManifest(text(version: '0.1.20-dev'), target), isNull);
    expect(checkReleaseManifest(text(file: 'MOST-Windows-0.1.20-dev-b35.zip'), target), isNull);
    expect(checkReleaseManifest(text(product: 'MOST-Android'), target), isNull);
    expect(checkReleaseManifest(text(extra: 'build=40\n'), target), isNull);
    expect(checkReleaseManifest('', target), isNull);
  });

  test('sha256sum output is converted to Base64', () {
    const hex = 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad';
    expect(parseChecksum('$hex  MOST-Windows-0.1.8-dev-b23.zip'), 'ungWv48Bz+pBQUDeXa4iI7ADYaOWF3qctBD/YfIAFa0=');
    expect(parseChecksum('nope'), isNull);
  });

  test('Only a signature from the update key is accepted', () async {
    final pair = await native.RsassaPkcs1V15PrivateKey.generateKey(2048, BigInt.from(65537), native.Hash.sha256);
    final other = await native.RsassaPkcs1V15PrivateKey.generateKey(2048, BigInt.from(65537), native.Hash.sha256);
    final spki = await pair.publicKey.exportSpkiKey();
    final data = utf8.encode('MOST package');
    final signature = await pair.privateKey.signBytes(data);
    expect(await verifyUpdateSignature(spki, signature, data), isTrue);
    expect(await verifyUpdateSignature(spki, signature, utf8.encode('MOST packagE')), isFalse);
    expect(await verifyUpdateSignature(spki, await other.privateKey.signBytes(data), data), isFalse);
    expect(await verifyUpdateSignature(spki, const [], data), isFalse);
    expect(await verifyUpdateSignature(const [], signature, data), isFalse);
    expect(await verifyUpdateSignature(hexBytes('00ff'), signature, data), isFalse);
  });

  test('The replacement script marks its start, waits, verifies and always restarts', () {
    final script = updateScript();
    final lines = script.trim().split('\n');
    expect(lines.indexWhere((l) => l.contains("'started'")),
      lessThan(lines.indexWhere((l) => l.contains('ErrorActionPreference'))));
    expect(script, contains('Wait-Process -Id \$ProcessId'));
    expect(script, contains('[System.IO.Compression.ZipFile]::ExtractToDirectory(\$Package, \$stage)'));
    expect(script, isNot(contains('Expand-Archive')));
    expect(script, contains('robocopy \$stage \$Target /E /IS /IT'));
    expect(script, contains("if (\$LASTEXITCODE -ge 8)"));
    expect(script, contains('Copy-Item -LiteralPath \$current -Destination \$copy'));
    expect(script, contains('[System.IO.Directory]::EnumerateFiles(\$stage'));
    expect(script, contains('Copy-Item -LiteralPath (Join-Path \$backup \$relative)'));
    expect(script, contains('} finally {\n  if (-not \$NoStart) { Start-Process'));
    expect(script, isNot(contains('/MIR')));
    expect(script, isNot(contains('Remove-Item -LiteralPath \$Target')));
  });

  test('The launcher starts the script through WMI with quoted paths', () {
    final launcher = launcherScript(script: r"C:\Users\O'Neil\AppData\Local\MOST\update\apply-update.ps1",
      processId: 4242, package: r'C:\Users\a b\MOST-24.zip', target: r'D:\Apps\MOST app', exe: 'most.exe');
    expect(launcher, contains('Invoke-CimMethod -ClassName Win32_Process -MethodName Create'));
    expect(launcher, contains("O''Neil"));
    expect(launcher, contains('-ProcessId 4242'));
    expect(launcher, contains(r'-Target "D:\Apps\MOST app"'));
    expect(launcher, contains(r'exit [int]$result.ReturnValue'));
    expect(launcher, contains('ShowWindow = [uint16]0'));
    expect(launcher, isNot(contains('-Scope')));
    final root = launcherScript(script: r'E:\update\apply-update.ps1', processId: 1,
      package: r'E:\update\MOST-29.zip', target: r'E:\', exe: 'most.exe');
    expect(root, contains(r'-Target "E:\."'));
  });

  group('ZIP update on Windows', () {
    late Directory root, app, work;
    setUp(() async {
      root = await Directory.systemTemp.createTemp('most update ');
      app = await Directory('${root.path}\\MOST Portable zażółć').create();
      work = await Directory('${root.path}\\work').create();
      for (final (name, text) in [
        ('most.exe', 'old exe'), ('data\\app.so', 'old app'), ('portable.flag', ''),
        ('Data\\settings.json', '{"deviceName":"Laptop"}'), ('notes.txt', 'user file'),
      ]) {
        await File('${app.path}\\$name').create(recursive: true);
        await File('${app.path}\\$name').writeAsString(text);
      }
    });
    tearDown(() async {
      if (await root.exists()) await root.delete(recursive: true);
    });

    Future<String> package(Map<String, String> files) async {
      final source = await Directory('${root.path}\\package').create();
      for (final entry in files.entries) {
        await File('${source.path}\\${entry.key}').create(recursive: true);
        await File('${source.path}\\${entry.key}').writeAsString(entry.value);
      }
      final zip = '${work.path}\\MOST-99.zip';
      final made = await Process.run('powershell.exe', ['-NoProfile', '-Command',
        "Add-Type -AssemblyName System.IO.Compression.FileSystem; "
        "[System.IO.Compression.ZipFile]::CreateFromDirectory('${source.path}', '$zip')"]);
      expect(made.exitCode, 0, reason: '${made.stderr}');
      return zip;
    }

    Future<String> apply(String zip) async {
      final script = File('${work.path}\\apply-update.ps1');
      await script.writeAsString(updateScript());
      final run = await Process.run('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', script.path,
        '-ProcessId', '-1', '-Package', zip, '-Target', app.path, '-Exe', 'most.exe', '-NoStart']);
      expect(run.exitCode, 0, reason: '${run.stderr}');
      expect(await File('${work.path}\\started').exists(), isTrue);
      return (await File('${work.path}\\update.log').readAsString()).trim();
    }

    String read(String name) => File('${app.path}\\$name').readAsStringSync();

    test('replaces the app files and keeps Data, portable.flag and user files', () async {
      final log = await apply(await package({'most.exe': 'new exe', 'data\\app.so': 'new app', 'extra.dll': 'new'}));
      expect(log, 'ok');
      expect(read('most.exe'), 'new exe');
      expect(read('data\\app.so'), 'new app');
      expect(read('extra.dll'), 'new');
      expect(read('Data\\settings.json'), '{"deviceName":"Laptop"}');
      expect(read('notes.txt'), 'user file');
      expect(File('${app.path}\\portable.flag').existsSync(), isTrue);
    });

    test('a package without most.exe changes nothing', () async {
      final log = await apply(await package({'data\\app.so': 'new app'}));
      expect(log, isNot('ok'));
      expect(read('most.exe'), 'old exe');
      expect(read('data\\app.so'), 'old app');
    });

    test('a file that cannot be read stops the update before any change', () async {
      final zip = await package({'most.exe': 'new exe', 'data\\app.so': 'new app'});
      final locked = await File('${app.path}\\data\\app.so').open(mode: FileMode.append);
      await locked.lock(FileLock.exclusive);
      var log = '';
      try {
        log = await apply(zip);
      } finally {
        await locked.unlock();
        await locked.close();
      }
      expect(log, isNot('ok'));
      expect(read('most.exe'), 'old exe', reason: log);
      expect(read('data\\app.so'), 'old app');
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('a failed copy brings back the previous files', () async {
      // The package adds a file to a folder where nothing may be created:
      // existing files are saved and replaced first, then the copy fails.
      final zip = await package({'most.exe': 'new exe', 'data\\app.so': 'new app', 'data\\new.dll': 'new'});
      final folder = '${app.path}\\data';
      final user = Platform.environment['USERNAME']!;
      expect((await Process.run('icacls', [folder, '/deny', '$user:(WD)'])).exitCode, 0);
      var log = '';
      try {
        log = await apply(zip);
      } finally {
        await Process.run('icacls', [folder, '/remove:d', user]);
      }
      expect(log, startsWith('restored'));
      expect(read('most.exe'), 'old exe', reason: log);
      expect(read('data\\app.so'), 'old app', reason: log);
      expect(read('Data\\settings.json'), '{"deviceName":"Laptop"}');
    }, timeout: const Timeout(Duration(minutes: 2)));
  }, skip: !Platform.isWindows);
}
