import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

// Resuming, free space and network checks without a connection. The same
// file runs on Windows and Android.

String _hash(int seed) => base64Encode(List<int>.filled(32, seed));

void main() {
  late Directory root;
  setUp(() async => root = await Directory.systemTemp.createTemp('most-reliability-'));
  tearDown(() async => root.delete(recursive: true));

  Future<File> staged(String folder, int bytes) async {
    final dir = await Directory('${root.path}${Platform.pathSeparator}$folder').create();
    final file = File('${dir.path}${Platform.pathSeparator}.most-part');
    await file.writeAsBytes(Uint8List(bytes));
    return file;
  }

  PartialRecord record(File file, {DateTime? saved, int size = 10 << 20, String name = 'film.mp4'}) =>
      PartialRecord(hash: _hash(1), size: size, name: name, path: file.path, root: root.path,
          saved: saved ?? DateTime.now().toUtc());

  test('A kept part is only ever MOST\'s own staging file', () async {
    final good = await staged('MOST-abc', 10);
    expect(PartialRecord.decode(record(good).encode()), isNotNull);
    // Edited preferences cannot point at user files or other folders.
    for (final path in [
      '${root.path}${Platform.pathSeparator}dokument.docx',
      '${root.path}${Platform.pathSeparator}Zdjęcia${Platform.pathSeparator}.most-part',
      '${root.path}${Platform.pathSeparator}MOST-abc${Platform.pathSeparator}plik.bin',
      '${root.path}${Platform.pathSeparator}MOST-a${Platform.pathSeparator}MOST-b${Platform.pathSeparator}.most-part',
    ]) {
      final row = jsonDecode(record(good).encode()) as Map<String, dynamic>;
      row['path'] = path;
      expect(PartialRecord.decode(jsonEncode(row)), isNull, reason: path);
    }
    final row = jsonDecode(record(good).encode()) as Map<String, dynamic>;
    row['hash'] = 'abc';
    expect(PartialRecord.decode(jsonEncode(row)), isNull);
    expect(PartialRecord.decode('nie json'), isNull);
  });

  test('Expired parts are deleted, fresh ones stay, user files are untouched', () async {
    final old = await staged('MOST-old', 100);
    final fresh = await staged('MOST-new', 200);
    final mine = File('${root.path}${Platform.pathSeparator}moje.txt')..writeAsStringSync('zostaje');
    final saved = <List<String>>[];
    final store = PartialStore(hours: 24)..persist = saved.add;
    store.keep(record(old, saved: DateTime.now().toUtc().subtract(const Duration(hours: 25))));
    store.keep(record(fresh, name: 'inny.mp4'));
    expect(store.count, 2);
    expect(await store.bytes(), 300);
    await store.purge();
    expect(store.count, 1);
    expect(old.existsSync(), isFalse);
    expect(old.parent.existsSync(), isFalse);
    expect(fresh.existsSync(), isTrue);
    expect(mine.readAsStringSync(), 'zostaje');
    // Turning resuming off deletes everything that was kept.
    store.hours = 0;
    expect(store.find(_hash(1), 10 << 20, 'inny.mp4', root.path), isNull);
    await store.purge();
    expect(store.count, 0);
    expect(fresh.existsSync(), isFalse);
    expect(saved.last, isEmpty);
    // The list in preferences can be loaded again.
    final again = PartialStore();
    again.load([record(await staged('MOST-x', 5)).encode(), 'zepsute']);
    expect(again.count, 1);
  });

  test('A download in progress is never purged and not counted', () async {
    final active = await staged('MOST-busy', 50);
    final store = PartialStore(hours: 1);
    final row = record(active, saved: DateTime.now().toUtc().subtract(const Duration(hours: 5)));
    store.track(row);
    expect(store.count, 0);
    expect(await store.bytes(), 0);
    await store.purge();
    expect(active.existsSync(), isTrue);
    expect(store.rows, [row]);
    store.untrack(row);
    expect(store.rows, isEmpty);
    expect(active.existsSync(), isTrue, reason: 'untrack forgets, it does not delete');
  });

  test('Cleaning while transfers start and end never touches a part in use', () async {
    final store = PartialStore(hours: 1);
    final long = DateTime.now().toUtc().subtract(const Duration(hours: 5));
    final old = [for (var i = 0; i < 6; i++) record(await staged('MOST-p$i', 20), saved: long, name: '$i.mp4')];
    final fresh = [for (var i = 6; i < 12; i++) record(await staged('MOST-p$i', 20), name: '$i.mp4')];
    [...old, ...fresh].forEach(store.keep);
    final cleaning = store.purge();
    final counting = store.bytes();
    // Meanwhile one old part is taken over, one is dropped and one starts.
    store.busy.add(old.first);
    store.untrack(fresh.first);
    store.track(record(await staged('MOST-next', 20), name: 'nowy.mp4'));
    await cleaning;
    await counting;
    expect(old.first.file.existsSync(), isTrue);
    expect(store.rows, contains(old.first));
    for (final row in old.skip(1)) {
      expect(row.file.existsSync(), isFalse, reason: row.name);
    }
    for (final row in fresh) {
      expect(row.file.existsSync(), isTrue, reason: row.name);
    }
  });

  test('A part matches only the same file, size, name and folder', () async {
    final file = await staged('MOST-m', 10);
    final store = PartialStore()..keep(record(file));
    expect(store.find(_hash(1), 10 << 20, 'film.mp4', root.path), isNotNull);
    expect(store.find(_hash(2), 10 << 20, 'film.mp4', root.path), isNull);
    expect(store.find(_hash(1), (10 << 20) + 1, 'film.mp4', root.path), isNull);
    expect(store.find(_hash(1), 10 << 20, 'inny.mp4', root.path), isNull);
    expect(store.find(_hash(1), 10 << 20, 'film.mp4', '${root.path}${Platform.pathSeparator}inny'), isNull);
  });

  test('IncomingFile keeps a large interrupted part and restores it', () async {
    const size = 3 * 1024 * 1024;
    final data = Uint8List.fromList(List<int>.generate(size, (i) => (i * 7) & 255));
    final first = IncomingFile(size, binary: true, staging: root);
    for (var offset = 0; offset < 2 * 1024 * 1024; offset += 65536) {
      await first.appendChunk(offset, Uint8List.sublistView(data, offset, offset + 65536));
    }
    final path = await first.keep();
    expect(path, isNotNull);
    expect(File(path!).lengthSync(), 2 * 1024 * 1024);

    final second = IncomingFile(size, binary: true, resume: File(path));
    final from = await second.restore();
    expect(from, 2 * 1024 * 1024);
    for (var offset = from; offset < size; offset += 65536) {
      await second.appendChunk(offset, Uint8List.sublistView(data, offset, offset + 65536));
    }
    final hasher = FileDigest(size: size);
    await hasher.add(data);
    final digest = await hasher.base64();
    final target = await Directory('${root.path}${Platform.pathSeparator}cel').create();
    File? saved;
    await second.save(destination: target, name: 'wynik.bin', expectedHash: digest,
        active: () => true, onSaved: (file) async => saved = file);
    expect(saved, isNotNull);
    expect(await saved!.readAsBytes(), data);
  });

  test('Binary writes batch on disk and keep the exact tail across a disconnect', () async {
    const size = 2 * 1024 * 1024 + 17;
    final data = Uint8List.fromList(List.generate(size, (i) => i % 251));
    final first = IncomingFile(size, binary: true, staging: root);
    final path = (await first.stagedPath())!;
    const split = 1024 * 1024 + 23;
    Future<void> feed(IncomingFile file, int end) async {
      while (file.length < end) {
        final next = (file.length + 60001).clamp(0, end);
        await file.appendChunk(file.length, Uint8List.sublistView(data, file.length, next));
      }
    }
    await feed(first, split);
    expect(await File(path).length(), inInclusiveRange(split - 4 * binaryChunkBytes, split - 1));
    expect(await first.keep(), path);
    expect(await File(path).length(), split);
    final second = IncomingFile(size, binary: true, resume: File(path));
    expect(await second.restore(), split);
    await feed(second, size);
    // A final write failure must surface while the download can still resume.
    expect(await File(path).length(), size);
    final hash = FileDigest(size: size);
    await hash.add(data);
    await second.save(destination: root, name: 'tail.bin', expectedHash: await hash.base64(),
        active: () => true, onSaved: (file) async => expect(await file.readAsBytes(), data));
  });

  test('Cancelling a buffered download removes its staging file', () async {
    final file = IncomingFile(2 << 20, binary: true, staging: root);
    final path = (await file.stagedPath())!;
    await file.appendChunk(0, Uint8List(binaryChunkBytes));
    await file.discard();
    expect(await File(path).exists(), isFalse);
  });

  test('A complete but unsaved file can be kept and saved later', () async {
    const size = 2 * 1024 * 1024;
    final data = Uint8List.fromList(List<int>.generate(size, (i) => (i * 13) & 255));
    final first = IncomingFile(size, binary: true, staging: root);
    for (var offset = 0; offset < size; offset += 65536) {
      await first.appendChunk(offset, Uint8List.sublistView(data, offset, offset + 65536));
    }
    final path = await first.keep();
    expect(path, isNotNull);
    final again = IncomingFile(size, binary: true, resume: File(path!));
    expect(await again.restore(), size);
    final hasher = FileDigest(size: size);
    await hasher.add(data);
    File? saved;
    await again.save(destination: root, name: 'gotowy.bin', expectedHash: await hasher.base64(),
        active: () => true, onSaved: (file) async => saved = file);
    expect(await saved!.readAsBytes(), data);
  });

  test('The sender continues exactly at the resume offset', () async {
    const size = 300 * 1024 + 7;
    final data = Uint8List.fromList(List<int>.generate(size, (i) => (i * 31 + 5) & 255));
    final path = File('${root.path}${Platform.pathSeparator}zrodlo.bin')..writeAsBytesSync(data);
    final source = TransferSource(PlatformFile(name: 'zrodlo.bin', size: size, path: path.path));
    for (final start in [0, 1, 65536, 100000, size - 1, size]) {
      final out = <int>[];
      await for (final chunk in source.chunks(binary: true, start: start)) {
        expect(chunk.length, lessThanOrEqualTo(64 * 1024));
        out.addAll(chunk);
      }
      expect(out, data.sublist(start), reason: 'start $start');
    }
    // An offset outside the file is a protocol error, never a short file.
    await expectLater(source.chunks(start: size + 1).toList(), throwsFormatException);
    await expectLater(source.chunks(start: -1).toList(), throwsFormatException);
  });

  test('A kept part longer than the offered file is not used', () async {
    final file = await staged('MOST-long', 3 * 1024 * 1024);
    final incoming = IncomingFile(2 * 1024 * 1024, binary: true, resume: file);
    await expectLater(incoming.restore(), throwsFormatException);
    await incoming.discard();
  });

  test('Leftovers of a crash are removed, nothing else is touched', () async {
    final orphan = await staged('MOST-orphan', 100);
    final kept = await staged('MOST-kept', 100);
    final store = PartialStore()..keep(record(kept));
    final finished = await Directory('${root.path}${Platform.pathSeparator}MOST-done').create();
    final photo = File('${finished.path}${Platform.pathSeparator}zdjecie.jpg')..writeAsStringSync('x');
    final mixed = await staged('MOST-mixed', 100);
    final extra = File('${mixed.parent.path}${Platform.pathSeparator}notatka.txt')..writeAsStringSync('y');
    final user = await Directory('${root.path}${Platform.pathSeparator}Moje').create();
    final lookalike = File('${user.path}${Platform.pathSeparator}.most-part')..writeAsStringSync('z');
    final nested = await Directory('${finished.path}${Platform.pathSeparator}MOST-inner').create();
    final deep = File('${nested.path}${Platform.pathSeparator}.most-part')..writeAsStringSync('w');

    expect(await removeOrphanParts(root, store), 1);
    expect(orphan.existsSync(), isFalse);
    expect(orphan.parent.existsSync(), isFalse);
    for (final file in [kept, photo, mixed, extra, lookalike, deep]) {
      expect(file.existsSync(), isTrue, reason: file.path);
    }
    expect(await removeOrphanParts(Directory('${root.path}${Platform.pathSeparator}brak'), store), 0);
  });

  test('A received file can never be named like MOST\'s staging file', () {
    expect(validTransferName('.most-part'), isFalse);
    expect(validTransferName('.MOST-PART'), isFalse);
    expect(validTransferName('plik.most-part'), isTrue);
    expect(validTransferName('.most-part.txt'), isTrue);
  });

  test('A small part is not worth keeping', () async {
    final file = IncomingFile(4 * 1024 * 1024, binary: true, staging: root);
    await file.appendChunk(0, Uint8List(65536));
    expect(await file.keep(), isNull);
    expect(root.listSync(recursive: true).whereType<File>(), isEmpty);
  });

  test('File icons follow the extension, case does not matter', () {
    expect(fileKind('Tatry.JPG'), FileKind.image);
    expect(fileKind('film.mp4'), FileKind.video);
    expect(fileKind('3dicons-png-dynamic-1.0.0.zip'), FileKind.archive);
    expect(fileKind('umowa.pdf'), FileKind.pdf);
    expect(fileKind('MOST.apk'), FileKind.app);
    expect(fileKind('budzet.xlsx'), FileKind.sheet);
    expect(fileKind('.most-part'), FileKind.other);
    expect(fileKind('bez_rozszerzenia'), FileKind.other);
    expect(fileKind('kropka.'), FileKind.other);
  });

  test('File checksums: background, remembered, native first with a Dart fallback', () async {
    addTearDown(() => nativeFileHash = null);
    const size = 9 * 1024 * 1024 + 3;
    final data = Uint8List.fromList(List<int>.generate(size, (i) => (i * 7 + 1) & 255));
    final file = File('${root.path}${Platform.pathSeparator}duzy.bin')..writeAsBytesSync(data);
    final reference = FileDigest(size: size);
    await reference.add(data);
    final expected = await reference.base64();

    // A failing native checksum falls back to Dart.
    var nativeCalls = 0;
    nativeFileHash = (path, progress) async {
      nativeCalls++;
      throw const FormatException('unavailable');
    };
    FileHashes.warm(file.path, size);
    var seen = 0;
    expect(await FileHashes.hash(file.path, size, (done) => seen = done), expected);
    expect(nativeCalls, 1);
    expect(seen, size);
    // Remembered: no second computation.
    expect(await FileHashes.hash(file.path, size, (_) {}), expected);
    expect(nativeCalls, 1);
    // A wrong size is never served from the cache.
    expect(await FileHashes.hash(file.path, size + 1, (_) {}), isNull);

    // After a failed send the digest is computed again, natively this time.
    FileHashes.forget(file.path);
    nativeFileHash = (path, progress) async {
      nativeCalls++;
      progress(size);
      return expected;
    };
    expect(await FileHashes.hash(file.path, size, (_) {}), expected);
    expect(nativeCalls, 2);

    // A changed file (new time) is hashed again.
    file.setLastModifiedSync(DateTime.now().add(const Duration(minutes: 1)));
    expect(await FileHashes.hash(file.path, size, (_) {}), expected);
    expect(nativeCalls, 3);
  });

  test('Offering a file uses the remembered checksum', () async {
    addTearDown(() => nativeFileHash = null);
    const size = 8 * 1024 * 1024;
    final file = File('${root.path}${Platform.pathSeparator}oferta.bin')..writeAsBytesSync(Uint8List(size));
    final reference = FileDigest(size: size);
    await reference.add(Uint8List(size));
    final expected = await reference.base64();
    nativeFileHash = null;
    final source = TransferSource(PlatformFile(name: 'oferta.bin', size: size, path: file.path));
    expect(await source.prepare((_) {}), expected);
  });

  test('Free space accounts for the part already received', () {
    const mb = 1024 * 1024;
    expect(requiredSpace(100 * mb, 0), 116 * mb);
    expect(requiredSpace(100 * mb, 60 * mb), 56 * mb);
    // Android: private copy plus the copy made by the save dialog.
    expect(requiredSpace(100 * mb, 0, copiedAfterwards: true), 216 * mb);
  });

  test('A port held by another socket is recognised on every platform', () {
    expect(portInUse(const SocketException('bind', osError: OSError('Address already in use', 98))), isTrue);
    expect(portInUse(const SocketException('bind', osError: OSError('Address already in use', 48))), isTrue);
    expect(portInUse(const SocketException('bind', osError: OSError('Only one usage', 10048))), isTrue);
    expect(portInUse(const SocketException('bind', osError: OSError('Refused', 111))), isFalse);
    expect(portInUse(const FormatException('x')), isFalse);
  });

  test('Network changes are noticed by address, not by order', () {
    expect(sameAddresses({'192.168.1.5', '10.0.0.2'}, {'10.0.0.2', '192.168.1.5'}), isTrue);
    expect(sameAddresses({'192.168.1.5'}, {'192.168.0.7'}), isFalse);
    expect(sameAddresses({'192.168.1.5'}, <String>{}), isFalse);
  });

  test('The system checks an open link, so a vanished device is noticed', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final accepted = server.first;
    final link = await Socket.connect(server.address, server.port);
    final other = await accepted;
    int read(int level, int option) => ByteData.sublistView(
        link.getRawOption(RawSocketOption(level, option, Uint8List(4)))).getInt32(0, Endian.host);
    try {
      expect(watchLink(link), isTrue);
      final options = Platform.isWindows ? [(6, 3), (6, 17), (6, 16), (0xffff, 8)]
          : Platform.isLinux ? [(6, 4), (6, 5), (6, 6), (1, 9)] : null;
      if (options != null) {
        final set = [for (final (level, option) in options) read(level, option)];
        expect(set.take(3), [linkIdleSeconds, linkProbeSeconds, linkProbes]);
        expect(set.last, isNot(0));
      }
      // Longer than a short loss of Wi-Fi, shorter than the transfer timeout.
      expect(linkIdleSeconds + linkProbeSeconds * linkProbes, inInclusiveRange(60, 119));
    } finally {
      link.destroy();
      other.destroy();
      await server.close();
    }
    // A link that is already closed must not stop the session code.
    expect(watchLink(link), isFalse);
  });

  test('The speed of a resumed transfer counts only new bytes', () {
    final meter = TransferMeter()..start(50 * 1024 * 1024);
    meter.sample(1000, 50 * 1024 * 1024 + 10 * 1024 * 1024);
    expect(meter.recent, 10 * 1024 * 1024);
    expect(meter.eta(60 * 1024 * 1024), isNull);
  });
}
