import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

import 'attacker.dart';
import 'clean.dart';

// The app with a folder for what it receives.
void _victimTest(String what, Future<void> Function(WidgetTester tester, MostHomeState victim, Directory target) body) {
  testWidgets(what, (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const MostApp());
    final victim = tester.state<MostHomeState>(find.byType(MostApp));
    final ok = await tester.runAsync(() async {
      final root = await Directory.systemTemp.createTemp('most-hostile-');
      try {
        final target = await Directory('${root.path}${Platform.pathSeparator}received').create();
        victim.downloadDir = target.path;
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
