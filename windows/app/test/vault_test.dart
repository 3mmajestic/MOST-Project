import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

void main() {
  test('DPAPI seals the key for this Windows account and rejects a changed box', () async {
    const vault = DpapiVault();
    final seed = List<int>.generate(32, (i) => i * 7 % 256);
    final sealed = await vault.seal(seed);
    expect(sealed, isNotNull);
    expect(sealed, isNot(contains(base64Encode(seed))));
    expect(await vault.open(sealed!), seed);
    final box = base64Decode(sealed);
    box[box.length ~/ 2] ^= 1;
    expect(await vault.open(base64Encode(box)), isNull);
    expect(await vault.open('nie base64'), isNull);
  }, skip: !Platform.isWindows);

  test('Startup: a plain key moves into DPAPI and the plain copy goes', () async {
    String? sealed;
    var dropped = false;
    final plain = base64Encode(List<int>.filled(32, 5));
    final store = IdentityStore()..load(plain, sealed: null, vault: const DpapiVault(),
        saveSealed: (value) => sealed = value, dropPlain: () => dropped = true);
    final before = (await DeviceIdentity.fromSeed(List<int>.filled(32, 5))).publicKey;
    expect((await store.identity).publicKey, before);
    expect(store.protection, 'Windows DPAPI');
    expect(dropped, isTrue);
    final again = IdentityStore()..load(null, sealed: sealed, vault: const DpapiVault());
    expect((await again.identity).publicKey, before);
    expect(again.protection, 'Windows DPAPI');
  }, skip: !Platform.isWindows);
}
