part of 'main.dart';

// File transfers of both apps, one copy: offering, accepting, streaming,
// resuming, cancelling and confirming. It runs on the app's state, like
// session_flow.dart. What differs between platforms is in a few members of
// each main.dart ("Platform side of transfers"): where a file is saved, how
// the user is told, the Android service that keeps a transfer alive.
//
// Phases of the sender: idle, preparing, offered, sending, awaiting, done.
// Phases of the recipient: idle, incoming, choosing, receiving, saving,
// confirming, done.
typedef SendMessage = Future<void> Function(Map<String, dynamic>);

// Adds chosen files to the list. The same file is not repeated, but one that
// changed on disk meanwhile replaces its old entry, which could only fail
// with "File size changed". [moving] is what is being sent now: those
// entries stay as they are and the new version is added after them.
void addToList(List<PlatformFile> files, Iterable<PlatformFile> chosen, {Iterable<PlatformFile> moving = const []}) {
  for (final file in chosen) {
    final same = [for (final old in files)
      if (identical(old, file) || (file.path != null && old.path == file.path && old.name == file.name)) old];
    if (same.any((old) => identical(old, file) || old.size == file.size)) continue;
    final stale = files.indexWhere((old) => same.any((item) => identical(item, old)) &&
        !moving.any((item) => identical(item, old)));
    if (stale < 0) {
      files.add(file);
    } else {
      files[stale] = file;
    }
  }
}

extension TransferFlow on MostHomeState {
  int get batchCount => batch.length;
  // Of the files that come in, or the only one.
  bool get lastIncoming => incomingIndex >= incomingCount;

  void releasePreparation() {
    preparation?.complete();
    preparation = null;
  }

  void clearTransfer({String status = 'Gotowy do transferu', bool continuing = false}) {
    if (partedFrom != null) {
      partedFrom = null;
      trail.remove('transfer');
      if (page == 'transfer') page = '';
    }
    releasePreparation();
    if (!continuing) {
      batch = const [];
      batchSent = 0;
      following.clear();
    }
    repeatAllowed = arrivesAlone = false;
    forgetQueue();
    binaryChunks = false;
    _releaseIncoming();
    resumedFrom = 0;
    peerResume = discardPartial = _cancelling = false;
    _lastProgressMs = 0;
    transferDiag.abort();
    meter.reset();
    incomingIndex = incomingCount = 0;
    releasePause();
    if (!continuing) pauseAfter = false;
    transferTimer?.cancel();
    transferClock.stop();
    // Everything was sent but never confirmed. The recipient may have found
    // another SHA-256, so the file is hashed again before the next attempt.
    final unconfirmed = transferPhase == 'awaiting' ? outgoingSource?.file.path : null;
    if (unconfirmed != null) FileHashes.forget(unconfirmed);
    if (transferPhase == 'awaiting') delivery?.current?.unsure = true;
    transferPhase = 'idle';
    transferStatus = status;
    unawaited(outgoingSource?.dispose());
    outgoingSource = null;
    outgoingName = null;
    incomingName = incomingHash = destination = null;
    transferBytes = transferTotal = 0;
    transferCleared(continuing: continuing);
  }

  // Keeps the partial file of an interrupted download, unless the user
  // cancelled, the sender cannot resume or resuming is off.
  void _releaseIncoming() {
    _keepAlive?.cancel();
    _keepAlive = null;
    final tracked = _activePartial;
    _activePartial = null;
    final file = incomingFile;
    incomingFile = null;
    if (file == null) {
      if (tracked != null) partials.untrack(tracked);
      return;
    }
    final hash = incomingHash, name = incomingName, root = file.stagingRoot, size = transferTotal;
    // 'choosing': a resumed part was just restored; it is kept again.
    if ((transferPhase != 'receiving' && transferPhase != 'choosing') || !peerResume || discardPartial ||
        !partials.enabled || hash == null || name == null || root == null) {
      if (tracked != null) partials.untrack(tracked);
      unawaited(file.discard());
      return;
    }
    unawaited(file.keep().then((path) {
      if (path == null) return;
      partials.keep(PartialRecord(hash: hash, size: size, name: name, path: path,
          root: root.path, saved: DateTime.now().toUtc()));
      unawaited(cleanPartials());
    }, onError: (Object _) {}));
  }

