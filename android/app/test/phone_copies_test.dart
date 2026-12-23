import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _mb = 1024 * 1024;

PlatformFile _copy(String name, {int size = 3}) => PlatformFile(name: name, path: '/cache/file_picker/1/$name', size: size);
TransferEntry _entry(String name) => TransferEntry(name, 3, false, DateTime.now());

// The paths that Android was asked to delete, in order.
Future<(MostHomeState, List<String>)> _mount(WidgetTester tester, {bool owns = true}) async {
  tester.view.physicalSize = const Size(412, 915);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  SharedPreferences.setMockInitialValues({'history': true, 'language': 'pl'});
  final dropped = <String>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(androidChannel, (call) async {
    if (call.method == 'dropCopies') dropped.addAll((call.arguments['paths'] as List).cast<String>());
    return null;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(androidChannel, null));
  await tester.pumpWidget(const MostApp());
  await tester.pumpAndSettle();
  final state = tester.state<MostHomeState>(find.byType(MostHome));
  state.ownsCopies = owns;
  return (state, dropped);
}

void main() {
  test('Send again holds back the newest copies up to the limit', () {
    final a = _entry('a'), b = _entry('b'), c = _entry('c'), d = _entry('d');
    final sent = [(a, _copy('a', size: 60)), (b, _copy('b', size: 50)), (c, _copy('c', size: 40)), (d, _copy('d', size: 1))];
    // b does not fit next to a, the smaller older ones still do up to 100.
    expect(copiesToForget(sent, const {}, limit: 100), [b, d]);
    expect(copiesToForget(sent, const {}, limit: 1000), isEmpty);
    expect(copiesToForget(sent, const {}, limit: 0), [a, b, c, d]);
  });

  test('A copy that is needed anyway or was already counted takes no room', () {
    final a = _entry('a'), again = _entry('a'), b = _entry('b');
    final sent = [(a, _copy('a', size: 60)), (again, _copy('a', size: 60)), (b, _copy('b', size: 40))];
    expect(copiesToForget(sent, const {}, limit: 100), isEmpty);
    expect(copiesToForget(sent, {_copy('a').path!}, limit: 40), isEmpty);
    // A file without a path has no copy to delete.
    expect(copiesToForget([(b, PlatformFile(name: 'b', size: 900))], const {}, limit: 1), isEmpty);
  });

  testWidgets('Removing files from the list deletes their copies and no others', (tester) async {
    final (state, dropped) = await _mount(tester);
    state.addFiles([_copy('a.txt'), _copy('b.txt'), _copy('c.txt')]);
    state.update(() => state.page = 'queue');
    await tester.pumpAndSettle();
    expect(dropped, isEmpty);
    await tester.tap(find.byTooltip('Usuń z listy').first);
    await tester.pumpAndSettle();
    expect(dropped, [_copy('a.txt').path]);
    await tester.ensureVisible(find.text('Wyczyść listę'));
    await tester.tap(find.text('Wyczyść listę'));
    await tester.pumpAndSettle();
    expect(state.files, isEmpty);
    expect(dropped, [for (final name in ['a.txt', 'b.txt', 'c.txt']) _copy(name).path]);
    expect(state.copies, isEmpty);
  });

  testWidgets('A sent file stays for "Send again", a big one goes', (tester) async {
    final (state, dropped) = await _mount(tester);
    final small = _copy('small.jpg', size: 4 * _mb), big = _copy('big.mp4', size: 600 * _mb), next = _copy('next.txt');
    state.addFiles([small, big, next]);
    for (final file in [small, big]) {
      state.recordSent(file, file.size);
      state.update(() => state.files.removeWhere((item) => identical(item, file)));
    }
    state.transferCleared(continuing: false);
    expect(dropped, [big.path]);
    expect([for (final entry in state.recent) state.canSendAgain(entry)], [false, true]);
    // Turning the history off gives up the rest of the sent files.
    state.setHistory(false);
    expect(dropped, [big.path, small.path]);
    expect(state.files.single, same(next));
    await tester.pumpAndSettle();
  });

  testWidgets('A file on its way keeps its copy when the list is cleared', (tester) async {
    final (state, dropped) = await _mount(tester);
    final moving = _copy('moving.txt'), waiting = _copy('waiting.txt');
    state.addFiles([moving, waiting]);
    state.batch = [moving];
    state.files.clear();
    state.listTrimmed();
    expect(dropped, [waiting.path]);
    state.batchSent = 1;
    state.listTrimmed();
    expect(dropped, [waiting.path, moving.path]);
    await tester.pumpAndSettle();
  });

  testWidgets('Nothing is deleted where the files are the user\'s own', (tester) async {
    final (state, dropped) = await _mount(tester, owns: false);
    state.addFiles([_copy('a.txt')]);
    state.files.clear();
    state.listTrimmed();
    state.transferCleared(continuing: false);
    expect(dropped, isEmpty);
    await tester.pumpAndSettle();
  });
}
