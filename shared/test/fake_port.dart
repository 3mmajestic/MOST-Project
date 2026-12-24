import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

const everyone = '255.255.255.255';

// A datagram socket that fails like the one of dart:io: the packet that
// cannot leave returns 0, a microtask later the error is reported and the
// socket closes, and the end of the stream says that its port is free.
class FakePort extends Stream<RawSocketEvent> implements RawDatagramSocket {
  FakePort(this.blocked);

  // Where no packet can go. The ports of one test share it, like a network.
  final Set<String> blocked;
  final sent = <String>[];
  final _arrived = Queue<Datagram>();
  bool busy = false, closed = false;
  final _events = StreamController<RawSocketEvent>(sync: true);

  @override
  int send(List<int> buffer, InternetAddress address, int port) {
    if (closed || busy) return 0;
    if (!blocked.contains(address.address)) {
      sent.add(address.address);
      return buffer.length;
    }
    scheduleMicrotask(fail);
    return 0;
  }

  // Also what a failed receive does.
  void fail() {
    _events.addError(const SocketException('Send failed', osError: OSError('Network is unreachable', 101)));
    close();
  }

  void arrive(String from, Map<String, Object> message) {
    _arrived.add(Datagram(utf8.encode(jsonEncode(message)), InternetAddress(from), 45873));
    _events.add(RawSocketEvent.read);
  }

  @override
  Datagram? receive() => _arrived.isEmpty ? null : _arrived.removeFirst();

  @override
  int get port => 45873;

  @override
  void close() {
    if (closed) return;
    closed = true;
    Timer.run(() => unawaited(_events.close()));
  }

  @override
  StreamSubscription<RawSocketEvent> listen(void Function(RawSocketEvent event)? onData,
      {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      _events.stream.listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// Either app in a made-up network: what reads the real one is replaced.
mixin FakeNetwork on MostHomeState {
  final blocked = <String>{};
  final networks = <String>{}; // the broadcast addresses of this device
  final ports = <FakePort>[];
  int readings = 0;

  @override
  Future<void> startDiscovery() {
    bindDiscovery = ({required broadcast}) async {
      ports.add(FakePort(blocked));
      return ports.last;
    };
    return super.startDiscovery();
  }

  @override
  Future<void> startConnectionListener() async {}
  @override
  Future<void> refreshNetwork() async {}
  @override
  Future<void> refreshTargets() async {
    readings++;
    update(() => broadcastTargets = {everyone, ...networks});
  }
  // Without the addresses that dart:io leaves out.
  @override
  Future<void> watchNetwork() async =>
      noteNetwork(hasAddress: networks.any((network) => !network.startsWith('169.254.')));
}

class _Session extends Fake implements Socket {
  bool ended = false;
  @override
  InternetAddress get remoteAddress => InternetAddress('192.168.77.12');
  @override
  void destroy() => ended = true;
}

// A bad moment of the network never turns the app off.
Future<void> staysVisible(WidgetTester tester, FakeNetwork app) async {
  const ours = '192.168.77.255';
  final real = bindDiscovery;
  addTearDown(() => bindDiscovery = real);
  final visible = find.text(app.tr('Widoczny', 'Visible'));
  final looking = find.text(app.tr('Rozglądam się…', 'Looking around…'));
  final nowhere = find.text(app.tr('Brak sieci', 'No network'));

  // A network without a gateway: no way to everyone, only to our own network.
  app.blocked.add(everyone);
  app.networks.add(ours);
  await app.startDiscovery();
  await tester.pump(Duration.zero);
  await tester.pump(const Duration(milliseconds: 100));
  expect(app.ports, hasLength(2));
  expect(app.ports.last.sent, contains(ours), reason: 'at once, not with the next announcement');
  expect(app.discoveryStatus, 'Wyszukiwanie aktywne');
  expect(looking, findsOneWidget);
  expect(visible, findsOneWidget);
  Future<void> laptop(String kind, String from) {
    app.ports.last.arrive(from, {
      'protocol': 'most-discovery-1', 'id': 'someone', 'kind': kind, 'device': 'linux', 'name': 'Laptop salon'});
    return tester.pump();
  }
  await laptop('hello', '192.168.77.12');
  expect(find.byKey(const ValueKey('peer-someone')), findsOneWidget);
  expect(app.ports.last.sent, contains('192.168.77.12'), reason: 'the answer');

  // Without Wi-Fi for a moment, in the middle of a session.
  final session = _Session();
  app.update(() => app.connection = session);
  app.blocked.addAll([ours, '192.168.77.12']);
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(seconds: 3));
  }
  expect(app.socket, isNotNull);
  expect(app.connection, session);
  expect(session.ended, isFalse);
  app.blocked.removeAll([ours, '192.168.77.12']);
  app.ports.last.sent.clear();
  app.wakeDiscovery(); // as the app does when an address changes
  await tester.pump(const Duration(seconds: 3));
  await tester.pump(const Duration(seconds: 1));
  expect(app.ports.last.sent, contains(ours));
  app.update(() {
    app.connection = null;
    app.peers.clear();
  });

  // No network at all, and then one appears.
  app.blocked.add(ours);
  app.networks.clear();
  await app.refreshTargets();
  await tester.pump(const Duration(seconds: 3));
  await tester.pump();
  expect(nowhere, findsNWidgets(2), reason: 'the tile and the switch');
  expect(visible, findsNothing);
  expect(looking, findsNothing);
  await laptop('hello', '169.254.7.12');
  expect(nowhere, findsNothing, reason: 'at once: somebody is in sight');
  expect(visible, findsOneWidget);
  await laptop('bye', '169.254.7.12');
  expect(nowhere, findsNWidgets(2));
  app.blocked.remove(ours);
  app.networks.add(ours);
  app.wakeDiscovery();
  await app.refreshDiscovery();
  await tester.pump(const Duration(seconds: 1));
  expect(nowhere, findsNothing);
  expect(looking, findsOneWidget);
  expect(visible, findsOneWidget);

  // An address that dart:io leaves out does not mean that there is no network.
  app.update(app.broadcastTargets.clear);
  app.broadcastTargets.addAll([everyone, '169.254.255.255']);
  app.noteNetwork(hasAddress: false);
  expect(app.noNetwork, isFalse);
  app.broadcastTargets.remove('169.254.255.255');
  app.noteNetwork(hasAddress: false);
  expect(app.noNetwork, isTrue);

  // Two computers joined by a cable: no change of address is noticed, and to
  // read the new one Windows starts a program. Not every half minute, but
  // before long.
  final costly = costlyTargets;
  addTearDown(() => costlyTargets = costly);
  costlyTargets = true;
  Future<void> halfMinutes(int count) async {
    for (var i = 0; i < count; i++) {
      app.wakeDiscovery(); // the address has rested
      await tester.pump(const Duration(seconds: 3)); // and fails again
      await tester.pump(const Duration(seconds: 1));
    }
  }
  app.networks.clear();
  await app.refreshTargets();
  app.readings = 0;
  await halfMinutes(8);
  expect(app.noNetwork, isTrue);
  expect(app.readings, 2);
  app.networks.add('169.254.255.255');
  await halfMinutes(4);
  expect(app.ports.last.sent, contains('169.254.255.255'));
  expect(app.noNetwork, isFalse);

  // Off means off.
  app.stopDiscovery();
  await tester.pump(const Duration(seconds: 40));
  expect(app.socket, isNull);
  expect(app.noNetwork, isFalse);
  expect(app.ports.every((port) => port.closed), isTrue);
}
