import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (max(x, y) + .05) / (min(x, y) + .05);
}

void main() {
  test('Every icon is valid and stays on its grid', () {
    for (final glyph in Glyph.values) {
      var length = 0.0;
      for (final line in parseLine(glyph.data).computeMetrics()) {
        length += line.length;
        for (var at = 0.0; at <= line.length; at += .5) {
          final point = line.getTangentForOffset(at)!.position;
          expect(point.dx, inInclusiveRange(1.5, 22.5), reason: glyph.name);
          expect(point.dy, inInclusiveRange(1.5, 22.5), reason: glyph.name);
        }
      }
      expect(length, greaterThan(12), reason: glyph.name);
    }
    expect(() => parseLine('M1 1Q2 2 3 3'), throwsFormatException);
  });

  test('Text can be read on every tile and in both themes', () {
    for (final tone in deviceTones) {
      expect(_contrast(tileInk, tone.tile), greaterThan(7));
      expect(_contrast(tileInk, tone.shade), greaterThan(4.5));
      expect(_contrast(tilePaper, tone.deep), greaterThan(7));
    }
    expect(_contrast(tileInk, brandOrange), greaterThan(4.5));
    expect(_contrast(tileInk, orangeShade), greaterThan(4.5));
    expect(_contrast(Colors.white, riskRed), greaterThan(4.5));
    for (final look in [Look.night, Look.day]) {
      for (final ground in [look.bg, look.panel, look.inner]) {
        expect(_contrast(look.ink, ground), greaterThan(7));
        for (final ink in [look.muted, look.accent, look.good, look.warn, look.bad]) {
          expect(_contrast(ink, ground), greaterThan(4.5), reason: '${look.light} $ink on $ground');
        }
      }
    }
  });

  test('A device keeps its colour, and devices share one only when all are taken', () {
    final book = ToneBook();
    final names = ['Laptop salon', 'DESKTOP-KUBA', 'Pixel 9', 'Tablet mamy', 'Praca', 'NAS'];
    final tones = [for (final name in names) book.of(name)];
    expect(tones.toSet(), hasLength(deviceTones.length));
    expect(book.of('laptop SALON '), same(tones.first));
    expect(deviceTones, contains(book.of('siódme')));
  });

  test('Sizes, counts, names and days read naturally', () {
    expect(shortSize(12, false), '12 B');
    expect(shortSize(310 * 1024, false), '310 KB');
    expect(shortSize(84 * 1048576, true), '84 MB');
    expect(shortSize(1288490189, false), '1,2 GB');
    expect(shortSize(1288490189, true), '1.2 GB');
    expect(shortSize(1048575, false), '1 MB');
    for (final (count, text) in [(1, '1 plik'), (2, '2 pliki'), (5, '5 plików'), (12, '12 plików'),
        (22, '22 pliki'), (25, '25 plików'), (112, '112 plików')]) {
      expect(filesWord(count, false), text);
    }
    expect(filesWord(1, true), '1 file');
    expect(lettersWord(1, false), '1 znak');
    expect(lettersWord(33, false), '33 znaki');
    expect(lettersWord(37, false), '37 znaków');
    expect(entriesWord(3, 3, false), '3 wpisy');
    expect(entriesWord(2, 3, false), '2 z 3');
    expect(entriesWord(1, 1, true), '1 entry');
    expect(inTwoLines('Laptop salon'), 'Laptop\nsalon');
    expect(inTwoLines('DESKTOP-KUBA'), 'DESKTOP-\nKUBA');
    expect(inTwoLines('Pixel 9'), 'Pixel 9');
    expect(inTwoLines('BezZadnejPrzerwy'), 'BezZadnejPrzerwy');
    final now = DateTime(2026, 12, 23, 8);
    expect(dayWord(DateTime(2026, 12, 23, 1), now, false), 'dziś');
    expect(dayWord(DateTime(2026, 12, 22, 23, 59), now, true), 'yesterday');
    expect(dayWord(DateTime(2026, 12, 20), now, false), '20 grudnia');
    expect(dayWord(DateTime(2025, 5, 1), now, false), '1 maja 2025');
  });

  test('The fonts and their licence are built into the app', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final families = {
      for (final family in jsonDecode(await rootBundle.loadString('FontManifest.json')) as List)
        (family as Map)['family']: (family['fonts'] as List).length,
    };
    expect(families[displayFont], 2);
    expect(families[textFont], 3);
    for (final file in ['fonts/OFL-BricolageGrotesque.txt', 'fonts/OFL-DMSans.txt']) {
      expect(await rootBundle.loadString(file), contains('SIL Open Font License'));
    }
  });

  testWidgets('The level tile takes any level', (tester) async {
    for (final level in [0.0, .37, 1.0, 1.4]) {
      await tester.pumpWidget(MaterialApp(theme: flitTheme(Look.night), home: Scaffold(body: SizedBox(
        width: 300, height: 400, child: LevelTile(level: level, tone: deviceTones.first, child: const Text('64%'))))));
      expect(find.text('64%'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
}