  // Tells the other side first, so it shows a cancellation instead of a
  // broken connection and deletes its partial file too.
  void cancelWith(String reason) {
    final client = connection;
    final send = sendFrame;
    if (client == null || _cancelling) return;
    // A cancelled download is never kept for resuming.
    discardPartial = true;
    if (!peerResume || send == null || !verified) {
      disconnectConnection(reason: reason);
      return;
    }
    _cancelling = true;
    _cancelReason = reason;
    // Let the other side close first. Closing while its data is still
    // unread would reset the connection and could swallow the message.
    void close() {
      if (mounted && identical(connection, client)) disconnectConnection(reason: reason);
    }
    unawaited(send({'type': 'cancel'})
        .timeout(const Duration(seconds: 1))
        .then((_) => Future<void>.delayed(const Duration(milliseconds: 1500)), onError: (Object _) {})
        .whenComplete(close));
  }

  void armTransferTimeout(Socket client) {
    transferTimer?.cancel();
    transferTimer = Timer(const Duration(minutes: 2), () {
      if (mounted && identical(connection, client)) {
        disconnectConnection(reason: transferPhase == 'confirming'
            ? 'Zapisano plik. Upłynął czas wysyłania potwierdzenia.'
            : 'Limit czasu transferu');
      }
    });
  }

  // Keeps both transfer timeouts alive while this side works on something
  // long: checking a kept part, verifying, or the Android save dialog. Only
  // a peer that announced 'resume' understands 'wait'. Stops after 30 min.
  void _holdOpen(Socket client, SendMessage send, bool Function() still) {
    _keepAlive?.cancel();
    var ticks = 0;
    _keepAlive = Timer.periodic(const Duration(seconds: 20), (timer) {
      if (!still() || ++ticks > 90) {
        timer.cancel();
        return;
      }
      armTransferTimeout(client);
      if (peerResume) unawaited(send({'type': 'wait'}).catchError((Object _) {}));
    });
  }

  void _reportProgress(int count) {
    final elapsed = transferClock.elapsedMilliseconds;
    if (count < transferTotal && elapsed - _lastProgressMs < 100) return;
    _lastProgressMs = elapsed;
    meter.sample(elapsed, count);
    transferDiag.speed(meter.recent);
    update(() => measure(count));
  }

  // ------------------------------------------------------------- Sending

  String? _unsendable(PlatformFile file) {
    if (file.path == null && file.bytes == null && file.readStream == null) {
      return 'Nie udało się odczytać pliku. Wybierz go ponownie.';
    }
    if (!validTransferSize(file.size)) return 'Nieprawidłowy rozmiar pliku';
    if (!validTransferName(file.name)) return 'Nazwa pliku jest niedozwolona lub za długa';
    return null;
  }

  // The user's selection may change while a file dialog is open. Only
  // entries captured here, by an explicit click, are sent: [only], or the
  // whole list.
  Future<void> offerFile({List<PlatformFile>? only}) async {
    final chosen = List<PlatformFile>.unmodifiable(only ?? files);
    if (!verified || connection == null || sendFrame == null || chosen.isEmpty ||
        picking && !delivering || transferPhase != 'idle') {
      return;
    }
    for (final item in chosen) {
      final problem = _unsendable(item);
      if (problem != null) {
        error(problem);
        return;
      }
    }
    if (!delivering) showTransfer();
    batch = chosen;
    batchSent = 0;
    await offerNext();
  }

