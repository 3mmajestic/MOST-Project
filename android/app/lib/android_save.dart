part of 'main.dart';

// Android only: the finished file goes through the system save dialog. Kept
// out of streaming.dart, which is shared byte for byte with Windows.
extension AndroidSave on IncomingFile {
  // keepWhenCancelled: leave the verified file in place when the user
  // closes the save dialog; the caller then keeps it with keep().
  // ask: show the dialog although a folder is chosen, because it is gone.
  Future<String?> saveWithPicker({
    required String name,
    required String expectedHash,
    required bool Function() active,
    bool ask = false,
    bool keepWhenCancelled = false,
    bool picture = false,
  }) async {
    var leave = false;
    try {
      await _verify(name, expectedHash);
      if (!active()) return null;
      final staged = _part?.file;
      final saved = await androidChannel.invokeMethod<String>('saveFile', {
        'fileName': name,
        if (staged == null) 'bytes': bytes else 'stagedPath': staged.path,
        'size': size,
        'sha256': expectedHash,
        if (ask) 'ask': true,
      });
      leave = saved == null && keepWhenCancelled && staged != null && active();
      // Only the system can open the saved file, so its small picture is made
      // from the checked copy, before that is removed.
      if (picture && saved != null && canPreview(name, size)) {
        final image = await Thumbnails.within(const Duration(seconds: 3), (wanted) => Thumbnails.of(name,
          path: staged?.path, bytes: staged == null ? bytes : null, side: Thumbnails.largeSide, wanted: wanted));
        if (image != null) Thumbnails.remember(saved, image);
      }
      return saved;
    } finally {
      if (!leave) await discard();
    }
  }
}

// Progress of native file checksums, by request id (see nativeFileHash).
final hashProgressListeners = <int, void Function(int)>{};
var _hashRequests = 0;

// The system SHA-256 of a whole file (MainActivity "sha256File").
Future<String> androidFileHash(String path, void Function(int done) progress) async {
  final id = ++_hashRequests;
  hashProgressListeners[id] = progress;
  try {
    final digest = await androidChannel.invokeMethod<String>('sha256File', {'path': path, 'id': id});
    if (digest == null || base64Decode(digest).length != 32) throw const FormatException('Hash failed');
    return digest;
  } finally {
    hashProgressListeners.remove(id);
  }
}
