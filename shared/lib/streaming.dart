part of 'main.dart';

// The v1 offer contains the SHA-256 before any data is sent. Read a path
// twice instead of holding a copy. Only a non-rewindable picker stream
// needs a private spool to supply the second pass.
class TransferSource {
  TransferSource(this.file);
  final PlatformFile file;
  _PartialFile? _spool;
  bool _cancelled = false;

  Stream<List<int>> _read([int start = 0]) async* {
    final path = _spool?.file?.path ?? file.path;
    if (path != null) {
      yield* File(path).openRead(start);
    } else if (file.bytes != null) {
      final bytes = file.bytes!;
      for (var i = start; i < bytes.length; i += chunkBytes) {
        yield Uint8List.sublistView(bytes, i, min(bytes.length, i + chunkBytes));
      }
    } else {
      var skip = start;
      await for (final data in file.readStream!) {
        if (skip >= data.length) {
          skip -= data.length;
        } else {
          yield skip == 0 ? data : data.sublist(skip);
          skip = 0;
        }
      }
    }
  }

  Future<String> prepare(void Function(int) progress) async {
    if (!validTransferSize(file.size)) throw const FormatException('Invalid size');
    // A file on disk: often already hashed in the background since it was
    // chosen, and natively where the platform offers it.
    final path = file.path;
    if (path != null && _spool == null) {
      final known = await FileHashes.hash(path, file.size, progress);
      if (_cancelled) throw const FormatException('Cancelled');
      if (known != null) return known;
    }
    final hash = FileDigest(size: file.size, fast: true);
    var count = 0;
    final needsSpool = file.path == null && file.bytes == null;
    if (needsSpool) _spool = _PartialFile(Directory.systemTemp);
    var complete = false;
    try {
      final input = needsSpool ? file.readStream! : _read();
      await for (final data in input) {
        if (_cancelled) throw const FormatException('Cancelled');
        if (data.length > file.size - count) throw const FormatException('Size changed');
        if (needsSpool && data.isNotEmpty) await _spool!.write(data);
        await hash.add(data);
        count += data.length;
        progress(count);
      }
      if (count != file.size) throw const FormatException('Size changed');
      if (needsSpool) await _spool!.finish();
      final digest = await hash.base64();
      complete = true;
      return digest;
    } finally {
      if (!complete) {
        hash.abandon();
        await dispose();
      }
    }
  }

  // start: bytes the recipient already holds from an interrupted transfer.
  Stream<List<int>> chunks({bool binary = false, int start = 0}) async* {
    if (start < 0 || start > file.size) throw const FormatException('Invalid resume');
    final block = binary ? binaryChunkBytes : chunkBytes;
    var count = start;
    await for (final data in _read(start)) {
      if (_cancelled) return;
      if (data.length > file.size - count) throw const FormatException('Size changed');
      for (var i = 0; i < data.length; i += block) {
        if (_cancelled) return;
        final end = min(i + block, data.length);
        count += end - i;
        yield data is Uint8List ? Uint8List.sublistView(data, i, end) : data.sublist(i, end);
      }
    }
    if (!_cancelled && count != file.size) throw const FormatException('Size changed');
  }

  Future<void> dispose() async {
    _cancelled = true;
    await _spool?.discard();
  }
}

// Writes are awaited by the TCP reader, so slow storage applies backpressure.
// Cancellation waits for an in-flight write before closing the handle.
class _PartialFile {
  _PartialFile(this.root);
  final Directory root;
  Directory? _directory;
  File? file;
  RandomAccessFile? _writer;
  Future<void>? _pending;
  Future<void>? _cleanup;
  bool _committed = false, _kept = false;

  // Continues an interrupted transfer: appends to MOST's own staging file.
  _PartialFile.existing(File staged) : root = staged.parent.parent {
    _directory = staged.parent;
    file = staged;
  }

