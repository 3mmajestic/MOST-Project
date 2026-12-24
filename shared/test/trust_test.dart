import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

// Trusted devices: a long-term identity signed over each session. Same test
// on Windows and Android.
class _Pipe {
  final toInitiator = StreamController<String>();
  final toResponder = StreamController<String>();
  late final fromResponder = StreamIterator(toInitiator.stream);
  late final fromInitiator = StreamIterator(toResponder.stream);
  Future<String?> read(StreamIterator<String> lines) async => await lines.moveNext() ? lines.current : null;
}

Future<(HandshakeKeys, HandshakeKeys, _Pipe)> _session() async {
  final pipe = _Pipe();
  final keys = await Future.wait([
    exchangeKeys(initiator: true, nextLine: () => pipe.read(pipe.fromResponder), sendLine: pipe.toResponder.add, active: () => true),
    exchangeKeys(initiator: false, nextLine: () => pipe.read(pipe.fromInitiator), sendLine: pipe.toInitiator.add, active: () => true),
  ]);
  return (keys[0]!, keys[1]!, pipe);
}

Future<DeviceIdentity> _identity(int fill) => DeviceIdentity.fromSeed(List<int>.filled(32, fill));

void main() {
  test('Both devices learn and verify each other\'s identity', () async {
    final (a, b, pipe) = await _session();
    final alice = await _identity(1), bob = await _identity(2);
    final peers = await Future.wait([
      exchangeIdentity(initiator: true, shared: a.shared, transcript: a.transcript, own: alice,
        nextLine: () => pipe.read(pipe.fromResponder), sendLine: pipe.toResponder.add, active: () => true),
      exchangeIdentity(initiator: false, shared: b.shared, transcript: b.transcript, own: bob,
        nextLine: () => pipe.read(pipe.fromInitiator), sendLine: pipe.toInitiator.add, active: () => true),
    ]);
    expect(peers[0]!.key, base64Encode(bob.publicKey));
    expect(peers[1]!.key, base64Encode(alice.publicKey));
    expect(peers[0]!.fingerprint, await identityFingerprint(bob.publicKey));
    expect(peers[0]!.fingerprint, matches(RegExp(r'^[0-9A-F]{4}( [0-9A-F]{4}){4}$')));
  });

  test('An identity from another session is rejected', () async {
    final (a, _, first) = await _session();
    final alice = await _identity(1);
    // Capture what Alice sends in the first session.
    // Alice sends her identity, then the connection ends.
    await exchangeIdentity(initiator: true, shared: a.shared, transcript: a.transcript, own: alice,
      nextLine: () async => null, sendLine: first.toResponder.add, active: () => true);
    final captured = await first.read(first.fromInitiator);
    expect(captured, startsWith(identityPrefix));
    // Replay it to Bob in a new session.
    final (_, b2, second) = await _session();
    final bob = await _identity(2);
    final bobSide = exchangeIdentity(initiator: false, shared: b2.shared, transcript: b2.transcript, own: bob,
      nextLine: () => second.read(second.fromInitiator), sendLine: second.toInitiator.add, active: () => true);
    second.toResponder.add(captured!);
    await expectLater(bobSide, throwsA(isA<FormatException>().having((e) => e.message, 'message', 'Invalid identity')));
  });

  test('The identity seed is kept and reused', () async {
    String? saved;
    final store = IdentityStore()..load(null, save: (seed) => saved = seed);
    final first = await store.identity;
    expect(saved, isNotNull);
    final again = IdentityStore()..load(saved);
    expect((await again.identity).publicKey, first.publicKey);
    expect(await again.fingerprint, await store.fingerprint);
    final broken = IdentityStore()..load('not base64!');
    expect((await broken.identity).publicKey, hasLength(32));
  });

  test('The trust list remembers, warns about impostors and forgets', () async {
    List<String>? rows;
    final store = TrustStore()..persist = (value) => rows = value;
    final peer = PeerIdentity(base64Encode(List<int>.filled(32, 7)), 'AAAA BBBB CCCC DDDD EEEE');
    store.remember(peer, 'Laptop Kuby');
    expect(store.find(peer.key)?.name, 'Laptop Kuby');
    expect(store.impersonates('laptop kuby', base64Encode(List<int>.filled(32, 8))), isTrue);
    expect(store.impersonates('Laptop Kuby', peer.key), isFalse);
    final loaded = TrustStore()..load([...rows!, 'garbage', '{"key":"short"}']);
    expect(loaded.devices, hasLength(1));
    expect(loaded.devices.single.fingerprint, peer.fingerprint);
    store.remove(peer.key);
    expect(store.find(peer.key), isNull);
    expect(rows, isEmpty);
  });

  test('A key goes by a name when no other trusted device may be meant by it', () async {
    PeerIdentity peer(int i) => PeerIdentity(base64Encode(List<int>.filled(32, i)), 'AAAA BBBB CCCC DDDD $i');
    final first = peer(1), second = peer(2);
    Future<void> later() => Future<void>.delayed(const Duration(milliseconds: 5));
    final store = TrustStore()..remember(first, 'Biuro');
    (bool, bool) called(String name) => (store.goesBy(first.key, name), store.goesBy(second.key, name));
    expect(called('biuro'), (true, false)); // the second one is not trusted
    expect(called('Dom'), (false, false));
    await later();
    // Not seen since the second one was added: that is the same computer,
    // where Flit was installed again and got a new key.
    store.remember(second, 'Biuro');
    expect(called('Biuro'), (false, true));
    await later();
    store.touch(first.key); // no, there are two of them
    expect(called('Biuro'), (false, false));
    store.remember(second, 'Dom');
    expect((called('Biuro'), called('Dom')), ((true, false), (false, true)));
  });

  test('Receiving without asking is off, belongs to one key and goes with the device', () async {
    List<String> rows = const [];
    final identities = IdentityStore()..load(base64Encode(List<int>.filled(32, 4)));
    final store = TrustStore()..persist = (value) => rows = value;
    store.protect(identities.trustKey);
    await store.ready!;
    final laptop = PeerIdentity(base64Encode(List<int>.filled(32, 7)), 'AAAA BBBB CCCC DDDD EEEE');
    final phone = PeerIdentity(base64Encode(List<int>.filled(32, 8)), 'BBBB BBBB CCCC DDDD EEEE');
    store..remember(laptop, 'Laptop')..remember(phone, 'Telefon');
    expect(store.devices.any((d) => d.auto), isFalse);
    // Nothing for a device that is not on the list.
    store.receiveAlone(base64Encode(List<int>.filled(32, 9)), true);
    expect(store.devices, hasLength(2));
    store.receiveAlone(laptop.key, true);
    // Seen again, also under another name: still on, only for that key.
    store..touch(laptop.key)..remember(laptop, 'Laptop 2');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final again = TrustStore()..load(rows);
    again.protect(identities.trustKey);
    await again.ready!;
    expect(again.find(laptop.key)!.auto, isTrue);
    expect(again.find(phone.key)!.auto, isFalse);
    // Switched on outside Flit: the whole list is dropped.
    final forged = TrustStore()..load([
      for (final row in rows) row.contains('Telefon') ? row.replaceFirst('{', '{"auto":true,') : row,
    ]);
    forged.protect(identities.trustKey);
    await forged.ready!;
    expect(forged.tampered, isTrue);
    expect(forged.devices, isEmpty);
    // Forgotten and paired again: off, as for a new device.
    again..remove(laptop.key)..remember(laptop, 'Laptop');
    expect(again.find(laptop.key)!.auto, isFalse);
    // Unused for over 90 days: gone together with the permission.
    again.receiveAlone(laptop.key, true);
    expect(again.prune(DateTime.now().add(const Duration(days: 91))), 2);
    // Only a real "true" counts.
    final odd = TrustedDevice.decode(TrustedDevice(key: laptop.key, name: 'x', fingerprint: 'y',
        added: DateTime.now(), seen: DateTime.now(), auto: true).encode().replaceFirst('"auto":true', '"auto":"true"'));
    expect(odd!.auto, isFalse);
  });

  test('A vault seals the key, the plain copy goes, and a lost box means a new identity', () async {
    final vault = _FakeVault();
    final plain = base64Encode(List<int>.filled(32, 9));
    String? sealed;
    var dropped = false;
    final store = IdentityStore()..load(plain, vault: vault,
        saveSealed: (value) => sealed = value, dropPlain: () => dropped = true);
    final first = await store.identity;
    expect(store.protection, 'Test vault');
    expect(store.fromPlain, isTrue);
    expect(dropped, isTrue);
    expect(sealed, isNot(contains(plain)));
    // Next start: the key comes from the vault only.
    final again = IdentityStore()..load(null, sealed: sealed, vault: vault);
    expect((await again.identity).publicKey, first.publicKey);
    expect(again.fromPlain, isFalse);
    // Another system cannot open the box: a new key, never the old one.
    String? saved;
    final elsewhere = IdentityStore()..load(null, sealed: sealed, vault: _FakeVault(), save: (value) => saved = value);
    expect((await elsewhere.identity).publicKey, isNot(first.publicKey));
    expect(elsewhere.sealedLost, isTrue);
    expect(saved, isNull);
    // A system that cannot seal keeps the plain key, as before.
    final none = IdentityStore()..load(plain, vault: _FakeVault(broken: true), dropPlain: () => fail('dropped'));
    expect((await none.identity).publicKey, first.publicKey);
    expect(none.protection, isNull);
  });

  test('The trust list carries an HMAC; a list changed outside MOST is cleared', () async {
    final identities = IdentityStore()..load(base64Encode(List<int>.filled(32, 4)));
    List<String> rows = const [];
    final peer = PeerIdentity(base64Encode(List<int>.filled(32, 7)), 'AAAA BBBB CCCC DDDD EEEE');
    final store = TrustStore()..persist = (value) => rows = value;
    store.protect(identities.trustKey);
    await store.ready!;
    store.remember(peer, 'Laptop Kuby');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(rows.last, startsWith(TrustStore.macRow));
    // The saved list loads again as it was.
    final again = TrustStore()..load(rows);
    again.protect(identities.trustKey);
    await again.ready!;
    expect(again.tampered, isFalse);
    expect(again.find(peer.key)?.name, 'Laptop Kuby');
    // Someone adds a device of their own to the saved list.
    final evil = TrustedDevice(key: base64Encode(List<int>.filled(32, 66)), name: 'Laptop Kuby 2',
        fingerprint: 'ZZZZ ZZZZ ZZZZ ZZZZ ZZZZ', added: DateTime.now(), seen: DateTime.now());
    final forged = TrustStore()..load([evil.encode(), ...rows]);
    forged.protect(identities.trustKey);
    await forged.ready!;
    expect(forged.tampered, isTrue);
    expect(forged.devices, isEmpty);
    // Without the HMAC row: accepted only while moving from an older version.
    final stripped = rows.where((row) => !row.startsWith(TrustStore.macRow)).toList();
    final legacy = TrustStore()..load(stripped);
    legacy.protect(identities.trustKey, acceptLegacy: () => true);
    await legacy.ready!;
    expect(legacy.find(peer.key), isNotNull);
    final removed = TrustStore()..load([evil.encode(), ...stripped]);
    removed.protect(identities.trustKey, acceptLegacy: () => false);
    await removed.ready!;
    expect(removed.devices, isEmpty);
  });
  test('A new identity: a new key, sealed, and the old trusted devices are gone', () async {
    final vault = _FakeVault();
    String? sealed;
    var droppedPlain = false, droppedSealed = false;
    final store = IdentityStore()..load(base64Encode(List<int>.filled(32, 21)), vault: vault,
        saveSealed: (value) => sealed = value, dropPlain: () => droppedPlain = true,
        dropSealed: () => droppedSealed = true);
    final old = await store.identity;
    final oldPrint = await store.fingerprint;
    List<String> rows = const [];
    final trust = TrustStore()..persist = (value) => rows = value;
    trust.protect(store.trustKey);
    await trust.ready!;
    trust.remember(PeerIdentity(base64Encode(List<int>.filled(32, 8)), 'AAAA BBBB CCCC DDDD EEEE'), 'Telefon');
    final renewed = await store.renew();
    await trust.restart(store.trustKey);
    expect(renewed.publicKey, isNot(old.publicKey));
    expect(await store.fingerprint, isNot(oldPrint));
    expect(store.readyKey, renewed.publicKey);
    expect(store.protection, 'Test vault');
    expect(droppedPlain, isTrue);
    expect(droppedSealed, isFalse);
    expect(trust.devices, isEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(rows, hasLength(1));
    expect(rows.single, startsWith(TrustStore.macRow));
    // The next start loads the new key from the vault.
    final again = IdentityStore()..load(null, sealed: sealed, vault: vault);
    expect((await again.identity).publicKey, renewed.publicKey);
    // Without a vault that works, the old sealed key is removed.
    final plain = IdentityStore()..load(base64Encode(List<int>.filled(32, 22)), sealed: sealed,
        vault: _FakeVault(broken: true), dropSealed: () => droppedSealed = true, save: (_) {});
    await plain.renew();
    expect(droppedSealed, isTrue);
    expect(plain.protection, isNull);
  });

  test('Devices unused for 90 days are forgotten', () {
    final store = TrustStore();
    final now = DateTime.utc(2026, 12, 19);
    TrustedDevice device(int seed, String name, int days) => TrustedDevice(key: base64Encode(List<int>.filled(32, seed)),
        name: name, fingerprint: 'F$seed', added: now.subtract(const Duration(days: 200)),
        seen: now.subtract(Duration(days: days)));
    store.load([device(1, 'Stary laptop', 91).encode(), device(2, 'Telefon', 89).encode()]);
    expect(store.prune(now), 1);
    expect(store.devices.single.name, 'Telefon');
  });

  test('Five failed handshakes from one address block it for 10 minutes', () {
    final guard = AttemptGuard();
    final start = DateTime(2026, 12, 19, 10);
    for (var i = 0; i < 4; i++) {
      expect(guard.failed('192.168.1.50', start.add(Duration(minutes: i))), isFalse);
    }
    expect(guard.blockedFor('192.168.1.50', start), isNull);
    expect(guard.failed('192.168.1.50', start.add(const Duration(minutes: 4))), isTrue);
    expect(guard.blockedFor('192.168.1.50', start.add(const Duration(minutes: 5))), isNotNull);
    expect(guard.blockedFor('192.168.1.51', start.add(const Duration(minutes: 5))), isNull);
    expect(guard.blockedFor('192.168.1.50', start.add(const Duration(minutes: 15))), isNull);
    // Old failures fall out of the window, and a success clears the count.
    for (var i = 0; i < 4; i++) {
      guard.failed('192.168.1.60', start.add(Duration(minutes: i * 4)));
    }
    expect(guard.failed('192.168.1.60', start.add(const Duration(minutes: 16))), isFalse);
    guard.succeeded('192.168.1.60');
    expect(guard.failed('192.168.1.60', start.add(const Duration(minutes: 17))), isFalse);
    // A session that both sides approved lifts a block too.
    for (var i = 0; i < 5; i++) {
      guard.failed('192.168.1.70', start);
    }
    expect(guard.blockedFor('192.168.1.70', start), isNotNull);
    guard.succeeded('192.168.1.70');
    expect(guard.blockedFor('192.168.1.70', start), isNull);
  });

  test('A vault that fails for a moment never replaces the sealed key', () async {
    final vault = _FakeVault();
    String? sealed;
    final store = IdentityStore()..load(null, vault: vault, saveSealed: (value) => sealed = value);
    final first = await store.identity;
    final kept = sealed;
    List<String> rows = const [];
    final trust = TrustStore()..persist = (value) => rows = value;
    trust.protect(store.trustKey);
    await trust.ready!;
    trust.remember(PeerIdentity(base64Encode(List<int>.filled(32, 8)), 'AAAA BBBB CCCC DDDD EEEE'), 'Telefon');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final saved = rows;

    Future<(IdentityStore, TrustStore)> start({required int failures}) async {
      vault.failures = failures;
      final again = IdentityStore()
        ..retryDelay = Duration.zero
        ..load(null, sealed: sealed, vault: vault, saveSealed: (value) => sealed = value,
            save: (_) => fail('a plain key was saved'));
      final list = TrustStore()
        ..persist = ((value) => rows = value)
        ..load(saved);
      list.protect(again.trustKey, keyLost: () => again.sealedLost, keyTemporary: () => again.temporary);
      await list.ready!;
      return (again, list);
    }

    // Two failures, then it opens: nothing happened.
    final (retried, list) = await start(failures: 2);
    expect((await retried.identity).publicKey, first.publicKey);
    expect(list.devices.single.name, 'Telefon');

    // It fails all the time: a key for this run only, and nothing is written.
    final (temporary, frozen) = await start(failures: 100);
    expect(temporary.temporary, isTrue);
    expect((await temporary.identity).publicKey, isNot(first.publicKey));
    expect(frozen.devices, isEmpty);
    expect(frozen.tampered, isFalse);
    frozen.remember(PeerIdentity(base64Encode(List<int>.filled(32, 9)), 'F'), 'Obcy');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(sealed, kept);
    expect(rows, saved);

    // The next start works again, with the old key and list.
    final (back, restored) = await start(failures: 0);
    expect((await back.identity).publicKey, first.publicKey);
    expect(restored.devices.single.name, 'Telefon');
  });

  test('A key that can never be opened again clears the list, without calling it tampered', () async {
    final vault = _FakeVault();
    String? sealed;
    final store = IdentityStore()..load(null, vault: vault, saveSealed: (value) => sealed = value);
    await store.identity;
    final trust = TrustStore()..load([TrustedDevice(key: base64Encode(List<int>.filled(32, 8)), name: 'Telefon',
        fingerprint: 'F', added: DateTime.now(), seen: DateTime.now()).encode(), '${TrustStore.macRow}AAAA']);
    final elsewhere = IdentityStore()
      ..retryDelay = Duration.zero
      ..load(null, sealed: sealed, vault: _FakeVault());
    trust.protect(elsewhere.trustKey, keyLost: () => elsewhere.sealedLost, keyTemporary: () => elsewhere.temporary);
    await trust.ready!;
    expect(elsewhere.sealedLost, isTrue);
    expect(trust.devices, isEmpty);
    expect(trust.tampered, isFalse);
  });
}

class _FakeVault implements SeedVault {
  _FakeVault({this.broken = false}) : _id = ++_count;
  static var _count = 0;
  final bool broken;
  final int _id;
  // The next [failures] tries to open a box throw, as a busy Keystore does.
  int failures = 0;
  // Bound to this "system": another one cannot open the box.
  List<int> get _mask => List<int>.generate(32, (i) => (i * 37 + _id * 101) % 256);
  @override
  String get name => 'Test vault';
  @override
  Future<String?> seal(List<int> seed) async =>
      broken ? null : base64Encode([_id, for (var i = 0; i < seed.length; i++) seed[i] ^ _mask[i]]);
  @override
  Future<List<int>?> open(String sealed) async {
    if (failures > 0) {
      failures--;
      throw StateError('busy');
    }
    final box = base64Decode(sealed);
    if (broken || box.length != 33 || box[0] != _id) return null;
    return [for (var i = 0; i < 32; i++) box[i + 1] ^ _mask[i]];
  }
}
