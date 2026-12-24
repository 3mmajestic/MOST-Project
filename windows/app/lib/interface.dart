part of 'main.dart';

// The Windows app around the shared screens (screens.dart): the window with
// its title bar, what lies over the page, settings and the pages behind them.
extension _Interface on MostHomeState {
  Widget application() => MaterialApp(
    title: 'Flit',
    debugShowCheckedModeBanner: false,
    scaffoldMessengerKey: messenger,
    themeAnimationDuration: speed,
    theme: flitTheme(look),
    home: Scaffold(body: SafeArea(child: Column(children: [
      _titleBar(),
      // Everything over the page starts below the title bar, so the window
      // can always be moved and closed.
      Expanded(child: LayoutBuilder(builder: (context, box) {
        final edge = box.maxWidth < 660 ? 12.0 : 20.0;
        // Lists run to the bottom edge; whole-screen pages keep a margin.
        final inset = EdgeInsets.fromLTRB(edge, 0, edge, edge);
        final whole = const {'welcome', 'device', 'transfer', 'several'}.contains(shownPage);
        return Stack(fit: StackFit.expand, children: [
          ExcludeFocus(excluding: covered, child: ExcludeSemantics(excluding: covered, child: IgnorePointer(
            ignoring: covered, child: Padding(padding: whole ? inset : inset.copyWith(bottom: 0), child: AnimatedSwitcher(
              duration: speed,
              layoutBuilder: stackedPages,
              child: KeyedSubtree(key: ValueKey(shownPage), child: _page(edge)),
            ))))),
          if (_texting) OverlayWindow(
            key: ValueKey(incomingText != null ? 'text-in' : 'text-out'),
            maxWidth: 560, onDismiss: dismissText, child: sharedTextWindow()),
          if (showNews && !_asked && !_texting) OverlayWindow(
            key: const ValueKey('news'), maxWidth: 660, onDismiss: closeNews, child: newsPanel()),
          if (_asked) SessionQuestion(
            key: asksCode ? ObjectKey(approval) : ValueKey(offerSerial),
            animate: animate, padding: inset, child: asksCode ? codeScreen() : offerScreen()),
          // First of all: the development-build warning.
          if (riskPending) RiskNotice(
            english: english, version: ownVersion,
            onAccept: () {
              update(() => riskPending = false);
              unawaited(persist('riskAccepted', ownVersion));
              // Discovery waits for the warning to be accepted.
              if (!welcome && autoDiscover && socket == null) unawaited(startDiscovery());
            },
            onQuit: () async {
              await windowManager.destroy();
              exit(0);
            },
          ),
        ]);
      })),
    ]))),
  );

  bool get _asked => asksCode || asksOffer;
  bool get _texting => !_asked && !welcome && (incomingText != null || composingText);
  // A question or a window is in front of the page.
  bool get covered => riskPending || _asked || _texting || showNews;

