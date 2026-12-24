import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

// The security centre runs the real cryptography on the device and keeps a
// memory-only log. Same test on Windows and Android.
void main() {
  test('Every core check passes on its own', () async {
    for (final check in coreSelfTests()) {
      try {
        await check.run();
      } catch (error, stack) {
        fail('${check.en}: $error\n$stack');
      }
    }
  });

  testWidgets('The self-test runs every check and passes', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 4000);
    addTearDown(tester.view.reset);
    securityLog.clear();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: SecurityCenter(
      english: false,
      protections: sharedProtections(false), session: const [],
    )))));
    expect(find.text('Ochrona aktywna'), findsOneWidget);
    expect(find.text('Szyfrowanie end-to-end'), findsOneWidget);
    expect(find.textContaining('Brak połączenia'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('security-test')));
    for (var i = 0; i < 300 && find.textContaining('Wszystkie testy zaliczone').evaluate().isEmpty
        && find.textContaining('Nie wszystkie testy').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump();
    }
    final total = coreSelfTests().length;
    if (find.textContaining('Wszystkie testy zaliczone').evaluate().isEmpty) {
      debugPrint(tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).join(' | '));
    }
    expect(find.text('Wszystkie testy zaliczone ($total/$total).'), findsOneWidget);
    expect(securityLog.events.first.level, SecurityLevel.ok);
    expect(securityLog.events.first.pl, 'Test bezpieczeństwa: zaliczono $total z $total');
  });

  testWidgets('Receiving without asking: one device at a time, and only with a folder', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 4000);
    addTearDown(tester.view.reset);
    final trust = TrustStore()
      ..remember(PeerIdentity('a', 'AAAA'), 'Laptop')
      ..remember(PeerIdentity('b', 'BBBB'), 'Telefon');
    Future<void> show({required bool folder}) => tester.pumpWidget(MaterialApp(home: Scaffold(
      body: SingleChildScrollView(child: SecurityCenter(english: false, protections: const [], session: const [],
        trust: trust, folderReady: folder)))));
    final laptop = find.byKey(const ValueKey('trust-auto-AAAA'));
    await show(folder: false);
    await tester.tap(laptop);
    await tester.pump();
    expect(trust.find('a')!.auto, isFalse);
    expect(find.textContaining('Najpierw wybierz folder'), findsNWidgets(2));
    await show(folder: true);
    await tester.tap(laptop);
    await tester.pumpAndSettle();
    expect(trust.find('a')!.auto, isTrue);
    expect(trust.find('b')!.auto, isFalse);
    expect(securityLog.events.first.pl, 'Włączono odbiór bez pytania od „Laptop”');
    // Without the folder it can still be turned off.
    await show(folder: false);
    await tester.tap(laptop);
    await tester.pumpAndSettle();
    expect(trust.find('a')!.auto, isFalse);
  });

  testWidgets('A new identity key needs a second tap', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 4000);
    addTearDown(tester.view.reset);
    var renewed = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: SecurityCenter(
      english: false,
      protections: sharedProtections(false), session: const [],
      trust: TrustStore(), onNewIdentity: () async => renewed++,
    )))));
    expect(find.text('Limit nieudanych prób'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('identity-renew')));
    await tester.pump();
    expect(renewed, 0);
    expect(find.textContaining('zapomni wszystkie zaufane urządzenia'), findsOneWidget);
    await tester.tap(find.text('Anuluj'));
    await tester.pump();
    expect(find.byKey(const ValueKey('identity-renew-confirm')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('identity-renew')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('identity-renew-confirm')));
    await tester.pump();
    expect(renewed, 1);
    expect(find.byKey(const ValueKey('identity-renew-confirm')), findsNothing);
  });

  test('Security failures are logged without file names', () {
    securityLog.clear();
    logSecurityFailure(const FormatException('Invalid commitment'), '192.168.1.9');
    logSecurityFailure(const FormatException('Hash mismatch'), '192.168.1.9');
    logSecurityFailure(const FormatException('Incomplete frame'), '192.168.1.9');
    logSecurityFailure(StateError('other'), '192.168.1.9');
    expect(securityLog.events, hasLength(2));
    expect(securityLog.count(SecurityLevel.blocked), 2);
    expect(securityLog.events.last.pl, contains('192.168.1.9'));
    for (var i = 0; i < SecurityLog.limit + 20; i++) {
      securityLog.add(SecurityLevel.info, 'x', 'x');
    }
    expect(securityLog.events, hasLength(SecurityLog.limit));
    securityLog.clear();
    expect(securityLog.events, isEmpty);
  });
}
