import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

import 'clean.dart';

enum _Scenario {
  empty(0),
  multiChunk(chunkBytes * 2 + 37),
  crossedOffers(chunkBytes),
  changedFileAndDisconnect(1),
  interrupted(chunkBytes * 2),
  missingConfirmation(257),
  legacyLarge(17 * 1024 * 1024 + 19),
  aboveLegacyLimit(17 * 1024 * 1024 + 19);

  const _Scenario(this.size);
  final int size;
}

// Fail a single write at a known boundary. All other frames use the real
// encrypted socket. No fault injection code is compiled into the application.
class _InterruptedApp extends MostApp {
  const _InterruptedApp({required super.key, required this.before});
  final String before;

  @override
  State<MostApp> createState() => _InterruptedState();
}

class _InterruptedState extends MostHomeState {
  @override
  bool get supportsBinaryChunks => false;
  bool triggered = false;

  @override
  Future<void> handleTransfer(
    Map<String, dynamic> message,
    Socket client,
    Future<void> Function(Map<String, dynamic>) send,
  ) {
    final before = (widget as _InterruptedApp).before;
    return super.handleTransfer(message, client, (frame) async {
      if (!triggered && frame['type'] == before &&
          (before != 'chunk' || frame['offset'] == chunkBytes)) {
        triggered = true;
        throw const SocketException('Simulated interrupted write');
      }
      await send(frame);
    });
  }
}

