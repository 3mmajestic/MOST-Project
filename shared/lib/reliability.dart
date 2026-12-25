part of 'main.dart';

// Interrupted downloads that can continue in a later session.
//
// Only metadata is remembered: file name, size, SHA-256 from the offer, the
// staging folder and the time. The data stays in the same .most-part file
// that every transfer writes anyway, inside its own MOST-xxxx folder. It is
// never part of the history, and it is deleted after [PartialStore.hours]
// or with "Delete unfinished files" in the settings.
//
// Resuming cannot weaken integrity: the receiver hashes the kept bytes again
// and the whole file must still match the SHA-256 from the authenticated
// offer before anything is saved under its real name.

// Smaller files are simply sent again.
const resumeMinimumBytes = 1024 * 1024;
// Choices shown in the settings. 0 turns resuming off.
const resumeHourChoices = [0, 1, 24];

class PartialRecord {
  PartialRecord({
    required this.hash,
    required this.size,
    required this.name,
    required this.path,
    required this.root,
    required this.saved,
  });

  final String hash, name, path, root;
  final int size;
  final DateTime saved;

  File get file => File(path);

  bool matches(String hash, int size, String name, String root) =>
      this.hash == hash && this.size == size && this.name == name && sameFolder(this.root, root);

  String encode() => jsonEncode({
    'hash': hash, 'size': size, 'name': name, 'path': path, 'root': root,
    'saved': saved.toUtc().millisecondsSinceEpoch,
  });

  // Rejects anything that does not point at MOST's own staging file:
  // <root>/MOST-xxxx/.most-part. A damaged or edited preference can never
  // make MOST read or delete another file.
  static PartialRecord? decode(String raw) {
    try {
      final row = jsonDecode(raw);
      if (row is! Map) return null;
      final hash = row['hash'], size = row['size'], name = row['name'];
      final path = row['path'], root = row['root'], saved = row['saved'];
      if (hash is! String || base64Decode(hash).length != 32 ||
          size is! int || !validTransferSize(size) ||
          name is! String || !validTransferName(name) ||
          path is! String || root is! String || saved is! int ||
          !stagingFile(path, root)) {
        return null;
      }
      return PartialRecord(hash: hash, size: size, name: name, path: path, root: root,
          saved: DateTime.fromMillisecondsSinceEpoch(saved, isUtc: true));
    } on FormatException {
      return null;
    }
  }
}

bool sameFolder(String a, String b) {
  String clean(String value) {
    var out = value.replaceAll('\\', '/');
    while (out.length > 1 && out.endsWith('/')) {
      out = out.substring(0, out.length - 1);
    }
    return Platform.isWindows ? out.toLowerCase() : out;
  }
  return clean(a) == clean(b);
}

bool stagingFile(String path, String root) {
  final file = File(path);
  final folder = file.parent;
  final folderName = folder.path.replaceAll('\\', '/').split('/').last;
  return file.path.replaceAll('\\', '/').split('/').last == '.most-part' &&
      folderName.startsWith('MOST-') &&
      !folderName.contains('..') &&
      sameFolder(folder.parent.path, root);
}

class PartialStore {
  PartialStore({this.hours = 24});

  int hours;
  final rows = <PartialRecord>[];
  // Saves the encoded list, for example in SharedPreferences.
  void Function(List<String> rows)? persist;
  // Hides or shows a kept MOST-xxxx folder (Windows only).
  void Function(Directory folder, bool hidden)? hide;

  // Downloads in progress: remembered from their first byte, so a crash or
  // a forced close (Android ends MOST together with its activity) still
  // leaves a part that can continue. Never purged while in progress.
  final busy = <PartialRecord>{};

  bool get enabled => hours > 0;
  // Only finished-but-interrupted parts count for the user.
  int get count => rows.where((row) => !busy.contains(row)).length;

  void load(Iterable<String> raw) {
    rows
      ..clear()
      ..addAll(raw.map(PartialRecord.decode).whereType<PartialRecord>().take(50));
  }

  void _save() => persist?.call(rows.map((r) => r.encode()).toList());

  PartialRecord? find(String hash, int size, String name, String root) {
    if (!enabled) return null;
    for (final row in rows) {
      if (row.matches(hash, size, name, root)) return row;
    }
    return null;
  }

