import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'attacker.dart';
import 'clean.dart';

class _Victim extends MostHome {
  const _Victim();
  @override
  State<MostHome> createState() => _VictimState();
}

class _VictimState extends MostHomeState {
  String? folder;
  @override
  Future<String?> receiveFolder() async => folder;
}

// The app with a folder for what it receives.
void _victimTest(String what, Future<void> Function(WidgetTester tester, MostHomeState victim, Directory target) body) {
  testWidgets(what, (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pl', 'onboarded': true, 'newsSeen': appVersion, 'history': true});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(700, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const MaterialApp(home: _Victim()));
    await tester.pumpAndSettle();
    final victim = tester.state<_VictimState>(find.byType(_Victim));
    final ok = await tester.runAsync(() async {
      final root = await Directory.systemTemp.createTemp('most-hostile-');
      try {
        final target = await Directory('${root.path}${Platform.pathSeparator}received').create();
        victim.folder = target.path;
        await body(tester, victim, target);
        return true;
      } finally {
        victim.closeConnectionTransport();
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await removeTestFolder(root);
      }
    });
    expect(ok, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

void main() {
  _victimTest('A hostile device is always disconnected and leaves no file', (tester, victim, target) async {
    await hostileScenarios(victim, target);
    await refusalScenarios(victim);
  });
  _victimTest('What a device sent stays on screen when it leaves',
      (tester, victim, _) => leavingScenarios(tester, victim));
}
