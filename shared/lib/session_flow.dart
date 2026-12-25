part of 'main.dart';

// The session handshake of both apps, one copy (MOST-Project/shared):
// key exchange (handshake.dart), identity and trusted devices (trust.dart),
// QR pairing, approval and the encrypted frame loop (secure_session.dart).
// It runs on the app's state; each app provides the same fields and
// methods, and [sessionReachedCode] for what differs between platforms.

// Handshake failures that count towards AttemptGuard (trust.dart).
const guardedFailures = {
  'Invalid public key', 'Invalid commitment', 'Invalid identity', 'Invalid approval',
  'QR mismatch', 'QR expired', 'Unverified transfer', 'Handshake timeout', 'Handshake frame too large',
};

// The socket of a session closes in the background, maybe after the next one
// to that device opened, and Flit refuses a second connection. So the device
// gets a moment to notice the end.
class EndedSessions {
  static const moment = Duration(milliseconds: 300);
  final _clock = Stopwatch()..start();
  final _ended = <String, Duration>{};

  void add(String? address) {
    if (address != null) _ended[address] = _clock.elapsed;
  }

  // How long ago the last session with [address] ended.
  Duration? since(String address) {
    final ended = _ended[address];
    return ended == null ? null : _clock.elapsed - ended;
  }

  // Before the next connection to [address].
  Future<void> noticed(String address) async {
    final since = this.since(address);
    if (since != null && since < moment) await Future<void>.delayed(moment - since);
  }
}

extension SessionFlow on MostHomeState {
  // Settings → Security → "New identity key": a new key, and no device is
  // trusted any more (trust.dart).
  Future<void> newIdentity() async {
    stopDelivery();
    if (connection != null) disconnectConnection(reason: 'Rozłączono: nowy klucz tożsamości');
    await identities.renew();
    await trust.restart(identities.trustKey);
    securityLog.add(SecurityLevel.ok, 'Utworzono nowy klucz tożsamości. Zaufane urządzenia zostały zapomniane.',
        'Created a new identity key. Trusted devices were forgotten.');
    update(() {});
  }

  // The end of every session. [parted]: a device that left once everything it
  // sent was saved here. The page that says so stays until it is put away or
  // something new begins (clearTransfer).
  void endSession([PeerLook? parted]) {
    if (parted == null) {
      clearTransfer();
    } else {
      transferTimer?.cancel();
      _keepAlive?.cancel();
      _keepAlive = null;
    }
    resetHandshake();
    partedFrom = parted;
    leaveSession();
    sendOnConnect = null;
    tapped = null;
    // The field first: closing ends the reading of this session at once, and
    // that must not look like the other side leaving.
    final link = connection;
    endedSessions.add(linkedAddress);
    connection = null;
    link?.destroy();
  }

  // New connections from an address that failed too often are refused.
  bool refusedAfterFailures(Socket client) {
    String address;
    try { address = client.remoteAddress.address; } catch (_) { address = '?'; }
    return connectionGuard.blockedFor(address, DateTime.now()) != null;
  }

