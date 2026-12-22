import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

// The development-build warning: nothing is accepted without ticking the
// box, and closing is always possible. Same test on Windows and Android.
void main() {
  for (final (english, size) in [(false, const Size(900, 900)), (true, const Size(900, 900)),
      (false, const Size(360, 640)), (true, const Size(320, 560))]) {
    testWidgets('The risk must be confirmed before MOST opens (${english ? "en" : "pl"}, ${size.width.round()} px)', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(tester.view.reset);
      var accepted = 0, quit = 0;
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: RiskNotice(
        english: english, light: false, version: '9.9.9-dev',
        onAccept: () => accepted++, onQuit: () => quit++,
      ))));
      expect(find.text(english ? 'Development build' : 'Wersja rozwojowa'), findsOneWidget);
      expect(find.textContaining('9.9.9-dev'), findsOneWidget);
      expect(find.textContaining(english ? 'the author is not liable' : 'autor nie ponosi odpowiedzialności'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(find.text(english ? 'Close' : 'Zamknij'), findsOneWidget);
      // Without the tick the button does nothing.
      await tester.ensureVisible(find.byKey(const ValueKey('risk-accept')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('risk-accept')));
      await tester.pump();
      expect(accepted, 0);
      await tester.tap(find.byKey(const ValueKey('risk-understood')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('risk-accept')));
      await tester.pump();
      expect(accepted, 1);
      await tester.tap(find.byKey(const ValueKey('risk-quit')));
      expect(quit, 1);
    });
  }
}
