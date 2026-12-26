import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'clean.dart';

// Stability of long and repeated transfers over real loopback TCP, with the
// real encryption, file I/O and SHA-256 checks. Sizes stay small enough for
// CI (no 100 GB files): what matters is many frames, many files, many
// sessions, and interruptions at awkward moments.

int _byte(int i, int seed) => (i ^ (i >> 8) ^ (i >> 16) ^ seed) & 255;

Future<File> _writePattern(String path, int size, int seed) async {
  final sink = File(path).openWrite();
  const block = 1 << 20;
  for (var start = 0; start < size; start += block) {
    final length = start + block > size ? size - start : block;
    final data = Uint8List(length);
    for (var i = 0; i < length; i++) {
      data[i] = _byte(start + i, seed);
    }
    sink.add(data);
  }
  await sink.close();
  return File(path);
}

Future<void> _expectPattern(File file, int size, int seed) async {
  expect(await file.length(), size, reason: file.path);
  var offset = 0;
  await for (final part in file.openRead()) {
    for (var i = 0; i < part.length; i++) {
      if (part[i] != _byte(offset + i, seed)) {
        fail('${file.path}: byte ${offset + i} differs');
      }
    }
    offset += part.length;
  }
}

// Anything MOST leaves behind while receiving: partial files, and the
// per-transfer folders (MOST-xxxx) that never received a finished file.
Future<List<String>> _leftovers(Directory target) => _whileCleaning(() async {
  final found = <String>[];
  await for (final entry in target.list(recursive: true)) {
    if (entry.path.endsWith('.most-part')) found.add(entry.path);
    if (entry is Directory && entry.path.split(Platform.pathSeparator).last.startsWith('MOST-') &&
        !await entry.list().any((child) => child is File && !child.path.endsWith('.most-part'))) {
      found.add(entry.path);
    }
  }
  return found;
});

Future<List<File>> _received(Directory target) => _whileCleaning(() async => [
  await for (final entry in target.list(recursive: true))
    if (entry is File && !entry.path.endsWith('.most-part')) entry,
]);

