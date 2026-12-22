part of 'main.dart';

extension _Mobile on MostHomeState {
  Widget card(Widget body) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: line)),
    child: body,
  );

  Widget heading(String text, String subtitle) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text(text, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 28, letterSpacing: -.8)),
    const SizedBox(height: 4), Text(subtitle, style: TextStyle(color: muted)),
    const SizedBox(height: 18),
  ]);

  Widget screen() {
    final theme = ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xffff793d),
        brightness: light ? Brightness.light : Brightness.dark).copyWith(primary: accent, surface: panel,
          onSurface: light ? const Color(0xff202126) : const Color(0xfff4f2ee), outline: line),
      scaffoldBackgroundColor: bg,
      appBarTheme: AppBarTheme(backgroundColor: bg, surfaceTintColor: Colors.transparent),
      navigationBarTheme: NavigationBarThemeData(backgroundColor: panel, height: 74,
        indicatorColor: light ? const Color(0xffffe8d9) : const Color(0xff382a25)),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
        backgroundColor: const Color(0xffff9e65), foregroundColor: const Color(0xff25160d),
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 18),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        textStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15))),
    );
    return Theme(data: theme, child: LayoutBuilder(builder: (_, limits) {
      final wide = limits.maxWidth >= 650 && limits.maxHeight > 390;
      if (booting) {
        return Scaffold(body: Center(child: TweenAnimationBuilder<double>(
          tween: Tween(begin: .6, end: 1.0), duration: MediaQuery.disableAnimationsOf(context) ?
              Duration.zero : const Duration(milliseconds: 540), curve: Curves.easeOutBack,
          builder: (_, v, child) => Transform.scale(scale: v, child: Transform.rotate(angle:(v-1)*.5, child: child)),
          child: const _BrandMark(90))));
      }
      final destinations = [
        (Icons.file_download_outlined, tr('Odbierz','Receive')),
        (Icons.send_outlined, tr('Wyślij','Send')),
        (Icons.settings_outlined, tr('Ustawienia','Settings')),
      ];
      void switchTab(int value) {
        navigate('');
        update(() => tab = value);
      }
      void back() => navigate(page == 'scan' ? 'link' : page == 'diagnostics' ? 'advanced' :
          page == 'changelog' ? 'about' : page == 'transferdiag' ? 'advanced' : '');
      final linked = connection != null && verified;
      final showSend = linked && currentPage.isEmpty && tab != 2 &&
          transferPhase == 'idle' && files.isNotEmpty;
      final body = AnimatedSwitcher(
        duration: motion && !MediaQuery.disableAnimationsOf(context) ? const Duration(milliseconds: 230) : Duration.zero,
        switchInCurve: Curves.easeOutCubic,
        layoutBuilder: (active, old) => Stack(fit: StackFit.expand, children: [
          for (final item in old) IgnorePointer(child:item),
          if (active != null) active,
        ]),
        transitionBuilder: (child,a) => FadeTransition(opacity:a,child:SlideTransition(
          position: Tween(begin: const Offset(.035,0),end:Offset.zero).animate(a),child:child)),
        child: currentPage == 'scan' && !_hasPrompt
            ? scanner()
            : currentPage == 'history'
            ? records()
            : SingleChildScrollView(key: ValueKey((currentPage,tab)), padding: const EdgeInsets.fromLTRB(18,10,18,28),
              child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth:750),
                child: Column(crossAxisAlignment:CrossAxisAlignment.stretch, children:[
                  ...switch(currentPage) {
                    'welcome' => onboarding(),
                    'advanced' => advanced(),
                    'diagnostics' => diagnostics(),
                    'profile' => [_ProfileEditor(hardware:hardwareModel,initial:profile,
                      enabled:shareModel,english:english,onSave:saveProfile)],
                    'about' => about(),
                    'security' => securityPage(),
                    'changelog' => changelogPage(),
                    'transferdiag' => transferDiagnostics(),
                    'link' => pairing(),
                    _ => tab == 2 ? settings() : transfer(tab == 1),
                  },
                ])))),
      );
      return _withSessionDialog(PopScope(
        canPop: page.isEmpty,
        onPopInvokedWithResult: (popped, result) {
          if (!popped && !_hasPrompt && !showNews && page.isNotEmpty) back();
        },
        child: Scaffold(
          appBar: AppBar(
            automaticallyImplyLeading:false,
            leading: page.isEmpty ? null : BackButton(onPressed:back),
            title: Row(children:[
              const _BrandMark(31), const SizedBox(width:9),
              Flexible(child:FittedBox(fit:BoxFit.scaleDown,child:Text.rich(TextSpan(text:'MOST',
                children:[TextSpan(text:'.',style:TextStyle(color:accent))]),
                style:const TextStyle(fontWeight:FontWeight.w900,fontSize:23,letterSpacing:-.8)))),
            ]),
            actions: [
              if (welcome) TextButton(onPressed: () => change('language',english?'pl':'en',()=>language=english?'pl':'en'),
                child:Text(english?'PL':'EN'))
              else if (page.isEmpty && tab != 2) ...[
                if (linked) ...[
                  Icon(Icons.verified_user_outlined, size: 18,
                    color: light ? const Color(0xff216c49) : const Color(0xff77dbac)),
                  const SizedBox(width: 6),
                ],
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: limits.maxWidth * .32),
                  child: FittedBox(fit: BoxFit.scaleDown, child: Text(
                    linked ? tr('Połączono','Connected') : tr('Wykrywanie','Discovery'),
                    style: TextStyle(color: linked || socket != null
                        ? light ? const Color(0xff216c49) : const Color(0xff77dbac)
                        : muted, fontSize: 14)))),
                if (linked)
                  IconButton(tooltip: tr('Rozłącz','Disconnect'), onPressed: disconnectConnection,
                    icon: const Icon(Icons.link_off))
                else
                  Switch(value: socket != null, onChanged: starting || connecting || connection != null ? null :
                    (on) { pulse(); if(on) { startDiscovery(); } else { stopDiscovery(); } }),
                const SizedBox(width:8),
              ],
            ],
          ),
          body: _Flow(
            enabled: motion,
            animate: widget.live && !_hasPrompt && currentPage != 'scan',
            child: SafeArea(child: Row(children:[
            if(wide && !welcome) NavigationRail(selectedIndex:tab, labelType:NavigationRailLabelType.all,
              onDestinationSelected:switchTab,destinations:[
                for(final d in destinations) NavigationRailDestination(icon:Icon(d.$1),label:Text(d.$2)),
              ]),
            Expanded(child: Column(children: [
              Expanded(child: body),
              if (showSend)
                Padding(padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                  child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 750),
                    child: SizedBox(width: double.infinity, child: FilledButton.icon(
                      onPressed: picking || sendFrame == null ? null : offerFile,
                      icon: const Icon(Icons.send_outlined),
                      label: Text('${tr("Wyślij","Send")} · ${files.length}'),
                    )))),
            ])),
          ]))),
          bottomNavigationBar: wide || welcome || page.isNotEmpty ? null : NavigationBar(
            selectedIndex:tab,onDestinationSelected:switchTab,destinations:[
              for(final d in destinations) NavigationDestination(icon:Icon(d.$1),label:d.$2),
            ]),
        ),
      ));
    }));
  }

  List<Widget> onboarding() => [
    const SizedBox(height:30),
    const Center(child:_BrandMark(76)),
    const SizedBox(height:25),
    heading(tr('Witaj w MOST.','Welcome to MOST.'),tr('Różne urządzenia. Jedno połączenie.','Different devices. One connection.')),
    card(Text(tr('Połącz oba urządzenia z zaufaną siecią Wi-Fi. Wykrywanie udostępnia nazwę i adres IP w sieci lokalnej. Porównaj cały kod przed potwierdzeniem.','Use a trusted Wi-Fi network. Discovery shares your name and IP on the local network. Compare the entire code before confirming.'))),
    const SizedBox(height:20),
    for(final enabled in [true,false]) TextButton(onPressed: () {
      change('autoDiscover', enabled, () { welcome=false; autoDiscover=enabled; });
      unawaited(persist('onboarded',true));
      if(enabled) startDiscovery();
    },child:Text(enabled ? tr('Włącz automatyczne wykrywanie','Enable automatic discovery') : tr('Zacznij bez wykrywania','Start without discovery'))),
  ];

  Widget rates() {
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch, children:[
      SizedBox(height:36,child:CustomPaint(painter:_Rates(List.of(speeds),accent))),
      const SizedBox(height:6),
      Text(liveStats,
        textAlign:TextAlign.center,style:TextStyle(color:muted,fontSize:13)),
    ]);
  }

  List<Widget> transfer(bool sending) => [
    heading(sending?tr('Wyślij pliki','Send files'):tr('Odbierz pliki','Receive files'),
      connection != null && verified
          ? '${tr("Drugie urządzenie","Connected device")} · ${connection!.remoteAddress.address}'
          : tr('Oba urządzenia muszą być w tej samej sieci.','Connect both devices to the same network.')),
    if (verified && transferPhase == 'idle' && transferStatus != 'Gotowy do transferu') ...[
      Text(translate(transferStatus), style: TextStyle(color: accent)),
      const SizedBox(height: 12),
    ],
    if (sending) ...[
      Container(width: double.infinity,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(20),
            border: Border.all(color: accent.withValues(alpha: .38)),
            gradient: RadialGradient(radius: .92, center: const Alignment(0, -.62),
              colors: [Color.alphaBlend(accent.withValues(alpha: .13), panel),
                panel.withValues(alpha: .48)])),
          padding:const EdgeInsets.fromLTRB(14, 18, 14, 10),
          child:Column(children:[
            if(files.isEmpty) const CustomPaint(size:Size(108,93),painter:_FolderPainter()),
            Text(files.isEmpty ? tr('Wybierz pliki albo cały folder.','Choose files or a whole folder.')
              : tr('Dodaj kolejne pliki do kolejki.','Add more files to the queue.'),style:TextStyle(color:muted)),
            const SizedBox(height:14),
            FilledButton.icon(onPressed:picking?null:pick,icon:const Icon(Icons.add),label:Text(tr('Wybierz pliki','Choose files'))),
            if (onIphone) TextButton.icon(onPressed: picking ? null : pickPhotos, icon: const Icon(Icons.photo_library_outlined, size: 19),
              label: Text(tr('Wybierz zdjęcia','Choose photos')))
            else TextButton.icon(onPressed:picking?null:()=>folderAction('zipFolder'),icon:const Icon(Icons.folder_zip_outlined,size:19),
              label:Text(tr('Dodaj folder jako ZIP','Add folder as ZIP'))),
            if (connection != null && verified && sendFrame != null)
              TextButton.icon(key: const ValueKey('text-open'), onPressed: () => update(() => composingText = true),
                icon: const Icon(Icons.short_text_rounded, size: 19), label: Text(tr('Wyślij tekst','Send text'))),
            if (picking) const LinearProgressIndicator(),
          ])),
      if(files.isNotEmpty) ...[
        ListTile(contentPadding:EdgeInsets.zero,title:Text('${tr("Kolejka","Queue")} · ${files.length} · ${sizeLabel(files.fold<int>(0,(sum,f)=>sum+f.size))}',style:const TextStyle(fontWeight:FontWeight.w700)),
          trailing:TextButton(onPressed:transferPhase=='idle'?()=>update(files.clear):null,child:Text(tr('Wyczyść','Clear')))),
        for(final f in files) ListTile(contentPadding:EdgeInsets.zero,
          leading:FileBadge(f.name),
          title:Text(f.name,maxLines:2,overflow:TextOverflow.ellipsis),
          subtitle:Text('${fileTypeLabel(f.name, english)} · ${sizeLabel(f.size)}',maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(color:validTransferSize(f.size) && validTransferName(f.name)?muted:accent)),
          trailing:IconButton(onPressed:transferPhase=='idle'?()=>update(()=>files.remove(f)):null,icon:const Icon(Icons.close))),
      ],
    ] else card(Column(children:[
      const PhoneIcon(size:56),
      const SizedBox(height:6),
      if(profile.model.isNotEmpty) Text(profile.model, textAlign:TextAlign.center, style:TextStyle(color:muted)),
      Text(savedName,textAlign:TextAlign.center,style:const TextStyle(fontSize:21,fontWeight:FontWeight.bold)),
      const SizedBox(height: 8),
      for(final address in addresses) SelectableText(address),
      const SizedBox(height: 4),
      TextButton.icon(onPressed:refreshNetwork,icon:const Icon(Icons.refresh),label:Text(tr('Odśwież adresy','Refresh addresses'))),
    ])),
    if (connection == null) ...[
      const SizedBox(height:20),
      Row(children:[
        Expanded(child:Text(tr('Urządzenia w pobliżu','Nearby devices'),style:const TextStyle(fontWeight:FontWeight.w700,fontSize:19))),
        IconButton(tooltip:tr('Odśwież','Refresh'),onPressed:socket==null?null:refreshDiscovery,icon:Icon(Icons.refresh,color:accent)),
      ]),
      const SizedBox(height:6),
      if(peers.isEmpty) card(Text(socket==null ? tr('Włącz wykrywanie na obu urządzeniach.','Enable discovery on both devices.') :
        tr('Szukam urządzeń z aplikacją MOST…','Looking for devices running MOST…'),style:TextStyle(color:muted))),
      for(final peer in peers.entries) Padding(padding:const EdgeInsets.only(bottom:10),child:Material(
        color:panel,shape:RoundedRectangleBorder(side:BorderSide(color:line),borderRadius:BorderRadius.circular(16)),
        child:InkWell(borderRadius:BorderRadius.circular(16),onTap:connecting?null:(){
          selectedPeer=peer.key;
          pulse();
          unawaited(connectPeer());
        },child:Padding(padding:const EdgeInsets.all(14),child:Row(children:[
          if(androidPeers.containsKey(peer.key)) const PhoneIcon(size:48)
          else CustomPaint(size:const Size(68,52),painter:_DevicePainter(RegExp('laptop|notebook',caseSensitive:false).hasMatch(peer.value.$1))),
          const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(peer.value.$1,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.bold,fontSize:16)),
            if(androidPeers[peer.key] case final phone?)
              Text(phone.model.isEmpty?'Android':phone.model,maxLines:2,overflow:TextOverflow.ellipsis,
                style:TextStyle(color:muted,fontSize:13)),
            Text(peer.value.$2,style:TextStyle(color:muted)),
            Text(tr('Niezweryfikowane','Unverified'),style:TextStyle(color:muted,fontSize:12)),
          ])),Icon(Icons.chevron_right,color:muted),
        ]))))),
      if(connecting || (socket!=null && connectionServer==null) || connectionStatus.startsWith('Nie udało'))
        hint(translate(connectionStatus),color:accent),
      if(socket==null && discoveryStatus!='Wyłączone') hint(translate(discoveryStatus)),
      const SizedBox(height:10),
      TextButton.icon(onPressed:()=>navigate('link'),icon:const Icon(Icons.qr_code_scanner),
        label:Text(tr('Połącz przez QR lub IP','Connect via QR or IP'))),
      hint(tr('Przed transferem porównaj cały kod na obu ekranach.','Compare the entire code on both screens before sending.'),top:2),
    ],
    if(lastSavedPath!=null) Padding(padding:const EdgeInsets.only(top:14),
      child:SelectableText('${tr("Ostatni zapis","Last save")} · ${onIphone ? lastSavedPath!.split('/Documents/').last : lastSavedPath}',style:TextStyle(color:muted,fontSize:13))),
  ];

  Widget scanner() => Stack(fit: StackFit.expand, children: [
    MobileScanner(key: const ValueKey('scanner'), onDetect: (scan) {
      unawaited(handlePairingScan(scan.barcodes
          .where((item) => item.format == BarcodeFormat.qrCode)
          .map((item) => item.rawValue)));
    }),
    Align(alignment: Alignment.bottomCenter, child: Padding(
      padding: const EdgeInsets.all(16),
      child: DecoratedBox(
        decoration: BoxDecoration(color: const Color(0xcc111215), borderRadius: BorderRadius.circular(14)),
        child: Padding(padding: const EdgeInsets.all(12), child: Text(
          tr('Skieruj aparat na jeden kod QR MOST.', 'Point the camera at one MOST QR code.'),
          textAlign: TextAlign.center, style: const TextStyle(color: Colors.white))),
      ),
    )),
  ]);

  List<Widget> pairing() => [
    heading(tr('Połącz urządzenia','Connect devices'), socket == null
        ? tr('Po zeskanowaniu kodu MOST włączy wykrywanie i połączy się bez porównywania kodu, a urządzenia się zapamiętają.',
            'Scanning a MOST code starts discovery and connects without comparing the code; the devices remember each other.')
        : tr('Po zeskanowaniu kodu MOST połączy się bez porównywania kodu, a urządzenia się zapamiętają.',
            'Scanning a MOST code connects without comparing the code; the devices remember each other.')),
    if (starting || connecting) ...[
      const LinearProgressIndicator(),
      const SizedBox(height: 12),
      Text('${tr("Łączenie z","Connecting to")} ${ip.text.trim()}…', textAlign: TextAlign.center),
    ] else ...[
      OutlinedButton.icon(onPressed:pairingBusy ? null : ()=>navigate('scan'),icon:const Icon(Icons.qr_code_scanner),label:Text(tr('Skanuj QR MOST','Scan MOST QR'))),
      const SizedBox(height:14),
      TextField(controller:ip,keyboardType:const TextInputType.numberWithOptions(decimal:true),
        decoration:const InputDecoration(labelText:'IPv4',hintText:'192.168.1.24',border:OutlineInputBorder())),
      const SizedBox(height:12),
      FilledButton(onPressed:pairingBusy?null:directConnect, child:Text(socket==null ?
        tr('Włącz wykrywanie i połącz','Enable discovery and connect'):tr('Połącz','Connect'))),
      const SizedBox(height:16),
      if(socket==null) hint(tr('Włącz wykrywanie, aby wyświetlić własny QR.','Enable discovery to display your QR.'),bottom:10),
      if(socket!=null) for(final address in addresses.where((a)=>localAddress(a)!=null)) ...[
        Center(child:QrImageView(data:pairingCodeFor(address) ?? '$pairingPrefix$address',size:200,backgroundColor:Colors.white)),
        Center(child:Text(address)), const SizedBox(height:18),
      ],
      TextButton(onPressed:refreshNetwork,child:Text(tr('Odśwież adresy','Refresh addresses'))),
    ],
  ];

  // A hint belongs to its switch: shown as the subtitle, never between rows.
  Widget toggle(String title,bool selected,ValueChanged<bool> choose,{String? hint}) =>
      SwitchListTile(contentPadding:EdgeInsets.zero,value:selected,onChanged:choose,title:Text(title),
        subtitle: hint == null ? null : Padding(padding: const EdgeInsets.only(top: 4),
          child: Text(hint, style: TextStyle(color: muted, fontSize: 12.5, height: 1.35))));
  Widget hint(String text, {Color? color, double top = 6, double bottom = 6}) => Padding(
    padding: EdgeInsets.only(top: top, bottom: bottom),
    child: Text(text, textAlign: TextAlign.center, style: TextStyle(color: color ?? muted, fontSize: 13, height: 1.35)));
  Widget route(String title,IconData icon,String target) => ListTile(contentPadding:EdgeInsets.zero,
    title:Text(title), leading:Icon(icon,color:accent), trailing:const Icon(Icons.chevron_right),onTap:()=>navigate(target));
  // Every option is visible at once, in a full-width control, so rows line
  // up regardless of label length. The highlight matches the navigation bar.
  Widget choice<T extends Object>(String label,T selected,Map<T,String> values,ValueChanged<T> choose) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
      const SizedBox(height: 8),
      _Segmented<T>(selected: selected, values: values, onChanged: (v) { if (v != selected) choose(v); },
        animate: motion && !MediaQuery.disableAnimationsOf(context),
        track: bg, border: line, highlight: light ? const Color(0xffffe8d9) : const Color(0xff382a25),
        active: accent, idle: muted),
    ]),
  );

  // Security centre: protections, the current connection, a self-test and
  // the security log of this session.
  List<Widget> securityPage() {
    final code = verificationCode;
    String? address;
    try { address = connection?.remoteAddress.address; } catch (_) { address = null; }
    return [
      heading(tr('Bezpieczeństwo','Security'),
        tr('Jak MOST chroni Twoje pliki i co działo się w tej sesji.','How MOST protects your files and what happened this session.')),
      SecurityCenter(
        english: english, light: light, accent: accent,
        protections: [
          ...sharedProtections(english),
          keyProtectionItem(english, identities, trust),
          if (onIphone) SecurityItem(Icons.folder_outlined, tr('Odebrane pliki zostają na iPhonie', 'Received files stay on this iPhone'),
            tr('Trafiają do folderu MOST w aplikacji Pliki. Ten folder jest wyłączony z kopii iCloud.',
              'They go to the MOST folder in the Files app. That folder is left out of iCloud backups.'))
          else ...[
          SecurityItem(Icons.backup_outlined, tr('Bez kopii w chmurze', 'No cloud backups'),
            tr('Ustawienia, historia i diagnostyka nie trafiają do automatycznej kopii zapasowej Androida.',
              'Settings, history and diagnostics are left out of Android\'s automatic backup.')),
          SecurityItem(Icons.system_update_alt, tr('Bezpieczne aktualizacje', 'Safe updates'),
            tr('SHA-256 pobranego pliku, a Android instaluje go tylko z tym samym kluczem podpisu co obecna aplikacja.',
              'SHA-256 of the download, and Android installs it only with the same signing key as the current app.')),
          SecurityItem(Icons.folder_off_outlined, tr('Prywatne części plików', 'Private partial files'),
            tr('Niedokończone pliki leżą w prywatnej pamięci MOST, niedostępnej dla innych aplikacji.',
              'Unfinished files stay in MOST\'s private storage, out of reach of other apps.')),
          ],
        ],
        trust: trust,
        ownFingerprint: identities.fingerprint,
        onNewIdentity: newIdentity,
        session: connection == null ? const [] : [
          (tr('Urządzenie', 'Device'), address ?? '—'),
          (tr('Stan', 'State'), verified
              ? tr('Kod potwierdzony na obu urządzeniach', 'Code confirmed on both devices')
              : tr('Czeka na porównanie kodu', 'Waiting for the code comparison')),
          if (code != null) (tr('Kod', 'Code'), [for (var i = 0; i < code.length; i += 4) code.substring(i, i + 4)].join(' ')),
          if (peerIdentity != null) (tr('Tożsamość', 'Identity'),
            '${peerTrusted ? tr('Zaufane urządzenie', 'Trusted device') : tr('Nowe urządzenie', 'New device')} · ${peerIdentity!.fingerprint}'),
          (tr('Protokół', 'Protocol'), 'MOST v3 · X25519 + HKDF-SHA256'),
          if (verified) (tr('Szyfrowanie', 'Encryption'), 'AES-256-GCM · $transportLabel'),
        ],
      ),
    ];
  }

  List<Widget> settings() => [
    heading(tr('Ustawienia','Settings'),tr('Dostosuj MOST do swoich potrzeb.','Make MOST your own.')),
    card(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      TextField(controller:name,maxLength:64,enabled:!savingName,onSubmitted:(_)=>save(),
        decoration:InputDecoration(labelText:tr('Nazwa urządzenia','Device name'),border:const OutlineInputBorder())),
      FilledButton(onPressed:savingName?null:save,child:Text(tr('Zapisz nazwę','Save name'))),
      route(tr('Model telefonu','Phone model'),Icons.smartphone,'profile'),
      const SizedBox(height:6),
      choice(tr('Język','Language'),language,{'pl':'Polski','en':'English'},(v)=>change('language',v,()=>language=v)),
      choice(tr('Motyw','Theme'),appearance,{'dark':tr('Ciemny','Dark'),'light':tr('Jasny','Light'),'auto':tr('Systemowy','System')},
        (v)=>change('appearance',v,()=>appearance=v)),
      const SizedBox(height:4),
      toggle(tr('Animacje i fale','Motion and waves'),motion,(v)=>change('motion',v,()=>motion=v)),
      toggle(tr('Wibracje','Haptics'),haptic,(v)=>change('haptic',v,()=>haptic=v)),
      toggle(tr('Wykrywanie przy starcie','Discovery on startup'),autoDiscover,(v)=>change('autoDiscover',v,()=>autoDiscover=v),
        hint: tr('Wykrywanie udostępnia nazwę i IP w sieci lokalnej.','Discovery shares your name and IP on the local network.')),
      if (!onIphone) toggle(tr('Postęp w powiadomieniu','Notification progress'),progressNotice,(v)=>change('progressNotice',v,()=>progressNotice=v)),
      if (!onIphone) toggle(tr('Czekaj na połączenia w tle','Wait for connections in the background'),backgroundListen,(v){
          change('backgroundListen',v,()=>backgroundListen=v);
          unawaited(setTransferService(false));
        },
        hint: tr('Gdy wykrywanie jest włączone, MOST zostaje dostępny po wyjściu z aplikacji i przy zablokowanym ekranie, '
          'z powiadomieniem o połączeniu i o pliku do akceptacji. W głębokim uśpieniu telefon może zniknąć z listy komputera.',
          'While discovery is on, MOST stays reachable after you leave the app and with the screen locked, '
          'and notifies you about connections and files to accept. In deep sleep the phone may drop off the computer\'s list.')),
    ])),
    const SizedBox(height:14),
    card(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text(tr('Folder pobierania','Download folder'),style:const TextStyle(fontWeight:FontWeight.bold,fontSize:17)),
      const SizedBox(height:4),
      Text(onIphone ? tr('Aplikacja Pliki → Na moim iPhonie → MOST','Files app → On My iPhone → MOST')
        : folderLabel.isEmpty?tr('Pytaj przy odbiorze','Ask on receipt'):folderLabel,style:TextStyle(color:muted)),
      const SizedBox(height:6),
      if (!onIphone) TextButton(onPressed:picking?null:()=>folderAction('chooseFolder'),child:Text(tr('Wybierz folder','Choose folder'))),
      if(folderLabel.isNotEmpty) TextButton(onPressed:()=>folderAction('forgetFolder'),child:Text(tr('Pytaj za każdym razem','Ask every time'))),
    ])),
    const SizedBox(height:14),
    resumeCard(),
    if (!onIphone) ...[const SizedBox(height:14), updatesCard()],
    const SizedBox(height:6),
    route(tr('Historia transferów','Transfer history'),Icons.history,'history'),
    route(tr('Bezpieczeństwo','Security'),Icons.verified_user_outlined,'security'),
    route(tr('Zaawansowane','Advanced'),Icons.tune,'advanced'),
    route(tr('O aplikacji','About'),Icons.info_outline,'about'),
  ];

  // Interrupted downloads: how long the received part is kept.
  Widget resumeCard() => card(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Text(tr('Przerwane transfery','Interrupted transfers'),style:const TextStyle(fontWeight:FontWeight.bold,fontSize:17)),
    const SizedBox(height:4),
    Text(tr('Gdy połączenie zerwie się w trakcie odbioru, MOST zachowa odebraną część w swoim prywatnym folderze. '
        'Wyślij ten sam plik ponownie, a transfer ruszy od miejsca przerwania. Cały plik jest nadal sprawdzany przez SHA-256.',
        'If the connection drops while receiving, MOST keeps the received part in its private folder. '
        'Send the same file again and the transfer continues where it stopped. The whole file is still checked with SHA-256.'),
      style:TextStyle(color:muted,fontSize:13,height:1.35)),
    choice(tr('Zachowuj odebraną część','Keep the received part'),partials.hours,
      {0:tr('Nie','Off'),1:tr('1 godzinę','1 hour'),24:tr('24 godziny','24 hours')},
      (v)=>unawaited(chooseResume(v))),
    Row(children:[
      Expanded(child:Text(partials.count==0
          ? tr('Brak niedokończonych plików','No unfinished files')
          : tr('Niedokończone: ${partials.count} · ${sizeLabel(partialBytes)}','Unfinished: ${partials.count} · ${sizeLabel(partialBytes)}'),
        style:TextStyle(color:muted))),
      TextButton(key:const ValueKey('partials-clear'),onPressed:partials.count==0?null:() async {
          await cleanPartials(all:true);
          if (mounted) error(tr('Usunięto niedokończone pliki.','Unfinished files deleted.'));
        },child:Text(tr('Usuń','Delete'))),
    ]),
  ]));

  List<Widget> advanced() => [
    heading(tr('Zaawansowane','Advanced'),tr('Historia i diagnostyka lokalna','Local history and diagnostics')),
    card(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      choice(tr('Limit historii','History limit'),capacity,{50:'50',100:'100',500:'500'},
      (v)=>change('capacity',v,(){capacity=v;trimHistory();})),
      const SizedBox(height:6),
      choice(tr('Usuń wpisy po','Delete entries after'),retention,
      {for(final n in [7,30,90]) n:'$n ${tr("dni","days")}',0:tr('Nigdy','Never')},
      (v)=>change('retention',v,(){retention=v;trimHistory();})),
    ])),
    const SizedBox(height:12),
    route(tr('Diagnostyka transferu','Transfer diagnostics'),Icons.speed,'transferdiag'),
    route(tr('Diagnostyka i logi','Diagnostics and logs'),Icons.network_check,'diagnostics'),
  ];

  // Stage times of the last transfers, in memory only.
  List<Widget> transferDiagnostics() {
    final rows = transferDiag.records;
    Widget table(TransferRecord r) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final (label, value) in diagnosticRows(r, tr)) Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 5, child: Text(label, style: TextStyle(color: muted))),
          const SizedBox(width: 12),
          Expanded(flex: 6, child: Text(value, textAlign: TextAlign.right,
            style: const TextStyle(fontWeight: FontWeight.w600))),
        ]),
      ),
    ]);
    return [
      heading(tr('Diagnostyka transferu','Transfer diagnostics'),
        tr('Etapy ostatnich transferów na tym urządzeniu','Stages of recent transfers on this device')),
      if (rows.isEmpty) card(Text(tr('Brak danych. Wyślij lub odbierz plik, a pojawią się tu czasy poszczególnych etapów.',
        'No data yet. Send or receive a file to see the time of each stage.'), style: TextStyle(color: muted)))
      else ...[
        Text(tr('Ostatni transfer','Latest transfer'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17)),
        const SizedBox(height: 8),
        card(table(rows.first)),
        if (rows.length > 1) ...[
          const SizedBox(height: 20),
          Text(tr('Wcześniejsze','Earlier'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17)),
          const SizedBox(height: 8),
          card(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final r in rows.skip(1)) Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 8),
                textColor: light ? Colors.black : Colors.white,
                collapsedTextColor: light ? Colors.black : Colors.white,
                iconColor: accent,
                collapsedIconColor: muted,
                title: Text('${r.sent ? tr('Wysłano','Sent') : tr('Odebrano','Received')} · ${sizeLabel(r.size)} · ${diagnosticSeconds(r.totalMs)}',
                  style: TextStyle(fontWeight: FontWeight.w600, color: light ? Colors.black : Colors.white)),
                subtitle: Text(r.average == null ? (r.ok ? '—' : tr('Przerwany','Interrupted'))
                    : '${sizeLabel(r.average!)}/s${r.ok ? '' : ' · ${tr('przerwany','interrupted')}'}',
                  style: TextStyle(color: muted, fontSize: 13)),
                children: [table(r)],
              ),
            ),
          ])),
        ],
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
          FilledButton.icon(key: const ValueKey('diag-copy'), icon: const Icon(Icons.copy_outlined),
            label: Text(tr('Kopiuj raport','Copy report')),
            onPressed: () async {
              pulse();
              await Clipboard.setData(ClipboardData(text: diagnosticReport(rows, mobileSystem, tr)));
              if (mounted) error(tr('Skopiowano raport.','Report copied.'));
            }),
          OutlinedButton(onPressed: () { pulse(); update(transferDiag.clear); }, child: Text(tr('Wyczyść','Clear'))),
        ]),
      ],
      hint(tr('Dane są tylko w pamięci tego urządzenia i znikają po zamknięciu MOST. Raport nie zawiera nazw plików, ścieżek, adresów IP, kodów ani kluczy.',
        'Data stays in this device\'s memory and disappears when MOST closes. The report has no file names, paths, IP addresses, codes or keys.'), top: 14),
    ];
  }

  List<Widget> diagnostics() => [
    heading(tr('Diagnostyka','Diagnostics'),'UDP 45873 · TX $sentPackets / RX $receivedPackets'),
    Text('TCP 45874 · ${translate(connectionStatus)}'),
    Text(translate(discoveryStatus)),
    TextButton(onPressed:()=>update(networkLogs.clear),child:Text(tr('Wyczyść dziennik','Clear log'))),
    for(final row in networkLogs) SelectableText(row,style:TextStyle(color:muted,fontSize:12)),
  ];

  Widget records() => _HistoryView(
    enabled: history,
    english: english,
    entries: List.unmodifiable(recent),
    onEnabled: (value) => change('history', value, () {
      history = value;
      trimHistory();
    }),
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
  );

  List<Widget> about() => [
    const SizedBox(height:22),
    const Center(child:_BrandMark(74)),const SizedBox(height:16),
    const Text('MOST · $appVersion', textAlign: TextAlign.center,
      style: TextStyle(fontSize:24,fontWeight:FontWeight.w800)),
    const SizedBox(height:4),
    Text('3mmajestic · $mobileSystem', textAlign: TextAlign.center, style: TextStyle(color: muted)),
    const SizedBox(height:24),
    card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr('Co nowego','What’s new'),style:const TextStyle(fontSize:20,fontWeight:FontWeight.bold)),
      const SizedBox(height:8),
      for (final item in changelog.first.items) _bullet(tr(item.$1, item.$2)),
    ])),
    const SizedBox(height:10),
    OutlinedButton.icon(key: const ValueKey('about-news'),
      onPressed: () => navigate('changelog'),
      icon: const Icon(Icons.history_edu_outlined), label: Text(tr('Etap rozwoju i dziennik zmian','Development stage and changelog'))),
    const SizedBox(height:18),
    SelectableText('https://3mmajestic.github.io/MOST-Website/',textAlign:TextAlign.center,style:TextStyle(color:accent)),
    const SizedBox(height:18),
    Text(tr('Prototyp bez audytu. Korzystaj z zaufanej sieci i plików bez poufnych danych.',
      'Unaudited prototype. Use a trusted network and non-sensitive files.'),style:TextStyle(color:muted)),
  ];
}

