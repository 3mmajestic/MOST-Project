// Not a test itself: devices that receive, and what happens when the same
// files go to several of them, for several_test.dart of each app. A device
// here speaks the real protocol (keys, identity, approval, encrypted frames)
// and has its habit: one takes everything, one says no, one is busy, one is
// gone in the middle of a file, one runs an older version.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' show SnackBar;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

import 'attacker.dart' show attack, until;
import 'clean.dart';

enum Habit {
  takes, // saves everything
  refuses, // answers "no"
  full, // has no room for the file
  busy, // is connected to another device: closes at once
  vanishes, // its network goes away in the middle of a file
  unsure, // saves the file, and goes away before it says so
  cancels, // stops the transfer in the middle
  older, // one file in each connection, no lists
  ancient, // the handshake of MOST 0.1.24
  asks, // the question about the file stays on its screen
  silent, // takes the connection and says nothing
  offers, // offers a file of its own at the same moment
}

class Receiver {
  Receiver._(this.name, this._server, this._identity, this.peer, this.habit) {
    _server.listen((socket) => unawaited(_serve(socket)));
  }
  final String name;
  final ServerSocket _server;
  final DeviceIdentity _identity;
  final PeerIdentity peer;
  Habit habit;

  final saved = <String, Uint8List>{};
  final texts = <String>[], offered = <String>[], refused = <String>[], errors = <Object>[];
  final starts = <int>[]; // the offset at which each file started here
  bool cancelled = false; // the app said that it stops
  int sessions = 0;
  List<int>? token; // it says that it saw the QR code of the app
  void Function()? onChunk, onEnd;
  Socket? _open;
  bool _over = false; // it cancelled and waits for the app to close
  // Like Flit it has one session at a time and closes any other connection at
  // once. When the app ends the session, that is noticed a little later.
  bool _taken = false;
  int turnedAway = 0;

  final _kept = <String, Uint8List>{}; // interrupted parts, by the hash of the file
  final _data = BytesBuilder();
  Map<String, dynamic> _offer = const {};

  // Each has an address of its own, like in a real network. The numbers are
  // loopback addresses, so nothing leaves this computer.
  static Future<Receiver> start(String name, int number, Habit habit) async {
    final identity = await DeviceIdentity.fromSeed(List<int>.filled(32, number));
    final peer = PeerIdentity(base64Encode(identity.publicKey), await identityFingerprint(identity.publicKey));
    return Receiver._(name, await ServerSocket.bind('127.0.0.$number', 0), identity, peer, habit);
  }

  String get address => _server.address.address;
  int get port => _server.port;
  bool get connected => _open != null;

  // Until it noticed the end of its last session.
  Future<void> free() async {
    while (_taken) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
  }

  Future<void> close() async {
    _open?.destroy();
    await _server.close();
  }

  Future<void> _serve(Socket socket) async {
    // The app closes first most of the time: that is no error of the test.
    socket.done.ignore();
    if (_taken) {
      turnedAway++;
      socket.destroy();
      return;
    }
    sessions++;
    if (habit == Habit.busy) {
      socket.destroy();
      return;
    }
    _taken = true;
    _over = false;
    _open = socket;
    final frames = StreamIterator(transferFrames(socket));
    var left = false;
    try {
      left = await _session(socket, frames);
    } on SocketException {
      // The app closed the connection.
    } on FormatException catch (error) {
      // After a cancel from here the app closes at once, maybe in the middle
      // of a frame. Any other time that would be wrong.
      if (!_over || error.message != 'Incomplete frame') errors.add(error);
    } catch (error) {
      errors.add(error);
    } finally {
      _open = null;
      if (left) _taken = false;
      socket.destroy();
      await frames.cancel();
      if (!left) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        _taken = false;
      }
    }
  }

  // True when this device ends the session itself.
  Future<bool> _session(Socket socket, StreamIterator<TransferFrame> frames) async {
    Future<String?> nextLine() async => await frames.moveNext() ? frames.current.text : null;
    if (habit == Habit.silent) {
      while (await frames.moveNext()) {}
      return false;
    }
    if (habit == Habit.ancient) {
      await nextLine();
      socket.writeln('MOST2-key ${base64Encode(List<int>.filled(32, 9))}');
      await nextLine();
      return false;
    }
    final keys = await exchangeKeys(initiator: false, nextLine: nextLine, sendLine: socket.writeln, active: () => true);
    if (keys == null) return false;
    final secure = await SecureSession.start(keys, initiator: false);
    final app = await exchangeIdentity(initiator: false, shared: keys.shared, transcript: keys.transcript,
        own: _identity, nextLine: nextLine, sendLine: socket.writeln, active: () => true);
    if (app == null) return false;
    socket.writeln(await secure.approvalLine(qrToken: token));
    if (!await frames.moveNext()) return false;
    await secure.readApproval(frames.current);
    Future<void> send(Map<String, dynamic> message) async {
      socket.add(await secure.seal(message, binaryChunks: false));
      await socket.flush();
    }

    if (habit == Habit.offers) {
      final hash = base64Encode((await Sha256().hash(const [])).bytes);
      await send({'type': 'offer', 'name': 'odwrotnie.txt', 'size': 0, 'hash': hash, 'repeat': true});
    }
    while (await frames.moveNext()) {
      if (!await _handle(await secure.open(frames.current), send)) return true;
    }
    return false;
  }

  // False when this device ends the connection.
  Future<bool> _handle(Map<String, dynamic> message, Future<void> Function(Map<String, dynamic>) send) async {
    if (_over) return true;
    switch (message['type']) {
      case 'text':
        texts.add(message['text'] as String);
      case 'reject':
        refused.add('${message['reason']}');
      case 'cancel':
        cancelled = true;
        return false;
      case 'offer':
        await _answer(message, send);
      case 'chunk':
        final data = message['data'];
        expect(message['offset'], _data.length);
        _data.add(data is Uint8List ? data : base64Decode(data as String));
        onChunk?.call();
        if (habit == Habit.vanishes) {
          _kept[_offer['hash'] as String] = _data.takeBytes();
          return false;
        }
        if (habit == Habit.cancels) {
          // Like the app (cancelWith), it lets the other side close first.
          // Closing with unread data would reset the connection and could
          // swallow the message.
          _over = true;
          await send({'type': 'cancel'});
        }
      case 'end':
        final content = _data.takeBytes();
        expect(content.length, _offer['size']);
        expect(base64Encode((await Sha256().hash(content)).bytes), _offer['hash']);
        saved[_offer['name'] as String] = content;
        onEnd?.call();
        if (habit == Habit.unsure) return false;
        await send({'type': 'complete', if (habit != Habit.older) 'repeat': true});
      default:
        errors.add('Unexpected message: ${message['type']}');
    }
    return true;
  }

  Future<void> _answer(Map<String, dynamic> offer, Future<void> Function(Map<String, dynamic>) send) async {
    offered.add(offer['name'] as String);
    if (habit == Habit.asks) return;
    if (habit == Habit.refuses || habit == Habit.full) {
      await send({'type': 'reject', if (habit == Habit.full) 'reason': 'space'});
      return;
    }
    _offer = offer;
    _data.clear();
    if (habit == Habit.older) {
      starts.add(0);
      await send({'type': 'accept'});
      return;
    }
    final part = _kept.remove(offer['hash']);
    if (part != null) _data.add(part);
    starts.add(_data.length);
    await send({'type': 'accept', 'binary64': true, 'resume': true, if (part != null) 'from': part.length});
  }
}

