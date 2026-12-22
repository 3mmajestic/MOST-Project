part of 'main.dart';

// The same state owns the socket and the overlay. No route survives a reset
// and no delayed Navigator.pop can close the following request.
extension _SessionDialog on MostHomeState {
  // This phone and the other device, joined by the session state. Names
  // and models come from discovery and are only hints; the code decides.
  Widget devicePair(Socket client) {
    final address = client.remoteAddress.address;
    final match = peers.entries.where((e) => e.value.$2 == address).toList();
    final peerName = match.length == 1 ? match.single.value.$1 : tr('Drugie urządzenie', 'Other device');
    final peerPhone = match.length == 1 ? androidPeers[match.single.key] : null;
    final laptop = RegExp('laptop|notebook', caseSensitive: false).hasMatch(peerName);
    final good = light ? const Color(0xff216c49) : const Color(0xff77dbac);
    final linked = verified;
    final state = linked ? good : accent;
    Widget side(Widget art, String title, String subtitle) => Expanded(child: Column(children: [
      SizedBox(height: 64, child: Center(child: art)),
      const SizedBox(height: 6),
      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
      Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
        textDirection: TextDirection.ltr, style: TextStyle(color: muted, fontSize: 12)),
    ]));
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      side(const PhoneIcon(size: 62), savedName, tr('Ten telefon', 'This phone')),
      Padding(padding: const EdgeInsets.only(top: 20), child: SizedBox(width: 70, child: Column(children: [
        Row(children: [
          Expanded(child: Container(height: 2, color: state.withValues(alpha: .55))),
          Container(padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: state)),
            child: Icon(linked ? Icons.lock_outline : Icons.sync_alt, size: 15, color: state)),
          Expanded(child: Container(height: 2, color: state.withValues(alpha: .55))),
        ]),
        const SizedBox(height: 4),
        Text(linked ? tr('Szyfrowane', 'Encrypted') : tr('Weryfikacja', 'Verifying'),
          style: TextStyle(color: state, fontSize: 11, fontWeight: FontWeight.w600)),
      ]))),
      side(peerPhone != null ? const PhoneIcon(size: 62)
          : CustomPaint(size: const Size(80, 59), painter: _DevicePainter(laptop)),
        peerName, peerPhone == null || peerPhone.model.isEmpty ? address : '${peerPhone.model} · $address'),
    ]);
  }

  bool get _hasPrompt => connection != null && (!verified ||
      incomingName != null || (batch.isNotEmpty && transferPhase != 'idle'));

  Widget _withSessionDialog(Widget workspace) {
    final client = connection;
    final blocked = _hasPrompt;
    // The news sheet stays under every session prompt and waits for it.
    final texting = !blocked && (incomingText != null || composingText);
    final news = showNews && !blocked && !texting;
    final risk = riskPending;
    void closeText() => update(() {
      if (incomingText != null) {
        incomingText = null;
      } else {
        composingText = false;
      }
    });
    final covered = blocked || news || risk || texting;
    return PopScope(
      canPop: !covered,
      onPopInvokedWithResult: (popped, _) {
        if (popped) return;
        if (texting && !risk) {
          closeText();
        } else if (news) {
          closeNews();
        }
      },
      child: Stack(fit: StackFit.expand, children: [
        ExcludeFocus(excluding: covered, child: ExcludeSemantics(
          excluding: covered, child: IgnorePointer(ignoring: covered, child: workspace),
        )),
        if (texting) OverlayWindow(
          key: ValueKey(incomingText != null ? 'text-in' : 'text-out'),
          light: light, maxWidth: 560, onDismiss: closeText,
          child: _textWindow(client),
        ),
        if (news) _newsSheet(),
        if (blocked && client != null) ...[
          Positioned.fill(child: Veil(light: light)),
          SafeArea(child: FocusScope(
            autofocus: true,
            child: !verified ? _codeDialog(client) :
                incomingName != null ? _fileDialog(client) : _sendDialog(client),
          )),
        ],
        // Before anything else: the development-build warning.
        if (risk) RiskNotice(
          english: english, light: light, version: appVersion,
          onAccept: () async {
            update(() => riskPending = false);
            // Discovery waits for the warning to be accepted.
            if (autoDiscover && !welcome && socket == null && !booting) unawaited(startDiscovery());
            try {
              final prefs = await SharedPreferences.getInstance();
              await prefs.setString('riskAccepted', appVersion);
            } catch (_) {
              // Shown again at the next start.
            }
          },
          onQuit: () => unawaited(SystemNavigator.pop()),
        ),
      ]),
    );
  }

  Widget _textWindow(Socket? client) {
    String address;
    try { address = client?.remoteAddress.address ?? ''; } catch (_) { address = ''; }
    final name = address.isEmpty ? tr('drugie urządzenie', 'the other device') : sessionPeerName(address);
    final text = incomingText;
    if (text != null) {
      return ReceivedTextCard(english: english, light: light, accent: accent, peerName: name, text: text,
        onCopy: () => unawaited(copyIncomingText()), onClose: () => update(() => incomingText = null));
    }
    return TextComposer(english: english, light: light, accent: accent, peerName: name,
      onSend: sendText, onClose: () => update(() => composingText = false));
  }

  Widget _codeDialog(Socket client) {
    final owner = approval;
    final code = verificationCode;
    final approve = approveSession;
    final ready = code != null && approve != null;
    final waiting = localApproved || approvalSending;
    bool current() => mounted && identical(connection, client) &&
        identical(approval, owner) && !verified;
    return _Prompt(
      key: ObjectKey(owner),
      animate: motion,
      icon: Icons.verified_user_outlined,
      title: code == null ? tr('Łączenie…','Connecting…') : tr('Porównaj kody','Compare codes'),
      address: client.remoteAddress.address,
      header: devicePair(client),
      secondary: waiting ? tr('Rozłącz','Disconnect') : tr('Odrzuć','Decline'),
      onSecondary: () {
        if (current()) {
          disconnectConnection(reason: waiting ? 'Rozłączono' : 'Połączenie odrzucone');
        }
      },
      primary: !ready ? null : localApproved ? tr('Potwierdzono','Confirmed') : tr('Potwierdź','Confirm'),
      onPrimary: approve != null && code != null && !waiting ? () {
        if (current() && verificationCode == code && !localApproved && !approvalSending) {
          unawaited(approve());
        }
      } : null,
      content: [
        if (code != null) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 15),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14),
              border: Border.all(color: accent.withValues(alpha: .5))),
            child: FittedBox(fit: BoxFit.scaleDown, child: Text(
              [for (var i = 0; i < code.length; i += 4) code.substring(i, i + 4)].join(' '),
              semanticsLabel: code.split('').join(' '),
              textDirection: TextDirection.ltr,
              style: TextStyle(fontFamily: 'monospace', fontSize: 24,
                fontWeight: FontWeight.w700, color: accent),
            )),
          ),
          const SizedBox(height: 12),
          Text(tr('Porównaj wszystkie 16 znaków na obu ekranach. Jeśli choć jeden się różni, odrzuć połączenie.','Compare all 16 characters on both screens. Reject the connection if any differ.'),
            textAlign: TextAlign.center),
          const SizedBox(height: 14),
          Wrap(alignment: WrapAlignment.center, spacing: 16, runSpacing: 8, children: [
            _ApprovalMark(tr('Ten telefon','This phone'), localApproved),
            _ApprovalMark(tr('Drugie urządzenie','Other device'), remoteApproved),
          ]),
          if (peerIdentity != null) TrustNotice(
            english: english, light: light, trusted: peerTrusted, warning: identityWarning,
            fingerprint: peerIdentity?.fingerprint, remember: trustOnApprove,
            onRemember: (value) => update(() => trustOnApprove = value)),
          if (waiting || remoteApproved) ...[
            const SizedBox(height: 10),
            Text(approvalSending ? tr('Wysyłanie potwierdzenia…','Sending confirmation…') : localApproved
                ? tr('Czekam na potwierdzenie na drugim urządzeniu.','Waiting for the other device.')
                : tr('Drugie urządzenie potwierdziło kod.','The other device confirmed the code.'),
                textAlign: TextAlign.center, style: TextStyle(color: muted)),
          ],
        ] else
          Text(tr('Uzgadnianie kluczy…','Exchanging keys…'), textAlign: TextAlign.center),
        const SizedBox(height: 16),
        LinearProgressIndicator(value: secondsLeft / 90, backgroundColor: line,
            borderRadius: BorderRadius.circular(4)),
        const SizedBox(height: 6),
        Text(tr('Pozostało: $secondsLeft s','Time left: $secondsLeft s'), textAlign: TextAlign.center,
            style: TextStyle(color: muted, fontSize: 13)),
      ],
    );
  }

  Widget _transferSummary() {
    return Padding(padding: const EdgeInsets.only(top: 8), child: Text(
      finalStats,
      textAlign: TextAlign.center, style: TextStyle(color: muted, fontSize: 13)));
  }

  Widget _sendDialog(Socket client) {
    final items = batch;
    final phase = transferPhase;
    final cursor = position;
    final done = phase == 'done';
    // The transport advances the cursor as soon as the peer confirms the save.
    final index = done ? cursor - 1 : cursor;
    final file = items[index];
    final sending = phase == 'sending';
    final wasPaused = paused;
    final more = done && canContinue && cursor < items.length;
    final advancing = more && !pauseAfter;
    final title = switch (phase) {
      'preparing' => tr('Przygotowanie pliku','Preparing file'),
      'offered' => tr('Oczekiwanie na odbiorcę','Waiting for recipient'),
      'sending' => paused ? tr('Wysyłka wstrzymana','Sending paused') : tr('Wysyłanie pliku','Sending file'),
      'awaiting' => tr('Potwierdzanie zapisu','Confirming save'),
      _ => advancing ? tr('Kolejny plik…','Next file…') : more
          ? tr('Kolejka wstrzymana','Queue paused') : tr('Wysłano pomyślnie','Sent successfully'),
    };
    bool current() => mounted && identical(connection, client) && verified &&
        identical(batch, items) && position == cursor && transferPhase == phase;
    return _Prompt(
      key: ObjectKey(items),
      animate: motion,
      icon: done ? Icons.check_circle_outline : Icons.file_upload_outlined,
      title: title,
      address: client.remoteAddress.address,
      header: devicePair(client),
      primary: sending ? (paused ? tr('Wznów','Resume') : tr('Wstrzymaj','Pause'))
          : !done || advancing ? null
          : !canContinue ? tr('Zakończ sesję','End session')
          : more ? tr('Wznów kolejkę','Resume queue') : tr('Kolejny transfer','Next transfer'),
      onPrimary: () {
        if (!current()) return;
        if (sending) {
          if (paused == wasPaused) update(wasPaused ? resumeSending : pauseSending);
        } else if (done && !advancing) {
          if (!canContinue) {
            disconnectConnection();
          } else if (more) {
            update(() {
              pauseAfter = false;
              clearTransfer(continuing: true);
            });
            unawaited(offerNext());
          } else {
            update(() {
              clearTransfer();
              tab = 1;
              page = '';
            });
          }
        }
      },
      secondary: phase == 'awaiting' ? tr('Rozłącz','Disconnect') :
          !done ? tr('Anuluj','Cancel') :
          canContinue && !advancing ? tr('Rozłącz','Disconnect') : null,
      onSecondary: () {
        if (!current()) return;
        if (done) {
          disconnectConnection();
        } else {
          cancelWith(phase == 'awaiting'
              ? 'Nie otrzymano potwierdzenia zapisu' : 'Anulowano transfer i rozłączono');
        }
      },
      content: [
        Text([
          if (items.length > 1) '${tr("Plik","File")} ${index + 1} / ${items.length}',
          sizeLabel(file.size),
        ].join(' · '), textAlign: TextAlign.center,
          style: TextStyle(color: accent, fontSize: 16, fontWeight: FontWeight.w600)),
        const SizedBox(height: 10),
        Center(child: FileBadge(file.name, size: 48)),
        const SizedBox(height: 8),
        Text(file.name, textAlign: TextAlign.center, textDirection: TextDirection.ltr,
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
        Text(fileTypeLabel(file.name, english), textAlign: TextAlign.center, style: TextStyle(color: muted, fontSize: 13)),
        if (phase == 'preparing' || sending || phase == 'awaiting') ...[
          const SizedBox(height: 16),
          LinearProgressIndicator(
            value: transferTotal == 0 ? 1 : transferBytes / transferTotal,
            backgroundColor: line, borderRadius: BorderRadius.circular(4)),
          const SizedBox(height: 8),
          Text('${sizeLabel(transferBytes)} / ${sizeLabel(transferTotal)}', textAlign: TextAlign.center),
          if (sending && !paused) rates(),
          if (sending && paused)
            Text(tr('Automatyczne wznowienie po 75 s.','Resumes automatically after 75 s.'),
              textAlign: TextAlign.center, style: TextStyle(color: muted)),
        ],
        if (!done && cursor + 1 < items.length)
          toggle(tr('Pauza po tym pliku','Pause after this file'), pauseAfter, (value) {
            if (current()) update(() => pauseAfter = value);
          }),
        if (done) ...[
          const SizedBox(height: 14),
          Text(translate(transferStatus), textAlign: TextAlign.center, style: TextStyle(color: muted)),
          _transferSummary(),
          if (!repeat && files.isNotEmpty)
            Text(tr('Połącz ponownie, aby wysłać pozostałe pliki.','Reconnect to send remaining files.'),
              textAlign: TextAlign.center),
        ],
      ],
    );
  }

  Widget _fileDialog(Socket client) {
    final serial = offerSerial;
    final phase = transferPhase;
    final decision = phase == 'incoming';
    final done = phase == 'done';
    final receiving = phase == 'receiving';
    final pending = waitingForQueue;
    final filename = incomingName!;
    bool current() => mounted && identical(connection, client) && verified &&
        serial == offerSerial && phase == transferPhase;
    return _Prompt(
      key: ValueKey(serial),
      animate: motion,
      icon: done ? Icons.check_circle_outline : Icons.file_download_outlined,
      title: switch (phase) {
        'incoming' => tr('Odebrać plik?','Receive file?'),
        'choosing' => tr('Wybierz folder','Choose folder'),
        'receiving' => tr('Odbieranie pliku','Receiving file'),
        'saving' => tr('Zapisywanie pliku','Saving file'),
        'confirming' => tr('Potwierdzanie odbioru','Confirming receipt'),
        _ => tr('Plik zapisany','File saved'),
      },
      address: client.remoteAddress.address,
      header: devicePair(client),
      primary: decision ? receiptButton : done ? tr('Zakończ sesję','End session') :
          receiving ? tr('Odbieranie…','Receiving…') : null,
      onPrimary: receiving ? null : () {
        if (!current()) return;
        if (decision) unawaited(answerOffer(true));
        if (done) disconnectConnection();
      },
      secondary: decision ? tr('Odrzuć','Decline') : receiving ? tr('Anuluj odbiór','Cancel transfer') : pending ? tr('Pytaj osobno','Ask each time') : done && canContinue ? tr('Dalej','Continue') : null,
      onSecondary: () {
        if (!current()) return;
        if (pending) {
          update(forgetQueue);
          return;
        }
        if (done && canContinue) update(() => clearTransfer());
        if (decision) unawaited(answerOffer(false));
        if (receiving) cancelWith('Anulowano odbiór pliku');
      },
      content: [
        if (incomingCount > 1)
          Text('${tr("Plik","File")} $incomingIndex / $incomingCount',textAlign:TextAlign.center),
        Text(sizeLabel(transferTotal), textAlign: TextAlign.center,
          style: TextStyle(color: accent, fontSize: 16, fontWeight: FontWeight.w600)),
        const SizedBox(height: 10),
        Center(child: FileBadge(filename, size: 48)),
        const SizedBox(height: 8),
        Text(filename, textAlign: TextAlign.center, textDirection: TextDirection.ltr,
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
        Text(fileTypeLabel(filename, english), textAlign: TextAlign.center, style: TextStyle(color: muted, fontSize: 13)),
        const SizedBox(height: 14),
        if (decision) receiptWarning(filename),
        if (decision && manifest.isNotEmpty) ...[
          if (canApproveTogether(manifest)) CheckboxListTile(contentPadding: EdgeInsets.zero, value: acceptGroup,
            onChanged:(v){if(current()) update(()=>acceptGroup=v??false);},
            title:Text('${tr("Akceptuj wszystkie","Accept all")} · ${sizeLabel(manifest.fold<int>(0,(n,item)=>n+item.$2))}')),
          for (final (i, item) in manifest.indexed)
            Text('${i+1}. ${item.$1} · ${sizeLabel(item.$2)}', textDirection:TextDirection.ltr),
          const SizedBox(height:12),
        ],
        if (done) _transferSummary(),
        if (pending)
          Text(tr('Czekam na kolejny plik z listy. Po 2 minutach zapytam ponownie.',
            'Waiting for the next listed file. After 2 minutes, approval will be requested again.'),
            textAlign:TextAlign.center),
        if (receiving) ...[
          rates(),
          LinearProgressIndicator(value: transferTotal == 0 ? 0 : transferBytes / transferTotal,
            backgroundColor: line, borderRadius: BorderRadius.circular(4)),
          const SizedBox(height: 8),
          Text('${sizeLabel(transferBytes)} / ${sizeLabel(transferTotal)}', textAlign: TextAlign.center),
        ] else
          Text(switch (phase) {
            'incoming' => folderLabel.isNotEmpty
                ? '${tr("Zapis do","Save to")} $folderLabel' : androidTransfers
                ? tr('Po odebraniu pliku wybierzesz miejsce zapisu.','Choose where to save after receipt.')
                : tr('Po akceptacji wybierzesz folder zapisu.','Choose a folder after accepting.'),
            'choosing' => tr('Wskaż miejsce zapisu pliku.','Select a destination.'),
            'saving' => tr('Sprawdzam SHA-256 i czekam na zapis.','Verifying SHA-256 and waiting for storage.'),
            'confirming' => tr('Plik zapisany. Wysyłam potwierdzenie.','File saved. Sending confirmation.'),
            _ => tr('Suma SHA-256 jest zgodna. Wysłano potwierdzenie.','SHA-256 matches. Confirmation sent.'),
          }, textAlign: TextAlign.center, style: TextStyle(color: muted)),
      ],
    );
  }
}

class _ApprovalMark extends StatelessWidget {
  const _ApprovalMark(this.label, this.confirmed);
  final String label;
  final bool confirmed;

  @override
  Widget build(BuildContext context) {
    final color = confirmed ? const Color(0xff77dbac) : muted;
    return Semantics(label: '$label, ${confirmed ? "potwierdzono" : "oczekiwanie"}',
      excludeSemantics: true,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(confirmed ? Icons.check_circle : Icons.radio_button_unchecked, color: color, size: 17),
        const SizedBox(width: 6),
        Flexible(child: Text(label, style: TextStyle(color: color, fontSize: 13))),
      ]));
  }
}

