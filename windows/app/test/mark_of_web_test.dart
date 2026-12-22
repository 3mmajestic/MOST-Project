import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

// Received files carry the Mark of the Web, like downloads, so SmartScreen
// and Office Protected View apply. The file content stays the same.
void main() {
  test('A received file is marked as coming from the network', () async {
    final dir = await Directory.systemTemp.createTemp('most-motw-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}${Platform.pathSeparator}setup.exe');
    await file.writeAsBytes([1, 2, 3]);
    final marked = await markFromNetwork(file);
    if (!Platform.isWindows) {
      expect(marked, isFalse);
      return;
    }
    expect(marked, isTrue);
    final zone = await File('${file.path}:Zone.Identifier').readAsString();
    expect(zone, contains('ZoneId=3'));
    expect(await file.readAsBytes(), [1, 2, 3]);
  });
}
