import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

import 'attacker.dart';
import 'clean.dart';

void main() {
  testWidgets('A hostile device is always disconnected and leaves no file', (tester) async {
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