  Future<void> offerNext() async {
    final client = connection;
    final send = sendFrame;
    if (!verified || client == null || send == null || batchSent >= batchCount) return;
    final file = batch[batchSent];
    final problem = _unsendable(file);
    if (problem != null) {
      stopOutgoing(problem);
      return;
    }
    bool active() => mounted && identical(connection, client);
    update(() {
      preparation = Completer<void>();
      outgoingName = file.name;
      transferTotal = file.size;
      transferBytes = 0;
      transferPhase = 'preparing';
      transferStatus = 'Przygotowanie pliku…';
    });
    transferDiag.begin(sent: true, size: file.size);
    armTransferTimeout(client);
    final source = TransferSource(file);
    outgoingSource = source;
    final String digest;
    final tick = Stopwatch()..start();
    try {
      digest = await source.prepare((count) {
        if (!active() || (count != file.size && tick.elapsedMilliseconds < 200)) return;
        tick.reset();
        update(() => transferBytes = count);
        armTransferTimeout(client);
      });
    } on FileSystemException {
      if (active()) stopOutgoing('Nie udało się odczytać pliku. Wybierz go ponownie.');
      return;
    } on FormatException {
      if (active()) stopOutgoing('Rozmiar pliku uległ zmianie. Wybierz go ponownie.');
      return;
    } catch (_) {
      if (active()) stopOutgoing('Błąd przygotowania pliku');
      return;
    }
    if (!active()) return;
    transferDiag.prepared();
    update(() {
      transferTotal = file.size;
      transferBytes = 0;
      transferPhase = 'offered';
      transferStatus = 'Oczekiwanie na odbiorcę';
    });
    armTransferTimeout(client);
    try {
      final rows = offerManifest(batch, batchSent);
      final queued = send({
        'type': 'offer', 'name': file.name, 'size': file.size,
        'hash': digest, 'repeat': true,
        'index': batchSent + 1, 'count': batchCount,
        if (supportsBinaryChunks) 'binary64': true,
        // This version can continue from an offset and understands 'cancel'.
        if (resumeProtocol) 'resume': true,
        if (rows != null) 'manifest': rows,
      });
      releasePreparation();
      await queued;
    } catch (_) {
      if (active()) disconnectConnection(reason: 'Nie udało się wysłać oferty pliku');
    }
  }

  Future<void> _streamFile(Socket client, SendMessage send, TransferSource source, int from) async {
    bool active() => mounted && identical(connection, client);
    var offset = from;
    await for (final data in source.chunks(binary: binaryChunks, start: from)) {
      if (!active() || _cancelling) return;
      // A second pause can be requested before the first wait resumes.
      while (active() && resumeGate != null) {
        await resumeGate?.future;
      }
      if (!active()) return;
      final end = offset + data.length;
      await send({'type':'chunk','offset':offset,'data':binaryChunks ? data : base64Encode(data)});
      transferDiag.chunk();
      offset = end;
      if (!active()) return;
      _reportProgress(end);
      armTransferTimeout(client);
    }
    if (!active()) return;
    transferDiag.transferred(transferClock.elapsedMilliseconds);
    update(() {
      releasePause();
      transferClock.stop();
      transferPhase = 'awaiting';
      transferStatus = 'Oczekiwanie na potwierdzenie zapisu';
    });
    await send({'type':'end'});
  }

  // Pausing. The recipient gives up after 2 minutes of silence, so a pause
  // ends by itself after 75 s. The deadline starts at the tap, even if a
  // chunk is still being flushed.
  bool get paused => resumeGate != null;
  void pauseSending() {
    if (paused || transferPhase != 'sending') return;
    final gate = Completer<void>();
    resumeGate = gate;
    transferClock.stop();
    pauseTimer = Timer(const Duration(seconds: 75), () {
      if (mounted && identical(gate, resumeGate)) update(resumeSending);
    });
  }

  void resumeSending() {
    if (!paused) return;
    releasePause();
    if (transferPhase == 'sending') transferClock.start();
  }