// Real TCP and file I/O, isolated from LAN discovery, the Windows process lock,
// user preferences and platform dialogs. Both ends run the application code.
void main() {
  for (final scenario in _Scenario.values) {
    final size = scenario.size;
    testWidgets('TCP loopback: ${scenario.name} ($size B)', (tester) async {
      final left = GlobalKey<MostHomeState>();
      final right = GlobalKey<MostHomeState>();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1560, 780);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(Row(textDirection: TextDirection.ltr, children: [
        Expanded(child: scenario == _Scenario.interrupted
            ? _InterruptedApp(key: left, before: 'chunk')
            : MostApp(key: left)),
        Expanded(child: scenario == _Scenario.legacyLarge
            ? _InterruptedApp(key: right, before: 'never')
            : scenario == _Scenario.missingConfirmation
            ? _InterruptedApp(key: right, before: 'complete')
            : MostApp(key: right)),
      ]));
      final sender = left.currentState!;
      final receiver = right.currentState!;
      final completed = await tester.runAsync(() async {
        final root = await Directory.systemTemp.createTemp('most-loopback-');
        ServerSocket? listener;
        Socket? outgoing;
        Socket? incoming;
        try {
          const filename = 'Łódź 01.bin';
          final data = Uint8List(size);
          for (var i = 0; i < size; i++) {
            data[i] = (i ^ (i >> 8) ^ (i >> 16)) & 255;
          }
          final source = await File('${root.path}${Platform.pathSeparator}$filename').writeAsBytes(data);
          final target = await Directory('${root.path}${Platform.pathSeparator}received').create();
          final selection = PlatformFile(name: filename, size: size, path: source.path);
          sender.addFiles([selection]);
          receiver.downloadDir = target.path;
          receiver.keepHistory = true;
          final simulateLoss = scenario == _Scenario.interrupted ||
              scenario == _Scenario.missingConfirmation;
          final benchmark = scenario == _Scenario.legacyLarge || scenario == _Scenario.aboveLegacyLimit;
          sender.keepHistory = benchmark || simulateLoss;

          listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
          final accepted = listener.first;
          outgoing = await Socket.connect(listener.address, listener.port,
              timeout: const Duration(seconds: 5));
          incoming = await accepted.timeout(const Duration(seconds: 5));
          // Also send from the accepting side of a TCP connection.
          final reverse = scenario == _Scenario.multiChunk;
          (reverse ? receiver : sender).attachConnection(outgoing, initiator: true);
          (reverse ? sender : receiver).attachConnection(incoming, initiator: false);

          Future<void> waitFor(String stage, bool Function() ready, {
            Duration limit = const Duration(seconds: 10),
            bool disconnecting = false,
          }) async {
            final watch = Stopwatch()..start();
            while (!ready()) {
              if (watch.elapsed > limit ||
                  (!disconnecting && (sender.connection == null || receiver.connection == null))) {
                fail('$stage: ${sender.connectionStatus} / ${sender.transferStatus} / '
                    '${receiver.connectionStatus} / ${receiver.transferStatus}');
              }
              await Future<void>.delayed(const Duration(milliseconds: 10));
            }
          }

          await waitFor('key exchange', () =>
              sender.verificationCode != null && receiver.verificationCode != null);
          expect(sender.verificationCode, matches(RegExp(r'^[A-F0-9]{16}$')));
          expect(receiver.verificationCode, sender.verificationCode);
          final first = scenario == _Scenario.empty ? sender : receiver;
          final second = scenario == _Scenario.empty ? receiver : sender;
          await first.approveSession!();
          await waitFor('first approval', () => second.remoteApproved);
          await sender.offerFile();
          expect(sender.transferPhase, 'idle');
          expect(receiver.transferPhase, 'idle');
          await second.approveSession!();
          await waitFor('mutual approval', () => sender.verified && receiver.verified &&
              sender.sendFrame != null && receiver.sendFrame != null);

          if (scenario == _Scenario.changedFileAndDisconnect) {
            await source.writeAsBytes([1, 2]);
            await sender.offerFile();
            expect(sender.transferPhase, 'idle');
            expect(sender.outgoingSource, isNull);
            expect(receiver.incomingName, isNull);
            await source.writeAsBytes(data);
            await sender.offerFile();
            await waitFor('pending decision', () => receiver.transferPhase == 'incoming');
            sender.closeConnectionTransport();
            await waitFor('disconnect', () => receiver.connection == null, disconnecting: true);
            expect(receiver.transferPhase, 'idle');
            expect(receiver.incomingName, isNull);
            expect(receiver.verified, isFalse);
            expect(receiver.recent, isEmpty);
            expect(await target.list().toList(), isEmpty);
            return true;
          }

          if (scenario == _Scenario.crossedOffers) {
            // Make one side spend longer reading while the first offer arrives.
            const largerSize = 2 * 1024 * 1024;
            final larger = await File('${root.path}${Platform.pathSeparator}larger.bin')
                .writeAsBytes(Uint8List(largerSize));
            receiver.addFiles([PlatformFile(
              name: 'larger.bin', size: largerSize, path: larger.path,
            )]);
            await Future.wait([sender.offerFile(), receiver.offerFile()]);
            await waitFor('crossed offers', () =>
                sender.transferPhase == 'idle' && receiver.transferPhase == 'idle');
            expect(sender.outgoingSource, isNull);
            expect(receiver.outgoingSource, isNull);
            expect(receiver.verified && sender.verified, isTrue);
          } else if (!simulateLoss && !benchmark) {
            await sender.offerFile();
            await waitFor('first offer', () => receiver.transferPhase == 'incoming');
            expect(receiver.incomingName, filename);
            expect(receiver.transferTotal, size);
            await receiver.answerOffer(false);
            await waitFor('rejection', () => sender.transferPhase == 'idle');
          }
          expect(await target.list().toList(), isEmpty);
          expect(receiver.recent, isEmpty);

          await sender.offerFile();
          await waitFor('offer', () => receiver.transferPhase == 'incoming');
          expect(sender.recent, isEmpty);
          expect(await target.list().toList(), isEmpty);
          final timer = Stopwatch()..start();
          await receiver.answerOffer(true);
          if (simulateLoss) {
            await waitFor('both endpoints closed', () =>
                sender.connection == null && receiver.connection == null,
                disconnecting: true);
            for (final peer in [sender, receiver]) {
              expect(peer.transferPhase, 'idle');
              expect(peer.verified, isFalse);
              expect(peer.verificationCode, isNull);
              expect(peer.sendFrame, isNull);
              expect(peer.outgoingSource, isNull);
              expect(peer.incomingFile, isNull);
              expect(peer.transferTimer?.isActive, isNot(true));
            }
            expect(sender.recent, isEmpty);
            if (scenario == _Scenario.interrupted) {
              expect((sender as _InterruptedState).triggered, isTrue);
              expect(await target.list().toList(), isEmpty);
              expect(receiver.lastSavedPath, isNull);
              expect(receiver.recent, isEmpty);
            } else {
              expect((receiver as _InterruptedState).triggered, isTrue);
              expect(sender.connectionStatus, 'Nie otrzymano potwierdzenia zapisu');
              expect(receiver.connectionStatus, 'Zapisano plik, ale nie udało się potwierdzić odbioru');
              expect(receiver.recent.single.filename, filename);
              final saved = File(receiver.lastSavedPath!);
              expect(saved.parent.path, target.path);
              expect(listEquals(await saved.readAsBytes(), data), isTrue);
            }
            return true;
          }

          await waitFor('acknowledgement', () =>
              sender.transferPhase == 'done' && receiver.transferPhase == 'done',
              limit: const Duration(minutes: 2));
          timer.stop();
          if (benchmark) {
            expect(sender.binaryChunks, scenario == _Scenario.aboveLegacyLimit);
            expect(receiver.binaryChunks, sender.binaryChunks);
            debugPrint('MOST_BENCH binary=${sender.binaryChunks} bytes=$size us=${timer.elapsedMicroseconds}');
          }
          expect(sender.transferBytes, size);
          expect(receiver.transferBytes, size);
          expect(sender.outgoingSource, isNull);
          expect(receiver.incomingFile, isNull);
          final saved = File(receiver.lastSavedPath!);
          expect(saved.path, '${target.path}${Platform.pathSeparator}$filename');
          expect(await target.list().length, 1);
          expect(listEquals(await saved.readAsBytes(), data), isTrue);
          expect(receiver.recent.single.filename, filename);
          expect(receiver.recent.single.bytes, size);
          expect(receiver.recent.single.received, isTrue);
          if (sender.keepHistory) {
            expect(sender.recent.single.filename, filename);
            expect(sender.recent.single.received, isFalse);
            expect(sender.recent.single.bytes, size);
          } else {
            expect(sender.recent, isEmpty);
          }
          return true;
        } finally {
          sender.closeConnectionTransport();
          receiver.closeConnectionTransport();
          outgoing?.destroy();
          incoming?.destroy();
          await listener?.close();
          await removeTestFolder(root);
        }
      });
      expect(completed, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
