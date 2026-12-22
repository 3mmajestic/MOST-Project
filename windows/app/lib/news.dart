part of 'main.dart';

// "What's new" panel shown on start, like on Android. It returns on every
// start until the user ticks "Don't show again", which hides it until the
// next version. Settings → About opens it again. A connection prompt always
// takes its place: verification and file decisions come first.

typedef NewsLine = (String pl, String en);

class ChangeEntry {
  const ChangeEntry(this.version, this.date, this.items);
  final String version, date;
  final List<NewsLine> items;
}

const changelog = <ChangeEntry>[
  ChangeEntry('0.1.29-dev', '19.12.2026', [
    ('MOST nazywa się teraz Flit i ma nowe logo: skrzydło. To ta sama aplikacja: ustawienia, zaufane urządzenia i historia zostają, a połączenie z urządzeniem, które ma jeszcze MOST 0.1.27 / 0.3.29 lub nowszy, działa jak dotąd.',
      'MOST is now called Flit and has a new logo: a wing. It is the same app: settings, trusted devices and history stay, and connecting to a device that still has MOST 0.1.27 / 0.3.29 or newer works as before.'),
    ('Nowy klucz tożsamości w Ustawienia → Bezpieczeństwo, np. przed sprzedażą albo oddaniem urządzenia: zmienia odcisk, zapomina zaufane urządzenia, a inne urządzenia poproszą o porównanie kodu. Wymaga drugiego potwierdzenia.',
      'A new identity key in Settings → Security, for example before selling or giving away a device: it changes the fingerprint and forgets trusted devices, and other devices ask to compare the code. It needs a second confirmation.'),
    ('Zaufane urządzenie nieużywane przez 90 dni jest zapominane i przy następnym połączeniu znów porównasz kod.',
      'A trusted device unused for 90 days is forgotten, and the next connection compares the code again.'),
    ('Limit nieudanych prób: po 5 nieudanych próbach połączenia w ciągu 10 minut (zły klucz, fałszywe potwierdzenie, niezgodny kod QR) adres jest blokowany na 10 minut i trafia do dziennika bezpieczeństwa.',
      'Failed attempt limit: after 5 failed connection attempts within 10 minutes (a wrong key, a forged confirmation, a QR code that does not match) the address is blocked for 10 minutes and logged.'),
    ('Wysyłanie tekstu: kolejne teksty czekają na swoją kolej zamiast zastępować nieprzeczytany, a to, co piszesz, nie znika, gdy przyjdzie tekst, prośba o plik albo zerwie się połączenie.',
      'Text sharing: more texts wait their turn instead of replacing an unread one, and what you are typing stays when a text or a file request arrives or the connection drops.'),
    ('Poprawki: chwilowy błąd sejfu systemu nie zastępuje już klucza tożsamości nowym, kod QR na ekranie zawsze jest aktualny, a zaufane urządzenie łączy się bez powiadomienia o porównaniu kodu.',
      'Fixes: a passing failure of the system vault no longer replaces the identity key, the QR code on screen is always current, and a trusted device connects without a notice to compare the code.'),
    ('Cały przebieg połączenia (klucze, tożsamość, QR, potwierdzenie, ramki) jest teraz jednym wspólnym kodem z Androidem; kod Windows i Androida jest w jednym repozytorium.',
      'The whole connection flow (keys, identity, QR, approval, frames) is now one piece of code shared with Android; the Windows and Android code is in one repository.'),
    ('„Wyślij ponownie” w historii: plik wysłany od uruchomienia aplikacji wraca do kolejki jednym kliknięciem. Historia nadal nie zapisuje ścieżek ani kopii plików.',
      '“Send again” in the history: a file sent since the app was started goes back to the queue with one click. The history still stores no paths and no copies of files.'),
    ('Wysyłanie i odbieranie plików to teraz ten sam kod co na Androidzie. Plik zapisany tuż przed zerwaniem połączenia trafia do historii.',
      'Sending and receiving files is now the same code as on Android. A file saved just before the connection dropped appears in the history.'),
    ('Nowe testy z wrogim urządzeniem: błędne nazwy, rozmiary, dane i ramki zawsze kończą połączenie i nie zostawiają żadnego pliku.',
      'New tests with a hostile device: wrong names, sizes, data and frames always end the connection and leave no file behind.'),
    ('Okna nad aplikacją przyciemniają cały pasek boczny, więc logo nie jest już przecięte w połowie.',
      'Windows over the app dim the whole sidebar, so the logo is no longer cut in half.'),
  ]),
  ChangeEntry('0.1.28-dev', '18.12.2026', [
    ('Parowanie przez QR bez kodu: zeskanuj telefonem kod QR z komputera (albo odwrotnie) i gotowe. Kod niesie klucz urządzenia i jednorazowy token ważny 10 minut; jeśli po drugiej stronie odezwie się inny klucz, połączenie jest przerywane. Urządzenia od razu się zapamiętują.',
      'QR pairing without the code: scan the computer\'s QR code with the phone (or the other way round) and you are done. The code carries the device key and a one-time token valid for 10 minutes; if another key answers, the connection stops. The devices remember each other right away.'),
    ('Klucz tożsamości w sejfie systemu: Windows DPAPI, powiązany z Twoim kontem Windows (przeniesiony automatycznie przy pierwszym uruchomieniu). Lista zaufanych urządzeń jest chroniona HMAC-SHA256: zmieniona poza MOST zostaje wyczyszczona. Stan widać w Ustawienia → Bezpieczeństwo.',
      'The identity key in the system vault: Windows DPAPI, bound to your Windows account (moved automatically on the first start). The trusted-devices list is protected by HMAC-SHA256: if changed outside MOST it is cleared. See the state in Settings → Security.'),
    ('Szyfrowanie sesji jest teraz jednym, wspólnym kodem dla Windows i Androida, sprawdzanym tymi samymi testami (powtórzone, przestawione i odbite ramki są odrzucane).',
      'Session encryption is now one shared piece of code for Windows and Android, checked by the same tests (replayed, reordered and reflected frames are rejected).'),
  ]),
  ChangeEntry('0.1.27-dev', '18.12.2026', [
    ('Zaufane urządzenia: po pierwszym porównaniu kodu zaznacz „Zapamiętaj to urządzenie”, a następnym razem połączysz się bez kodu. Urządzenie potwierdza się podpisem Ed25519 nad każdą sesją; podróbka z tą samą nazwą dostaje czerwone ostrzeżenie. Listą zarządzasz w Ustawienia → Bezpieczeństwo.',
      'Trusted devices: tick “Remember this device” after the first code comparison and next time you connect without the code. The device proves itself with an Ed25519 signature over every session; an impostor with the same name gets a red warning. Manage the list in Settings → Security.'),
    ('Wysyłanie tekstu: link, notatkę lub zawartość schowka wyślesz przyciskiem „Wyślij tekst” w połączonej sesji. Tekst jest szyfrowany jak pliki, a odbiorca kopiuje go jednym kliknięciem. Nie trafia do historii ani dziennika.',
      'Text sharing: send a link, a note or the clipboard with “Send text” in a connected session. The text is encrypted like files and the recipient copies it with one click. It is not kept in the history or any log.'),
    ('Protokół w wersji 3: obie aplikacje trzeba zaktualizować razem.',
      'Protocol version 3: update both apps together.'),
    ('Foldery: przycisk „Dodaj folder” lub przeciągnięcie folderu pakuje go do ZIP (jak na Androidzie), bez skrótów i dowiązań, z zachowaniem pustych folderów.',
      'Folders: “Add folder” or dropping a folder packs it into a ZIP (as on Android), without links or junctions, keeping empty folders.'),
  ]),
  ChangeEntry('0.1.26-dev', '18.12.2026', [
    ('Nowa zakładka Ustawienia → Bezpieczeństwo: lista aktywnych zabezpieczeń, stan bieżącego połączenia (kod, protokół, szyfrowanie), test kryptografii uruchamiany na urządzeniu i dziennik zdarzeń bezpieczeństwa z tej sesji.',
      'New Settings → Security page: active protections, the state of the current connection (code, protocol, encryption), a cryptography self-test run on the device and a security event log for this session.'),
    ('Dziennik bezpieczeństwa jest tylko w pamięci i nie zawiera nazw plików; pokazuje m.in. połączenia, potwierdzone kody, sprawdzone pliki, odrzucone połączenia i zablokowane dane.',
      'The security log is memory-only and holds no file names; it shows connections, confirmed codes, checked files, refused connections and blocked data.'),
  ]),
  ChangeEntry('0.1.25-dev', '18.12.2026', [
    ('Okna „Co nowego” (także po aktualizacji), potwierdzenia kodu i odbioru pliku otwierają się teraz nad aplikacją, a nie jako osobny ekran.',
      '“What\'s new” (also after an update), code verification and file receive windows now open over the app instead of as a separate screen.'),
    ('Tło pod każdym oknem (także Szybki zrzut i ostrzeżenie o wersji rozwojowej) jest lekko rozmyte i przyciemnione.',
      'The background under every window (also Quick drop and the development build warning) is slightly blurred and dimmed.'),
  ]),
  ChangeEntry('0.1.24-dev', '18.12.2026', [
    ('Bezpieczeństwo: nowe uzgadnianie kluczy (wersja 2) z zobowiązaniem klucza. Napastnik w sieci ma jedną próbę na połączenie (szansa 1 na 2^64) zamiast możliwości dopasowania 16-znakowego kodu. Wymaga nowej wersji MOST na obu urządzeniach.',
      'Security: a new key exchange (version 2) with a key commitment. An attacker on the network gets one try per connection (a 1 in 2^64 chance) instead of being able to match the 16-character code. Needs the new MOST on both devices.'),
    ('Połączenia przychodzące tylko z adresów sieci lokalnej; urządzenie, które połączy się i milczy, jest rozłączane po 15 sekundach.',
      'Incoming connections only from local network addresses; a device that connects and stays silent is disconnected after 15 seconds.'),
    ('Odpowiedzi wykrywania są ograniczone (najwyżej jedna na sekundę dla adresu), a pakiety spoza sieci lokalnej są pomijane.',
      'Discovery replies are limited (at most one per second per address), and packets from outside the local network are ignored.'),
    ('Więcej typów plików, które mogą uruchomić kod (np. .html, .svg, .cer, skróty i makra Office), wymaga osobnego potwierdzenia.',
      'More file types that can run code (e.g. .html, .svg, .cer, shortcuts and Office macros) need a separate confirmation.'),
    ('Odebrane pliki dostają znacznik „pobrano z sieci” (Mark of the Web): SmartScreen sprawdzi program przed uruchomieniem, a Office otworzy dokument w Widoku chronionym.',
      'Received files get the Mark of the Web: SmartScreen checks a program before it runs, and Office opens a document in Protected View.'),
    ('Aktualizacje: podpisany manifest wiąże paczkę z wersją i numerem builda (starszej paczki nie da się podsunąć jako nowszej), a paczka jest sprawdzana ponownie tuż przed instalacją.',
      'Updates: a signed manifest binds the package to its version and build (an older package cannot be passed off as newer), and the package is checked again right before installing.'),
    ('Windows nie ładuje bibliotek DLL z bieżącego folderu (np. Pobrane).',
      'Windows never loads DLLs from the current folder (e.g. Downloads).'),
  ]),
  ChangeEntry('0.1.23-dev', '18.12.2026', [
    ('Przycisk „Zamknij” w ostrzeżeniu o wersji rozwojowej nie ucina się już na wąskim ekranie.',
      'The “Close” button in the development build warning no longer gets cut off on narrow screens.'),
  ]),
  ChangeEntry('0.1.22-dev', '18.12.2026', [
    ('Nowe powiadomienia w stylu MOST: pływająca karta na dole, na środku okna, z ikoną sukcesu, ostrzeżenia lub błędu.',
      'New MOST-style notices: a floating card at the bottom centre of the window, with a success, warning or error icon.'),
    ('Mniejsze i czytelniejsze ostrzeżenie o wersji rozwojowej, także przy dużej czcionce systemowej.',
      'A smaller, clearer development build warning, also with a large system font.'),
    ('Typ pliku przy nazwie: rodzaj i rozszerzenie (np. „Obraz · JPG”) w kolejce, prośbie o odbiór, sesji i historii; kolejka pokazuje łączny rozmiar.',
      'File type next to the name: kind and extension (e.g. “Image · JPG”) in the queue, receive request, session and history; the queue shows its total size.'),
    ('Komunikaty o połączeniu bez technicznego żargonu („Rozłączono” zamiast „Rozłączono TCP”).',
      'Connection messages without technical jargon (“Disconnected”).'),
  ]),
  ChangeEntry('0.1.21-dev', '18.12.2026', [
    ('Ostrzeżenie o wersji rozwojowej przy uruchomieniu: przed pierwszym użyciem każdej nowej wersji trzeba potwierdzić ryzyko (albo zamknąć aplikację).',
      'Development build warning at startup: before the first use of each new version you confirm the risk (or close the app).'),
  ]),
  ChangeEntry('0.1.20-dev', '18.12.2026', [
    ('Szybsze przygotowanie pliku: suma SHA-256 liczy się natywnie (sprzętowe instrukcje procesora) i rusza w tle od razu po wybraniu pliku, więc wysyłka zwykle nie czeka.',
      'Faster file preparation: SHA-256 is computed natively (the CPU\'s crypto instructions) and starts in the background as soon as a file is chosen, so sending usually does not wait.'),
    ('Ikony plików według rozszerzeń: zdjęcia, filmy, muzyka, archiwa, PDF, dokumenty, arkusze, prezentacje, kod i aplikacje.',
      'File icons by extension: photos, videos, music, archives, PDF, documents, spreadsheets, slides, code and apps.'),
    ('Okno Szybkiego zrzutu przewija się w całości i nie ucina listy urządzeń; przy aktywnym połączeniu lista jest ukryta.',
      'The Quick drop dialog scrolls as a whole and no longer cuts off the device list; while connected the list is hidden.'),
  ]),
  ChangeEntry('0.1.19-dev', '18.12.2026', [
    ('Wznawianie działa też po zamknięciu lub awarii aplikacji: MOST zapamiętuje odbierany plik od pierwszego bajtu, a nie dopiero przy zerwaniu połączenia.',
      'Resuming also works after the app is closed or crashes: MOST remembers a download from its first byte, not only when the connection drops.'),
  ]),
  ChangeEntry('0.1.18-dev', '18.12.2026', [
    ('Szybki zrzut: gdy urządzenie jest już połączone, upuść pliki w dowolnym miejscu okna, a zostaną wysłane do niego.',
      'Quick drop: when a device is already connected, drop files anywhere in the window to send them to it.'),
  ]),
  ChangeEntry('0.1.17-dev', '18.12.2026', [
    ('Szybki zrzut otwiera się jako okno na przyciemnionej aplikacji, z listą urządzeń jak na stronie. Kliknięcie obok zamyka je.',
      'Quick drop opens as a dialog over the dimmed app, with a device list like on the website. Clicking outside closes it.'),
    ('Dziennik zmian otwarty z ustawień nie ma już opcji „Nie pokazuj ponownie”; jest tylko przy pierwszym uruchomieniu po aktualizacji.',
      'The changelog opened from Settings no longer offers “Don’t show again”; it appears only on the first start after an update.'),
  ]),
  ChangeEntry('0.1.16-dev', '18.12.2026', [
    ('Połączone urządzenie nie znika z listy w trakcie sesji, więc widać jego nazwę zamiast „Drugie urządzenie”.',
      'The connected device stays listed during the session, so its name shows instead of “Other device”.'),
    ('Gdy port wykrywania lub połączeń zajmuje inny program, MOST mówi to wprost.',
      'When another program uses the discovery or connection port, MOST says so plainly.'),
  ]),
  ChangeEntry('0.1.15-dev', '18.12.2026', [
    ('Zmiana sieci nie czyści już listy urządzeń ani zaznaczenia, gdy tylko dochodzi nowy adres (VPN, WSL); połączone urządzenie zostaje na liście.',
      'A network change no longer clears the device list or the selection when only an address is added (VPN, WSL); the connected device stays listed.'),
    ('Długie zapisywanie nie kończy się limitem czasu: odbiorca podtrzymuje połączenie, także gdy okno zapisu na Androidzie jest otwarte dłużej.',
      'Long saves no longer time out: the recipient keeps the session alive, also while the Android save dialog stays open.'),
    ('Pozostałości po awarii lub wymuszonym zamknięciu w trakcie odbioru są usuwane przy starcie.',
      'Leftovers of a crash or a forced close during a download are removed at startup.'),
    ('Kontrola wolnego miejsca liczy zachowaną część tylko wtedy, gdy naprawdę zostanie wznowiona.',
      'The free space check counts a kept part only when it will really be continued.'),
  ]),
  ChangeEntry('0.1.14-dev', '17.12.2026', [
    ('Wznawianie przerwanych transferów: po zerwaniu połączenia wyślij plik ponownie, a odbiór ruszy od miejsca przerwania.',
      'Resuming interrupted transfers: after a dropped connection, send the file again and it continues where it stopped.'),
    ('Odebrana część jest trzymana w ukrytym folderze 1 lub 24 godziny (Ustawienia → Przerwane transfery). Cały plik nadal sprawdza SHA-256.',
      'The received part is kept in a hidden folder for 1 or 24 hours (Settings → Interrupted transfers). SHA-256 still checks the whole file.'),
    ('Sprawdzanie wolnego miejsca przed odbiorem; nadawca dowie się, dlaczego plik odrzucono.',
      'Free space is checked before receiving; the sender learns why the file was declined.'),
    ('Anulowanie widać po obu stronach jako anulowanie, a nie jako zerwane połączenie.',
      'A cancellation shows as a cancellation on both sides, not as a broken connection.'),
    ('Zmiana sieci Wi-Fi lub adresu jest wykrywana: lista urządzeń odświeża się od razu.',
      'A change of Wi-Fi network or address is detected: the device list refreshes at once.'),
    ('Urządzenia, które wyłączą wykrywanie lub zamkną MOST, znikają z listy od razu, pozostałe po 8 s ciszy zamiast 15.',
      'Devices that turn discovery off or close MOST leave the list at once, others after 8 s of silence instead of 15.'),
    ('Te same komunikaty o błędach w wersji Windows i Android.', 'The same error messages on Windows and Android.'),
  ]),
  ChangeEntry('0.1.13-dev', '17.12.2026', [
    ('Ekran nowości z wersją, etapem rozwoju i dziennikiem zmian.', 'This screen: version, development stage and changelog.'),
    ('Szybki zrzut jako okno nad aplikacją zamiast zmniejszania okna.', 'Quick drop opens over the app instead of shrinking the window.'),
    ('Widok połączenia pokazuje oba urządzenia; telefon ma nową ikonę.', 'The connection view shows both devices; phones have a new icon.'),
    ('Ustawienia zaawansowane: diagnostyka transferu i sieci, tryb zgodności, informacje o protokole.',
      'Advanced settings: transfer and network diagnostics, compatibility mode, protocol details.'),
    ('Paczka zawiera biblioteki Visual C++, więc MOST uruchomi się też na czystym Windows.',
      'The package includes the Visual C++ runtime, so MOST also starts on a clean Windows.'),
    ('Pewniejsza aktualizacja: kopia zapasowa plików i przywrócenie po błędzie, bez migającego okna PowerShell.',
      'Safer updates: a backup of the files and a restore after an error, without a flashing PowerShell window.'),
    ('Usunięto skróty klawiaturowe i przycisk języka z paska okna (język jest w Ustawieniach).',
      'Removed keyboard shortcuts and the language button from the title bar (language is in Settings).'),
  ]),
  ChangeEntry('0.1.12-dev', '17.12.2026', [
    ('Diagnostyka transferu: czasy etapów, prędkość średnia i najwyższa, anonimowy raport.',
      'Transfer diagnostics: stage times, average and peak speed, an anonymous report.'),
  ]),
  ChangeEntry('0.1.10-dev', '17.12.2026', [
    ('Aktualizator uruchamia MOST ponownie po instalacji nowej wersji.', 'The updater starts MOST again after installing a new version.'),
  ]),
  ChangeEntry('0.1.9-dev', '17.12.2026', [
    ('Nowy wybór języka i motywu, spójny z Androidem.', 'New language and theme picker, consistent with Android.'),
  ]),
  ChangeEntry('0.1.8-dev', '17.12.2026', [
    ('Aktualizacje z aplikacji: Ustawienia → Aktualizacje, paczki podpisane kluczem MOST.',
      'In-app updates: Settings → Updates, packages signed with the MOST key.'),
  ]),
  ChangeEntry('0.1.7-dev', '17.12.2026', [
    ('Suma SHA-256 liczona w tle: szybsze wysyłanie i odbiór dużych plików.', 'SHA-256 computed in the background: faster sending and receiving of large files.'),
  ]),
  ChangeEntry('0.1.3-dev', '16.12.2026', [
    ('GUI 2.0: nowy wygląd, fale, motyw jasny i ciemny.', 'GUI 2.0: new look, waves, light and dark theme.'),
  ]),
];