  void releasePause() {
    pauseTimer?.cancel();
    pauseTimer = null;
    resumeGate?.complete();
    resumeGate = null;
  }

  // [seen]: what the button showed, so a double tap does not undo itself.
  void togglePause(bool seen) {
    if (transferPhase == 'sending' && paused == seen) update(seen ? resumeSending : pauseSending);
  }

  // ----------------------------------------------------------- Receiving

  // [serial]: the offer the user saw; an answer to an older one is ignored.
  // [alone]: accepted for a trusted device, without a tap (auto_receive.dart).
  Future<void> answerOffer(bool accept, {int? serial, bool alone = false}) async {
    if (serial != null && serial != offerSerial) return;
    final client = connection;
    final send = sendFrame;
    if (client == null || send == null || transferPhase != 'incoming') return;
    update(() => transferPhase = 'choosing');
    try {
      final folder = !accept ? null : alone ? await readyFolder() : await chooseFolder(consent);
      if (!mounted || !identical(connection, client)) return;
      if (alone && (folder == null || _sendsAlone == null)) {
        _askAfterAll();
        return;
      }
      if (folder == null) {
        update(() => clearTransfer(status: 'Transfer odrzucony'));
        await send({'type':'reject'});
      } else {
        final prepared = await _prepareIncoming(client, send, stagingFolder(folder));
        if (prepared == null) return;
        final (file, from) = prepared;
        // From here a drop releases the file through clearTransfer.
        incomingFile = file;
        await _trackIncoming(file);
        if (!mounted || !identical(connection, client) || transferPhase != 'choosing') return;
        update(() {
          if (acceptGroup && canApproveTogether(manifest)) {
            consent = QueueConsent(manifest, folder);
          }
          manifest = const [];
          acceptGroup = false;
          destination = folder;
          resumedFrom = transferBytes = from;
          measureFrom(from);
          meter.start(from);
          transferPhase = 'receiving';
          transferStatus = 'Odbieranie…';
          transferClock.reset();
        });
        await transferActive(true, receiving: true);
        if (!mounted || !identical(connection, client)) return;
        armTransferTimeout(client);
        transferClock.start();
        transferDiag.accepted(binary: binaryChunks, resumedFrom: from);
        await send({'type':'accept', if (binaryChunks) 'binary64':true,
          if (partials.enabled && resumeProtocol) 'resume': true, if (from > 0) 'from': from});
      }
    } catch (_) {
      if (mounted && identical(connection, client)) {
        disconnectConnection(reason: transferPhase == 'choosing'
            ? 'Błąd wyboru folderu' : 'Nie udało się wysłać decyzji o odbiorze');
      }
    }
  }

  // Checks free space and continues a kept partial file of the same offer.
  // Returns null after rejecting or when the session ended meanwhile.
  Future<(IncomingFile, int)?> _prepareIncoming(Socket client, SendMessage send, String folder) async {
    final size = transferTotal;
    final kept = peerResume && size > IncomingFile.memoryThreshold
        ? partials.find(incomingHash!, size, incomingName!, folder) : null;
    if (kept == null) return _openIncoming(client, send, folder, null);
    // In use from now on: the hourly cleaning must not delete the part while
    // it is checked.
    partials.busy.add(kept);
    try {
      return await _openIncoming(client, send, folder, kept);
    } finally {
      partials.busy.remove(kept);
    }
  }

