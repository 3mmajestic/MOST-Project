import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_port.dart';

class _Phone extends MostHome {
  const _Phone();
  @override
  State<MostHome> createState() => _PhoneState();
}

class _PhoneState extends MostHomeState with FakeNetwork {}

void main() {
  testWidgets('The phone stays visible through a bad moment of the network', (tester) async {
    SharedPreferences.setMockInitialValues({'onboarded': true, 'newsSeen': appVersion});
    await tester.pumpWidget(const MaterialApp(home: _Phone()));
    await tester.pumpAndSettle();
    await staysVisible(tester, tester.state<_PhoneState>(find.byType(_Phone)));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
