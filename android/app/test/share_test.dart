import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

// What Android answers to 'sharedItems' and 'zipFolder'.
Future<MostHomeState> _mount(WidgetTester tester, {List<Map<String, Object>> shared = const [], Object? folder}) async {
  tester.view.physicalSize = const Size(412, 915);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  SharedPreferences.setMockInitialValues({'language': 'pl'});
  final messenger = tester.binding.defaultBinaryMessenger;
  var waiting = <Map<String, Object>>[];
  messenger.setMockMethodCallHandler(androidChannel, (call) async {
    if (call.method == 'sharedItems') {
      final rows = waiting;
      waiting = [];
      return rows;
    }
    if (call.method == 'zipFolder') {
      if (folder is Exception) throw folder;
      return folder;
    }
    return null;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(androidChannel, null));
  await tester.pumpWidget(const MostApp());
  await tester.pumpAndSettle();
  waiting = shared;
  return tester.state<MostHomeState>(find.byType(MostHome));
}

Map<String, Object> _file(int number) => {'path': '/cache/most-outgoing/$number', 'name': '$number.jpg', 'size': 3};

void main() {
  testWidgets('Files over the limit of one share are counted in the message', (tester) async {
    final state = await _mount(tester, shared: [for (var i = 0; i < 100; i++) _file(i), {'skipped': 20}]);
    await state.importShared();
    await tester.pump();
    expect(state.files, hasLength(100));
    expect(find.textContaining('Pominięto: 20.'), findsOneWidget);
    expect(find.textContaining('odczytać'), findsNothing);
    await tester.pumpAndSettle(const Duration(seconds: 1));
  });

  testWidgets('Files over the limit and unreadable ones are counted apart', (tester) async {
    final state = await _mount(tester, shared: [for (var i = 0; i < 97; i++) _file(i), {}, {}, {}, {'skipped': 20}]);
    await state.importShared();
    await tester.pump();
    expect(state.files, hasLength(97));
    expect(find.textContaining('Pominięto: 20.'), findsOneWidget);
    expect(find.textContaining('Nie udało się też odczytać: 3.'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 1));
  });

  testWidgets('A file that Android could not copy is reported as before', (tester) async {
    final state = await _mount(tester, shared: [_file(1), {}]);
    await state.importShared();
    await tester.pump();
    expect(state.files, hasLength(1));
    expect(find.text('Pominięto za duże lub niedostępne pliki.'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 1));
  });

  testWidgets('A complete share shows no warning', (tester) async {
    final state = await _mount(tester, shared: [_file(1), _file(2)]);
    await state.importShared();
    await tester.pump();
    expect(state.files, hasLength(2));
    expect(find.textContaining('Pominięto'), findsNothing);
    await tester.pumpAndSettle(const Duration(seconds: 1));
  });

  testWidgets('A share takes the place of what a device sent before it left', (tester) async {
    final state = await _mount(tester, shared: [_file(1)]);
    state.ownsCopies = true;
    state.update(() {
      state.partedFrom = PeerLook('Laptop Oli', Glyph.laptop, toneBook.of('Laptop Oli'));
      state.incomingName = 'umowa.pdf';
      state.transferPhase = 'done';
      state.page = 'transfer';
    });
    await tester.pump();
    expect(find.text('Od: Laptop Oli'), findsOneWidget);
    await state.importShared();
    await tester.pump();
    expect((state.shownPage, state.transferPhase, state.partedFrom), ('', 'idle', null));
    expect(state.files, hasLength(1));
    expect(state.copies, {'/cache/most-outgoing/1'}); // the private copy is still needed
    await tester.pumpAndSettle(const Duration(seconds: 1));
  });

  testWidgets('A folder with too many files says so', (tester) async {
    final state = await _mount(tester, folder: PlatformException(code: 'TREE_TOO_MANY'));
    await state.folderAction('zipFolder');
    await tester.pump();
    expect(find.textContaining('ponad 65 000 plików i folderów'), findsOneWidget);
    expect(state.picking, isFalse);
    await tester.pumpAndSettle(const Duration(seconds: 1));
  });

  testWidgets('Other folder problems keep the general message', (tester) async {
    final state = await _mount(tester, folder: PlatformException(code: 'TREE_FAILED'));
    await state.folderAction('zipFolder');
    await tester.pump();
    expect(find.text('Sprawdź dostęp do folderu i wolne miejsce.'), findsOneWidget);
    expect(state.picking, isFalse);
    await tester.pumpAndSettle(const Duration(seconds: 1));
  });
}
