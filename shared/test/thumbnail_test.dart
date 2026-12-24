import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

// Small pictures of photos: what gets one, the limits, and the icon otherwise.

Future<List<int>> _png(int width, int height) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(Rect.fromLTWH(0, 0, width / 1, height / 1), Paint()..color = const Color(0xff3366cc));
  final image = await recorder.endRecording().toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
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

void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('most-thumb-'));
  tearDown(() => folder.deleteSync(recursive: true));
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