  Future<(IncomingFile, int)?> _openIncoming(Socket client, SendMessage send, String folder, PartialRecord? kept) async {
    bool active() => mounted && identical(connection, client) && transferPhase == 'choosing';
    final size = transferTotal;
    var keptBytes = 0;
    if (kept != null) {
      try {
        keptBytes = await kept.file.length();
      } on FileSystemException {
        await partials.forget(kept);
      }
    }
    // Only a part that will really be continued saves space.
    final resumable = kept != null && keptBytes >= resumeMinimumBytes && keptBytes <= size;
    final free = await freeSpaceProbe(folder);
    if (!active()) return null;
    final need = requiredSpace(size, resumable ? keptBytes : 0, copiedAfterwards: copiedAfterwards);
    if (free != null && free < need) {
      final reason = spaceMessage(sizeLabel(need), sizeLabel(free));
      update(() => clearTransfer(status: reason));
      error(reason);
      await send({'type': 'reject', 'reason': 'space'});
      return null;
    }
    if (resumable) {
      final file = IncomingFile(size, binary: binaryChunks, resume: kept.file);
      // Re-reading a large part can take a while: keep both timeouts alive.
      _holdOpen(client, send, active);
      var shown = 0;
      try {
        final from = await file.restore(progress: (done, total) {
          final percent = done * 100 ~/ max(1, total);
          if (percent == shown || !active()) return;
          shown = percent;
          update(() => transferStatus = tr('Sprawdzanie odebranej części… $percent%',
              'Checking the received part… $percent%'));
        });
        _keepAlive?.cancel();
        if (!active()) {
          unawaited(file.keep());
          return null;
        }
        partials.take(kept);
        networkLog(tr('Wznawianie od ${sizeLabel(from)}', 'Resuming at ${sizeLabel(from)}'));
        return (file, from);
      } catch (_) {
        _keepAlive?.cancel();
        await file.discard();
        await partials.forget(kept);
        if (!active()) return null;
      }
    }
    return (IncomingFile(size, binary: binaryChunks, staging: Directory(folder)), 0);
  }

  // Remembers the download before its first byte, so a crash or a forced
  // close still leaves a part to continue. Only when the sender can resume.
  Future<void> _trackIncoming(IncomingFile file) async {
    final hash = incomingHash, name = incomingName, root = file.stagingRoot;
    if (!peerResume || !partials.enabled || transferTotal < resumeMinimumBytes ||
        hash == null || name == null || root == null) {
      return;
    }
    try {
      final path = await file.stagedPath();
      // The session may have ended meanwhile; clearTransfer handled the file.
      if (path == null || !identical(incomingFile, file)) return;
      final row = PartialRecord(hash: hash, size: transferTotal, name: name, path: path,
          root: root.path, saved: DateTime.now().toUtc());
      partials.track(row);
      _activePartial = row;
    } catch (_) {
      // Not remembered: an interruption then starts over, as before.
    }
  }

  // The download was saved: nothing is left to continue.
  void _untrackIncoming() {
    final tracked = _activePartial;
    _activePartial = null;
    if (tracked != null) partials.untrack(tracked);
  }

  // ------------------------------------------------------------ Messages

