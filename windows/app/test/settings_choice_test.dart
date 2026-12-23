import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Segmented choices switch language and theme in Settings', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 2400);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({'onboarded': true, 'language': 'pl', 'appearance': 'dark'});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(MostApp(preferences: prefs));
    await tester.pumpAndSettle();
    final state = tester.state<MostHomeState>(find.byType(MostApp));
    state.openPage('settings');
    await tester.pumpAndSettle();
    expect(find.byType(DropdownButton<String>), findsNothing);
    await tester.ensureVisible(find.text('English'));
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(prefs.getString('language'), 'en');
    await tester.ensureVisible(find.text('Light'));
    await tester.tap(find.text('Light'));
    await tester.pumpAndSettle();
    expect(prefs.getString('appearance'), 'light');
  });
}
