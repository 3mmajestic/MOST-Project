// The same files for several devices on the computer. The devices and most of
// the scenarios are in receivers.dart, the same for both apps.
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'attacker.dart' show until;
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

void main() {
  severalScenarios(_mount);

  testWidgets('Files dropped on a tile during a transfer follow it only if it is that device', (tester) async {
    final app = await _mount(tester);
    await tester.runAroundDevices(app, (all) async {
      final home = await all.device('Dom', habit: Habit.asks), office = await all.device('Biuro');
      await all.choose({'a.txt': 10});
      all.open('Dom');
      await until('offer', app, () => home.offered.isNotEmpty && app.transferPhase == 'offered');
      all.show(office, at: home); // it seems to be at the address of the open session
      final more = await all.file('b.txt', 20);
      Future<void> drop(String id) => app.dropped(DropDoneDetails(files: [DropItemFile(more.path!)],
          localPosition: Offset.zero, globalPosition: Offset.zero), peer: id);
      await drop('Biuro');
      expect((app.files.length, app.following.length, home.sessions), (1, 0, 1));
      await drop('Dom');
      expect([for (final file in app.following) file.name], ['b.txt']);
    });
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Taskbar follows both devices and clears only at the end', (tester) async {
    final app = await _mount(tester);
    await tester.runAroundDevices(app, (all) async {
      final first = await all.device('Laptop'), second = await all.device('Telefon');
      await all.choose({'a.bin': 160000, 'b.bin': 160000});
      final levels = <double>[];
      app.taskbar = TaskbarProgress((value) async { levels.add(value); });
      all.send([first, second]);
      await all.over();
      expect(app.delivery!.complete, isTrue);
      expect(levels.first, 0);
      expect(levels.last, -1);
      final shown = levels.take(levels.length - 1).toList();
      expect(shown, orderedEquals([...shown]..sort()));
      expect(shown, containsAllInOrder([0.25, 0.5, 0.75, 1.0]));
    });
  });
}