  Future<void> runSessionHandshake(Socket client, bool initiator) async {
    bool active() => mounted && identical(connection, client);
    watchLink(client);
    // A reset is noticed by reading below; here it would be an unhandled error.
    client.done.ignore();
    final reader = StreamIterator<TransferFrame>(transferFrames(client));
    final session = approval;
    final peerAddress = () {
      try { return client.remoteAddress.address; } catch (_) { return '?'; }
    }();
    securityLog.add(SecurityLevel.info, initiator ? 'Łączenie z $peerAddress' : 'Połączenie przychodzące z $peerAddress',
        initiator ? 'Connecting to $peerAddress' : 'Incoming connection from $peerAddress');
    // Whether the other side said anything at all in this session.
    var answered = false;
    // [closed]: the other side ended a confirmed session, nothing broke.
    // [broken]: the link did. Neither changes anything about what was saved.
    void fail({String? reason, bool closed = false, bool broken = false}) {
      if (!active()) return;
      final left = closed || broken;
      final fallback = switch (transferPhase) {
        'confirming' => 'Zapisano plik, ale nie udało się potwierdzić odbioru',
        'awaiting' => 'Nie otrzymano potwierdzenia zapisu',
        'done' when left => 'Druga strona zakończyła sesję',
        'idle' when closed => 'Druga strona zakończyła sesję',
        'sending' || 'receiving' when peerResume && transferBytes >= resumeMinimumBytes &&
            (transferPhase == 'sending' || partials.enabled) =>
          'Połączenie zostało przerwane. Wyślij plik ponownie, aby dokończyć od miejsca przerwania.',
        // Flit closes a connection at once when it already has one.
        _ when initiator && !answered =>
          'Drugie urządzenie nie przyjęło połączenia. Może być połączone z innym. Rozłącz je tam albo spróbuj za chwilę.',
        _ => 'Połączenie zostało przerwane',
      };
      final saved = left && reason == null && !_cancelling && transferDone && lastIncoming && incomingName != null;
      // After our own cancel, the other side closing is expected.
      disconnectConnection(reason: _cancelling ? _cancelReason : reason ?? fallback, parted: saved ? sessionPeer : null);
    }
    void failFor(Object error) {
      if (active()) logSecurityFailure(error, peerAddress);
      // Someone who keeps failing the handshake is refused for a while.
      if (active() && !initiator && !verified && error is FormatException && guardedFailures.contains(error.message) &&
          connectionGuard.failed(peerAddress, DateTime.now())) {
        securityLog.add(SecurityLevel.blocked,
            'Zablokowano połączenia z $peerAddress na 10 minut po 5 nieudanych próbach',
            'Blocked connections from $peerAddress for 10 minutes after 5 failed attempts');
      }
      if (error is FileSystemException) {
        fail(reason: transferPhase == 'sending'
            ? 'Nie udało się odczytać pliku. Wybierz go ponownie.'
            : 'Błąd zapisu. Sprawdź uprawnienia i wolne miejsce w folderze.');
      } else if (error is FormatException) {
        // The connection ended in the middle of a frame.
        final broken = error.message == 'Incomplete frame';
        fail(broken: broken, reason: broken ? null : switch (error.message) {
          'Size changed' => 'Rozmiar pliku uległ zmianie. Wybierz go ponownie.',
          'Hash mismatch' => 'Niezgodna suma SHA-256. Plik nie został zapisany.',
          'Invalid public key' => 'Nieprawidłowy klucz urządzenia. Połączenie odrzucone.',
          'Invalid commitment' => 'Nieprawidłowy klucz urządzenia. Połączenie odrzucone.',
          'Invalid identity' => 'Nie udało się potwierdzić tożsamości urządzenia. Połączenie odrzucone.',
          'QR mismatch' => 'Klucz urządzenia nie zgadza się z kodem QR. Połączenie przerwane.',
          'QR expired' => 'Kod QR wygasł albo został już użyty. Pokaż go ponownie i zeskanuj jeszcze raz.',
          'Old peer' => 'Druga strona ma starszą wersję (dawniej MOST). Zaktualizuj aplikację na obu urządzeniach.',
          'Handshake timeout' => 'Druga strona nie odpowiedziała. Połącz ponownie.',
          'Invalid offer' || 'Invalid resume' => 'Niepoprawna nazwa, rozmiar lub suma kontrolna pliku',
          'Invalid or incomplete file' || 'Invalid chunk' => 'Niekompletne lub niepoprawne dane pliku',
          'Unverified transfer' => 'Transfer przed obustronną weryfikacją',
          _ => 'Niepoprawny komunikat protokołu',
        });
      } else {
        fail(broken: error is SocketException);
      }
    }
    _sessionError = failFor;
    handshakeClock.start();
    // Set when the code is known. Trusted devices and QR pairing approve
    // themselves right after it, so the question appears, and the user is
    // told, only if that did not happen: then there is a code to compare.
    int? codeShownAt;
    var confirmsItself = false;
    handshakeTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!checkDeadline(client)) return;
      final shownAt = codeShownAt;
      if (shownAt != null && !verified) {
        final waited = handshakeClock.elapsedMilliseconds - shownAt;
        if (codeHeld && waited >= (confirmsItself ? 750 : 200)) {
          hideMessage(); // of the session before: it would lie on the answers
          update(() => codeHeld = false);
        }
        if (waited >= 750) {
          codeShownAt = null;
          // Each app tells the user in its own way (Windows: a shell notice;
          // Android: a background notification for an incoming connection).
          sessionReachedCode(initiator);
        }
      }
      final remaining = max(0, 90 - handshakeClock.elapsed.inSeconds);
      if (remaining != secondsLeft) update(() => secondsLeft = remaining);
    });
    try {
      // Version 2 key exchange with a commitment (handshake.dart).
      Future<String?> nextHandshakeLine() async {
        if (!await reader.moveNext()) return null;
        answered = true;
        final frame = reader.current;
        if (frame.binary || frame.data.length > 512) throw const FormatException('Handshake frame too large');
        return frame.text;
      }
      final keys = await exchangeKeys(
        initiator: initiator,
        nextLine: nextHandshakeLine,
        sendLine: client.writeln,
        active: active,
      );
      if (keys == null || !active()) { fail(); return; }
      securityLog.add(SecurityLevel.ok, 'Uzgodniono klucze (protokół v3) z $peerAddress',
          'Keys agreed (protocol v3) with $peerAddress');
      final shared = keys.shared;
      final transcript = keys.transcript;
      final code = keys.code;
      // Approval and frame encryption (secure_session.dart).
      final secure = await SecureSession.start(keys, initiator: initiator);
      // Version 3: both devices prove their long-term identity (trust.dart).
      final peer = await exchangeIdentity(initiator: initiator, shared: shared, transcript: transcript,
        own: await identities.identity, nextLine: nextHandshakeLine, sendLine: client.writeln, active: active);
      if (peer == null || !active()) { fail(); return; }
      final checking = trust.ready;
      if (checking != null) await checking;
      if (!active()) return;
      final known = trust.find(peer.key);
      // For a device chosen from the list (several.dart), a trusted key is the
      // answer only if it belongs to that device beyond doubt. Any other has
      // its code compared.
      final chosen = _chosen, peerName = sessionPeerName(peerAddress);
      final taken = trust.impersonates(peerName, peer.key);
      peerIdentity = peer;
      peerTrusted = known != null && (chosen == null || _isChosen(chosen, peer.key));
      identityWarning = !peerTrusted && taken && known?.name.toLowerCase() != peerName.toLowerCase();
      if (identityWarning) {
        securityLog.add(SecurityLevel.warning,
            '„$peerName” ma inny klucz niż zaufane urządzenie o tej nazwie. Porównaj kod bardzo uważnie.',
            '“$peerName” has another key than the trusted device of that name. Compare the code very carefully.');
      }
      if (known != null && !peerTrusted) {
        if (taken) trustOnApprove = false; // that name stays with the other one
        securityLog.add(SecurityLevel.warning,
            'Klucz jest zaufany, ale to może być inne urządzenie niż wybrane „$peerName”. Porównaj kod.',
            'The key is trusted, but this may be another device than the chosen “$peerName”. Compare the code.');
      }
      // Pairing by QR: the scanned code named the key this device must see. A
      // QR code, scanned here or there, says nothing about a chosen device.
      final pairing = initiator && chosen == null ? _takePairing(peerAddress) : null;
      final viaQr = pairing != null && pairing.verifiable;
      if (viaQr) {
        if (base64Encode(pairing.key!) != peer.key) throw const FormatException('QR mismatch');
        trustOnApprove = true;
        securityLog.add(SecurityLevel.ok, 'Klucz urządzenia $peerAddress zgodny z zeskanowanym kodem QR',
            'The key of $peerAddress matches the scanned QR code');
      }
      if (!active()) return;
      approveSession = () async {
        if (!checkDeadline(client) || localApproved || approvalSending) return;
        update(session.begin);
        try {
          final line = await secure.approvalLine(qrToken: viaQr ? pairing.token : null);
          if (!checkDeadline(client)) return;
          client.writeln(line);
          await client.flush();
          if (!checkDeadline(client)) return;
          update(() { session.finish(true); finishApproval(); });
          // The other side was first: what waits for this session can go now.
          if (active() && verified && sendFrame != null) sessionReady();
        } catch (_) { fail(); }
      };
      update(() {
        verificationCode = code;
        codeHeld = true;
        connectionStatus = 'Porównaj kod na obu urządzeniach';
      });
      codeShownAt = handshakeClock.elapsedMilliseconds;
      if (peerTrusted || viaQr) {
        confirmsItself = true;
        // The other device proved the identity this device trusts, or the
        // key of the QR code this device scanned.
        if (known != null) {
          securityLog.add(SecurityLevel.ok, 'Rozpoznano zaufane urządzenie „${known.name}” (podpis zgodny)',
              'Recognised the trusted device “${known.name}” (signature valid)');
        }
        unawaited(approveSession!());
      }
      if (!await reader.moveNext() || !active()) { fail(); return; }
      final approved = await secure.readApproval(reader.current,
          qrTokens: chosen == null ? pairingTokens.valid(DateTime.now()) : const []);
      if (approved.viaQr) {
        // The other device scanned this device's QR code: it saw the screen.
        pairingTokens.consume(approved.qrToken!);
        trustOnApprove = true;
        confirmsItself = true;
        securityLog.add(SecurityLevel.ok, 'Urządzenie $peerAddress zeskanowało kod QR tego urządzenia (dowód HMAC zgodny)',
            'Device $peerAddress scanned this device\'s QR code (HMAC proof valid)');
        if (!localApproved && !approvalSending) unawaited(approveSession!());
      }
      if (!checkDeadline(client)) return;
      update(() {
        session.remote = true;
        securityLog.add(SecurityLevel.ok, 'Druga strona potwierdziła kod. Połączenie szyfrowane AES-256-GCM.',
            'The other device confirmed the code. Connection encrypted with AES-256-GCM.');
        connectionStatus = 'Druga strona zaakceptowała kod';
        finishApproval();
      });
      connectionGuard.succeeded(peerAddress);

      if (!active()) return;
      final writes = FrameQueue();
      Future<void> send(Map<String,dynamic> message) => writes.add(() async {
        if (!active() || !verified) throw const FormatException('Inactive session');
        final bytes = await secure.seal(message, binaryChunks: binaryChunks);
        if (!active()) throw const FormatException('Disconnected');
        client.add(bytes);
        await client.flush();
      });
      update(() => sendFrame = send);
      if (verified) sessionReady(); // else after the answer here (approveSession)
      while (await reader.moveNext()) {
        if (!active()) return;
        if (!await session.allowFrame() || !active() || !verified) {
          throw const FormatException('Unverified transfer');
        }
        final frame = reader.current;
        if (frame.binary && (!binaryChunks || transferPhase != 'receiving')) {
          throw const FormatException('Unexpected binary frame');
        }
        await handleTransfer(await secure.open(frame), client, send);
      }
      fail(closed: true);
    } catch (error) {
      failFor(error);
    } finally {
      await reader.cancel();
    }
  }

  // What the other device is called: as it stood on the list when it was
  // chosen there, else the one with that address.
  String sessionPeerName(String address) {
    final chosen = _chosen;
    if (chosen != null) return chosen.look.name;
    for (final peer in peers.values) {
      if (peer.$2 == address) return peer.$1;
    }
    return address;
  }

  // Both sides confirmed: the screen of the device follows a question that
  // was answered or the QR code that was scanned, but never interrupts
  // something else.
  void sessionConfirmed() {
    final asked = !codeHeld;
    codeHeld = false;
    sessionName = sessionPeer.name;
    if (!delivering && (asked || shownPage == 'link')) _enter('device');
  }

  // Text sharing (text_share.dart). A text never replaces one that is still
  // on screen, nor closes the composer: it waits for its turn.
  static const _maxWaitingTexts = 20;
  void receiveText(Object? raw, Socket client) {
    final text = receivedSharedText(raw);
    if (text == null) throw const FormatException('Invalid text');
    String address;
    try { address = client.remoteAddress.address; } catch (_) { address = '?'; }
    final from = sessionPeerName(address);
    final count = text.characters.length;
    if (textQueue.length >= _maxWaitingTexts) {
      securityLog.add(SecurityLevel.warning, 'Pominięto tekst od $from: $_maxWaitingTexts innych czeka na przeczytanie',
          'Skipped a text from $from: $_maxWaitingTexts others are waiting to be read');
      return;
    }
    securityLog.add(SecurityLevel.info, 'Odebrano tekst od $from (${lettersWord(count, false)})',
        'Received a text from $from (${lettersWord(count, true)})');
    if (composingText) error('Otrzymano tekst. Pokaże się po zamknięciu tego okna.');
    update(() {
      textQueue.add((text, from));
      if (!composingText && incomingText == null) _nextText();
    });
    // Many texts in a row give one notification, not a stream of them.
    final now = DateTime.now(), last = textNoticeAt;
    if (last == null || now.difference(last).abs() > const Duration(seconds: 3)) {
      textNoticeAt = now;
      tellAboutText();
    }
  }
  void _nextText() {
    if (textQueue.isEmpty) {
      incomingText = null;
      incomingTextFrom = '';
    } else {
      final (text, from) = textQueue.removeAt(0);
      incomingText = text;
      incomingTextFrom = from;
    }
  }
  void closeIncomingText() => update(_nextText);
  void closeComposer({bool discard = false}) => update(() {
    composingText = false;
    if (discard) textDraft = '';
    if (incomingText == null) _nextText();
  });
  // Back button, Escape or a click beside the window.
  void dismissText() => incomingText != null ? closeIncomingText() : closeComposer();
  Widget sharedTextWindow() {
    final text = incomingText;
    if (text != null) {
      return ReceivedTextCard(english: english,
        peerName: incomingTextFrom.isEmpty ? sessionPeer.name : incomingTextFrom, text: text, waiting: textQueue.length,
        onCopy: () => unawaited(copyIncomingText()), onClose: closeIncomingText);
    }
    final linked = verified && sendFrame != null && !delivering;
    return TextComposer(english: english, peerName: linked ? sessionPeer.name : null,
      draft: textDraft, onDraft: (value) => textDraft = value,
      onSend: linked ? sendText : keepText, onFile: sendTextFile, onClose: () => closeComposer(discard: true));
  }
  // Written before a device was chosen: it waits on the start screen, in
  // memory only, and goes to the device tapped next (sendWaiting).
  Future<bool> keepText(String text) async {
    putText(text);
    update(() => page = '');
    return true;
  }
  // A second text joins the one that waits, or goes as a file when both are
  // too long for one message.
  void putText(String text) {
    final waiting = waitingText;
    final joined = waiting == null || waiting == text ? text : '$waiting\n$text';
    if (fitsSharedText(joined)) {
      update(() => waitingText = joined);
    } else {
      addFiles([textAsFile(text, english: english)]);
    }
  }
  // Too long for one message: a .txt file goes the way of any other file,
  // so the recipient is asked first.
  Future<bool> sendTextFile(String text) async {
    Future<void> choose() async => addFiles([textAsFile(text, english: english)]);
    if (!verified || sendFrame == null || delivering) {
      await choose();
      update(showQueue);
    } else if (sendingNow) {
      unawaited(addMore(choose));
    } else if (transferBusy) {
      await choose();
      error('Dodano plik do kolejki');
    } else {
      unawaited(sendChosen(choose));
    }
    return true;
  }
  Future<bool> sendText(String text) async {
    final send = sendFrame;
    if (send == null || !verified || !fitsSharedText(text)) return false;
    try {
      await send({'type': 'text', 'text': text});
    } catch (_) {
      return false;
    }
    final count = text.characters.length;
    securityLog.add(SecurityLevel.info, 'Wysłano tekst (${lettersWord(count, false)}), zaszyfrowany AES-256-GCM',
        'Sent a text (${lettersWord(count, true)}), encrypted with AES-256-GCM');
    if (mounted && !delivering) error('Tekst wysłany');
    return true;
  }
  Future<void> copyIncomingText() async {
    final text = incomingText;
    if (text == null) return;
    try {
      await Clipboard.setData(ClipboardData(text: text));
      closeIncomingText();
      error('Skopiowano do schowka');
    } catch (_) {
      error('Nie udało się skopiować tekstu');
    }
  }

  // Pairing by QR (secure_session.dart): the code scanned for the next
  // connection, used once and only within 2 minutes, for the same address.
  void expectPairing(PairingCode code) {
    pendingPairing = code;
    _pairingAt = DateTime.now();
  }
  PairingCode? _takePairing(String address) {
    final code = pendingPairing, at = _pairingAt;
    pendingPairing = null;
    _pairingAt = null;
    if (code == null || at == null || code.address != address ||
        DateTime.now().difference(at) > const Duration(minutes: 2)) {
      return null;
    }
    return code;
  }
  // Text of this device's QR code for [address]: with the identity key and
  // a one-time token once the identity is loaded; shown again with a new
  // token once this one expires.
  String? pairingCodeFor(String address) {
    final key = identities.readyKey;
    if (key == null) return pairingQrText(address);
    final now = DateTime.now();
    final token = pairingTokens.current(now);
    // A timer from an earlier token only redraws sooner; the next one is
    // then set for the token on screen.
    _qrRefresh ??= Timer(pairingTokens.refreshIn(now) + const Duration(seconds: 1), () {
      _qrRefresh = null;
      update(() {});
    });
    return pairingQrText(address, key: key, token: token);
  }

  // After both sides confirmed the code: remember the device if asked to.
  void _rememberPeer() {
    final peer = peerIdentity;
    if (peer == null || !verified) return;
    if (peerTrusted || !trustOnApprove) {
      trust.touch(peer.key); // only a trusted one: the others are not on the list
      return;
    }
    String address;
    try { address = connection?.remoteAddress.address ?? ''; } catch (_) { address = ''; }
    final name = sessionPeerName(address);
    trust.remember(peer, name.isEmpty ? peer.fingerprint : name);
    peerTrusted = true;
    securityLog.add(SecurityLevel.ok, 'Zapamiętano zaufane urządzenie „$name” (${peer.fingerprint})',
        'Remembered the trusted device “$name” (${peer.fingerprint})');
  }

  // The 90-second limit for comparing the code.
  bool checkDeadline(Socket client) {
    if (!mounted || !identical(connection, client)) return false;
    if (!verified && handshakeClock.elapsedMilliseconds >= 90000) {
      disconnectConnection(reason: 'Czas weryfikacji minął · połącz ponownie');
      return false;
    }
    return true;
  }
}
