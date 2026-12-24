part of 'main.dart';

// Security centre, shared by Windows and Android: what protects the user,
// the current connection, a self-test that really runs the cryptography on
// this device, and a log of security events of this session.
//
// The log lives only in memory: it disappears when MOST closes, and it never
// holds file names or contents.

enum SecurityLevel { ok, info, warning, blocked }

class SecurityEvent {
  SecurityEvent(this.level, this.pl, this.en) : at = DateTime.now();
  final DateTime at;
  final SecurityLevel level;
  final String pl, en;
}

class SecurityLog extends ChangeNotifier {
  static const limit = 100;
  final events = <SecurityEvent>[];

  void add(SecurityLevel level, String pl, String en) {
    events.insert(0, SecurityEvent(level, pl, en));
    if (events.length > limit) events.removeLast();
    notifyListeners();
  }

  void clear() {
    events.clear();
    notifyListeners();
  }

  int count(SecurityLevel level) => events.where((e) => e.level == level).length;
}

final securityLog = SecurityLog();

// Turns a session error into a log entry; ordinary disconnections are not
// security events and are skipped.
void logSecurityFailure(Object error, String address) {
  if (error is! FormatException) return;
  final (level, pl, en) = switch (error.message) {
    'Old peer' => (SecurityLevel.warning, 'Odrzucono starszy protokół (v1) z $address', 'Rejected the older protocol (v1) from $address'),
    'Invalid commitment' => (SecurityLevel.blocked, 'Klucz niezgodny z zobowiązaniem od $address. Połączenie przerwane.', 'Key did not match its commitment from $address. Connection stopped.'),
    'Invalid public key' => (SecurityLevel.blocked, 'Nieprawidłowy klucz od $address. Połączenie przerwane.', 'Invalid key from $address. Connection stopped.'),
    'Handshake timeout' => (SecurityLevel.warning, 'Urządzenie $address nie dokończyło uzgadniania kluczy w 15 s', 'Device $address did not finish the key exchange within 15 s'),
    'Invalid handshake' || 'Handshake frame too large' || 'Approval frame too large' =>
      (SecurityLevel.blocked, 'Niepoprawne uzgadnianie kluczy od $address', 'Malformed key exchange from $address'),
    'Invalid identity' => (SecurityLevel.blocked, 'Urządzenie $address nie potwierdziło tożsamości (zły podpis). Połączenie przerwane.', 'Device $address failed to prove its identity (bad signature). Connection stopped.'),
    'QR mismatch' => (SecurityLevel.blocked, 'Klucz urządzenia $address nie zgadza się z zeskanowanym kodem QR. Połączenie przerwane.', 'The key of $address does not match the scanned QR code. Connection stopped.'),
    'QR expired' => (SecurityLevel.warning, 'Odrzucono kod QR, który wygasł albo został już użyty ($address)', 'Rejected an expired or used QR code ($address)'),
    'Invalid approval' => (SecurityLevel.blocked, 'Niepoprawne potwierdzenie kodu od $address', 'Invalid code confirmation from $address'),
    'Unverified transfer' => (SecurityLevel.blocked, 'Zablokowano dane wysłane przed potwierdzeniem kodu', 'Blocked data sent before the code was confirmed'),
    'Hash mismatch' => (SecurityLevel.blocked, 'Niezgodna suma SHA-256: plik odrzucony i nie zapisany', 'SHA-256 mismatch: file rejected and not saved'),
    'Invalid offer' => (SecurityLevel.blocked, 'Odrzucono niepoprawną nazwę, rozmiar lub sumę pliku', 'Rejected an invalid file name, size or checksum'),
    'Unexpected binary frame' || 'Invalid chunk' || 'Invalid binary frame length' || 'Text frame too large' =>
      (SecurityLevel.blocked, 'Odrzucono niepoprawne dane od $address', 'Rejected malformed data from $address'),
    _ => (null, '', ''),
  };
  if (level != null) securityLog.add(level, pl, en);
}

class SecurityItem {
  const SecurityItem(this.icon, this.title, this.detail, {this.on = true});
  final IconData icon;
  final String title, detail;
  final bool on;
}

