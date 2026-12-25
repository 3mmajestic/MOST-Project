part of 'main.dart';

// GUI 3.0, the screens both apps share: start, a device, a transfer, the code
// to compare, an offer, the queue. They run on the app's state, like
// session_flow.dart; each main.dart provides the platform side ("Platform
// side of the screens").
//
// A device has one colour everywhere: on its tile, on its own screen, while
// files move and in the questions about it (ToneBook in look.dart).

final _laptopName = RegExp('laptop|notebook|book', caseSensitive: false);

// How the other device is shown: from discovery, so only a hint.
class PeerLook {
  const PeerLook(this.name, this.glyph, this.tone);
  final String name;
  final Glyph glyph;
  final DeviceTone tone;
}

// What waits on the start screen for a device: a text, files, or both.
typedef Waiting = ({String? text, int round, List<PlatformFile> files});

// The text that waits. The round is over when the text is taken back or
// replaced; a text that joins it on the next line (putText) stays in it.
// Equal words are not enough to tell: taken back and written anew, they may
// be meant for another device.
class HeldText {
  String? _text;
  int _round = 0;
  String? get text => _text;
  int get round => _round;
  set text(String? next) {
    final now = _text;
    if (now != null && next != now && !(next?.startsWith('$now\n') ?? false)) _round++;
    _text = next;
  }
}

extension Screens on MostHomeState {
  // ----------------------------------------------------------- Moving around

  // The page on screen. The pages of a session give way when it is over.
  String get shownPage {
    if (welcome) return 'welcome';
    final linked = connection != null || connecting;
    if (page == 'several' && delivery == null) return '';
    if (page == 'transfer' && transferPhase == 'idle') return linked ? 'device' : '';
    return page == 'device' && !linked ? '' : page;
  }

  void openPage(String value) {
    if (asksCode || asksOffer) return;
    FocusManager.instance.primaryFocus?.unfocus();
    pulse();
    update(() {
      _enter(value);
      pageOpened(value);
    });
  }

  // Each page is on the way back at most once.
  void _enter(String value) {
    final from = shownPage;
    if (from.isEmpty) {
      trail.clear();
    } else if (from != value && !trail.contains(from)) {
      trail.add(from);
    }
    final seen = trail.indexOf(value);
    if (seen >= 0) trail.length = seen;
    page = value;
  }

  void goBack() {
    FocusManager.instance.primaryFocus?.unfocus();
    pulse();
    if (shownPage == 'transfer' && transferDone) {
      finishTransfer();
      return;
    }
    if (shownPage == 'several' && !delivering && delivery!.complete) {
      closeDelivery();
      return;
    }
    update(() => page = trail.isEmpty ? '' : trail.removeLast());
  }

  // The session is over: its pages must not come back with the next one. Only
  // what a device sent before it left stays on screen.
  void leaveSession() {
    bool ofSession(String value) => value == 'device' || value == 'transfer' && partedFrom == null;
    trail.removeWhere(ofSession);
    if (ofSession(page)) page = '';
  }

  // ------------------------------------------------------ Questions first

  // The code is held back for a moment: trusted devices and QR pairing
  // confirm themselves, so for them the question never appears.
  bool get asksCode => connection != null && !verified && verificationCode != null && !codeHeld;
  bool get asksOffer => connection != null && verified && incomingName != null && transferPhase == 'incoming';

  // ------------------------------------------------------------ Who is there

  PeerLook _lookOf(String id, String label) => PeerLook(label, phones.containsKey(id) ? Glyph.phone
      : _laptopName.hasMatch(label) ? Glyph.laptop : Glyph.computer, toneBook.of(label));

  // The device of this session, the one that just left it, or the one being
  // connected to.
  PeerLook get sessionPeer {
    final certain = partedFrom ?? _chosen?.look;
    if (certain != null) return certain;
    final address = linkedAddress ?? peers[selectedPeer]?.$2;
    for (final entry in peers.entries) {
      if (entry.value.$2 == address) return _lookOf(entry.key, entry.value.$1);
    }
    return PeerLook(tr('Drugie urządzenie', 'Other device'), Glyph.computer, toneBook.of(address ?? ''));
  }

  // A tap on a device: its screen and a connection to it. What waits on the
  // start screen goes there once the session is confirmed. The other side
  // still decides whether to take it. Names and addresses come from the
  // network, so an open session counts only if it is with the device on that
  // tile (several.dart). Else a new one has the key or the code checked.
  // [earlier]: the choice, when it was made before this moment.
  Future<void> openDevice(String id, [Choice? earlier]) async {
    if (delivering) {
      if (delivery!.stops.any((stop) => stop.id == id)) {
        openPage('several');
      } else {
        error(tr('Poczekaj, aż skończy się bieżący transfer.', 'Wait until the current transfer ends.'));
      }
      return;
    }
    final target = peers[id];
    if (target == null || connecting || starting) return;
    final choice = _choiceOf(id, earlier), waiting = waitingNow;
    if (_talksWith(choice, target.$2) || connection != null && !verified && linkedAddress == target.$2) {
      if (waiting != null) putAway();
      // An older version ends the session with each file.
      if (connection != null) {
        openPage('device');
        if (!verified || waiting == null) return;
        if (transferPhase == 'idle') {
          await sendWaiting(waiting);
        } else {
          await _sendMeanwhile(waiting);
        }
        return;
      }
    }
    if (connection != null) {
      if (transferBusy) {
        error(tr('Poczekaj, aż skończy się bieżący transfer.', 'Wait until the current transfer ends.'));
        return;
      }
      disconnectConnection();
    }
    putAway();
    selectedPeer = id;
    sendOnConnect = waiting;
    tapped = choice;
    openPage('device');
    await connectPeer();
    // Connected, or the network changed and another tap may have followed.
    if (!mounted || connection != null || !identical(tapped, choice)) return;
    sendOnConnect = null;
    tapped = null;
    update(leaveSession);
  }

  // Both sides confirmed the session (session_flow.dart).
  void sessionReady() {
    if (delivering) {
      unawaited(_handOver());
      return;
    }
    final waiting = sendOnConnect;
    if (waiting == null) return;
    sendOnConnect = null;
    unawaited(sendWaiting(waiting));
  }

  // What waits on the start screen at this moment. A tap on a device sends
  // this and nothing more: what is added later, also before the session is
  // confirmed, was not meant for that device and waits for a tap of its own.
  Waiting? get waitingNow {
    final text = waitingText, rows = waitingFiles;
    return text == null && rows.isEmpty ? null : (text: text, round: heldText.round, files: rows);
  }
  String? get waitingText => heldText.text;
  set waitingText(String? text) => heldText.text = text;

  Future<void> sendWaiting(Waiting waiting) async {
    final link = connection;
    await _sendWaitingText(waiting);
    if (!mounted || !identical(connection, link)) return;
    final rows = _stillWaiting(waiting.files);
    if (rows.isNotEmpty) await offerFile(only: rows);
  }

  // Without what was taken off the list since the tap.
  List<PlatformFile> _stillWaiting(List<PlatformFile> chosen) {
    final now = waitingFiles;
    return [for (final file in chosen) if (now.any((item) => identical(item, file))) file];
  }

  // Not when the text was taken back since the tap. A text that joined it
  // (putText) stays.
  Future<void> _sendWaitingText(Waiting waiting) async {
    final text = waiting.text;
    bool waits() => waitingText != null && heldText.round == waiting.round;
    if (text == null || !waits() || !await sendText(text) || !mounted || !waits()) return;
    final rest = waitingText!.substring(text.length);
    update(() => waitingText = rest.isEmpty ? null : rest.substring(1));
  }

  // A tap on the connected device while a file moves: a text needs no turn,
  // files follow the ones on their way. While this side receives, they wait.
  Future<void> _sendMeanwhile(Waiting waiting) async {
    final link = connection;
    await _sendWaitingText(waiting);
    if (sendingNow) await follow(_stillWaiting(waiting.files), link);
  }