// The app deletes parts in the background, so a folder can disappear while
// it is being listed here: then the list is read again.
Future<T> _whileCleaning<T>(Future<T> Function() list) async {
  for (var attempt = 0; ; attempt++) {
    try {
      return await list();
    } on FileSystemException {
      if (attempt == 20) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
  }
}

class _Pair {
  _Pair(this.left, this.right);
  final MostHomeState left, right;
  ServerSocket? listener;
  Socket? outgoing, incoming;

  Future<void> waitFor(String stage, bool Function() ready, {
    Duration limit = const Duration(seconds: 20),
    bool disconnecting = false,
  }) async {
    final watch = Stopwatch()..start();
    while (!ready()) {
      if (watch.elapsed > limit ||
          (!disconnecting && (left.connection == null || right.connection == null))) {
        fail('$stage: ${left.connectionStatus} / ${left.transferStatus} / '
            '${right.connectionStatus} / ${right.transferStatus}');
      }
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  // A relay between the devices, for tests that stop a transfer at an exact
  // point: bytes from left to right are counted. At [cutAt] the rest is lost
  // and the test closes both connections; at [holdAt] the rest waits for
  // [release]. Polling the received byte count instead lets a fast machine
  // finish the file first: one read can bring several MiB, and the timer of
  // the test runs only after all of them.
  ServerSocket? relayListener;
  Socket? relayIn, relayOut;
  StreamSubscription<Uint8List>? _passing;
  int relayed = 0;
  int? cutAt, holdAt;
  bool cut = false;
  Uint8List? held;

  void release() {
    final rest = held!;
    held = null;
    relayed += rest.length;
    relayOut!.add(rest);
    _passing!.resume();
  }

  void _cut() {
    relayIn?.destroy();
    relayOut?.destroy();
    outgoing?.destroy();
    incoming?.destroy();
  }

  Future<void> _openRelay(Future<Socket> accepted) async {
    relayListener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final fromLeft = relayListener!.first;
    outgoing = await Socket.connect(relayListener!.address, relayListener!.port, timeout: const Duration(seconds: 5));
    relayIn = await fromLeft.timeout(const Duration(seconds: 5));
    relayOut = await Socket.connect(listener!.address, listener!.port, timeout: const Duration(seconds: 5));
    incoming = await accepted.timeout(const Duration(seconds: 5));
    relayed = 0;
    cutAt = holdAt = null;
    cut = false;
    held = null;
    final toRight = relayOut!, toLeft = relayIn!;
    _passing = toLeft.listen((data) {
      if (cut) return;
      final limit = cutAt ?? holdAt;
      if (limit != null && relayed + data.length >= limit) {
        final last = limit - relayed;
        toRight.add(Uint8List.sublistView(data, 0, last));
        relayed = limit;
        if (cutAt != null) {
          // The test closes both sides (dropHalfway) once the receiver has
          // worked through what it already got.
          cut = true;
        } else {
          holdAt = null;
          held = Uint8List.sublistView(data, last);
          _passing!.pause();
        }
        return;
      }
      relayed += data.length;
      toRight.add(data);
    }, onDone: () => toRight.destroy(), onError: (Object _) => toRight.destroy(), cancelOnError: true);
    toRight.listen((data) {
      if (!cut) toLeft.add(data);
    }, onDone: () => toLeft.destroy(), onError: (Object _) => toLeft.destroy(), cancelOnError: true);
  }

  // A fresh encrypted session: key exchange and approval on both sides.
  Future<void> connect({bool relay = false}) async {
    listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final accepted = listener!.first;
    if (relay) {
      await _openRelay(accepted);
    } else {
      outgoing = await Socket.connect(listener!.address, listener!.port, timeout: const Duration(seconds: 5));
      incoming = await accepted.timeout(const Duration(seconds: 5));
    }
    left.attachConnection(outgoing!, initiator: true);
    right.attachConnection(incoming!, initiator: false);
    await waitFor('key exchange', () => left.verificationCode != null && right.verificationCode != null);
    expect(right.verificationCode, left.verificationCode);
    await left.approveSession!();
    await right.approveSession!();
    await waitFor('approval', () => left.verified && right.verified &&
        left.sendFrame != null && right.sendFrame != null);
  }

  // Attaches both sides; [remember] ticks "Remember this device" on each side.
  Future<void> attach({bool remember = false}) async {
    listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final accepted = listener!.first;
    outgoing = await Socket.connect(listener!.address, listener!.port, timeout: const Duration(seconds: 5));
    incoming = await accepted.timeout(const Duration(seconds: 5));
    left.attachConnection(outgoing!, initiator: true);
    right.attachConnection(incoming!, initiator: false);
    left.trustOnApprove = remember;
    right.trustOnApprove = remember;
    await waitFor('key exchange', () => left.verificationCode != null && right.verificationCode != null);
  }

  Future<void> close() async {
    left.closeConnectionTransport();
    right.closeConnectionTransport();
    outgoing?.destroy();
    incoming?.destroy();
    relayIn?.destroy();
    relayOut?.destroy();
    relayIn = relayOut = null;
    await relayListener?.close();
    relayListener = null;
    await listener?.close();
    listener = null;
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

// Both ends run the Android app code (as on a computer, without the system
// save picker): a folder is chosen up front, like QueueConsent does.
class _Device extends MostHome {
  const _Device({required super.key});
  @override
  State<MostHome> createState() => _DeviceState();
}

class _DeviceState extends MostHomeState {
  String? folder;
  @override
  Future<String?> receiveFolder() async => folder;
  @override
  bool get hasReadyFolder => folder != null;
}

Future<void> _withPair(WidgetTester tester, Future<void> Function(_Pair pair, Directory root) body) async {
  SharedPreferences.setMockInitialValues({'onboarded': true, 'newsSeen': appVersion, 'history': true});
  final left = GlobalKey<_DeviceState>();
  final right = GlobalKey<_DeviceState>();
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1400, 900);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(MaterialApp(home: Row(children: [
    Expanded(child: _Device(key: left)),
    Expanded(child: _Device(key: right)),
  ])));
  await tester.pumpAndSettle();
  final pair = _Pair(left.currentState!, right.currentState!);
  final ok = await tester.runAsync(() async {
    final root = await Directory.systemTemp.createTemp('most-stability-');
    try {
      await body(pair, root);
      return true;
    } finally {
      await pair.close();
      await removeTestFolder(root);
    }
  });
  expect(ok, isTrue);
  await tester.pumpWidget(const SizedBox.shrink());
}

Future<Directory> _target(_Pair pair, Directory root) async {
  final target = await Directory('${root.path}${Platform.pathSeparator}received').create();
  (pair.left as _DeviceState).folder = target.path;
  (pair.right as _DeviceState).folder = target.path;
  return target;
}

void main() {
  testWidgets('QR pairing: a scanned code connects without the code and both remember', (tester) async {
    await _withPair(tester, (pair, root) async {
      // The right device shows its QR code; the left one scans it.
      final key = (await pair.right.identities.identity).publicKey;
      pair.left.expectPairing(PairingCode('127.0.0.1', key: key, token: pair.right.pairingTokens.current(DateTime.now())));
      await pair.attach();
      await pair.waitFor('QR approval', () => pair.left.verified && pair.right.verified);
      expect(pair.left.trust.devices, hasLength(1));
      expect(pair.right.trust.devices, hasLength(1));
      // The token is used up.
      expect(pair.right.pairingTokens.valid(DateTime.now()), isEmpty);
      await pair.close();

      // A QR code with another key: someone is in the middle, the scanner stops.
      final stranger = await DeviceIdentity.fromSeed(List<int>.filled(32, 3));
      pair.left.trust.clear();
      pair.right.trust.clear();
      pair.left.expectPairing(PairingCode('127.0.0.1', key: stranger.publicKey,
          token: pair.right.pairingTokens.current(DateTime.now())));
      pair.listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final accepted = pair.listener!.first;
      pair.outgoing = await Socket.connect(pair.listener!.address, pair.listener!.port);
      pair.incoming = await accepted.timeout(const Duration(seconds: 5));
      pair.left.attachConnection(pair.outgoing!, initiator: true);
      pair.right.attachConnection(pair.incoming!, initiator: false);
      await pair.waitFor('mismatch', () => pair.left.connection == null, disconnecting: true);
      expect(pair.left.verificationCode, isNull);
      expect(pair.left.verified || pair.right.verified, isFalse);
      expect(securityLog.events.any((e) => e.pl.contains('nie zgadza się z zeskanowanym kodem QR')), isTrue);
    });
  });

  testWidgets('Text: a message arrives encrypted and intact, only in a verified session', (tester) async {
    await _withPair(tester, (pair, root) async {
      expect(await pair.left.sendText('przed połączeniem'), isFalse);
      await pair.connect();
      const text = 'Zażółć gęślą jaźń 🔐\nhttps://example.com/a?b=c "cudzysłów"';
      expect(await pair.left.sendText(text), isTrue);
      await pair.waitFor('text', () => pair.right.incomingText != null);
      expect(pair.right.incomingText, text);
      expect(await pair.left.sendText('x' * (maxSharedTextBytes + 1)), isFalse);
      expect(await pair.right.sendText('odpowiedź'), isTrue);
      await pair.waitFor('reply', () => pair.left.incomingText == 'odpowiedź');

      // Texts that come while one is on screen wait behind it, in order.
      expect(await pair.left.sendText('drugi'), isTrue);
      expect(await pair.left.sendText('trzeci'), isTrue);
      await pair.waitFor('queue', () => pair.right.textQueue.length == 2);
      expect(pair.right.incomingText, text);
      pair.right.closeIncomingText();
      expect(pair.right.incomingText, 'drugi');
      pair.right.closeIncomingText();
      expect(pair.right.incomingText, 'trzeci');
      pair.right.closeIncomingText();
      expect(pair.right.incomingText, isNull);

      // A text that comes while the user writes leaves the composer open.
      pair.right.update(() => pair.right.composingText = true);
      pair.right.textDraft = 'piszę odpowiedź';
      expect(await pair.left.sendText('w trakcie pisania'), isTrue);
      await pair.waitFor('waiting text', () => pair.right.textQueue.isNotEmpty);
      expect(pair.right.composingText, isTrue);
      expect(pair.right.incomingText, isNull);
      pair.right.dismissText();
      expect(pair.right.incomingText, 'w trakcie pisania');
      expect(pair.right.textDraft, 'piszę odpowiedź');
      // Unread texts and the draft survive the end of the connection.
      expect(await pair.left.sendText('ostatni'), isTrue);
      await pair.waitFor('last text', () => pair.right.textQueue.isNotEmpty);
      await pair.close();
      pair.right.closeIncomingText();
      expect(pair.right.incomingText, 'ostatni');
      expect(pair.right.textDraft, 'piszę odpowiedź');
    });
  });

  testWidgets('Trust: a remembered device connects without the code, a forgotten one asks again', (tester) async {
    await _withPair(tester, (pair, root) async {
      // First time: people compare the code and remember each other.
      await pair.attach(remember: true);
      expect(pair.left.peerTrusted || pair.right.peerTrusted, isFalse);
      await pair.left.approveSession!();
      await pair.right.approveSession!();
      await pair.waitFor('first approval', () => pair.left.verified && pair.right.verified);
      expect(pair.left.trust.devices, hasLength(1));
      expect(pair.right.trust.devices, hasLength(1));
      expect(pair.left.trust.devices.single.fingerprint, await pair.right.identities.fingerprint);
      await pair.close();

      // Next time: both sides prove their identity and approve on their own.
      await pair.attach();
      await pair.waitFor('trusted approval', () => pair.left.verified && pair.right.verified);
      expect(pair.left.peerTrusted && pair.right.peerTrusted, isTrue);
      // Nobody is asked to compare a code when there is nothing to compare.
      pair.left.codeNotices = pair.right.codeNotices = 0;
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      expect(pair.left.codeNotices + pair.right.codeNotices, 0);
      await pair.close();

      // One side forgot the other: that side asks for the code again.
      pair.right.trust.clear();
      await pair.attach();
      await pair.waitFor('one-sided trust', () => pair.left.localApproved);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(pair.right.verified, isFalse);
      expect(pair.right.peerTrusted, isFalse);
      await pair.waitFor('code notice', () => pair.right.codeNotices > 0);
      await pair.right.approveSession!();
      await pair.waitFor('code compared', () => pair.left.verified && pair.right.verified);
    });
  });

  testWidgets('Without asking: a trusted device sends a list, a forgotten one asks again', (tester) async {
    await _withPair(tester, (pair, root) async {
      final sender = pair.left, receiver = pair.right;
      final target = await _target(pair, root);
      Future<void> send(List<String> names) async {
        sender.addFiles([for (final (i, name) in names.indexed)
          PlatformFile(name: name, size: 90000 + i, path:
              (await _writePattern('${root.path}${Platform.pathSeparator}$name', 90000 + i, i)).path)]);
        await sender.offerFile();
      }
      await pair.attach(remember: true);
      await pair.left.approveSession!();
      await pair.right.approveSession!();
      await pair.waitFor('approval', () => sender.verified && receiver.verified && sender.sendFrame != null);
      // Trusted from the next connection on, but that alone still asks.
      await send(['a.txt', 'b.jpg', 'c.pdf']);
      await pair.waitFor('question', () => receiver.transferPhase == 'incoming');
      await receiver.answerOffer(false);
      await pair.waitFor('declined', () => sender.transferPhase == 'idle' && receiver.transferPhase == 'idle');
      receiver.trust.receiveAlone(receiver.peerIdentity!.key, true);
      await sender.offerFile();
      await pair.waitFor('list saved', () => sender.files.isEmpty && receiver.transferPhase == 'done');
      expect(receiver.arrivesAlone, isTrue);
      expect(receiver.shownPage, 'transfer');
      expect(await _received(target), hasLength(3));
      for (final file in await _received(target)) {
        final i = const ['a.txt', 'b.jpg', 'c.pdf'].indexOf(file.uri.pathSegments.last);
        await _expectPattern(file, 90000 + i, i);
      }
      // Forgotten in the middle of the session: the next offer asks.
      receiver.trust.clear();
      sender.finishTransfer();
      await send(['d.txt']);
      await pair.waitFor('question after forgetting', () => receiver.transferPhase == 'incoming');
      expect(receiver.arrivesAlone, isFalse);
      expect(await _received(target), hasLength(3));
      await receiver.answerOffer(false);
    });
  });

  testWidgets('Stability: 16 files of awkward sizes in one session', (tester) async {
    await _withPair(tester, (pair, root) async {
      final sender = pair.left, receiver = pair.right;
      final target = await _target(pair, root);
      final sizes = <int>[
        0, 1, 65535, 65536, 65537, 3 * 65536, 1 << 20, (1 << 20) + 1, 6 * 1024 * 1024 + 7,
        for (var i = 0; i < 7; i++) 1000 + i * 271813,
      ];
      final files = <PlatformFile>[];
      for (var i = 0; i < sizes.length; i++) {
        final name = 'plik ${i.toString().padLeft(2, '0')} ąę.bin';
        final file = await _writePattern('${root.path}${Platform.pathSeparator}$name', sizes[i], i);
        files.add(PlatformFile(name: name, size: sizes[i], path: file.path));
      }
      await pair.connect();
      sender.addFiles(files);
      await sender.offerFile();
      for (var i = 0; i < sizes.length; i++) {
        await pair.waitFor('offer $i', () =>
            receiver.transferPhase == 'incoming' && receiver.incomingName == files[i].name);
        await receiver.answerOffer(true);
        await pair.waitFor('file $i', () => receiver.recent.length == i + 1, limit: const Duration(minutes: 1));
      }
      await pair.waitFor('batch end', () => sender.transferPhase == 'done' && sender.files.isEmpty);
      final saved = await _received(target);
      expect(saved.length, sizes.length);
      for (var i = 0; i < sizes.length; i++) {
        await _expectPattern(saved.singleWhere((f) => f.path.endsWith(files[i].name)), sizes[i], i);
      }
      await _expectNoLeftovers(target);
      expect(receiver.transferDiag.records.length, lessThanOrEqualTo(10));
    });
  }, timeout: const Timeout(Duration(minutes: 5)));

  testWidgets('Stability: one long 48 MiB transfer in binary mode', (tester) async {
    await _withPair(tester, (pair, root) async {
      final sender = pair.left, receiver = pair.right;
      final target = await _target(pair, root);
      const size = 48 * 1024 * 1024 + 13;
      final source = await _writePattern('${root.path}${Platform.pathSeparator}duży.bin', size, 77);
      await pair.connect();
      sender.addFiles([PlatformFile(name: 'duży.bin', size: size, path: source.path)]);
      await sender.offerFile();
      await pair.waitFor('offer', () => receiver.transferPhase == 'incoming', limit: const Duration(minutes: 1));
      await receiver.answerOffer(true);
      await pair.waitFor('long transfer', () => sender.transferPhase == 'done' && receiver.transferPhase == 'done',
          limit: const Duration(minutes: 3));
      expect(sender.binaryChunks, isTrue);
      final saved = await _received(target);
      expect(saved.length, 1);
      await _expectPattern(saved.single, size, 77);
      await _expectNoLeftovers(target);
    });
  }, timeout: const Timeout(Duration(minutes: 6)));

  testWidgets('Stability: 5 sessions in a row, both directions', (tester) async {
    await _withPair(tester, (pair, root) async {
      final target = await _target(pair, root);
      for (var round = 0; round < 5; round++) {
        final forward = round.isEven;
        final sender = forward ? pair.left : pair.right;
        final receiver = forward ? pair.right : pair.left;
        final size = 2 * 1024 * 1024 + round * 4099;
        final name = 'sesja $round.bin';
        final source = await _writePattern('${root.path}${Platform.pathSeparator}$name', size, 100 + round);
        await pair.connect();
        sender.addFiles([PlatformFile(name: name, size: size, path: source.path)]);
        await sender.offerFile();
        await pair.waitFor('offer $round', () => receiver.transferPhase == 'incoming');
        await receiver.answerOffer(true);
        await pair.waitFor('round $round', () => sender.transferPhase == 'done' && receiver.transferPhase == 'done');
        await pair.close();
        await pair.waitFor('closed $round', () => pair.left.connection == null && pair.right.connection == null,
            disconnecting: true);
        for (final peer in [pair.left, pair.right]) {
          expect(peer.transferPhase, 'idle', reason: 'round $round');
          expect(peer.incomingFile, isNull);
          expect(peer.outgoingSource, isNull);
        }
      }
      final saved = await _received(target);
      expect(saved.length, 5);
      await _expectNoLeftovers(target);
    });
  }, timeout: const Timeout(Duration(minutes: 5)));

  testWidgets('Stability: the receiver cancels in the middle, then the same file goes through', (tester) async {
    await _withPair(tester, (pair, root) async {
      final sender = pair.left, receiver = pair.right;
      final target = await _target(pair, root);
      const size = 32 * 1024 * 1024 + 5;
      final source = await _writePattern('${root.path}${Platform.pathSeparator}przerwany.bin', size, 9);
      final selection = PlatformFile(name: 'przerwany.bin', size: size, path: source.path);
      await pair.connect();
      sender.addFiles([selection]);
      await sender.offerFile();
      await pair.waitFor('offer', () => receiver.transferPhase == 'incoming');
      await receiver.answerOffer(true);
      await pair.waitFor('a quarter', () => receiver.transferBytes > size ~/ 4, limit: const Duration(minutes: 1));
      receiver.cancelWith('Anulowano odbiór pliku');
      await pair.waitFor('both closed', () => sender.connection == null && receiver.connection == null,
          disconnecting: true);
      // The sender learns it was a cancellation, not a broken link.
      expect(sender.connectionStatus, 'Odbiorca anulował transfer');
      // The part is deleted in the background; a slow runner needs longer.
      final watch = Stopwatch()..start();
      while ((receiver.partials.count > 0 || (await _received(target)).isNotEmpty) &&
          watch.elapsed < const Duration(seconds: 5)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(receiver.partials.count, 0);
      expect(await _received(target), isEmpty);
      await _expectNoLeftovers(target);
      await pair.close();
      await pair.connect();
      if (sender.files.isEmpty) sender.addFiles([selection]);
      await sender.offerFile();
      await pair.waitFor('second offer', () => receiver.transferPhase == 'incoming');
      await receiver.answerOffer(true);
      await pair.waitFor('second transfer', () => sender.transferPhase == 'done' && receiver.transferPhase == 'done',
          limit: const Duration(minutes: 2));
      final saved = await _received(target);
      expect(saved.length, 1);
      await _expectPattern(saved.single, size, 9);
    });
  }, timeout: const Timeout(Duration(minutes: 5)));

  // Breaks the connection like a pulled cable once [ready] is true.
  Future<void> dropWhen(_Pair pair, MostHomeState sender, MostHomeState receiver, bool Function() ready) async {
    await pair.waitFor('drop point', ready, limit: const Duration(minutes: 1));
    pair.outgoing!.destroy();
    pair.incoming!.destroy();
    await pair.waitFor('both noticed', () => sender.connection == null && receiver.connection == null,
        disconnecting: true, limit: const Duration(seconds: 30));
  }

  // Cuts the connection when a bit over half of the file, or [bytes] of it, went
  // over the wire (relay), so the receiver never gets the whole file, however
  // fast the machine. Returns where the receiver continued from.
  Future<int> dropHalfway(_Pair pair, MostHomeState sender, MostHomeState receiver,
      PlatformFile selection, {int? bytes}) async {
    await pair.connect(relay: true);
    if (sender.files.isEmpty) sender.addFiles([selection]);
    await sender.offerFile();
    await pair.waitFor('offer', () => receiver.transferPhase == 'incoming');
    // 60 % on the wire: a little over half of the file reaches the disk.
    final wire = bytes ?? selection.size * 3 ~/ 5;
    pair.cutAt = pair.relayed + wire;
    await receiver.answerOffer(true);
    await pair.waitFor('drop point', () => pair.cut, limit: const Duration(minutes: 1));
    final from = receiver.resumedFrom;
    // Close only after the receiver worked through what it got: all but the
    // frame cut in two and the few bytes around each one. Waiting until its
    // file stops growing would end too early on a busy machine.
    await pair.waitFor('worked through', limit: const Duration(minutes: 1),
        () => (receiver.incomingFile?.length ?? 0) > from + wire - 3 * binaryChunkBytes);
    pair._cut();
    await pair.waitFor('both noticed', () => sender.connection == null && receiver.connection == null,
        disconnecting: true, limit: const Duration(seconds: 30));
    expect(receiver.recent.where((item) => item.received && item.filename == selection.name), isEmpty,
        reason: 'the file must not arrive whole before the drop');
    return from;
  }

  Future<void> sendAgain(_Pair pair, MostHomeState sender, MostHomeState receiver,
      PlatformFile selection) async {
    await pair.close();
    await pair.connect();
    if (sender.files.isEmpty) sender.addFiles([selection]);
    await sender.offerFile();
    await pair.waitFor('offer again', () => receiver.transferPhase == 'incoming');
    await receiver.answerOffer(true);
  }

  testWidgets('Resume: the connection drops, the same file continues where it stopped', (tester) async {
    await _withPair(tester, (pair, root) async {
      final sender = pair.left, receiver = pair.right;
      final target = await _target(pair, root);
      const size = 40 * 1024 * 1024 + 3;
      final source = await _writePattern('${root.path}${Platform.pathSeparator}zerwany.bin', size, 3);
      final selection = PlatformFile(name: 'zerwany.bin', size: size, path: source.path);
      await dropHalfway(pair, sender, receiver, selection);
      for (final peer in [sender, receiver]) {
        expect(peer.transferPhase, 'idle');
        expect(peer.incomingFile, isNull);
        expect(peer.verified, isFalse);
      }
      // The received part stays, nothing counts as received yet.
      await pair.waitFor('part kept', () => receiver.partials.count == 1, disconnecting: true);
      expect(await _received(target), isEmpty);
      expect((await _leftovers(target)).where((p) => p.endsWith('.most-part')), hasLength(1));
      final kept = await receiver.partials.rows.single.file.length();
      expect(kept, greaterThan(size ~/ 2));
      expect(receiver.connectionStatus, contains('Wyślij plik ponownie'));

      await sendAgain(pair, sender, receiver, selection);
      await pair.waitFor('resumed transfer', () => sender.transferPhase == 'done' && receiver.transferPhase == 'done',
          limit: const Duration(minutes: 2));
      expect(receiver.resumedFrom, kept);
      expect(sender.resumedFrom, kept);
      expect(receiver.transferDiag.records.first.resumedFrom, kept);
      final saved = await _received(target);
      expect(saved.length, 1);
      await _expectPattern(saved.single, size, 3);
      await _expectNoLeftovers(target);
      expect(receiver.partials.count, 0);
    });
  }, timeout: const Timeout(Duration(minutes: 4)));

  testWidgets('Resume: a download is remembered from its start, so a forced close keeps it', (tester) async {
    await _withPair(tester, (pair, root) async {
      final sender = pair.left, receiver = pair.right;
      final target = await _target(pair, root);
      const size = 24 * 1024 * 1024 + 5;
      final source = await _writePattern('${root.path}${Platform.pathSeparator}zamkniety.bin', size, 29);
      await pair.connect(relay: true);
      sender.addFiles([PlatformFile(name: 'zamkniety.bin', size: size, path: source.path)]);
      await sender.offerFile();
      await pair.waitFor('offer', () => receiver.transferPhase == 'incoming');
      // The relay keeps the rest: a fast machine would finish the file before the checks below.
      pair.holdAt = pair.relayed + size * 3 ~/ 5;
      await receiver.answerOffer(true);
      // Not transferBytes, which follows only every 100 ms.
      await pair.waitFor('half', () => pair.held != null && receiver.incomingFile!.length > size ~/ 2,
          limit: const Duration(minutes: 1));
      // What MOST has already stored, as killing the app would leave it.
      final stored = receiver.partials.rows.map((row) => row.encode()).toList();
      expect(stored, hasLength(1));
      expect(receiver.partials.count, 0, reason: 'a download in progress is not shown as unfinished');
      final afterRestart = PartialStore()..load(stored);
      final row = afterRestart.find(receiver.incomingHash!, size, 'zamkniety.bin', target.path);
      expect(row, isNotNull);
      // Up to two write buffers (streaming.dart) may still be on their way to the disk.
      expect(await row!.file.length(), greaterThan(size ~/ 2 - 8 * binaryChunkBytes));
      // Startup cleanup leaves it alone.
      expect(await removeOrphanParts(target, afterRestart), 0);
      expect(row.file.existsSync(), isTrue);
      // A finished download is forgotten.
      pair.release();
      await pair.waitFor('finished', () => sender.transferPhase == 'done' && receiver.transferPhase == 'done',
          limit: const Duration(minutes: 2));
      expect(receiver.partials.rows, isEmpty);
      await _expectPattern((await _received(target)).single, size, 29);
    });
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets('Resume: two drops in a row, each attempt continues from the last one', (tester) async {
    await _withPair(tester, (pair, root) async {
      final sender = pair.left, receiver = pair.right;
      final target = await _target(pair, root);
      const size = 48 * 1024 * 1024 + 11;
      final source = await _writePattern('${root.path}${Platform.pathSeparator}dwa.bin', size, 17);
      final selection = PlatformFile(name: 'dwa.bin', size: size, path: source.path);
      expect(await dropHalfway(pair, sender, receiver, selection, bytes: size ~/ 4), 0);
      await pair.waitFor('first part', () => receiver.partials.count == 1, disconnecting: true);
      final first = await receiver.partials.rows.single.file.length();
      expect(first, greaterThan(0));

      await pair.close();
      expect(await dropHalfway(pair, sender, receiver, selection, bytes: size ~/ 4), first);
      await pair.waitFor('second part', () => receiver.partials.count == 1, disconnecting: true);
      final second = await receiver.partials.rows.single.file.length();
      expect(second, greaterThan(first));

      await sendAgain(pair, sender, receiver, selection);
      await pair.waitFor('finished', () => sender.transferPhase == 'done' && receiver.transferPhase == 'done',
          limit: const Duration(minutes: 2));
      expect(receiver.resumedFrom, second);
      await _expectPattern((await _received(target)).single, size, 17);
      await _expectNoLeftovers(target);
      expect(receiver.partials.count, 0);
    });
  }, timeout: const Timeout(Duration(minutes: 4)));

  testWidgets('A drop while the recipient prepares leaves nothing and the next attempt works', (tester) async {
    final previous = freeSpaceProbe;
    addTearDown(() => freeSpaceProbe = previous);
    await _withPair(tester, (pair, root) async {
      final sender = pair.left, receiver = pair.right;
      final target = await _target(pair, root);
      const size = 8 * 1024 * 1024;
      final source = await _writePattern('${root.path}${Platform.pathSeparator}wczesny.bin', size, 23);
      final selection = PlatformFile(name: 'wczesny.bin', size: size, path: source.path);
      // Hold the recipient in the middle of its checks.
      final hold = Completer<void>();
      freeSpaceProbe = (path) async {
        await hold.future;
        return null;
      };
      await pair.connect();
      sender.addFiles([selection]);
      await sender.offerFile();
      await pair.waitFor('offer', () => receiver.transferPhase == 'incoming');
      unawaited(receiver.answerOffer(true));
      await dropWhen(pair, sender, receiver, () => receiver.transferPhase == 'choosing');
      hold.complete();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(receiver.incomingFile, isNull);
      expect(receiver.partials.count, 0);
      await _expectNoLeftovers(target);

      freeSpaceProbe = (path) async => null;
      await sendAgain(pair, sender, receiver, selection);
      await pair.waitFor('finished', () => sender.transferPhase == 'done' && receiver.transferPhase == 'done',
          limit: const Duration(minutes: 2));
      expect(receiver.resumedFrom, 0);
      await _expectPattern((await _received(target)).single, size, 23);
    });
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets('Resume: a damaged kept part is caught by SHA-256 and deleted', (tester) async {
    await _withPair(tester, (pair, root) async {
      final sender = pair.left, receiver = pair.right;
      final target = await _target(pair, root);
      const size = 24 * 1024 * 1024;
      final source = await _writePattern('${root.path}${Platform.pathSeparator}uszkodzony.bin', size, 21);
      final selection = PlatformFile(name: 'uszkodzony.bin', size: size, path: source.path);
      await dropHalfway(pair, sender, receiver, selection);
      await pair.waitFor('part kept', () => receiver.partials.count == 1, disconnecting: true);
      // Change one byte of the kept part, as a disk error or tampering would.
      final part = receiver.partials.rows.single.file;
      final bytes = await part.readAsBytes();
      bytes[4096] ^= 0xff;
      await part.writeAsBytes(bytes, flush: true);

      await sendAgain(pair, sender, receiver, selection);
      await pair.waitFor('rejected', () => receiver.connection == null && sender.connection == null,
          disconnecting: true, limit: const Duration(minutes: 2));
      expect(receiver.connectionStatus, 'Niezgodna suma SHA-256. Plik nie został zapisany.');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(await _received(target), isEmpty);
      await _expectNoLeftovers(target);
      expect(receiver.partials.count, 0);
    });
  }, timeout: const Timeout(Duration(minutes: 4)));

  for (final old in ['sender', 'receiver']) {
    testWidgets('Resume: with an older $old the transfer starts over, as before', (tester) async {
      await _withPair(tester, (pair, root) async {
        final sender = pair.left, receiver = pair.right;
        (old == 'sender' ? sender : receiver).resumeProtocol = false;
        final target = await _target(pair, root);
        const size = 24 * 1024 * 1024 + 9;
        final source = await _writePattern('${root.path}${Platform.pathSeparator}stary.bin', size, 5);
        final selection = PlatformFile(name: 'stary.bin', size: size, path: source.path);
        await dropHalfway(pair, sender, receiver, selection);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(receiver.partials.count, 0);
        await _expectNoLeftovers(target);
        expect(receiver.connectionStatus, 'Połączenie zostało przerwane');

        await sendAgain(pair, sender, receiver, selection);
        await pair.waitFor('again from zero', () => sender.transferPhase == 'done' && receiver.transferPhase == 'done',
            limit: const Duration(minutes: 2));
        expect(receiver.resumedFrom, 0);
        expect(sender.resumedFrom, 0);
        await _expectPattern((await _received(target)).single, size, 5);

        // A cancel never sends the new message to an older version.
        await pair.close();
        final second = PlatformFile(name: 'stary2.bin', size: size, path: source.path);
        await pair.connect();
        sender.addFiles([second]);
        await sender.offerFile();
        await pair.waitFor('offer 2', () => receiver.transferPhase == 'incoming');
        await receiver.answerOffer(true);
        await pair.waitFor('a quarter', () => receiver.transferBytes > size ~/ 4, limit: const Duration(minutes: 1));
        sender.cancelWith('Anulowano transfer i rozłączono');
        await pair.waitFor('closed', () => sender.connection == null && receiver.connection == null,
            disconnecting: true);
        expect(receiver.connectionStatus, isNot('Niepoprawny komunikat protokołu'));
        expect(sender.connectionStatus, isNot('Niepoprawny komunikat protokołu'));
      });
    }, timeout: const Timeout(Duration(minutes: 4)));
  }

  testWidgets('Resume: turned off, a dropped transfer leaves nothing behind', (tester) async {
    await _withPair(tester, (pair, root) async {
      final sender = pair.left, receiver = pair.right;
      receiver.partials.hours = 0;
      final target = await _target(pair, root);
      const size = 16 * 1024 * 1024;
      final source = await _writePattern('${root.path}${Platform.pathSeparator}bez.bin', size, 8);
      await dropHalfway(pair, sender, receiver, PlatformFile(name: 'bez.bin', size: size, path: source.path));
      // The part is deleted in the background; a slow runner needs longer.
      final watch = Stopwatch()..start();
      while ((receiver.partials.count > 0 || (await _received(target)).isNotEmpty) &&
          watch.elapsed < const Duration(seconds: 5)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(receiver.partials.count, 0);
      expect(await _received(target), isEmpty);
      await _expectNoLeftovers(target);
    });
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets('iPhone: files land in the Flit folder itself, unfinished ones in a private one', (tester) async {
    await _withPair(tester, (pair, root) async {
      iphoneForTests = root.path;
      try {
        final sender = pair.left, receiver = pair.right;
        final documents = await iosDocuments();
        (receiver as _DeviceState).folder = documents;
        final old = await File('$documents/film.mov').writeAsString('inny film');
        const names = ['film.mov', 'IMG_1.HEIC'], sizes = [3 * 1024 * 1024 + 5, 900];
        await pair.connect();
        sender.addFiles([for (var i = 0; i < 2; i++) PlatformFile(name: names[i], size: sizes[i],
            path: (await _writePattern('${root.path}/${names[i]}', sizes[i], i)).path)]);
        await sender.offerFile();
        for (var i = 0; i < 2; i++) {
          await pair.waitFor('offer $i', () =>
              receiver.transferPhase == 'incoming' && receiver.incomingName == names[i]);
          expect(await Directory(iosParts).list().isEmpty, isTrue);
          await receiver.answerOffer(true);
          await pair.waitFor('file $i', () => receiver.recent.length == i + 1);
        }
        await pair.waitFor('batch end', () => sender.transferPhase == 'done' && sender.files.isEmpty);
        expect(receiver.receivedPaths, ['$documents/film (2).mov', '$documents/IMG_1.HEIC']);
        expect(receiver.savedAction, isNotNull);
        for (var i = 0; i < 2; i++) {
          await _expectPattern(File(receiver.receivedPaths[i]), sizes[i], i);
        }
        expect(await old.readAsString(), 'inny film');
        expect(await Directory(documents).list().length, 3);
        expect(await Directory(iosParts).list().isEmpty, isTrue);
      } finally {
        iphoneForTests = null;
      }
    });
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets('Free space: a file that does not fit is declined before any data moves', (tester) async {
    final previous = freeSpaceProbe;
    addTearDown(() => freeSpaceProbe = previous);
    await _withPair(tester, (pair, root) async {
      final sender = pair.left, receiver = pair.right;
      final target = await _target(pair, root);
      const size = 3 * 1024 * 1024;
      final source = await _writePattern('${root.path}${Platform.pathSeparator}duży.bin', size, 2);
      freeSpaceProbe = (path) async => size ~/ 2;
      await pair.connect();
      sender.addFiles([PlatformFile(name: 'duży.bin', size: size, path: source.path)]);
      await sender.offerFile();
      await pair.waitFor('offer', () => receiver.transferPhase == 'incoming');
      await receiver.answerOffer(true);
      await pair.waitFor('declined', () => sender.transferPhase == 'idle');
      expect(sender.transferStatus, 'Odbiorca ma za mało wolnego miejsca na ten plik');
      expect(receiver.transferStatus, contains('Za mało miejsca'));
      expect(receiver.transferPhase, 'idle');
      // The session stays usable: with enough room the same file goes through.
      freeSpaceProbe = (path) async => 1 << 40;
      await sender.offerFile();
      await pair.waitFor('offer 2', () => receiver.transferPhase == 'incoming');
      await receiver.answerOffer(true);
      await pair.waitFor('sent', () => sender.transferPhase == 'done' && receiver.transferPhase == 'done');
      await _expectPattern((await _received(target)).single, size, 2);
    });
  }, timeout: const Timeout(Duration(minutes: 3)));
}

// Cleanup after a broken connection runs in the background: give it a few
// seconds on a busy CI machine, but a real leak still fails.
Future<void> _expectNoLeftovers(Directory target) async {
  final watch = Stopwatch()..start();
  var left = await _leftovers(target);
  while (left.isNotEmpty && watch.elapsed < const Duration(seconds: 5)) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    left = await _leftovers(target);
  }
  expect(left, isEmpty);
}