  Future<void> _open() async {
    if (_writer != null) return;
    final existing = file;
    if (existing != null) {
      _writer = await existing.open(mode: FileMode.writeOnlyAppend);
      return;
    }
    final folder = await root.createTemp('MOST-');
    _directory = folder;
    final target = File('${folder.path}${Platform.pathSeparator}.most-part');
    await target.create(exclusive: true);
    file = target;
    _writer = await target.open(mode: FileMode.writeOnly);
  }

  // Creates the staging file now, before any data arrives.
  Future<void> prepare() {
    if (_cleanup != null) throw const FormatException('Cancelled');
    return _pending = _open();
  }

  // Only large binary downloads batch writes. Reuse one buffer and keep
  // the existing single outstanding disk operation, even during cleanup.
  Uint8List? _buffer;
  int _used = 0;

  Future<void> write(List<int> data, {bool batch = false}) {
    if (_cleanup != null) throw const FormatException('Cancelled');
    return _pending = _write(data, batch);
  }

  Future<void> _write(List<int> data, bool batch) async {
    if (_writer == null) await _open();
    if (!batch) {
      if (_used != 0) await _drain();
      await _writer!.writeFrom(data);
      return;
    }
    final buffer = _buffer ??= Uint8List(4 * binaryChunkBytes);
    if (_used + data.length > buffer.length) await _drain();
    buffer.setRange(_used, _used + data.length, data);
    _used += data.length;
    if (_used == buffer.length) await _drain();
  }

  Future<void> _drain() async {
    if (_used == 0) return;
    final count = _used;
    _used = 0; // A failed write may be partial. Never append it twice.
    await _writer!.writeFrom(_buffer!, 0, count);
  }

  Future<void> finish() {
    if (_cleanup != null) throw const FormatException('Cancelled');
    return _pending = _finish();
  }

  Future<void> _finish() async {
    await _open();
    await _drain();
    await _writer!.flush();
    await _writer!.close();
    _writer = null;
  }

