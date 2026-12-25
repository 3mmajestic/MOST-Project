import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

import 'clean.dart';

// Small pictures of photos: what gets one, the limits, and the icon otherwise.

Future<List<int>> _png(int width, int height) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(Rect.fromLTWH(0, 0, width / 1, height / 1), Paint()..color = const Color(0xff3366cc));
  final image = await recorder.endRecording().toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

Future<ui.Image> _dot() async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawColor(const Color(0xff3366cc), BlendMode.src);
  final picture = recorder.endRecording();
  final image = await picture.toImage(1, 1);
  picture.dispose();
  return image;
}

// The header of a PNG that claims to be [width] x [height], without its data.
List<int> _claims(int width, int height) {
  final file = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');
  void put(int at, int value) {
    for (var i = 0; i < 4; i++) {
      file[at + i] = value >> (24 - 8 * i) & 255;
    }
  }
  put(16, width);
  put(20, height);
  var crc = 0xffffffff;
  for (final byte in file.sublist(12, 29)) {
    crc ^= byte;
    for (var i = 0; i < 8; i++) {
      crc = crc & 1 == 1 ? crc >> 1 ^ 0xedb88320 : crc >> 1;
    }
  }
  put(29, crc ^ 0xffffffff);
  return file;
}

// A GIF of one colour a frame. Every pixel is a code of its own, so nothing
// has to be compressed here.
List<int> _gif(int width, int height, {required int frames}) {
  List<int> word(int value) => [value & 255, value >> 8];
  final file = [...ascii.encode('GIF89a'), ...word(width), ...word(height), 0xf6, 0, 0,
    for (var i = 0; i < 128; i++) ...[i * 2, 80, 160]];
  for (var frame = 0; frame < frames; frame++) {
    final codes = [
      for (var left = width * height; left > 0; left -= 100) ...[128, ...List.filled(min(left, 100), 5 + 40 * frame)],
      129,
    ];
    file.addAll([0x21, 0xf9, 4, 0, 10, 0, 0, 0, 0x2c, 0, 0, 0, 0, ...word(width), ...word(height), 0, 7]);
    for (var at = 0; at < codes.length; at += 255) {
      final part = codes.sublist(at, min(at + 255, codes.length));
      file.addAll([part.length, ...part]);
    }
    file.add(0);
  }
  return [...file, 0x3b];
}