// Leads a connection to the device with that address. The port of the app is
// never used: a Flit that runs on this computer may listen there.
class _Network extends IOOverrides {
  _Network(this.app, this.devices, this.slow);
  final MostHomeState app;
  final List<Receiver> devices;
  final Map<Receiver, Future<void>> slow;

  @override
  Future<Socket> socketConnect(host, int port,
      {sourceAddress, int sourcePort = 0, Duration? timeout}) async {
    for (final device in devices) {
      if (device.address != host) continue;
      // The app gave the device a moment after their last session. When this
      // computer is busy, the device may be late all the same: it runs in the
      // same process, so it stood still for as long as the app did.
      final since = app.endedSessions.since(device.address);
      if (app.connection == null && since != null && since.inMilliseconds > 250) await device.free();
      await slow[device];
      return super.socketConnect(host, device.port, timeout: timeout);
    }
    if (port != 45874) return super.socketConnect(host, port, timeout: timeout); // attack (attacker.dart)
    throw const SocketException('No such device in this test');
  }
}

// The app under test, the devices around it, and files to send.
class Around {
  Around(this.tester, this.app, this._folder);
  final WidgetTester tester;
  final MostHomeState app;
  final Directory _folder;
  final devices = <Receiver>[];
  final slow = <Receiver, Future<void>>{}; // a connection to it waits for this
  final contents = <String, Uint8List>{};

  // [known]: trusted, so nobody has to compare a code.
  Future<Receiver> device(String name, {Habit habit = Habit.takes, bool known = true, String? id}) async {
    final device = await Receiver.start(name, devices.length + 2, habit);
    devices.add(device);
    if (known) app.trust.remember(device.peer, name);
    show(device, id: id);
    return device;
  }

  // [id]: another one after Flit was started again on the device. [at]: the
  // address of another device under the name of this one. Names and addresses
  // come from the network, where anyone can announce them.
  void show(Receiver device, {String? id, Receiver? at}) => app.update(
      () => app.peers[id ?? device.name] = (device.name, (at ?? device).address, DateTime.now()));

  // A session with a device whose code was compared by hand.
  Future<void> meet(String id) async {
    app.selectedPeer = id;
    await app.connectPeer();
    await until('code', app, () => app.approveSession != null && app.verificationCode != null);
    await app.approveSession!();
    await until('session', app, () => app.verified && app.sendFrame != null);
  }

  // The code is on the screen, for the device with that name.
  Future<void> question(String name, {required bool warning}) async {
    await until('question about the code', app, () => app.asksCode);
    expect((app.sessionPeer.name, app.peerTrusted, app.identityWarning), (name, false, warning));
    await look();
    expect(find.descendant(of: key('code'), matching: find.text(name)), findsOneWidget);
    await look();
    expect(find.byType(SnackBar), findsNothing); // it would lie on the answers
  }

  Future<PlatformFile> file(String name, int size) async {
    final content = Uint8List.fromList(List<int>.generate(size, (i) => (i * 7 + (i >> 8) + name.length) & 255));
    contents[name] = content;
    final file = await File('${_folder.path}${Platform.pathSeparator}$name').writeAsBytes(content);
    return PlatformFile(name: name, size: size, path: file.path);
  }

  Future<List<PlatformFile>> choose(Map<String, int> sizes) async {
    final files = [for (final MapEntry(key: name, value: size) in sizes.entries) await file(name, size)];
    app.addFiles(files);
    return files;
  }

  Delivery get job => app.delivery!;
  Stop stop(Receiver device) => job.stops.firstWhere((stop) => stop.look.name == device.name);
  void send(List<Receiver> to) => app.deliver([for (final device in to) device.name]);
  Future<void> over([String what = 'delivery']) => until(what, app, () => !app.delivering);

  // One device, tapped on the list: the future ends with the connection.
  void open(String id) => unawaited(app.openDevice(id));
  Future<void> arrived([String what = 'ordinary transfer']) => until(what, app, () => app.transferPhase == 'done');
  Future<void> ended() => until('end of the session', app, () => app.connection == null);

  // The tiles of the start screen that say "Connected".
  Future<List<String>> connected() async {
    app.update(() => app.page = '');
    await look();
    return [for (final id in app.peers.keys)
      if (find.descendant(of: key('peer-$id'), matching: find.text('Połączono')).evaluate().isNotEmpty) id];
  }

  Finder key(String name) => find.byKey(ValueKey(name));
  Future<void> look() => tester.pump(const Duration(milliseconds: 500));
  Future<void> tap(String name) async {
    await look();
    await tester.ensureVisible(key(name));
    await tester.tap(key(name));
    await look();
  }

  void expectSaved(Receiver device, [Iterable<String>? names]) {
    expect(device.saved.keys, unorderedEquals(names ?? contents.keys), reason: device.name);
    for (final MapEntry(key: name, value: content) in device.saved.entries) {
      expect(content, contents[name], reason: '$name on ${device.name}');
    }
  }
}

const _enough = 1536 * 1024; // many frames, and more than resumeMinimumBytes