  // [into]: straight into this folder instead of a folder of its own.
  Future<File> publish(String name, bool Function() active, {Directory? into}) {
    final result = _publish(name, active, into);
    _pending = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<File> _publish(String name, bool Function() active, Directory? into) async {
    final folder = _directory!;
    if (!active() || _cleanup != null) throw const FormatException('Cancelled');
    if (name == '.most-part') {
      _committed = true;
      return file!;
    }
    var result = into == null ? null : await _reserve(name, into);
    final beside = result != null;
    // A folder of its own is the staging folder, or a new one when staging
    // happens where the user would not look for the file.
    Directory? own;
    if (result == null) {
      if (into != null && !sameFolder(into.path, root.path)) own = await into.createTemp('MOST-');
      // Reserve the final name exclusively in this fresh directory.
      result = File('${(own ?? folder).path}${Platform.pathSeparator}$name');
      try {
        await result.create(exclusive: true);
      } on FileSystemException {
        await _removeEmpty(own);
        rethrow;
      }
    }
    try {
      if (!active() || _cleanup != null) throw const FormatException('Cancelled');
      // Another program wrote to the reserved file: it is not ours any more.
      while (!await _untouched(result!)) {
        result = beside ? await _reserve(name, into!) : null;
        if (result == null) throw const FileSystemException('Name taken');
      }
      await file!.rename(result.path);
      _committed = true;
    } finally {
      if (!_committed && result != null) {
        if (await _untouched(result)) await result.delete();
        await _removeEmpty(own);
      }
    }
    // The staging folder is empty now.
    if (beside || own != null) await _removeEmpty(folder);
    return result;
  }

  // A reserved file is empty until the received one takes its place.
  Future<bool> _untouched(File reserved) async {
    try { return await reserved.length() == 0; } on FileSystemException { return false; }
  }

  // Never deletes recursively.
  Future<void> _removeEmpty(Directory? folder) async {
    try { await folder?.delete(); } on FileSystemException { /* Not empty. */ }
  }

  // The final name in the chosen folder itself, "name (2).ext" when it is
  // taken: an existing file is never replaced. Null when nothing could be
  // reserved; the file then stays in a folder of its own.
  Future<File?> _reserve(String name, Directory into) async {
    final slash = Platform.pathSeparator;
    final base = into.path.endsWith(slash) ? into.path : '${into.path}$slash';
    final dot = name.lastIndexOf('.');
    final stem = dot > 0 ? name.substring(0, dot) : name;
    final ending = dot > 0 ? name.substring(dot) : '';
    for (var i = 1; i < 1000; i++) {
      final target = File('$base${i == 1 ? name : '$stem ($i)$ending'}');
      try {
        if (await FileSystemEntity.type(target.path, followLinks: false) != FileSystemEntityType.notFound) continue;
        await target.create(exclusive: true);
        return target;
      } on PathExistsException {
        continue; // Taken a moment ago.
      } on FileSystemException {
        return null;
      }
    }
    return null;
  }

  Future<void> discard() => _cleanup ??= _discard();

  // Closes the file but leaves it on disk, so a later session can resume.
  Future<bool> keep() async {
    if (_cleanup == null) _kept = true;
    await discard();
    return _kept && !_committed && file != null;
  }

  Future<void> _discard() async {
    try { await _pending; } catch (_) { /* Already reported by the caller. */ }
    if (_committed) return;
    // A disconnect keeps the exact prefix. A cancellation discards it.
    if (_kept) {
      try { await _drain(); } on FileSystemException { /* Resume from the actual file length. */ }
    }
    _buffer = null;
    try { await _writer?.close(); } on FileSystemException { /* Best effort. */ }
    _writer = null;
    if (_kept) return;
    try { await file?.delete(); } on FileSystemException { /* Already removed. */ }
    // Never delete recursively in a directory selected by the user.
    try { await _directory?.delete(); } on FileSystemException { /* Not empty. */ }
  }
}

// SHA-256 of a file, computed on a background isolate for files of at least
// [backgroundBytes], so hashing runs on another CPU core in parallel with
// reading, decryption and the socket. Small files are hashed inline, which
// avoids the cost of starting an isolate. The digest is the same SHA-256 as
// in older versions, so offers stay compatible.
// [fast]: transfers let the isolate use BoringSSL (webcrypto) and the CPU's
// crypto instructions. The Dart SHA-256 was the slowest stage of receiving.
// add() waits while more than [window] bytes are queued, so a fast disk
// or network cannot grow memory use. Each chunk is copied to the worker,
// so callers may reuse their buffers.
class FileDigest {
  // [probe] runs on the isolate and must be a top-level or static function.
  FileDigest({int size = 0, bool fast = false, Future<bool> Function() probe = nativeDigestWorks}) {
    if (size >= backgroundBytes) {
      _worker = _DigestWorker.start(fast ? probe : null)..ignore();
    } else {
      _sink = Sha256().newHashSink();
    }
  }

  static const backgroundBytes = 1024 * 1024;
  static const window = 4 * 1024 * 1024;
  HashSink? _sink;
  Future<_DigestWorker>? _worker;
  bool _closed = false;

  // Whether BoringSSL computes this digest, not Dart.
  Future<bool> get isNative async => (await _worker)?.isNative ?? false;

  // After base64() or abandon() the data is ignored: a write that was in
  // flight during cancellation must finish quietly, as before.
  Future<void> add(List<int> data) async {
    if (_closed || data.isEmpty) return;
    final sink = _sink;
    if (sink != null) {
      sink.add(data);
      return;
    }
    final worker = await _worker!;
    if (_closed) return;
    worker.send(data);
    while (worker.queued > window && !_closed && !worker.failed) {
      await worker.room();
    }
  }

  Future<String> base64() async {
    _closed = true;
    final sink = _sink;
    if (sink != null) {
      sink.close();
      return base64Encode((await sink.hash()).bytes);
    }
    return base64Encode(await (await _worker!).finish());
  }