class _Prompt extends StatelessWidget {
  const _Prompt({required super.key, required this.title, required this.icon, required this.animate,
    required this.address, required this.content, required this.primary,
    required this.secondary, required this.onPrimary, required this.onSecondary, this.header});
  final Widget? header;
  final bool animate;
  final IconData icon;
  final String title, address;
  final List<Widget> content;
  final String? primary, secondary;
  final VoidCallback? onPrimary, onSecondary;

  @override
  Widget build(BuildContext context) {
    const padding = EdgeInsets.symmetric(horizontal: 6, vertical: 12);
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(13));
    final compact = MediaQuery.sizeOf(context).height < 460;
    final colors = Theme.of(context).colorScheme;
    final success = icon == Icons.check_circle_outline;
    final tint = success
        ? (colors.brightness == Brightness.dark ? const Color(0xff77dbac) : const Color(0xff216c49))
        : colors.primary;
    final dialog = Dialog(
      alignment: Alignment.center,
      insetPadding: EdgeInsets.symmetric(horizontal: 16, vertical: compact ? 8 : 20),
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: Theme.of(context).colorScheme.outline)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 430),
        child: Semantics(scopesRoute: true, explicitChildNodes: true,
          child: Padding(key: const ValueKey('session-content'),
            padding: EdgeInsets.all(compact ? 12 : 18),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Flexible(child: SingleChildScrollView(primary: false,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (!compact && header != null) ...[header!, const SizedBox(height: 14)]
                  else if (!compact) ...[
                    Center(child: CircleAvatar(radius: 25, backgroundColor: tint.withValues(alpha: .13),
                      child: Icon(icon, size: 27, color: tint))),
                    const SizedBox(height: 12),
                  ],
                  Semantics(namesRoute: true, header: true,
                    child: Text(title, textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w700))),
                  if (header == null || compact) ...[
                    const SizedBox(height: 4),
                    Text('IP: $address', textAlign: TextAlign.center, textDirection: TextDirection.ltr,
                      style: TextStyle(fontSize: 14, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  ],
                  SizedBox(height: compact ? 8 : 16),
                  ...content,
                ]),
              )),
              if (primary != null || secondary != null) ...[
                SizedBox(height: compact ? 10 : 20),
                Row(children: [
                  if (secondary != null)
                    Expanded(child: OutlinedButton(onPressed: onSecondary,
                      style: OutlinedButton.styleFrom(shape: shape, padding: padding,
                        minimumSize: const Size(0, 50), foregroundColor: Theme.of(context).colorScheme.onSurface),
                      child: Text(secondary!, textAlign: TextAlign.center))),
                  if (secondary != null && primary != null) const SizedBox(width: 10),
                  if (primary != null)
                    Expanded(child: FilledButton(onPressed: onPrimary,
                      style: FilledButton.styleFrom(shape: shape, padding: padding,
                        minimumSize: const Size(0, 50), backgroundColor: const Color(0xffff9e65),
                        foregroundColor: const Color(0xff25160d)),
                      child: Text(primary!, textAlign: TextAlign.center))),
                ]),
              ],
            ]),
          ),
        ),
      ),
    );
    if (!animate || MediaQuery.disableAnimationsOf(context)) return dialog;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: .96, end: 1.0),
      duration: const Duration(milliseconds: 170),
      curve: Curves.easeOutCubic,
      builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
      child: dialog,
    );
  }
}
