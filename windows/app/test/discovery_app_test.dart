import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

import 'fake_port.dart';

class _Desk extends MostApp {
  const _Desk();
  @override
  State<MostApp> createState() => _DeskState();
}

class _DeskState extends MostHomeState with FakeNetwork {}

void main() {
  testWidgets('The computer stays visible through a bad moment of the network', (tester) async {
    await tester.pumpWidget(const _Desk());
    await tester.pump();
    await staysVisible(tester, tester.state<_DeskState>(find.byType(_Desk)));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
