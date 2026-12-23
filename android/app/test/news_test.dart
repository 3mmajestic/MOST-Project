import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Peer extends Fake implements Socket {
  @override
  InternetAddress get remoteAddress => InternetAddress('192.168.1.182');
  @override
  void destroy() {}
}

Future<MostHomeState> _home(WidgetTester tester) async {
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = const Size(412 * 2, 915 * 2);
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({'onboarded': true});
  await tester.pumpWidget(const MaterialApp(home: MostHome()));
  await tester.pumpAndSettle();
  return tester.state<MostHomeState>(find.byType(MostHome));
}

void main() {
  test('Changelog starts with the current version, newest first', () {
    expect(changelog.first.version, appVersion);
    expect(changelog.map((e) => e.version).toSet(), hasLength(changelog.length));
    for (final entry in changelog) {
      expect(entry.items, isNotEmpty);
      expect(RegExp(r'^\d\d\.\d\d\.\d{4}$').hasMatch(entry.date), isTrue);
    }
  });

  testWidgets('Closing without the checkbox keeps the sheet for the next start', (tester) async {
    final state = await _home(tester);
    state.update(() => state.showNews = true);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('news-sheet')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('news-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('news-sheet')), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('newsSeen'), isNull);
  });

  testWidgets('"Don\'t show again" stores this version and the changelog expands', (tester) async {
    final state = await _home(tester);
    state.update(() => state.showNews = true);
    await tester.pumpAndSettle();
    expect(find.textContaining(changelog[1].version, findRichText: true), findsNothing);
    await tester.ensureVisible(find.byKey(const ValueKey('news-log-toggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('news-log-toggle')));
    await tester.pumpAndSettle();
    expect(find.textContaining(changelog[1].version, findRichText: true), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('news-never')));
    await tester.tap(find.byKey(const ValueKey('news-never')));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('news-close')));
    await tester.tap(find.byKey(const ValueKey('news-close')));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('newsSeen'), appVersion);
    expect(state.showNews, isFalse);
  });

  testWidgets('A verification prompt always covers the news sheet', (tester) async {
    final state = await _home(tester);
    state.update(() {
      state.showNews = true;
      state.connection = _Peer();
      state.verificationCode = '0123456789ABCDEF';
      state.approveSession = () async {};
    });
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('news-sheet')), findsNothing);
    for (final part in ['0123', '4567', '89AB', 'CDEF']) {
      expect(find.text(part), findsOneWidget);
    }
    expect(state.showNews, isTrue);
  });

  testWidgets('About opens a changelog page, not the launch sheet', (tester) async {
    final state = await _home(tester);
    state.update(() => state.page = 'about');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('about-news')));
    await tester.tap(find.byKey(const ValueKey('about-news')));
    await tester.pumpAndSettle();
    expect(state.page, 'changelog');
    expect(find.byKey(const ValueKey('news-sheet')), findsNothing);
    expect(find.byKey(const ValueKey('news-never')), findsNothing);
    expect(find.textContaining(changelog.last.version, findRichText: true), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('back')));
    await tester.pumpAndSettle();
    expect(state.page, 'about');
  });

  testWidgets('The system language follows the phone', (tester) async {
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    tester.platformDispatcher.localeTestValue = const Locale('de');
    final state = await _home(tester);
    expect(state.english, isFalse);
    state.update(() => state.language = 'auto');
    expect(state.english, isTrue);
    tester.platformDispatcher.localeTestValue = const Locale('pl');
    expect(state.english, isFalse);
  });

  testWidgets('Segmented choices switch language and theme', (tester) async {
    final state = await _home(tester);
    state.update(() => state.page = 'settings');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('English'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(state.language, 'en');
    await tester.ensureVisible(find.text('Light'));
    await tester.tap(find.text('Light'));
    await tester.pumpAndSettle();
    expect(state.appearance, 'light');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('language'), 'en');
    expect(prefs.getString('appearance'), 'light');
  });
}
