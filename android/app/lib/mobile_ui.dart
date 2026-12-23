part of 'main.dart';

// The Android app around the shared screens (screens.dart): the frame, what
// lies over it, pairing, settings and the pages behind them. The same state
// owns the socket and everything on screen: no route survives a lost
// session, and no delayed Navigator.pop can close the next question.
extension _Mobile on MostHomeState {
  Widget screen() {
    final bars = SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: light ? Brightness.dark : Brightness.light,
      statusBarBrightness: light ? Brightness.light : Brightness.dark,
      systemNavigationBarColor: look.bg,
      systemNavigationBarIconBrightness: light ? Brightness.dark : Brightness.light,
    );
    // What was on screen when the back button was pressed: closing a window
    // must not also leave the page under it.
    final covered = _covered;
    return AnnotatedRegion<SystemUiOverlayStyle>(value: bars, child: Theme(data: flitTheme(look),
      child: booting ? _splash() : _windows(PopScope(
        canPop: shownPage.isEmpty || welcome,
        onPopInvokedWithResult: (popped, _) {
          if (!popped && !covered) goBack();
        },
        // Lists run to the bottom edge; whole-screen pages keep a margin.
        child: Scaffold(body: SafeArea(child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: AnimatedSwitcher(
            duration: animate ? const Duration(milliseconds: 220) : Duration.zero,
            switchInCurve: Curves.easeOutCubic,
            layoutBuilder: (active, old) => Stack(fit: StackFit.expand, children: [
              for (final item in old) IgnorePointer(child: item),
              if (active != null) active,
            ]),
            transitionBuilder: (child, a) => FadeTransition(opacity: a, child: SlideTransition(
              position: Tween(begin: const Offset(.03, 0), end: Offset.zero).animate(a), child: child)),
            child: KeyedSubtree(key: ValueKey(shownPage), child: _page()),
          )))),
      ))));
  }

  Widget _splash() => Scaffold(body: Center(child: TweenAnimationBuilder<double>(
    tween: Tween(begin: .6, end: 1.0),
    duration: animate ? const Duration(milliseconds: 540) : Duration.zero, curve: Curves.easeOutBack,
    builder: (_, v, child) => Transform.scale(scale: v, child: Transform.rotate(angle: (v - 1) * .5, child: child)),
    child: const BrandMark(110))));

  bool get _asked => asksCode || asksOffer;
  bool get _texting => !_asked && (incomingText != null || composingText);
  bool get _covered => riskPending || _asked || _texting || showNews;

  // What lies over the page, most important on top. A question about a
  // device or a file covers everything and has no way around it.
  Widget _windows(Widget workspace) {
    final news = showNews && !_asked && !_texting;
    return PopScope(
      canPop: !_covered,
      onPopInvokedWithResult: (popped, _) {
        if (popped || riskPending) return;
        if (_texting) {
          dismissText();
        } else if (news) {
          closeNews();
        }
      },
      child: Stack(fit: StackFit.expand, children: [
        ExcludeFocus(excluding: _covered, child: ExcludeSemantics(
          excluding: _covered, child: IgnorePointer(ignoring: _covered, child: workspace))),
        if (_texting) OverlayWindow(
          key: ValueKey(incomingText != null ? 'text-in' : 'text-out'),
          maxWidth: 560, onDismiss: dismissText, child: sharedTextWindow()),
        if (news) _newsSheet(),
        if (_asked) SessionQuestion(
          key: asksCode ? ObjectKey(approval) : ValueKey(offerSerial),
          animate: animate, child: asksCode ? codeScreen() : offerScreen()),
        // Before anything else: the development-build warning.
        if (riskPending) RiskNotice(
          english: english, version: appVersion,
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

  Widget _page() => switch (shownPage) {
    'welcome' => _whole(welcomeScreen()),
    'device' => _whole(deviceScreen()),
    'transfer' => _whole(transferScreen()),
    'queue' => queuePage(),
    'link' => _linkPage(),
    'scan' => _whole(_scanPage()),
    'history' => _historyPage(),
    'settings' => _settingsPage(),
    'security' => _securityPage(),
    'advanced' => _advancedPage(),
    'diagnostics' => _diagnosticsPage(),
    'transferdiag' => _transferDiagnosticsPage(),
    'profile' => listPage(tr('Model telefonu', 'Phone model'), [_ProfileEditor(hardware: hardwareModel, initial: profile,
      enabled: shareModel, english: english, onSave: saveProfile)]),
    'about' => _aboutPage(),
    'changelog' => changelogPage(),
    _ => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      startHeader(),
      const SizedBox(height: 8),
      Expanded(child: startScreen(12)),
    ]),
  };

  Widget _whole(Widget page) => Padding(padding: const EdgeInsets.only(bottom: 12), child: page);

  // ------------------------------------------------------- Pieces of a page

  Widget card(List<Widget> children) => PanelTile(child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch, children: children));

  Widget cardTitle(String text) => Padding(padding: const EdgeInsets.only(bottom: 6),
    child: Text(text, style: displayStyle(22)));

  Widget quiet(String text) => Text(text, style: TextStyle(color: look.muted, fontSize: 14.5, height: 1.4));

  // A hint belongs to its switch: shown under it, never between rows.
  Widget toggle(String title, bool selected, ValueChanged<bool> choose, {String? hint}) => SwitchListTile(
    contentPadding: EdgeInsets.zero, value: selected, onChanged: choose, title: Text(title),
    subtitle: hint == null ? null : Padding(padding: const EdgeInsets.only(top: 4), child: Text(hint)));

  Widget choice<T extends Object>(String label, T selected, Map<T, String> values, ValueChanged<T> choose) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(label, style: const TextStyle(fontWeight: FontWeight.w500)),
      const SizedBox(height: 8),
      Segmented<T>(selected: selected, values: values, animate: animate,
        onChanged: (value) { if (value != selected) choose(value); }),
    ]));

  // Pages behind the settings, as small tiles two in a row.
  Widget _doors(List<(Glyph, String, String)> doors) => Column(children: spaced([
    for (var i = 0; i < doors.length; i += 2) SizedBox(height: 116, child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (n, (glyph, label, target)) in doors.skip(i).take(2).indexed) ...[
          if (n > 0) const SizedBox(width: 10),
          Expanded(child: PanelTile(key: ValueKey('open-$target'), onTap: () => openPage(target),
            padding: const EdgeInsets.all(18), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Align(alignment: Alignment.topLeft, child: LineIcon(glyph, size: 30, color: look.accent)),
              const Spacer(),
              OneLine(label, style: displayStyle(20)),
            ]))),
        ],
      ])),
  ], 10));

  // --------------------------------------------------------------- Pairing

  Widget _linkPage() {
    final busy = starting || connecting;
    final own = [for (final address in addresses) if (localAddress(address) != null) address];
    return listPage(tr('Dodaj urządzenie', 'Add a device'), [
      if (busy) card([
        cardTitle(tr('Łączenie…', 'Connecting…')),
        quiet(ip.text.trim()),
        const SizedBox(height: 14),
        LinearProgressIndicator(value: animate && widget.live ? null : 0),
      ]) else ...[
        ActionTile(key: const ValueKey('scan'), big: true, color: brandOrange, glyph: Glyph.qr, chevron: true,
          label: tr('Skanuj kod QR', 'Scan a QR code'), onPressed: pairingBusy ? null : () => openPage('scan')),
        card([
          cardTitle(tr('Kod tego telefonu', 'This phone\'s code')),
          if (socket == null || own.isEmpty) ...[
            quiet(socket == null
              ? tr('Włącz widoczność, a pokażę kod do zeskanowania drugim telefonem.', 'Turn visibility on to show a code the other phone can scan.')
              : tr('Brak adresu w sieci lokalnej. Połącz telefon z Wi\u2011Fi.', 'No local network address. Connect the phone to Wi\u2011Fi.')),
            if (socket == null) Align(alignment: Alignment.centerLeft, child: TextButton(
              onPressed: () => setVisible(true), child: Text(tr('Włącz widoczność', 'Turn visibility on')))),
          ] else for (final address in own) Padding(padding: const EdgeInsets.only(top: 10), child: Column(children: [
            Container(padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)),
              child: QrImageView(data: pairingCodeFor(address) ?? '$pairingPrefix$address', size: 210, padding: EdgeInsets.zero,
                backgroundColor: Colors.white)),
            const SizedBox(height: 8),
            SelectableText(address, style: const TextStyle(fontWeight: FontWeight.w700)),
          ])),
          const SizedBox(height: 10),
          quiet(tr('Po zeskanowaniu urządzenia łączą się bez porównywania kodu i się zapamiętują. Pokazuj kod tylko swoim urządzeniom.',
            'After scanning, the devices connect without comparing a code and remember each other. Show the code only to your own devices.')),
        ]),
        card([
          cardTitle(tr('Adres IP', 'IP address')),
          quiet(tr('Gdy nie da się zeskanować kodu. Adres jest na drugim urządzeniu, na tym samym ekranie.',
            'When scanning is not possible. The other device shows its address on this same screen.')),
          const SizedBox(height: 12),
          TextField(controller: ip, keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(hintText: '192.168.1.24')),
          const SizedBox(height: 10),
          FilledButton(onPressed: pairingBusy ? null : directConnect, child: Text(socket == null
            ? tr('Włącz widoczność i połącz', 'Turn visibility on and connect') : tr('Połącz', 'Connect'))),
          TextButton(onPressed: refreshNetwork, child: Text(tr('Odśwież adresy', 'Refresh addresses'))),
        ]),
      ],
    ], gap: 10);
  }

  Widget _scanPage() => ClipRRect(borderRadius: BorderRadius.circular(32), child: Stack(fit: StackFit.expand, children: [
    MobileScanner(key: const ValueKey('scanner'), onDetect: (scan) {
      unawaited(handlePairingScan(scan.barcodes
          .where((item) => item.format == BarcodeFormat.qrCode)
          .map((item) => item.rawValue)));
    }),
    Align(alignment: Alignment.topLeft, child: Padding(padding: const EdgeInsets.all(14), child: RoundButton(Glyph.back,
      key: const ValueKey('back'), label: tr('Wróć', 'Back'), fill: tileInk, ink: tilePaper, onPressed: goBack))),
    Align(alignment: Alignment.bottomCenter, child: Padding(padding: const EdgeInsets.all(14), child: TileBox(
      color: tileInk, ink: tilePaper, padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Text(tr('Skieruj aparat na jeden kod QR z Flit.', 'Point the camera at one QR code from Flit.'),
        textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500))))),
  ]));

  // --------------------------------------------------------------- History

  Widget _historyPage() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    pageHeader(tr('Historia', 'History')),
    Expanded(child: HistoryView(
      enabled: history,
      english: english,
      entries: List.unmodifiable(recent),
      onEnabled: setHistory,
      onRemove: (entry) => update(() {
        if (entry == null) {
          recent.clear();
        } else {
          recent.removeWhere((item) => identical(item, entry));
        }
        trimHistory();
      }),
      canSend: canSendAgain,
      onSend: (entry) => unawaited(sendAgain(entry)),
    )),
  ]);

  // -------------------------------------------------------------- Settings

  Widget _settingsPage() => listPage(tr('Ustawienia', 'Settings'), [
    _doors([
      (Glyph.shield, tr('Bezpieczeństwo', 'Security'), 'security'),
      (Glyph.clock, tr('Historia', 'History'), 'history'),
      (Glyph.tune, tr('Zaawansowane', 'Advanced'), 'advanced'),
      (Glyph.info, tr('O aplikacji', 'About'), 'about'),
    ]),
    card([
      cardTitle(tr('Ten telefon', 'This phone')),
      const SizedBox(height: 4),
      Text(tr('Nazwa urządzenia', 'Device name'), style: const TextStyle(fontWeight: FontWeight.w500)),
      const SizedBox(height: 8),
      Semantics(label: tr('Nazwa urządzenia', 'Device name'), child: TextField(controller: name, maxLength: 64,
        enabled: !savingName, onSubmitted: (_) => save(), decoration: const InputDecoration(counterText: ''))),
      const SizedBox(height: 10),
      FilledButton(onPressed: savingName ? null : save, child: Text(tr('Zapisz nazwę', 'Save name'))),
      ListTile(contentPadding: EdgeInsets.zero, onTap: () => openPage('profile'),
        title: Text(tr('Model telefonu', 'Phone model')), trailing: LineIcon(Glyph.next, color: look.muted),
        subtitle: profile.model.isEmpty ? null : Text(shareModel ? profile.model : tr('Ukryty', 'Hidden'))),
    ]),
    card([
      cardTitle(tr('Wygląd', 'Appearance')),
      choice(tr('Język', 'Language'), language, {'pl': 'Polski', 'en': 'English'}, (v) => change('language', v, () => language = v)),
      choice(tr('Motyw', 'Theme'), appearance, {'dark': tr('Ciemny', 'Dark'), 'light': tr('Jasny', 'Light'), 'auto': tr('Systemowy', 'System')},
        (v) => change('appearance', v, () => appearance = v)),
      toggle(tr('Animacje', 'Animations'), motion, (v) => change('motion', v, () => motion = v)),
      toggle(tr('Wibracje', 'Haptics'), haptic, (v) => change('haptic', v, () => haptic = v)),
    ]),
    card([
      cardTitle(tr('Widoczność', 'Visibility')),
      toggle(tr('Widoczny od razu po uruchomieniu', 'Visible right after the start'), autoDiscover,
        (v) => change('autoDiscover', v, () => autoDiscover = v),
        hint: tr('Widoczność udostępnia nazwę i adres IP w sieci lokalnej.', 'Visibility shares your name and IP on the local network.')),
      if (!onIphone) toggle(tr('Czekaj na połączenia w tle', 'Wait for connections in the background'), backgroundListen, (v) {
          change('backgroundListen', v, () => backgroundListen = v);
          unawaited(setTransferService(false));
        },
        hint: tr('Gdy widoczność jest włączona, Flit zostaje dostępny po wyjściu z aplikacji i przy zablokowanym ekranie, '
          'z powiadomieniem o połączeniu i o pliku do odebrania. W głębokim uśpieniu telefon może zniknąć z listy komputera.',
          'While visibility is on, Flit stays reachable after you leave the app and with the screen locked, '
          'and notifies you about connections and files to accept. In deep sleep the phone may drop off the computer\'s list.')),
      if (!onIphone) toggle(tr('Postęp w powiadomieniu', 'Notification progress'), progressNotice,
        (v) => change('progressNotice', v, () => progressNotice = v)),
    ]),
    card([
      cardTitle(tr('Folder pobierania', 'Download folder')),
      quiet(onIphone ? tr('Aplikacja Pliki → Na moim iPhonie → Flit', 'Files app → On My iPhone → Flit')
        : folderLabel.isEmpty ? tr('Pytaj przy odbiorze', 'Ask on receipt') : folderLabel),
      if (!onIphone) ...[
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton(onPressed: picking ? null : () => folderAction('chooseFolder'), child: Text(tr('Wybierz folder', 'Choose folder'))),
          if (folderLabel.isNotEmpty) TextButton(onPressed: () => folderAction('forgetFolder'), child: Text(tr('Pytaj za każdym razem', 'Ask every time'))),
        ]),
      ],
    ]),
    _resumeCard(),
    if (!onIphone) updatesCard(),
  ], gap: 10);

  // Interrupted downloads: how long the received part is kept.
  Widget _resumeCard() => card([
    cardTitle(tr('Przerwane transfery', 'Interrupted transfers')),
    quiet(tr('Gdy połączenie zerwie się w trakcie odbioru, Flit zachowa odebraną część w swoim prywatnym folderze. '
        'Wyślij ten sam plik ponownie, a transfer ruszy od miejsca przerwania. Cały plik jest nadal sprawdzany przez SHA-256.',
        'If the connection drops while receiving, Flit keeps the received part in its private folder. '
        'Send the same file again and the transfer continues where it stopped. The whole file is still checked with SHA-256.')),
    choice(tr('Zachowuj odebraną część', 'Keep the received part'), partials.hours,
      {0: tr('Nie', 'Off'), 1: tr('1 godzinę', '1 hour'), 24: tr('24 godziny', '24 hours')},
      (v) => unawaited(chooseResume(v))),
    Row(children: [
      Expanded(child: quiet(partials.count == 0
          ? tr('Brak niedokończonych plików', 'No unfinished files')
          : tr('Niedokończone: ${partials.count}, ${shortSize(partialBytes, false)}', 'Unfinished: ${partials.count}, ${shortSize(partialBytes, true)}'))),
      TextButton(key: const ValueKey('partials-clear'), onPressed: partials.count == 0 ? null : () async {
          await cleanPartials(all: true);
          if (mounted) error(tr('Usunięto niedokończone pliki.', 'Unfinished files deleted.'));
        }, child: Text(tr('Usuń', 'Delete'))),
    ]),
  ]);

  // Security centre: protections, the current connection, a self-test and
  // the security log of this session.
  Widget _securityPage() {
    final code = verificationCode;
    return listPage(tr('Bezpieczeństwo', 'Security'), [
      SecurityCenter(
        english: english,
        protections: [
          ...sharedProtections(english),
          keyProtectionItem(english, identities, trust),
          if (onIphone) SecurityItem(Icons.folder_outlined, tr('Odebrane pliki zostają na iPhonie', 'Received files stay on this iPhone'),
            tr('Trafiają do folderu Flit w aplikacji Pliki. Ten folder jest wyłączony z kopii iCloud.',
              'They go to the Flit folder in the Files app. That folder is left out of iCloud backups.'))
          else ...[
          SecurityItem(Icons.backup_outlined, tr('Bez kopii w chmurze', 'No cloud backups'),
            tr('Ustawienia, historia i diagnostyka nie trafiają do automatycznej kopii zapasowej Androida.',
              'Settings, history and diagnostics are left out of Android\'s automatic backup.')),
          SecurityItem(Icons.system_update_alt, tr('Bezpieczne aktualizacje', 'Safe updates'),
            tr('SHA-256 pobranego pliku, a Android instaluje go tylko z tym samym kluczem podpisu co obecna aplikacja.',
              'SHA-256 of the download, and Android installs it only with the same signing key as the current app.')),
          SecurityItem(Icons.folder_off_outlined, tr('Prywatne części plików', 'Private partial files'),
            tr('Niedokończone pliki leżą w prywatnej pamięci Flit, niedostępnej dla innych aplikacji.',
              'Unfinished files stay in Flit\'s private storage, out of reach of other apps.')),
          ],
        ],
        trust: trust,
        ownFingerprint: identities.fingerprint,
        onNewIdentity: newIdentity,
        session: connection == null ? const [] : [
          (tr('Urządzenie', 'Device'), linkedAddress ?? '—'),
          (tr('Stan', 'State'), verified
              ? tr('Kod potwierdzony na obu urządzeniach', 'Code confirmed on both devices')
              : tr('Czeka na porównanie kodu', 'Waiting for the code comparison')),
          if (code != null) (tr('Kod', 'Code'), [for (var i = 0; i < code.length; i += 4) code.substring(i, i + 4)].join(' ')),
          if (peerIdentity != null) (tr('Tożsamość', 'Identity'),
            '${peerTrusted ? tr('Zaufane urządzenie', 'Trusted device') : tr('Nowe urządzenie', 'New device')} · ${peerIdentity!.fingerprint}'),
          (tr('Protokół', 'Protocol'), 'Flit v3 · X25519 + HKDF-SHA256'),
          if (verified) (tr('Szyfrowanie', 'Encryption'), 'AES-256-GCM · $transportLabel'),
        ],
      ),
    ], subtitle: tr('Jak Flit chroni Twoje pliki i co działo się w tej sesji.', 'How Flit protects your files and what happened this session.'));
  }

  Widget _advancedPage() => listPage(tr('Zaawansowane', 'Advanced'), [
    _doors([
      (Glyph.clock, tr('Czasy transferu', 'Transfer times'), 'transferdiag'),
      (Glyph.text, tr('Dziennik sieci', 'Network log'), 'diagnostics'),
    ]),
    card([
      cardTitle(tr('Historia', 'History')),
      choice(tr('Limit wpisów', 'Entry limit'), capacity, {50: '50', 100: '100', 500: '500'},
        (v) => change('capacity', v, () { capacity = v; trimHistory(); })),
      choice(tr('Usuń wpisy po', 'Delete entries after'), retention,
        {for (final n in [7, 30, 90]) n: '$n ${tr("dni", "days")}', 0: tr('Nigdy', 'Never')},
        (v) => change('retention', v, () { retention = v; trimHistory(); })),
    ]),
  ], gap: 10);

  // Stage times of the last transfers, in memory only.
  Widget _transferDiagnosticsPage() {
    final rows = transferDiag.records;
    Widget table(TransferRecord r) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final (label, value) in diagnosticRows(r, tr)) Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 5, child: Text(label, style: TextStyle(color: look.muted))),
          const SizedBox(width: 12),
          Expanded(flex: 6, child: Text(value, textAlign: TextAlign.right,
            style: const TextStyle(fontWeight: FontWeight.w700))),
        ]),
      ),
    ]);
    return listPage(tr('Czasy transferu', 'Transfer times'), [
      if (rows.isEmpty) card([quiet(tr('Brak danych. Wyślij lub odbierz plik, a pojawią się tu czasy poszczególnych etapów.',
        'No data yet. Send or receive a file to see the time of each stage.'))])
      else ...[
        card([cardTitle(tr('Ostatni transfer', 'Latest transfer')), table(rows.first)]),
        if (rows.length > 1) card([
          cardTitle(tr('Wcześniejsze', 'Earlier')),
          for (final r in rows.skip(1)) Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 8),
              iconColor: look.accent,
              collapsedIconColor: look.muted,
              title: Text('${r.sent ? tr('Wysłano', 'Sent') : tr('Odebrano', 'Received')} · ${sizeLabel(r.size)} · ${diagnosticSeconds(r.totalMs)}',
                style: TextStyle(fontWeight: FontWeight.w700, color: look.ink)),
              subtitle: Text(r.average == null ? (r.ok ? '—' : tr('Przerwany', 'Interrupted'))
                  : '${sizeLabel(r.average!)}/s${r.ok ? '' : ' · ${tr('przerwany', 'interrupted')}'}',
                style: TextStyle(color: look.muted, fontSize: 13.5)),
              children: [table(r)],
            ),
          ),
        ]),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(key: const ValueKey('diag-copy'), icon: const Icon(Icons.copy_outlined),
            label: Text(tr('Kopiuj raport', 'Copy report')),
            onPressed: () async {
              pulse();
              await Clipboard.setData(ClipboardData(text: diagnosticReport(rows, mobileSystem, tr)));
              if (mounted) error(tr('Skopiowano raport.', 'Report copied.'));
            }),
          OutlinedButton(onPressed: () { pulse(); update(transferDiag.clear); }, child: Text(tr('Wyczyść', 'Clear'))),
        ]),
      ],
      quiet(tr('Dane są tylko w pamięci tego urządzenia i znikają po zamknięciu Flit. Raport nie zawiera nazw plików, ścieżek, adresów IP, kodów ani kluczy.',
        'Data stays in this device\'s memory and disappears when Flit closes. The report has no file names, paths, IP addresses, codes or keys.')),
    ], gap: 10);
  }

  Widget _diagnosticsPage() => listPage(tr('Dziennik sieci', 'Network log'), [
    card([
      cardTitle(tr('Stan', 'State')),
      Text('UDP 45873 · TX $sentPackets / RX $receivedPackets'),
      Text(translate(discoveryStatus)),
      const SizedBox(height: 6),
      Text('TCP 45874 · ${translate(connectionStatus)}'),
    ]),
    card([
      Row(children: [
        Expanded(child: cardTitle(tr('Zdarzenia', 'Events'))),
        TextButton(onPressed: () => update(networkLogs.clear), child: Text(tr('Wyczyść', 'Clear'))),
      ]),
      if (networkLogs.isEmpty) quiet(tr('Brak zdarzeń.', 'No events yet.')),
      for (final row in networkLogs) SelectableText(row, style: TextStyle(color: look.muted, fontSize: 12.5)),
    ]),
  ], gap: 10);

  Widget _aboutPage() => listPage(tr('O aplikacji', 'About'), [
    SizedBox(height: 210, child: TileBox(color: brandOrange, radius: 32, padding: const EdgeInsets.all(24),
      art: const [Positioned(right: -30, top: -26, child: WingArt(size: 220, color: orangeShade))],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Expanded(child: Align(alignment: Alignment.bottomLeft, child: BigTitle('Flit', size: 84))),
        const SizedBox(height: 6),
        Text('$appVersion, $mobileSystem, 3mmajestic', style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w500)),
      ]))),
    card([
      cardTitle(tr('Co nowego', 'What’s new')),
      const SizedBox(height: 4),
      for (final item in changelog.first.items) _bullet(tr(item.$1, item.$2)),
    ]),
    ActionTile(key: const ValueKey('about-news'), glyph: Glyph.clock, chevron: true,
      label: tr('Etap rozwoju i dziennik zmian', 'Development stage and changelog'), onPressed: () => openPage('changelog')),
    card([
      SelectableText('https://3mmajestic.github.io/MOST-Website/', style: TextStyle(color: look.accent, fontWeight: FontWeight.w700)),
      const SizedBox(height: 10),
      quiet(tr('Prototyp bez audytu. Korzystaj z zaufanej sieci i plików bez poufnych danych.',
        'Unaudited prototype. Use a trusted network and non-sensitive files.')),
      const SizedBox(height: 10),
      quiet(fontCredit(english)),
    ]),
  ], gap: 10);
}
