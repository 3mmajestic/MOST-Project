part of 'main.dart';

// The same files and text for several devices, one after another. Each gets a
// connection, a check of its key or code and a question of its own, as if it
// had been tapped alone. Nothing new travels between the devices, so the
// others need no new version of Flit.

enum StopState { waiting, active, done, failed, skipped }

// A device chosen from the list, by the name that stood there. Whoever answers
// has to be this one (runSessionHandshake).
class Choice {
  Choice(this.id, this.look, {this.twin = false});
  String id; // another one when Flit was started again there
  final PeerLook look;
  // Another device in sight had the same name, when this one was chosen or
  // when the way to it began.
  final bool twin;
}

// One device on the way.
class Stop extends Choice {
  Stop(super.id, this.address, super.look, List<PlatformFile> files, this.text, {super.twin})
      : files = List.of(files), count = files.length, bytes = sizeOf(files);
  final String address;
  final List<PlatformFile> files; // not confirmed yet
  String? text; // null once sent
  final int count, bytes;
  StopState state = StopState.waiting;
  String reason = ''; // why it did not work, in Polish (messages.dart)
  bool unsure = false; // the last file went out, but its save was not confirmed

  int get sentBytes => bytes - sizeOf(files);
  int get sentFiles => count - files.length;
  bool get undelivered => state == StopState.failed || state == StopState.skipped;
  bool get arrived => text == null && files.isEmpty;
  static int sizeOf(List<PlatformFile> files) => files.fold<int>(0, (sum, file) => sum + file.size);
}

class Delivery {
  Delivery(this.stops, this.files, this.text);
  // Shorter in tests. farewell: the other side sees "Received!" before the
  // session ends. patience: how long a device that is not in sight is waited
  // for, after a change of network or a restart of Flit over there.
  static Duration farewell = const Duration(seconds: 2), patience = const Duration(seconds: 10);
  final List<Stop> stops;
  final List<PlatformFile> files;
  final String? text;
  Stop? current;
  Completer<String?>? ended; // completed when [current] is over: null, or why it did not work
  bool moving = false; // from the first device to the last, also between two connections

  int count(StopState state) => stops.where((stop) => stop.state == state).length;
  bool get complete => stops.every((stop) => stop.state == StopState.done);
}

extension Several on MostHomeState {
  bool get delivering => delivery?.moving ?? false;
  // The device this session is for, from connecting to it until the session
  // ends. Null in between: a session from before gets nothing of this.
  Stop? get _turn => delivery?.ended == null ? null : delivery!.current;
  // The same for a single device: the one whose tile opened this session.
  // Null when the other side opened it, or a QR code or an address did.
  Choice? get _chosen => _turn ?? tapped;

  // --------------------------------------------------- Choosing the devices

  bool get canMark => peers.length > 1 && waitingNow != null && !delivering && !transferBusy && !connecting && !starting;
  List<String> get markedNow => [for (final id in peers.keys) if (_isMarked(id)) id];

  // Only under the name that stood on the tile.
  bool _isMarked(String id) {
    final mark = marked[id];
    return mark != null && mark.look.name == peers[id]?.$1;
  }

  void toggleMark(String id) {
    if (!peers.containsKey(id)) return;
    pulse();
    update(() {
      if (_isMarked(id)) {
        marked.remove(id);
      } else {
        marked[id] = _choiceOf(id);
      }
    });
  }

  Widget _markCircle(String id, String label, bool chosen) => MergeSemantics(child: Semantics(
    checked: chosen, label: tr('Zaznacz: $label', 'Select: $label'),
    child: Material(type: MaterialType.transparency, child: InkResponse(
      key: ValueKey('mark-$id'), radius: 30, onTap: () => toggleMark(id),
      child: SizedBox.square(dimension: 60, child: Center(child: Container(
        width: 30, height: 30, alignment: Alignment.center,
        decoration: BoxDecoration(shape: BoxShape.circle, color: chosen ? tileInk : null,
          border: Border.all(color: tileInk, width: 2.5)),
        child: chosen ? const LineIcon(Glyph.check, size: 18, color: tilePaper) : null)))))));

