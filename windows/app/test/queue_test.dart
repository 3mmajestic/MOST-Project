import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

import 'clean.dart';

// Model the v10 response by omitting the optional extension on receipt.
// The actual encryption, save and acknowledgement still run on both peers.
class _LegacyReceiver extends MostApp {
  const _LegacyReceiver({required super.key});

  @override
  State<MostApp> createState() => _LegacyState();
}

class _LegacyState extends MostHomeState {
  @override
  Future<void> handleTransfer(Map<String, dynamic> message, Socket client,
      Future<void> Function(Map<String, dynamic>) send) {
    final copy = Map<String, dynamic>.of(message)..remove('repeat')..remove('binary64');
    return super.handleTransfer(copy, client, send);
  }
}

class _Pair {
  _Pair(this.a, this.b, this.root);
  final MostHomeState a;
  final MostHomeState b;
  final Directory root;

  Future<void> until(bool Function() condition) async {
    final clock = Stopwatch()..start();
    while (!condition()) {
      if (clock.elapsed > const Duration(seconds: 10)) {
        fail('A: ${a.connectionStatus} / ${a.transferPhase} / ${a.transferStatus}\n'
            'B: ${b.connectionStatus} / ${b.transferPhase} / ${b.transferStatus}');
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  Future<void> connect() async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    try {
      final waiting = server.first;
      final client = await Socket.connect(server.address, server.port,
          timeout: const Duration(seconds: 5));
      a.attachConnection(client, initiator: true);
      b.attachConnection(await waiting.timeout(const Duration(seconds: 5)), initiator: false);
    } finally {
      await server.close();
    }
    await until(() => a.approveSession != null && b.approveSession != null);
    expect(a.verificationCode, b.verificationCode);
    expect(a.localApproved || b.localApproved, isFalse);
    await a.approveSession!();
    await b.approveSession!();
    await until(() => a.verified && b.verified && a.sendFrame != null && b.sendFrame != null);
  }

  Future<PlatformFile> file(String name, List<int> bytes) async {
    final folder = await root.createTemp('source-');
    final source = await File('${folder.path}${Platform.pathSeparator}$name').writeAsBytes(bytes);
    return PlatformFile(name: name, path: source.path, size: bytes.length);
  }

  Future<void> incoming(int position, int total) async {
    await until(() => b.transferPhase == 'incoming' && b.incomingIndex == position);
    expect(b.incomingCount, total);
    expect(a.batchSent, position - 1);
    expect(a.transferPhase, 'offered');
    expect(b.incomingFile, isNull);
  }

  Future<void> done() => until(() => a.transferPhase == 'done' && b.transferPhase == 'done');
}

void _queueTest(String description, Future<void> Function(_Pair) run, {bool legacy = false}) {
  testWidgets(description, (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1560, 780);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final left = GlobalKey<MostHomeState>();
    final right = GlobalKey<MostHomeState>();
    await tester.pumpWidget(Row(textDirection: TextDirection.ltr, children: [
      Expanded(child: MostApp(key: left)),
      Expanded(child: legacy ? _LegacyReceiver(key: right) : MostApp(key: right)),
    ]));
    final ok = await tester.runAsync(() async {
      final root = await Directory.systemTemp.createTemp('most-queue-');
      final pair = _Pair(left.currentState!, right.currentState!, root);
      try {
        for (final peer in [pair.a, pair.b]) {
          peer.keepHistory = true;
          peer.downloadDir = (await root.createTemp('destination-')).path;
        }
        await pair.connect();
        await run(pair);
        return true;
      } finally {
        pair.a.closeConnectionTransport();
        pair.b.closeConnectionTransport();
        await removeTestFolder(root);
      }
    });
    expect(ok, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

void main() {
  _queueTest('Send the Android queue preview exactly once after verification', (p) async {
    final send = p.a.sendFrame!;
    final offers = <Map<String,dynamic>>[];
    p.a.sendFrame = (message) {
      if (message['type']=='offer') offers.add(message);
      return send(message);
    };
    p.a.addFiles([await p.file('Łódź.jpg',[1,2]),await p.file('zero.txt',[])]);
    await p.a.offerFile();
    await p.incoming(1,2);
    expect(offers.single['manifest'],[['Łódź.jpg',2],['zero.txt',0]]);
    await p.b.answerOffer(true);
    await p.incoming(2,2);
    expect(offers,hasLength(2));
    expect(offers.last.containsKey('manifest'),isFalse);
    await p.b.answerOffer(true);
    await p.done();
    expect(p.a.files,isEmpty);
  });

  _queueTest('Send again queues the file from its place, without storing where it is', (p) async {
    final item = await p.file('raport.pdf', [1, 2, 3]);
    p.a.addFiles([item]);
    await p.a.offerFile();
    await p.until(() => p.b.transferPhase == 'incoming');
    await p.b.answerOffer(true);
    await p.done();
    final entry = p.a.recent.single;
    expect(p.a.files, isEmpty);
    expect(p.a.canSendAgain(entry), isTrue);
    expect(p.b.canSendAgain(p.b.recent.single), isFalse);
    expect(entry.encode(), isNot(contains('source-')));
    // Changed since: it is queued as it is now.
    await File(item.path!).writeAsBytes([1, 2, 3, 4]);
    p.a.page = 'history';
    await p.a.sendAgain(entry);
    expect(p.a.files.single.size, 4);
    expect(p.a.page, isEmpty);
    p.a.update(p.a.files.clear);
    // Gone: the button goes too, and nothing is queued.
    await File(item.path!).delete();
    await p.a.sendAgain(entry);
    expect(p.a.files, isEmpty);
    expect(p.a.canSendAgain(entry), isFalse);
  });

  _queueTest('One decision accepts a matching queue in the chosen folder only', (p) async {
    final folder = p.b.downloadDir;
    final other = await p.root.createTemp('other-');
    final frames = <String>[];
    final send = p.b.sendFrame!;
    p.b.sendFrame = (message) {
      frames.add(message['type'] as String);
      if (message['type']=='accept') p.b.downloadDir=other.path;
      return send(message);
    };
    p.a.addFiles([await p.file('x.txt',[1]),await p.file('y.txt',[2,3]),await p.file('z.txt',[])]);
    await p.a.offerFile();
    await p.incoming(1,3);
    expect(p.b.acceptGroup,isFalse);
    expect(p.b.manifest,[('x.txt',1),('y.txt',2),('z.txt',0)]);
    p.b.acceptGroup=true;
    await p.b.answerOffer(true);
    await p.until(()=>p.a.files.isEmpty && p.b.transferPhase=='done');
    expect(frames.where((e)=>e=='accept'),hasLength(3));
    expect(await Directory(folder).list().length,3);
    expect(await other.list().length,0);
    expect(p.b.consent,isNull);
    expect(p.b.recent,hasLength(3));
    p.a.prepareNext();
    p.a.addFiles([await p.file('z.txt',[])]);
    await p.a.offerFile();
    await p.incoming(1,1);
    expect(p.b.acceptGroup,isFalse);
    await p.b.answerOffer(false);
    await p.until(()=>p.a.transferPhase=='idle');
  });

  for (final change in ['rename','resize','skip','replace list']) {
    _queueTest('Altered second offer requires a new decision: $change', (p) async {
      final send = p.a.sendFrame!;
      p.a.sendFrame = (message) {
        if (message['type']=='offer' && message['index']==2) {
          return send({...message,
            if(change=='rename') 'name':'changed',
            if(change=='resize') 'size':3,
            if(change=='skip') 'index':3,
            if(change=='replace list') 'manifest':[['one',1],['two',1]],
          });
        }
        return send(message);
      };
      p.a.addFiles([await p.file('one',[1]),await p.file('two',[2])]);
      await p.a.offerFile();
      await p.incoming(1,2);
      p.b.acceptGroup=true;
      await p.b.answerOffer(true);
      await p.until(()=>p.b.transferPhase=='incoming');
      expect(p.b.consent,isNull);
      expect(p.b.incomingFile,isNull);
      expect(p.b.recent.single.filename,'one');
      await p.b.answerOffer(false);
      await p.until(()=>p.a.transferPhase=='idle');
      expect(p.a.files.single.name,'two');
      expect(await Directory(p.b.downloadDir).list().length,1);
    });
  }

  _queueTest('Three decisions, duplicate names and a reverse transfer in the same session', (p) async {
    final code = p.a.verificationCode;
    final data = <List<int>>[[1, 2], [], List.filled(chunkBytes + 1, 7)];
    final selection = [for (final bytes in data) await p.file('Zażółć.txt', bytes)];
    p.a.addFiles(selection);
    await p.a.offerFile();
    final paths = <String>{};
    var previous = 0;
    for (var i = 0; i < data.length; i++) {
      await p.incoming(i + 1, 3);
      await p.b.answerOffer(true, serial: previous);
      expect(p.b.transferPhase, 'incoming');
      expect(p.b.verificationCode, code);
      previous = p.b.offerSerial;
      expect(p.a.files.length, 3 - i);
      expect(p.b.recent, hasLength(i));
      expect(await Directory(p.b.downloadDir).list().length, i);
      await p.b.answerOffer(true, serial: previous);
      await p.until(() => p.b.recent.length == i + 1);
      expect(paths.add(p.b.lastSavedPath!), isTrue);
      expect(await File(p.b.lastSavedPath!).readAsBytes(), orderedEquals(data[i]));
    }
    await p.done();
    expect(p.a.batchSent, 3);
    expect(p.a.files, isEmpty);
    expect(p.a.recent, hasLength(3));
    // Straight in the chosen folder; a taken name gets a number.
    final folder = p.b.downloadDir, slash = Platform.pathSeparator;
    expect(paths, {for (final name in ['Zażółć.txt', 'Zażółć (2).txt', 'Zażółć (3).txt']) '$folder$slash$name'});
    expect(p.b.savedWhere, 'Zapisano jako „Zażółć (3).txt” w: $folder');
    expect(p.a.canContinue && p.b.canContinue, isTrue);
    p.b.prepareNext();
    p.b.addFiles([await p.file('reply.txt', [42])]);
    await p.b.offerFile();
    await p.until(() => p.a.transferPhase == 'incoming');
    expect(p.a.verificationCode, code);
    await p.a.answerOffer(true);
    await p.done();
    expect(await File(p.a.lastSavedPath!).readAsBytes(), [42]);
    expect(p.a.savedWhere, 'Zapisano w: ${p.a.downloadDir}');
    expect(p.a.recent.first.received, isTrue);
  });

  _queueTest('A file that can run code keeps a folder of its own, the taskbar follows the transfer', (p) async {
    final bar = <double>[];
    p.b.taskbar = TaskbarProgress((value) async => bar.add(value));
    p.a.addFiles([await p.file('version.dll', List.filled(3 * chunkBytes, 5))]);
    await p.a.offerFile();
    await p.incoming(1, 1);
    expect(bar, isEmpty);
    await p.b.answerOffer(true);
    await p.done();
    final saved = File(p.b.lastSavedPath!);
    expect(saved.parent.parent.path, p.b.downloadDir);
    expect(await Directory(p.b.downloadDir).list().length, 1);
    expect(p.b.savedWhere, 'Zapisano w: ${saved.parent.path}');
    await p.until(() => bar.isNotEmpty && bar.last == -1);
    expect(bar[bar.length - 2], 1);
  });

  test('The taskbar gets whole percents once, and a failure changes nothing', () async {
    final seen = <double>[];
    final bar = TaskbarProgress((value) async {
      seen.add(value);
      throw StateError('no taskbar');
    });
    bar.clear();
    for (final done in [0, 1, 9, 10, 11, 500, 1000, 2000]) {
      bar.show(done, 1000);
    }
    bar
      ..clear()
      ..clear()
      ..show(0, 0);
    await Future<void>.delayed(Duration.zero);
    expect(seen, [0, .01, .5, 1, -1, 0]);
  });

  _queueTest('Declining the second file pauses the remaining selection, late additions stay local', (p) async {
    final one = await p.file('one', [1]);
    final two = await p.file('two', [2]);
    final three = await p.file('three', [3]);
    p.a.addFiles([one, two]);
    await p.a.offerFile();
    await p.incoming(1, 2);
    p.a.addFiles([three]);
    await p.b.answerOffer(true);
    await p.incoming(2, 2);
    await p.b.answerOffer(false);
    await p.until(() => p.a.transferPhase == 'idle');
    expect(p.a.files, [two, three]);
    expect(p.a.recent.single.filename, 'one');
    expect(p.b.recent.single.filename, 'one');
    expect(p.b.verified, isTrue);
    p.a.files.remove(two);
    await p.a.offerFile();
    await p.incoming(1, 1);
    expect(p.b.incomingName, 'three');
    await p.b.answerOffer(true);
    await p.done();
    expect(p.b.recent.map((e) => e.filename), ['three', 'one']);
  });

  _queueTest('Cancel after one acknowledgement, reconnect and finish only pending files', (p) async {
    final code = p.a.verificationCode;
    final two = await p.file('second', [2]);
    p.a.addFiles([await p.file('first', [1]), two]);
    await p.a.offerFile();
    await p.incoming(1, 2);
    await p.b.answerOffer(true);
    await p.incoming(2, 2);
    p.a.stopTransfer(p.a.transferPhase);
    await p.until(() => p.a.connection == null && p.b.connection == null);
    expect(p.a.files, [two]);
    expect(p.b.recent.single.filename, 'first');
    expect(p.a.verificationCode, isNull);
    expect(p.b.verified, isFalse);
    await p.connect();
    expect(p.a.verificationCode, isNot(code));
    expect(p.a.transferPhase, 'idle');
    await p.a.offerFile();
    await p.incoming(1, 1);
    await p.b.answerOffer(true);
    await p.done();
    expect(p.a.files, isEmpty);
    expect(p.b.recent.map((e) => e.filename), ['second', 'first']);
  });

  _queueTest('No repeat capability means exactly one file before reconnect', (p) async {
    final pending = await p.file('pending', [4]);
    p.a.addFiles([await p.file('first', [1]), pending]);
    await p.a.offerFile();
    await p.until(() => p.b.transferPhase == 'incoming');
    await p.b.answerOffer(true);
    await p.done();
    expect(p.a.canContinue || p.b.canContinue, isFalse);
    expect(p.a.binaryChunks || p.b.binaryChunks, isFalse);
    p.a.prepareNext();
    await p.a.offerFile();
    expect(p.a.files, [pending]);
    expect(p.b.recent.single.filename, 'first');
    expect(p.a.transferPhase, 'done');
  }, legacy: true);

  _queueTest('No partial queue start for an unrepresentable size', (p) async {
    p.a.addFiles([await p.file('ok', [1]),
      PlatformFile(name: 'too-big', path: 'too-big', size: maxFileBytes + 1)]);
    await p.a.offerFile();
    expect(p.a.transferPhase, 'idle');
    expect(p.b.transferPhase, 'idle');
    expect(p.a.files.length, 2);
    expect(p.b.recent, isEmpty);
  });
}
