import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Find in history, combine direction and name, clear the query', (tester) async {
    SharedPreferences.setMockInitialValues({
      'language': 'en',
      'recent': [
        TransferEntry('Łódź.txt', 12, true, DateTime.utc(2026)).encode(),
        TransferEntry('Other.txt', 14, false, DateTime.utc(2026)).encode(),
      ],
    });
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(MostApp(preferences: prefs));
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    final state = tester.state<MostHomeState>(find.byType(MostApp));
    expect(state.tab, 2);
    await tester.enterText(find.byType(TextField), ' łÓDŹ ');
    await tester.pumpAndSettle();
    expect(find.text('Łódź.txt'), findsOneWidget);
    expect(find.text('Other.txt'), findsNothing);
    await tester.ensureVisible(find.text('Sent'));
    await tester.tap(find.text('Sent'));
    await tester.pumpAndSettle();
    expect(find.text('No matching files'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Clear search'));
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(find.text('Other.txt'), findsOneWidget);
    expect(find.text('Łódź.txt'), findsNothing);
    expect(prefs.getStringList('recent'), hasLength(2));
  });

  testWidgets('Quick drop opens over the app and closes back to the workspace', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pl'});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(MostApp(preferences: prefs));
    await tester.tap(find.text('Szybki zrzut'));
    await tester.pumpAndSettle();
    final state = tester.state<MostHomeState>(find.byType(MostApp));
    expect(state.quick, isTrue);
    expect(find.byTooltip('Zamknij szybki zrzut'), findsOneWidget);
    // A dialog over the dimmed workspace, which keeps its layout.
    expect(find.byKey(const ValueKey('quick-barrier')), findsOneWidget);
    expect(find.text('Wybierz pliki'), findsOneWidget);
    await tester.tap(find.byTooltip('Zamknij szybki zrzut'));
    await tester.pumpAndSettle();
    expect(state.quick, isFalse);
    expect(find.byKey(const ValueKey('quick-barrier')), findsNothing);
    // A click on the dimmed area closes it too.
    await tester.tap(find.text('Szybki zrzut'));
    await tester.pumpAndSettle();
    expect(state.quick, isTrue);
    await tester.tapAt(const Offset(12, 300));
    await tester.pumpAndSettle();
    expect(state.quick, isFalse);
    // The veil covers the sidebar up to the top, with the logo in it, but
    // never the title bar.
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1240, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Szybki zrzut'));
    await tester.pumpAndSettle();
    final theme = state.appearance;
    await tester.tap(find.byTooltip('Zmień motyw'));
    await tester.pumpAndSettle();
    expect(state.appearance, isNot(theme));
    expect(state.quick, isTrue);
    await tester.tapAt(const Offset(40, 20));
    await tester.pumpAndSettle();
    expect(state.quick, isFalse);
  });

  testWidgets('Advanced settings hold diagnostics and the compatibility mode', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1240, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({'language': 'pl'});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(MostApp(preferences: prefs));
    await tester.tap(find.text('Ustawienia'));
    await tester.pumpAndSettle();
    expect(find.text('Skróty klawiaturowe'), findsNothing);
    expect(find.text('Diagnostyka transferu'), findsNothing);
    await tester.ensureVisible(find.byKey(const ValueKey('advanced')));
    await tester.tap(find.byKey(const ValueKey('advanced')));
    await tester.pumpAndSettle();
    expect(find.text('Diagnostyka transferu'), findsOneWidget);
    final state = tester.state<MostHomeState>(find.byType(MostApp));
    expect(state.supportsBinaryChunks, isTrue);
    await tester.tap(find.text('Tryb zgodności'));
    await tester.pumpAndSettle();
    expect(state.supportsBinaryChunks, isFalse);
    expect(prefs.getBool('legacyMode'), isTrue);
    await tester.tap(find.byKey(const ValueKey('advanced-back')));
    await tester.pumpAndSettle();
    expect(find.text('Nazwa urządzenia'), findsOneWidget);
  });

  testWidgets('Interrupted transfers: choose how long the received part is kept', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1240, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({'language': 'pl'});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(MostApp(preferences: prefs));
    await tester.tap(find.text('Ustawienia'));
    await tester.pumpAndSettle();
    final state = tester.state<MostHomeState>(find.byType(MostApp));
    expect(state.partials.hours, 24);
    await tester.ensureVisible(find.text('Przerwane transfery'));
    expect(find.text('Brak niedokończonych plików'), findsOneWidget);
    await tester.tap(find.text('1 godzinę'));
    await tester.pumpAndSettle();
    expect(state.partials.hours, 1);
    expect(prefs.getInt('resumeHours'), 1);
    await tester.tap(find.text('Nie'));
    await tester.pumpAndSettle();
    expect(state.partials.enabled, isFalse);
    expect(prefs.getInt('resumeHours'), 0);
  });

  testWidgets('What is new opens from About as a reminder; only after an update can it be dismissed for this version', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1240, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({'language': 'pl'});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(MostApp(preferences: prefs));
    await tester.tap(find.text('Ustawienia'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('about-news')));
    await tester.tap(find.byKey(const ValueKey('about-news')));
    await tester.pumpAndSettle();
    expect(find.text('Co nowego we Flit'), findsOneWidget);
    expect(find.textContaining(appVersion), findsWidgets);
    // From About: no "don't show again", and closing remembers nothing.
    expect(find.byKey(const ValueKey('news-never')), findsNothing);
    expect(find.text('Dziennik zmian'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('news-close')));
    await tester.tap(find.byKey(const ValueKey('news-close')));
    await tester.pumpAndSettle();
    expect(find.text('Co nowego we Flit'), findsNothing);
    expect(prefs.getString('newsSeen'), isNull);
    // After an update the app opens it by itself, with the checkbox.
    final state = tester.state<MostHomeState>(find.byType(MostApp));
    state.update(() => state.showNews = true);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('news-never')));
    await tester.tap(find.byKey(const ValueKey('news-never')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('news-close')));
    await tester.tap(find.byKey(const ValueKey('news-close')));
    await tester.pumpAndSettle();
    expect(find.text('Co nowego we Flit'), findsNothing);
    expect(prefs.getString('newsSeen'), appVersion);
  });

  testWidgets('Tray and notification settings are independent and opt in', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pl'});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(MostApp(preferences: prefs));
    final state = tester.state<MostHomeState>(find.byType(MostApp));
    expect(state.notices || state.toTray, isFalse);
    await tester.tap(find.text('Ustawienia'));
    await tester.pumpAndSettle();
    for (final label in ['Zamykaj do zasobnika', 'Powiadomienia Windows', 'Zamykaj do zasobnika']) {
      final item = find.text(label);
      await tester.ensureVisible(item);
      await tester.pumpAndSettle();
      await tester.tap(item);
      await tester.pumpAndSettle();
    }
    expect(prefs.getBool('toTray'), isFalse);
    expect(prefs.getBool('notices'), isTrue);
    expect(find.text('Wyślij powiadomienie testowe'), findsOneWidget);
  });

  testWidgets('Copy only the chosen local IP address', (tester) async {
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = call.arguments['text'] as String;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(const MostApp());
    final state = tester.state<MostHomeState>(find.byType(MostApp));
    state.addresses = ['192.0.2.1', '192.0.2.2'];
    state.navigate(0);
    await tester.pumpAndSettle();
    final button = find.byTooltip('Kopiuj adres IP').last;
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(copied, '192.0.2.2');
  });

  testWidgets('File queue supports multiple items and removal in a narrow window', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(440, 500);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const MostApp());
    final state = tester.state<MostHomeState>(find.byType(MostApp));
    state.addFiles([for (final name in ['a.txt', 'b.txt', 'a.txt'])
      PlatformFile(name: name, path: name, size: 12)]);
    await tester.pumpAndSettle();
    expect(find.text('Kolejka · 2'), findsOneWidget);
    final remove = find.byTooltip('Usuń z listy').first;
    await tester.ensureVisible(remove);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(state.files.single.name, 'b.txt');
  });
}
