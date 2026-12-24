import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

// The list of files of the system: counts how often it opened.
class _Picker extends FilePicker {
  int opened = 0;
  List<PlatformFile> chosen = [];
  Completer<void>? wait;
  @override
  Future<FilePickerResult?> pickFiles({String? dialogTitle, String? initialDirectory, FileType type = FileType.any,
      List<String>? allowedExtensions, Function(FilePickerStatus)? onFileLoading, bool allowCompression = false,
      int compressionQuality = 0, bool allowMultiple = false, bool withData = false, bool withReadStream = false,
      bool lockParentWindow = false, bool readSequential = false}) async {
    opened++;
    await wait?.future;
    return chosen.isEmpty ? null : FilePickerResult(chosen);
  }
}

late _Picker _picker;
late bool _asked;

Future<MostHomeState> _mount(WidgetTester tester) async {
  tester.view.physicalSize = const Size(412, 915);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  SharedPreferences.setMockInitialValues({'language': 'pl'});
  FilePicker.platform = _picker = _Picker();
  _asked = false;
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(androidChannel, (call) async {
    if (call.method != 'takePick') return null;
    final asked = _asked;
    _asked = false;
    return asked;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(androidChannel, null));
  await tester.pumpWidget(const MostApp());
  await tester.pumpAndSettle();
  return tester.state<MostHomeState>(find.byType(MostHome));
}

PlatformFile _file(String name) => PlatformFile(name: name, size: 1, bytes: Uint8List(1));

// What Android says after a tap on the tile.
Future<void> _tap(WidgetTester tester, MostHomeState state) async {
  _asked = true;
  await state.onNative(const MethodCall('pickFiles'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('The tile opens the list of files; the chosen ones wait for a device', (tester) async {
    final state = await _mount(tester);
    state.openPage('settings');
    await tester.pumpAndSettle();
    _picker.chosen = [_file('umowa.pdf')];
    await _tap(tester, state);
    expect(_picker.opened, 1);
    expect(state.files.single.name, 'umowa.pdf');
    expect(state.transferPhase, 'idle');
    expect(find.text('Ustawienia'), findsNothing);
    // One tap, one list.
    await state.pickFromTile();
    expect(_picker.opened, 1);
  });

  testWidgets('Without a choice the screen stays as it was', (tester) async {
    final state = await _mount(tester);
    state.openPage('settings');
    await tester.pumpAndSettle();
    final page = state.page;
    await _tap(tester, state);
    expect(_picker.opened, 1);
    expect(state.files, isEmpty);
    expect(state.page, page);
  });

  testWidgets('During the start the tap waits for the screen', (tester) async {
    final state = await _mount(tester);
    state.update(() => state.booting = true);
    _asked = true;
    await state.onNative(const MethodCall('pickFiles'));
    expect((_picker.opened, _asked), (0, true));
    state.update(() => state.booting = false);
    await state.pickFromTile();
    await tester.pumpAndSettle();
    expect((_picker.opened, _asked), (1, false));
  });

  testWidgets('A question or a window over the app comes first', (tester) async {
    final state = await _mount(tester);
    for (final (show, hide) in <(void Function(), void Function())>[
      (() => state.riskPending = true, () => state.riskPending = false),
      (() => state.showNews = true, () => state.showNews = false),
      (() => state.welcome = true, () => state.welcome = false),
      (() => state.incomingText = 'x', () => state.incomingText = null),
    ]) {
      state.update(show);
      await _tap(tester, state);
      expect((_picker.opened, _asked), (0, false));
      state.update(hide);
      await tester.pumpAndSettle();
    }
    await state.pickFromTile();
    expect(_picker.opened, 0);
  });

  testWidgets('A list closed by the tile is opened again', (tester) async {
    final state = await _mount(tester);
    final first = _picker.wait = Completer<void>();
    unawaited(state.pick());
    await tester.pump();
    expect((_picker.opened, state.picking), (1, true));
    _asked = true;
    final again = state.onNative(const MethodCall('pickFiles'));
    await tester.pump(const Duration(milliseconds: 60));
    _picker.wait = null;
    first.complete();
    await tester.pump(const Duration(milliseconds: 60));
    await again;
    await tester.pumpAndSettle();
    expect((_picker.opened, state.picking), (2, false));
  });

  testWidgets('During a transfer the chosen files join the list and the page stays', (tester) async {
    final state = await _mount(tester);
    state.update(() => state.transferPhase = 'sending');
    _picker.chosen = [_file('dalej.pdf')];
    final page = state.page;
    _asked = true;
    await state.onNative(const MethodCall('pickFiles'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(state.files.single.name, 'dalej.pdf');
    expect((state.transferPhase, state.page), ('sending', page));
    state.update(() => state.transferPhase = 'idle');
    await tester.pumpAndSettle();
  });
}
