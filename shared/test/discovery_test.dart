import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

import 'fake_port.dart';

const _ours = '192.168.1.255';

// A port with fake sockets and a clock that only the test moves.
class _Bench {
  final blocked = <String>{};
  final sockets = <FakePort>[];
  final failed = <String?>[], errors = <Object>[];
  int reopened = 0, refused = 0, asked = 0;
  DateTime time = DateTime(2026, 12, 24, 12);
  late final DiscoveryPort port;

  Future<void> open() async {
    port = await DiscoveryPort.open(() async {
      asked++;
      if (refused > 0) {
        refused--;
        throw const SocketException('Failed to create datagram socket', osError: OSError('Address already in use', 98));
      }
      sockets.add(FakePort(blocked));
      return sockets.last;
    }, onFailed: (address, _) => failed.add(address), onReopened: () => reopened++, now: () => time);
    port.listen((_) {}, onError: errors.add);
  }

  // One round of announcements, as the app sends them.
  void announce([List<String> targets = const [everyone, _ours]]) {
    for (final target in targets) {
      port.send([1], InternetAddress(target), 45873);
    }
  }

  Future<void> finish(WidgetTester tester) async {
    port.close();
    await tester.pump(Duration.zero);
  }

  // Time passes, for the timers too.
  Future<void> pass(WidgetTester tester, Duration duration) async {
    time = time.add(duration);
    await tester.pump(duration);
  }
}