  // Ends an unfinished digest. Its isolate cleans up and stops.
  void abandon() {
    if (_closed) return;
    _closed = true;
    _worker?.then((worker) => worker.abandon(), onError: (Object _) {});
  }
}

// webcrypto hashes a stream in 4 KiB pieces, data.skip(i).take(n). On a plain
// Uint8List those are lazy iterables, copied byte by byte: as slow as Dart
// SHA-256 (the attempt of 0.1.6). These views are copied as whole blocks.
class HashBlock extends ListBase<int> {
  HashBlock(this._data);
  final Uint8List _data;
  @override
  int get length => _data.length;
  @override
  set length(int value) => throw UnsupportedError('Fixed length');
  @override
  int operator [](int index) => _data[index];
  @override
  void operator []=(int index, int value) => throw UnsupportedError('Read only');
  @override
  Iterable<int> skip(int count) => HashBlock(Uint8List.sublistView(_data, min(count, _data.length)));
  @override
  Iterable<int> take(int count) => Uint8List.sublistView(_data, 0, min(count, _data.length));
}

// False when the native library cannot be used here; Dart takes over.
Future<bool> nativeDigestWorks() async {
  try {
    return base64Encode(await native.Hash.sha256.digestBytes(utf8.encode('abc'))) ==
        'ungWv48Bz+pBQUDeXa4iI7ADYaOWF3qctBD/YfIAFa0=';
  } catch (_) {
    return false;
  }
}

Future<void> _digestMain((SendPort, Future<bool> Function()?) args) async {
  final (output, probe) = args;
  if (probe != null && await probe()) {
    final input = ReceivePort();
    output.send((input.sendPort, true));
    // A block counts as done when the hash asks for the next one.
    Stream<List<int>> blocks() async* {
      await for (final message in input) {
        if (message is! Uint8List) return;
        yield HashBlock(message);
        output.send(message.length);
      }
    }
    Isolate.exit(output, await native.Hash.sha256.digestStream(blocks()));
  }
  final input = ReceivePort();
  final sink = Sha256().newHashSink();
  output.send((input.sendPort, false));
  input.listen((message) async {
    if (message is Uint8List) {
      sink.add(message);
      output.send(message.length);
    } else {
      sink.close();
      final digest = Uint8List.fromList((await sink.hash()).bytes);
      input.close();
      Isolate.exit(output, digest);
    }
  });
}

class _DigestWorker {
  _DigestWorker._(this._input, this.isNative);

  static Future<_DigestWorker> start(Future<bool> Function()? probe) async {
    final events = ReceivePort();
    final ready = Completer<(SendPort, bool)>();
    _DigestWorker? worker;
    await Isolate.spawn(_digestMain, (events.sendPort, probe),
        onError: events.sendPort, onExit: events.sendPort, debugName: 'most-sha256');
    events.listen((message) {
      if (message is (SendPort, bool)) {
        ready.complete(message);
      } else if (message is int) {
        final active = worker!;
        active.queued -= message;
        if (active.queued <= FileDigest.window) active._release();
      } else if (message is Uint8List) {
        final result = worker!._result;
        if (!result.isCompleted) result.complete(message);
        events.close();
      } else {
        final error = StateError('SHA-256 worker stopped');
        if (!ready.isCompleted) ready.completeError(error);
        worker?._fail(error);
        events.close();
      }
    });
    final (input, isNative) = await ready.future;
    return worker = _DigestWorker._(input, isNative);
  }

  final SendPort _input;
  final bool isNative;
  final _result = Completer<Uint8List>();
  Completer<void>? _room;
  int queued = 0;
  bool failed = false;

  void send(List<int> data) {
    queued += data.length;
    _input.send(data is Uint8List ? data : Uint8List.fromList(data));
  }

  Future<void> room() => (_room ??= Completer<void>()).future;

  void _release() {
    final room = _room;
    _room = null;
    room?.complete();
  }

  void _fail(Object error) {
    failed = true;
    _release();
    if (!_result.isCompleted) {
      _result.completeError(error);
      _result.future.ignore();
    }
  }

  Future<Uint8List> finish() {
    _input.send(null);
    return _result.future;
  }

