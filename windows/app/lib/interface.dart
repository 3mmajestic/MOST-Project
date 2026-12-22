part of 'main.dart';

extension _Interface on MostHomeState {
  Widget application() {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xffff793d),
      brightness: light ? Brightness.light : Brightness.dark,
    ).copyWith(primary: accent, surface: panel, outline: edge);
    return MaterialApp(
      title: 'MOST',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: messenger,
      themeAnimationDuration: speed,
      theme: ThemeData(
        useMaterial3: true, colorScheme: scheme, scaffoldBackgroundColor: bg,
        dividerColor: edge,
        filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
          backgroundColor: const Color(0xffff9e65), foregroundColor: const Color(0xff25160d),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        )),
        outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        )),
      ),
      home: Scaffold(body: SafeArea(child: LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 855 && !welcome;
        final compact = box.maxWidth < 660;
        final blocked = decisionPending;
        // Prompts and "What's new" open over the blurred workspace, like a dialog.
        final news = showNews && !quick;
        final texting = !welcome && !blocked && (incomingText != null || composingText);
        final modal = !welcome && (blocked || news || texting);
        final body = welcome ? intro() : workspace(compact);
        // Quick drop opens over the dimmed window; verification still takes
        // the whole window.
        final dropping = quick && !welcome && !blocked && !riskPending;
        return Stack(children: [ExcludeFocus(excluding: modal || riskPending, child: Row(children: [
          if (wide) navigation(),
          Expanded(child: Column(children: [
            titleBar(!wide),
            if (!wide && !welcome) compactNav(),
            Expanded(child: SingleChildScrollView(
              controller: scroll,
              padding: EdgeInsets.fromLTRB(compact ? 16 : 42, 18, compact ? 16 : 42, 22),
              child: Center(child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: welcome ? 620 : 1080),
                child: AnimatedSwitcher(
                  duration: speed,
                  layoutBuilder: (current, previous) => Stack(alignment: Alignment.topCenter, children: [
                    for (final item in previous) IgnorePointer(child: item),
                    if (current != null) current,
                  ]),
                  child: KeyedSubtree(key: ValueKey((welcome, tab, advanced, security)), child: body),
                ),
              )),
            )),
            if (box.maxHeight > 500) footer(),
          ])),
        ])),
          // Below the title bar, so the window can still be moved and closed.
          if (modal && !riskPending) Positioned.fill(top: 48, child: OverlayWindow(
            key: ValueKey(blocked ? 'prompt' : texting ? (incomingText != null ? 'text-in' : 'text-out') : 'news'),
            light: light,
            maxWidth: texting ? 560 : 620,
            onDismiss: blocked ? null : texting
                ? () => update(() { if (incomingText != null) { incomingText = null; } else { composingText = false; } })
                : _News(this).closeNews,
            child: blocked ? _Transfers(this).sessionPrompt() : texting ? textWindow() : _News(this).newsPanel(),
          )),
          // First of all: the development-build warning, below the title bar.
          if (riskPending) Positioned.fill(top: 48, child: RiskNotice(
            english: !polish, light: light, version: appVersion,
            onAccept: () {
              update(() => riskPending = false);
              unawaited(persist('riskAccepted', appVersion));
              // Discovery waits for the warning to be accepted.
              if (!welcome && autoDiscover && socket == null) unawaited(startDiscovery());
            },
            onQuit: () async {
              await windowManager.destroy();
              exit(0);
            },
          )),
          // Below the title bar, so the window can still be moved and closed.
          if (dropping) Positioned.fill(top: 48, child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: speed,
            curve: Curves.easeOutCubic,
            builder: (context, t, child) => Opacity(opacity: t, child: Transform.scale(scale: .97 + .03 * t, child: child)),
            child: Stack(children: [
              Positioned.fill(child: Veil(
                key: const ValueKey('quick-barrier'),
                light: light,
                onDismiss: _DesktopActions(this).toggleQuick,
              )),
              Center(child: Padding(
                padding: const EdgeInsets.all(20),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: 540, maxHeight: max(320, box.maxHeight - 88)),
                  child: _Transfers(this).quickPanel(),
                ),
              )),
            ]),
          )),
        ]);
      }))),
    );
  }

  // Text sharing windows (text_share.dart).
  Widget textWindow() {
    String address;
    try { address = connection?.remoteAddress.address ?? ''; } catch (_) { address = ''; }
    final name = address.isEmpty ? tr('drugie urządzenie', 'the other device') : sessionPeerName(address);
    final text = incomingText;
    if (text != null) {
      return ReceivedTextCard(english: !polish, light: light, accent: accent, peerName: name, text: text,
        onCopy: () => unawaited(copyIncomingText()), onClose: () => update(() => incomingText = null));
    }
    return TextComposer(english: !polish, light: light, accent: accent, peerName: name,
      onSend: sendText, onClose: () => update(() => composingText = false));
  }

  Widget logo(bool small) {
    final style = TextStyle(fontSize: small ? 17 : 30, letterSpacing: -1, fontWeight: FontWeight.w900);
    return FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        _BrandMark(small ? 23 : 41), SizedBox(width: small ? 7 : 12),
        Text('MOST', style: style), Text('.', style: style.copyWith(color: accent)),
      ]));
  }
  Widget titleBar(bool showName) => SizedBox(height: 48, child: Row(children: [
    Expanded(child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: customFrame ? (_) => unawaited(windowManager.startDragging()) : null,
      onDoubleTap: customFrame ? _layout.toggleMaximize : null,
      child: Padding(padding: const EdgeInsets.only(left: 14), child: showName ? logo(true) : const SizedBox.expand()),
    )),
    IconButton(
      tooltip: tr('Zmień motyw', 'Change theme'),
      onPressed: () => chooseTheme(light ? 'dark' : 'light'),
      icon: Icon(light ? Icons.dark_mode_outlined : Icons.light_mode_outlined, size: 20),
    ),
    if (customFrame) ...[
      VerticalDivider(indent: 14, endIndent: 14, color: edge),
      IconButton(tooltip: tr('Minimalizuj', 'Minimize'), onPressed: () => windowManager.minimize(),
        icon: const Icon(Icons.remove, size: 19)),
      IconButton(tooltip: tr('Zmień rozmiar', 'Maximize or restore'),
        onPressed: _layout.toggleMaximize, icon: const Icon(Icons.crop_square, size: 18)),
      IconButton(tooltip: toTray ? tr('Ukryj w zasobniku', 'Hide in tray') : tr('Zamknij', 'Close'), onPressed: () {
        // Closing without the tray ends MOST: nearby devices drop it at once.
        if (!toTray) sayGoodbye();
        unawaited(windowManager.close());
      },
        hoverColor: const Color(0xffb93335), icon: const Icon(Icons.close, size: 19)),
    ],
  ]));

  List<(int, IconData, String)> get menu => [
    (1, Icons.send_outlined, tr('Wyślij', 'Send')),
    (0, Icons.file_download_outlined, tr('Odbierz', 'Receive')),
    (2, Icons.history, tr('Historia', 'History')),
    (4, Icons.bolt_outlined, tr('Szybki zrzut', 'Quick drop')),
    (3, Icons.settings_outlined, tr('Ustawienia', 'Settings')),
  ];

  Widget navItem((int, IconData, String) item, {bool small = false}) {
    final active = tab == item.$1;
    final ink = active ? accent : muted;
    final label = Text(item.$3, style: TextStyle(
      color: ink, fontWeight: active ? FontWeight.w700 : FontWeight.w500, fontSize: small ? 14 : 16));
    return Semantics(selected: active, button: true, child: Material(
      color: active ? tint : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: item.$1 == 4 ? _DesktopActions(this).toggleQuick : () => navigate(item.$1),
        child: Padding(padding: EdgeInsets.symmetric(vertical: small ? 10 : 14, horizontal: small ? 3 : 16),
          child: small
              ? Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(item.$2, color: ink, size: 20),
                  const SizedBox(height: 4),
                  FittedBox(fit: BoxFit.scaleDown, child: label),
                ])
              : Row(children: [
                  Icon(item.$2, color: ink, size: 23),
                  const SizedBox(width: 14),
                  Flexible(child: label),
                ])),
      ),
    ));
  }
  Widget compactNav() => Row(children: [
    for (final item in menu) Expanded(child: navItem(item, small: true)),
  ]);

  Widget navigation() => Container(
    width: 226,
    decoration: BoxDecoration(color: side, border: Border(right: BorderSide(color: edge))),
    child: LayoutBuilder(builder: (context, limits) => SingleChildScrollView(
      child: ConstrainedBox(constraints: BoxConstraints(minHeight: limits.maxHeight),
        child: IntrinsicHeight(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 30),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(padding: const EdgeInsets.only(left: 10, bottom: 42), child: logo(false)),
            for (final item in menu) ...[
              if (item.$1 == 4) const Spacer(),
              navItem(item), const SizedBox(height: 7),
            ],
            Divider(height: 36, color: edge),
            Padding(padding: const EdgeInsets.only(left: 10), child: Text(tr('TO URZĄDZENIE', 'THIS DEVICE'),
              style: TextStyle(color: muted, fontSize: 11, letterSpacing: 1.2, fontWeight: FontWeight.w700))),
            const SizedBox(height: 14),
            Row(children: [
              const SizedBox(width: 10), const Icon(Icons.desktop_windows_outlined, size: 30),
              const SizedBox(width: 12), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(savedName, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.bold)),
                Text(addresses.isEmpty ? '—' : addresses.first, style: TextStyle(color: muted, fontSize: 13)),
              ])),
            ]),
          ]))),
      ),
    )),
  );

  Widget footer() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 13),
    decoration: BoxDecoration(border: Border(top: BorderSide(color: edge))),
    child: Row(children: [
      Icon(Icons.shield_outlined, size: 18, color: muted), const SizedBox(width: 8),
      Expanded(child: Text(tr('Transfer lokalny · bez chmury', 'Local transfer · no cloud'),
        style: TextStyle(fontSize: 13, color: muted))),
      Text('MOST · $appVersion', style: TextStyle(fontSize: 12, color: muted)),
    ]),
  );

  Widget card(Widget body, {Color? border}) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: border ?? edge)),
    child: body,
  );

  Widget intro() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 26),
    child: card(Column(children: [
      const SizedBox(height: 14),
      TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: .65, end: 1), duration: animate ? const Duration(milliseconds: 720) : Duration.zero,
        curve: Curves.easeOutBack,
        builder: (_, v, child) => Transform.rotate(angle: (1 - v) * -.5, child: Transform.scale(scale: v, child: child)),
        child: const _BrandMark(80),
      ),
      const SizedBox(height: 20),
      Text(tr('Witaj w MOST.', 'Welcome to MOST.'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 32, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      Text(tr('Różne urządzenia. Jedno połączenie.', 'Different devices. One connection.'), textAlign: TextAlign.center),
      const SizedBox(height: 25),
      Text(tr('Wykrywanie udostępnia nazwę urządzenia i adres IP w sieci lokalnej. Włącz je w zaufanej sieci. Swój wybór możesz zmienić w ustawieniach.',
        'Discovery shares your device name and IP address on the local network. Enable it on a trusted network. You can change this in Settings.'),
        textAlign: TextAlign.center, style: TextStyle(color: muted, height: 1.5)),
      const SizedBox(height: 26),
      Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 10, children: [
        OutlinedButton(onPressed: () => finishWelcome(false), child: Text(tr('Bez wykrywania', 'Skip discovery'))),
        FilledButton(onPressed: () => finishWelcome(true), child: Text(tr('Włącz i rozpocznij', 'Enable and start'))),
      ]),
      const SizedBox(height: 12),
    ])),
  );

  Widget workspace(bool compact) {
    final heading = switch (tab) {
      0 => tr('Odbierz pliki', 'Receive files'),
      2 => tr('Historia', 'History'),
      3 => tr('Ustawienia', 'Settings'),
      _ => tr('Wyślij pliki', 'Send files'),
    };
    final subtitle = switch (tab) {
      0 => tr('Sprawdź, kto chce Ci wysłać plik.', 'Check who wants to send you a file.'),
      2 => tr('Na tym urządzeniu · maksymalnie 50 wpisów', 'On this device · up to 50 entries'),
      3 => tr('Dostosuj MOST do swoich potrzeb.', 'Make MOST your own.'),
      _ => tr('Wybierz pliki i urządzenie w tej samej sieci.', 'Choose files and a device on your network.'),
    };
    final title = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(heading, style: TextStyle(fontSize: compact ? 27 : 34, letterSpacing: -1.1, fontWeight: FontWeight.w800)),
      const SizedBox(height: 5), Text(subtitle, style: TextStyle(color: muted, fontSize: 15)),
    ]);
    final network = tab == 1 || tab == 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (network && !compact)
        Row(children: [Expanded(child: title), const SizedBox(width: 8), _Transfers(this).discoverySwitch()])
      else ...[title, if (network) Align(alignment: Alignment.centerLeft, child: _Transfers(this).discoverySwitch())],
      const SizedBox(height: 20),
      if (connection != null || connecting) ...[_Transfers(this).sessionCard(), const SizedBox(height: 16)],
      if (tab == 3) settings()
      else if (tab == 2) historyPanel()
      else ...[
        if (tab == 1 && (files.isNotEmpty || transferPhase == 'idle'))
          _Transfers(this).fileArea(compact),
        if (tab == 0 && connection == null) _Transfers(this).receiveArea(),
        if (connection == null && !connecting) _Transfers(this).deviceList(),
        if (lastSavedPath != null) ...[
          const SizedBox(height: 14),
          SelectableText(tr('Ostatni zapis: ', 'Last saved: ') + lastSavedPath!, style: TextStyle(color: muted)),
          Align(alignment: Alignment.centerLeft, child: TextButton.icon(
            onPressed: () => _DesktopActions(this).openDirectory(File(lastSavedPath!).parent.path),
            icon: const Icon(Icons.folder_open), label: Text(tr('Otwórz folder pliku', 'Open containing folder')))),
        ],
      ],
    ]);
  }

  Widget historyPanel() => Column(children: [
    card(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SwitchListTile.adaptive(contentPadding: EdgeInsets.zero,
        title: Text(tr('Zapisuj historię lokalnie', 'Save history locally')),
        subtitle: Text(tr('Nazwa pliku, rozmiar, kierunek i czas. Bez ścieżek i adresów IP.',
          'File name, size, direction and time. No paths or IP addresses.')),
        value: keepHistory, onChanged: (v) => preference('keepHistory', v, () => keepHistory = v)),
      if (recent.isEmpty)
        Padding(padding: const EdgeInsets.symmetric(vertical: 22),
          child: Text(tr('Brak zakończonych transferów', 'No completed transfers'), textAlign: TextAlign.center))
      else ...[
        const SizedBox(height: 12),
        TextField(
          controller: searchHistory, focusNode: searchFocus,
          onChanged: (_) => update(() {}),
          decoration: InputDecoration(
            labelText: tr('Szukaj po nazwie pliku', 'Search file names'),
            prefixIcon: const Icon(Icons.search),
            suffixIcon: searchHistory.text.isEmpty ? null : IconButton(
              tooltip: tr('Wyczyść wyszukiwanie', 'Clear search'),
              onPressed: () => update(searchHistory.clear), icon: const Icon(Icons.close)),
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final filter in <bool?>[null, true, false])
            ChoiceChip(
              selected: historyDirection == filter,
              onSelected: (_) => update(() => historyDirection = filter),
              label: Text(filter == null ? tr('Wszystkie', 'All')
                  : filter ? tr('Odebrane', 'Received') : tr('Wysłane', 'Sent')),
            ),
        ]),
        const Divider(),
        if (historyMatches.isEmpty)
          Padding(padding: const EdgeInsets.all(18),
            child: Text(tr('Brak pasujących plików', 'No matching files'), textAlign: TextAlign.center)),
        for (final item in historyMatches) ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Stack(clipBehavior: Clip.none, children: [
            FileBadge(item.filename),
            Positioned(right: -4, bottom: -4, child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(color: panel, shape: BoxShape.circle),
              child: Icon(item.received ? Icons.south_rounded : Icons.north_rounded, size: 12, color: accent))),
          ]),
          title: Text(item.filename, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text('${item.received ? tr("Odebrano", "Received") : tr("Wysłano", "Sent")} · ${fileTypeLabel(item.filename, !polish)} · ${sizeLabel(item.bytes)} · ${item.at.toString().substring(0, 16)}'),
        ),
        OutlinedButton(onPressed: clearHistory, child: Text(tr('Wyczyść całą historię', 'Clear all history'))),
      ],
    ])),
  ]);

  void navigateAdvanced(bool open) {
    top();
    update(() => advanced = open);
  }

  void navigateSecurity(bool open) {
    top();
    update(() => security = open);
  }

  // Security centre: protections, the current connection, a self-test and
  // the security log of this session.
  Widget securityPage() {
    final code = verificationCode;
    final linked = connection != null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Align(alignment: Alignment.centerLeft, child: TextButton.icon(
        key: const ValueKey('security-back'),
        onPressed: () => navigateSecurity(false),
        icon: const Icon(Icons.arrow_back), label: Text(tr('Ustawienia', 'Settings')))),
      const SizedBox(height: 6),
      Text(tr('Bezpieczeństwo', 'Security'), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -.8)),
      Text(tr('Jak MOST chroni Twoje pliki i co działo się w tej sesji.', 'How MOST protects your files and what happened this session.'),
        style: TextStyle(color: muted)),
      const SizedBox(height: 16),
      SecurityCenter(
        english: !polish, light: light, accent: accent,
        protections: [
          ...sharedProtections(!polish),
          keyProtectionItem(!polish, identities, trust),
          SecurityItem(Icons.shield_outlined, tr('Oznaczenie „pobrano z sieci”', 'Mark of the Web'),
            tr('Odebrane pliki są traktowane jak pobrane z internetu: SmartScreen sprawdza programy, a Office otwiera dokumenty w Widoku chronionym.',
              'Received files are treated like downloads: SmartScreen checks programs and Office opens documents in Protected View.')),
          SecurityItem(Icons.system_update_alt, tr('Podpisane aktualizacje', 'Signed updates'),
            tr('Podpis RSA-4096 i podpisany manifest wersji; paczka jest sprawdzana jeszcze raz tuż przed instalacją.',
              'RSA-4096 signature and a signed version manifest; the package is checked again right before installing.')),
          SecurityItem(Icons.notifications_off_outlined, tr('Dyskretne powiadomienia', 'Discreet notifications'),
            tr('Powiadomienia Windows nie pokazują nazw plików ani kodów.', 'Windows notifications show no file names or codes.')),
        ],
        session: !linked ? const [] : [
          (tr('Urządzenie', 'Device'), linkedAddress ?? '—'),
          (tr('Stan', 'State'), verified
              ? tr('Kod potwierdzony na obu urządzeniach', 'Code confirmed on both devices')
              : tr('Czeka na porównanie kodu', 'Waiting for the code comparison')),
          if (code != null) (tr('Kod', 'Code'), [for (var i = 0; i < code.length; i += 4) code.substring(i, i + 4)].join(' ')),
          if (peerIdentity != null) (tr('Tożsamość', 'Identity'),
            '${peerTrusted ? tr('Zaufane urządzenie', 'Trusted device') : tr('Nowe urządzenie', 'New device')} · ${peerIdentity!.fingerprint}'),
          (tr('Protokół', 'Protocol'), 'MOST v3 · X25519 + HKDF-SHA256'),
          if (verified) (tr('Szyfrowanie', 'Encryption'), 'AES-256-GCM · $transportLabel'),
        ],
        trust: trust,
        ownFingerprint: identities.fingerprint,
        onNewIdentity: newIdentity,
        extraTests: [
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
    ]);
  }

  Widget infoRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(flex: 5, child: Text(label, style: TextStyle(color: muted))),
      const SizedBox(width: 12),
      Expanded(flex: 7, child: SelectableText(value, style: const TextStyle(fontWeight: FontWeight.w600))),
    ]),
  );

  // For people who want to look under the hood. Nothing here changes the
  // security of a session.
  Widget advancedSettings() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Align(alignment: Alignment.centerLeft, child: TextButton.icon(
      key: const ValueKey('advanced-back'),
      onPressed: () => navigateAdvanced(false),
      icon: const Icon(Icons.arrow_back), label: Text(tr('Ustawienia', 'Settings')))),
    const SizedBox(height: 6),
    card(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(tr('Transmisja', 'Transport'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
      SwitchListTile(contentPadding: EdgeInsets.zero, value: legacyMode,
        title: Text(tr('Tryb zgodności', 'Compatibility mode')),
        subtitle: Text(tr('Bloki 16 KiB w Base64 zamiast binarnych 64 KiB. Wolniej; tylko do szukania problemów ze starszymi wersjami.',
            '16 KiB Base64 blocks instead of binary 64 KiB. Slower; only for troubleshooting older versions.')),
        onChanged: connection != null ? null : (v) => preference('legacyMode', v, () => legacyMode = v)),
      const SizedBox(height: 6),
      infoRow(tr('Wykrywanie', 'Discovery'), 'UDP 45873 · ${translated(discoveryStatus)}'),
      infoRow(tr('Połączenie', 'Connection'), 'TCP 45874 · ${translated(connectionStatus)}'),
      infoRow(tr('Pakiety UDP', 'UDP packets'), 'TX $sentPackets · RX $receivedPackets'),
      infoRow(tr('Adresy IPv4', 'IPv4 addresses'), addresses.isEmpty ? '—' : addresses.join(', ')),
      infoRow(tr('Urządzenia w pobliżu', 'Nearby devices'), '${peers.length}'),
      Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: refreshNetwork,
        icon: const Icon(Icons.refresh, size: 18), label: Text(tr('Odśwież adresy', 'Refresh addresses')))),
    ])),
    const SizedBox(height: 16),
    card(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(tr('Protokół', 'Protocol'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      infoRow(tr('Uzgadnianie kluczy', 'Key exchange'), tr('X25519 + HKDF-SHA256, wersja 3: zobowiązanie klucza i podpisana tożsamość urządzenia', 'X25519 + HKDF-SHA256, version 3: key commitment and signed device identity')),
      infoRow(tr('Szyfrowanie', 'Encryption'), 'AES-256-GCM, ${tr("osobne klucze dla kierunków", "separate keys per direction")}'),
      infoRow(tr('Weryfikacja', 'Verification'), tr('16-znakowy kod na obu ekranach', '16-character code on both screens')),
      infoRow(tr('Bloki danych', 'Data blocks'), legacyMode ? '16 KiB Base64' : tr('64 KiB binarnie (16 KiB Base64 dla starszych wersji)', '64 KiB binary (16 KiB Base64 for older versions)')),
      infoRow(tr('Integralność', 'Integrity'), tr('SHA-256 całego pliku, sprawdzana przed zapisem', 'SHA-256 of the whole file, checked before saving')),
      infoRow(tr('Wersja', 'Version'), '$appVersion · build $appBuild'),
    ])),
    const SizedBox(height: 16),
    diagnosticsCard(),
    const SizedBox(height: 16),
    card(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text(tr('Dziennik sieci', 'Network log'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
        TextButton.icon(
          onPressed: networkLogs.isEmpty ? null : () async {
            await Clipboard.setData(ClipboardData(text: networkLogs.join('\n')));
            error(tr('Skopiowano dziennik.', 'Log copied.'));
          },
          icon: const Icon(Icons.copy, size: 17), label: Text(tr('Kopiuj', 'Copy'))),
      ]),
      Text(tr('Ostatnie zdarzenia UDP i TCP z tej sesji MOST. Zawiera adresy IP z sieci lokalnej.',
          'Recent UDP and TCP events of this MOST session. Contains local network IP addresses.'),
        style: TextStyle(color: muted, fontSize: 12.5)),
      const SizedBox(height: 8),
      if (networkLogs.isEmpty) Text(tr('Brak zdarzeń.', 'No events yet.'), style: TextStyle(color: muted))
      else for (final entry in networkLogs.take(40))
        Text(entry, style: TextStyle(fontSize: 12, color: muted, fontFamily: 'monospace')),
    ])),
  ]);

  // Stage times of the last transfers, in memory only.
  Widget diagnosticsCard() {
    final rows = transferDiag.records;
    Widget table(TransferRecord r) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final (label, value) in diagnosticRows(r, tr)) Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 5, child: Text(label, style: TextStyle(color: muted))),
          const SizedBox(width: 12),
          Expanded(flex: 6, child: Text(value, style: const TextStyle(fontWeight: FontWeight.w600))),
        ]),
      ),
    ]);
    return card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr('Diagnostyka transferu', 'Transfer diagnostics'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
      const SizedBox(height: 4),
      Text(tr('Dane tylko w pamięci, do zamknięcia MOST. Raport bez nazw plików, ścieżek, adresów IP, kodów i kluczy.',
        'Memory only, until MOST closes. The report has no file names, paths, IP addresses, codes or keys.'),
        style: TextStyle(color: muted)),
      const SizedBox(height: 12),
      if (rows.isEmpty)
        Text(tr('Brak danych. Wyślij lub odbierz plik, a pojawią się tu czasy poszczególnych etapów.',
          'No data yet. Send or receive a file to see the time of each stage.'))
      else ...[
        Text(tr('Ostatni transfer', 'Latest transfer'), style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        ConstrainedBox(constraints: const BoxConstraints(maxWidth: 620), child: table(rows.first)),
        if (rows.length > 1) ...[
          const SizedBox(height: 8),
          for (final r in rows.skip(1)) Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text('${r.sent ? tr('Wysłano', 'Sent') : tr('Odebrano', 'Received')} · ${sizeLabel(r.size)} · ${diagnosticSeconds(r.totalMs)}'),
              subtitle: Text(r.average == null ? (r.ok ? '—' : tr('Przerwany', 'Interrupted'))
                  : '${sizeLabel(r.average!)}/s${r.ok ? '' : ' · ${tr('przerwany', 'interrupted')}'}', style: TextStyle(color: muted)),
              children: [ConstrainedBox(constraints: const BoxConstraints(maxWidth: 620), child: table(r))],
            ),
          ),
        ],
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(icon: const Icon(Icons.copy_outlined), label: Text(tr('Kopiuj raport', 'Copy report')),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: diagnosticReport(rows, 'Windows', tr)));
              error(tr('Skopiowano raport.', 'Report copied.'));
            }),
          OutlinedButton(onPressed: () => update(transferDiag.clear), child: Text(tr('Wyczyść', 'Clear'))),
        ]),
      ],
    ]));
  }

  // Every option is visible at once in a full-width control, so rows line
  // up regardless of label length. Same component as on Android.
  Widget settingChoice(String label, String selected, Map<String, String> values, ValueChanged<String> choose) =>
      Padding(padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          _Segmented(selected: values.containsKey(selected) ? selected : values.keys.first, values: values,
            onChanged: (value) { if (value != selected) choose(value); },
            animate: animate, track: bg, border: edge,
            highlight: tint, active: accent, idle: muted),
        ]));

  // Interrupted downloads: how long the received part is kept.
  Widget resumeCard() => card(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Text(tr('Przerwane transfery', 'Interrupted transfers'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
    const SizedBox(height: 6),
    Text(tr('Gdy połączenie zerwie się w trakcie odbioru, MOST zachowa odebraną część w ukrytym folderze. '
        'Wyślij ten sam plik ponownie, a transfer ruszy od miejsca przerwania. Cały plik jest nadal sprawdzany przez SHA-256.',
        'If the connection drops while receiving, MOST keeps the received part in a hidden folder. '
        'Send the same file again and the transfer continues where it stopped. The whole file is still checked with SHA-256.'),
      style: TextStyle(color: muted)),
    settingChoice(tr('Zachowuj odebraną część', 'Keep the received part'), '${partials.hours}', {
      '0': tr('Nie', 'Off'), '1': tr('1 godzinę', '1 hour'), '24': tr('24 godziny', '24 hours'),
    }, (value) => chooseResume(int.parse(value))),
    Row(children: [
      Expanded(child: Text(partials.count == 0
          ? tr('Brak niedokończonych plików', 'No unfinished files')
          : tr('Niedokończone: ${partials.count} · ${sizeLabel(partialBytes)}', 'Unfinished: ${partials.count} · ${sizeLabel(partialBytes)}'),
        style: TextStyle(color: muted))),
      TextButton.icon(
        key: const ValueKey('partials-clear'),
        onPressed: partials.count == 0 ? null : () async {
          await cleanPartials(all: true);
          error(tr('Usunięto niedokończone pliki.', 'Unfinished files deleted.'));
        },
        icon: const Icon(Icons.delete_outline, size: 18), label: Text(tr('Usuń', 'Delete'))),
    ]),
  ]));

  Widget settings() => security ? securityPage() : advanced ? advancedSettings() : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    card(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(controller: name, maxLength: 64,
        decoration: InputDecoration(labelText: tr('Nazwa urządzenia', 'Device name'), border: const OutlineInputBorder()),
        onSubmitted: (_) => saveName()),
      Align(alignment: Alignment.centerLeft,
        child: FilledButton(onPressed: saveName, child: Text(tr('Zapisz nazwę', 'Save name')))),
      const SizedBox(height: 12),
      settingChoice(tr('Język aplikacji', 'Language'), language,
        {'auto': tr('Systemowy', 'System'), 'pl':'Polski', 'en':'English'}, chooseLanguage),
      settingChoice(tr('Motyw', 'Theme'), appearance,
        {'auto': tr('Systemowy', 'System'), 'dark':tr('Ciemny', 'Dark'), 'light':tr('Jasny', 'Light')}, chooseTheme),
      SwitchListTile(contentPadding: EdgeInsets.zero, value: motion,
        title: Text(tr('Animacje i fale', 'Motion and waves')),
        onChanged: (v) => preference('motion', v, () => motion = v)),
      SwitchListTile(contentPadding: EdgeInsets.zero, value: autoDiscover,
        title: Text(tr('Wykrywanie przy uruchomieniu', 'Discovery on startup')),
        subtitle: Text(tr('Udostępnia nazwę i adres IP w sieci lokalnej.', 'Shares your name and IP on the local network.')),
        onChanged: (v) => preference('autoDiscover', v, () => autoDiscover = v)),
      SwitchListTile(contentPadding: EdgeInsets.zero, value: toTray,
        title: Text(tr('Zamykaj do zasobnika', 'Close to system tray')),
        subtitle: Text(tr('Przycisk × ukrywa okno. MOST nadal działa. Aby zakończyć, kliknij ikonę prawym przyciskiem.',
            'The × button hides the window. MOST keeps running. Right-click the tray icon to quit.')),
        onChanged: (v) => changeShell(tray: v)),
      SwitchListTile(contentPadding: EdgeInsets.zero, value: notices,
        title: Text(tr('Powiadomienia Windows', 'Windows notifications')),
        subtitle: Text(tr('Gdy okno jest w tle. Bez nazw plików i adresów IP. Włącza ikonę w zasobniku.',
            'While MOST is in the background. No file names or IPs. Enables the tray icon.')),
        onChanged: (v) => changeShell(notifications: v)),
      if (notices) Align(alignment: Alignment.centerLeft, child: TextButton.icon(
        icon: const Icon(Icons.notifications_outlined),
        onPressed: () => _DesktopActions(this).notifyShell('test'),
        label: Text(tr('Wyślij powiadomienie testowe', 'Show test notification')))),
      SwitchListTile(contentPadding: EdgeInsets.zero, value: sound,
        title: Text(tr('Dźwięk po zakończeniu transferu', 'Transfer completion sound')),
        onChanged: (v) => preference('sound', v, () => sound = v)),
    ])),
    const SizedBox(height: 16),
    card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr('Folder pobierania', 'Download folder'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      SelectableText(downloadDir.isEmpty ? tr('Pytaj przy odbiorze', 'Ask on receipt') : downloadDir),
      const SizedBox(height: 10),
      Text(tr('Wybierasz, czy przyjąć jeden plik, czy całą pokazaną listę.', 'You can accept one file or the displayed list.'), style: TextStyle(color: muted)),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton.icon(onPressed: chooseDirectory, icon: const Icon(Icons.folder_open),
          label: Text(tr('Wybierz folder', 'Choose folder'))),
        if (downloadDir.isNotEmpty) OutlinedButton(
          onPressed: () => _DesktopActions(this).openDirectory(downloadDir),
          child: Text(tr('Otwórz folder', 'Open folder'))),
        if (downloadDir.isNotEmpty) TextButton(
          onPressed: () => preference('downloadDir', '', () => downloadDir = ''),
          child: Text(tr('Pytaj przy odbiorze', 'Ask on receipt'))),
      ]),
    ])),
    const SizedBox(height: 16),
    resumeCard(),
    const SizedBox(height: 16),
    card(Material(color: Colors.transparent, child: ListTile(
      key: const ValueKey('security'),
      contentPadding: EdgeInsets.zero,
      leading: Icon(Icons.verified_user_outlined, color: accent),
      title: Text(tr('Bezpieczeństwo', 'Security'), style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(tr('Zabezpieczenia, test kryptografii na tym komputerze i dziennik zdarzeń.',
          'Protections, a cryptography self-test on this computer and the event log.')),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => navigateSecurity(true),
    ))),
    const SizedBox(height: 16),
    card(Material(color: Colors.transparent, child: ListTile(
      key: const ValueKey('advanced'),
      contentPadding: EdgeInsets.zero,
      leading: Icon(Icons.tune, color: accent),
      title: Text(tr('Ustawienia zaawansowane', 'Advanced settings'), style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(tr('Diagnostyka transferu i sieci, tryb zgodności, szczegóły protokołu.',
          'Transfer and network diagnostics, compatibility mode, protocol details.')),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => navigateAdvanced(true),
    ))),
    const SizedBox(height: 16),
    _Updates(this).updatesCard(),
    const SizedBox(height: 16),
    card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('MOST · $appVersion', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
      const Text('GUI 2.0 · 3mmajestic · build $appBuild'),
      const SizedBox(height: 8),
      OutlinedButton.icon(key: const ValueKey('about-news'), onPressed: () => update(() { showNews = true; newsNever = false; newsFromAbout = true; }),
        icon: const Icon(Icons.auto_awesome_outlined), label: Text(tr('Co nowego i dziennik zmian', "What's new and changelog"))),
      const SizedBox(height: 8),
      Text(tr('Suma SHA-256 potwierdza zgodność danych. Przed otwarciem pliku sprawdź, czy ufasz nadawcy.',
        'SHA-256 verifies data integrity. Make sure you trust the sender before opening a file.')),
      const SizedBox(height: 8),
      Text(tr('Prototyp bez audytu. Testuj w zaufanej sieci na plikach bez poufnych danych.',
        'Unaudited prototype. Use non-sensitive test files on a trusted network.'), style: TextStyle(color: muted)),
    ])),
  ]);
}