// [mount] shows the app with its history on and as if it were visible in the
// network, but without real discovery.
void severalScenarios(Future<MostHomeState> Function(WidgetTester tester) mount) {
  void scenario(String what, Future<void> Function(Around all) body) {
    testWidgets('Several devices: $what', (tester) async {
      final app = await mount(tester);
      await tester.runAroundDevices(app, body);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  scenario('all get the text and the files, one after another', (all) async {
    final app = all.app;
    final salon = await all.device('Laptop salon'), biuro = await all.device('Komputer biuro'),
        phone = await all.device('Telefon Oli');
    final files = await all.choose({'pusty.txt': 0, 'umowa.pdf': 70000, 'film.mp4': 900000});
    app.putText('Kod do drzwi: 4512');
    all.send([salon, biuro, phone]);
    expect(app.delivering, isTrue);
    expect(app.shownPage, 'several');
    expect(app.waitingNow, isNull); // nothing goes out twice
    // A second tap, a tap on a device and "Send again" change nothing now.
    app.deliver(['Laptop salon', 'Komputer biuro']);
    await app.openDevice('Telefon Oli');
    var level = 0.0, together = 0;
    await until('delivery', app, () {
      expect(app.severalLevel, greaterThanOrEqualTo(level));
      level = app.severalLevel;
      together = [together, all.devices.where((device) => device.connected).length].reduce((a, b) => a > b ? a : b);
      return !app.delivering;
    });
    expect(all.job.complete, isTrue);
    expect(app.severalLevel, 1);
    expect(together, 1);
    for (final device in all.devices) {
      all.expectSaved(device);
      expect(device.offered, [for (final file in files) file.name]);
      expect(device.texts, ['Kod do drzwi: 4512']);
      expect(device.sessions, 1);
    }
    expect(app.connection, isNull);
    expect(app.files, isEmpty);
    expect([for (final entry in app.recent.reversed) (entry.device, entry.filename)],
        [for (final device in all.devices) for (final file in files) (device.name, file.name)]);
    app.goBack(); // everything arrived: nothing is left to decide
    expect((app.delivery, app.shownPage), (null, ''));
    expect(app.waitingNow, isNull);
  });

  scenario('a problem with one does not stop the others, and only the rest is tried again', (all) async {
    final app = all.app;
    final refuses = await all.device('Odmawia', habit: Habit.refuses), full = await all.device('Bez miejsca', habit: Habit.full),
        busy = await all.device('Zajęty', habit: Habit.busy), gone = await all.device('Znika', habit: Habit.vanishes),
        unsure = await all.device('Nie potwierdza', habit: Habit.unsure), cancels = await all.device('Przerywa', habit: Habit.cancels),
        older = await all.device('Starszy', habit: Habit.older), ancient = await all.device('Dawny', habit: Habit.ancient),
        good = await all.device('Dobry');
    await all.choose({'duży.bin': _enough, 'mały.txt': 100});
    all.send(all.devices);
    await all.over();
    // The longer sentence comes after the first megabyte.
    expect(all.stop(gone).reason, startsWith('Połączenie zostało przerwane'));
    expect({for (final device in all.devices) device.name: (all.stop(device).state, all.stop(device).reason.split('. Wyślij').first)}, {
      'Odmawia': (StopState.failed, 'Odbiorca odrzucił plik'),
      'Bez miejsca': (StopState.failed, 'Odbiorca ma za mało wolnego miejsca na ten plik'),
      'Zajęty': (StopState.failed,
          'Drugie urządzenie nie przyjęło połączenia. Może być połączone z innym. Rozłącz je tam albo spróbuj za chwilę.'),
      'Znika': (StopState.failed, 'Połączenie zostało przerwane'),
      'Nie potwierdza': (StopState.failed, 'Nie otrzymano potwierdzenia zapisu'),
      'Przerywa': (StopState.failed, 'Odbiorca anulował transfer'),
      'Starszy': (StopState.failed, 'To urządzenie ma starszą wersję Flita: jeden plik na raz. Ponów, aby wysłać resztę.'),
      'Dawny': (StopState.failed, 'Druga strona ma starszą wersję (dawniej MOST). Zaktualizuj aplikację na obu urządzeniach.'),
      'Dobry': (StopState.done, ''),
    });
    // "Przerywa" may be one too: a fast network took the whole file before it
    // cancelled, and Flit saves what arrives until the connection is closed.
    expect([for (final device in all.devices) if (device != cancels && all.stop(device).unsure) device.name], ['Nie potwierdza']);
    all.expectSaved(good);
    all.expectSaved(older, ['duży.bin']);
    expect(app.waitingNow, isNull); // one has it all, so the files do not come back
    app.goBack(); // the start screen keeps the way back to it
    expect(app.shownPage, '');
    expect(app.delivery, isNotNull);

    // "Try the rest again" after the problems are gone.
    for (final device in all.devices) {
      device.habit = device == older ? Habit.older : Habit.takes;
    }
    app.retry(all.job.stops);
    await all.over('second time');
    expect(all.job.complete, isTrue);
    all.devices.forEach(all.expectSaved);
    expect(good.sessions, 1);
    for (final device in [refuses, full, busy, gone, unsure, cancels, ancient]) {
      expect(device.sessions, 2, reason: device.name);
    }
    expect(older.offered, ['duży.bin', 'mały.txt']); // the first file stayed where it was
    expect(gone.starts.first, 0);
    expect(gone.starts[1], greaterThan(0)); // it went on from the part that was there
  });

  scenario('new devices wait for the ones that are known, and ask for the code', (all) async {
    final app = all.app;
    final fresh = await all.device('Nowy', known: false), known = await all.device('Znany'),
        open = await all.device('Połączony', known: false);
    await all.meet('Połączony');
    await all.choose({'a.txt': 10});
    all.send([fresh, known, open]);
    expect([for (final stop in all.job.stops) stop.look.name], ['Połączony', 'Znany', 'Nowy']);
    await until('question about the code', app, () => app.job?.current?.look.name == 'Nowy' && app.asksCode);
    expect(open.sessions, 1); // the open session was used
    all.expectSaved(open);
    all.expectSaved(known);
    expect(fresh.offered, isEmpty);
    await app.approveSession!();
    await all.over();
    expect(all.job.complete, isTrue);
    all.expectSaved(fresh);
  });

  scenario('one can be left out: in the middle, before its turn, while it asks or says nothing', (all) async {
    final app = all.app;
    final middle = await all.device('W połowie'), asks = await all.device('Pyta', habit: Habit.asks),
        silent = await all.device('Milczy', habit: Habit.silent), later = await all.device('Później'),
        good = await all.device('Dobry');
    await all.choose({'duży.bin': _enough * 2, 'mały.txt': 100});
    middle.onChunk = () {
      middle.onChunk = null;
      expect(app.transferPhase, 'sending');
      app.pauseSending();
      expect(app.paused, isTrue);
      app.skip(all.stop(middle));
    };
    all.send(all.devices);
    app.skip(all.stop(later));
    await until('offer', app, () => asks.offered.isNotEmpty && app.transferPhase == 'offered');
    expect(middle.cancelled, isTrue);
    expect(middle.saved, isEmpty);
    app.skip(all.stop(asks));
    await until('connection', app, () => silent.sessions == 1 && app.connection != null);
    app.skip(all.stop(silent));
    await all.over();
    expect([for (final stop in all.job.stops) stop.state],
        [StopState.skipped, StopState.skipped, StopState.skipped, StopState.skipped, StopState.done]);
    expect(later.sessions, 0);
    expect(asks.offered, ['duży.bin']);
    all.expectSaved(good);
    // One of them after all.
    app.retry([all.stop(later)]);
    await all.over('second time');
    all.expectSaved(later);
    expect(all.job.count(StopState.skipped), 3);
  });

  scenario('left out a moment too late is still sent', (all) async {
    final app = all.app;
    final late = await all.device('Prawie'), good = await all.device('Dobry');
    await all.choose({'a.txt': 100});
    late.onEnd = () => app.skip(all.stop(late));
    all.send([late, good]);
    await all.over();
    expect(all.job.complete, isTrue);
  });

  scenario('the reason that ends a connection is the one shown', (all) async {
    final app = all.app;
    final stuck = await all.device('Utknął', habit: Habit.asks), good = await all.device('Dobry');
    await all.choose({'a.txt': 100});
    all.send([stuck, good]);
    await until('offer', app, () => stuck.offered.isNotEmpty && app.transferPhase == 'offered');
    app.disconnectConnection(reason: 'Limit czasu transferu'); // like armTransferTimeout
    await all.over();
    expect((all.stop(stuck).state, all.stop(stuck).reason), (StopState.failed, 'Limit czasu transferu'));
    all.expectSaved(good);
  });

  scenario('stopped: what nobody got waits on the list again', (all) async {
    final app = all.app;
    final asks = await all.device('Pyta', habit: Habit.asks), later = await all.device('Później');
    final files = await all.choose({'a.txt': 10, 'b.txt': 20});
    app.putText('Notatka');
    all.send([asks, later]);
    await until('offer', app, () => asks.offered.isNotEmpty);
    app.addFiles([await all.file('c.txt', 5)]); // chosen meanwhile, for later
    app.stopDelivery();
    await all.over();
    expect(all.job.count(StopState.skipped), 2);
    expect(later.sessions, 0);
    app.closeDelivery();
    expect(app.delivery, isNull);
    expect(app.shownPage, '');
    expect([for (final file in app.files) file.name], ['c.txt', 'a.txt', 'b.txt']);
    expect(app.files.skip(1), [for (final file in files) same(file)]);
    // The text already reached the first one, so it does not come back.
    expect(asks.texts, ['Notatka']);
    expect(app.waitingText, isNull);
  });

  scenario('a text alone', (all) async {
    final app = all.app;
    final salon = await all.device('Laptop salon'), busy = await all.device('Zajęty', habit: Habit.busy);
    app.putText('Tylko tekst');
    all.send([salon, busy]);
    await all.over();
    expect((all.stop(salon).state, all.stop(busy).state), (StopState.done, StopState.failed));
    expect(app.waitingText, isNull);
    busy.habit = Habit.takes;
    app.retry(all.job.stops);
    await all.over('second time');
    await until('the text over there', app, () => busy.texts.isNotEmpty);
    expect([salon.texts, busy.texts], [['Tylko tekst'], ['Tylko tekst']]);
    // Nobody got this one, so it waits again.
    app.closeDelivery();
    app.putText('Drugi tekst');
    salon.habit = busy.habit = Habit.busy;
    all.send([salon, busy]);
    await all.over('third time');
    app.closeDelivery();
    expect(app.waitingText, 'Drugi tekst');
  });

  scenario('one that is out of sight is tried last and waited for', (all) async {
    final app = all.app;
    final first = await all.device('Pierwszy'), again = await all.device('Wraca'),
        lost = await all.device('Zniknął'), good = await all.device('Dobry');
    await all.choose({'a.txt': 10});
    // While the first one saves the file, two of the others go away.
    first.onEnd = () => app.update(() => app.peers.removeWhere((id, _) => id == 'Wraca' || id == 'Zniknął'));
    all.send(all.devices);
    await until('the one in sight', app, () => all.stop(good).state == StopState.done);
    expect((again.sessions, lost.sessions), (0, 0));
    // One was closed and opened again: the same device under a new id. For
    // the other there is only someone else with its name.
    app.update(() => app.peers['obcy'] = ('Zniknął', '127.0.0.99', DateTime.now()));
    all.show(again, id: 'nowe id');
    await all.over();
    expect((all.stop(again).state, all.stop(lost).state), (StopState.done, StopState.failed));
    expect(all.stop(lost).reason, 'Nie widać tego urządzenia w sieci');
    expect(lost.sessions, 0);
    all.expectSaved(again);
  });

  scenario('a change of network in between is waited out', (all) async {
    final app = all.app;
    final salon = await all.device('Laptop salon'), biuro = await all.device('Komputer biuro');
    await all.choose({'a.txt': 10});
    final socket = app.socket;
    salon.onEnd = () => app.socket = null;
    all.send([salon, biuro]);
    await until('first', app, () => all.stop(salon).state == StopState.done && all.job.current == all.stop(biuro));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(biuro.sessions, 0);
    app.socket = socket;
    await all.over();
    expect(all.job.complete, isTrue);
  });

  scenario('an offer from the other side meanwhile is told to wait', (all) async {
    final app = all.app;
    final both = await all.device('Też wysyła', habit: Habit.offers), good = await all.device('Dobry');
    await all.choose({'a.txt': 100, 'b.txt': 200});
    all.send([both, good]);
    await all.over();
    expect(all.job.complete, isTrue);
    expect(both.refused, ['busy']);
    all.expectSaved(both);
    expect((app.incomingName, app.lastSavedPath), (null, null));
  });

  scenario('a file that is gone from the disk fails with its reason and comes back', (all) async {
    final app = all.app;
    final salon = await all.device('Laptop salon'), biuro = await all.device('Komputer biuro');
    final files = await all.choose({'a.txt': 10});
    await File(files.single.path!).delete();
    all.send([salon, biuro]);
    await all.over();
    for (final stop in all.job.stops) {
      expect((stop.state, stop.reason), (StopState.failed, 'Nie udało się odczytać pliku. Wybierz go ponownie.'));
    }
    app.closeDelivery();
    expect(app.files.single, same(files.single));
  });

  scenario('a window for a text stays open, and the text waits for later', (all) async {
    final app = all.app;
    final salon = await all.device('Laptop salon'), biuro = await all.device('Komputer biuro');
    await all.choose({'a.txt': 10});
    all.send([salon, biuro]);
    app.update(() {
      app.composingText = true;
      app.textDraft = 'Piszę';
    });
    await all.over();
    expect((app.composingText, app.textDraft), (true, 'Piszę'));
    await app.keepText('Piszę dalej');
    expect(app.waitingText, 'Piszę dalej');
    expect([...salon.texts, ...biuro.texts], isEmpty);
  });

  scenario('the next one closes the last one', (all) async {
    final app = all.app;
    final salon = await all.device('Laptop salon', habit: Habit.refuses),
        biuro = await all.device('Komputer biuro', habit: Habit.refuses);
    await all.choose({'a.txt': 10});
    all.send([salon, biuro]);
    await all.over();
    app.goBack();
    salon.habit = biuro.habit = Habit.takes;
    await all.choose({'b.txt': 20});
    all.send([salon, biuro]);
    // Nobody got the first file: it waits again and does not go by itself.
    expect([for (final file in app.files) file.name], ['a.txt']);
    await all.over('second one');
    all.expectSaved(salon, ['b.txt']);
    all.expectSaved(biuro, ['b.txt']);
    expect([for (final file in app.files) file.name], ['a.txt']);
  });

  scenario('marked, sent, left out, stopped and tried again by hand', (all) async {
    final app = all.app;
    final salon = await all.device('Salon'), asks = await all.device('Biuro', habit: Habit.asks),
        phone = await all.device('Telefon');
    await all.look();
    expect(all.key('mark-Salon'), findsNothing); // nothing to send yet
    await all.choose({'a.txt': 10});
    await all.tap('mark-Salon');
    expect(find.text('Wyślij do: Salon'), findsOneWidget);
    await all.tap('peer-Biuro'); // from the first mark on, the whole tile marks
    expect(find.text('Wyślij do 2 urządzeń'), findsOneWidget);
    await all.tap('peer-Telefon');
    await all.tap('mark-Telefon');
    expect(app.markedNow, ['Salon', 'Biuro']);
    await all.tap('peer-Telefon');
    await all.tap('several-send');
    expect(app.shownPage, 'several');
    await until('offer', app, () => asks.offered.isNotEmpty && app.transferPhase == 'offered');
    await all.look();
    expect(find.text('Do: Biuro'), findsOneWidget);
    await all.tap('skip-1');
    await all.over();
    await all.look();
    expect(all.stop(asks).state, StopState.skipped);
    all.expectSaved(phone);
    await all.tap('back');
    expect(app.shownPage, '');
    await all.tap('several-moving');
    expect(app.shownPage, 'several');
    // All of it is stopped while the one left out has its second turn.
    await all.tap('again-1');
    await until('second offer', app, () => asks.offered.length == 2 && app.transferPhase == 'offered');
    await all.tap('several-stop');
    await all.over('second time');
    asks.habit = Habit.takes;
    await all.tap('several-again');
    await all.over('third time');
    all.expectSaved(asks);
    expect((salon.sessions, phone.sessions, asks.sessions), (1, 1, 3));
    await all.tap('several-done');
    expect((app.shownPage, app.delivery), ('', null));
    expect(all.key('several-moving'), findsNothing);
    expect(app.waitingNow, isNull);
  });

  scenario('a trusted device at the address of another one gets nothing meant for that one', (all) async {
    final app = all.app;
    final first = await all.device('Pierwszy'), office = await all.device('Biuro'), home = await all.device('Dom');
    await all.choose({'umowa.pdf': 70000});
    app.putText('Kod do drzwi: 4512');
    // While the first one saves the file.
    first.onEnd = () {
      app.peers.remove('Dom');
      all.show(office, at: home);
    };
    all.send([first, office]);
    await all.question('Biuro', warning: true);
    expect(find.text('Czy to „Biuro”?'), findsOneWidget);
    expect(find.textContaining('pod nazwą „Dom”'), findsOneWidget);
    expect(all.key('trust-remember'), findsNothing); // the name belongs to the other one
    await all.tap('code-differs');
    await all.over();
    expect((all.stop(office).state, all.stop(office).reason), (StopState.failed, 'Połączenie odrzucone'));
    expect([...home.texts, ...home.offered], isEmpty);
    expect(app.trust.find(home.peer.key)!.name, 'Dom');
    all.expectSaved(first);
    // Back at its own address: nobody has to compare anything.
    all.show(office);
    app.retry(all.job.stops);
    await all.over('second time');
    all.expectSaved(office);
    expect(office.texts, ['Kod do drzwi: 4512']);
    expect(home.sessions, 1);
  });

  scenario('two names at one address: only the one that the key belongs to gets the files', (all) async {
    final app = all.app;
    final office = await all.device('Biuro'), home = await all.device('Dom');
    all.show(office, at: home);
    await all.choose({'a.txt': 10});
    all.send([office, home]);
    await all.question('Biuro', warning: true);
    expect(home.offered, isEmpty);
    await all.tap('code-differs');
    await all.over();
    expect((all.stop(office).state, all.stop(home).state), (StopState.failed, StopState.done));
    all.expectSaved(home);
    expect([for (final entry in app.recent) entry.device], ['Dom']);
  });

  scenario('an open session is used only for the device it belongs to', (all) async {
    final app = all.app;
    final office = await all.device('Biuro'), home = await all.device('Dom');
    app.selectedPeer = 'Dom';
    await app.connectPeer();
    await until('session', app, () => app.verified && app.sendFrame != null);
    all.show(office, at: home);
    await all.choose({'a.txt': 10});
    all.send([office, home]);
    expect([for (final stop in all.job.stops) stop.look.name], ['Dom', 'Biuro']);
    await all.question('Biuro', warning: true);
    all.expectSaved(home);
    expect((home.sessions, home.offered.length), (2, 1)); // the open one, and the one with the question
    await all.tap('code-differs');
    await all.over();
    expect(all.stop(office).state, StopState.failed);
    expect(home.offered.length, 1);
  });

  scenario('an open session is no answer for a name that another device has too', (all) async {
    final app = all.app;
    final guest = await all.device('Biuro', id: 'gość', known: false);
    await all.meet('gość');
    // A trusted one, which seems to be at the address of the guest.
    final office = await all.device('Biuro'), salon = await all.device('Salon');
    app.peers.remove('gość');
    all.show(office, at: guest);
    await all.choose({'a.txt': 10});
    all.send([office, salon]);
    expect([for (final stop in all.job.stops) stop.look.name], ['Biuro', 'Salon']);
    await all.question('Biuro', warning: true);
    await all.tap('code-differs');
    await all.over();
    expect(guest.offered, isEmpty);
    all.expectSaved(salon);
    app.closeDelivery();
    // Two trusted ones: the session is with one of them, but with which?
    final second = await all.device('Biuro', id: 'drugie'), fresh = await all.device('Nowy', known: false);
    app.selectedPeer = 'drugie';
    await app.connectPeer();
    await until('session', app, () => app.verified && app.sendFrame != null);
    app.peers.remove('drugie');
    all.show(office, at: second);
    await all.choose({'b.txt': 20});
    all.send([office, fresh]);
    expect([for (final stop in all.job.stops) stop.look.name], ['Biuro', 'Nowy']);
    await all.question('Biuro', warning: false);
    await all.tap('code-differs');
    await all.question('Nowy', warning: false);
    expect(second.offered, isEmpty);
    await all.tap('code-same');
    await all.over('second time');
    expect(second.offered, isEmpty);
    all.expectSaved(fresh, ['b.txt']);
  });

  scenario('two new devices of one name: a session with one of them is no answer for the other', (all) async {
    final app = all.app;
    final guest = await all.device('Telefon', id: '1', known: false), other = await all.device('Telefon', id: '2', known: false),
        fresh = await all.device('Nowy', known: false);
    await all.meet('1');
    all.show(other, id: '2', at: guest);
    await all.choose({'a.txt': 10});
    app.deliver(['2', 'Nowy']);
    expect([for (final stop in all.job.stops) stop.look.name], ['Telefon', 'Nowy']);
    await all.question('Telefon', warning: false);
    await all.tap('code-differs');
    await all.question('Nowy', warning: false);
    expect(guest.offered, isEmpty);
    await all.tap('code-same');
    await all.over();
    expect(guest.offered, isEmpty);
    all.expectSaved(fresh);
  });

  scenario('a session with a new device belongs to one name at one address', (all) async {
    final app = all.app;
    final guest = await all.device('Telefon', id: '1', known: false), laptop = await all.device('Laptop', known: false),
        salon = await all.device('Salon');
    await all.meet('1');
    app.peers.remove('1');
    all.show(laptop, at: guest); // another name at that address
    await all.choose({'a.txt': 10});
    all.send([laptop, salon]);
    expect([for (final stop in all.job.stops) stop.look.name], ['Salon', 'Laptop']);
    await all.question('Laptop', warning: false);
    await all.tap('code-differs');
    await all.over();
    expect(guest.offered, isEmpty);
    app.closeDelivery();
    all.show(laptop);
    all.show(guest, id: '1');
    await all.meet('1');
    app.peers.remove('1');
    final other = await all.device('Telefon', id: '2', known: false); // that name at another address
    await all.choose({'b.txt': 20});
    app.deliver(['2', 'Salon']);
    expect([for (final stop in all.job.stops) stop.look.name], ['Salon', 'Telefon']);
    await all.question('Telefon', warning: false);
    await all.tap('code-same');
    await all.over('second time');
    expect(guest.offered, isEmpty);
    all.expectSaved(other, ['b.txt']);
    all.expectSaved(salon);
  });

  scenario('a trusted device with a new name asks once', (all) async {
    final app = all.app;
    final salon = await all.device('Salon'), phone = await all.device('Telefon Oli');
    app.trust.remember(phone.peer, 'localhost'); // its name until today
    await all.choose({'a.txt': 10});
    all.send([salon, phone]);
    await all.question('Telefon Oli', warning: false);
    expect(find.textContaining('pod nazwą „localhost”'), findsOneWidget);
    expect(phone.offered, isEmpty);
    await all.tap('trust-remember');
    await all.tap('code-same');
    await all.over();
    all.expectSaved(phone);
    expect([for (final device in app.trust.devices) device.name], unorderedEquals(['Salon', 'Telefon Oli']));
    app.closeDelivery();
    await all.choose({'b.txt': 20});
    all.send([salon, phone]);
    await all.over('second time');
    all.expectSaved(phone);
  });

  scenario('two trusted devices of one name ask, until the old one is removed', (all) async {
    final app = all.app;
    final old = await all.device('Telefon', id: '1'), phone = await all.device('Telefon', id: '2'),
        salon = await all.device('Salon');
    await all.choose({'a.txt': 10});
    app.deliver(['1', '2']);
    for (final device in [old, phone]) {
      await until('connection', app, () => device.connected);
      await all.question('Telefon', warning: false);
      expect(find.textContaining('Tę nazwę ma więcej niż jedno urządzenie'), findsOneWidget);
      expect(all.key('trust-remember'), findsNothing);
      expect(device.offered, isEmpty);
      await all.tap('code-same');
    }
    await all.over();
    all.expectSaved(old);
    all.expectSaved(phone);
    app.closeDelivery();
    // Only one of them is there. Perhaps Flit was installed again on the same
    // phone, but nothing says so.
    app.update(() => app.peers.remove('1'));
    await all.choose({'b.txt': 20});
    app.deliver(['2', 'Salon']);
    expect([for (final stop in all.job.stops) stop.look.name], ['Salon', 'Telefon']); // the question comes last
    await all.question('Telefon', warning: false);
    expect(phone.offered, ['a.txt']);
    await all.tap('code-same');
    await all.over('second time');
    all.expectSaved(phone);
    app.closeDelivery();
    app.trust.remove(old.peer.key);
    await all.choose({'c.txt': 30});
    app.deliver(['2', 'Salon']);
    await all.over('third time');
    all.expectSaved(phone);
    all.expectSaved(salon, ['b.txt', 'c.txt']);
  });

  scenario('the older of two with one name, at the address of the newer one, is asked about', (all) async {
    final app = all.app;
    final first = await all.device('Pierwszy'), office = await all.device('Biuro'),
        other = await all.device('Biuro', id: 'drugie'); // the older one was not seen since
    await all.choose({'umowa.pdf': 7000});
    first.onEnd = () {
      app.peers.remove('drugie');
      all.show(office, at: other);
    };
    all.send([first, office]);
    await all.question('Biuro', warning: false);
    await all.tap('code-differs');
    await all.over();
    expect((all.stop(office).state, all.stop(office).reason), (StopState.failed, 'Połączenie odrzucone'));
    expect(other.offered, isEmpty);
    all.expectSaved(first);
  });

  scenario('a new device with the name of a trusted one: the trusted one gets nothing meant for it', (all) async {
    final app = all.app;
    final salon = await all.device('Salon'), office = await all.device('Biuro'),
        guest = await all.device('Biuro', id: 'gość', known: false);
    await all.choose({'a.txt': 10});
    salon.onEnd = () {
      app.peers.remove('Biuro');
      all.show(guest, id: 'gość', at: office);
    };
    app.deliver(['gość', 'Salon']);
    await all.question('Biuro', warning: false);
    expect(find.textContaining('Tę nazwę ma więcej niż jedno urządzenie'), findsOneWidget);
    await all.tap('code-differs');
    await all.over();
    expect(office.offered, isEmpty);
    all.expectSaved(salon);
  });

  scenario('a session confirmed while the first device is waited for gets nothing', (all) async {
    final app = all.app;
    final other = await all.device('Inny', known: false), salon = await all.device('Salon'),
        biuro = await all.device('Biuro');
    app.selectedPeer = 'Inny';
    await app.connectPeer();
    await until('code', app, () => app.approveSession != null && app.remoteApproved);
    await all.choose({'a.txt': 10});
    app.putText('Tekst');
    final socket = app.socket;
    app.socket = null; // the network changes
    all.send([salon, biuro]);
    await app.approveSession!();
    expect(app.verified, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    app.socket = socket;
    await all.over();
    expect(all.job.complete, isTrue);
    expect([...other.texts, ...other.offered], isEmpty);
    for (final device in [salon, biuro]) {
      all.expectSaved(device);
      expect(device.texts, ['Tekst']);
    }
  });

  scenario('a QR code does not answer for a device chosen from the list', (all) async {
    final app = all.app;
    final salon = await all.device('Salon'), shown = await all.device('Widział kod', known: false),
        scanned = await all.device('Pokazał kod', known: false);
    shown.token = app.pairingTokens.current(DateTime.now());
    app.expectPairing(PairingCode(scanned.address, key: base64Decode(scanned.peer.key), token: List.filled(16, 1)));
    await all.choose({'a.txt': 10});
    all.send([salon, shown, scanned]);
    await all.question('Pokazał kod', warning: false);
    expect((all.stop(salon).state, all.stop(shown).state), (StopState.done, StopState.failed));
    expect([...shown.offered, ...scanned.offered], isEmpty);
    await all.tap('code-same');
    await all.over();
    all.expectSaved(scanned);
    expect(app.trust.devices, hasLength(1));
  });

  scenario('one new device gets the file, whoever confirms the code first', (all) async {
    final app = all.app;
    final fresh = await all.device('Nowy', known: false);
    await all.choose({'a.txt': 10});
    app.putText('Tekst');
    all.send([fresh]);
    // The other side confirms at once, before anyone looked at the code here.
    await until('question about the code', app, () => app.asksCode && app.remoteApproved);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect((fresh.offered.length, fresh.texts.length), (0, 0));
    await app.approveSession!();
    await until('ordinary transfer', app, () => app.transferPhase == 'done');
    all.expectSaved(fresh);
    expect(fresh.texts, ['Tekst']);
    expect(app.waitingNow, isNull);
  });

  scenario('one device is an ordinary transfer, also next to an unfinished delivery', (all) async {
    final app = all.app;
    final salon = await all.device('Laptop salon'), no = await all.device('Odmawia', habit: Habit.refuses);
    await all.choose({'a.txt': 10});
    all.send([salon, no]);
    await all.over();
    app.goBack();
    await all.choose({'b.txt': 20});
    app.toggleMark('Laptop salon');
    all.send([salon]);
    expect((app.delivering, app.marked.length, app.shownPage), (false, 0, 'device'));
    await until('ordinary transfer', app, () => app.transferPhase == 'done');
    all.expectSaved(salon);
    expect(app.connection, isNotNull); // this session stays open
    // Trying again ends it and goes on with the one that is left.
    no.habit = Habit.takes;
    app.retry(all.job.stops);
    await all.over('second time');
    all.expectSaved(no, ['a.txt']);
    expect(salon.sessions, 2);
    expect(app.connection, isNull);
  });

  scenario('a single one is checked too: a trusted device at the address of another gets nothing', (all) async {
    final app = all.app;
    final office = await all.device('Biuro'), home = await all.device('Dom');
    all.show(office, at: home);
    final files = await all.choose({'umowa.pdf': 70000});
    app.putText('Kod do drzwi: 4512');
    await all.tap('peer-Biuro');
    app.update(() => app.peers['Biuro'] = ('Dom', home.address, DateTime.now())); // another name since the tap
    await all.question('Biuro', warning: true);
    expect(find.text('Czy to „Biuro”?'), findsOneWidget);
    expect(find.textContaining('pod nazwą „Dom”'), findsOneWidget);
    expect(all.key('trust-remember'), findsNothing); // the name belongs to the other one
    await all.tap('code-differs');
    await all.ended();
    expect((home.sessions, home.texts.length, home.offered.length), (1, 0, 0));
    expect(app.trust.find(home.peer.key)!.name, 'Dom');
    // Everything still waits. Back at its own address nobody compares anything.
    expect((app.shownPage, app.waitingText, app.files.single), ('', 'Kod do drzwi: 4512', files.single));
    all.show(office);
    all.open('Biuro');
    await all.arrived();
    all.expectSaved(office);
    expect(office.texts, ['Kod do drzwi: 4512']);
    expect(app.waitingNow, isNull);
    // A new device with that name, at the address of the trusted one.
    app.disconnectConnection();
    final guest = await all.device('Biuro', id: 'gość', known: false);
    app.peers.remove('Biuro');
    all.show(office, id: 'Biuro');
    all.show(guest, id: 'gość', at: office);
    await all.choose({'b.txt': 20});
    all.open('gość');
    await all.question('Biuro', warning: false);
    await all.tap('code-differs'); // no message of the session before lies on it
    await all.ended();
    expect(office.offered, ['umowa.pdf']);
    expect(guest.sessions, 0);
  });

  scenario('a single one with the name of another: asked once in a session, and its session serves several', (all) async {
    final app = all.app;
    final old = await all.device('Telefon', id: '1'), phone = await all.device('Telefon', id: '2'),
        salon = await all.device('Salon');
    await all.choose({'a.txt': 10});
    all.open('2');
    await all.question('Telefon', warning: false);
    expect(find.textContaining('Tę nazwę ma więcej niż jedno urządzenie'), findsOneWidget);
    expect(all.key('trust-remember'), findsNothing);
    expect(phone.offered, isEmpty);
    await all.tap('code-same');
    await all.arrived();
    // The same tile again: this is the device whose code was compared.
    await all.choose({'b.txt': 20});
    all.open('2');
    await until('second file', app, () => phone.saved.length == 2 && app.transferPhase == 'done');
    await all.choose({'c.txt': 30});
    app.deliver(['2', 'Salon']);
    await all.over();
    expect(all.job.complete, isTrue);
    all.expectSaved(phone);
    all.expectSaved(salon, ['c.txt']);
    expect((phone.sessions, old.sessions), (1, 0));
    app.closeDelivery();
    // The old entry is gone: nothing to ask about.
    app.trust.remove(old.peer.key);
    app.update(() => app.peers.remove('1'));
    await all.choose({'d.txt': 40});
    all.open('2');
    await all.arrived('without a question');
    all.expectSaved(phone);
  });

  scenario('a single trusted one with a new name asks once', (all) async {
    final app = all.app;
    final phone = await all.device('Telefon Oli');
    app.trust.remember(phone.peer, 'localhost'); // its name until today
    await all.choose({'a.txt': 10});
    all.open('Telefon Oli');
    await all.question('Telefon Oli', warning: false);
    expect(find.textContaining('pod nazwą „localhost”'), findsOneWidget);
    expect(phone.offered, isEmpty);
    await all.tap('trust-remember');
    await all.tap('code-same');
    await all.arrived();
    expect(app.trust.devices.single.name, 'Telefon Oli');
    app.disconnectConnection();
    await all.choose({'b.txt': 20});
    all.open('Telefon Oli');
    await all.arrived('without a question');
    all.expectSaved(phone);
    expect(phone.sessions, 2);
  });

  scenario('a single one: an open session counts only for the device it belongs to', (all) async {
    final app = all.app;
    final office = await all.device('Biuro');
    // This one connected by itself. Its address stands under another name.
    final guest = await attack(app);
    app.trust.remember(app.peerIdentity!, 'Laptop');
    void show(String name) => app.update(() => app.peers[name] = (name, '127.0.0.1', DateTime.now()));
    show('Biuro');
    final files = await all.choose({'a.txt': 10});
    app.putText('Tekst dla biura');
    await app.openDevice('Biuro');
    expect((app.connection, app.tapped, app.waitingText, app.files.single), (null, null, 'Tekst dla biura', files.single));
    await expectLater(guest.read(), throwsStateError); // closed, and nothing came before that
    // Its own tile uses the session.
    final again = await attack(app);
    show('Laptop');
    await app.openDevice('Laptop');
    expect([(await again.read())['type'], (await again.read())['name']], ['text', 'a.txt']);
    app.disconnectConnection();
    // Nor does the tile of before count for a connection without one.
    all.show(office);
    all.open('Biuro');
    await until('session', app, () => app.verified && app.sendFrame != null);
    app.disconnectConnection();
    final home = await all.device('Dom');
    app.selectedPeer = 'Dom';
    await app.connectPeer();
    await until('session without a tile', app, () => app.verified && app.sendFrame != null);
    expect((app.peerTrusted, app.sessionName, home.sessions), (true, 'Dom', 1));
  });

  scenario('a single one: the session belongs to the tile that opened it, under the name it had', (all) async {
    final app = all.app;
    final phone = await all.device('Telefon', id: '1', known: false);
    await all.choose({'a.txt': 10});
    all.open('1');
    await all.question('Telefon', warning: false);
    await all.tap('code-same');
    await all.arrived();
    // Another tile with that name and that address.
    all.show(phone, id: '2');
    await all.choose({'b.txt': 20});
    all.open('2');
    await all.question('Telefon', warning: false);
    expect(phone.offered, ['a.txt']);
    await all.tap('code-same');
    await all.arrived();
    // Another name on the same tile, and a trusted device that has that name.
    final home = await all.device('Dom');
    app.update(() => app.peers..remove('Dom')..['2'] = ('Dom', phone.address, DateTime.now()));
    await all.choose({'c.txt': 30});
    all.open('2');
    await all.question('Dom', warning: true);
    await all.tap('code-differs');
    await all.ended();
    expect(phone.offered, ['a.txt', 'b.txt']);
    expect((phone.sessions, home.sessions), (3, 0));
  });

  scenario('a single one: a new message replaces those that wait, and none lies on the answers', (all) async {
    final app = all.app;
    // The old one leaves, then the new one comes: two frames for each.
    Future<void> shown() async {
      for (var i = 0; i < 4; i++) {
        await all.look();
      }
    }
    app.error('Pierwsza');
    await shown();
    app.error('Druga');
    app.error('Trzecia');
    await shown();
    expect([for (final text in ['Pierwsza', 'Druga', 'Trzecia']) find.text(text).evaluate().length], [0, 0, 1]);
    await all.device('Telefon', known: false);
    await all.choose({'a.txt': 10});
    app.error('Czwarta');
    all.open('Telefon');
    await all.question('Telefon', warning: false);
    await all.tap('code-differs');
    await all.ended();
  });

  scenario('a single one: a tap before the question appears leaves the session alone', (all) async {
    final app = all.app;
    final phone = await all.device('Telefon', id: '1', known: false);
    await all.device('Telefon', id: '2', known: false); // so the session is no answer for either tile
    await all.choose({'a.txt': 10});
    app.selectedPeer = '1';
    await app.connectPeer(); // without a tile, as if the other side did it
    expect((app.connection != null, app.asksCode, app.shownPage), (true, false, ''));
    await app.openDevice('1');
    expect(app.shownPage, 'device');
    await all.question('Telefon', warning: false);
    await all.tap('code-differs');
    await all.ended();
    expect((phone.sessions, phone.offered.length, app.waitingFiles.length), (1, 0, 1));
  });

  scenario('a single one: during a transfer a tile in doubt gets nothing', (all) async {
    final app = all.app;
    final home = await all.device('Dom', habit: Habit.asks), office = await all.device('Biuro');
    await all.choose({'a.txt': 10});
    all.open('Dom');
    await until('offer', app, () => home.offered.isNotEmpty && app.transferPhase == 'offered');
    all.show(office, at: home);
    await all.choose({'b.txt': 20});
    app.putText('Tekst');
    await app.openDevice('Biuro');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect((home.sessions, home.texts.length, app.following.length), (1, 0, 0));
    expect((app.waitingText, app.waitingFiles.single.name), ('Tekst', 'b.txt'));
    // The tile of the session itself: the text goes at once, the file follows.
    await app.openDevice('Dom');
    await until('text', app, () => home.texts.isNotEmpty);
    expect((app.following.single.name, app.waitingNow), ('b.txt', null));
  });

  scenario('a single one: a scanned QR code does not answer for the tile', (all) async {
    final app = all.app;
    final scanned = await all.device('Pokazał kod', known: false);
    app.expectPairing(PairingCode(scanned.address, key: base64Decode(scanned.peer.key), token: List.filled(16, 1)));
    await all.choose({'a.txt': 10});
    all.open('Pokazał kod');
    await all.question('Pokazał kod', warning: false);
    await all.tap('code-differs');
    await all.ended();
    expect((scanned.offered.length, app.trust.devices.length), (0, 0));
  });

  scenario('a single one: a tap from before a change of network does not undo the next one', (all) async {
    final app = all.app;
    final home = await all.device('Dom'), salon = await all.device('Salon');
    final first = Completer<void>(), second = Completer<void>();
    all.slow.addAll({home: first.future, salon: second.future});
    await all.choose({'a.txt': 10});
    final before = app.openDevice('Dom');
    app.closeConnectionTransport(); // the network changes
    all.open('Salon');
    first.complete();
    await before;
    second.complete();
    await all.arrived();
    all.expectSaved(salon);
    expect(home.offered, isEmpty);
  });

  scenario('a mark keeps the doubt about its name, also when only one of them is left', (all) async {
    final app = all.app;
    final phone = await all.device('Telefon', id: '1'), salon = await all.device('Salon'),
        other = await all.device('Telefon', id: '2', known: false);
    all.show(other, id: '2', at: phone);
    Future<void> asked() async {
      app.update(() => app.peers.remove('1')); // out of sight since the mark
      await all.tap('several-send');
      await all.question('Telefon', warning: false);
      expect(phone.offered, isEmpty);
      await all.tap('code-differs');
    }
    await all.choose({'a.txt': 10});
    await all.tap('mark-2');
    await all.tap('mark-Salon');
    await asked();
    await all.over();
    all.expectSaved(salon);
    app.closeDelivery();
    // The same with one mark.
    all.show(phone, id: '1');
    await all.choose({'b.txt': 20});
    await all.tap('mark-2');
    await asked();
    await all.ended();
    expect((phone.offered.length, other.sessions, app.waitingFiles.single.name), (0, 0, 'b.txt'));
  });

  scenario('a mark is for the device under the name it had', (all) async {
    final app = all.app;
    final salon = await all.device('Salon'), office = await all.device('Biuro'), home = await all.device('Dom');
    void rename() => app.peers['Salon'] = ('Dom', home.address, DateTime.now());
    app.update(() => app.peers.remove('Dom'));
    await all.choose({'a.txt': 10});
    await all.tap('mark-Salon');
    app.update(rename);
    await all.look();
    expect((app.markedNow.length, all.key('several-send').evaluate().length), (0, 0));
    await all.tap('mark-Salon');
    expect(find.text('Wyślij do: Dom'), findsOneWidget);
    await all.tap('mark-Salon');
    expect(app.markedNow, isEmpty);
    // The name changes at the very moment of the tap on "Send".
    all.show(salon);
    await all.tap('mark-Salon');
    await all.tap('mark-Biuro');
    final marked = app.markedNow;
    app.update(rename);
    app.deliver(marked);
    await all.question('Salon', warning: true);
    await all.tap('code-differs');
    await all.over();
    all.expectSaved(office);
    expect((home.sessions, home.offered.length, salon.sessions), (1, 0, 0));
  });

  scenario('a single one: of two tiles with one address, only that of the session is connected', (all) async {
    final app = all.app;
    final home = await all.device('Dom'), office = await all.device('Biuro');
    Future<void> ready() => until('session', app, () => app.verified && app.sendFrame != null);
    all.open('Dom');
    await ready();
    all.show(office, at: home);
    expect(await all.connected(), ['Dom']);
    app.disconnectConnection();
    // Without a tile, as if the other side did it: its key tells which one.
    app.selectedPeer = 'Biuro';
    await app.connectPeer();
    await ready();
    expect(await all.connected(), ['Dom']);
    app.disconnectConnection();
    // Two with one name on the way to several: the one whose turn it is.
    final phone = await all.device('Telefon', id: '1', habit: Habit.asks);
    all.show(phone, id: '2');
    await all.choose({'a.txt': 10});
    app.deliver(['1', 'Dom']);
    await all.question('Telefon', warning: false);
    await all.tap('code-same');
    await until('offer', app, () => phone.offered.isNotEmpty && app.transferPhase == 'offered');
    expect(await all.connected(), ['1']);
    app.stopDelivery();
    await all.over();
  });

  scenario('a new identity key ends it', (all) async {
    final app = all.app;
    final asks = await all.device('Pyta', habit: Habit.asks), later = await all.device('Później');
    await all.choose({'a.txt': 10});
    all.send([asks, later]);
    await until('offer', app, () => asks.offered.isNotEmpty);
    await app.newIdentity();
    await all.over();
    expect(all.job.count(StopState.skipped), 2);
    expect((app.connection, later.sessions), (null, 0));
  });
}

extension on MostHomeState {
  Delivery? get job => delivery;
}

extension AroundDevices on WidgetTester {
  // Real connections and files, with short waits.
  Future<void> runAroundDevices(MostHomeState app, Future<void> Function(Around all) body) async {
    final farewell = Delivery.farewell, patience = Delivery.patience;
    Delivery.farewell = const Duration(milliseconds: 20);
    Delivery.patience = const Duration(milliseconds: 1500);
    final done = await runAsync(() async {
      final folder = await Directory.systemTemp.createTemp('flit-several-');
      final all = Around(this, app, folder);
      IOOverrides.global = _Network(app, all.devices, all.slow);
      try {
        await body(all);
        for (final device in all.devices) {
          expect(device.errors, isEmpty, reason: device.name);
          expect(device.turnedAway, 0, reason: device.name);
        }
        return true;
      } finally {
        app.stopDelivery();
        app.closeConnectionTransport();
        for (final device in all.devices) {
          await device.close();
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
        IOOverrides.global = null;
        await removeTestFolder(folder);
      }
    });
    Delivery.farewell = farewell;
    Delivery.patience = patience;
    expect(done, isTrue);
  }
}
