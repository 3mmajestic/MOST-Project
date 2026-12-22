import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:most/main.dart';
void main() {
  test('Windows lock conflicts use the localized duplicate instance message', () {
    expect(startupErrorText(33, 'pl_PL'), contains('już uruchomiony'));
    expect(startupErrorText(33, 'pl-PL'), contains('już uruchomiony'));
    expect(startupErrorText(33, 'en_US'), contains('already running'));
  });

  test('Access and unknown errors do not claim a second instance', () {
    expect(startupErrorText(5, 'pl_PL'), contains('dostęp'));
    expect(startupErrorText(null, 'en_US'), isNot(contains('already running')));
  });

  test('Formats small and large files', () {
    expect(sizeLabel(12), '12 B');
    expect(sizeLabel(1024), '1.0 KiB');
    expect(sizeLabel(1048576), '1.00 MiB');
  });
  testWidgets('MOST opens with file selection', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MostApp());
    expect(find.text('Wybierz pliki'), findsOneWidget);
    await tester.tap(find.text('Ustawienia'));
    await tester.pumpAndSettle();
    expect(find.text('Nazwa urządzenia'), findsOneWidget);
  });

  test('Local history round-trips Unicode, direction, size and time', () {
    final entry = TransferEntry('Łódź.txt', 0, true, DateTime.utc(2026, 12, 16));
    final decoded = TransferEntry.decode(entry.encode())!;
    expect(decoded.filename, entry.filename);
    expect(decoded.bytes, 0);
    expect(decoded.received, isTrue);
    expect(decoded.at.isAtSameMomentAs(entry.at), isTrue);
  });

  test('Invalid history records are ignored', () {
    for (final row in [
      'broken', '[]', '["../file",12,true,"2026-01-01"]',
      '["file",-1,true,"2026-01-01"]', '["file",1,true,"bad"]',
      '["file",1,1,"2026-01-01"]',
    ]) {
      expect(TransferEntry.decode(row), isNull);
    }
  });

  testWidgets('Welcome remembers the choice to skip discovery', (tester) async {
    SharedPreferences.setMockInitialValues({'onboarded': false, 'language': 'pl'});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(MostApp(preferences: prefs));
    expect(find.text('Witaj we Flit.'), findsOneWidget);
    final skip = find.text('Bez wykrywania');
    await tester.ensureVisible(skip);
    await tester.tap(skip);
    await tester.pumpAndSettle();
    expect(prefs.getBool('onboarded'), isTrue);
    expect(prefs.getBool('autoDiscover'), isFalse);
    expect(find.text('Wykrywanie wyłączone'), findsOneWidget);
  });

  testWidgets('Title bar persists the theme and has no language button', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pl', 'appearance': 'dark'});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(MostApp(preferences: prefs));
    // Language lives in Settings only; the title bar keeps the theme toggle.
    expect(find.text('EN'), findsNothing);
    await tester.tap(find.byTooltip('Zmień motyw'));
    await tester.pumpAndSettle();
    expect(prefs.getString('appearance'), 'light');
  });

  group('Session approval and ordering', () {
    test('Local approval alone cannot enable transfer', () async {
      final approval = SessionApproval();
      approval.begin();
      approval.finish(true);
      expect(await approval.allowFrame(), isFalse);
      approval.remote = true;
      expect(await approval.allowFrame(), isTrue);
    });

    test('Remote approval waits only for an already started local write', () async {
      final approval = SessionApproval()..remote = true;
      expect(await approval.allowFrame(), isFalse);
      approval.begin();
      expect(approval.begin, throwsStateError);
      final frame = approval.allowFrame();
      expect(approval.verified, isFalse);
      approval.finish(true);
      expect(await frame, isTrue);
      expect(approval.verified, isTrue);
    });

    test('Disconnect cancels pending approval without authorizing another session', () async {
      final first = SessionApproval()..remote = true;
      first.begin();
      final frame = first.allowFrame();
      first.finish(false);
      first.finish(true);
      expect(await frame, isFalse);
      expect(first.verified, isFalse);
      expect(SessionApproval().verified, isFalse);
    });

    test('Crossed offers are busy only during local preparation or offer', () {
      expect(hasOfferCollision('preparing'), isTrue);
      expect(hasOfferCollision('offered'), isTrue);
      expect(hasOfferCollision('idle'), isFalse);
      expect(hasOfferCollision('receiving'), isFalse);
    });

    test('A busy reply cannot overtake the outgoing offer', () async {
      final queue = FrameQueue();
      final events = <String>[];
      final gate = Completer<void>();
      final first = queue.add(() async {
        events.add('start');
        await gate.future;
        events.add('offer');
      });
      final second = queue.add(() async {
        events.add('busy');
      });
      await Future<void>.delayed(Duration.zero);
      expect(events, ['start']);
      gate.complete();
      await Future.wait([first, second]);
      expect(events, ['start', 'offer', 'busy']);
    });
  });

  group('Transfer limits', () {
    test('Large offers never allocate their declared length', () {
      expect(IncomingFile(0).bytes, isEmpty);
      expect(IncomingFile(16777216).bytes, isEmpty);
      expect(IncomingFile(16777217).bytes, isEmpty);
      expect(IncomingFile(maxFileBytes).bytes, isEmpty);
      expect(() => IncomingFile(-1), throwsFormatException);
      expect(() => IncomingFile(maxFileBytes + 1), throwsFormatException);
    });

    test('Rejects invalid Windows names and paths', () {
      for (final name in ['', '.', '..', '../a', r'a\b', 'C:x', 'a.', 'a ',
          'NUL.txt', 'lPt1', 'CON .txt', 'COM²', 'x\u0000y', 'a' * 181]) {
        expect(validTransferName(name), isFalse, reason: name);
      }
      expect(validTransferName('zażółć 01.txt'), isTrue);
      expect(validTransferName('a' * 180), isTrue);
    });

    test('Rejects gaps, duplicates, empty chunks, overflow and wrong offset types', () {
      final file = IncomingFile(2);
      expect(() => file.append(1, [1]), throwsFormatException);
      expect(() => file.append(0.0, [1]), throwsFormatException);
      expect(() => file.append(0, []), throwsFormatException);
      file.append(0, [1]);
      expect(() => file.append(0, [1]), throwsFormatException);
      expect(() => file.append(1, [2, 3]), throwsFormatException);
      file.append(1, [2]);
      expect(file.bytes, [1, 2]);
    });

    test('Enforces 16 KiB per chunk', () {
      final file = IncomingFile(16385);
      expect(() => file.append(0, List.filled(16385, 1)), throwsFormatException);
      file.append(0, List.filled(16384, 1));
      file.append(16384, [2]);
      expect(file.bytes.last, 2);
    });

    test('Splits TCP frames across input packets and rejects truncated input', () async {
      final packets = Stream<List<int>>.fromIterable([[65], [66, 10, 67, 10]]);
      expect(await boundedHandshakeLines(packets).toList(), ['AB', 'C']);
      await expectLater(
        boundedHandshakeLines(Stream.value([65])).toList(),
        throwsFormatException,
      );
    });

    test('Enforces the frame limit before decoding', () async {
      final limit = List<int>.filled(48000, 65);
      final stream = boundedHandshakeLines(Stream.value([...limit, 10]));
      expect((await stream.single).length, 48000);
      await expectLater(
        boundedHandshakeLines(Stream.value([...limit, 65, 10])).toList(),
        throwsFormatException,
      );
    });
  });

  group('Receiver storage', () {
    const abcHash = 'ungWv48Bz+pBQUDeXa4iI7ADYaOWF3qctBD/YfIAFa0=';
    const emptyHash = '47DEQpj8HBSa+/TImW+5JCeuQeRkm5NMpJWZG3hSuFU=';
    late Directory parent;

    setUp(() async {
      parent = await Directory.systemTemp.createTemp('most-test-');
    });
    tearDown(() async {
      await parent.delete(recursive: true);
    });

    Future<void> save(IncomingFile file, String hash, {
      bool Function()? active,
      Future<void> Function(File)? onSaved,
    }) => file.save(
      destination: parent,
      name: 'zażółć.txt',
      expectedHash: hash,
      active: active ?? () => true,
      onSaved: onSaved ?? (_) async {},
    );

    test('Fresh destination supports empty files and repeated names', () async {
      final paths = <String>{};
      for (var i = 0; i < 2; i++) {
        await save(IncomingFile(0), emptyHash, onSaved: (file) async {
          expect(file.parent.parent.path, parent.path);
          expect(file.parent.path, startsWith('${parent.path}${Platform.pathSeparator}MOST-'));
          expect(await file.length(), 0);
          paths.add(file.path);
        });
      }
      expect(paths, hasLength(2));
    });

    test('Preserves a verified file when sending complete fails', () async {
      final buffer = IncomingFile(3)..append(0, [97, 98, 99]);
      late File saved;
      await expectLater(save(buffer, abcHash, onSaved: (file) async {
        saved = file;
        throw const SocketException('Disconnected');
      }), throwsA(isA<SocketException>()));
      expect(await saved.readAsString(), 'abc');
    });

    test('Invalid SHA-256 or incomplete input leaves nothing on disk', () async {
      await expectLater(save(IncomingFile(0), abcHash), throwsFormatException);
      await expectLater(save(IncomingFile(3), abcHash), throwsFormatException);
      expect(await parent.list().toList(), isEmpty);
    });

    test('Disconnect before writing removes the unfinished file and folder', () async {
      var checks = 0;
      await save(IncomingFile(0), emptyHash,
        active: () => ++checks < 3,
        onSaved: (_) async => fail('Unexpected confirmation'),
      );
      expect(checks, 3);
      expect(await parent.list().toList(), isEmpty);
    });
  });
}