  // What [choose] added to the list.
  Future<List<PlatformFile>> _added(Future<void> Function() choose) async {
    final before = Set<PlatformFile>.identity()..addAll(files);
    await choose();
    return [for (final file in files) if (!before.contains(file)) file];
  }

  // Files chosen on the screen of a connected device go straight to it.
  Future<void> sendChosen(Future<void> Function() choose) async {
    putAway();
    final link = connection;
    final added = await _added(choose);
    if (!mounted || link == null || !identical(connection, link) || added.isEmpty) return;
    await offerFile(only: added);
  }

  // "Add more" while files are on their way: they follow as the next
  // transfer, which the recipient accepts or declines like any other.
  Future<void> addMore([Future<void> Function()? choose]) async {
    final link = connection;
    final added = await _added(choose ?? () => pick(more: true));
    await follow(added, link);
  }

  Future<void> follow(List<PlatformFile> added, Socket? link) async {
    if (!mounted || added.isEmpty || link == null || !identical(connection, link)) return;
    update(() => following.addAll(added));
    await sendMore();
  }

  // Only what was added with "Add more": other files on the list wait for
  // a tap of their own.
  Future<void> sendMore() async {
    if (following.isEmpty || !canContinue || batchSent < batchCount) return;
    final next = [for (final file in following) if (files.any((item) => identical(item, file))) file];
    update(clearTransfer);
    if (next.isNotEmpty) await offerFile(only: next);
  }

  // The list without what is on its way or follows it.
  List<PlatformFile> get waitingFiles => [for (final file in files)
    if (!batch.any((item) => identical(item, file)) && !following.any((item) => identical(item, file))) file];

  // A finished transfer blocks nothing: it is put away when something new
  // is chosen.
  bool get transferBusy => transferPhase != 'idle' && !transferDone;
  // Files of this device are on their way, or about to be.
  bool get sendingNow => transferBusy && incomingName == null;
  void putAway() {
    if (transferDone && !delivering) finishTransfer();
  }

  // Also during a transfer: then they wait on the list for a tap.
  void _pickFiles() {
    putAway();
    unawaited(pick(more: transferBusy || delivering));
  }

  void _pickFolder() {
    putAway();
    unawaited(pickFolder(more: transferBusy || delivering));
  }

  // Never what is on its way or follows it.
  void _clearWaiting() {
    final rows = waitingFiles;
    files.removeWhere((file) => rows.any((row) => identical(row, file)));
    listTrimmed();
  }

  // ----------------------------------------------------------------- Start

