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

  testWidgets('Files dropped on a tile go to the device chosen at that moment', (tester) async {
    final app = await _mount(tester);
    await tester.runAroundDevices(app, (all) async {
      final phone = await all.device('Telefon', id: '1'), other = await all.device('Telefon', id: '2', known: false);
      final file = await all.file('a.txt', 10);
      // [change]: in the list of devices, while the file is being read.
      Future<void> drop(String id, void Function() change) async {
        final read = app.dropped(DropDoneDetails(files: [DropItemFile(file.path!)],
            localPosition: Offset.zero, globalPosition: Offset.zero), peer: id);
        app.update(change);
        await read;
      }
      Future<void> asked() async {
        await all.question('Telefon', warning: false);
        expect(phone.offered, isEmpty);
        await all.tap('code-differs');
        await all.ended();
        app.update(app.files.clear);
      }
      // Two tiles with one name, and one of them goes out of sight.
      await drop('1', () => app.peers.remove('2'));
      await asked();
      all.show(other, id: '2', at: phone);
      await drop('2', () => app.peers.remove('1'));
      await asked();
      // The same while the trusted one has an open session with this computer.
      all.show(phone, id: '1');
      app.selectedPeer = '1';
      await app.connectPeer();
      await until('session', app, () => app.verified && app.sendFrame != null);
      await drop('2', () => app.peers.remove('1'));
      await asked();
      // The second one appears meanwhile.
      app.peers.remove('2');
      all.show(phone, id: '1');
      await drop('1', () => app.peers['2'] = ('Telefon', other.address, DateTime.now()));
      await asked();
      // Only one all the time: nothing to ask about.
      app.peers.remove('2');
      await drop('1', () {});
      await all.arrived();
      all.expectSaved(phone);
      expect((phone.sessions, other.sessions), (6, 0));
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
