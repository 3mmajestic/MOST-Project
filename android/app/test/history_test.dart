import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

TransferEntry entry(String name, bool received, {int days = 0}) =>
    TransferEntry(name, 2048, received, DateTime.now().subtract(Duration(days: days)));

Future<MostHomeState> openHistory(WidgetTester tester, List<TransferEntry> entries, {
  bool enabled = true, int capacity = 100, int retention = 30,
  double width = 390, String language = 'pl',
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  SharedPreferences.setMockInitialValues({
    'recent': entries.map((e) => e.encode()).toList(),
    'history': enabled, 'retention': retention, 'capacity': capacity,
    'language': language,
  });
  await tester.pumpWidget(const MostApp());
  await tester.pumpAndSettle();
  final state = tester.state<MostHomeState>(find.byType(MostHome));
  state.update(() {
    state.tab = 2;
    state.page = 'history';
  });
  await tester.pumpAndSettle();
  return state;
}

Future<void> press(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Filename and direction filters combine without saving searches', (tester) async {
    final items = [entry('Łódź.zip', true), entry('ŁÓDŹ.pdf', false), entry('plik.pdf', false)];
    final state = await openHistory(tester, items, width: 320);
    await tester.enterText(find.byType(TextField), ' łÓdź ');
    await tester.pumpAndSettle();
    expect(find.text('2 / 3'), findsOneWidget);
    await press(tester, find.text('Wysłane'));
    expect(find.text('1 / 3'), findsOneWidget);
    expect(find.text('ŁÓDŹ.pdf'), findsOneWidget);
    expect(find.text('Łódź.zip'), findsNothing);
    await press(tester, find.text('Odebrane'));
    expect(find.text('Łódź.zip'), findsOneWidget);
    expect(find.text('ŁÓDŹ.pdf'), findsNothing);
    await tester.enterText(find.byType(TextField), 'bez wyników');
    await tester.pumpAndSettle();
    expect(find.text('Brak pasujących wpisów'), findsOneWidget);
    await press(tester, find.text('Wyczyść filtry'));
    expect(find.text('3 / 3'), findsOneWidget);
    expect(state.recent, hasLength(3));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('recent'), items.map((e) => e.encode()).toList());
    expect(prefs.getKeys(), {'recent', 'history', 'retention', 'capacity', 'language'});
  });

  testWidgets('Deleting one duplicate leaves the other after restart', (tester) async {
    final item = entry('raport.pdf', true);
    final state = await openHistory(tester, [item, item]);
    final second = state.recent.last;
    await press(tester, find.byTooltip('Usuń wpis').first);
    await press(tester, find.text('Anuluj'));
    expect(state.recent, hasLength(2));
    await press(tester, find.byTooltip('Usuń wpis').first);
    await press(tester, find.text('Usuń'));
    expect(state.recent.single, same(second));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(const MostApp());
    await tester.pumpAndSettle();
    final restored = tester.state<MostHomeState>(find.byType(MostHome));
    expect(restored.recent.single.encode(), item.encode());
    expect(restored.history, isTrue);
  });

  testWidgets('Send again only for a file sent since the start, and only while it exists', (tester) async {
    final state = await openHistory(tester, [entry('stary.pdf', false)]);
    expect(find.byTooltip('Wyślij ponownie'), findsNothing);
    late Directory folder;
    late File file;
    await tester.runAsync(() async {
      folder = await Directory.systemTemp.createTemp('most-again-');
      file = await File('${folder.path}/nowy.pdf').writeAsBytes([1, 2, 3]);
    });
    addTearDown(() => folder.deleteSync(recursive: true));
    state.update(() => state.recordSent(PlatformFile(name: 'nowy.pdf', path: file.path, size: 3), 3));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Wyślij ponownie'), findsOneWidget);
    expect((await SharedPreferences.getInstance()).getStringList('recent')!.join(), isNot(contains('most-again-')));
    final sent = state.recent.first;
    await tester.runAsync(() => state.sendAgain(sent));
    await tester.pumpAndSettle();
    expect(state.files.single.path, file.path);
    expect((state.tab, state.page), (1, ''));
    state.update(state.files.clear);
    file.deleteSync();
    await tester.runAsync(() => state.sendAgain(sent));
    await tester.pumpAndSettle();
    expect(state.files, isEmpty);
    expect(state.canSendAgain(sent), isFalse);
    // The notices were shown from real time: let the replaced one finish there.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
  });

  testWidgets('Clear includes filtered entries and requires confirmation again after arrival', (tester) async {
    final state = await openHistory(tester, [entry('x', false), entry('y', true)]);
    await press(tester, find.text('Wysłane'));
    await press(tester, find.text('Wyczyść historię'));
    expect(find.text('Usuń'), findsOneWidget);
    expect(state.recent, hasLength(2));
    state.update(() => state.recent.insert(0, entry('nowy', true)));
    await tester.pumpAndSettle();
    expect(find.text('Usuń'), findsNothing);
    expect(state.recent, hasLength(3));
    await press(tester, find.text('Wyczyść historię'));
    await press(tester, find.text('Usuń'));
    expect(find.text('Brak wpisów'), findsOneWidget);
    expect(state.history, isTrue);
    expect((await SharedPreferences.getInstance()).getStringList('recent'), isEmpty);
  });

  testWidgets('Turning history off clears metadata after confirmation only', (tester) async {
    final state = await openHistory(tester, [entry('photo.jpg', true)], language: 'en');
    await press(tester, find.text('Keep history'));
    await press(tester, find.text('Cancel'));
    expect(state.history, isTrue);
    expect(state.recent, hasLength(1));
    await press(tester, find.text('Keep history'));
    await press(tester, find.text('Delete'));
    expect(find.text('History is off'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('history'), isFalse);
    expect(prefs.getStringList('recent'), isEmpty);
  });

  testWidgets('Old metadata cannot reappear when history was disabled', (tester) async {
    final state = await openHistory(tester, [entry('old', true)], enabled: false);
    expect((await SharedPreferences.getInstance()).getStringList('recent'), isEmpty);
    await press(tester, find.text('Zapisuj historię'));
    expect(state.history, isTrue);
    expect(state.recent, isEmpty);
  });

  testWidgets('List is lazy and searches all 500 records', (tester) async {
    final state = await openHistory(tester, [
      for (var i = 0; i < 500; i++) entry('report-$i.pdf', i.isEven),
      entry('overflow', true),
    ], capacity: 500);
    expect(state.recent, hasLength(500));
    expect(find.text('report-499.pdf'), findsNothing);
    await tester.enterText(find.byType(TextField), '499');
    await tester.pumpAndSettle();
    expect(find.text('report-499.pdf'), findsOneWidget);
    expect(find.text('1 / 500'), findsOneWidget);
  });

  testWidgets('Expired entries disappear from storage and search', (tester) async {
    final item = entry('current', false);
    final state = await openHistory(tester, [item, entry('old', true, days: 8)], retention: 7);
    expect(state.recent.single.filename, 'current');
    expect((await SharedPreferences.getInstance()).getStringList('recent'), [item.encode()]);
  });
}
