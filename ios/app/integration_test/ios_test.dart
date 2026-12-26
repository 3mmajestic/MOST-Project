// Runs in the iPhone simulator on CI: the native side (AppDelegate.swift) and
// the shared cryptography on iOS, and a real transfer over the loopback.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:most/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test('The native side knows the phone and keeps the same private folders', () async {
    final hardware = await androidChannel.invokeMapMethod<String, String>('hardwareModel');
    expect(hardware!['model'], startsWith('iPhone'));
    expect(iphoneModel(hardware['model']), startsWith('iPhone '));
    // Made by the native side at the start, before any transfer.
    expect(await Directory(iosParts).exists(), isTrue);
    expect(await androidChannel.invokeListMethod<dynamic>('sharedItems'), isEmpty);
    // Copies for sending go away; a file elsewhere never does.
    final copy = File('${Directory.systemTemp.path}/outgoing/1/a.txt');
    final other = File('${Directory.systemTemp.path}/inne/1/a.txt');
    for (final file in [copy, other]) {
      await file.create(recursive: true);
    }
    await androidChannel.invokeMethod<void>('dropCopies', {'paths': [copy.path, other.path, '/a.txt', '']});
    expect(await copy.parent.exists(), isFalse);
    expect(await other.exists(), isTrue);
    // The share menu opens only for files from the Flit folder.
    expect(await androidChannel.invokeMethod<bool>('shareFiles', {'paths': [other.path, '/etc/hosts']}), isFalse);
    expect(await androidChannel.invokeMethod<bool>('localNetworkDenied', {'host': 'to nie adres'}), isFalse);
    await other.parent.parent.delete(recursive: true);
  });

  test('The security self-tests pass on iOS', () async {
    for (final item in coreSelfTests()) {
      expect(await item.run(), isNotEmpty, reason: item.en);
    }
  });

  test('The identity key is sealed with the Keychain', () async {
    const vault = KeystoreVault();
    expect(vault.name, 'Keychain');
    final seed = List<int>.generate(32, (i) => i * 5 % 256);
    final sealed = (await vault.seal(seed))!;
    expect(sealed, isNot(contains(base64Encode(seed))));
    expect(await vault.open(sealed), seed);
    final box = base64Decode(sealed);
    box[box.length - 1] ^= 1;
    expect(await vault.open(base64Encode(box)), isNull);
  });

  test('Free space, SHA-256 and the MOST folder', () async {
    final folder = await iosDocuments();
    expect(await androidChannel.invokeMethod<int>('freeSpace', {'path': folder}), greaterThan(1 << 20));
    final file = File('$folder/hash.bin');
    final bytes = Uint8List.fromList(List<int>.generate(3 << 20, (i) => (i * 31 + 7) & 255));
    await file.writeAsBytes(bytes);
    expect(await androidFileHash(file.path, (_) {}), base64Encode((await Sha256().hash(bytes)).bytes));
    await file.delete();
  });

  test('A direct packet reaches the discovery port', () async {
    final socket = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    final packet = Uint8List.fromList(utf8.encode('hello'));
    final received = socket.where((e) => e == RawSocketEvent.read).map((_) => socket.receive())
        .where((d) => d != null).first;
    // An address where nobody answers must not stop the others.
    expect(await androidChannel.invokeMethod<int>('udpSend',
        {'data': packet, 'hosts': ['192.0.2.1', '127.0.0.1'], 'port': socket.port}), greaterThan(0));
    expect((await received.timeout(const Duration(seconds: 5)))!.data, packet);
    socket.close();
  });

  testWidgets('A file goes from one MOST to another and lands in the MOST folder', (tester) async {
    SharedPreferences.setMockInitialValues({'onboarded': true, 'newsSeen': appVersion});
    final left = GlobalKey<MostHomeState>(), right = GlobalKey<MostHomeState>();
    // One on top of the other, so that each has the whole screen: half of an
    // iPhone's width is narrower than any phone.
    await tester.pumpWidget(MaterialApp(home: Stack(fit: StackFit.expand, children: [
      MostHome(key: left), MostHome(key: right),
    ])));
    final a = left.currentState!, b = right.currentState!;
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final accepted = server.first;
    final outgoing = await Socket.connect(server.address, server.port);
    a.attachConnection(outgoing, initiator: true);
    b.attachConnection(await accepted, initiator: false);
    Future<void> until(String what, bool Function() ready) async {
      final watch = Stopwatch()..start();
      while (!ready()) {
        if (watch.elapsed > const Duration(seconds: 60)) {
          fail('$what: ${a.connectionStatus} / ${b.connectionStatus} / ${b.transferStatus}');
        }
        await tester.pump(const Duration(milliseconds: 20));
      }
    }
    await until('code', () => a.verificationCode != null && b.verificationCode != null);
    expect(a.verificationCode, b.verificationCode);
    await a.approveSession!();
    await b.approveSession!();
    await until('session', () => a.verified && b.verified && a.sendFrame != null && b.sendFrame != null);
    // A file with this name is there already and has to stay as it is.
    final documents = await iosDocuments();
    final taken = await File('$documents/zdjęcie.heic').writeAsString('inne');
    final source = File('${Directory.systemTemp.path}/zdjęcie.heic');
    final bytes = Uint8List.fromList(List<int>.generate(5 << 20, (i) => (i * 17 + (i >> 9)) & 255));
    await source.writeAsBytes(bytes);
    a.addFiles([PlatformFile(name: 'zdjęcie.heic', size: bytes.length, path: source.path)]);
    await a.offerFile();
    await until('offer', () => b.transferPhase == 'incoming');
    await b.answerOffer(true);
    await until('saved', () => a.transferPhase == 'done' && b.transferPhase == 'done');
    expect(b.lastSavedPath, '$documents/zdjęcie (2).heic');
    expect(await File(b.lastSavedPath!).readAsBytes(), bytes);
    expect(await taken.readAsString(), 'inne');
    expect(await Directory(iosParts).list().isEmpty, isTrue);
    a.disconnectConnection();
    b.disconnectConnection();
    await server.close();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  // Last, because the window stays open.
  test('The photo window opens and Flit waits for the choice', () async {
    var answered = false;
    Future<Object?> pick() => androidChannel.invokeMethod<Object?>('pickFiles', {'photos': true});
    unawaited(pick().then((_) => answered = true, onError: (Object _) => answered = true));
    await Future<void>.delayed(const Duration(seconds: 5));
    expect(answered, isFalse);
    await expectLater(pick(), throwsA(isA<PlatformException>()));
  });
}