void main() {
  testWidgets('A packet that cannot leave: only its address rests, the port opens again', (tester) async {
    final bench = _Bench()..blocked.add(everyone);
    await bench.open();
    bench.announce();
    expect(bench.sockets.single.sent, [_ours], reason: 'the other address is served in the same round');
    await bench.pass(tester, Duration.zero);
    expect(bench.failed, [everyone]);
    expect(bench.sockets, hasLength(2));
    expect(bench.reopened, 1);
    expect(bench.sockets.first.closed, isTrue);
    expect(bench.port.takes(everyone), isFalse);
    expect(bench.port.takes(_ours), isTrue);
    for (var i = 0; i < 9; i++) {
      await bench.pass(tester, const Duration(seconds: 3));
      bench.announce();
    }
    expect(bench.sockets, hasLength(2), reason: 'nothing fails while the address rests');
    expect(bench.sockets.last.sent, List.filled(9, _ours));
    expect(bench.errors, isEmpty);
    await bench.finish(tester);
  });

  testWidgets('An address rests for half a minute, until the network changes, or until the clock goes back', (tester) async {
    final bench = _Bench()..blocked.addAll([everyone, _ours]);
    await bench.open();
    bench.announce();
    await bench.pass(tester, Duration.zero);
    expect(bench.failed, [everyone, _ours], reason: 'each failure belongs to its own address');
    expect(bench.sockets, hasLength(2), reason: 'two failures in one round open the port once');
    bench.blocked.clear();
    await bench.pass(tester, const Duration(seconds: 29));
    bench.announce();
    expect(bench.sockets.last.sent, isEmpty);
    await bench.pass(tester, const Duration(seconds: 1));
    bench.announce();
    expect(bench.sockets.last.sent, [everyone, _ours]);

    bench.blocked.add(_ours);
    bench.announce();
    await bench.pass(tester, Duration.zero);
    expect(bench.port.takes(_ours), isFalse);
    bench.port.wake();
    expect(bench.port.takes(_ours), isTrue);

    await bench.pass(tester, const Duration(seconds: 5));
    bench.announce();
    await bench.pass(tester, Duration.zero);
    expect(bench.port.takes(_ours), isFalse);
    bench.time = bench.time.subtract(const Duration(days: 1));
    expect(bench.port.takes(_ours), isTrue);
    await bench.finish(tester);
  });

  testWidgets('A busy system is not a failure', (tester) async {
    final bench = _Bench();
    await bench.open();
    bench.sockets.single.busy = true;
    bench.announce();
    await bench.pass(tester, Duration.zero);
    expect(bench.failed, isEmpty);
    bench.sockets.single.busy = false;
    bench.announce();
    expect(bench.sockets.single.sent, [everyone, _ours]);
    await bench.finish(tester);
  });

  testWidgets('Trouble without a packet: the port opens again and every address stays in use', (tester) async {
    final bench = _Bench();
    await bench.open();
    bench.sockets.single.fail();
    expect(bench.port.takes(_ours), isFalse, reason: 'closed for a moment');
    await bench.pass(tester, Duration.zero);
    expect(bench.failed, [null]);
    bench.announce();
    expect(bench.sockets.last.sent, [everyone, _ours]);
    await bench.finish(tester);
  });

  testWidgets('Whatever keeps failing, the port opens at most once a second', (tester) async {
    final bench = _Bench();
    await bench.open();
    for (var i = 1; i <= 40; i++) {
      // Answers to forged addresses that have no way back.
      bench.blocked.add('10.9.8.$i');
      bench.port.send([1], InternetAddress('10.9.8.$i'), 45873);
      await bench.pass(tester, const Duration(milliseconds: 250));
    }
    expect(bench.sockets.length, inInclusiveRange(5, 12));
    await bench.pass(tester, const Duration(seconds: 1));
    bench.announce();
    expect(bench.sockets.last.sent, [everyone, _ours]);
    expect(bench.errors, isEmpty);
    await bench.finish(tester);
  });

  testWidgets('A port taken meanwhile: five attempts, then the app learns why', (tester) async {
    final bench = _Bench();
    await bench.open();
    bench.refused = 4;
    bench.sockets.single.fail();
    for (var i = 0; i < 5; i++) {
      await bench.pass(tester, const Duration(seconds: 1));
    }
    expect(bench.sockets, hasLength(2), reason: 'free again before the last attempt');
    expect(bench.errors, isEmpty);

    bench.refused = 99;
    bench.asked = 0;
    await bench.pass(tester, const Duration(seconds: 5));
    bench.sockets.last.fail();
    for (var i = 0; i < 20; i++) {
      await bench.pass(tester, const Duration(seconds: 1));
    }
    expect(bench.asked, 5);
    expect(bench.errors.single, isA<SocketException>());
    expect(portInUse(bench.errors.single), isTrue);
    await bench.finish(tester);
  });

  testWidgets('Closing is final, also while the port is being opened again', (tester) async {
    for (final between in [Duration.zero, const Duration(milliseconds: 500)]) {
      final bench = _Bench();
      await bench.open();
      bench.sockets.single.fail();
      await bench.pass(tester, Duration.zero);
      expect(bench.sockets, hasLength(2));
      bench.sockets.last.fail();
      await bench.pass(tester, between);
      bench.port.close();
      await bench.pass(tester, const Duration(seconds: 10));
      expect(bench.sockets, hasLength(2));
      expect(bench.sockets.every((socket) => socket.closed), isTrue);
      expect(bench.port.takes(_ours), isFalse);
      expect(bench.port.send([1], InternetAddress(_ours), 45873), 0);
      expect(bench.errors, isEmpty);
    }
  });

  testWidgets('A socket that opens after the end is closed at once', (tester) async {
    final late = Completer<RawDatagramSocket>();
    final first = FakePort({}), second = FakePort({});
    var opened = false;
    final port = await DiscoveryPort.open(() {
      if (opened) return late.future;
      opened = true;
      return Future.value(first);
    }, onFailed: (_, _) {}, onReopened: () => fail('nobody waits for it'));
    port.listen((_) {});
    first.fail();
    await tester.pump(const Duration(seconds: 1));
    port.close();
    late.complete(second);
    await tester.pump(const Duration(seconds: 1));
    expect(second.closed, isTrue);
  });

  // The behaviour of dart:io that all of this relies on. The packet fails
  // inside this computer: the socket has no permission for broadcasts.
  test('A real socket: a failed packet, a new socket, and packets still arrive', () async {
    final sockets = <RawDatagramSocket>[];
    final failed = <String?>[];
    final reopened = Completer<void>(), received = Completer<List<int>>();
    final port = await DiscoveryPort.open(() async {
      sockets.add(await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0));
      return sockets.last;
    }, onFailed: (address, _) => failed.add(address), onReopened: reopened.complete);
    port.listen((_) {
      final packet = port.receive();
      if (packet != null && !received.isCompleted) received.complete(packet.data);
    });
    expect(port.send([1], InternetAddress(everyone), 45873), 0);
    expect(port.send([1], InternetAddress(everyone), 45873), 0);
    await reopened.future.timeout(const Duration(seconds: 10));
    expect(failed.toSet(), {everyone});
    expect(sockets, hasLength(2));
    expect(port.takes(everyone), isFalse);
    expect(port.takes('127.0.0.1'), isTrue);
    final other = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    other.send([4, 5], InternetAddress.loopbackIPv4, port.port);
    expect(await received.future.timeout(const Duration(seconds: 10)), [4, 5]);
    other.close();
    port.close();
  });
}