  Widget _titleBar() => Stack(children: [
    // Under the logo and the empty space: what moves the window.
    Positioned.fill(child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: customFrame ? (_) => unawaited(windowManager.startDragging()) : null,
      onDoubleTap: customFrame ? _layout.toggleMaximize : null,
    )),
    Padding(padding: const EdgeInsets.fromLTRB(14, 10, 14, 8), child: startHeader(bare: welcome, enabled: !covered, buttons: [
      if (customFrame) ...[
        const SizedBox(width: 12),
        _windowButton(Glyph.minimize, tr('Minimalizuj', 'Minimize'), () => unawaited(windowManager.minimize())),
        _windowButton(Glyph.square, tr('Zmień rozmiar', 'Maximize or restore'), () => unawaited(_layout.toggleMaximize())),
        _windowButton(Glyph.close, toTray ? tr('Ukryj w zasobniku', 'Hide in tray') : tr('Zamknij', 'Close'), () {
          // Closing without the tray ends Flit: nearby devices drop it at once.
          if (!toTray) sayGoodbye();
          unawaited(windowManager.close());
        }),
      ],
    ])),
  ]);

  Widget _windowButton(Glyph glyph, String label, VoidCallback onPressed) =>
      RoundButton(glyph, label: label, size: 40, fill: Colors.transparent, ink: look.muted, onPressed: onPressed);

  Widget _page(double edge) => switch (shownPage) {
    'welcome' => Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1180), child: welcomeScreen())),
    'device' => deviceScreen(),
    'transfer' => transferScreen(),
    'several' => severalScreen(),
    'queue' => queuePage(),
    'link' => linkPage(),
    'history' => _historyPage(),
    'settings' => _settingsPage(),
    'security' => _securityPage(),
    'advanced' => _advancedPage(),
    _ => startScreen(edge),
  };

  // ------------------------------------------------------- Pieces of a page

  Widget card(List<Widget> children) => PanelTile(padding: const EdgeInsets.all(22), child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch, children: children));

  Widget cardTitle(String text) => Padding(padding: const EdgeInsets.only(bottom: 6),
    child: Text(text, style: displayStyle(22)));

  Widget quiet(String text) => Text(text, style: TextStyle(color: look.muted, fontSize: 14.5, height: 1.4));

  Widget toggle(String title, bool selected, ValueChanged<bool>? choose, {String? hint}) => SwitchListTile(
    contentPadding: EdgeInsets.zero, value: selected, onChanged: choose, title: Text(title),
    subtitle: hint == null ? null : Padding(padding: const EdgeInsets.only(top: 4), child: Text(hint)));

  Widget settingChoice(String label, String selected, Map<String, String> values, ValueChanged<String> choose) =>
      Padding(padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.w500)),
          const SizedBox(height: 8),
          Align(alignment: Alignment.centerLeft, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 520),
            child: Segmented<String>(selected: values.containsKey(selected) ? selected : values.keys.first, values: values,
              animate: animate, onChanged: (value) { if (value != selected) choose(value); }))),
        ]));

  Widget infoRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(flex: 5, child: Text(label, style: TextStyle(color: look.muted))),
      const SizedBox(width: 12),
      Expanded(flex: 7, child: SelectableText(value, style: const TextStyle(fontWeight: FontWeight.w700))),
    ]),
  );

  // Pages behind the settings, as small tiles.
  Widget _doors(List<(Glyph, String, String)> doors) => SizedBox(height: 124, child: Row(
    crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final (n, (glyph, label, target)) in doors.indexed) ...[
        if (n > 0) const SizedBox(width: 14),
        Expanded(child: PanelTile(key: ValueKey('open-$target'), onTap: () => openPage(target), child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Align(alignment: Alignment.topLeft, child: LineIcon(glyph, size: 32, color: look.accent)),
            const Spacer(),
            OneLine(label, style: displayStyle(21)),
          ]))),
      ],
    ]));

  // ----------------------------------------------------------------- Pages

  Widget _historyPage() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    pageHeader(tr('Historia', 'History')),
    Expanded(child: HistoryView(
      enabled: keepHistory,
      english: english,
      entries: List.unmodifiable(recent),
      onEnabled: setHistory,
      onRemove: forgetHistory,
      canSend: canSendAgain,
      onSend: (entry) => unawaited(sendAgain(entry)),
    )),
  ]);

  Widget _settingsPage() => listPage(tr('Ustawienia', 'Settings'), [
    _doors([
      (Glyph.shield, tr('Bezpieczeństwo', 'Security'), 'security'),
      (Glyph.clock, tr('Historia', 'History'), 'history'),
      (Glyph.tune, tr('Zaawansowane', 'Advanced'), 'advanced'),
    ]),
    card([
      cardTitle(tr('Ten komputer', 'This computer')),
      const SizedBox(height: 4),
      Text(tr('Nazwa urządzenia', 'Device name'), style: const TextStyle(fontWeight: FontWeight.w500)),
      const SizedBox(height: 8),
      Semantics(label: tr('Nazwa urządzenia', 'Device name'), child: TextField(controller: name, maxLength: 64,
        decoration: const InputDecoration(counterText: ''), onSubmitted: (_) => saveName())),
      const SizedBox(height: 10),
      Align(alignment: Alignment.centerLeft,
        child: FilledButton(onPressed: saveName, child: Text(tr('Zapisz nazwę', 'Save name')))),
    ]),
    card([
      cardTitle(tr('Wygląd', 'Appearance')),
      settingChoice(tr('Język aplikacji', 'Language'), language,
        {'auto': tr('Systemowy', 'System'), 'pl': 'Polski', 'en': 'English'}, chooseLanguage),
      settingChoice(tr('Motyw', 'Theme'), appearance,
        {'auto': tr('Systemowy', 'System'), 'dark': tr('Ciemny', 'Dark'), 'light': tr('Jasny', 'Light')}, chooseTheme),
      toggle(tr('Animacje', 'Animations'), motion, (v) => preference('motion', v, () => motion = v)),
    ]),
    card([
      cardTitle(tr('Działanie', 'Behaviour')),
      toggle(tr('Widoczny od razu po uruchomieniu', 'Visible right after the start'), autoDiscover,
        (v) => preference('autoDiscover', v, () => autoDiscover = v),
        hint: tr('Widoczność udostępnia nazwę i adres IP w sieci lokalnej.', 'Visibility shares your name and IP on the local network.')),
      toggle(tr('Zamykaj do zasobnika', 'Close to system tray'), toTray, (v) => changeShell(tray: v),
        hint: linuxApp
          ? tr('Przycisk × ukrywa okno. Flit nadal działa. Aby zakończyć, wybierz „Zakończ Flit” z menu ikony.',
              'The × button hides the window. Flit keeps running. To quit, choose "Quit Flit" from the icon menu.')
          : tr('Przycisk × ukrywa okno. Flit nadal działa. Aby zakończyć, kliknij ikonę prawym przyciskiem.',
              'The × button hides the window. Flit keeps running. Right-click the tray icon to quit.')),
      toggle(linuxApp ? tr('Powiadomienia', 'Notifications') : tr('Powiadomienia Windows', 'Windows notifications'), notices, (v) => changeShell(notifications: v),
        hint: linuxApp
          ? tr('Gdy okno jest w tle. Bez nazw plików i adresów IP.', 'While Flit is in the background. No file names or IPs.')
          : tr('Gdy okno jest w tle. Bez nazw plików i adresów IP. Włącza ikonę w zasobniku.',
              'While Flit is in the background. No file names or IPs. Enables the tray icon.')),
      if (notices) Align(alignment: Alignment.centerLeft, child: TextButton(
        onPressed: () => notifyShell('test'),
        child: Text(tr('Wyślij powiadomienie testowe', 'Show test notification')))),
      toggle(tr('Dźwięk po zakończeniu transferu', 'Transfer completion sound'), sound,
        (v) => preference('sound', v, () => sound = v)),
    ]),
    card([
      cardTitle(tr('Folder pobierania', 'Download folder')),
      SelectableText(downloadDir.isEmpty ? tr('Pytaj przy odbiorze', 'Ask on receipt') : downloadDir),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton(onPressed: chooseDirectory, child: Text(tr('Wybierz folder', 'Choose folder'))),
        if (downloadDir.isNotEmpty) OutlinedButton(
          onPressed: () => openDirectory(downloadDir),
          child: Text(tr('Otwórz folder', 'Open folder'))),
        if (downloadDir.isNotEmpty) TextButton(
          onPressed: () => preference('downloadDir', '', () => downloadDir = ''),
          child: Text(tr('Pytaj przy odbiorze', 'Ask on receipt'))),
      ]),
    ]),
    _resumeCard(),
    linuxApp ? linuxUpdatesCard() : updatesCard(),
    SizedBox(height: 230, child: TileBox(color: brandOrange, radius: 32, padding: const EdgeInsets.all(28),
      art: const [Positioned(right: -30, top: -40, child: WingArt(size: 270, color: orangeShade))],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Expanded(child: Align(alignment: Alignment.bottomLeft, child: BigTitle('Flit', size: 84))),
        const SizedBox(height: 6),
        Text('$ownVersion, build $ownBuild, 3mmajestic', style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w500)),
        const SizedBox(height: 14),
        PillRow(children: [Pill(tr('Co nowego i dziennik zmian', "What's new and changelog"), key: const ValueKey('about-news'),
          onPressed: () => update(() { showNews = true; newsNever = false; newsFromAbout = true; }))]),
      ]))),
    quiet(tr('Prototyp bez audytu. Testuj w zaufanej sieci na plikach bez poufnych danych. ${fontCredit(false)}',
      'Unaudited prototype. Use non-sensitive test files on a trusted network. ${fontCredit(true)}')),
  ]);

  // Interrupted downloads: how long the received part is kept.
  Widget _resumeCard() => card([
    cardTitle(tr('Przerwane transfery', 'Interrupted transfers')),
    quiet(tr('Gdy połączenie zerwie się w trakcie odbioru, Flit zachowa odebraną część w ${linuxApp ? 'osobnym' : 'ukrytym'} folderze. '
        'Wyślij ten sam plik ponownie, a transfer ruszy od miejsca przerwania. Cały plik jest nadal sprawdzany przez SHA-256.',
        'If the connection drops while receiving, Flit keeps the received part in a ${linuxApp ? 'separate' : 'hidden'} folder. '
        'Send the same file again and the transfer continues where it stopped. The whole file is still checked with SHA-256.')),
    settingChoice(tr('Zachowuj odebraną część', 'Keep the received part'), '${partials.hours}', {
      '0': tr('Nie', 'Off'), '1': tr('1 godzinę', '1 hour'), '24': tr('24 godziny', '24 hours'),
    }, (value) => chooseResume(int.parse(value))),
    Row(children: [
      Expanded(child: quiet(partials.count == 0
          ? tr('Brak niedokończonych plików', 'No unfinished files')
          : tr('Niedokończone: ${partials.count}, ${shortSize(partialBytes, false)}', 'Unfinished: ${partials.count}, ${shortSize(partialBytes, true)}'))),
      TextButton(
        key: const ValueKey('partials-clear'),
        onPressed: partials.count == 0 ? null : () async {
          await cleanPartials(all: true);
          error(tr('Usunięto niedokończone pliki.', 'Unfinished files deleted.'));
        },
        child: Text(tr('Usuń', 'Delete'))),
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
          if (linuxApp) SecurityItem(Icons.shield_outlined, tr('Bez prawa uruchamiania', 'Not executable'),
            tr('Odebrany plik nie dostaje prawa uruchamiania: program z sieci nie włączy się od samego kliknięcia.',
              'A received file is not marked executable: a program from the network does not run from a click alone.'))
          else ...[
          SecurityItem(Icons.shield_outlined, tr('Oznaczenie „pobrano z sieci”', 'Mark of the Web'),
            tr('Odebrane pliki są traktowane jak pobrane z internetu: SmartScreen sprawdza programy, a Office otwiera dokumenty w Widoku chronionym.',
              'Received files are treated like downloads: SmartScreen checks programs and Office opens documents in Protected View.')),
          SecurityItem(Icons.system_update_alt, tr('Podpisane aktualizacje', 'Signed updates'),
            tr('Podpis RSA-4096 i podpisany manifest wersji; paczka jest sprawdzana jeszcze raz tuż przed instalacją.',
              'RSA-4096 signature and a signed version manifest; the package is checked again right before installing.')),
          ],
          SecurityItem(Icons.notifications_off_outlined, tr('Dyskretne powiadomienia', 'Discreet notifications'),
            linuxApp
              ? tr('Powiadomienia nie pokazują nazw plików ani kodów.', 'Notifications show no file names or codes.')
              : tr('Powiadomienia Windows nie pokazują nazw plików ani kodów.', 'Windows notifications show no file names or codes.')),
        ],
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
        trust: trust,
        folderReady: hasReadyFolder,
        ownFingerprint: identities.fingerprint,
        onNewIdentity: newIdentity,
        extraTests: linuxApp ? const [] : [
          SelfTest('Klucz podpisu aktualizacji', 'Update signing key', () async {
            await native.RsassaPkcs1V15PublicKey.importSpkiKey(hexBytes(updatePublicKey), native.Hash.sha256);
            return 'RSA-4096 · SHA-256';
          }),
          SelfTest('Oznaczenie „pobrano z sieci”', 'Mark of the Web', () async {
            final dir = await Directory.systemTemp.createTemp('most-check-');
            try {
              final file = File('${dir.path}${Platform.pathSeparator}check.txt');
              await file.writeAsString('MOST');
              if (!await markFromNetwork(file)) throw StateError('unsupported');
              final zone = await File('${file.path}:Zone.Identifier').readAsString();
              if (!zone.contains('ZoneId=3')) throw StateError('zone');
              return 'Zone.Identifier · ZoneId=3';
            } finally {
              await dir.delete(recursive: true);
            }
          }),
        ],
      ),
    ], subtitle: tr('Jak Flit chroni Twoje pliki i co działo się w tej sesji.', 'How Flit protects your files and what happened this session.'));
  }

  // For people who want to look under the hood. Nothing here changes the
  // security of a session.
  Widget _advancedPage() => listPage(tr('Zaawansowane', 'Advanced'), [
    card([
      cardTitle(tr('Transmisja', 'Transport')),
      toggle(tr('Tryb zgodności', 'Compatibility mode'), legacyMode,
        connection != null || delivering ? null : (v) => preference('legacyMode', v, () => legacyMode = v),
        hint: tr('Bloki 16 KiB w Base64 zamiast binarnych 64 KiB. Wolniej; tylko do szukania problemów ze starszymi wersjami.',
          '16 KiB Base64 blocks instead of binary 64 KiB. Slower; only for troubleshooting older versions.')),
      const SizedBox(height: 6),
      infoRow(tr('Wykrywanie', 'Discovery'), 'UDP 45873 · ${translate(discoveryStatus)}'),
      infoRow(tr('Połączenie', 'Connection'), 'TCP 45874 · ${translate(connectionStatus)}'),
      infoRow(tr('Pakiety UDP', 'UDP packets'), 'TX $sentPackets · RX $receivedPackets'),
      infoRow(tr('Adresy IPv4', 'IPv4 addresses'), addresses.isEmpty ? '—' : addresses.join(', ')),
      infoRow(tr('Urządzenia w pobliżu', 'Nearby devices'), '${peers.length}'),
      Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: refreshNetwork,
        child: Text(tr('Odśwież adresy', 'Refresh addresses')))),
    ]),
    card([
      cardTitle(tr('Protokół', 'Protocol')),
      infoRow(tr('Uzgadnianie kluczy', 'Key exchange'), tr('X25519 + HKDF-SHA256, wersja 3: zobowiązanie klucza i podpisana tożsamość urządzenia', 'X25519 + HKDF-SHA256, version 3: key commitment and signed device identity')),
      infoRow(tr('Szyfrowanie', 'Encryption'), 'AES-256-GCM, ${tr("osobne klucze dla kierunków", "separate keys per direction")}'),
      infoRow(tr('Weryfikacja', 'Verification'), tr('16-znakowy kod na obu ekranach', '16-character code on both screens')),
      infoRow(tr('Bloki danych', 'Data blocks'), legacyMode ? '16 KiB Base64' : tr('64 KiB binarnie (16 KiB Base64 dla starszych wersji)', '64 KiB binary (16 KiB Base64 for older versions)')),
      infoRow(tr('Integralność', 'Integrity'), tr('SHA-256 całego pliku, sprawdzana przed zapisem', 'SHA-256 of the whole file, checked before saving')),
      infoRow(tr('Wersja', 'Version'), '$ownVersion · build $ownBuild'),
    ]),
    _diagnosticsCard(),
    card([
      Row(children: [
        Expanded(child: cardTitle(tr('Dziennik sieci', 'Network log'))),
        TextButton(
          onPressed: networkLogs.isEmpty ? null : () async {
            await Clipboard.setData(ClipboardData(text: networkLogs.join('\n')));
            error(tr('Skopiowano dziennik.', 'Log copied.'));
          },
          child: Text(tr('Kopiuj', 'Copy'))),
      ]),
      quiet(tr('Ostatnie zdarzenia UDP i TCP z tej sesji Flit. Zawiera adresy IP z sieci lokalnej.',
        'Recent UDP and TCP events of this Flit session. Contains local network IP addresses.')),
      const SizedBox(height: 8),
      if (networkLogs.isEmpty) quiet(tr('Brak zdarzeń.', 'No events yet.'))
      else for (final entry in networkLogs.take(40))
        Text(entry, style: TextStyle(fontSize: 12.5, color: look.muted, fontFamily: linuxApp ? 'monospace' : 'Consolas', height: 1.4)),
    ]),
  ]);

  // Stage times of the last transfers, in memory only.
  Widget _diagnosticsCard() {
    final rows = transferDiag.records;
    Widget table(TransferRecord r) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final (label, value) in diagnosticRows(r, tr)) infoRow(label, value),
    ]);
    return card([
      cardTitle(tr('Diagnostyka transferu', 'Transfer diagnostics')),
      quiet(tr('Dane tylko w pamięci, do zamknięcia Flit. Raport bez nazw plików, ścieżek, adresów IP, kodów i kluczy.',
        'Memory only, until Flit closes. The report has no file names, paths, IP addresses, codes or keys.')),
      const SizedBox(height: 12),
      if (rows.isEmpty)
        Text(tr('Brak danych. Wyślij lub odbierz plik, a pojawią się tu czasy poszczególnych etapów.',
          'No data yet. Send or receive a file to see the time of each stage.'))
      else ...[
        Text(tr('Ostatni transfer', 'Latest transfer'), style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        table(rows.first),
        if (rows.length > 1) ...[
          const SizedBox(height: 8),
          for (final r in rows.skip(1)) Theme(
            data: flitTheme(look).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text('${r.sent ? tr('Wysłano', 'Sent') : tr('Odebrano', 'Received')} · ${sizeLabel(r.size)} · ${diagnosticSeconds(r.totalMs)}'),
              subtitle: Text(r.average == null ? (r.ok ? '—' : tr('Przerwany', 'Interrupted'))
                  : '${sizeLabel(r.average!)}/s${r.ok ? '' : ' · ${tr('przerwany', 'interrupted')}'}', style: TextStyle(color: look.muted)),
              children: [table(r)],
            ),
          ),
        ],
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: diagnosticReport(rows, linuxApp ? 'Linux' : 'Windows', tr, version: ownVersion)));
              error(tr('Skopiowano raport.', 'Report copied.'));
            },
            child: Text(tr('Kopiuj raport', 'Copy report'))),
          OutlinedButton(onPressed: () => update(transferDiag.clear), child: Text(tr('Wyczyść', 'Clear'))),
        ]),
      ],
    ]);
  }
}