  Future<void> runTransferMessage(Map<String, dynamic> message, Socket client, SendMessage send) async {
    bool active() => mounted && identical(connection, client);
    if (!active() || !verified) throw const FormatException('Unverified session');
    final type = message['type'];
    if ((type == 'cancel' || type == 'wait') && !resumeProtocol) {
      throw const FormatException('Unexpected transfer message');
    }
    if (type == 'cancel') {
      // The other side cancelled: never keep its partial file.
      final receiving = incomingFile != null || const ['incoming', 'choosing', 'saving'].contains(transferPhase);
      discardPartial = true;
      disconnectConnection(reason: receiving ? 'Nadawca anulował transfer' : 'Odbiorca anulował transfer');
    } else if (type == 'text') {
      receiveText(message['text'], client);
    } else if (type == 'wait') {
      // The recipient is checking a kept part, verifying or saving.
      if (transferPhase == 'offered' || transferPhase == 'awaiting') armTransferTimeout(client);
    } else if (type == 'offer' && (hasOfferCollision(transferPhase) ||
        delivering && (transferPhase == 'idle' || canContinue))) {
      // A slow file read must not let 'busy' reach the other side first.
      // Wait only until our offer enters FrameQueue, never for a peer reply.
      // clearTransfer also releases the wait on failure or disconnection.
      final preparing = preparation;
      if (preparing != null) await preparing.future;
      if (!active()) return;
      await send({'type': 'reject', 'reason': 'busy'});
    } else if (type == 'offer' && (transferPhase == 'idle' || canContinue)) {
      await _receiveOffer(message, client);
    } else if (type == 'reject' && transferPhase == 'offered') {
      networkLog(tr('Odrzucono ofertę', 'Offer rejected'));
      stopOutgoing(switch (message['reason']) {
        'busy' => 'Oba urządzenia wysyłają. Ponów próbę z jednego urządzenia.',
        'space' => 'Odbiorca ma za mało wolnego miejsca na ten plik',
        _ => 'Odbiorca odrzucił plik',
      });
      if (!delivering) tell('stopped');
    } else if (type == 'accept' && transferPhase == 'offered') {
      await _startSending(message, client, send);
    } else if (type == 'chunk' && transferPhase == 'receiving') {
      final data = message['data'];
      final List<int> bytes;
      if (binaryChunks && data is Uint8List) {
        bytes = data;
      } else if (!binaryChunks && data is String) {
        bytes = base64Decode(data);
      } else {
        throw const FormatException('Invalid chunk');
      }
      final buffer = incomingFile!;
      await buffer.appendChunk(message['offset'], bytes);
      transferDiag.chunk();
      if (!active()) return;
      _reportProgress(buffer.length);
      armTransferTimeout(client);
    } else if (type == 'end' && transferPhase == 'receiving') {
      await _finishReceiving(client, send);
    } else if (type == 'complete' && transferPhase == 'awaiting') {
      await _confirmed(message, client);
    } else {
      throw const FormatException('Unexpected transfer message');
    }
  }

  Future<void> _receiveOffer(Map<String, dynamic> message, Socket client) async {
    final filename = message['name'], size = message['size'], hash = message['hash'];
    if (filename is! String || !validTransferName(filename) ||
        size is! int || !validTransferSize(size) ||
        hash is! String || base64Decode(hash).length != 32) {
      throw const FormatException('Invalid offer');
    }
    final next = listGoesOn ? consent?.advance(message, filename, size) : null;
    final alone = next != null && arrivesAlone;
    showTransfer(incoming: true);
    update(() {
      clearTransfer();
      consent = next;
      arrivesAlone = alone;
      binaryChunks = supportsBinaryChunks && message['binary64'] == true;
      peerResume = resumeProtocol && message['resume'] == true;
      final index = message['index'], count = message['count'];
      repeatAllowed = message['repeat'] == true;
      if (repeatAllowed && index is int && count is int && index > 0 && index <= count) {
        incomingIndex = index;
        incomingCount = count;
        if (index == 1) manifest = parseManifest(message['manifest'], count, filename, size);
      }
      offerSerial++;
      final risky = reviewExtension(filename);
      if (risky != null) {
        securityLog.add(SecurityLevel.warning, 'Plik .$risky może uruchomić kod: wymaga osobnego potwierdzenia',
            'A .$risky file may run code: it needs a separate confirmation');
      }
      incomingName = filename;
      incomingHash = hash;
      transferTotal = size;
      transferBytes = 0;
      transferPhase = 'incoming';
      transferStatus = 'Przychodzący plik: $filename';
    });
    transferDiag.begin(sent: false, size: size);
    armTransferTimeout(client);
    if (next != null) {
      await answerOffer(true, serial: offerSerial, alone: alone);
    } else if (arrivesWithoutAsking(message)) {
      await _takeWithoutAsking(offerSerial);
    } else {
      tell('offer');
    }
  }

