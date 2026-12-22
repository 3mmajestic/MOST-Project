part of 'main.dart';

// The identity key sealed by Windows (DPAPI, CryptProtectData). Only the same
// Windows account on the same computer can open it; a copy of the preferences
// alone is useless. Extra entropy binds the sealed text to MOST.

final class _Blob extends ffi.Struct {
  @ffi.Uint32()
  external int size;
  external ffi.Pointer<ffi.Uint8> data;
}

typedef _DpapiNative = ffi.Int32 Function(ffi.Pointer<_Blob>, ffi.Pointer<ffi.Void>, ffi.Pointer<_Blob>,
    ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Void>, ffi.Uint32, ffi.Pointer<_Blob>);
typedef _Dpapi = int Function(ffi.Pointer<_Blob>, ffi.Pointer<ffi.Void>, ffi.Pointer<_Blob>,
    ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Void>, int, ffi.Pointer<_Blob>);

class DpapiVault implements SeedVault {
  const DpapiVault();
  static const _uiForbidden = 0x1;
  static final _entropy = utf8.encode('MOST-identity-v1');

  @override
  String get name => 'Windows DPAPI';

  @override
  Future<String?> seal(List<int> seed) async {
    final box = _run(seed, protect: true);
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
    return _run(box, protect: false);
  }

  static List<int>? _run(List<int> bytes, {required bool protect}) {
    if (!Platform.isWindows || bytes.isEmpty || bytes.length > 4096) return null;
    try {
      return using((arena) {
        final crypt = ffi.DynamicLibrary.open('crypt32.dll');
        final localFree = ffi.DynamicLibrary.open('kernel32.dll').lookupFunction<
            ffi.Pointer<ffi.Void> Function(ffi.Pointer<ffi.Void>), ffi.Pointer<ffi.Void> Function(ffi.Pointer<ffi.Void>)>(
            'LocalFree');
        final call = crypt.lookupFunction<_DpapiNative, _Dpapi>(protect ? 'CryptProtectData' : 'CryptUnprotectData');
        ffi.Pointer<_Blob> blob(List<int> value) {
          final data = arena<ffi.Uint8>(value.length);
          data.asTypedList(value.length).setAll(0, value);
          final pointer = arena<_Blob>();
          pointer.ref
            ..size = value.length
            ..data = data;
          return pointer;
        }
        final input = blob(bytes), entropy = blob(_entropy), output = arena<_Blob>();
        if (call(input, ffi.nullptr, entropy, ffi.nullptr, ffi.nullptr, _uiForbidden, output) == 0) return null;
        try {
          return List<int>.of(output.ref.data.asTypedList(output.ref.size));
        } finally {
          // The clear copy in the system's buffer is wiped before it is freed.
          if (!protect) output.ref.data.asTypedList(output.ref.size).fillRange(0, output.ref.size, 0);
          localFree(output.ref.data.cast());
        }
      });
    } catch (_) {
      return null;
    }
  }
}