  // ------------------------------------------------------ From one to the next

  void deliver(List<String> ids) {
    final waiting = waitingNow;
    if (waiting == null || delivering || transferBusy || connecting || starting) return;
    final here = [for (final id in ids) if (peers.containsKey(id)) _choiceOf(id, marked[id])];
    if (here.isEmpty) return;
    if (here.length == 1) {
      update(marked.clear);
      unawaited(openDevice(here.single.id, here.single));
      return;
    }
    for (final file in waiting.files) {
      final problem = _unsendable(file);
      if (problem != null) {
        error(problem);
        return;
      }
    }
    putAway();
    closeDelivery(); // an earlier one: what nobody got from it waits on the list again
    final text = waiting.text;
    final job = Delivery(_inOrder([
      for (final choice in here)
        Stop(choice.id, peers[choice.id]!.$2, choice.look, waiting.files, text, twin: choice.twin),
    ]), waiting.files, text);
    pulse();
    update(() {
      files.removeWhere((file) => waiting.files.any((row) => identical(row, file)));
      if (text != null) {
        final rest = waitingText!.substring(text.length);
        waitingText = rest.isEmpty ? null : rest.substring(1);
      }
      marked.clear();
      delivery = job;
      _enter('several');
      listTrimmed(); // after delivery is set: the phone keeps the copies of its files
    });
    unawaited(_deliverAll(job));
  }

  // The open session first, then known devices, which mostly answer without a
  // tap. Those whose code has to be compared come last.
  List<Stop> _inOrder(List<Stop> stops) {
    int turn(Stop stop) => _talksWith(stop, stop.address) ? 0
        : !stop.twin && trust.named(stop.look.name) != null ? 1 : 2;
    return [for (var i = 0; i < 3; i++) for (final stop in stops) if (turn(stop) == i) stop];
  }

  // [earlier]: how it was chosen before this moment, with a mark or with files
  // dropped on its tile. A doubt from then stays: the other device with that
  // name may be out of sight by now.
  Choice _choiceOf(String id, [Choice? earlier]) => Choice(id, earlier?.look ?? _lookOf(id, peers[id]!.$1),
      twin: (earlier?.twin ?? false) || _hasTwin(id));

  bool _hasTwin(String id) {
    final name = peers[id]!.$1.toLowerCase();
    return peers.entries.any((peer) => peer.key != id && peer.value.$1.toLowerCase() == name);
  }

  // Whether this trusted key belongs to the chosen device. Names and
  // addresses come from the network, so the name has to stand for one device
  // only: in sight when it was chosen, and among the trusted ones.
  bool _isChosen(Choice choice, String key) => !choice.twin && trust.named(choice.look.name)?.key == key;

  // Whether the open session is with the chosen device, now at [address]: it
  // was opened from the same tile, which had the key or the code checked. Else
  // a trusted one by its key, and another one by the name under which its code
  // was compared, if nobody else has that name.
  bool _talksWith(Choice choice, String? address) {
    if (connection == null || linkedAddress != address) return false;
    final key = peerIdentity?.key, name = choice.look.name, opened = _chosen;
    if (opened?.id == choice.id && opened?.look.name == name) return true;
    if (key == null) return false;
    return trust.find(key) != null ? _isChosen(choice, key)
        : !choice.twin && sessionName == name && !trust.knowsName(name);
  }

  // The same for a tile of the start screen.
  bool _linkedWith(String? id) {
    final peer = peers[id];
    return id != null && peer != null && _talksWith(_choiceOf(id), peer.$2);
  }

