part of 'main.dart';

extension _Transfers on MostHomeState {
  Widget discoverySwitch() {
    final enabled = socket != null;
    final label = enabled ? tr('Wykrywanie włączone', 'Discovery on') : tr('Wykrywanie wyłączone', 'Discovery off');
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.circle, size: 9, color: enabled ? good : muted),
      const SizedBox(width: 8),
      Flexible(child: Text(label, style: TextStyle(color: enabled ? good : muted, fontSize: 13))),
      const SizedBox(width: 5),
      Switch(value: enabled, onChanged: starting || connecting || connection != null ? null : changeDiscovery),
    ]);
  }

  Widget fileArea(bool compact) {
    final editable = transferPhase == 'idle';
    // AnimatedSwitcher can retain an outgoing list during an acknowledgement.
    final rows = List<PlatformFile>.of(files, growable: false);
    final zone = AnimatedContainer(
      duration: speed,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), gradient: RadialGradient(
        radius: .96,
        colors: [dragging ? tint : accent.withValues(alpha: .13), light ? const Color(0xfffffaf5) : const Color(0xff1b191a)],
      )),
      child: _Flow(animate: animate, child: Container(
        width: double.infinity, padding: EdgeInsets.symmetric(vertical: compact ? 15 : 26, horizontal: 18),
        child: Column(children: [
          if (!quick && files.isEmpty) ...[
            AnimatedScale(scale: dragging ? 1.12 : 1, duration: speed,
              child: CustomPaint(size: compact ? const Size(102, 88) : const Size(134, 115), painter: const _FolderPainter())),
            const SizedBox(height: 8),
            Text(tr('Przeciągnij pliki tutaj', 'Drop files here'), textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: compact ? 20 : 24, letterSpacing: -.55)),
          ],
          if (files.isNotEmpty) ...[
            Row(children: [
              Icon(Icons.queue_outlined, color: accent),
              const SizedBox(width: 8),
              Expanded(child: Text('${tr("Kolejka", "Queue")} · ${files.length}',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18))),
              Text(sizeLabel(files.fold<int>(0, (total, file) => total + file.size)),
                style: TextStyle(color: muted, fontWeight: FontWeight.w600)),
            ]),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: compact ? 210 : 330),
              child: ListView.builder(
                shrinkWrap: true, primary: false, itemCount: rows.length,
                itemBuilder: (_, i) {
                  final item = rows[i];
                  final invalid = !validTransferSize(item.size) ||
                      !validTransferName(item.name) || item.path == null;
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: FileBadge(item.name),
                    title: Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                    subtitle: Text(invalid ? '${i + 1} · ${sizeLabel(item.size)} · ${tr("Usuń z kolejki", "Remove from queue")}'
                        : '${i + 1} · ${fileTypeLabel(item.name, !polish)} · ${sizeLabel(item.size)}',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: invalid ? accent : muted)),
                    trailing: IconButton(tooltip: tr('Usuń z listy', 'Remove from selection'),
                      onPressed: editable ? () => update(() => files.remove(item)) : null,
                      icon: const Icon(Icons.close, size: 20)),
                  );
                },
              ),
            ),
          ],
          const SizedBox(height: 5),
          Text(tr('Pliki i foldery (jako ZIP) · wysyłane kolejno, szyfrowane',
              'Files and folders (as ZIP) · sent one at a time, encrypted'),
            textAlign: TextAlign.center, style: TextStyle(color: muted)),
          if (packing) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(),
            const SizedBox(height: 6),
            Text(tr('Pakowanie folderu do ZIP…', 'Packing the folder into a ZIP…'), style: TextStyle(color: muted)),
          ],
          if (editable) ...[
            const SizedBox(height: 18),
            Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 8, children: [
              FilledButton.icon(onPressed: picking || packing ? null : pick, icon: const Icon(Icons.add),
                label: Text(tr('Wybierz pliki', 'Choose files'))),
              OutlinedButton.icon(key: const ValueKey('pick-folder'),
                onPressed: picking || packing ? null : () => unawaited(_Folders(this).pickFolder()),
                icon: const Icon(Icons.folder_zip_outlined), label: Text(tr('Dodaj folder', 'Add folder'))),
              if (files.isNotEmpty) OutlinedButton(onPressed: () => update(files.clear),
                child: Text(tr('Wyczyść listę', 'Clear list'))),
            ]),
          ],
        ]),
      )),
    );
    if (!editable || quick || !live) return zone;
    return DropTarget(
      onDragEntered: (_) => update(() => dragging = true),
      onDragExited: (_) => update(() => dragging = false),
      onDragDone: drop,
      child: zone,
    );
  }

  Widget receiveArea() => _Interface(this).card(Column(children: [
    const CustomPaint(size: Size(124, 92), painter: _DevicePainter(false)),
    const SizedBox(height: 12),
    Text(savedName, textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
    const SizedBox(height: 8),
    if (addresses.isEmpty) Text(tr('Brak wykrytego adresu IPv4', 'No IPv4 address found')),
    for (final ip in addresses) ...[
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      Flexible(child: SelectableText(ip)),
      IconButton(tooltip: tr('Kopiuj adres IP', 'Copy IP address'),
        onPressed: () => _DesktopActions(this).copyAddress(ip), icon: const Icon(Icons.copy, size: 18)),
      if (socket != null && pairingQr(ip) != null) qrButton(ip),
      ]),
      if (socket != null && shownQr == ip && pairingCodeFor(ip) != null) qrPreview(pairingCodeFor(ip)!),
    ],
    const SizedBox(height: 8),
    Text(socket == null ? tr('Włącz wykrywanie, aby odbierać pliki.', 'Enable discovery to receive files.')
        : tr('Czekam na połączenie', 'Waiting for a connection'), style: TextStyle(color: muted)),
    TextButton.icon(onPressed: refreshNetwork, icon: const Icon(Icons.refresh), label: Text(tr('Odśwież adresy', 'Refresh addresses'))),
  ]));

  Widget deviceList() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    const SizedBox(height: 20),
    Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
      Text(tr('Urządzenia w pobliżu', 'Nearby devices'),
        style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700, letterSpacing: -.4)),
      TextButton.icon(onPressed: socket == null ? null : refreshDiscovery,
        icon: const Icon(Icons.refresh, size: 19), label: Text(tr('Odśwież', 'Refresh'))),
    ]),
    const SizedBox(height: 12),
    if (peers.isEmpty)
      _Interface(this).card(Text(socket == null
          ? tr('Włącz wykrywanie na obu urządzeniach w tej samej sieci.', 'Enable discovery on both devices on the same network.')
          : tr('Szukam urządzeń z uruchomionym MOST-em…', 'Looking for devices running MOST…'),
          textAlign: TextAlign.center, style: TextStyle(color: muted)))
    else
      LayoutBuilder(builder: (_, limits) {
        final width = limits.maxWidth >= 660 ? (limits.maxWidth - 16) / 2 : limits.maxWidth;
        return Wrap(spacing: 16, runSpacing: 12, children: [
          for (final peer in peers.entries) SizedBox(width: width,
            child: deviceCard(peer.key, peer.value.$1, peer.value.$2)),
        ]);
      }),
    const SizedBox(height: 10),
    Text(tr('Wykrycie urządzenia nie potwierdza jego tożsamości. Porównaj cały kod na obu ekranach.',
        'Discovery does not verify identity. Compare the entire code on both screens.'),
        style: TextStyle(color: muted, fontSize: 12)),
    if (socket != null && connectionServer == null) Text(translated(connectionStatus), style: TextStyle(color: accent)),
    if (socket == null && discoveryStatus != 'Wyłączone') Text(translated(discoveryStatus), style: TextStyle(color: accent)),
  ]);

  Widget deviceCard(String id, String label, String ip) {
    final highlighted = hoverPeer == id || selectedPeer == id;
    final phone = phones[id];
    final laptop = RegExp('laptop|notebook', caseSensitive: false).hasMatch(label);
    final tile = Material(
      color: highlighted ? tint : panel,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: highlighted ? accent : edge)),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          if (peers[id]?.$2 != ip || connecting || connection != null) return;
          update(() => selectedPeer = id);
          unawaited(connectPeer());
        },
        onHover: (over) => update(() => hoverPeer = over ? id : null),
        child: Padding(padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
          child: Row(children: [
            AnimatedScale(scale: highlighted ? 1.06 : 1, duration: speed,
              child: phone == null
                ? CustomPaint(size: const Size(82, 62), painter: _DevicePainter(laptop))
                : const PhoneIcon(size:58)),
            const SizedBox(width: 16),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 5),
              if (phone != null) Tooltip(message:phone.model.isEmpty ? 'Android' : phone.model,
                child:Text(phone.model.isEmpty ? 'Android' : phone.model,
                  maxLines:2, overflow:TextOverflow.ellipsis,
                  style:TextStyle(color:accent,fontWeight:FontWeight.w600,fontSize:14))),
              Text(ip, style: TextStyle(color: muted, fontSize: 14)),
              Text(tr('Niezweryfikowane', 'Unverified'), style: TextStyle(color: muted, fontSize: 12)),
            ])),
            Icon(Icons.chevron_right, color: muted),
          ])),
      ),
    );
    if (!quick || !live) return tile;
    return DropTarget(
      onDragEntered: (_) => update(() => hoverPeer = id),
      onDragExited: (_) => update(() => hoverPeer = null),
      onDragDone: (details) => _DesktopActions(this).quickDrop(id, details),
      child: tile,
    );
  }

  // Quick drop: a panel over the app with the nearby devices as drop
  // targets. The session that follows is verified like any other.
  // Quick drop: a dialog over the dimmed window, like the website demo. The
  // nearby devices are drop targets; the session that follows is verified
  // like any other.
  Widget quickPanel() {
    final linked = connection != null && verified;
    final dialog = Material(
    key: const ValueKey('quick'),
    color: panel,
    elevation: 16,
    shadowColor: Colors.black54,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24),
      side: BorderSide(color: linked && dragging ? accent : edge, width: linked && dragging ? 2 : 1)),
    clipBehavior: Clip.antiAlias,
    // The whole dialog scrolls when the window is short, nothing is cut off.
    child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(24, 18, 24, 22), child: Column(
      mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Align(alignment: Alignment.topRight, child: IconButton(
        key: const ValueKey('quick-close'),
        tooltip: tr('Zamknij szybki zrzut', 'Close quick drop'),
        onPressed: _DesktopActions(this).toggleQuick, icon: const Icon(Icons.close))),
      Icon(Icons.bolt_outlined, color: muted, size: 24),
      const SizedBox(height: 10),
      Text(tr('Szybki zrzut', 'Quick drop'), textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
      const SizedBox(height: 8),
      Text(linked
          ? tr('Upuść pliki w tym oknie, aby wysłać je do połączonego urządzenia.',
              'Drop files anywhere in this window to send them to the connected device.')
          : tr('Przeciągnij pliki z Eksploratora na urządzenie albo kliknij je, aby się połączyć. Z nowym urządzeniem porównasz potem kod na obu ekranach.',
              'Drag files from File Explorer onto a device, or click it to connect. With a new device, then compare the code on both screens.'),
        textAlign: TextAlign.center, style: TextStyle(color: linked && dragging ? accent : muted, height: 1.4,
          fontWeight: linked && dragging ? FontWeight.w700 : FontWeight.normal)),
      const SizedBox(height: 18),
      if (connection != null || connecting) ...[sessionCard(), const SizedBox(height: 14)],
      // While connected the files go to that device: no list to choose from.
      if (connection != null || connecting) const SizedBox.shrink()
      else if (socket == null) ...[
        Text(tr('Wykrywanie jest wyłączone.', 'Discovery is off.'), textAlign: TextAlign.center, style: TextStyle(color: accent)),
        Center(child: discoverySwitch()),
      ] else if (peers.isEmpty)
        Padding(padding: const EdgeInsets.symmetric(vertical: 18), child: Column(children: [
          SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: accent)),
          const SizedBox(height: 12),
          Text(tr('Szukam urządzeń z uruchomionym MOST-em…', 'Looking for devices running MOST…'),
            textAlign: TextAlign.center, style: TextStyle(color: muted)),
        ]))
      else Container(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: edge)),
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          for (final (index, peer) in peers.entries.indexed) ...[
            if (index > 0) Divider(height: 1, color: edge),
            quickRow(peer.key, peer.value.$1, peer.value.$2),
          ],
        ]),
      ),
      const SizedBox(height: 14),
      Text(tr('Wykrycie urządzenia nie potwierdza jego tożsamości. Porównaj cały kod na obu ekranach.',
          'Discovery does not verify identity. Compare the entire code on both screens.'),
        textAlign: TextAlign.center, style: TextStyle(color: muted, fontSize: 12)),
    ])),
  );
    // With a verified session the whole dialog takes the drop.
    if (!live || connection == null) return dialog;
    return DropTarget(
      onDragEntered: (_) => update(() => dragging = true),
      onDragExited: (_) => update(() => dragging = false),
      onDragDone: _DesktopActions(this).quickSend,
      child: dialog,
    );
  }

  // One device in the quick drop list: click to connect, or drop files on it.
  Widget quickRow(String id, String label, String ip) {
    final highlighted = hoverPeer == id || selectedPeer == id;
    final phone = phones[id];
    final laptop = RegExp('laptop|notebook', caseSensitive: false).hasMatch(label);
    final kind = phone != null
        ? (phone.model.isEmpty ? 'Android' : phone.model)
        : (laptop ? tr('Laptop', 'Laptop') : tr('Komputer', 'Computer'));
    final row = Material(
      color: highlighted ? tint : Colors.transparent,
      child: InkWell(
        key: ValueKey('quick-$id'),
        onTap: () {
          if (peers[id]?.$2 != ip || connecting || connection != null) return;
          update(() => selectedPeer = id);
          unawaited(connectPeer());
        },
        onHover: (over) => update(() => hoverPeer = over ? id : null),
        child: Padding(padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16), child: Row(children: [
          SizedBox(width: 92, child: Center(child: AnimatedScale(scale: highlighted ? 1.06 : 1, duration: speed,
            child: phone == null
              ? CustomPaint(size: const Size(82, 62), painter: _DevicePainter(laptop))
              : const PhoneIcon(size: 56)))),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 3),
            Text(kind, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: phone != null ? accent : muted, fontSize: 13, fontWeight: FontWeight.w600)),
            Text(ip, style: TextStyle(color: muted, fontSize: 13)),
          ])),
          Container(
            width: 34, height: 34,
            decoration: BoxDecoration(shape: BoxShape.circle, color: highlighted ? accent.withValues(alpha: .25) : edge),
            child: Icon(Icons.chevron_right, size: 20, color: highlighted ? accent : null)),
        ])),
      ),
    );
    // While connected the whole dialog is the drop target instead.
    if (!live || connection != null || connecting) return row;
    return DropTarget(
      onDragEntered: (_) => update(() => hoverPeer = id),
      onDragExited: (_) => update(() => hoverPeer = null),
      onDragDone: (details) => _DesktopActions(this).quickDrop(id, details),
      child: row,
    );
  }

  Widget indicator(String label, bool yes) => Row(mainAxisSize: MainAxisSize.min, children: [
    Icon(yes ? Icons.check_circle : Icons.radio_button_unchecked, color: yes ? good : muted, size: 19),
    const SizedBox(width: 6), Text(label),
  ]);

  // This computer and the other device, joined by the session state. The
  // peer's name and phone model come from discovery and are only hints.
  Widget devicePair() {
    final address = connection?.remoteAddress.address ?? '';
    final phone = hintForAddress(address);
    final match = peers.values.where((p) => p.$2 == address);
    final peerName = match.length == 1 ? match.single.$1 : tr('Drugie urządzenie', 'Other device');
    final linked = verified;
    Widget side(Widget art, String title, String subtitle) => Expanded(child: Column(children: [
      SizedBox(height: 74, child: Center(child: art)),
      const SizedBox(height: 8),
      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
        style: const TextStyle(fontWeight: FontWeight.w700)),
      Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
        style: TextStyle(color: muted, fontSize: 12.5)),
    ]));
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      side(const CustomPaint(size: Size(92, 68), painter: _DevicePainter(false)), savedName,
        tr('Ten komputer', 'This computer')),
      Padding(padding: const EdgeInsets.only(top: 22), child: SizedBox(width: 92, child: Column(children: [
        Row(children: [
          Expanded(child: Container(height: 2, color: (linked ? good : accent).withValues(alpha: .55))),
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(shape: BoxShape.circle, color: tint,
              border: Border.all(color: linked ? good : accent)),
            child: Icon(linked ? Icons.lock_outline : Icons.sync_alt, size: 16, color: linked ? good : accent)),
          Expanded(child: Container(height: 2, color: (linked ? good : accent).withValues(alpha: .55))),
        ]),
        const SizedBox(height: 6),
        Text(linked ? tr('Zaszyfrowane', 'Encrypted') : tr('Weryfikacja', 'Verifying'),
          style: TextStyle(color: linked ? good : accent, fontSize: 12, fontWeight: FontWeight.w600)),
      ]))),
      side(phone != null ? const PhoneIcon(size: 72)
          : const CustomPaint(size: Size(92, 68), painter: _DevicePainter(false)),
        peerName, phone == null ? address : (phone.model.isEmpty ? 'Android · $address' : '${phone.model} · $address')),
    ]);
  }

  Widget sessionPrompt() {
    final offer = verified;
    final serial = offerSerial;
    final code = verificationCode;
    final address = connection!.remoteAddress.address;
    return Padding(key: ValueKey(serial), padding: const EdgeInsets.symmetric(vertical: 12), child: _Interface(this).card(Column(children: [
      devicePair(),
      const SizedBox(height: 18),
      Text(offer ? tr('Odebrać plik?', 'Receive file?') : tr('Potwierdź połączenie', 'Verify connection'),
        textAlign: TextAlign.center, style: const TextStyle(fontSize: 25, fontWeight: FontWeight.bold)),
      if (hintForAddress(address) != null)
        Text(tr('Nazwa i model pochodzą z sieci; tożsamość potwierdza tylko kod.', 'Name and model come from the network; only the code confirms identity.'),
          textAlign: TextAlign.center, style: TextStyle(color: muted, fontSize: 12.5)),
      const SizedBox(height: 20),
      if (offer) ...[
        if (incomingCount > 1)
          Text('${tr("Plik", "File")} $incomingIndex / $incomingCount', style: TextStyle(color: accent)),
        FileBadge(incomingName ?? '', size: 52),
        const SizedBox(height: 10),
        SelectableText(incomingName ?? '', textDirection: TextDirection.ltr, textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        Text('${fileTypeLabel(incomingName ?? '', !polish)} · ${sizeLabel(transferTotal)}', style: TextStyle(color: muted)),
        const SizedBox(height: 14),
        if (transferPhase == 'incoming') receiptWarning(incomingName ?? ''),
        if (transferPhase == 'incoming' && manifest.isNotEmpty) ...[
          if (canApproveTogether(manifest)) CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: acceptGroup,
            onChanged: (value) {
              if (offerSerial == serial && transferPhase == 'incoming') {
                update(() => acceptGroup = value ?? false);
              }
            },
            title: Text('${tr("Akceptuj wszystkie", "Accept all")} · ${sizeLabel(manifest.fold<int>(0,(n,f)=>n+f.$2))}'),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 128),
            child: SingleChildScrollView(primary:false, child:Column(
              crossAxisAlignment:CrossAxisAlignment.stretch,
              children: [
                for (final (i,item) in manifest.indexed)
                  Text('${i+1}. ${item.$1} · ${sizeLabel(item.$2)}', textDirection:TextDirection.ltr),
              ],
            )),
          ),
          const SizedBox(height:12),
        ],
        Text(downloadDir.isEmpty ? tr('Po akceptacji wybierzesz folder.', 'Choose a folder after accepting.')
            : tr('Folder: ', 'Folder: ') + downloadDir, textAlign: TextAlign.center),
        const SizedBox(height: 18),
        if (transferPhase == 'incoming')
          Wrap(alignment: WrapAlignment.center, spacing: 12, runSpacing: 10, children: [
            OutlinedButton(onPressed: () => answerOffer(false, serial: serial), child: Text(tr('Odrzuć plik', 'Decline file'))),
            FilledButton(onPressed: () => answerOffer(true, serial: serial), child: Text(receiptButton)),
          ])
        else Text(tr('Wybieranie folderu…', 'Selecting folder…')),
      ] else ...[
        Text(translated(connectionStatus), textAlign: TextAlign.center),
        if (code != null) ...[
          const SizedBox(height: 14),
          Container(width: double.infinity, alignment: Alignment.center, padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 10),
            decoration: BoxDecoration(color: bg, border: Border.all(color: accent.withValues(alpha: .5)),
              borderRadius: BorderRadius.circular(14)),
            child: SelectableText([for (int i = 0; i < code.length; i += 4) code.substring(i, i + 4)].join(' '),
              textAlign: TextAlign.center, style: TextStyle(color: accent, fontSize: 24, fontWeight: FontWeight.w700, fontFamily: 'monospace'))),
          const SizedBox(height: 14),
          Text(tr('Porównaj wszystkie 16 znaków na obu ekranach. Jeśli kody się różnią, odrzuć połączenie.',
              'Compare all 16 characters on both screens. Reject the connection if the codes differ.'),
            textAlign: TextAlign.center, style: TextStyle(color: muted)),
          const SizedBox(height: 16),
          Wrap(alignment: WrapAlignment.center, spacing: 16, runSpacing: 10, children: [
            indicator(tr('To urządzenie', 'This device'), localApproved),
            indicator(tr('Drugie urządzenie', 'Other device'), remoteApproved),
          ]),
          if (peerIdentity != null) TrustNotice(
            english: !polish, light: light, trusted: peerTrusted, warning: identityWarning,
            fingerprint: peerIdentity?.fingerprint, remember: trustOnApprove,
            onRemember: (value) => update(() => trustOnApprove = value)),
        ],
        const SizedBox(height: 20),
        LinearProgressIndicator(value: secondsLeft / 90, borderRadius: BorderRadius.circular(6)),
        const SizedBox(height: 8),
        Text('${tr("Pozostało", "Time left")} · $secondsLeft s'),
        const SizedBox(height: 18),
        Wrap(alignment: WrapAlignment.center, spacing: 12, runSpacing: 10, children: [
          OutlinedButton(onPressed: disconnectConnection, child: Text(tr('Odrzuć', 'Reject'))),
          if (code != null && !localApproved)
            FilledButton.icon(onPressed: approvalSending ? null : approveSession, icon: const Icon(Icons.check),
              label: Text(tr('Kody są identyczne', 'Codes match'))),
        ]),
      ],
    ])));
  }

  Widget sessionCard() {
    final active = transferPhase != 'idle';
    final ready = verified && sendFrame != null && files.isNotEmpty && !active && tab == 1 && !picking;
    final done = transferPhase == 'done';
    final position = done ? batchSent : batchSent + 1;
    final cancellable = active && !done && transferPhase != 'confirming' && transferPhase != 'saving';
    final filename = incomingName ?? outgoingName ?? (files.length == 1 ? files.single.name : '');
    return _Interface(this).card(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (connection != null) ...[devicePair(), const SizedBox(height: 14)],
      Row(children: [
        Icon(verified ? Icons.verified_user_outlined : Icons.link, color: verified ? good : accent),
        const SizedBox(width: 10),
        Expanded(child: Text(translated(connectionStatus), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17))),
      ]),
      if (connection != null) ...[
        if (verified && verificationCode != null)
          SelectableText([for (var i = 0; i < verificationCode!.length; i += 4)
            verificationCode!.substring(i, i + 4)].join(' '), style: TextStyle(color: good, letterSpacing: 1.2)),
        if (batchCount > 1) ...[
          const SizedBox(height: 12),
          Text('${tr("Plik", "File")} $position / $batchCount  ·  ${tr("Potwierdzone", "Confirmed")} $batchSent',
            style: TextStyle(color: accent, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          LinearProgressIndicator(value: batchSent / batchCount, minHeight: 4, borderRadius: BorderRadius.circular(4)),
          const SizedBox(height: 10),
        ],
        if (filename.isNotEmpty) FileTile(filename, english: !polish,
          detail: transferTotal > 0 ? sizeLabel(transferTotal) : null),
        const SizedBox(height: 10),
        Text(translated(transferStatus)),
        if (active) ...[
          const SizedBox(height: 12),
          LinearProgressIndicator(value: transferTotal > 0 ? transferBytes / transferTotal : done ? 1 : 0,
            minHeight: 8, borderRadius: BorderRadius.circular(6)),
          const SizedBox(height: 8),
          Text('${sizeLabel(transferBytes)} / ${sizeLabel(transferTotal)}'),
        ],
        if (transferPhase == 'sending' || transferPhase == 'receiving')
          Text('$transportLabel · $liveStats', style: TextStyle(color: muted, fontSize: 13)),
        if (const {'awaiting','saving','confirming','done'}.contains(transferPhase))
          Text(finalStats, style: TextStyle(color: muted, fontSize: 13)),
        if (waitingForQueue) ...[
          Text(tr('Czekam na kolejny plik z listy. Po 2 minutach zapytam ponownie.',
            'Waiting for the next listed file. After 2 minutes, approval will be requested again.')),
          Align(alignment: Alignment.centerLeft, child: TextButton(
            onPressed: () { if (waitingForQueue) update(forgetQueue); },
            child: Text(tr('Pytaj osobno','Ask each time')))),
        ],
        if (done && !canContinue) Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(tr('Druga wersja MOST obsługuje jeden plik na sesję. Połącz się ponownie, aby kontynuować.',
              'The other version supports one file per session. Reconnect to continue.'), style: TextStyle(color: accent))),
        if (ready && files.length > 1)
          Text(tr('Odrzucenie pliku zatrzyma kolejkę.', 'Declining a file stops the queue.'), style: TextStyle(color: muted)),
        const SizedBox(height: 14),
        Wrap(spacing: 12, runSpacing: 8, children: [
          if (ready) FilledButton.icon(onPressed: offerFile, icon: const Icon(Icons.send_outlined),
            label: Text(files.length == 1 ? tr('Wyślij plik', 'Send file')
                : '${tr("Wyślij kolejkę", "Send queue")} (${files.length})')),
          if (canContinue) FilledButton.icon(onPressed: prepareNext, icon: const Icon(Icons.add),
              label: Text(tr('Nowa wysyłka', 'New transfer'))),
          if (verified && sendFrame != null) OutlinedButton.icon(
            key: const ValueKey('text-open'),
            onPressed: () => update(() => composingText = true),
            icon: const Icon(Icons.short_text_rounded),
            label: Text(tr('Wyślij tekst', 'Send text'))),
          if (cancellable) OutlinedButton.icon(
            onPressed: cancelTransfer, icon: const Icon(Icons.stop_circle_outlined),
            label: Text(tr('Anuluj i rozłącz', 'Cancel and disconnect')))
          else if (!active || done)
            OutlinedButton(onPressed: disconnectConnection, child: Text(done
                ? tr('Zakończ sesję', 'End session') : tr('Rozłącz', 'Disconnect'))),
        ]),
      ],
    ]), border: verified ? good.withValues(alpha: .55) : edge);
  }
}