class _Segmented<T extends Object> extends StatelessWidget {
  const _Segmented({super.key, required this.selected, required this.values, required this.onChanged,
    required this.animate, required this.track, required this.border, required this.highlight,
    required this.active, required this.idle});
  final T selected;
  final Map<T, String> values;
  final ValueChanged<T> onChanged;
  final bool animate;
  final Color track, border, highlight, active, idle;

  @override
  Widget build(BuildContext context) {
    final keys = values.keys.toList();
    final index = keys.indexOf(selected);
    final count = keys.length;
    final duration = animate ? const Duration(milliseconds: 220) : Duration.zero;
    return Container(
      height: 46,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: track, borderRadius: BorderRadius.circular(14), border: Border.all(color: border)),
      child: Stack(children: [
        if (index >= 0) AnimatedAlign(
          duration: duration, curve: Curves.easeOutCubic,
          alignment: Alignment(count == 1 ? 0 : -1 + 2 * index / (count - 1), 0),
          child: FractionallySizedBox(widthFactor: 1 / count, heightFactor: 1,
            child: DecoratedBox(decoration: BoxDecoration(color: highlight, borderRadius: BorderRadius.circular(10)))),
        ),
        Material(type: MaterialType.transparency, child: Row(children: [
          for (final key in keys) Expanded(child: Semantics(
            button: true, selected: key == selected, inMutuallyExclusiveGroup: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => onChanged(key),
              child: Center(child: AnimatedDefaultTextStyle(
                duration: duration,
                style: TextStyle(color: key == selected ? active : idle, fontSize: 14,
                  fontWeight: key == selected ? FontWeight.w700 : FontWeight.w500),
                child: Text(values[key]!, maxLines: 1, overflow: TextOverflow.ellipsis),
              )),
            ),
          )),
        ])),
      ]),
    );
  }
}