class SelfTest {
  const SelfTest(this.pl, this.en, this.run);
  final String pl, en;
  // Returns a short detail when it passes; throws when it fails.
  final Future<String> Function() run;
}

class SelfTestResult {
  SelfTestResult(this.test, this.passed, this.detail, this.ms);
  final SelfTest test;
  final bool passed;
  final String detail;
  final int ms;
}

String _hex(List<int> bytes) => bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

// Checks that really run the same code MOST uses for every connection.
List<SelfTest> coreSelfTests() => [
  SelfTest('Generator liczb losowych', 'Random number generator', () async {
    final random = Random.secure();
    final a = List<int>.generate(32, (_) => random.nextInt(256));
    final b = List<int>.generate(32, (_) => random.nextInt(256));
    if (a.toSet().length < 8 || _hex(a) == _hex(b)) throw StateError('weak');
    return 'Random.secure · 2 × 256 bit';
  }),
  SelfTest('SHA-256 (wektor testowy)', 'SHA-256 (test vector)', () async {
    final digest = await Sha256().hash(utf8.encode('abc'));
    if (_hex(digest.bytes) != 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad') {
      throw StateError('digest');
    }
    return 'FIPS 180-2 · "abc"';
  }),
  SelfTest('Uzgadnianie kluczy v3', 'Key exchange v3', () async {
    final toA = StreamController<String>(), toB = StreamController<String>();
    final fromB = StreamIterator(toA.stream), fromA = StreamIterator(toB.stream);
    Future<String?> read(StreamIterator<String> lines) async => await lines.moveNext() ? lines.current : null;
    try {
      final keys = await Future.wait([
        exchangeKeys(initiator: true, nextLine: () => read(fromB), sendLine: toB.add, active: () => true),
        exchangeKeys(initiator: false, nextLine: () => read(fromA), sendLine: toA.add, active: () => true),
      ]);
      final a = keys[0]!, b = keys[1]!;
      if (a.code != b.code || a.code.length != 16 ||
          _hex(await a.shared.extractBytes()) != _hex(await b.shared.extractBytes())) {
        throw StateError('mismatch');
      }
      return 'X25519 + HKDF-SHA256 · ${tr2('kody zgodne', 'codes match')}';
    } finally {
      // Cancel, not close: a paused iterator never receives the done event.
      await fromA.cancel();
      await fromB.cancel();
    }
  }),
  SelfTest('Ochrona przed podmianą klucza', 'Protection against a swapped key', () async {
    final toA = StreamController<String>(), toB = StreamController<String>();
    final fromB = StreamIterator(toA.stream), fromA = StreamIterator(toB.stream);
    Future<String?> read(StreamIterator<String> lines) async => await lines.moveNext() ? lines.current : null;
    final responder = exchangeKeys(initiator: false, nextLine: () => read(fromA),
        sendLine: toA.add, active: () => true);
    final committed = await (await X25519().newKeyPair()).extractPublicKey();
    final swapped = await (await X25519().newKeyPair()).extractPublicKey();
    toB.add('$handshakeCommitPrefix${base64Encode(await keyCommitment(committed.bytes))}');
    await read(fromB);
    toB.add('$handshakeKeyPrefix${base64Encode(swapped.bytes)}');
    try {
      await responder;
      throw StateError('accepted');
    } on FormatException catch (error) {
      if (error.message != 'Invalid commitment') rethrow;
      return tr2('podmieniony klucz odrzucony', 'swapped key rejected');
    } finally {
      // Cancel, not close: a paused iterator never receives the done event.
      await fromA.cancel();
      await fromB.cancel();
    }
  }),
  SelfTest('Szyfrowanie AES-256-GCM', 'AES-256-GCM encryption', () async {
    final random = Random.secure();
    final cipher = BinaryCipher(SecretKey(List<int>.generate(32, (_) => random.nextInt(256))));
    final clear = List<int>.generate(4096, (i) => i % 251);
    final aad = utf8.encode('MOST-selftest:1');
    final packet = await cipher.packet(clear, aad);
    final sealed = Uint8List.sublistView(packet, 5);
    if (_hex(await cipher.open(sealed, aad)) != _hex(clear)) throw StateError('roundtrip');
    return tr2('szyfrowanie i odszyfrowanie 4 KiB', '4 KiB encrypted and decrypted');
  }),
  SelfTest('Wykrywanie zmienionych danych', 'Detection of altered data', () async {
    final random = Random.secure();
    final cipher = BinaryCipher(SecretKey(List<int>.generate(32, (_) => random.nextInt(256))));
    final aad = utf8.encode('MOST-selftest:2');
    final packet = await cipher.packet(List<int>.filled(256, 7), aad);
    final tampered = Uint8List.fromList(Uint8List.sublistView(packet, 5));
    tampered[40] ^= 1;
    var rejected = 0;
    try {
      await cipher.open(tampered, aad);
    } catch (_) {
      rejected++;
    }
    // The same frame with another sequence number: a replayed frame.
    try {
      await cipher.open(Uint8List.sublistView(packet, 5), utf8.encode('MOST-selftest:3'));
    } catch (_) {
      rejected++;
    }
    if (rejected != 2) throw StateError('accepted');
    return tr2('zmieniony bit i powtórzona ramka odrzucone', 'flipped bit and replayed frame rejected');
  }),
  SelfTest('Tylko sieć lokalna', 'Local network only', () async {
    if (!localNetworkAddress(InternetAddress('192.168.1.20')) || !localNetworkAddress(InternetAddress('10.0.0.5')) ||
        localNetworkAddress(InternetAddress('8.8.8.8')) || localNetworkAddress(InternetAddress('2001:4860:4860::8888'))) {
      throw StateError('filter');
    }
    return tr2('adresy publiczne odrzucane', 'public addresses refused');
  }),
  SelfTest('Bezpieczne nazwy plików', 'Safe file names', () async {
    const bad = ['..\\Windows\\x.dll', '../.ssh/key', 'CON.txt', 'faktura\u202Efdp.exe', 'a:stream', '.most-part'];
    if (bad.any(validTransferName) || !validTransferName('zdjęcie z wakacji.jpg') ||
        reviewExtension('setup.exe') == null || reviewExtension('photo.jpg') != null) {
      throw StateError('names');
    }
    return tr2('ścieżki, nazwy zastrzeżone i ukryte rozszerzenia blokowane', 'paths, reserved names and hidden extensions blocked');
  }),
];