  // Releases a waiting add() at once. The isolate is not killed: it finishes
  // the queued blocks (at most about [FileDigest.window]) and ends by itself,
  // so webcrypto frees its native memory. The late digest is ignored.
  void abandon() {
    _fail(StateError('SHA-256 worker abandoned'));
    _input.send(null);
  }
}

class IncomingFile {
  IncomingFile(this.size, {Directory? staging, this.binary = false, File? resume}) : _staging = staging {
    if (!validTransferSize(size)) throw const FormatException('Invalid size');
    // Keep the existing fast path for tiny messages. Never allocate a buffer
    // proportional to an untrusted, unbounded offer.
    bytes = Uint8List(size <= memoryThreshold ? size : 0);
    if (size > memoryThreshold) {
      _part = resume != null
          ? _PartialFile.existing(resume)
          : _PartialFile(staging ?? Directory.systemTemp);
    }
  }

  static const memoryThreshold = 4 * chunkBytes;
  final int size;
  final bool binary;
  late final Uint8List bytes;
  final Directory? _staging;
  int length = 0;
  _PartialFile? _part;
  late final _hash = FileDigest(size: size, fast: true);

  void _validate(Object? offset, List<int> data) {
    if (offset is! int || offset != length || data.isEmpty ||
        data.length > (binary ? binaryChunkBytes : chunkBytes) || data.length > size - length) {
      throw const FormatException('Invalid chunk');
    }
  }

  void append(Object? offset, List<int> data) {
    _validate(offset, data);
    if (_part != null) throw StateError('Use appendChunk for disk writes');
    bytes.setRange(length, length + data.length, data);
    // At most memoryThreshold bytes reach this path, below the digest window.
    unawaited(_hash.add(data));
    length += data.length;
  }

  Future<void> appendChunk(Object? offset, List<int> data) async {
    final part = _part;
    if (part == null) {
      append(offset, data);
    } else {
      _validate(offset, data);
      // Write the tail before leaving the resumable receiving phase.
      final more = length + data.length < size;
      await part.write(data, batch: binary && size >= FileDigest.backgroundBytes && more);
      await _hash.add(data);
      length += data.length;
    }
  }

  Future<void> _verify(String name, String expectedHash) async {
    if (!validTransferName(name) || length != size) {
      throw const FormatException('Invalid or incomplete file');
    }
    if (await _hash.base64() != expectedHash) {
      throw const FormatException('Hash mismatch');
    }
    final part = _part;
    if (part != null) {
      await part.finish();
      if (await part.file!.length() != size) throw const FormatException('Invalid or incomplete file');
    }
  }

  // Reads the bytes kept from an interrupted transfer back into SHA-256, so
  // the final check still covers the whole file. Returns the resume offset.
  Future<int> restore({void Function(int done, int total)? progress}) async {
    final part = _part;
    final staged = part?.file;
    if (part == null || staged == null || length != 0) throw const FormatException('Invalid resume');
    final total = await staged.length();
    if (total > size) throw const FormatException('Invalid resume');
    var done = 0;
    await for (final data in staged.openRead(0, total)) {
      await _hash.add(data);
      done += data.length;
      progress?.call(done, total);
    }
    if (done != total) throw const FormatException('Invalid resume');
    length = total;
    return total;
  }

  // Path of the kept partial file, or null when it was deleted instead.
  Future<String?> keep() async {
    final part = _part;
    _hash.abandon();
    // A complete file is kept too (Android: the save dialog was closed);
    // sending it again then only checks SHA-256 and saves.
    if (part == null || length < resumeMinimumBytes || length > size) {
      await part?.discard();
      return null;
    }
    return await part.keep() ? part.file!.path : null;
  }

  Directory? get stagingRoot => _part?.root;

  // Path of the staging file, created now so it can be remembered before
  // the first byte. Null for small files kept in memory.
  Future<String?> stagedPath() async {
    final part = _part;
    if (part == null) return null;
    await part.prepare();
    return part.file?.path;
  }

