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
  test('Windows build 52 accepts the beta build 53 and its matching manifest', () {
    final releases = [
      release('windows-0.1.37-dev-b52'),
      release('windows-0.4.0-beta-b53')..['prerelease'] = true,
    ];
    final target = pickUpdate(releases, 52)!;
    expect(target.version, '0.4.0-beta');
    expect(target.build, 53);
    expect(pickUpdate(releases, 53), isNull);
    const manifest = 'product=MOST-Windows\nversion=0.4.0-beta\nbuild=53\n'
        'file=MOST-Windows-0.4.0-beta-b53.zip\n'
        'sha256=ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad\n';
    expect(checkReleaseManifest(manifest, target), 'ungWv48Bz+pBQUDeXa4iI7ADYaOWF3qctBD/YfIAFa0=');
    expect(checkReleaseManifest(manifest.replaceFirst('version=0.4.0-beta', 'version=0.4.0'), target), isNull);
  });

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

  test('The replacement script saves, plans, then replaces, and always restarts', () {
    final script = updateScript();
    // Windows PowerShell reads a script without a byte order mark in the local code page.
    expect(script.codeUnits.every((c) => c < 128), isTrue);
    int at(String text) {
      expect(script, contains(text));
      return script.indexOf(text);
    }
    final order = [
      at("(Join-Path \$work 'running'), 'OpenOrCreate', 'ReadWrite', 'None'"),
      at("(Join-Path \$work 'started'), \$word"),
      at('Wait-Process -Id \$ProcessId'),
      at('\$guard.Lock(0, 1)'),
      at("throw 'Not enough free space.'"),
      at('[System.IO.Compression.ZipFile]::ExtractToDirectory(\$Package, \$stage)'),
      at('Copy-Durable \$current \$copy'),
      at('Write-Durable \$plan \$text'),
      at('Invoke-Retry 10 { Move-Over \$path }'),
      at('Restore-Previous \$rows\n    if'),
      at('if (\$start) {\n    try { Start-Process'),
    ];
    expect(order, [...order]..sort());
    expect(script, isNot(contains('Expand-Archive')));
    expect(script, isNot(contains('robocopy')));
    expect(script, isNot(contains('Remove-Item -LiteralPath \$Target')));
  });

  test('The launcher starts the script through WMI with quoted paths', () {
    final launcher = launcherScript(script: r"C:\Users\Łódź\O'Neil\AppData\Local\MOST\update\apply-update.ps1",
      processId: 4242, package: r'C:\Users\a b\MOST-24.zip', target: r'D:\Apps\MOST app', exe: 'most.exe');
    expect(launcher, contains('Invoke-CimMethod -ClassName Win32_Process -MethodName Create'));
    expect(utf8.encode(launcher).take(3), [0xef, 0xbb, 0xbf]);
    expect(launcher, contains(r"Łódź\O''Neil"));
    expect(launcher, contains('-ProcessId 4242'));
    expect(launcher, contains(r'-Target "D:\Apps\MOST app"'));
    expect(launcher, contains(r'exit [int]$result.ReturnValue'));
    expect(launcher, contains('ShowWindow = [uint16]0'));
    expect(launcher, isNot(contains('-Recover')));
    final root = launcherScript(script: r'E:\update\apply-update.ps1', processId: 1,
      package: r'E:\update\MOST-29.zip', target: r'E:\', exe: 'most.exe', from: 45, to: 46, recover: true);
    expect(root, contains(r'-Target "E:\."'));
    expect(root, contains('-From 45 -To 46 -Recover'));
  });

  group('The result of an update', () {
    late Directory root, app, work;
    setUp(() async {
      root = await Directory.systemTemp.createTemp('most result ');
      app = await Directory('${root.path}/app').create();
      work = await Directory('${root.path}/update').create();
    });
    tearDown(() async {
      if (await root.exists()) await root.delete(recursive: true);
    });

    Future<void> write(String name, String text) => File('${work.path}/$name').writeAsString(text);
    Future<void> plan({String? target}) =>
        write('plan.txt', 'flit-update 1\nfrom=45\nto=46\ntarget=${target ?? app.path}\nfile|AA|BB|most.exe\n');
    Future<String?> result({int build = 46}) =>
        UpdateController.lastResult(dir: work, target: app.path, build: build);

    test('downloads preserve pending plans across copies until the target is gone', () async {
      await plan();
      await write('most-copy', 'old');
      for (final log in ['', 'incomplete\r\nmost.exe']) {
        if (log.isNotEmpty) await write('update.log', log);
        expect(await UpdateController.prepareDownload(work, root.path), 'pending');
        expect(await UpdateController.prepareDownload(work, app.path), 'incomplete');
        expect(File('${work.path}/most-copy').readAsStringSync(), 'old');
      }
      await app.delete();
      expect(await UpdateController.prepareDownload(work, root.path), isNull);
      expect(work.existsSync(), isFalse);
    });

    for (final startup in [true, false]) {
      test('archive a broken plan (startup: $startup)', () async {
        await write('plan.txt', 'flit-update 1');
        await write('started', 'started');
        if (startup) expect(await result(), 'failed');
        expect(await UpdateController.prepareDownload(work, app.path), isNull);
        expect(await result(), isNull);
        final archived = (await root.list(recursive: true).toList()).whereType<File>();
        expect(archived.any((f) => f.readAsStringSync() == 'flit-update 1'), isTrue);
      });
    }

    for (final (build, replaced) in [(48, false), (48, true), (45, true)]) {
      test('manual ZIP $build after replaced=$replaced frees the workspace', () async {
        await plan();
        if (replaced) await write('update.log', 'replaced');
        expect(await result(build: build), 'failed');
        expect(await result(build: build), isNull);
        expect(await UpdateController.prepareDownload(work, app.path), isNull);
      });
    }

    test('verified replacement never blocks another download', () async {
      for (final path in [app.path, root.path]) {
        await work.create();
        await plan();
        await write('update.log', 'replaced');
        expect(await UpdateController.prepareDownload(work, path), isNull);
      }
    });

    test('a write probe never reuses a user file', () async {
      final existing = File('${app.path}/.most-write-test');
      await existing.writeAsString('mine');
      await UpdateController.probeWrite(app);
      expect(await existing.readAsString(), 'mine');
      expect(await app.list().length, 1);
    });

    test('only the new version itself confirms the update', () async {
      await plan();
      await write('update.log', 'replaced');
      expect(await result(), 'ok');
      expect(work.existsSync(), isFalse);
      await work.create();
      await plan();
      await write('update.log', 'replaced');
      expect(await result(build: 45), 'failed');
      expect(work.existsSync(), isFalse);
    });

    test('says what happened to the files', () async {
      for (final (log, expected) in [
        ('restored\r\nerror', 'restored'), ('unchanged error\r\nx', 'unchanged'),
        ('unchanged space\r\nx', 'space'), ('unchanged busy\r\nx', 'busy'), ('ok\r\n', 'ok'), ('odd', 'failed'),
      ]) {
        await work.create();
        await write('update.log', log);
        expect(await result(build: 45), expected);
        expect(work.existsSync(), isFalse, reason: log);
      }
      expect(await result(), isNull);
    });

    test('an unfinished update keeps the saved files', () async {
      await plan();
      await write('most-copy', 'old exe');
      expect(await result(), 'incomplete');
      await write('update.log', 'incomplete\r\nmost.exe');
      expect(await result(), 'incomplete');
      expect(File('${work.path}/most-copy').existsSync(), isTrue);
      expect(File('${work.path}/plan.txt').existsSync(), isTrue);
      expect(File('${work.path}/update.log').existsSync(), isFalse);
      expect(File('${work.path}/update-failed.log').readAsStringSync(), contains('most.exe'));
    });

    test('an update of another copy is left alone', () async {
      await plan(target: root.path);
      await write('update.log', 'replaced');
      expect(await result(), isNull);
      expect(File('${work.path}/update.log').existsSync(), isTrue);
    });

    test('a folder left by the script of 0.1.30', () async {
      await write('started', 'started');
      // That script may still be at work.
      expect(await result(), isNull);
      expect(work.existsSync(), isTrue);
      await File('${work.path}/started').setLastModified(DateTime.now().subtract(const Duration(hours: 1)));
      expect(await result(), 'unfinished');
      expect(work.existsSync(), isFalse);
      // The new script stopped before its plan, so before any change.
      await work.create();
      await write('started', 'started');
      await write('running', '');
      expect(await result(), 'unchanged');
    });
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

    List<String> arguments(String zip, {bool recover = false}) => ['-NoProfile', '-ExecutionPolicy', 'Bypass',
      '-File', '${work.path}\\apply-update.ps1', '-ProcessId', '-1', '-Package', zip, '-Target', app.path,
      '-Exe', 'most.exe', '-From', '45', '-To', '46', if (recover) '-Recover', '-NoStart'];

    Future<String> apply(String zip, {bool recover = false, String? script}) async {
      await File('${work.path}\\apply-update.ps1').writeAsString(script ?? updateScript());
      final run = await Process.run('powershell.exe', arguments(zip, recover: recover));
      expect(run.exitCode, 0, reason: '${run.stderr}');
      expect(await File('${work.path}\\started').exists(), isTrue);
      return (await File('${work.path}\\update.log').readAsString()).trim();
    }

    // Another program that lets others read the file, but not replace it.
    Future<Process> hold(String name) async {
      final holder = await Process.start('powershell.exe', ['-NoProfile', '-Command',
        "\$f = [IO.File]::Open('${app.path}\\$name', 'Open', 'Read', 'Read'); 'held'; \$null = [Console]::ReadLine()"]);
      await holder.stdout.firstWhere((part) => String.fromCharCodes(part).contains('held'));
      return holder;
    }

    Future<void> release(Process holder) async {
      holder.kill();
      await holder.exitCode;
    }

    // Every file with its text, to compare the folder before and after.
    Map<String, String> files() => {
      for (final file in app.listSync(recursive: true).whereType<File>())
        file.path.substring(app.path.length): file.readAsStringSync(),
    };

    String read(String name) => File('${app.path}\\$name').readAsStringSync();

    test('PowerShell 5 reads the launcher path with accents and an apostrophe', () async {
      final script = File('${work.path}\\start-update.ps1');
      final path = "${app.path}\\Łódź\\O'Neil";
      final source = launcherScript(script: 'test.ps1', processId: 1, package: 'test.zip',
          target: path, exe: 'most.exe');
      // Read the command as a PowerShell string without invoking WMI.
      final literal = source.split('CommandLine = ').last.split('; ProcessStartupInformation').first;
      await script.writeAsString('${source[0]}[IO.File]::WriteAllText((Join-Path \$PSScriptRoot "out"), $literal)');
      final run = await Process.run('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', script.path]);
      expect(run.exitCode, 0, reason: '${run.stderr}');
      expect(await File('${work.path}\\out').readAsString(), contains(path));
    });

    test('a partial temp file cannot block the next recovery', () async {
      final zip = await package({'most.exe': 'new exe'});
      expect(await apply(zip), 'replaced');
      final plan = await File('${work.path}\\plan.txt').readAsString();
      final suffix = RegExp(r'suffix=(\.flit-[a-f0-9]{32})').firstMatch(plan)![1]!;
      final other = File('${app.path}\\most.exe$suffix');
      await other.writeAsString('partial');
      await File('${work.path}\\update.log').delete();
      await File('${app.path}\\most.exe').delete();
      expect(await apply(zip, recover: true), startsWith('restored'));
      expect(read('most.exe'), 'old exe');
      expect(await other.readAsString(), 'partial');
    });

    test('a legacy plan restores the app without claiming a fixed suffix', () async {
      final zip = await package({'most.exe': 'new exe'});
      await File('${app.path}\\most.exe.flit-new').writeAsString('mine');
      expect(await apply(zip), 'replaced');
      final plan = File('${work.path}\\plan.txt');
      final text = await plan.readAsString();
      final nonce = RegExp(r'^suffix=\.flit-[a-f0-9]{32}\n', multiLine: true);
      expect(nonce.hasMatch(text), isTrue);
      await plan.writeAsString(text.replaceFirst(nonce, ''));
      await File('${work.path}\\update.log').delete();
      await File('${app.path}\\most.exe').delete();
      expect(await apply(zip, recover: true), startsWith('restored'));
      expect(read('most.exe'), 'old exe');
      expect(read('most.exe.flit-new'), 'mine');
    });

    test('replaces the app files and keeps Data, portable.flag and user files', () async {
      final log = await apply(await package({'most.exe': 'new exe', 'data\\app.so': 'new app', 'extra.dll': 'new'}));
      expect(log, 'replaced');
      expect(files().keys.where((name) => name.endsWith('.flit-new')), isEmpty);
      expect(read('most.exe'), 'new exe');
      expect(read('data\\app.so'), 'new app');
      expect(read('extra.dll'), 'new');
      expect(read('Data\\settings.json'), '{"deviceName":"Laptop"}');
      expect(read('notes.txt'), 'user file');
      expect(File('${app.path}\\portable.flag').existsSync(), isTrue);
    });

    test('a package without most.exe changes nothing', () async {
      final log = await apply(await package({'data\\app.so': 'new app'}));
      expect(log, startsWith('unchanged error'));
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
      expect(log, startsWith('unchanged error'));
      expect(read('most.exe'), 'old exe', reason: log);
      expect(read('data\\app.so'), 'old app');
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('a failed copy brings back the previous files', () async {
      // The package adds a file to a folder where nothing may be created.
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

    const update = {'most.exe': 'new exe', 'data\\app.so': 'new app', 'extra.dll': 'new', 'data\\sub\\n.txt': 'new'};

    test('an error half way removes the added files and brings back the rest', () async {
      final zip = await package(update);
      final before = files();
      final holder = await hold('data\\app.so');
      var log = '';
      try {
        log = await apply(zip);
      } finally {
        await release(holder);
      }
      expect(log, startsWith('restored'));
      expect(files(), before, reason: log);
      expect(Directory('${app.path}\\data\\sub').existsSync(), isFalse);
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('an interrupted update is undone, at the second attempt if need be', () async {
      final zip = await package(update);
      final before = files();
      await File('${work.path}\\apply-update.ps1').writeAsString(updateScript());
      final holder = await hold('data\\app.so');
      final script = await Process.start('powershell.exe', arguments(zip));
      var changed = false;
      for (var i = 0; i < 600 && !changed; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        try {
          changed = read('most.exe') == 'new exe';
        } on FileSystemException {
          // Being replaced right now.
        }
      }
      // As if the power went out.
      script.kill();
      await script.exitCode;
      await release(holder);
      expect(changed, isTrue);
      expect(read('extra.dll'), 'new');
      expect(File('${work.path}\\update.log').existsSync(), isFalse);

      final second = await hold('most.exe');
      var log = '';
      try {
        log = await apply(zip, recover: true);
      } finally {
        await release(second);
      }
      expect(log, startsWith('incomplete'));
      expect(log, contains('most.exe'));
      expect(await UpdateController.lastResult(dir: work, target: app.path, build: 45), 'incomplete');
      expect(await apply(zip, recover: true), startsWith('restored'));
      expect(files(), before);
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('nothing is replaced while MOST is open or the disk is full', () async {
      final zip = await package(update);
      final before = files();
      final lock = await File('${root.path}\\instance.lock').open(mode: FileMode.append);
      await lock.lock(FileLock.exclusive, 0, 1);
      try {
        expect(await apply(zip), startsWith('unchanged busy'));
      } finally {
        await lock.unlock(0, 1);
        await lock.close();
      }
      await File('${work.path}\\update.log').delete();
      final full = updateScript().replaceFirst(').AvailableFreeSpace', ').AvailableFreeSpace * 0');
      expect(await apply(zip, script: full), startsWith('unchanged space'));
      expect(files(), before);
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('two scripts at once: one works, the other leaves', () async {
      final zip = await package(update);
      await File('${work.path}\\apply-update.ps1').writeAsString(updateScript());
      final runs = await Future.wait([for (var i = 0; i < 2; i++) Process.run('powershell.exe', arguments(zip))]);
      expect([for (final run in runs) run.exitCode]..sort(), [0, 3]);
      expect(await File('${work.path}\\update.log').readAsString(), 'replaced');
    });
  }, skip: !Platform.isWindows);
}