class _Segmented extends StatelessWidget {
  const _Segmented({required this.selected, required this.values, required this.onChanged,
    required this.animate, required this.track, required this.border, required this.highlight,
    required this.active, required this.idle});
  final String selected;
  final Map<String, String> values;
  final ValueChanged<String> onChanged;
  final bool animate;
  final Color track, border, highlight, active, idle;

  @override
  Widget build(BuildContext context) {
    final keys = values.keys.toList();
    final index = keys.indexOf(selected);
    final count = keys.length;
    final duration = animate ? const Duration(milliseconds: 200) : Duration.zero;
    final base = Theme.of(context).textTheme.labelLarge ?? const TextStyle();
    return ConstrainedBox(constraints: const BoxConstraints(maxWidth: 520), child: Container(
      height: 42,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: track, borderRadius: BorderRadius.circular(12), border: Border.all(color: border)),
      child: Stack(children: [
        if (index >= 0) AnimatedAlign(
          duration: duration, curve: Curves.easeOutCubic,
          alignment: Alignment(count == 1 ? 0 : -1 + 2 * index / (count - 1), 0),
          child: FractionallySizedBox(widthFactor: 1 / count, heightFactor: 1,
            child: DecoratedBox(decoration: BoxDecoration(color: highlight, borderRadius: BorderRadius.circular(9)))),
        ),
        Material(type: MaterialType.transparency, child: Row(children: [
          for (final key in keys) Expanded(child: Semantics(
            button: true, selected: key == selected, inMutuallyExclusiveGroup: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(9),
              onTap: () => onChanged(key),
              child: Center(child: AnimatedDefaultTextStyle(
                duration: duration,
                style: base.copyWith(color: key == selected ? active : idle, fontSize: 14,
                  fontWeight: key == selected ? FontWeight.w700 : FontWeight.w500),
                child: Text(values[key]!, maxLines: 1, overflow: TextOverflow.ellipsis),
              )),
            ),
          )),
        ])),
      ]),
    ));
  }
}