// Short bilingual text for test details; follows the language of the page.
bool _selfTestEnglish = false;
String tr2(String pl, String en) => _selfTestEnglish ? en : pl;

class SecurityCenter extends StatefulWidget {
  const SecurityCenter({super.key, required this.english, required this.protections, required this.session,
    this.extraTests = const [], this.trust, this.ownFingerprint, this.onNewIdentity,
    this.folderReady = false});
  final bool english;
  final List<SecurityItem> protections;
  // Label and value rows about the current connection; empty without one.
  final List<(String, String)> session;
  final List<SelfTest> extraTests;
  final TrustStore? trust;
  final Future<String>? ownFingerprint;
  // A folder for received files is set: needed to receive without asking.
  final bool folderReady;
  // Replaces this device's identity key; null hides the action.
  final Future<void> Function()? onNewIdentity;

  @override
  State<SecurityCenter> createState() => _SecurityCenterState();
}

class _SecurityCenterState extends State<SecurityCenter> {
  List<SelfTestResult>? results;
  bool running = false;
  // New identity key: the first tap asks, the second one does it.
  bool confirmingRenewal = false, renewing = false;

  Future<void> renewIdentity() async {
    final action = widget.onNewIdentity;
    if (action == null || renewing) return;
    setState(() => renewing = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() { renewing = false; confirmingRenewal = false; });
    }
  }

  Widget renewalControls() {
    if (widget.onNewIdentity == null) return const SizedBox.shrink();
    if (!confirmingRenewal) {
      return Align(alignment: Alignment.centerLeft, child: TextButton.icon(
        key: const ValueKey('identity-renew'),
        onPressed: () => setState(() => confirmingRenewal = true),
        icon: const Icon(Icons.autorenew_rounded, size: 18),
        label: Text(t('Nowy klucz tożsamości', 'New identity key'))));
    }
    return Container(
      margin: const EdgeInsets.only(top: 4, bottom: 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: look.inner, borderRadius: BorderRadius.circular(18)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(t('Nowy klucz zmieni odcisk tego urządzenia, zapomni wszystkie zaufane urządzenia i przerwie bieżące połączenie. Inne urządzenia przy następnym połączeniu poproszą o porównanie kodu. Zrób to np. przed sprzedażą albo oddaniem tego urządzenia.',
            'A new key changes this device\'s fingerprint, forgets all trusted devices and ends the current connection. Other devices ask to compare the code at the next connection. Do it, for example, before you sell or give away this device.'),
          style: const TextStyle(fontSize: 14, height: 1.4)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 6, children: [
          FilledButton(
            key: const ValueKey('identity-renew-confirm'),
            style: FilledButton.styleFrom(backgroundColor: riskRed, foregroundColor: Colors.white),
            onPressed: renewing ? null : renewIdentity,
            child: Text(renewing ? t('Tworzenie…', 'Creating…') : t('Utwórz nowy klucz', 'Create a new key'))),
          TextButton(
            onPressed: renewing ? null : () => setState(() => confirmingRenewal = false),
            child: Text(t('Anuluj', 'Cancel'))),
        ]),
      ]),
    );
  }

  String t(String pl, String en) => widget.english ? en : pl;

  Look get look => Look.of(context);
  Color get good => look.good;
  Color get warn => look.warn;
  Color get bad => look.bad;

  Future<void> runTests() async {
    if (running) return;
    _selfTestEnglish = widget.english;
    setState(() { running = true; results = []; });
    for (final test in [...coreSelfTests(), ...widget.extraTests]) {
      final clock = Stopwatch()..start();
      SelfTestResult result;
      try {
        final detail = await test.run().timeout(const Duration(seconds: 20));
        result = SelfTestResult(test, true, detail, clock.elapsedMilliseconds);
      } catch (error) {
        result = SelfTestResult(test, false, error.runtimeType.toString(), clock.elapsedMilliseconds);
      }
      if (!mounted) return;
      setState(() => results = [...?results, result]);
    }
    final passed = results!.where((r) => r.passed).length;
    final total = results!.length;
    securityLog.add(passed == total ? SecurityLevel.ok : SecurityLevel.warning,
        'Test bezpieczeństwa: zaliczono $passed z $total', 'Security self-test: $passed of $total passed');
    if (mounted) setState(() => running = false);
  }

  Widget panel(List<Widget> children) => Padding(padding: const EdgeInsets.only(bottom: 14), child: PanelTile(
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children)));

  Widget title(String value, [String? hint]) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(value, style: displayStyle(22)),
      if (hint != null) ...[const SizedBox(height: 4), Text(hint, style: TextStyle(color: muted, fontSize: 14, height: 1.4))],
    ]),
  );

  Color get muted => look.muted;

  Widget dot(Color color, IconData icon) => Container(
    width: 30, height: 30,
    decoration: BoxDecoration(color: color.withValues(alpha: .14), shape: BoxShape.circle),
    child: Icon(icon, size: 17, color: color));

  String _day(DateTime value) => value.toLocal().toString().substring(0, 16);

  // Receiving without a question, for one device (auto_receive.dart).
  Widget autoSwitch(TrustStore trust, TrustedDevice device) => SwitchListTile(
    key: ValueKey('trust-auto-${device.fingerprint}'),
    contentPadding: const EdgeInsets.only(left: 42),
    dense: true,
    value: device.auto,
    // It can always be turned off.
    onChanged: !widget.folderReady && !device.auto ? null : (value) {
      trust.receiveAlone(device.key, value);
      securityLog.add(SecurityLevel.info,
          value ? 'Włączono odbiór bez pytania od „${device.name}”' : 'Wyłączono odbiór bez pytania od „${device.name}”',
          value ? 'Turned on receiving without asking from “${device.name}”'
              : 'Turned off receiving without asking from “${device.name}”');
    },
    title: Text(t('Odbieraj bez pytania', 'Receive without asking'),
      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
    subtitle: Text(!widget.folderReady
        ? t('Najpierw wybierz folder pobierania w ustawieniach.', 'First choose a download folder in the settings.')
        : device.auto
        ? t('Zwykłe pliki trafiają od razu do folderu pobierania. Kto przejmie to urządzenie, też może je przysłać.',
            'Plain files go straight to the download folder. Whoever takes over this device can send them too.')
        : t('Teraz pytam o każdy transfer.', 'You are asked about every transfer.'),
      style: TextStyle(color: muted, fontSize: 13, height: 1.35)),
  );

  Widget trustedPanel(TrustStore trust) => panel([
    title(t('Zaufane urządzenia', 'Trusted devices'),
      t('Łączą się bez porównywania kodu, bo potwierdzają tożsamość podpisem. Urządzenie nieużywane przez 90 dni jest zapominane. Usuń urządzenie, którego już nie używasz albo nie masz.',
        'They connect without comparing the code because they prove their identity with a signature. A device unused for 90 days is forgotten. Remove a device you no longer use or own.')),
    FutureBuilder<String>(future: widget.ownFingerprint, builder: (context, snapshot) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text('${t('Odcisk tego urządzenia', 'This device\'s fingerprint')}: ${snapshot.data ?? '…'}',
        style: TextStyle(color: muted, fontSize: 13)),
    )),
    renewalControls(),
    if (trust.devices.isEmpty)
      Text(t('Brak. Przy porównywaniu kodu zaznacz „Zapamiętaj to urządzenie”.',
          'None yet. Tick “Remember this device” when comparing the code.'), style: TextStyle(color: muted))
    else ...[
      Padding(padding: const EdgeInsets.only(top: 6, bottom: 4), child: Text(
        t('Od swojego urządzenia możesz odbierać bez pytania. O programy, skrypty i inne pliki, które mogą coś uruchomić, Flit i tak zapyta.',
          'You can receive from your own device without being asked. Flit still asks about programs, scripts and other files that can run something.'),
        style: TextStyle(color: muted, fontSize: 14, height: 1.4))),
      for (final device in trust.devices) ...[Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          dot(good, Icons.verified_rounded),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(device.name, style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(device.fingerprint, style: TextStyle(color: muted, fontSize: 12.5, fontFamily: 'monospace')),
            Text(t('Dodano ${_day(device.added)} · ostatnio ${_day(device.seen)}',
                'Added ${_day(device.added)} · last seen ${_day(device.seen)}'), style: TextStyle(color: muted, fontSize: 12)),
          ])),
          IconButton(
            key: ValueKey('trust-remove-${device.fingerprint}'),
            tooltip: t('Usuń z zaufanych', 'Remove from trusted'),
            icon: Icon(Icons.delete_outline, color: bad),
            onPressed: () {
              trust.remove(device.key);
              securityLog.add(SecurityLevel.info, 'Usunięto zaufane urządzenie „${device.name}”',
                  'Removed the trusted device “${device.name}”');
            },
          ),
        ]),
      ), autoSwitch(trust, device)],
      const SizedBox(height: 4),
      Align(alignment: Alignment.centerLeft, child: TextButton(
        onPressed: () {
          trust.clear();
          securityLog.add(SecurityLevel.info, 'Usunięto wszystkie zaufane urządzenia', 'Removed all trusted devices');
        },
        child: Text(t('Usuń wszystkie', 'Remove all')))),
    ],
  ]);

  @override
  Widget build(BuildContext context) {
    final active = widget.protections.where((p) => p.on).length;
    final total = widget.protections.length;
    return ListenableBuilder(listenable: Listenable.merge([securityLog, if (widget.trust != null) widget.trust!]),
        builder: (context, _) {
      final blocked = securityLog.count(SecurityLevel.blocked);
      final testsFailed = results?.any((r) => !r.passed) ?? false;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // Summary
        Padding(padding: const EdgeInsets.only(bottom: 14), child: TileBox(
          key: const ValueKey('security-summary'),
          color: testsFailed ? riskRed : deviceTones.first.tile, ink: testsFailed ? Colors.white : tileInk,
          radius: 32, padding: const EdgeInsets.fromLTRB(24, 22, 24, 22),
          art: [if (!testsFailed) Positioned(right: -36, top: -10,
            child: LineIcon(Glyph.shield, size: 160, color: deviceTones.first.shade, weight: 1.6))],
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(testsFailed ? t('Test wykrył problem', 'The self-test found a problem') : t('Ochrona aktywna', 'Protection active'),
              style: displayStyle(34, weight: FontWeight.w800)),
            const SizedBox(height: 8),
            Text(t('$active z $total zabezpieczeń włączonych. Zablokowano w tej sesji: $blocked.',
                '$active of $total protections on. Blocked this session: $blocked.'),
              style: const TextStyle(fontSize: 15.5, height: 1.4, fontWeight: FontWeight.w500)),
          ]),
        )),
        // Protections
        panel([
          title(t('Zabezpieczenia', 'Protections'), t('Działają przy każdym połączeniu.', 'Active for every connection.')),
          for (final item in widget.protections) Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              dot(item.on ? good : warn, item.on ? Icons.check_rounded : Icons.remove_rounded),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(item.icon, size: 16, color: look.accent),
                  const SizedBox(width: 6),
                  Expanded(child: Text(item.title, style: const TextStyle(fontWeight: FontWeight.w700))),
                ]),
                Text(item.detail, style: TextStyle(color: muted, fontSize: 14, height: 1.4)),
              ])),
            ]),
          ),
        ]),
        // Connection
        panel([
          title(t('Bieżące połączenie', 'Current connection')),
          if (widget.session.isEmpty)
            Row(children: [
              dot(muted, Icons.link_off_rounded),
              const SizedBox(width: 12),
              Expanded(child: Text(t('Brak połączenia. Nowe urządzenie wymaga porównania kodu albo zeskanowania QR.',
                  'No connection. A new device needs its code compared or its QR code scanned.'), style: TextStyle(color: muted))),
            ])
          else
            for (final (label, value) in widget.session) Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(flex: 5, child: Text(label, style: TextStyle(color: muted))),
                const SizedBox(width: 10),
                Expanded(flex: 7, child: SelectableText(value, style: const TextStyle(fontWeight: FontWeight.w600))),
              ]),
            ),
        ]),
        if (widget.trust != null) trustedPanel(widget.trust!),
        // Self-test
        panel([
          title(t('Test bezpieczeństwa', 'Security self-test'),
            t('Uruchamia na tym urządzeniu tę samą kryptografię, której Flit używa przy połączeniu. Nic nie wysyła do sieci.',
              'Runs on this device the same cryptography Flit uses for a connection. Sends nothing over the network.')),
          for (final r in results ?? const <SelfTestResult>[]) Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              dot(r.passed ? good : bad, r.passed ? Icons.check_rounded : Icons.close_rounded),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t(r.test.pl, r.test.en), style: const TextStyle(fontWeight: FontWeight.w600)),
                Text('${r.detail} · ${r.ms} ms', style: TextStyle(color: muted, fontSize: 12.5)),
              ])),
            ]),
          ),
          if (running) const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: LinearProgressIndicator()),
          if (results != null && !running) Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              testsFailed
                ? t('Nie wszystkie testy przeszły. Nie przesyłaj ważnych plików i zgłoś to autorowi.',
                    'Not every test passed. Do not send important files and report this to the author.')
                : t('Wszystkie testy zaliczone (${results!.length}/${results!.length}).',
                    'All tests passed (${results!.length}/${results!.length}).'),
              style: TextStyle(color: testsFailed ? bad : good, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(height: 10),
          Align(alignment: Alignment.centerLeft, child: FilledButton.icon(
            key: const ValueKey('security-test'),
            onPressed: running ? null : runTests,
            icon: const Icon(Icons.play_arrow_rounded),
            label: Text(results == null ? t('Uruchom test', 'Run self-test') : t('Uruchom ponownie', 'Run again')),
          )),
        ]),
        // Log
        panel([
          title(t('Dziennik bezpieczeństwa', 'Security log'),
            t('Zdarzenia z tej sesji. Tylko w pamięci, bez nazw plików; znika po zamknięciu Flit.',
              'Events of this session. Memory only, without file names; gone when Flit closes.')),
          if (securityLog.events.isEmpty)
            Text(t('Brak zdarzeń. Pojawią się tu połączenia, weryfikacje, sprawdzone pliki i wszystko, co Flit zablokuje.',
                'No events yet. Connections, verifications, checked files and anything Flit blocks will appear here.'),
              style: TextStyle(color: muted))
          else ...[
            for (final e in securityLog.events.take(40)) Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                dot(switch (e.level) {
                  SecurityLevel.ok => good,
                  SecurityLevel.info => look.accent,
                  SecurityLevel.warning => warn,
                  SecurityLevel.blocked => bad,
                }, switch (e.level) {
                  SecurityLevel.ok => Icons.check_rounded,
                  SecurityLevel.info => Icons.info_outline_rounded,
                  SecurityLevel.warning => Icons.priority_high_rounded,
                  SecurityLevel.blocked => Icons.block_rounded,
                }),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(t(e.pl, e.en), style: const TextStyle(height: 1.3)),
                  Text(e.at.toLocal().toString().substring(11, 19), style: TextStyle(color: muted, fontSize: 12)),
                ])),
              ]),
            ),
            const SizedBox(height: 6),
            Align(alignment: Alignment.centerLeft, child: TextButton(
              onPressed: securityLog.clear, child: Text(t('Wyczyść dziennik', 'Clear log')))),
          ],
        ]),
        // Practices
        panel([
          title(t('Dobre praktyki', 'Good practice')),
          for (final (pl, en) in const [
            ('Zawsze porównuj wszystkie 16 znaków kodu na obu ekranach. Jeśli coś się różni, odrzuć połączenie.',
              'Always compare all 16 characters of the code on both screens. If anything differs, reject the connection.'),
            ('Przyjmuj tylko pliki, których się spodziewasz, od osób, którym ufasz.',
              'Accept only files you expect, from people you trust.'),
            ('Używaj Flit w zaufanej sieci domowej lub firmowej; w publicznym Wi-Fi wyłącz wykrywanie.',
              'Use Flit on a trusted home or work network; turn discovery off on public Wi-Fi.'),
            ('Aktualizuj Flit na obu urządzeniach: nowe wersje poprawiają bezpieczeństwo.',
              'Keep Flit updated on both devices: new versions improve security.'),
          ]) Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.only(top: 6, right: 10),
                child: Container(width: 6, height: 6, decoration: BoxDecoration(color: look.accent, shape: BoxShape.circle))),
              Expanded(child: Text(t(pl, en), style: const TextStyle(height: 1.4))),
            ]),
          ),
        ]),
      ]);
    });
  }
}