  // The partial file now belongs to an active transfer again.
  void take(PartialRecord row) {
    rows.remove(row);
    _save();
    hide?.call(row.file.parent, false);
  }

  void track(PartialRecord row) {
    rows.removeWhere((old) => old.hash == row.hash && old.size == row.size && old.name == row.name);
    rows.insert(0, row);
    busy.add(row);
    _save();
  }

  // The tracked download finished or was deleted.
  void untrack(PartialRecord row) {
    busy.remove(row);
    if (rows.remove(row)) _save();
  }

  void keep(PartialRecord row) {
    busy.removeWhere((old) => old.hash == row.hash && old.size == row.size && old.name == row.name);
    rows.removeWhere((old) => old.hash == row.hash && old.size == row.size && old.name == row.name);
    rows.insert(0, row);
    // Never keep an unbounded number of large files.
    while (rows.length > 20) {
      unawaited(_delete(rows.removeLast()));
    }
    _save();
    hide?.call(row.file.parent, true);
  }

  // Deletes expired partial files, or all of them.
  Future<void> purge({bool all = false, DateTime? now}) async {
    final limit = (now ?? DateTime.now()).toUtc().subtract(Duration(hours: hours));
    final expired = rows.where((row) => !busy.contains(row) &&
        (all || !enabled || row.saved.isBefore(limit))).toList();
    final missing = <PartialRecord>[];
    // Copies of the list: a transfer can start or end during the checks.
    for (final row in rows.toList()) {
      if (!busy.contains(row) && !expired.contains(row) && !await row.file.exists()) missing.add(row);
    }
    // What a transfer took over meanwhile is not old any more.
    bool idle(PartialRecord row) => !busy.contains(row) && rows.contains(row);
    expired.retainWhere(idle);
    missing.retainWhere(idle);
    if (expired.isEmpty && missing.isEmpty) return;
    rows.removeWhere((row) => expired.contains(row) || missing.contains(row));
    _save();
    for (final row in expired) {
      await _delete(row);
    }
  }

  Future<int> bytes() async {
    var total = 0;
    for (final row in rows.where((row) => !busy.contains(row)).toList()) {
      try {
        total += await row.file.length();
      } on FileSystemException {
        // Already removed.
      }
    }
    return total;
  }

  Future<void> forget(PartialRecord row) async {
    rows.remove(row);
    _save();
    await _delete(row);
  }

  // Only MOST's staging file and then its now empty folder. Never recursive.
  static Future<void> _delete(PartialRecord row) async {
    if (!stagingFile(row.path, row.root)) return;
    try { await row.file.delete(); } on FileSystemException { /* Already removed. */ }
    try { await row.file.parent.delete(); } on FileSystemException { /* Not empty. */ }
  }
}

// Space a transfer still needs on the receiving side. Android stages the
// file privately and then copies it through the system save dialog, so it
// needs room for both copies for a moment.
int requiredSpace(int size, int resumeFrom, {bool copiedAfterwards = false}) =>
    size - resumeFrom + (copiedAfterwards ? size : 0) + 16 * 1024 * 1024;

// Replaced by tests. Returns null when the free space is unknown, and then
// the transfer is not blocked.
Future<int?> Function(String path) freeSpaceProbe = (_) async => null;

// Non-loopback IPv4 addresses of this device.
Set<String> localAddresses(Iterable<NetworkInterface> interfaces) => {
  for (final item in interfaces)
    for (final address in item.addresses)
      if (address.type == InternetAddressType.IPv4 && !address.isLoopback) address.address,
};

bool sameAddresses(Set<String> a, Set<String> b) => a.length == b.length && a.containsAll(b);

// Addresses of a local network: private, link-local, loopback and the
// carrier-grade NAT range (also used by VPNs such as Tailscale). MOST only
// talks to these; a connection from a public address is refused.
bool localNetworkAddress(InternetAddress address) {
  final raw = address.rawAddress;
  if (address.isLoopback || address.isLinkLocal) return true;
  if (address.type == InternetAddressType.IPv4 && raw.length == 4) {
    final a = raw[0], b = raw[1];
    return a == 10 || (a == 172 && b >= 16 && b <= 31) || (a == 192 && b == 168) ||
        (a == 100 && b >= 64 && b <= 127);
  }
  if (address.type == InternetAddressType.IPv6 && raw.length == 16) {
    return (raw[0] & 0xfe) == 0xfc; // fc00::/7, unique local
  }
  return false;
}

