// The same files for several devices on the phone. The devices and most of
// the scenarios are in receivers.dart, the same for both apps.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'attacker.dart' show until;
import 'receivers.dart';

class _Udp extends Fake implements RawDatagramSocket {
  @override
  void close() {}
}

// Running for real, but only once it is on screen: the start of a real run
// looks for leftovers in the temporary folder, where other tests have theirs.
bool _live = false;

class _Phone extends MostHome {
  const _Phone();
  @override
  bool get live => _live;
  @override
  State<MostHome> createState() => _PhoneState();
}

class _PhoneState extends MostHomeState {
  @override
  bool get androidTransfers => true;
}

Future<MostHomeState> _mount(WidgetTester tester) async {
  tester.view.physicalSize = const Size(412, 915);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  SharedPreferences.setMockInitialValues({'language': 'pl', 'history': true});
  await tester.pumpWidget(MaterialApp(theme: flitTheme(Look.night), home: const _Phone()));
  await tester.pumpAndSettle();
  final state = tester.state<MostHomeState>(find.byType(_Phone));
  state.update(() => state.socket = _Udp());
  return state;
}

// What the app asks of Android.
List<(String, Map<Object?, Object?>)> _asked(WidgetTester tester) {
  final asked = <(String, Map<Object?, Object?>)>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(androidChannel, (call) async {
    asked.add((call.method, call.arguments is Map ? call.arguments as Map : const {}));
    return null;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(androidChannel, null));
  return asked;
}

void main() {
  severalScenarios(_mount);

  testWidgets('Several devices: the phone stays awake between them, and tells about a code and the end', (tester) async {
    final asked = _asked(tester);
    final app = await _mount(tester);
    addTearDown(() => _live = false);
    await tester.runAroundDevices(app, (all) async {
      final salon = await all.device('Laptop salon'), busy = await all.device('Zajęty', habit: Habit.busy),
          fresh = await all.device('Nowy', known: false);
      await all.choose({'a.txt': 100, 'b.txt': 0});
      _live = true;
      app.appVisible = false; // in the pocket
      asked.clear();
      all.send([salon, busy, fresh]);
      await until('notice about the code', app, () => asked.any((call) => call.$1 == 'notice'));
      expect((all.stop(salon).state, all.stop(busy).state), (StopState.done, StopState.failed));
      expect(app.asksCode, isTrue);
      await app.approveSession!();
      await all.over();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      _live = false;
    });
    expect([for (final (what, how) in asked) if (what == 'notice') how['kind']], ['code', 'undelivered']);
    // Asked once at the start and once at the end, never in between.
    expect([for (final (what, how) in asked) if (what.contains('Service')) (what, how['busy'], how['connected'])],
        [('startTransferService', true, true), ('startTransferService', false, false)]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Several devices: the copies of the files stay on the phone until it is over', (tester) async {
    final asked = _asked(tester);
    List<Object?> dropped() => [for (final (what, how) in asked) if (what == 'dropCopies') ...how['paths'] as List];
    final app = await _mount(tester);
    app.ownsCopies = true;
    await tester.runAroundDevices(app, (all) async {
      final no = await all.device('Odmawia', habit: Habit.refuses), good = await all.device('Dobry');
      final files = await all.choose({'a.txt': 10, 'b.txt': 20});
      all.send([no, good]);
      await all.over();
      app.setHistory(false); // "Send again" gives up its copies
      expect(dropped(), isEmpty);
      no.habit = Habit.takes;
      app.retry(all.job.stops);
      await all.over('second time');
      all.expectSaved(no);
      expect(dropped(), isEmpty);
      app.closeDelivery();
      expect(dropped(), unorderedEquals([for (final file in files) file.path]));
    });
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