  // The same id, else the one device with that name at that address: Flit was
  // started again there. The key or the code is checked in any case, against
  // the name of the device that was chosen (runSessionHandshake).
  String? _seen(Delivery job, Stop stop) {
    if (peers.containsKey(stop.id)) return stop.id;
    final same = [for (final peer in peers.entries)
      if (peer.value.$1 == stop.look.name && peer.value.$2 == stop.address) peer.key];
    return same.length == 1 && !job.stops.any((other) => other.id == same.single) ? same.single : null;
  }

  // Devices that are not in sight at the moment come last.
  Stop? _nextStop(Delivery job) {
    final left = [for (final stop in job.stops) if (stop.state == StopState.waiting) stop];
    return left.where((stop) => _seen(job, stop) != null).firstOrNull ?? left.firstOrNull;
  }

  Future<String?> _waitFor(Delivery job, Stop stop) async {
    const step = Duration(milliseconds: 500);
    for (var left = Delivery.patience; ; left -= step) {
      final id = socket == null || starting ? null : _seen(job, stop);
      if (id != null || left <= Duration.zero || !mounted || stop.state != StopState.active) return id;
      await Future<void>.delayed(step);
    }
  }

  Future<void> _deliverAll(Delivery job) async {
    update(() => job.moving = true);
    unawaited(transferActive(true)); // the phone stays awake until the last device
    for (var stop = _nextStop(job); stop != null && mounted; stop = _nextStop(job)) {
      await _visit(job, stop);
      job.ended = null;
    }
    if (!mounted) return;
    update(() {
      job.moving = false;
      job.current = null;
    });
    await transferActive(false);
    if (mounted) deliveryEnded(job.complete); // the one notice of the whole delivery
  }

  Future<void> _visit(Delivery job, Stop stop) async {
    update(() {
      job.current = stop;
      stop.state = StopState.active;
      stop.reason = '';
      stop.unsure = false;
    });
    final reason = await _session(job, stop);
    if (!mounted) return;
    update(() {
      if (stop.arrived) {
        stop.state = StopState.done; // also when it was skipped a moment too late
      } else if (stop.state == StopState.active) {
        stop.state = StopState.failed;
        stop.reason = reason ?? '';
      }
    });
    final link = connection;
    if (link == null) return;
    if (stop.state == StopState.done) await Future<void>.delayed(Delivery.farewell);
    if (mounted && identical(connection, link)) disconnectConnection();
  }

  Future<String?> _session(Delivery job, Stop stop) async {
    final id = await _waitFor(job, stop);
    if (!mounted || stop.state != StopState.active) return null;
    if (id == null) return 'Nie widać tego urządzenia w sieci';
    stop.id = id;
    final open = verified && sendFrame != null && transferPhase == 'idle' && _talksWith(stop, peers[id]?.$2);
    if (connection != null && !open) disconnectConnection(); // before job.ended exists
    final ended = job.ended = Completer<String?>();
    if (open) {
      unawaited(_handOver());
    } else {
      selectedPeer = id;
      sendOnConnect = null;
      await connectPeer();
      if (!mounted) return null;
      if (connection == null) {
        stopEnded(connectionStatus);
      } else if (stop.state != StopState.active) {
        disconnectConnection();
      }
    }
    return ended.future;
  }

  // The text first, then the files. Also from sessionReady (screens.dart).
  Future<void> _handOver() async {
    final job = delivery, stop = _turn, link = connection;
    if (job == null || stop == null || stop.state != StopState.active) return;
    bool same() => mounted && identical(connection, link) && identical(job.current, stop) && stop.state == StopState.active;
    final text = stop.text;
    if (text != null) {
      final sent = await sendText(text);
      if (sent) stop.text = null;
      if (!same()) return;
      if (!sent) {
        stopEnded('Nie udało się wysłać tekstu');
        return;
      }
    }
    if (stop.files.isEmpty) {
      stopEnded(null);
      return;
    }
    await offerFile(only: stop.files);
    if (same() && transferPhase == 'idle') stopEnded('Nie udało się wysłać oferty pliku');
  }

