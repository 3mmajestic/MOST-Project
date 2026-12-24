// The same files for several devices on the computer. The devices and most of
// the scenarios are in receivers.dart, the same for both apps.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'receivers.dart';

class _Udp extends Fake implements RawDatagramSocket {
  @override
  void close() {}
}

Future<MostHomeState> _mount(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({'language': 'pl', 'keepHistory': true});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(MostApp(preferences: prefs));
  await tester.pumpAndSettle();
  final state = tester.state<MostHomeState>(find.byType(MostApp));
  state.update(() => state.socket = _Udp());
  return state;
}

void main() => severalScenarios(_mount);
