import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

// Text sharing: limits, warnings and the two windows. Same test on Windows
// and Android.
void main() {
  test('Text limits fit one encrypted frame', () {
    expect(fitsSharedText('Cześć'), isTrue);
    expect(fitsSharedText('   \n '), isFalse);
    expect(fitsSharedText('🔐' * 8000), isFalse);
    expect(fitsSharedText('🔐' * 7000), isTrue);
    expect(fitsSharedText('a' * 20000), isTrue);
    expect(receivedSharedText('ok'), 'ok');
    expect(receivedSharedText(''), isNull);
    expect(receivedSharedText(42), isNull);
    expect(receivedSharedText('a\u0000b'), isNull);
    expect(receivedSharedText('x' * (maxSharedTextBytes + 1)), isNull);
  });

  test('Links and hidden direction marks are pointed out', () {
    expect(looksLikeLink('https://example.com/a?b=c'), isTrue);
    expect(looksLikeLink('www.example.com'), isTrue);
    expect(looksLikeLink('Zobacz https://example.com'), isFalse);
    expect(hasHiddenControls('faktura\u202Efdp.exe'), isTrue);
    expect(hasHiddenControls('Zwykły tekst'), isFalse);
  });

  testWidgets('The composer sends only a text that fits', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 900);
    addTearDown(tester.view.reset);
    String? sent;
    var closed = false;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: TextComposer(
      english: false, light: false, accent: Colors.orange, peerName: 'Laptop',
      onSend: (text) async { sent = text; return true; }, onClose: () => closed = true,
    )))));
    FilledButton sendButton() => tester.widget<FilledButton>(find.byKey(const ValueKey('text-send')));
    expect(sendButton().onPressed, isNull);
    await tester.enterText(find.byKey(const ValueKey('text-compose')), 'Hasło do Wi-Fi: zielona-łódka');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('text-send')));
    await tester.pumpAndSettle();
    expect(sent, 'Hasło do Wi-Fi: zielona-łódka');
    expect(closed, isTrue);
  });

  testWidgets('A received text can be copied or closed', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 900);
    addTearDown(tester.view.reset);
    var copied = 0, closed = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: ReceivedTextCard(
      english: false, light: false, accent: Colors.orange, peerName: 'Telefon',
      text: 'https://example.com/plik', onCopy: () => copied++, onClose: () => closed++,
    )))));
    expect(find.text('https://example.com/plik'), findsOneWidget);
    expect(find.textContaining('To link'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('text-copy')));
    await tester.tap(find.text('Zamknij'));
    expect((copied, closed), (1, 1));
  });

  testWidgets('The composer starts with the draft and reports each change', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 900);
    addTearDown(tester.view.reset);
    var draft = 'zaczęty tekst';
    Widget composer() => MaterialApp(home: Scaffold(body: Center(child: TextComposer(
      english: false, light: false, accent: Colors.orange, peerName: 'Laptop',
      draft: draft, onDraft: (value) => draft = value,
      onSend: (text) async => true, onClose: () {},
    ))));
    await tester.pumpWidget(composer());
    expect(find.text('zaczęty tekst'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('text-compose')), 'zaczęty tekst, dalej');
    // Covered by a prompt, then shown again.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(composer());
    expect(find.text('zaczęty tekst, dalej'), findsOneWidget);
  });

  testWidgets('A received text says how many more wait', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 900);
    addTearDown(tester.view.reset);
    var next = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: ReceivedTextCard(
      english: false, light: false, accent: Colors.orange, peerName: 'Telefon', waiting: 2,
      text: 'pierwszy', onCopy: () {}, onClose: () => next++,
    )))));
    await tester.tap(find.text('Następny (czeka: 2)'));
    expect(next, 1);
  });
}