  // [edge]: the margin under the last tile.
  Widget startScreen(double edge) {
    final shown = [for (final entry in peers.entries) (entry.key, entry.value.$1, entry.value.$2)];
    final moving = transferPhase != 'idle' && !asksOffer && !delivering;
    final problem = discoveryProblem;
    // Marks are for what waits now.
    if (waitingNow == null) marked.clear();
    final chosen = canMark ? markedNow : const <String>[];
    final first = chosen.isEmpty ? '' : peers[chosen.first]!.$1;
    return LayoutBuilder(builder: (context, box) {
      final wide = isWide(box);
      final gap = tileGap(wide);
      final high = box.maxHeight - edge;
      // The last cell holds the QR tile; with an even number of devices it
      // gets a row of its own.
      final odd = shown.length.isOdd;
      final rows = shown.isEmpty ? 1 : (shown.length + 1) ~/ 2;
      final hero = wide ? 0.0 : (high * .34).clamp(200.0, 270.0).toDouble();
      final others = (odd ? 0 : 72 + gap) + (moving ? 118 + gap : 0) + (delivery != null ? 118 + gap : 0) + 72 + 64;
      final room = (high - hero - others - gap * (rows + 1)) / rows;
      final height = room.clamp(156.0, wide ? 320.0 : 230.0).toDouble();
      final large = wide && height >= 190;
      Widget cell(int i) => Expanded(child: i < shown.length
          ? deviceTile(shown[i].$1, shown[i].$2, shown[i].$3, big: large) : _addTile(large));
      final list = <Widget>[
        if (shown.isEmpty) _nobodyTile(height)
        else for (var row = 0; row < rows; row++) SizedBox(height: height, child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            cell(row * 2), SizedBox(width: gap), cell(row * 2 + 1),
          ])),
        if (!odd) ActionTile(key: const ValueKey('open-link'), glyph: Glyph.qr, chevron: true,
          label: tr('Dodaj kodem QR', 'Add with a QR code'), onPressed: () => openPage('link')),
        if (delivery != null) _severalTile(),
        if (moving) _movingTile(),
        _historyTile(),
        // The large tile already says it.
        _discoveryNote(shown.isEmpty && networkFix != null ? null : problem),
      ];
      // Under the list, so it is there wherever the list was scrolled to.
      final send = chosen.isEmpty ? null : Padding(padding: EdgeInsets.only(top: gap, bottom: edge), child: ActionTile(
        key: const ValueKey('several-send'), big: true, color: brandOrange, glyph: Glyph.sent,
        label: chosen.length == 1 ? tr('Wyślij do: $first', 'Send to: $first')
            : tr('Wyślij do ${chosen.length} urządzeń', 'Send to ${chosen.length} devices'),
        onPressed: () => deliver(chosen)));
      final under = EdgeInsets.only(bottom: send == null ? edge : 0);
      if (wide) {
        return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(flex: 13, child: Padding(padding: EdgeInsets.only(bottom: edge), child: _startTile(true, high))),
          SizedBox(width: gap),
          Expanded(flex: 12, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: SingleChildScrollView(primary: false, padding: under,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: spaced(list, gap)))),
            if (send != null) send,
          ])),
        ]);
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: SingleChildScrollView(key: const ValueKey('start'), padding: under, child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: spaced([
            SizedBox(height: hero, child: _startTile(false, hero)), ...list,
          ], gap)))),
        if (send != null) send,
      ]);
    });
  }

  // What is to be sent: nothing yet, or files and a text waiting for a device.
  Widget _startTile(bool wide, double height) {
    final list = waitingFiles;
    final waiting = list.isNotEmpty || waitingText != null;
    final free = !pickerBusy;
    final title = list.isEmpty
        ? waitingText == null ? tr('Co\nwysyłamy?', 'What are\nwe sending?') : tr('Tekst\ngotowy', 'Text\nready')
        : waitingText == null ? filesWord(list.length, english)
        : '${filesWord(list.length, english)}\n${tr('i tekst', 'and a text')}';
    final line = list.isNotEmpty ? '${shortSize(_bytesOf(list), english)}: ${_namesOf(list)}'
        : waitingText != null ? canMark
            ? tr('Wybierz urządzenie albo zaznacz kilka.', 'Choose a device, or mark several.')
            : tr('Teraz wybierz urządzenie.', 'Now choose a device.')
        : dropHint;
    final lineStyle = TextStyle(fontSize: wide ? 19 : 15.5, height: 1.35, fontWeight: FontWeight.w500);
    // The wing ends above the buttons, whatever the height.
    final wing = wide ? min(540.0, height * .78) : height * .85;
    return dropZone(child: TileBox(
      key: const ValueKey('start-tile'),
      color: brandOrange, radius: wide ? 40 : 32, padding: EdgeInsets.all(wide ? 36 : 22),
      outline: dragging ? tilePaper : null,
      onTap: !free ? null : list.isNotEmpty ? () => openPage('queue') : _pickFiles,
      art: [Positioned(right: -wing * .14, top: -wing * .12, child: WingArt(size: wing, color: orangeShade))],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: Align(alignment: Alignment.bottomLeft, child: BigTitle(title, size: wide ? 104 : 56))),
        SizedBox(height: wide ? 16 : 8),
        if (wide || list.isNotEmpty) Text(line, maxLines: wide ? 2 : 1, overflow: TextOverflow.ellipsis, style: lineStyle)
        else OneLine(line, style: lineStyle),
        SizedBox(height: wide ? 20 : 12),
        PillRow(children: waiting ? [
          Pill(tr('Dodaj', 'Add'), key: const ValueKey('start-add'), glyph: Glyph.plus,
            onPressed: free ? _pickFiles : null),
          if (list.isNotEmpty) Pill(tr('Lista', 'List'), key: const ValueKey('start-list'), glyph: Glyph.file,
            fill: orangeShade, ink: tileInk, onPressed: () => openPage('queue')),
          Pill(tr('Wyczyść', 'Clear'), key: const ValueKey('start-clear'), glyph: Glyph.close,
            fill: orangeShade, ink: tileInk, onPressed: () => update(() {
              _clearWaiting();
              waitingText = null;
            })),
        ] : [
          Pill(tr('Pliki', 'Files'), key: const ValueKey('start-files'), glyph: Glyph.file,
            onPressed: free ? _pickFiles : null),
          Pill(folderWord, key: const ValueKey('start-folder'), glyph: folderGlyph, fill: orangeShade, ink: tileInk,
            onPressed: free ? _pickFolder : null),
          Pill(tr('Tekst', 'Text'), key: const ValueKey('start-text'), glyph: Glyph.text, fill: orangeShade, ink: tileInk,
            onPressed: () => update(() => composingText = true)),
        ]),
        if (pickerBusy) ...[
          const SizedBox(height: 10),
          const LinearProgressIndicator(color: tileInk, backgroundColor: orangeShade, minHeight: 4),
        ],
      ]),
    ));
  }

  int _bytesOf(List<PlatformFile> list) => list.fold<int>(0, (sum, file) => sum + file.size);

  // As many names as fit; how many files there are is the title above.
  String _namesOf(List<PlatformFile> list) =>
      [for (final file in list.take(8)) file.name].join(', ') + (list.length > 8 ? '…' : '');

  static const _cellPadding = EdgeInsets.fromLTRB(20, 18, 20, 16);

  Widget deviceTile(String id, String label, String address, {required bool big}) {
    final look = _lookOf(id, label);
    // Two tiles can show one address: a session belongs to one of them.
    final linked = verified ? _linkedWith(id) : connection != null && linkedAddress == address;
    final busy = linked ? !verified : connecting && selectedPeer == id;
    final model = phones[id]?.model ?? '';
    final state = busy ? tr('Łączenie…', 'Connecting…') : linked ? tr('Połączono', 'Connected')
        : trust.knowsName(label) ? tr('Znane', 'Known') : tr('Nowe', 'New');
    final detail = model.isEmpty || model == label ? state : '$state, $model';
    final over = hoverPeer == id;
    // With something to send, the circle in the corner marks one of several
    // devices. From the first mark on, a tap on a tile does the same.
    final marking = canMark, chosen = marking && _isMarked(id);
    final tile = TileBox(
      key: ValueKey('peer-$id'),
      color: look.tone.tile, outline: over || chosen ? brandOrange : null, padding: _cellPadding,
      onTap: connecting && !delivering ? null
          : marking && markedNow.isNotEmpty ? () => toggleMark(id) : () => unawaited(openDevice(id)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(height: 40, child: Row(children: [
          LineIcon(look.glyph, size: 40, weight: 1.8),
          const Spacer(),
          if (busy && widget.live && animate) const SizedBox.square(dimension: 22,
            child: CircularProgressIndicator(strokeWidth: 3, color: tileInk))
          else if (linked && !busy) const LineIcon(Glyph.lock, size: 24),
          if (marking) const SizedBox(width: 40),
        ])),
        Expanded(child: Align(alignment: Alignment.bottomLeft, child: BigTitle(
          over ? tr('Upuść\ntutaj', 'Drop\nhere') : inTwoLines(label), size: big ? 30 : 22, weight: FontWeight.w700))),
        const SizedBox(height: 4),
        Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, height: 1.35)),
      ]),
    );
    return dropZone(peer: id, child: Stack(fit: StackFit.passthrough, children: [
      tile,
      if (marking) Positioned(top: 8, right: 5, child: _markCircle(id, label, chosen)),
    ]));
  }

  Widget _addTile(bool big) => PanelTile(
    key: const ValueKey('open-link'),
    onTap: () => openPage('link'), padding: _cellPadding,
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Align(alignment: Alignment.topLeft, child: LineIcon(Glyph.qr, size: 40, weight: 1.8)),
      Expanded(child: Align(alignment: Alignment.bottomLeft, child: BigTitle(
        tr('Dodaj\nkodem QR', 'Add with\na QR code'), size: big ? 30 : 22, weight: FontWeight.w700))),
    ]),
  );

  // At least [height]; more when the letters are large.
  Widget _nobodyTile(double height) {
    final off = socket == null;
    final fix = off || noNetwork ? null : networkFix;
    final (title, detail) = off
        ? (tr('Nikogo nie widać', 'Nobody in sight'), tr('Włącz widoczność na obu urządzeniach.', 'Turn visibility on on both devices.'))
        : noNetwork
        ? (tr('Brak sieci', 'No network'), tr('Połącz się z Wi-Fi lub inną siecią, a Flit sam zacznie szukać.', 'Connect to Wi-Fi or another network and Flit starts looking.'))
        : fix != null
        ? (tr('Sieć jest zablokowana', 'The network is blocked'),
            tr('iPhone nie wpuszcza Flit do sieci lokalnej, więc nie widać innych urządzeń. W ustawieniach Flit włącz „Sieć lokalna”.',
              'iPhone keeps Flit out of the local network, so no device can be found. Turn on “Local Network” in the settings of Flit.'))
        : (tr('Rozglądam się…', 'Looking around…'),
            tr('Otwórz Flit na drugim urządzeniu w tej samej sieci.', 'Open Flit on the other device, on the same network.'));
    return PanelTile(key: const ValueKey('nobody'), child: ConstrainedBox(
      constraints: BoxConstraints(minHeight: height - 40), child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisAlignment: MainAxisAlignment.end,
      mainAxisSize: MainAxisSize.min, children: [
        BigTitle(title, size: 28, weight: FontWeight.w700),
        const SizedBox(height: 6),
        Text(detail, maxLines: fix != null ? 5 : 2, overflow: TextOverflow.ellipsis, style: const TextStyle(height: 1.35)),
        const SizedBox(height: 10),
        if (off) PillRow(children: [Pill(tr('Włącz', 'Turn on'), key: const ValueKey('visible-on'),
          fill: brandOrange, ink: tileInk, onPressed: starting ? null : () => setVisible(true))])
        else if (fix != null) PillRow(children: [Pill(tr('Otwórz Ustawienia', 'Open Settings'), key: const ValueKey('network-settings'),
          fill: brandOrange, ink: tileInk, onPressed: fix)])
        else if (!noNetwork && widget.live && animate) const LinearProgressIndicator(minHeight: 4),
      ])));
  }

  // A transfer that goes on while the user is on the start screen.
  Widget _movingTile() {
    final (title, detail) = transferWords;
    final name = incomingName ?? outgoingName ?? '';
    final tone = sessionPeer.tone;
    final short = title.replaceAll('\n', ' ');
    return PanelTile(key: const ValueKey('moving'), onTap: () => openPage('transfer'),
      padding: const EdgeInsets.fromLTRB(20, 14, 16, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        FileRow(name: name.isEmpty ? short : name, detail: name.isEmpty ? detail : '$short, $detail',
          trailing: const LineIcon(Glyph.next)),
        const SizedBox(height: 4),
        LinearProgressIndicator(value: transferLevel, color: tone.tile, minHeight: 10,
          borderRadius: BorderRadius.circular(5)),
      ]));
  }

  Widget _historyTile() {
    final last = recent.firstOrNull;
    return PanelTile(key: const ValueKey('open-history'), onTap: () => openPage('history'),
      padding: const EdgeInsets.fromLTRB(20, 14, 16, 14),
      child: Row(children: [
        const LineIcon(Glyph.clock, size: 26),
        const SizedBox(width: 14),
        Expanded(child: _twoLines(tr('Historia', 'History'), !historyOn ? tr('Wyłączona', 'Off')
            : last == null ? tr('Jeszcze pusta', 'Nothing yet') : tr('Ostatnio: ${last.filename}', 'Last: ${last.filename}'))),
        const LineIcon(Glyph.next),
      ]));
  }

  Widget _twoLines(String title, String detail) => Column(
    crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
      Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis,
        style: TextStyle(color: Look.mode(light).muted, fontSize: 15)),
    ]);

  // Why nobody can be found, when it is this device's fault.
  String? get discoveryProblem {
    bool bad(String value) => value.startsWith('Nie udało') || value.startsWith('Port ') || value.startsWith('Błąd');
    if (bad(discoveryStatus)) return discoveryStatus;
    return socket != null && connection == null && bad(connectionStatus) ? connectionStatus : null;
  }

  Widget _discoveryNote(String? problem) {
    final look = Look.mode(light);
    final fix = problem == null ? null : networkFix;
    return Padding(padding: const EdgeInsets.fromLTRB(10, 0, 0, 6), child: Row(children: [
      Expanded(child: Text(problem != null ? translate(problem)
          : tr('Nazwy pochodzą z sieci. Znane urządzenie potwierdza się kluczem, z nowym porównacie kod.',
              'Names come from the network. A known device proves its key; with a new one you compare a code.'),
        style: TextStyle(color: problem != null ? look.warn : look.muted, fontSize: 13, height: 1.4))),
      if (fix != null) IconButton(key: const ValueKey('network-settings'), tooltip: tr('Otwórz Ustawienia', 'Open Settings'),
        onPressed: fix, icon: const Icon(Icons.settings_outlined))
      else IconButton(tooltip: tr('Odśwież', 'Refresh'), onPressed: socket == null ? null : () {
        wakeDiscovery();
        unawaited(refreshDiscovery());
      }, icon: const Icon(Icons.refresh_rounded)),
    ]));
  }

  // ---------------------------------------------------------------- Device

  Widget deviceScreen() {
    final peer = sessionPeer;
    final ready = connection != null && verified && sendFrame != null;
    final free = ready && !transferBusy && !pickerBusy;
    final sending = ready && sendingNow;
    final waiting = waitingFiles.length;
    final address = linkedAddress;
    final state = !ready ? tr('Łączenie…', 'Connecting…')
        : peerTrusted ? tr('Zaufane, połączenie szyfrowane', 'Trusted, encrypted connection')
        : tr('Połączenie szyfrowane', 'Encrypted connection');
    final others = [for (final entry in peers.entries) if (entry.value.$2 != address && entry.key != selectedPeer)
      (entry.key, entry.value.$1)];
    final rows = recent.where((entry) => entry.device == peer.name).take(6).toList();
    return LayoutBuilder(builder: (context, box) {
      final wide = isWide(box);
      final gap = tileGap(wide);
      final low = wide && box.maxHeight < 480;
      return TileScreen(
        main: dropZone(session: true, child: TileBox(
          key: const ValueKey('device'),
          color: peer.tone.tile, radius: wide ? 40 : 32,
          padding: wide ? const EdgeInsets.fromLTRB(36, 24, 24, 34) : const EdgeInsets.fromLTRB(24, 14, 14, 20),
          outline: dragging && ready ? brandOrange : null,
          // Beside the name on a phone, above it in a wide window.
          art: [if (wide) Positioned(left: 0, right: 0, top: 84, height: max(box.maxHeight - (low ? 286 : 396), 40.0),
              child: GlyphArt(peer.glyph, color: peer.tone.shade, limit: 500, over: 50))
            else Positioned(right: -30, top: 34, child: LineIcon(peer.glyph, size: 210, color: peer.tone.shade, weight: 1.6))],
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Transform.translate(offset: Offset(wide ? -14 : -10, 0), child: RoundButton(Glyph.back,
                key: const ValueKey('back'), label: tr('Wróć', 'Back'), fill: peer.tone.shade, ink: tileInk, onPressed: goBack)),
              const Spacer(),
              RoundButton(Glyph.shield, label: tr('Bezpieczeństwo', 'Security'), fill: peer.tone.shade, ink: tileInk,
                onPressed: () => openPage('security')),
              const SizedBox(width: 8),
              RoundButton(Glyph.unlink, key: const ValueKey('disconnect'), label: tr('Rozłącz', 'Disconnect'),
                fill: peer.tone.shade, ink: tileInk, onPressed: connection == null ? null : disconnectConnection),
            ]),
            Expanded(child: Align(alignment: Alignment.bottomLeft,
              child: BigTitle(dragging && ready ? tr('Upuść\ntutaj', 'Drop\nhere') : inTwoLines(peer.name),
                size: low ? 64 : wide ? 104 : 50))),
            SizedBox(height: wide ? 14 : 6),
            Row(children: [
              if (ready) ...[LineIcon(Glyph.lock, size: wide ? 24 : 20), const SizedBox(width: 8)],
              Expanded(child: Text(state, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: wide ? 19 : 15.5, height: 1.35, fontWeight: FontWeight.w500))),
            ]),
            if (wide && ready && deviceHint.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6),
              child: Text(deviceHint, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, height: 1.35))),
          ]),
        )),
        answers: [
          if (transferPhase != 'idle' && !asksOffer) _movingTile(),
          sending
              ? ActionTile(key: const ValueKey('device-more'), big: true, color: brandOrange, glyph: Glyph.plus,
                  label: waiting == 0 ? tr('Dorzuć', 'Add more')
                      : tr('Dorzuć ${filesWord(waiting, false)}', 'Add ${filesWord(waiting, true)}'),
                  onPressed: pickerBusy ? null
                      : () => unawaited(waiting == 0 ? addMore() : follow(waitingFiles, connection)))
              : waiting > 0
              ? ActionTile(key: const ValueKey('device-send'), big: true, color: brandOrange, glyph: Glyph.sent,
                  label: tr('Wyślij ${filesWord(waiting, false)}', 'Send ${filesWord(waiting, true)}'),
                  onPressed: free ? _sendList : null)
              : ActionTile(key: const ValueKey('device-files'), big: true, color: brandOrange, glyph: Glyph.file, chevron: true,
                  label: tr('Wyślij pliki', 'Send files'), onPressed: free ? () => sendChosen(pick) : null),
          Row(children: [
            Expanded(child: waiting > 0
                ? ActionTile(glyph: Glyph.file, label: tr('Lista', 'List'), onPressed: () => openPage('queue'))
                : ActionTile(key: const ValueKey('device-folder'), glyph: folderGlyph, label: folderWord,
                    onPressed: free ? () => sendChosen(pickFolder)
                        : sending && !pickerBusy ? () => unawaited(addMore(() => pickFolder(more: true))) : null)),
            SizedBox(width: gap),
            // A text needs no turn: it goes between the pieces of a file.
            Expanded(child: ActionTile(key: const ValueKey('text-open'), glyph: Glyph.text, label: tr('Tekst', 'Text'),
              onPressed: ready ? () => update(() => composingText = true) : null)),
          ]),
        ],
        rest: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: _recentTile(rows, peer.tone, free || sending && !pickerBusy)),
          if (wide) for (var i = 0; i < others.length && i < 4; i += 2) Padding(padding: EdgeInsets.only(top: gap),
            child: Row(children: [
              for (final (n, other) in others.skip(i).take(2).indexed) ...[
                if (n > 0) SizedBox(width: gap),
                Expanded(child: _otherTile(other.$1, other.$2)),
              ],
            ])),
        ]),
      );
    });
  }

  void _sendList() {
    putAway();
    unawaited(offerFile());
  }

  Widget _otherTile(String id, String label) {
    final look = _lookOf(id, label);
    return ActionTile(color: look.tone.tile, glyph: look.glyph, label: label,
      onPressed: connecting ? null : () => unawaited(openDevice(id)));
  }

  Widget _recentTile(List<TransferEntry> rows, DeviceTone tone, bool free) {
    final look = Look.mode(light);
    return PanelTile(padding: const EdgeInsets.fromLTRB(20, 18, 14, 12), child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text(tr('Ostatnio', 'Recent'), style: displayStyle(20)),
        const SizedBox(height: 6),
        if (!historyOn) ...[
          Text(tr('Historia jest wyłączona. Gdy ją włączysz, zobaczysz tu pliki wysłane i odebrane.',
              'History is off. Turn it on to see the files sent and received here.'),
            style: TextStyle(color: look.muted, height: 1.4)),
          Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: () => setHistory(true),
            child: Text(tr('Włącz historię', 'Turn history on')))),
        ] else if (rows.isEmpty)
          Text(tr('Tu pojawią się pliki wymienione z tym urządzeniem.', 'Files exchanged with this device will appear here.'),
            style: TextStyle(color: look.muted, height: 1.4))
        else for (final entry in rows) FileRow(
          leading: DirectionBadge(received: entry.received, color: tone.tile),
          name: entry.filename, detail: entryLine(entry),
          trailing: canSendAgain(entry) ? RoundButton(Glyph.again, label: tr('Wyślij ponownie', 'Send again'),
            fill: look.inner, size: 44, onPressed: free ? () => unawaited(sendAgain(entry, now: true)) : null) : null),
      ]));
  }

  // "Wysłano dziś, 1,2 GB"
  String entryLine(TransferEntry entry) =>
      '${entry.received ? tr('Odebrano', 'Received') : tr('Wysłano', 'Sent')} '
      '${dayWord(entry.at, DateTime.now(), english)}, ${shortSize(entry.bytes, english)}';

  // ------------------------------------------------------------- Transfer

  // Finished and nothing more to come: leaving the screen closes it.
  bool get transferDone => transferPhase == 'done' && !waitingForQueue && batchSent >= batchCount;

  void finishTransfer() {
    if (transferPhase != 'done') return;
    if (canContinue) {
      prepareNext();
    } else if (connection == null) {
      update(clearTransfer); // the other device already left
    } else {
      disconnectConnection();
    }
  }

  // Ready for another transfer in the same session.
  void prepareNext() {
    if (!canContinue) return;
    update(() {
      clearTransfer();
      if (page == 'transfer') _enter('device');
    });
  }

  double get transferLevel => switch (transferPhase) {
    'sending' || 'receiving' => transferTotal == 0 ? 1.0 : transferBytes / transferTotal,
    'awaiting' || 'saving' || 'confirming' || 'done' => 1.0,
    _ => 0.0,
  };

  // The big word of the transfer screen and one line under it.
  (String, String) get transferWords {
    final sending = incomingName == null;
    final peer = sessionPeer.name;
    final percent = '${transferTotal == 0 ? 100 : TransferMeter.progress(transferBytes, transferTotal)}%';
    final moved = tr('${shortSize(transferBytes, false)} z ${shortSize(transferTotal, false)}',
        '${shortSize(transferBytes, true)} of ${shortSize(transferTotal, true)}');
    return switch (transferPhase) {
      'preparing' => (tr('Przygotowuję\nplik', 'Preparing\nthe file'), tr('Liczę sumę kontrolną: $percent', 'Computing the checksum: $percent')),
      'offered' => (tr('Czekam\nna zgodę', 'Waiting for\napproval'), tr('Odbierz plik na: $peer', 'Accept the file on: $peer')),
      'sending' when paused => (tr('Pauza', 'Paused'), '$percent, ${tr('ruszy samo po 75 s', 'resumes by itself after 75 s')}'),
      'sending' || 'receiving' => (percent, moved),
      'awaiting' => (tr('Jeszcze\nchwila', 'Almost\nthere'), tr('Drugie urządzenie sprawdza i zapisuje plik.', 'The other device checks and saves the file.')),
      'incoming' => (tr('Pytanie\no plik', 'A file\nis offered'), shortSize(transferTotal, english)),
      // The kept part of an interrupted download is read again.
      'choosing' when !transferStatus.startsWith('Przychodzący') => (tr('Sprawdzam', 'Checking'), translate(transferStatus)),
      'choosing' when asksFolder => (tr('Wybierz\nfolder', 'Choose\na folder'), tr('Okno wyboru jest otwarte.', 'The dialog is open.')),
      'choosing' => (tr('Zaczynam', 'Starting'), shortSize(transferTotal, english)),
      'saving' || 'confirming' => (tr('Zapisuję', 'Saving'), tr('Sprawdzam sumę SHA-256 i zapisuję plik.', 'Checking SHA-256 and saving the file.')),
      'done' when !sending => (tr('Odebrane!', 'Received!'), savedWhere),
      'done' when batchSent < batchCount => (tr('Kolejka\nczeka', 'Queue\nwaiting'),
        tr('Wysłane: $batchSent z $batchCount', 'Sent: $batchSent of $batchCount')),
      'done' => (tr('Wysłane!', 'Sent!'), tr('Zapisane na: $peer', 'Saved on: $peer')),
      _ => ('', translate(transferStatus)),
    };
  }

  Widget transferScreen() {
    final peer = sessionPeer;
    final phase = transferPhase;
    final sending = incomingName == null;
    final done = phase == 'done';
    final older = done && !canContinue && connection != null;
    final moving = phase == 'sending' || phase == 'receiving';
    final wasPaused = paused;
    final level = transferLevel;
    final (title, detail) = transferWords;
    final count = sending ? batchCount : incomingCount;
    final position = sending ? min(done ? batchSent : batchSent + 1, batchCount) : incomingIndex;
    final name = incomingName ?? outgoingName ?? '';
    final more = sending && done && batchSent < batchCount;
    final stats = moving && !paused ? liveStats : done ? finalStats : '';
    // The header sits on the dark field until the colour reaches it.
    final reached = level > .92;
    final saved = savedAction;
    final stoppable = !done && phase != 'saving' && phase != 'confirming' && phase != 'choosing';
    return LayoutBuilder(builder: (context, box) {
      final wide = isWide(box);
      final gap = tileGap(wide);
      final stop = ActionTile(key: const ValueKey('transfer-stop'), glyph: Glyph.close, big: wide,
        label: phase == 'awaiting' ? tr('Rozłącz', 'Disconnect') : tr('Zatrzymaj', 'Stop'),
        onPressed: stoppable ? () => stopTransfer(phase) : null);
      final add = !sending ? null : ActionTile(key: const ValueKey('transfer-more'), glyph: Glyph.plus, color: brandOrange,
        big: wide, label: tr('Dorzuć', 'Add more'), onPressed: pickerBusy ? null : () => unawaited(addMore()));
      return TileScreen(
        across: true,
        main: dropZone(session: true, child: Semantics(container: true, label: title.replaceAll('\n', ' '), child: LevelTile(
          key: const ValueKey('transfer'),
          level: level, tone: peer.tone, radius: wide ? 40 : 32, wing: wide ? 420 : 250,
          padding: wide ? const EdgeInsets.fromLTRB(36, 20, 36, 34) : const EdgeInsets.fromLTRB(24, 16, 24, 26),
          outline: dragging && (sending || done) ? brandOrange : null,
          rise: Duration(milliseconds: animate ? 180 : 0),
          top: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Row(children: [
              RoundButton(Glyph.back, key: const ValueKey('back'), label: tr('Wróć', 'Back'),
                fill: reached ? peer.tone.shade : Color.lerp(peer.tone.deep, tilePaper, .14),
                ink: reached ? tileInk : tilePaper, onPressed: goBack),
              const SizedBox(width: 12),
              Expanded(child: Text(sending ? tr('Do: ${peer.name}', 'To: ${peer.name}') : tr('Od: ${peer.name}', 'From: ${peer.name}'),
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w500, color: reached ? tileInk : tilePaper))),
              if (phase == 'sending') RoundButton(paused ? Glyph.play : Glyph.pause,
                key: const ValueKey('transfer-pause'), label: paused ? tr('Wznów', 'Resume') : tr('Wstrzymaj', 'Pause'),
                fill: reached ? peer.tone.shade : Color.lerp(peer.tone.deep, tilePaper, .14),
                ink: reached ? tileInk : tilePaper, onPressed: () => togglePause(wasPaused)),
            ])),
            // Received and saved, never before that. Up here, because the words
            // of this tile are all painted in one colour.
            if (done && !sending && fileKind(name) == FileKind.image && lastSavedPath != null) Padding(
              padding: const EdgeInsets.only(left: 12),
              child: FilePicture(name, path: lastSavedPath, size: wide ? 120 : 84, large: true)),
          ]),
          child: LayoutBuilder(builder: (context, tile) {
            final words = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const SizedBox(height: 52), // the buttons above
              Expanded(child: Align(alignment: Alignment.bottomLeft, child: BigTitle(title,
                size: moving && !paused ? (wide ? 210 : 132) : (wide ? 124 : 68)))),
              const SizedBox(height: 10),
              // At the bottom, and never more than half of the tile.
              ConstrainedBox(constraints: BoxConstraints(maxHeight: tile.maxHeight * .5), child: SingleChildScrollView(
                primary: false, physics: const NeverScrollableScrollPhysics(), child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (name.isNotEmpty) Text(name, maxLines: 2, overflow: TextOverflow.ellipsis,
                      textDirection: TextDirection.ltr, style: displayStyle(wide ? 34 : 25)),
                    const SizedBox(height: 4),
                    Text([
                        detail,
                        if (count > 1) tr('plik $position z $count', 'file $position of $count'),
                        if (following.isNotEmpty) tr('potem ${filesWord(following.length, false)}', 'then ${filesWord(following.length, true)}'),
                      ].join(', '), maxLines: 2, overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: wide ? 19 : 15.5, height: 1.4, fontWeight: FontWeight.w500)),
                    if (stats.isNotEmpty) Text(stats, maxLines: 2, overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: wide ? 17 : 14.5, height: 1.4)),
                  ]))),
            ]);
            final steps = wide && tile.maxHeight >= 360 ? _fileSteps() : null;
            if (steps == null) return words;
            return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(flex: 5, child: SizedBox(height: tile.maxHeight, child: words)),
              const SizedBox(width: 48),
              Expanded(flex: 3, child: steps),
            ]);
          }),
        ))),
        notes: [
          if (sending && !done && batchSent + 1 < batchCount) PanelTile(
            padding: const EdgeInsets.fromLTRB(20, 4, 12, 4),
            child: SwitchListTile(contentPadding: EdgeInsets.zero, value: pauseAfter,
              title: Text(tr('Pauza po tym pliku', 'Pause after this file')),
              onChanged: (value) => update(() => pauseAfter = value))),
          if (waitingForQueue) PanelTile(padding: const EdgeInsets.fromLTRB(20, 14, 12, 8), child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Czekam na kolejny plik z listy. Po 2 minutach zapytam ponownie.',
                'Waiting for the next listed file. After 2 minutes, approval will be requested again.')),
              TextButton(onPressed: () { if (waitingForQueue) update(forgetQueue); },
                child: Text(tr('Pytaj osobno', 'Ask each time'))),
            ])),
          if (older) PanelTile(child: Text(tr('Drugie urządzenie ma starszą wersję: jeden plik na połączenie. Połącz się ponownie, aby wysłać resztę.',
            'The other device has an older version: one file per connection. Connect again to send the rest.'))),
        ],
        answers: [
          if (more && canContinue) ActionTile(key: const ValueKey('transfer-continue'), big: true, color: brandOrange, glyph: Glyph.play,
            label: tr('Wyślij dalej', 'Send the rest'), onPressed: continueQueue)
          else if (done) ActionTile(key: const ValueKey('transfer-done'), big: true, color: brandOrange, glyph: Glyph.check,
            label: older ? tr('Zakończ', 'Finish') : tr('Gotowe', 'Done'), onPressed: finishTransfer),
          if (done && !sending && saved != null) ActionTile(key: const ValueKey('open-saved'), glyph: saved.$2,
            label: saved.$1, onPressed: saved.$3),
          if (!done && wide) ...[stop, if (add != null) add]
          else if (!done) Row(children: [
            Expanded(child: stop),
            if (add != null) ...[SizedBox(width: gap), Expanded(child: add)],
          ]),
        ],
      );
    });
  }

  // The files of this transfer in their order, next to the big number in a
  // wide window: sent, on its way, waiting.
  Widget? _fileSteps() {
    final received = incomingName != null;
    final names = received ? [for (final row in consent?.rows ?? const <(String, int)>[]) row.$1]
        : [for (final file in batch) file.name];
    if (names.length < 2) return null;
    final past = received && transferPhase != 'done' ? incomingIndex - 1 : received ? incomingIndex : batchSent;
    const room = 7;
    final first = max(0, min(past - 2, names.length - room));
    final hidden = names.length - first - room;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      for (var i = first; i < names.length && i < first + room; i++) Padding(
        padding: const EdgeInsets.only(top: 8), child: Row(children: [
          SizedBox(width: 32, child: i > past ? null : Align(alignment: Alignment.centerLeft, child: LineIcon(
            i < past ? Glyph.check : received ? Glyph.received : Glyph.sent, size: 20))),
          Expanded(child: Text(names[i], maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr,
            style: TextStyle(fontSize: 17, height: 1.3, fontWeight: i == past ? FontWeight.w700 : FontWeight.w400))),
        ])),
      if (hidden > 0) Padding(padding: const EdgeInsets.only(left: 32, top: 8), child: Text(
        tr('i jeszcze $hidden', 'and $hidden more'), style: const TextStyle(fontSize: 17, height: 1.3))),
    ]);
  }

  // Only the transfer the user saw: a tap can arrive after it changed.
  void stopTransfer(String seen) {
    if (connection == null || !verified || transferPhase != seen || seen == 'idle' || seen == 'done') return;
    cancelWith(incomingName != null ? 'Anulowano odbiór pliku'
        : seen == 'awaiting' ? 'Nie otrzymano potwierdzenia zapisu' : 'Anulowano transfer i rozłączono');
  }

  void continueQueue() {
    if (transferPhase != 'done' || !canContinue || batchSent >= batchCount) return;
    update(() {
      pauseAfter = false;
      clearTransfer(continuing: true);
    });
    unawaited(offerNext());
  }

  // ----------------------------------------------------- The code to compare

  Widget codeScreen() {
    final peer = sessionPeer;
    final code = verificationCode ?? '';
    final owner = approval;
    final waiting = localApproved || approvalSending;
    final address = linkedAddress ?? '';
    final groups = [for (var i = 0; i + 4 <= code.length; i += 4) code.substring(i, i + 4)];
    bool current() => mounted && identical(approval, owner) && !verified && verificationCode == code;
    Widget cell(String text, {required bool wide, required bool low}) => Expanded(child: Container(
      height: low ? 62 : wide ? 104 : 78, alignment: Alignment.center, padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(color: tilePaper, borderRadius: BorderRadius.circular(22)),
      child: OneLine(text, alignment: Alignment.center,
        style: displayStyle(wide && !low ? 46 : 36).copyWith(letterSpacing: 1.5))));
    return LayoutBuilder(builder: (context, box) {
      final wide = isWide(box);
      // A phone on its side or a small window: the code has to stay in sight.
      final low = box.maxHeight < (wide ? 480 : 620);
      // A known name with another key: disconnecting is the large answer
      // and comes first.
      final careful = identityWarning && !waiting;
      final same = ActionTile(key: const ValueKey('code-same'), big: !careful, color: careful ? null : brandOrange,
        glyph: waiting ? Glyph.clock : Glyph.check,
        label: waiting ? tr('Czekam na drugie urządzenie', 'Waiting for the other device') : tr('Tak, taki sam', 'Yes, the same'),
        onPressed: waiting ? null : () {
          final approve = approveSession;
          if (current() && approve != null && !localApproved && !approvalSending) unawaited(approve());
        });
      final differs = ActionTile(key: const ValueKey('code-differs'), big: careful, color: careful ? riskRed : null, glyph: Glyph.close,
        label: waiting ? tr('Rozłącz', 'Disconnect') : tr('Różni się, rozłącz', 'It differs, disconnect'),
        onPressed: () {
          if (current()) disconnectConnection(reason: waiting ? 'Rozłączono' : 'Połączenie odrzucone');
        });
      return TileScreen(
        main: TileBox(key: const ValueKey('code'), color: peer.tone.tile, radius: wide ? 40 : 32,
          padding: EdgeInsets.fromLTRB(wide ? 36 : 22, low ? 14 : 20, wide ? 36 : 22, low ? 14 : wide ? 32 : 20),
          child: ScrollFill(fromEnd: true, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _questionHeader(peer, address, Text('$secondsLeft s', style: displayStyle(18))),
            SizedBox(height: low ? 6 : 14),
            const Spacer(),
            Align(alignment: Alignment.bottomLeft, child: low
                ? BigTitle(tr('Ten sam kod?', 'The same code?'), size: 40)
                : BigTitle(tr('Ten sam\nkod?', 'The same\ncode?'), size: wide ? 92 : 54)),
            SizedBox(height: low ? 6 : wide ? 16 : 10),
            Text(tr('Spójrz na drugie urządzenie. Wszystkie 16 znaków musi być identyczne.',
                'Look at the other device. All 16 characters must be identical.'),
              style: TextStyle(fontSize: low ? 15 : wide ? 19 : 16, height: 1.4, fontWeight: FontWeight.w500)),
            SizedBox(height: low ? 10 : wide ? 20 : 14),
            Semantics(label: code.split('').join(' '), excludeSemantics: true, child: Column(children: [
              for (var i = 0; i + 1 < groups.length; i += 2) ...[
                if (i > 0) const SizedBox(height: 8),
                Row(children: [cell(groups[i], wide: wide, low: low), const SizedBox(width: 8),
                  cell(groups[i + 1], wide: wide, low: low)]),
              ],
            ])),
            SizedBox(height: low ? 8 : 12),
            Row(children: [
              Expanded(child: _approvalMark(thisDevice, localApproved)),
              const SizedBox(width: 8),
              Expanded(child: _approvalMark(tr('Drugie urządzenie', 'Other device'), remoteApproved)),
            ]),
          ]))),
        notes: [
          if (peerIdentity != null) TrustNotice(english: english, trusted: peerTrusted, warning: identityWarning,
            fingerprint: peerIdentity?.fingerprint, remember: trustOnApprove,
            chosen: peer.name, knownAs: peerTrusted ? null : trust.find(peerIdentity!.key)?.name,
            onRemember: (value) => update(() => trustOnApprove = value)),
        ],
        answers: careful ? [differs, same] : [same, differs],
      );
    });
  }

  Widget _questionHeader(PeerLook peer, String detail, [Widget? trailing]) => Row(children: [
    LineIcon(peer.glyph, size: 34, weight: 1.8),
    const SizedBox(width: 12),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(peer.name, maxLines: 1, overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
      Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
    ])),
    if (trailing != null) ...[const SizedBox(width: 8), trailing],
  ]);

  Widget _approvalMark(String label, bool yes) => Semantics(
    label: '$label, ${yes ? tr('potwierdzono', 'confirmed') : tr('czeka', 'waiting')}', excludeSemantics: true,
    child: Row(children: [
      Icon(yes ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, color: tileInk, size: 20),
      const SizedBox(width: 6),
      Expanded(child: OneLine(label, style: TextStyle(fontSize: 14.5, color: tileInk,
        fontWeight: yes ? FontWeight.w700 : FontWeight.w500))),
    ]));

  // ----------------------------------------------------------------- Offer

  Widget offerScreen() {
    final peer = sessionPeer;
    final serial = offerSerial;
    final name = incomingName ?? '';
    final list = List.of(manifest);
    final total = list.fold<int>(0, (sum, item) => sum + item.$2);
    final together = list.length > 1 && canApproveTogether(list);
    bool current() => mounted && serial == offerSerial && transferPhase == 'incoming';
    final title = list.length > 1
        ? tr('Leci do Ciebie\n${filesWord(list.length, false)}', '${filesWord(list.length, true)}\non the way')
        : incomingCount > 1 && incomingIndex > 1 ? tr('Leci\nkolejny plik', 'The next file\nis on its way')
        : tr('Leci do\nCiebie plik', 'A file is\non its way');
    return LayoutBuilder(builder: (context, box) {
      final wide = isWide(box);
      return TileScreen(
        // A file that can run code does not get the large "yes".
        tall: reviewExtension(name) == null ? 0 : 1,
        main: TileBox(key: const ValueKey('offer'), color: peer.tone.tile, radius: wide ? 40 : 32,
          padding: EdgeInsets.fromLTRB(wide ? 36 : 22, 20, wide ? 36 : 22, wide ? 32 : 22),
          child: ScrollFill(fromEnd: true, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _questionHeader(peer, peerTrusted ? tr('Zaufane urządzenie', 'Trusted device') : tr('Kod potwierdzony', 'Code confirmed')),
            const SizedBox(height: 14),
            Expanded(child: GlyphArt(peer.glyph, color: peer.tone.shade, limit: wide ? 480 : 330, over: wide ? 86 : 60)),
            const SizedBox(height: 14),
            Align(alignment: Alignment.bottomLeft, child: BigTitle(title, size: wide ? 92 : 54)),
            SizedBox(height: wide ? 20 : 14),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              decoration: BoxDecoration(color: tilePaper, borderRadius: BorderRadius.circular(24)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (list.length > 1) ...[
                  for (final (i, item) in list.indexed) Padding(padding: const EdgeInsets.only(top: 6), child: Row(children: [
                    Expanded(child: Text('${i + 1}. ${item.$1}', textDirection: TextDirection.ltr, maxLines: 2,
                      overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w500, height: 1.3))),
                    const SizedBox(width: 10),
                    Text(shortSize(item.$2, english), style: const TextStyle(fontSize: 14)),
                  ])),
                  const SizedBox(height: 8),
                  Text(tr('Razem ${shortSize(total, false)}. $receiveWhere', 'Total ${shortSize(total, true)}. $receiveWhere'),
                    style: const TextStyle(fontSize: 14, height: 1.4)),
                ] else ...[
                  Row(children: [
                    FileBadge(name, size: 44),
                    const SizedBox(width: 12),
                    Expanded(child: Text(name, textDirection: TextDirection.ltr,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17, height: 1.3))),
                  ]),
                  const SizedBox(height: 6),
                  Text([fileTypeLabel(name, english), shortSize(transferTotal, english),
                      if (incomingCount > 1) tr('plik $incomingIndex z $incomingCount', 'file $incomingIndex of $incomingCount')].join(', '),
                    style: const TextStyle(fontSize: 14, height: 1.4)),
                  Text(receiveWhere, style: const TextStyle(fontSize: 14, height: 1.4)),
                ],
                receiptWarning(name),
              ])),
          ]))),
        notes: [
          if (together) PanelTile(padding: const EdgeInsets.fromLTRB(12, 4, 12, 4), child: CheckboxListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 6),
            controlAffinity: ListTileControlAffinity.leading,
            value: acceptGroup,
            onChanged: (value) {
              if (current()) update(() => acceptGroup = value ?? false);
            },
            title: Text(tr('Odbierz wszystkie (${list.length})', 'Accept all (${list.length})'),
              style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(tr('Bez zaznaczenia zapytam o każdy plik osobno.', 'Otherwise you are asked about each file.')))),
        ],
        answers: [
          ActionTile(key: const ValueKey('offer-accept'), big: true, color: brandOrange, glyph: Glyph.received,
            label: receiptButton, onPressed: () {
              if (!current()) return;
              update(showTransfer);
              unawaited(answerOffer(true, serial: serial));
            }),
          ActionTile(key: const ValueKey('offer-decline'), glyph: Glyph.close, label: tr('Odrzuć', 'Decline'),
            onPressed: () {
              if (current()) unawaited(answerOffer(false, serial: serial));
            }),
        ],
      );
    });
  }

  // ----------------------------------------------------------------- Queue

  // A page with a title and a list: settings, the queue, the history.
  Widget listPage(String title, List<Widget> children, {String? subtitle, double gap = 14}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      pageHeader(title),
      Expanded(child: SingleChildScrollView(
        padding: const EdgeInsets.only(top: 6, bottom: 24),
        child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 820), child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (subtitle != null) Padding(padding: const EdgeInsets.fromLTRB(8, 0, 8, 16), child: Text(subtitle,
              style: TextStyle(color: Look.mode(light).muted, fontSize: 15.5, height: 1.4))),
            ...spaced(children, gap),
          ]))))),
    ]);

  Widget pageHeader(String title, {List<Widget> actions = const []}) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 820), child: Row(children: [
      RoundButton(Glyph.back, key: const ValueKey('back'), label: tr('Wróć', 'Back'), onPressed: goBack),
      const SizedBox(width: 14),
      Expanded(child: SizedBox(height: 44, child: BigTitle(title, size: 32, alignment: Alignment.centerLeft))),
      ...actions,
    ]))));

  Widget queuePage() {
    final free = !pickerBusy;
    final look = Look.mode(light);
    final rows = waitingFiles;
    final text = waitingText;
    return listPage(tr('Do wysłania', 'To send'), [
      if (rows.isEmpty && text == null) PanelTile(child: Text(tr('Lista jest pusta.', 'The list is empty.'),
        style: TextStyle(color: look.muted))),
      if (text != null) PanelTile(padding: const EdgeInsets.fromLTRB(20, 12, 12, 12), child: Row(children: [
        const LineIcon(Glyph.text, size: 26),
        const SizedBox(width: 14),
        Expanded(child: Text(text, maxLines: 3, overflow: TextOverflow.ellipsis)),
        RoundButton(Glyph.close, label: tr('Usuń tekst', 'Remove the text'), fill: look.inner, size: 44,
          onPressed: () => update(() => waitingText = null)),
      ])),
      if (rows.isNotEmpty) PanelTile(padding: const EdgeInsets.fromLTRB(20, 14, 12, 10), child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${filesWord(rows.length, english)}, ${shortSize(_bytesOf(rows), english)}', style: displayStyle(20)),
          const SizedBox(height: 4),
          for (final (index, file) in rows.indexed) FileRow(key: ObjectKey(file), name: file.name,
            // Enough to see what is there; a very long list keeps the icons.
            leading: index < 200 ? FilePicture(file.name, path: file.path, bytes: file.bytes) : null,
            detail: validTransferSize(file.size) && validTransferName(file.name)
                ? '${fileTypeLabel(file.name, english)}, ${shortSize(file.size, english)}'
                : tr('Tego pliku nie da się wysłać. Usuń go z listy.', 'This file cannot be sent. Remove it from the list.'),
            muted: validTransferSize(file.size) && validTransferName(file.name) ? null : look.bad,
            trailing: RoundButton(Glyph.close, label: tr('Usuń z listy', 'Remove from the list'), fill: look.inner, size: 44,
              onPressed: () => update(() {
                files.removeWhere((item) => identical(item, file));
                listTrimmed();
              }))),
        ])),
      Row(children: [
        Expanded(child: ActionTile(glyph: Glyph.plus, color: brandOrange, label: tr('Dodaj pliki', 'Add files'),
          onPressed: free ? _pickFiles : null)),
        const SizedBox(width: 10),
        Expanded(child: ActionTile(glyph: folderGlyph, label: folderWord, onPressed: free ? _pickFolder : null)),
      ]),
      if (rows.isNotEmpty) ActionTile(glyph: Glyph.close, label: tr('Wyczyść listę', 'Clear the list'),
        onPressed: () => update(_clearWaiting)),
    ], subtitle: tr('Pliki polecą po kolei do urządzeń, które wybierzesz na ekranie startowym.',
        'The files go one by one to the devices you choose on the start screen.'));
  }

  // --------------------------------------------------------------- Welcome

  Widget welcomeScreen() => TileScreen(
    main: TileBox(color: brandOrange, radius: 32, padding: const EdgeInsets.all(26),
      art: const [Positioned(right: -60, top: -40, child: WingArt(size: 380, color: orangeShade))],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Align(alignment: Alignment.topRight, child: Pill(english ? 'Polski' : 'English', onPressed: flipLanguage)),
        Expanded(child: Align(alignment: Alignment.bottomLeft,
          child: BigTitle(tr('Witaj\nwe Flit', 'Welcome\nto Flit'), size: 84))),
        const SizedBox(height: 12),
        Text(tr('Pliki prosto z urządzenia na urządzenie, bez chmury i kont.', 'Files straight from device to device, without cloud or accounts.'),
          style: const TextStyle(fontSize: 17, height: 1.4, fontWeight: FontWeight.w500)),
      ])),
    notes: [PanelTile(child: Text(tr('Połącz oba urządzenia z tą samą, zaufaną siecią Wi\u2011Fi. Widoczność pokazuje w niej nazwę i adres IP tego urządzenia. Zmienisz to w każdej chwili.',
      'Connect both devices to the same, trusted Wi\u2011Fi network. Visibility shows this device\'s name and IP address on it. You can change this at any time.'),
      style: const TextStyle(height: 1.45)))],
    answers: [
      ActionTile(key: const ValueKey('welcome-on'), big: true, color: deviceTones.first.tile, glyph: Glyph.check,
        label: tr('Włącz widoczność', 'Turn visibility on'), onPressed: () => finishWelcome(true)),
      ActionTile(key: const ValueKey('welcome-off'), label: tr('Na razie bez niej', 'Not for now'),
        onPressed: () => finishWelcome(false)),
    ],
  );

  // ---------------------------------------------------------------- Header

  // The logo, the visibility switch and the settings. On Windows it is the
  // title bar too: [buttons] are those of the window, and what is not a
  // button lets the window be dragged. [bare]: only the logo and [buttons].
  Widget startHeader({List<Widget> buttons = const [], bool bare = false, bool enabled = true}) {
    final on = socket != null;
    final locked = !enabled || starting || connecting || connection != null || delivering;
    return Row(children: [
      const SizedBox(width: 8),
      const IgnorePointer(child: BrandMark(34)),
      const SizedBox(width: 10),
      const IgnorePointer(child: BrandWord(22)),
      const SizedBox(width: 12),
      // In a very narrow window the switch alone says it.
      Expanded(child: bare ? const SizedBox.shrink() : IgnorePointer(child: LayoutBuilder(builder: (context, room) =>
        room.maxWidth < 64 ? const SizedBox.shrink() : Align(alignment: Alignment.centerRight, child: OneLine(
          delivering ? tr('Wysyłam', 'Sending') : connection != null && verified ? tr('Połączono', 'Connected')
              : !on ? tr('Niewidoczny', 'Hidden') : noNetwork ? tr('Brak sieci', 'No network') : tr('Widoczny', 'Visible'),
          alignment: Alignment.centerRight, style: const TextStyle(fontSize: 15)))))),
      if (!bare) ...[
        const SizedBox(width: 6),
        Semantics(label: tr('Widoczność w sieci', 'Visibility on the network'), child: Switch(
          key: const ValueKey('visible'), value: on, onChanged: locked ? null : setVisible)),
        const SizedBox(width: 4),
        RoundButton(Glyph.tune, key: const ValueKey('open-settings'), label: tr('Ustawienia', 'Settings'), size: 44,
          onPressed: enabled ? () => openPage('settings') : null),
      ],
      ...buttons,
    ]);
  }
}