// At most one discovery reply per address and second, so a forged "hello"
// cannot turn MOST into a traffic reflector.
class ReplyLimiter {
  final _last = <String, DateTime>{};

  bool allow(String address, DateTime now) {
    final last = _last[address];
    if (last != null && now.difference(last) < const Duration(seconds: 1)) return false;
    if (_last.length >= 256) _last.clear();
    _last[address] = now;
    return true;
  }
}

// False when the session used an address this device no longer has.
bool connectionStillLocal(Socket link, Set<String> current) {
  try {
    final local = link.address;
    return local.isLoopback || current.contains(local.address);
  } catch (_) {
    // A closed socket has no address; the session is ending anyway.
    return true;
  }
}

// A device that vanished without a goodbye (out of range, battery, sleep)
// leaves its socket open: an idle session would then look connected for
// hours, and MOST refuses new connections while one is open. The system
// probes such a link itself, below the encrypted frames, so the other side
// needs no support for it. The session ends about 90 s after the last sign of
// life, sooner than the 2 minutes a transfer waits. A few seconds without
// Wi-Fi do not end it; a computer that sleeps for a minute or more may.
const linkIdleSeconds = 30, linkProbeSeconds = 10, linkProbes = 6;

// (level, option) of TCP_KEEPIDLE, TCP_KEEPINTVL, TCP_KEEPCNT, SO_KEEPALIVE.
// The switch comes last: when a system lacks one of the others (Windows 10
// before 1709), the checks stay off instead of running with half of this.
List<(int, int)>? _linkOptions() {
  if (Platform.isAndroid || Platform.isLinux) return const [(6, 4), (6, 5), (6, 6), (1, 9)];
  if (Platform.isWindows) return const [(6, 3), (6, 17), (6, 16), (0xffff, 8)];
  if (Platform.isIOS || Platform.isMacOS) return const [(6, 0x10), (6, 0x101), (6, 0x102), (0xffff, 8)];
  return null;
}

// False when the system refused; the session then works as without it.
bool watchLink(Socket link) {
  final options = _linkOptions();
  if (options == null) return false;
  const values = [linkIdleSeconds, linkProbeSeconds, linkProbes, 1];
  try {
    for (final (i, (level, option)) in options.indexed) {
      link.setRawOption(RawSocketOption.fromInt(level, option, values[i]));
    }
    return true;
  } catch (_) {
    return false;
  }
}

// Staging folders left behind by a crash or a forced close: a MOST-xxxx
// folder in [root] that holds nothing but MOST's own .most-part file and is
// not a kept part. Only run at startup, when no transfer can be writing.
// Received files can never be named .most-part (see validTransferName).
Future<int> removeOrphanParts(Directory root, PartialStore store) async {
  var removed = 0;
  try {
    if (!await root.exists()) return 0;
    await for (final entry in root.list(followLinks: false)) {
      if (entry is! Directory) continue;
      final name = entry.path.replaceAll('\\', '/').split('/').last;
      if (!name.startsWith('MOST-')) continue;
      final contents = await entry.list(followLinks: false).take(2).toList();
      if (contents.length != 1 || contents.single is! File) continue;
      final part = contents.single as File;
      if (!stagingFile(part.path, root.path)) continue;
      if (store.rows.any((row) => sameFolder(row.path, part.path))) continue;
      try {
        await part.delete();
        await entry.delete();
        removed++;
      } on FileSystemException {
        // In use or protected: left for the next start.
      }
    }
  } on FileSystemException {
    // The folder cannot be listed; nothing to clean.
  }
  return removed;
}

// "Address already in use": Linux and Android 98, iPhone 48, Windows 10048.
bool portInUse(Object error) {
  final code = error is SocketException ? error.osError?.errorCode : null;
  return code == 98 || code == 48 || code == 10048;
}
