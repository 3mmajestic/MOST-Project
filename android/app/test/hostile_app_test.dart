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

void main() {
  testWidgets('A hostile device is always disconnected and leaves no file', (tester) async {
    SharedPreferences.setMockInitialValues({'onboarded': true, 'newsSeen': appVersion, 'history': true});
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
        await hostileScenarios(victim, target);
        await refusalScenarios(victim);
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
