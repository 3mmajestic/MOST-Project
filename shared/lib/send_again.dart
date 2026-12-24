part of 'main.dart';

// "Send again" in the history. Where a sent file is on disk is remembered
// only in memory, until the app closes: the saved history still holds no
// path and never a copy of a file. The file goes to the queue as it is now;
// sending still needs a connection and the recipient's consent.
extension SendAgain on MostHomeState {
  bool canSendAgain(TransferEntry entry) => sentFiles.containsKey(entry);

  // Records a confirmed file and remembers where it is for its new entry.
  // With the history off there is no entry, so nothing is remembered.
  void recordSent(PlatformFile item, int size) {
    final before = recent.firstOrNull;
    recordTransfer(item.name, size, false);
    final entry = recent.firstOrNull;
    if (item.path != null && entry != null && !identical(entry, before)) sentFiles[entry] = item;
    sentFiles.removeWhere((old, _) => !recent.contains(old));
  }

  // [now]: from the screen of the connected device, straight to it.
  Future<void> sendAgain(TransferEntry entry, {bool now = false}) async {
    final sent = sentFiles[entry], path = sent?.path;
    if (sent == null || path == null) return;
    int? size;
    try {
      if (await FileSystemEntity.isFile(path)) size = await File(path).length();
    } on FileSystemException {
      // Moved, deleted or not readable any more.
    }
    if (!mounted) return;
    if (size == null) {
      update(() => sentFiles.remove(entry));
      error('Tego pliku nie ma już w tym miejscu. Wybierz go ponownie.');
      return;
    }
    addFiles([PlatformFile(name: sent.name, path: path, size: size)]);
    if (now) {
      putAway();
      // Only this file, even when others wait on the list.
      final file = files.where((item) => item.path == path && item.name == sent.name).firstOrNull;
      if (file != null && verified && sendFrame != null && transferPhase == 'idle' && !delivering) {
        await offerFile(only: [file]);
        return;
      }
      if (file != null && sendingNow && !delivering && waitingFiles.any((item) => identical(item, file))) {
        await follow([file], connection);
        return;
      }
    }
    update(showQueue);
    error('Dodano plik do kolejki');
  }
}