void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('most-thumb-'));
  // A picture may still be open for a moment, and then Windows says no.
  tearDown(() => removeTestFolder(folder));
  String save(String name, List<int> bytes) =>
      (File('${folder.path}${Platform.pathSeparator}$name')..writeAsBytesSync(bytes)).path;

  test('Only common pictures of a sane size are considered', () {
    expect(canPreview('a.JPG', 5 << 20), isTrue);
    expect(canPreview('a.webp', 10), isTrue);
    for (final name in ['a.svg', 'a.heic', 'a.tiff', 'a.ico', 'a.pdf', 'a.exe', 'jpg', '.png']) {
      expect(canPreview(name, 10), isFalse, reason: name);
    }
    expect(canPreview('a.png', 0), isFalse);
    expect(canPreview('a.png', maxPictureFile + 1), isFalse);
    expect(previewPixels(12000, 9000, jpeg: true), isTrue);
    expect(previewPixels(12000, 9000, jpeg: false), isFalse);
    expect(previewPixels(65535, 65535, jpeg: true), isFalse);
    expect(previewPixels(30000, 10, jpeg: false), isFalse);
  });

  testWidgets('A picture is made smaller, and kept until the file changes', (tester) async {
    await tester.runAsync(() async {
      final path = save('foto.png', await _png(800, 400));
      final image = await Thumbnails.of('foto.png', path: path, side: 132);
      expect((image!.width, image.height), (264, 132));
      final again = await Thumbnails.of('foto.png', path: path, side: 132);
      expect(again!.isCloneOf(image), isTrue);
      image.dispose();
      again.dispose();
      File(path).writeAsBytesSync(await _png(100, 90));
      final changed = await Thumbnails.of('foto.png', path: path, side: 132);
      expect((changed!.width, changed.height), (100, 90));
      changed.dispose();
      // One remembered under an address no file has.
      Thumbnails.remember('content://saved/1', (await Thumbnails.of('foto.png', path: path, side: 264))!);
      final saved = await Thumbnails.of('foto.png', path: 'content://saved/1', side: 264);
      expect(saved!.width, 100);
      saved.dispose();
    });
  });

  // Two hundred rows of a list can each keep one.
  testWidgets('A long picture does not take many times more memory', (tester) async {
    await tester.runAsync(() async {
      for (final (width, height, small) in [
        (300, 300, (132, 132)), (1056, 264, (528, 132)), (1320, 132, (520, 52)),
        (2640, 132, (520, 26)), (132, 2640, (26, 520)), (2000, 100, (520, 26)),
      ]) {
        final name = '${width}x$height.png';
        final image = await Thumbnails.of(name, path: save(name, await _png(width, height)), side: 132);
        expect((image!.width, image.height), small, reason: name);
        image.dispose();
      }
    });
  });

  // Twice: a turn left by the first test would never end in the second.
  for (final time in ['first', 'second']) {
    testWidgets('A free queue lets a file in at once, the $time time', (tester) async {
      expect(await Thumbnails.of('a.png', bytes: Uint8List(0), side: 132), isNull);
    }, timeout: const Timeout(Duration(seconds: 20)));
  }

  testWidgets('A damaged file, a huge claim and a missing file have no picture', (tester) async {
    await tester.runAsync(() async {
      for (final (name, bytes) in [
        ('nie-obraz.jpg', utf8.encode('To nie jest obraz')),
        ('uciety.png', (await _png(300, 300)).sublist(0, 60)),
        ('bomba.png', _claims(60000, 60000)),
        ('pasek.png', _claims(60000, 1)),
        ('dokument.pdf', await _png(10, 10)),
      ]) {
        expect(await Thumbnails.of(name, path: save(name, bytes), side: 132), isNull, reason: name);
      }
      expect(await Thumbnails.of('a.png', path: '${folder.path}/nie-ma.png', side: 132), isNull);
      expect(await Thumbnails.of('a.png', path: folder.path, side: 132), isNull);
    });
  });

  // Its frames are never made smaller, so one could take over 100 MB.
  testWidgets('An animation keeps its icon, a still picture of the same kind does not', (tester) async {
    await tester.runAsync(() async {
      final still = await Thumbnails.of('jeden.gif', path: save('jeden.gif', _gif(400, 300, frames: 1)), side: 132);
      expect((still!.width, still.height), (176, 132));
      still.dispose();
      expect(await Thumbnails.of('dwa.gif', path: save('dwa.gif', _gif(400, 300, frames: 2)), side: 132), isNull);
    });
  });

  testWidgets('Kept pictures have a limit of memory, not only of number', (tester) async {
    await tester.runAsync(() async {
      final panorama = await _png(1056, 264);
      final paths = [for (var i = 0; i < 26; i++) save('panorama$i.png', panorama)];
      for (final path in paths) {
        final image = await Thumbnails.of('panorama.png', path: path, side: Thumbnails.largeSide);
        expect((image!.width, image.height), (1056, 264));
        image.dispose();
        final (count, bytes) = Thumbnails.kept;
        expect(count, lessThanOrEqualTo(Thumbnails.room));
        expect(bytes, inInclusiveRange(1056 * 264 * 4, Thumbnails.roomBytes));
      }
      // 22 of them fit; the newest are the ones that stay.
      expect(Thumbnails.kept.$1, 22);
      for (var i = 0; i < 200; i++) {
        Thumbnails.remember('content://maly/$i', await _dot());
      }
      final (count, bytes) = Thumbnails.kept;
      expect(count, Thumbnails.room);
      expect(bytes, Thumbnails.room * 4);
    });
  });

  testWidgets('A picture that comes too late is let go', (tester) async {
    await tester.runAsync(() async {
      final late = await _dot(), result = Completer<ui.Image?>();
      late bool Function() asked;
      expect(await Thumbnails.within(const Duration(milliseconds: 20), (wanted) {
        asked = wanted;
        expect(wanted(), isTrue);
        return result.future;
      }), isNull);
      // One still waiting for its turn is not even started.
      expect(asked(), isFalse);
      expect(await Thumbnails.of('foto.png', path: save('foto.png', await _png(20, 20)), side: 132, wanted: asked), isNull);
      expect(late.debugDisposed, isFalse);
      result.complete(late);
      await Future<void>.delayed(Duration.zero);
      expect(late.debugDisposed, isTrue);

      final ready = await _dot();
      final image = await Thumbnails.within(const Duration(seconds: 5), (_) async => ready);
      await Future<void>.delayed(Duration.zero);
      expect(identical(image, ready), isTrue);
      expect(ready.debugDisposed, isFalse);
      ready.dispose();
      // A failure, late or not, is only a missing picture.
      expect(await Thumbnails.within(const Duration(seconds: 5), (_) async => throw const FileSystemException()), isNull);
      final failing = Completer<ui.Image?>();
      expect(await Thumbnails.within(Duration.zero, (_) => failing.future), isNull);
      failing.completeError(const FileSystemException());
      await Future<void>.delayed(Duration.zero);
    });
  });

  testWidgets('The row shows the picture, or the icon when there is none', (tester) async {
    late String good, bad;
    await tester.runAsync(() async {
      good = save('dobry.png', await _png(50, 50));
      bad = save('zly.png', [1, 2, 3]);
    });
    Future<void> show(String path, String name) async {
      await tester.pumpWidget(MaterialApp(home: Center(child: FilePicture(name, path: path))));
      // Reading and decoding take real time, the row itself lives in the test's.
      for (var i = 0; i < 40 && find.byType(RawImage).evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
    }
    await show(good, 'dobry.png');
    expect(find.byType(RawImage), findsOneWidget);
    expect(find.byType(FileBadge), findsNothing);
    await show(bad, 'zly.png');
    expect(find.byType(RawImage), findsNothing);
    expect(find.byType(FileBadge), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