// Protections both apps share; each app adds its own platform ones.
List<SecurityItem> sharedProtections(bool english) {
  String t(String pl, String en) => english ? en : pl;
  return [
    SecurityItem(Icons.lock_outline, t('Szyfrowanie end-to-end', 'End-to-end encryption'),
      t('AES-256-GCM z osobnymi kluczami dla każdego kierunku i numerowanymi ramkami, więc przechwyconej ramki nie da się powtórzyć.',
        'AES-256-GCM with separate keys per direction and numbered frames, so a captured frame cannot be replayed.')),
    SecurityItem(Icons.handshake_outlined, t('Uzgadnianie kluczy v3', 'Key exchange v3'),
      t('X25519 + HKDF-SHA256 z zobowiązaniem klucza: napastnik pośrodku ma jedną szansę na 2^64.',
        'X25519 + HKDF-SHA256 with a key commitment: an attacker in the middle has a 1 in 2^64 chance.')),
    SecurityItem(Icons.devices_outlined, t('Zaufane urządzenia', 'Trusted devices'),
      t('Zapamiętane urządzenie potwierdza się podpisem Ed25519 nad każdą sesją; podróbka z tą samą nazwą wywołuje ostrzeżenie.',
        'A remembered device proves itself with an Ed25519 signature over every session; an impostor with the same name triggers a warning.')),
    SecurityItem(Icons.qr_code_2, t('Parowanie przez QR', 'QR pairing'),
      t('Kod QR niesie klucz urządzenia i jednorazowy token (10 minut). Zeskanowanie zastępuje porównanie kodu, a inny klucz po drugiej stronie przerywa połączenie.',
        'The QR code carries the device key and a one-time token (10 minutes). Scanning replaces the code comparison, and another key on the other side stops the connection.')),
    SecurityItem(Icons.block_outlined, t('Limit nieudanych prób', 'Failed attempt limit'),
      t('Po 5 nieudanych próbach połączenia w ciągu 10 minut (zły klucz, fałszywe potwierdzenie, niezgodny kod QR) adres jest blokowany na 10 minut.',
        'After 5 failed connection attempts within 10 minutes (a wrong key, a forged confirmation, a QR code that does not match) the address is blocked for 10 minutes.')),
    SecurityItem(Icons.pin_outlined, t('Weryfikacja kodem', 'Code verification'),
      t('16 znaków porównywanych na obu ekranach. Zanim obie strony potwierdzą kod, nie przechodzą żadne dane.',
        '16 characters compared on both screens. No data passes before both sides confirm the code.')),
    SecurityItem(Icons.lan_outlined, t('Tylko sieć lokalna', 'Local network only'),
      t('Połączenia z adresów publicznych są odrzucane, a urządzenie, które milczy, jest rozłączane po 15 s.',
        'Connections from public addresses are refused, and a silent device is disconnected after 15 s.')),
    SecurityItem(Icons.fact_check_outlined, t('SHA-256 przed zapisem', 'SHA-256 before saving'),
      t('Plik trafia na dysk dopiero wtedy, gdy suma całego pliku się zgadza.',
        'A file is saved only when the checksum of the whole file matches.')),
    SecurityItem(Icons.warning_amber_rounded, t('Ostrzeżenia przy ryzykownych plikach', 'Warnings for risky files'),
      t('Programy, skrypty, skróty, strony WWW i makra (ok. 120 typów) wymagają osobnego potwierdzenia.',
        'Programs, scripts, shortcuts, web pages and macros (about 120 types) need a separate confirmation.')),
    SecurityItem(Icons.cloud_off_outlined, t('Bez kont, chmury i telemetrii', 'No accounts, cloud or telemetry'),
      t('Pliki idą bezpośrednio między urządzeniami. Historia zapisuje najwyżej nazwy i rozmiary, nigdy treść ani kopie.',
        'Files go straight between devices. History keeps at most names and sizes, never contents or copies.')),
  ];
}