  // The first one counts: null when everything arrived, else the reason.
  void stopEnded(String? reason) {
    final ended = delivery?.ended;
    if (ended != null && !ended.isCompleted) ended.complete(reason);
  }

  // ------------------------------------------------- What the user can change

  void skip(Stop stop) {
    final active = stop.state == StopState.active;
    if (!active && stop.state != StopState.waiting) return;
    pulse();
    update(() => stop.state = StopState.skipped);
    if (active && connection != null) {
      cancelWith(transferPhase == 'awaiting' ? 'Nie otrzymano potwierdzenia zapisu' : 'Anulowano transfer i rozłączono');
    }
  }

  void stopDelivery() {
    final job = delivery;
    if (job == null || !job.moving) return;
    update(() {
      for (final stop in job.stops) {
        if (stop.state == StopState.waiting) stop.state = StopState.skipped;
      }
    });
    final now = job.current;
    if (now != null) skip(now);
  }

  void retry(Iterable<Stop> stops) {
    final job = delivery;
    if (job == null) return;
    if (!job.moving && (transferBusy || connecting)) {
      error(tr('Poczekaj, aż skończy się bieżący transfer.', 'Wait until the current transfer ends.'));
      return;
    }
    final again = [for (final stop in stops) if (stop.undelivered) stop];
    if (again.isEmpty) return;
    pulse();
    update(() {
      for (final stop in again) {
        stop.state = StopState.waiting;
        stop.reason = '';
      }
    });
    if (job.moving) return;
    putAway();
    unawaited(_deliverAll(job));
  }

  void closeDelivery() {
    final job = delivery;
    if (job == null || job.moving) return;
    update(() {
      delivery = null;
      trail.remove('several');
      if (page == 'several') page = trail.isEmpty ? '' : trail.removeLast();
    });
    // Nobody has it all: back on the list.
    if (!job.stops.any((stop) => stop.state == StopState.done)) {
      addFiles(job.files);
      final text = job.text;
      if (text != null && job.stops.every((stop) => stop.text != null)) putText(text);
    }
    listTrimmed(); // after addFiles
  }

  // ------------------------------------------------------------- The screen

  double _levelOf(Stop stop) {
    if (stop.state == StopState.waiting) return 0;
    if (stop.state != StopState.active) return 1;
    if (stop.bytes == 0) return 0;
    final moving = transferPhase == 'sending' || transferPhase == 'awaiting' ? transferBytes : 0;
    return min(1.0, (stop.sentBytes + moving) / stop.bytes);
  }

  // Of the whole delivery: on the start screen, the taskbar and in the
  // notification of the phone. A device that was skipped or failed is over.
  double get severalLevel {
    final stops = delivery?.stops ?? const <Stop>[];
    return stops.isEmpty ? 0 : stops.fold<double>(0, (sum, stop) => sum + _levelOf(stop)) / stops.length;
  }

  // "3 pliki i tekst, 12 MB"
  String _loadOf(Delivery job) {
    final count = job.files.length;
    if (count == 0) return tr('Tekst', 'A text');
    final text = job.text == null ? '' : ' ${tr('i tekst', 'and a text')}';
    return '${filesWord(count, english)}$text, ${shortSize(_bytesOf(job.files), english)}';
  }

  // The big word about the device whose turn it is, and one line under it.
  (String, String) _stopWords(Delivery job, Stop stop) {
    final name = stop.look.name;
    if (stop.state == StopState.done) {
      return (tr('Wysłane!', 'Sent!'), stop.count == 0 ? _loadOf(job) : tr('Zapisane na: $name', 'Saved on: $name'));
    }
    if (stop.state != StopState.active) {
      return (tr('Pomijam', 'Skipping'), tr('Kończę połączenie.', 'Closing the connection.'));
    }
    if (!verified || sendFrame == null) return (tr('Łączę się', 'Connecting'), _loadOf(job));
    if (transferPhase == 'sending') {
      final moved = stop.sentBytes + transferBytes;
      final percent = '${stop.bytes == 0 ? 100 : TransferMeter.progress(moved, stop.bytes)}%';
      if (paused) return (tr('Pauza', 'Paused'), '$percent, ${tr('ruszy samo po 75 s', 'resumes by itself after 75 s')}');
      return (percent, tr('${shortSize(moved, false)} z ${shortSize(stop.bytes, false)}',
          '${shortSize(moved, true)} of ${shortSize(stop.bytes, true)}'));
    }
    if (transferPhase == 'idle' || transferPhase == 'done') return (tr('Wysyłam', 'Sending'), _loadOf(job));
    return transferWords;
  }

