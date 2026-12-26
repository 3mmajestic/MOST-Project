import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

Map<String, Object?> release(String tag, {bool draft = false, String? apk, String? sum,
    int size = 30000000, String repo = 'https://github.com/3mmajestic/MOST-Project/releases/download/'}) {
  final match = RegExp(r'^android-(.+)-b(\d+)$').firstMatch(tag);
  final name = apk ?? (match == null ? 'x.apk' : 'MOST-Android-${match.group(1)}-b${match.group(2)}.apk');
  return {
    'tag_name': tag,
    'draft': draft,
    'assets': [
      {'name': name, 'size': size, 'browser_download_url': '$repo$tag/$name'},
      {'name': sum ?? '$name.sha256', 'size': 90, 'browser_download_url': '$repo$tag/${sum ?? '$name.sha256'}'},
    ],
  };
}

void main() {
  test('Picks the newest build above the installed one', () {
    final picked = pickUpdate([
      release('android-0.3.9-dev-b21'),
      release('android-0.3.11-dev-b23'),
      release('android-0.3.10-dev-b22'),
    ], 21)!;
    expect(picked.build, 23);
    expect(picked.version, '0.3.11-dev');
    expect(picked.apk.toString(),
      'https://github.com/3mmajestic/MOST-Project/releases/download/android-0.3.11-dev-b23/MOST-Android-0.3.11-dev-b23.apk');
    expect(picked.checksum.path, endsWith('.apk.sha256'));
  });

  test('No update when the installed build is newest or equal', () {
    expect(pickUpdate([release('android-0.3.9-dev-b21')], 21), isNull);
    expect(pickUpdate([release('android-0.3.9-dev-b21')], 30), isNull);
    expect(pickUpdate(null, 1), isNull);
    expect(pickUpdate({'message': 'rate limited'}, 1), isNull);
  });

  test('A beta and a version without a suffix follow the development builds', () {
    final beta = [release('android-0.4.0-beta-b53'), release('android-0.3.40-dev-b52')];
    expect(pickUpdate(beta, 52)!.version, '0.4.0-beta');
    expect(pickUpdate(beta, 53), isNull);
    expect(pickUpdate([release('android-1.0.0-b60'), ...beta], 53)!.version, '1.0.0');
  });

  test('Unexpected releases and assets are skipped', () {
    for (final bad in [
      release('android-0.3.9-dev-b25', draft: true),
      release('windows-0.1.8-dev-b25'),
      release('android-0.3.9-dev-b25', apk: 'other.apk'),
      release('android-0.3.9-dev-b25', sum: 'missing.txt'),
      release('android-0.3.9-dev-b25', size: 0),
      release('android-0.3.9-dev-b25', size: maxUpdateBytes + 1),
      release('android-0.3.9-dev-b25', repo: 'https://github.com/someone/fork/releases/download/'),
      release('android-0.3.9-dev-b25', repo: 'http://github.com/3mmajestic/MOST-Project/releases/download/'),
      release('android-../../x-b25'),
    ]) {
      expect(pickUpdate([bad], 1), isNull, reason: '$bad');
    }
    expect(pickUpdate(['text', 42, {'tag_name': 7}], 1), isNull);
  });

  test('sha256sum output is converted to Base64', () {
    const hex = 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad';
    const base64 = 'ungWv48Bz+pBQUDeXa4iI7ADYaOWF3qctBD/YfIAFa0=';
    expect(parseChecksum(hex), base64);
    expect(parseChecksum('${hex.toUpperCase()}  MOST-Android-0.3.9-dev-b21.apk\n'), base64);
    expect(parseChecksum('not a checksum'), isNull);
    expect(parseChecksum(hex.substring(2)), isNull);
  });
}
