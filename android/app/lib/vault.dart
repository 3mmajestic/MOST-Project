part of 'main.dart';

// The identity key sealed by Android Keystore (MainActivity.kt): AES-256-GCM
// with a key that the system keeps and never hands to the app. A copy of the
// app's data alone cannot open it. Needs Android 6; older phones keep the key
// in the app's private preferences, as before.
class KeystoreVault implements SeedVault {
  const KeystoreVault();

  @override
  String get name => onIphone ? 'Keychain' : 'Android Keystore';

  @override
  Future<String?> seal(List<int> seed) async {
    final box = await androidChannel.invokeMethod<Uint8List>('vaultSeal', {'data': Uint8List.fromList(seed)});
    return box == null ? null : base64Encode(box);
  }

  @override
  Future<List<int>?> open(String sealed) async {
    final List<int> box;
    try {
      box = base64Decode(sealed);
    } on FormatException {
      return null;
    }
    if (box.length < 29 || box.length > 4096) return null;
    return await androidChannel.invokeMethod<Uint8List>('vaultOpen', {'data': Uint8List.fromList(box)});
  }
}