  Future<void> discard() async {
    _hash.abandon();
    await _part?.discard();
  }

  Future<void> save({
    required Directory destination,
    required String name,
    required String expectedHash,
    required bool Function() active,
    required Future<void> Function(File file) onSaved,
    bool flat = false,
  }) async {
    try {
      await _verify(name, expectedHash);
      if (!active()) return;
      final part = _part ??= _PartialFile(_staging ?? destination);
      if (size <= memoryThreshold) {
        await part.write(bytes);
        if (!active()) return;
        await part.finish();
      }
      if (!active()) return;
      final saved = await part.publish(name, active, into: flat ? destination : null);
      // The completed file is durable even if the acknowledgement fails.
      await onSaved(saved);
    } finally {
      await discard();
    }
  }
}

// Whole-file SHA-256 of a file on disk, before it is offered.
//
// Computed natively where the platform offers it (Android: the system
// SHA-256 with the CPU's crypto instructions; Windows: CNG), otherwise with
// FileDigest on a background isolate. Started as soon as files are
// chosen, so the offer usually does not wait. Results are remembered per
// path, size and modification time; a changed file is hashed again, and the
// receiver still checks every byte against this digest.
typedef NativeFileHash = Future<String> Function(String path, void Function(int done) progress);
NativeFileHash? nativeFileHash;

class _HashJob {
  _HashJob(this.key);
  final String key;
  late final Future<String> result;
  int done = 0;
  final listeners = <void Function(int)>{};
  void report(int value) {
    done = value;
    for (final listener in listeners.toList()) {
      listener(value);
    }
  }
}

class FileHashes {
  // Smaller files hash in a moment while they are offered.
  static const minimum = 8 * 1024 * 1024;
  static final _jobs = <String, _HashJob>{};

  static Future<_HashJob?> _job(String path, int size) async {
    final FileStat stat;
    try {
      stat = await File(path).stat();
    } on FileSystemException {
      return null;
    }
    if (stat.type != FileSystemEntityType.file || stat.size != size) return null;
    final key = '$path|$size|${stat.modified.microsecondsSinceEpoch}';
    final running = _jobs[key];
    if (running != null) return running;
    final job = _HashJob(key);
    job.result = _compute(path, size, job.report);
    _jobs[key] = job;
    // A failed job is forgotten, so the next attempt starts over.
    job.result.then((_) {}, onError: (Object _) => _jobs.remove(key));
    while (_jobs.length > 64) {
      _jobs.remove(_jobs.keys.first);
    }
    return job;
  }

  static Future<String> _compute(String path, int size, void Function(int) progress) async {
    final native = nativeFileHash;
    if (native != null) {
      try {
        return await native(path, progress);
      } catch (_) {
        // Fall back to FileDigest below.
      }
    }
    final digest = FileDigest(size: size, fast: true);
    var count = 0;
    try {
      await for (final data in File(path).openRead()) {
        await digest.add(data);
        count += data.length;
        progress(count);
      }
      if (count != size) throw const FormatException('Size changed');
      return await digest.base64();
    } catch (_) {
      digest.abandon();
      rethrow;
    }
  }

  // Starts hashing a chosen file in the background.
  static void warm(String? path, int size) {
    if (path == null || size < minimum || !validTransferSize(size)) return;
    unawaited(() async {
      try {
        await (await _job(path, size))?.result;
      } catch (_) {
        // Hashed again when the file is offered.
      }
    }());
  }

  // After a transfer that did not complete: a file changed in place with
  // its size and time kept would otherwise fail again with the same digest.
  static void forget(String path) => _jobs.removeWhere((key, _) => key.startsWith('$path|'));

  // The digest, or null when the file cannot be hashed this way.
  static Future<String?> hash(String path, int size, void Function(int) progress) async {
    final job = await _job(path, size);
    if (job == null) return null;
    job.listeners.add(progress);
    progress(job.done);
    try {
      return await job.result;
    } catch (_) {
      return null;
    } finally {
      job.listeners.remove(progress);
    }
  }
}
