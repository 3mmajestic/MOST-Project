part of 'main.dart';

// A phone gives Flit a private copy of every chosen or shared file, because
// the original may be readable only for a moment. The copies lie in the
// app's own folder, unencrypted and invisible in other apps. They used to
// stay there until the system ran out of space; now one is deleted as soon as
// nothing needs it: it is not on the list, not on its way, and "Send again"
// does not offer it. What a crash leaves behind goes at the next start
// (MainActivity.sweepCopies, on an iPhone AppDelegate.prepareFolders). Only
// the copies are ever deleted, never the user's own file: dropCopy checks the
// folder on both systems.

// How much "Send again" may hold back, newest files first.
const keptCopiesBytes = 500 * 1024 * 1024;

// Entries of the history whose copy has to go. [sent] is newest first;
// copies in [needed] stay anyway and take none of the [limit].
List<TransferEntry> copiesToForget(Iterable<(TransferEntry, PlatformFile)> sent, Set<String> needed,
    {int limit = keptCopiesBytes}) {
  final forget = <TransferEntry>[], kept = <String>{...needed};
  var total = 0;
  for (final (entry, file) in sent) {
    final path = file.path;
    if (path == null || kept.contains(path)) continue;
    if (total + file.size > limit) {
      forget.add(entry);
    } else {
      total += file.size;
      kept.add(path);
    }
  }
  return forget;
}

extension PhoneCopies on MostHomeState {
  void dropUnusedCopies() {
    if (!ownsCopies || copies.isEmpty) return;
    final needed = <String>{
      for (final file in [...files, ...batch.skip(batchSent), ...following, ...?delivery?.files, outgoingSource?.file])
        if (file?.path case final path?) path,
    };
    final sent = [for (final entry in recent) if (sentFiles[entry] case final file?) (entry, file)];
    copiesToForget(sent, needed).forEach(sentFiles.remove);
    needed.addAll([for (final file in sentFiles.values) if (file.path case final path?) path]);
    final unused = copies.difference(needed).toList();
    if (unused.isEmpty) return;
    copies.removeAll(unused);
    unused.forEach(FileHashes.forget);
    unawaited(androidChannel.invokeMethod<void>('dropCopies', {'paths': unused}).catchError((Object _) {}));
  }
}