// Where this device's identity key is kept (trust.dart, vault.dart).
SecurityItem keyProtectionItem(bool english, IdentityStore identities, TrustStore trust) {
  String t(String pl, String en) => english ? en : pl;
  final vault = identities.protection;
  final list = trust.tampered
      ? t(' Lista zaufanych urządzeń nie zgadzała się ze swoim HMAC i została wyczyszczona.',
          ' The trusted-devices list did not match its HMAC and was cleared.')
      : t(' Lista zaufanych urządzeń jest chroniona HMAC-SHA256.', ' The trusted-devices list is protected by HMAC-SHA256.');
  return SecurityItem(Icons.key_outlined, t('Klucz tożsamości', 'Identity key'),
    (identities.temporary
        ? t('Sejf systemu jest chwilowo niedostępny: do ponownego uruchomienia działa klucz tymczasowy.',
            'The system vault is unavailable for now: a temporary key is used until Flit is restarted.')
        : vault == null
        ? t('Klucz jest w prywatnych ustawieniach aplikacji (sejf systemowy niedostępny).',
            'The key is in the app\'s private preferences (the system vault is unavailable).')
        : t('Zapieczętowany przez $vault: kopia danych aplikacji na innym koncie lub urządzeniu go nie otworzy.',
            'Sealed by $vault: a copy of the app\'s data on another account or device cannot open it.')) + list,
    on: vault != null && !trust.tampered);
}