const _now = <NewsLine>[
  ('MOST nazywa się teraz Flit. To ta sama aplikacja: ustawienia i zaufane urządzenia zostają', 'MOST is now called Flit. It is the same app: settings and trusted devices stay'),
  ('Bezpieczeństwo: zaufane urządzenia, parowanie przez QR, klucz w sejfie systemu', 'Security: trusted devices, QR pairing, the key in the system vault'),
  ('Testy na prawdziwych urządzeniach i poprawki', 'Tests on real devices and fixes'),
];
const _next = <NewsLine>[
  ('Instalator dla Windows', 'An installer for Windows'),
];

extension _News on MostHomeState {
  void closeNews() {
    // Opened from About it is only a reminder: nothing is remembered.
    final never = newsNever && !newsFromAbout;
    update(() => showNews = newsFromAbout = false);
    if (never) unawaited(persist('newsSeen', appVersion));
  }

  Widget _bullet(String text, Color dot) => Padding(
    padding: const EdgeInsets.only(bottom: 7),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(padding: const EdgeInsets.only(top: 7, right: 10),
        child: Container(width: 6, height: 6, decoration: BoxDecoration(color: dot, shape: BoxShape.circle))),
      Expanded(child: Text(text, style: const TextStyle(height: 1.35))),
    ]),
  );

  List<Widget> changelogEntries({int? limit}) => [
    for (final entry in changelog.take(limit ?? changelog.length)) ...[
      Text('${entry.version} · ${entry.date}', style: TextStyle(color: accent, fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      for (final line in entry.items) _bullet(tr(line.$1, line.$2), muted),
      const SizedBox(height: 10),
    ],
  ];

  Widget newsPanel() => Padding(key: const ValueKey('news'), padding: const EdgeInsets.symmetric(vertical: 12),
    child: _Interface(this).card(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        BrandMark(44),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('Co nowego we Flit', "What's new in Flit"),
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -.5)),
          Text('${tr("Wersja", "Version")} $appVersion · build $appBuild', style: TextStyle(color: muted)),
        ])),
      ]),
      const SizedBox(height: 18),
      Text(tr('Teraz', 'Now'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
      const SizedBox(height: 8),
      for (final item in _now) _bullet(tr(item.$1, item.$2), accent),
      const SizedBox(height: 10),
      Text(tr('W planach', 'Next'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
      const SizedBox(height: 8),
      for (final item in _next) _bullet(tr(item.$1, item.$2), muted),
      const SizedBox(height: 8),
      Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: const ValueKey('news-log'),
          tilePadding: EdgeInsets.zero,
          initiallyExpanded: newsLogOpen,
          onExpansionChanged: (open) => newsLogOpen = open,
          textColor: light ? Colors.black87 : Colors.white,
          collapsedTextColor: light ? Colors.black87 : Colors.white,
          iconColor: muted,
          collapsedIconColor: muted,
          title: Text(tr('Dziennik zmian', 'Changelog'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16,
            color: light ? Colors.black87 : Colors.white)),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          children: changelogEntries(limit: 5),
        ),
      ),
      Text(tr('Wersja rozwojowa bez niezależnego audytu bezpieczeństwa. Testuj na plikach bez poufnych danych.',
          'Development build without an independent security audit. Test with non-sensitive files.'),
        style: TextStyle(color: muted, fontSize: 12.5)),
      const SizedBox(height: 8),
      // Only after an update, like on Android; not when opened from About.
      if (!newsFromAbout) CheckboxListTile(
        key: const ValueKey('news-never'),
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: newsNever,
        onChanged: (value) => update(() => newsNever = value ?? false),
        title: Text(tr('Nie pokazuj ponownie dla tej wersji', "Don't show again for this version")),
      ),
      const SizedBox(height: 6),
      Align(alignment: Alignment.centerRight, child: FilledButton(
        key: const ValueKey('news-close'),
        onPressed: closeNews,
        child: Text(tr('Zamknij', 'Close')),
      )),
    ])));
}
