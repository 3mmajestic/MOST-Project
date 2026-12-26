import 'dart:convert';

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
      english: false, peerName: 'Laptop',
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

  // Phones: the screen, the notch and the keyboard.
  for (final (size, notch, keyboard) in const [
    (Size(390, 844), 47.0, 336.0), (Size(375, 667), 20.0, 260.0), (Size(360, 780), 24.0, 300.0),
  ]) {
    testWidgets('The keyboard does not cover the send button at ${size.width.round()}x${size.height.round()}', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      tester.view.padding = FakeViewPadding(top: notch);
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      addTearDown(tester.view.reset);
      String? sent;
      await tester.pumpWidget(MaterialApp(home: Material(child: OverlayWindow(child: TextComposer(
        english: false, peerName: 'Laptop', onSend: (text) async { sent = text; return true; }, onClose: () {},
      )))));
      await tester.pumpAndSettle();
      final button = find.byKey(const ValueKey('text-send'));
      final free = size.height - keyboard;
      expect(tester.getRect(button).bottom, lessThanOrEqualTo(free));
      // Also when the text is long.
      final text = List.filled(30, 'linia').join('\n');
      await tester.enterText(find.byKey(const ValueKey('text-compose')), text);
      await tester.pumpAndSettle();
      expect(tester.getRect(button).bottom, lessThanOrEqualTo(free));
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(sent, text);
    });
  }

  test('A long text becomes a .txt file with the same content', () {
    final text = 'Zażółć gęślą jaźń 🔐\n' * 3000;
    final file = textAsFile(text, english: false, now: DateTime(2026, 1, 5, 9, 7));
    expect(file.name, 'Tekst 2026-01-05 09.07.txt');
    expect(validTransferName(file.name), isTrue);
    expect(file.path, isNull);
    expect(file.size, file.bytes!.length);
    expect(utf8.decode(file.bytes!), text);
    expect(textAsFile('a', english: true).name, startsWith('Text 20'));
  });

  testWidgets('A text too long for one message is offered as a file', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 900);
    addTearDown(tester.view.reset);
    final messages = <String>[], files = <String>[];
    var closed = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: TextComposer(
      english: false, peerName: 'Laptop', draft: 'x' * (maxSharedTextBytes + 1),
      onSend: (text) async { messages.add(text); return true; },
      onFile: (text) async { files.add(text); return true; }, onClose: () => closed++,
    )))));
    expect(find.textContaining('pójdzie jako plik .txt'), findsOneWidget);
    await tester.tap(find.text('Jako plik .txt'));
    await tester.pumpAndSettle();
    expect(messages, isEmpty);
    expect(files.single, hasLength(maxSharedTextBytes + 1));
    expect(closed, 1);
  });

  testWidgets('A received text can be copied or closed', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 900);
    addTearDown(tester.view.reset);
    var copied = 0, closed = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: ReceivedTextCard(
      english: false, peerName: 'Telefon',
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
      english: false, peerName: 'Laptop',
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
      english: false, peerName: 'Telefon', waiting: 2,
      text: 'pierwszy', onCopy: () {}, onClose: () => next++,
    )))));
    await tester.tap(find.text('Następny (czeka: 2)'));
    expect(next, 1);
  });
}