  Future<void> _startSending(Map<String, dynamic> message, Socket client, SendMessage send) async {
    bool active() => mounted && identical(connection, client);
    binaryChunks = supportsBinaryChunks && message['binary64'] == true;
    peerResume = resumeProtocol && message['resume'] == true;
    final from = resumeProtocol ? message['from'] ?? 0 : 0;
    if (from is! int || from < 0 || from > transferTotal) throw const FormatException('Invalid offer');
    transferDiag.accepted(binary: binaryChunks, resumedFrom: from);
    final source = outgoingSource!;
    update(() {
      resumedFrom = transferBytes = from;
      measureFrom(from);
      meter.start(from);
      transferPhase = 'sending';
      transferStatus = 'Wysyłanie…';
      transferClock.reset();
      transferClock.start();
    });
    if (from > 0) networkLog(tr('Wznawianie od ${sizeLabel(from)}', 'Resuming at ${sizeLabel(from)}'));
    await transferActive(true);
    if (!active()) return;
    armTransferTimeout(client);
    // Sent on its own, so the reader still sees 'cancel' from the recipient.
    final failed = _sessionError;
    unawaited(_streamFile(client, send, source, from).catchError((Object error) {
      if (active()) failed?.call(error);
    }));
  }

  Future<void> _finishReceiving(Socket client, SendMessage send) async {
    bool active() => mounted && identical(connection, client);
    final buffer = incomingFile!;
    // Captured now: a lost connection clears the state while saving.
    final name = incomingName!, size = transferTotal;
    transferDiag.transferred(transferClock.elapsedMilliseconds);
    update(() {
      transferClock.stop();
      transferPhase = 'saving';
      transferStatus = 'Weryfikacja SHA-256 i zapis…';
    });
    armTransferTimeout(client);
    _holdOpen(client, send, () => active() && transferPhase == 'saving');
    await saveIncoming(buffer, client, name, (path, {bool marked = false}) async {
      if (!mounted) return;
      // The file is saved, whatever happened to the connection meanwhile.
      update(() => lastSavedPath = path);
      recordTransfer(name, size, true);
      if (!active()) return;
      update(() {
        incomingFile = null;
        _untrackIncoming();
        transferClock.stop();
        transferPhase = 'confirming';
        securityLog.add(SecurityLevel.ok,
            'Plik odebrany: SHA-256 zgodna, zapisano${marked ? ' z oznaczeniem „pobrano z sieci”' : ''}',
            'File received: SHA-256 matched, saved${marked ? ' with the Mark of the Web' : ''}');
        transferStatus = 'Plik zapisany. Wysyłanie potwierdzenia…';
      });
      if (lastIncoming) tell('saved');
      await send({'type':'complete', if (repeatAllowed) 'repeat': true});
      if (!active()) return;
      transferDiag.finish();
      update(() {
        finishQueueItem(client);
        transferStatus = 'SHA-256 OK · zapisano plik i wysłano potwierdzenie';
      });
      await transferActive(false);
    });
  }

  // Only a confirmed save removes a file from the list.
  Future<void> _confirmed(Map<String, dynamic> message, Socket client) async {
    final item = batch[batchSent];
    transferDiag.finish();
    recordSent(item, transferTotal);
    update(() {
      transferTimer?.cancel();
      transferClock.stop();
      unawaited(outgoingSource?.dispose());
      outgoingSource = null;
      files.removeWhere((file) => identical(file, item));
      delivery?.current?.files.removeWhere((file) => identical(file, item));
      batchSent++;
      repeatAllowed = message['repeat'] == true;
      transferPhase = 'done';
      transferStatus = 'Odbiorca potwierdził zapis i SHA-256';
    });
    await transferActive(false);
    if (!mounted || !identical(connection, client)) return;
    if (canContinue && batchSent < batchCount && !pauseAfter) {
      clearTransfer(continuing: true);
      await offerNext();
    } else if (delivering) {
      stopEnded(batchSent < batchCount
          ? 'To urządzenie ma starszą wersję Flita: jeden plik na raz. Ponów, aby wysłać resztę.' : null);
    } else {
      tell(batchSent < batchCount ? 'stopped' : 'sent');
      // Files added meanwhile with "Add more" follow as the next transfer.
      await sendMore();
    }
  }
}