  int _turnOf(Delivery job) => job.stops.length - job.count(StopState.waiting);

  Widget severalScreen() {
    final job = delivery!;
    final now = job.moving ? job.current : null;
    return LayoutBuilder(builder: (context, box) {
      final wide = isWide(box);
      final gap = tileGap(wide);
      final main = now == null ? _severalEnd(job, wide) : _severalNow(job, now, wide);
      final rows = [for (final (i, stop) in job.stops.indexed) _stopTile(job, stop, i)];
      final buttons = job.moving ? [
        ActionTile(key: const ValueKey('several-stop'), glyph: Glyph.close, big: wide,
          label: tr('Zatrzymaj wszystko', 'Stop everything'),
          onPressed: job.stops.any((stop) => stop.state == StopState.waiting || stop.state == StopState.active)
              ? stopDelivery : null),
      ] : [
        if (!job.complete) ActionTile(key: const ValueKey('several-again'), big: true, color: brandOrange,
          glyph: Glyph.again, label: tr('Ponów nieudane', 'Try the rest again'), onPressed: () => retry(job.stops)),
        ActionTile(key: const ValueKey('several-done'), big: job.complete, color: job.complete ? brandOrange : null,
          glyph: Glyph.check, label: tr('Gotowe', 'Done'), onPressed: closeDelivery),
      ];
      final under = [for (final button in buttons) Padding(padding: EdgeInsets.only(top: gap), child: button)];
      if (wide) {
        return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(flex: 13, child: main),
          SizedBox(width: gap),
          Expanded(flex: 12, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: SingleChildScrollView(primary: false, child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch, children: spaced(rows, gap)))),
            ...under,
          ])),
        ]);
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: LayoutBuilder(builder: (context, room) => SingleChildScrollView(primary: false, child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: spaced([
            SizedBox(height: max(250.0, room.maxHeight - rows.length * (76 + gap)), child: main), ...rows,
          ], gap))))),
        ...under,
      ]);
    });
  }

  // The device whose turn it is. Its tile fills with the colour like on the
  // screen of one transfer (transferScreen).
  Widget _severalNow(Delivery job, Stop stop, bool wide) {
    final tone = stop.look.tone, level = _levelOf(stop), wasPaused = paused;
    final (title, detail) = _stopWords(job, stop);
    final sending = stop.state == StopState.active && transferPhase == 'sending', moving = sending && !paused;
    // The header sits on the dark field until the colour reaches it.
    final reached = level > .92;
    final fill = reached ? tone.shade : Color.lerp(tone.deep, tilePaper, .14), ink = reached ? tileInk : tilePaper;
    final file = stop.state == StopState.active ? outgoingName ?? '' : '';
    final at = min(stop.sentFiles + 1, stop.count);
    return Semantics(container: true, label: title.replaceAll('\n', ' '), child: LevelTile(
      key: const ValueKey('several'), level: level, tone: tone, radius: wide ? 40 : 32, wing: wide ? 420 : 250,
      padding: wide ? const EdgeInsets.fromLTRB(36, 20, 36, 34) : const EdgeInsets.fromLTRB(24, 16, 24, 26),
      rise: Duration(milliseconds: animate ? 180 : 0),
      top: Row(children: [
        RoundButton(Glyph.back, key: const ValueKey('back'), label: tr('Wróć', 'Back'), fill: fill, ink: ink, onPressed: goBack),
        const SizedBox(width: 12),
        Expanded(child: Text(tr('Do: ${stop.look.name}', 'To: ${stop.look.name}'),
          maxLines: 1, overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w500, color: ink))),
        if (sending) RoundButton(paused ? Glyph.play : Glyph.pause, key: const ValueKey('transfer-pause'),
          label: paused ? tr('Wznów', 'Resume') : tr('Wstrzymaj', 'Pause'), fill: fill, ink: ink,
          onPressed: () => togglePause(wasPaused)),
      ]),
      child: LayoutBuilder(builder: (context, tile) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 52), // the buttons above
        Expanded(child: Align(alignment: Alignment.bottomLeft,
          child: BigTitle(title, size: moving ? (wide ? 180 : 120) : (wide ? 104 : 60)))),
        const SizedBox(height: 10),
        ConstrainedBox(constraints: BoxConstraints(maxHeight: tile.maxHeight * .5), child: SingleChildScrollView(
          primary: false, physics: const NeverScrollableScrollPhysics(), child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (file.isNotEmpty) Text(file, maxLines: 1, overflow: TextOverflow.ellipsis,
                textDirection: TextDirection.ltr, style: displayStyle(wide ? 34 : 25)),
              const SizedBox(height: 4),
              Text([
                detail,
                if (stop.count > 1 && file.isNotEmpty) tr('plik $at z ${stop.count}', 'file $at of ${stop.count}'),
                tr('urządzenie ${_turnOf(job)} z ${job.stops.length}', 'device ${_turnOf(job)} of ${job.stops.length}'),
              ].join(', '), maxLines: 2, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: wide ? 19 : 15.5, height: 1.4, fontWeight: FontWeight.w500)),
              if (moving && liveStats.isNotEmpty) Text(liveStats, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: wide ? 17 : 14.5, height: 1.4)),
            ]))),
      ])),
    ));
  }

  Widget _severalEnd(Delivery job, bool wide) {
    final all = job.stops.length, done = job.count(StopState.done), wing = wide ? 420.0 : 240.0;
    final title = job.complete ? tr('Wysłane!', 'Sent!')
        : done > 0 ? tr('Wysłane\ndo $done z $all', 'Sent to\n$done of $all')
        : job.count(StopState.failed) > 0 ? tr('Nie udało\nsię wysłać', 'Could not\nsend') : tr('Zatrzymane', 'Stopped');
    final line = !job.complete ? tr('„Ponów nieudane” wysyła tylko tam, gdzie się nie udało.',
            '“Try the rest again” sends only where it did not work.')
        : job.files.isEmpty ? tr('Tekst jest na $all urządzeniach.', 'The text is on $all devices.')
        : tr('Zapisane na $all urządzeniach: ${_loadOf(job)}.', 'Saved on $all devices: ${_loadOf(job)}.');
    return TileBox(key: const ValueKey('several'), color: brandOrange, radius: wide ? 40 : 32,
      padding: wide ? const EdgeInsets.fromLTRB(36, 24, 36, 34) : const EdgeInsets.fromLTRB(24, 14, 24, 22),
      art: [Positioned(right: -wing * .14, top: -wing * .12, child: WingArt(size: wing, color: orangeShade))],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Align(alignment: Alignment.centerLeft, child: Transform.translate(offset: Offset(wide ? -14 : -10, 0),
          child: RoundButton(Glyph.back, key: const ValueKey('back'), label: tr('Wróć', 'Back'),
            fill: orangeShade, ink: tileInk, onPressed: goBack))),
        Expanded(child: Align(alignment: Alignment.bottomLeft, child: BigTitle(title, size: wide ? 104 : 60))),
        SizedBox(height: wide ? 14 : 6),
        Text(line, maxLines: 3, overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: wide ? 19 : 15.5, height: 1.35, fontWeight: FontWeight.w500)),
      ]));
  }

  Widget _stopTile(Delivery job, Stop stop, int i) {
    final look = Look.mode(light), name = stop.look.name;
    final active = stop.state == StopState.active, ink = active ? tileInk : look.ink;
    final (word, colour) = switch (stop.state) {
      StopState.waiting => (tr('Czeka', 'Waiting'), look.muted),
      StopState.active => (_stopWords(job, stop).$1.replaceAll('\n', ' '), tileInk),
      StopState.done => (stop.count == 0 ? tr('Wysłane', 'Sent') : tr('Zapisane', 'Saved'), look.muted),
      StopState.failed => (translate(stop.reason), look.bad),
      StopState.skipped => (tr('Pominięte', 'Skipped'), look.muted),
    };
    final more = [
      if (stop.undelivered && stop.sentFiles > 0) tr('Wysłane pliki: ${stop.sentFiles} z ${stop.count}.',
          'Files sent: ${stop.sentFiles} of ${stop.count}.'),
      if (stop.unsure) tr('Plik mógł zostać zapisany.', 'The file may have been saved.'),
    ].join(' ');
    return TileBox(key: ValueKey('stop-$i'), color: active ? stop.look.tone.tile : look.panel, ink: ink,
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12), child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52), child: Row(children: [
          _deviceBadge(stop.look, active),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            Text(word, maxLines: 4, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: colour, fontSize: 14.5, height: 1.35)),
            if (more.isNotEmpty) Text(more, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: look.muted, fontSize: 13.5, height: 1.35)),
          ])),
          const SizedBox(width: 8),
          if (active || stop.state == StopState.waiting) RoundButton(Glyph.close, key: ValueKey('skip-$i'),
            label: tr('Pomiń: $name', 'Skip: $name'), fill: active ? stop.look.tone.shade : look.inner, ink: ink,
            onPressed: () => skip(stop))
          else if (stop.undelivered) RoundButton(Glyph.again, key: ValueKey('again-$i'),
            label: tr('Ponów: $name', 'Try again: $name'), fill: look.inner, onPressed: () => retry([stop]))
          else SizedBox.square(dimension: 48, child: Center(child: LineIcon(Glyph.check, size: 24, color: look.accent))),
        ])));
  }

  Widget _deviceBadge(PeerLook look, bool active) => Container(width: 44, height: 44, alignment: Alignment.center,
    decoration: BoxDecoration(color: active ? look.tone.shade : look.tone.tile, borderRadius: BorderRadius.circular(15)),
    child: LineIcon(look.glyph, size: 24, color: tileInk));

  // On the start screen: the delivery goes on, or it is over and some
  // devices still wait for a decision.
  Widget _severalTile() {
    final job = delivery!, now = job.moving ? job.current : null;
    final all = job.stops.length, done = job.count(StopState.done);
    final look = (now ?? job.stops.where((stop) => stop.undelivered).firstOrNull ?? job.stops.last).look;
    final title = now != null ? tr('Do: ${look.name}', 'To: ${look.name}')
        : job.complete ? tr('Wysłane!', 'Sent!') : tr('Wysłane do $done z $all', 'Sent to $done of $all');
    final detail = now != null ? '${_stopWords(job, now).$1.replaceAll('\n', ' ')}, '
            '${tr('urządzenie ${_turnOf(job)} z $all', 'device ${_turnOf(job)} of $all')}'
        : job.complete ? _loadOf(job) : tr('Dotknij, aby ponowić nieudane.', 'Tap to try the rest again.');
    return PanelTile(key: const ValueKey('several-moving'), onTap: () => openPage('several'),
      padding: const EdgeInsets.fromLTRB(20, 14, 16, 16), child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          FileRow(name: title, detail: detail, leading: _deviceBadge(look, false), trailing: const LineIcon(Glyph.next)),
          const SizedBox(height: 4),
          LinearProgressIndicator(value: severalLevel, color: now == null ? brandOrange : look.tone.tile, minHeight: 10,
            borderRadius: BorderRadius.circular(5)),
        ]));
  }
}
