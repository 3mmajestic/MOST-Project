part of 'main.dart';

// "What's new" sheet shown on launch. It returns on every start until the
// user ticks "Don't show again", which hides it until the next version.
// It is also available from Settings → About. It never covers a session
// prompt: verification and file decisions always take priority.

typedef NewsLine = (String pl, String en);

class ChangeEntry {
  const ChangeEntry(this.version, this.date, this.items);
  final String version, date;
  final List<NewsLine> items;
}

const changelog = <ChangeEntry>[
  ChangeEntry('0.4.0-beta', '26.12.2026', [
    ('Flit przechodzi z wersji „dev” do bety. To nadal wersja do testów, bez niezależnego audytu bezpieczeństwa.',
      'Flit moves from “dev” versions to a beta. It is still a version for testing, without an independent security audit.'),
    ('Windows, Android i Linux mają teraz ten sam numer wersji.',
      'Windows, Android and Linux now have the same version number.'),
    ('Szyfrowanie i sposób przesyłania się nie zmieniły, więc Flit łączy się też z ostatnimi wersjami „dev”.',
      'The encryption and the way files are sent have not changed, so Flit also connects to the latest “dev” versions.'),
  ]),
  ChangeEntry('0.3.40-dev', '25.12.2026', [
    ('Wysyłanie do kilku urządzeń: zaznacz kółko na każdym z nich, a te same pliki i tekst pójdą do nich po kolei. Flit za każdym razem sprawdza klucz albo prosi o porównanie kodu. „Ponów nieudane” wysyła jeszcze raz tylko tam, gdzie nie ma potwierdzenia, że wszystko doszło. Odbiorcy nie muszą mieć nowej wersji.',
      'Sending to several devices: select the circle on each of them, and the same files and text go to them one after another. Flit checks the key or asks you to compare the code every time. “Try the rest again” sends only where there is no confirmation that everything arrived. The recipients do not need the new version.'),
    ('Flit zostaje widoczny, gdy sieć na chwilę zniknie, i sam wraca do szukania urządzeń. Szuka ich też bez routera, na przykład w hotspocie bez internetu. Zanik sieci nie kończy się już komunikatem „Błąd UDP”.',
      'Flit stays visible when the network disappears for a moment and goes back to looking for devices by itself. It also looks for them without a router, for example on a hotspot without internet. Losing the network no longer ends with “UDP error”.'),
    ('Gdy wybierzesz z listy urządzenie, a inne ma tę samą nazwę, Flit prosi o porównanie kodu przy każdym nowym połączeniu, także gdy wysyłasz tylko do jednego. Po zmianie nazwy zaufanego urządzenia pyta raz i zapamiętuje nową, jeśli zostawisz zaznaczone „Zapamiętaj to urządzenie”. Nadaj urządzeniom różne nazwy albo usuń stary wpis (Ustawienia → Bezpieczeństwo → Zaufane urządzenia), a przestanie pytać.',
      'When you pick a device from the list and another one has the same name, Flit asks you to compare the code on every new connection, also when you send to a single one. After a trusted device gets a new name it asks once and remembers it if “Remember this device” stays selected. Give the devices different names or remove the old entry (Settings → Security → Trusted devices), and it stops asking.'),
    ('Ekran „Odebrane!” nie znika już, gdy nadawca się rozłączy.',
      'The “Received!” screen no longer disappears when the sender disconnects.'),
    ('Naprawione: gdy druga osoba potwierdziła kod pierwsza, wybrane pliki i tekst czekały na liście zamiast ruszyć.',
      'Fixed: when the other person confirmed the code first, the chosen files and text stayed on the list instead of going.'),
  ]),
  ChangeEntry('0.3.39-dev', '24.12.2026', [
    ('Kafelek „Flit” w szybkich ustawieniach telefonu: jedno dotknięcie otwiera listę plików do wysłania. Aby go dodać, rozwiń górny panel telefonu, wejdź w edycję przycisków (zwykle ołówek) i przeciągnij „Flit” do używanych. Zablokowany telefon najpierw poprosi o odblokowanie.',
      'A “Flit” tile in the quick settings of the phone: one tap opens the list of files to send. To add it, pull down the panel at the top of the phone, edit its buttons (usually a pencil) and drag “Flit” to the active ones. A locked phone asks you to unlock it first.'),
    ('Miniatury zdjęć na liście do wysłania i po odebraniu zdjęcia. Flit robi je tylko w pamięci, a samego pliku nie zmienia.',
      'Photo previews on the list to send and after a photo arrives. Flit makes them in memory only and does not change the file.'),
    ('Odbiór bez pytania od Twoich zaufanych urządzeń. Włączasz go osobno przy każdym: Ustawienia → Bezpieczeństwo → Zaufane urządzenia. O programy, skrypty i inne pliki, które mogą coś uruchomić, Flit i tak zapyta. Rozpoznaje je po nazwie.',
      'Receiving without asking from your trusted devices. You turn it on for each one separately: Settings → Security → Trusted devices. Flit still asks about programs, scripts and other files that can run something. It recognises them by their name.'),
    ('Gdy folder pobierania zniknął albo Flit stracił do niego dostęp, dowiesz się o tym przed odbiorem, a nie dopiero na końcu. Miejsce na plik wskażesz wtedy w oknie telefonu.',
      'If the download folder is gone or Flit has lost access to it, you learn that before receiving, not at the very end. You then choose a place for the file in a window of the phone.'),
    ('Więcej rodzajów plików wymaga osobnego „Odbierz”, bo mogą coś uruchomić, na przykład programy dla Linuksa i skrypty popularnych programów.',
      'More kinds of files need an “Accept” of their own because they can run something, for example programs for Linux and scripts of popular programs.'),
  ]),
  ChangeEntry('0.3.38-dev', '24.12.2026', [
    ('Pliki o tej samej nazwie: numer trafia przed rozszerzenie, na przykład „Pobrane (1).zip” zamiast „Pobrane.zip (1)”. Dzięki temu łatwiej otworzysz taki plik na telefonie i komputerze.',
      'Files with the same name: the number goes before the extension, for example “Downloads (1).zip” instead of “Downloads.zip (1)”. That makes such a file easier to open on the phone and the computer.'),
  ]),
  ChangeEntry('0.3.37-dev', '24.12.2026', [
    ('Odbieranie dużych plików: Flit zapisuje dane na dysk większymi porcjami, więc robi to rzadziej. Sprawdzanie, czy plik dotarł w całości, jest takie samo. Ile zyskasz, zależy od sieci i urządzeń.',
      'Receiving large files: Flit writes data to storage in larger portions, so it does so less often. The check that a file arrived complete stays the same. How much you gain depends on the network and the devices.'),
  ]),
  ChangeEntry('0.3.36-dev', '23.12.2026', [
    ('Duże foldery: z telefonu wyślesz folder, który ma do 65 000 plików i folderów. Wcześniej limit wynosił 1000.',
      'Large folders: the phone can send a folder with up to 65,000 files and folders. The limit used to be 1,000.'),
    ('Udostępnianie do Flita przyjmuje naraz do 100 plików zamiast 50 i mówi, ile pominęło.',
      'Sharing to Flit takes up to 100 files at once instead of 50 and says how many it skipped.'),
    ('Zerwane połączenie: gdy drugie urządzenie zniknie z sieci, Flit sam to zauważy, zwykle po około półtorej minuty. Urządzenie uśpione na dłużej też może stracić połączenie.',
      'Lost connections: when the other device disappears from the network, Flit notices by itself, usually after about a minute and a half. A device that sleeps for longer may also lose its connection.'),
    ('Gdy drugie urządzenie nie przyjmie połączenia, Flit podpowie, że może być już połączone z innym.',
      'When the other device does not accept a connection, Flit points out that it may already be connected to another one.'),
  ]),
  ChangeEntry('0.3.35-dev', '23.12.2026', [
    ('Szybsze odbieranie dużych plików: Flit dużo sprawniej sprawdza, czy plik dotarł w całości. Samo sprawdzanie jest tak samo dokładne jak wcześniej. Ile zyskasz, zależy od sieci i urządzeń.',
      'Faster receiving of large files: Flit checks much more efficiently that a file arrived complete. The check itself is as strict as before. How much you gain depends on the network and the devices.'),
  ]),
  ChangeEntry('0.3.34-dev', '23.12.2026', [
    ('Do urządzenia idzie tylko to, co czekało, gdy go dotykasz albo skanujesz jego kod QR. Plik albo tekst dodany później, także przed potwierdzeniem połączenia, zostaje na ekranie startowym i czeka na osobne dotknięcie.',
      'A device gets only what was waiting when you tapped it or scanned its QR code. A file or a text added later, also before the connection is confirmed, stays on the start screen and waits for a tap of its own.'),
  ]),
  ChangeEntry('0.3.33-dev', '23.12.2026', [
    ('Link albo tekst z innej aplikacji: w przeglądarce dotknij Udostępnij i wybierz Flit, a potem urządzenie.',
      'A link or a text from another app: tap Share in the browser and choose Flit, then a device.'),
    ('Tekst za długi na jedną wiadomość wyślesz jednym przyciskiem jako plik .txt.',
      'A text too long for one message can be sent as a .txt file with one button.'),
    ('Wysłane pliki nie zajmują już miejsca drugi raz: Flit sam usuwa swoje kopie. Dla „Wyślij ponownie” zostaje najwyżej 500 MB najnowszych, większe pliki trzeba wybrać jeszcze raz. Oryginałów nie rusza.',
      'Sent files no longer take up space twice: Flit removes its own copies. Up to 500 MB of the newest stay for “Send again”; larger files have to be chosen once more. The originals are never touched.'),
    ('Powiadomienia zgadzają się z tym, co Flit właśnie robi.',
      'Notifications match what Flit is doing at the moment.'),
    ('Poprawki: wznawianie przerwanych plików jest pewniejsze.',
      'Fixes: resuming interrupted files is more reliable.'),
  ]),
  ChangeEntry('0.3.32-dev', '23.12.2026', [
    ('W trakcie transferu nic nie jest już zablokowane: na ekranie startowym wybierzesz kolejne pliki, folder albo tekst. Dotknij urządzenia, a pliki polecą zaraz po obecnych.',
      'Nothing is locked during a transfer any more: choose more files, a folder or a text on the start screen. Tap the device and the files follow the current ones.'),
    ('Tekst dociera od razu, także gdy w tym czasie leci duży plik.',
      'A text arrives right away, even while a large file is moving.'),
    ('Język „Systemowy”, tak jak na Windows. Nowa instalacja mówi od razu w języku telefonu; Twój wybór zostaje.',
      'A “System” language, as on Windows. A new installation speaks the language of the phone; your choice stays.'),
    ('Czytelniej: opisy pod przełącznikami są przygaszone, na liście do wysłania widać więcej nazw plików, a liczebniki się odmieniają („37 znaków”, „3 wpisy”).',
      'Easier to read: hints under switches are dimmed, the files to send show more names, and counts are written out (“3 entries”).'),
  ]),
  ChangeEntry('0.3.31-dev', '23.12.2026', [
    ('MOST nazywa się teraz Flit i ma nowe logo: skrzydło. To ta sama aplikacja: ustawienia, zaufane urządzenia i historia zostają, a połączenie z urządzeniem, które ma jeszcze MOST 0.1.27 / 0.3.29 lub nowszy, działa jak dotąd.',
      'MOST is now called Flit and has a new logo: a wing. It is the same app: settings, trusted devices and history stay, and connecting to a device that still has MOST 0.1.27 / 0.3.29 or newer works as before.'),
    ('GUI 3.0: całkiem nowy wygląd z kolorowych kafli, ten sam na Windows i Androidzie. Każde urządzenie ma swój kolor i swój ekran: stamtąd wysyłasz pliki, foldery i tekst, i tam widzisz, co ostatnio wymieniliście.',
      'GUI 3.0: a completely new look made of colourful tiles, the same on Windows and Android. Every device has its own colour and its own screen: from there you send files, folders and text, and there you see what you exchanged last.'),
    ('Najpierw pliki, potem urządzenie: wybierz, co wysyłasz (także przyciskiem Udostępnij w innej aplikacji), i dotknij urządzenia. Pliki ruszą, gdy oba urządzenia potwierdzą połączenie, a odbiorca nadal decyduje, czy je przyjąć.',
      'Files first, then the device: choose what to send (also with Share in another app) and tap a device. The files go once both devices confirm the connection, and the recipient still decides whether to take them.'),
    ('Podczas przesyłania ekran wypełnia się kolorem urządzenia. „Dorzuć” dodaje kolejne pliki w trakcie, a po powrocie na start transfer działa dalej.',
      'While a file moves, the screen fills with the colour of the device. “Add more” adds files on the way, and the transfer goes on when you return to the start screen.'),
    ('Historia zapamiętuje też nazwę drugiego urządzenia. Nadal tylko na tym urządzeniu i tylko wtedy, gdy ją włączysz. „Wyślij ponownie” wysyła jeszcze raz plik wysłany od uruchomienia aplikacji.',
      'The history also remembers the name of the other device. Still only on this device, and only if you turn it on. “Send again” sends a file once more if it was sent since the app was started.'),
    ('Aktualizacje przychodzą teraz z repozytorium MOST-Project, obok kodu źródłowego. Tę wersję trzeba było zainstalować ręcznie, następne znów pobierzesz w Ustawienia → Aktualizacje.',
      'Updates now come from the MOST-Project repository, next to the source code. This version had to be installed by hand; the next ones are again in Settings → Updates.'),
    ('Nowy klucz tożsamości w Ustawienia → Bezpieczeństwo, np. przed sprzedażą albo oddaniem urządzenia: zmienia odcisk, zapomina zaufane urządzenia, a inne urządzenia poproszą o porównanie kodu. Wymaga drugiego potwierdzenia.',
      'A new identity key in Settings → Security, for example before selling or giving away a device: it changes the fingerprint and forgets trusted devices, and other devices ask to compare the code. It needs a second confirmation.'),
    ('Zaufane urządzenie nieużywane przez 90 dni jest zapominane i przy następnym połączeniu znów porównasz kod.',
      'A trusted device unused for 90 days is forgotten, and the next connection compares the code again.'),
    ('Limit nieudanych prób: po 5 nieudanych próbach połączenia w ciągu 10 minut (zły klucz, fałszywe potwierdzenie, niezgodny kod QR) adres jest blokowany na 10 minut i trafia do dziennika bezpieczeństwa.',
      'Failed attempt limit: after 5 failed connection attempts within 10 minutes (a wrong key, a forged confirmation, a QR code that does not match) the address is blocked for 10 minutes and logged.'),
    ('Wysyłanie tekstu: kolejne teksty czekają na swoją kolej zamiast zastępować nieprzeczytany, a to, co piszesz, nie znika, gdy przyjdzie tekst, prośba o plik albo zerwie się połączenie.',
      'Text sharing: more texts wait their turn instead of replacing an unread one, and what you are typing stays when a text or a file request arrives or the connection drops.'),
    ('Poprawki: chwilowy błąd sejfu systemu nie zastępuje już klucza tożsamości nowym, kod QR na ekranie zawsze jest aktualny, a plik zapisany tuż przed zerwaniem połączenia trafia do historii. Pod spodem: wspólny kod z Windows i nowe testy z wrogim urządzeniem.',
      'Fixes: a passing failure of the system vault no longer replaces the identity key, the QR code on screen is always current, and a file saved just before the connection dropped appears in the history. Under the hood: code shared with Windows and new tests with a hostile device.'),
  ]),
  ChangeEntry('0.3.30-dev', '18.12.2026', [
    ('Parowanie przez QR bez kodu: zeskanuj telefonem kod QR z komputera (albo odwrotnie) i gotowe. Kod niesie klucz urządzenia i jednorazowy token ważny 10 minut; jeśli po drugiej stronie odezwie się inny klucz, połączenie jest przerywane. Urządzenia od razu się zapamiętują.',
      'QR pairing without the code: scan the computer\'s QR code with the phone (or the other way round) and you are done. The code carries the device key and a one-time token valid for 10 minutes; if another key answers, the connection stops. The devices remember each other right away.'),
    ('Klucz tożsamości w sejfie systemu: Android Keystore, klucz, którego system nie wydaje aplikacji (Android 6+, przeniesiony automatycznie przy pierwszym uruchomieniu). Lista zaufanych urządzeń jest chroniona HMAC-SHA256: zmieniona poza MOST zostaje wyczyszczona. Stan widać w Ustawienia → Bezpieczeństwo.',
      'The identity key in the system vault: Android Keystore, a key the system never hands to the app (Android 6+, moved automatically on the first start). The trusted-devices list is protected by HMAC-SHA256: if changed outside MOST it is cleared. See the state in Settings → Security.'),
    ('Szyfrowanie sesji jest teraz jednym, wspólnym kodem dla Windows i Androida, sprawdzanym tymi samymi testami (powtórzone, przestawione i odbite ramki są odrzucane).',
      'Session encryption is now one shared piece of code for Windows and Android, checked by the same tests (replayed, reordered and reflected frames are rejected).'),
  ]),
  ChangeEntry('0.3.29-dev', '18.12.2026', [
    ('Zaufane urządzenia: po pierwszym porównaniu kodu zaznacz „Zapamiętaj to urządzenie”, a następnym razem połączysz się bez kodu. Urządzenie potwierdza się podpisem Ed25519 nad każdą sesją; podróbka z tą samą nazwą dostaje czerwone ostrzeżenie. Listą zarządzasz w Ustawienia → Bezpieczeństwo.',
      'Trusted devices: tick “Remember this device” after the first code comparison and next time you connect without the code. The device proves itself with an Ed25519 signature over every session; an impostor with the same name gets a red warning. Manage the list in Settings → Security.'),
    ('Wysyłanie tekstu: link, notatkę lub zawartość schowka wyślesz przyciskiem „Wyślij tekst” w połączonej sesji. Tekst jest szyfrowany jak pliki, a odbiorca kopiuje go jednym kliknięciem. Nie trafia do historii ani dziennika.',
      'Text sharing: send a link, a note or the clipboard with “Send text” in a connected session. The text is encrypted like files and the recipient copies it with one click. It is not kept in the history or any log.'),
    ('Protokół w wersji 3: obie aplikacje trzeba zaktualizować razem.',
      'Protocol version 3: update both apps together.'),
  ]),
  ChangeEntry('0.3.28-dev', '18.12.2026', [
    ('Nowa zakładka Ustawienia → Bezpieczeństwo: lista aktywnych zabezpieczeń, stan bieżącego połączenia (kod, protokół, szyfrowanie), test kryptografii uruchamiany na urządzeniu i dziennik zdarzeń bezpieczeństwa z tej sesji.',
      'New Settings → Security page: active protections, the state of the current connection (code, protocol, encryption), a cryptography self-test run on the device and a security event log for this session.'),
    ('Dziennik bezpieczeństwa jest tylko w pamięci i nie zawiera nazw plików; pokazuje m.in. połączenia, potwierdzone kody, sprawdzone pliki, odrzucone połączenia i zablokowane dane.',
      'The security log is memory-only and holds no file names; it shows connections, confirmed codes, checked files, refused connections and blocked data.'),
  ]),
  ChangeEntry('0.3.27-dev', '18.12.2026', [
    ('Tło pod każdym oknem (połączenie, odbiór pliku, „Co nowego”, ostrzeżenie o wersji rozwojowej) jest lekko rozmyte i przyciemnione.',
      'The background under every window (connection, file receive, “What\'s new”, development build warning) is slightly blurred and dimmed.'),
  ]),
  ChangeEntry('0.3.26-dev', '18.12.2026', [
    ('Bezpieczeństwo: nowe uzgadnianie kluczy (wersja 2) z zobowiązaniem klucza. Napastnik w sieci ma jedną próbę na połączenie (szansa 1 na 2^64) zamiast możliwości dopasowania 16-znakowego kodu. Wymaga nowej wersji MOST na obu urządzeniach.',
      'Security: a new key exchange (version 2) with a key commitment. An attacker on the network gets one try per connection (a 1 in 2^64 chance) instead of being able to match the 16-character code. Needs the new MOST on both devices.'),
    ('Połączenia przychodzące tylko z adresów sieci lokalnej; urządzenie, które połączy się i milczy, jest rozłączane po 15 sekundach.',
      'Incoming connections only from local network addresses; a device that connects and stays silent is disconnected after 15 seconds.'),
    ('Odpowiedzi wykrywania są ograniczone (najwyżej jedna na sekundę dla adresu), a pakiety spoza sieci lokalnej są pomijane.',
      'Discovery replies are limited (at most one per second per address), and packets from outside the local network are ignored.'),
    ('Więcej typów plików, które mogą uruchomić kod (np. .html, .svg, .cer, skróty i makra Office), wymaga osobnego potwierdzenia.',
      'More file types that can run code (e.g. .html, .svg, .cer, shortcuts and Office macros) need a separate confirmation.'),
  ]),
  ChangeEntry('0.3.25-dev', '18.12.2026', [
    ('Przycisk „Zamknij” w ostrzeżeniu o wersji rozwojowej nie ucina się już na wąskim ekranie.',
      'The “Close” button in the development build warning no longer gets cut off on narrow screens.'),
  ]),
  ChangeEntry('0.3.24-dev', '18.12.2026', [
    ('Nowe powiadomienia w stylu MOST: pływająca karta na dole, na środku okna, z ikoną sukcesu, ostrzeżenia lub błędu.',
      'New MOST-style notices: a floating card at the bottom centre of the window, with a success, warning or error icon.'),
    ('Mniejsze i czytelniejsze ostrzeżenie o wersji rozwojowej, także przy dużej czcionce systemowej.',
      'A smaller, clearer development build warning, also with a large system font.'),
    ('Typ pliku przy nazwie: rodzaj i rozszerzenie (np. „Obraz · JPG”) w kolejce, prośbie o odbiór, sesji i historii; kolejka pokazuje łączny rozmiar.',
      'File type next to the name: kind and extension (e.g. “Image · JPG”) in the queue, receive request, session and history; the queue shows its total size.'),
    ('Komunikaty o połączeniu bez technicznego żargonu („Rozłączono” zamiast „Rozłączono TCP”).',
      'Connection messages without technical jargon (“Disconnected”).'),
  ]),
  ChangeEntry('0.3.23-dev', '18.12.2026', [
    ('Ostrzeżenie o wersji rozwojowej przy uruchomieniu: przed pierwszym użyciem każdej nowej wersji trzeba potwierdzić ryzyko (albo zamknąć aplikację).',
      'Development build warning at startup: before the first use of each new version you confirm the risk (or close the app).'),
  ]),
  ChangeEntry('0.3.22-dev', '18.12.2026', [
    ('Szybsze przygotowanie pliku: suma SHA-256 liczy się natywnie (sprzętowe instrukcje procesora) i rusza w tle od razu po wybraniu pliku, więc wysyłka zwykle nie czeka.',
      'Faster file preparation: SHA-256 is computed natively (the CPU\'s crypto instructions) and starts in the background as soon as a file is chosen, so sending usually does not wait.'),
    ('Ikony plików według rozszerzeń: zdjęcia, filmy, muzyka, archiwa, PDF, dokumenty, arkusze, prezentacje, kod i aplikacje.',
      'File icons by extension: photos, videos, music, archives, PDF, documents, spreadsheets, slides, code and apps.'),
  ]),
  ChangeEntry('0.3.21-dev', '18.12.2026', [
    ('Wznawianie działa też po zamknięciu lub awarii aplikacji: MOST zapamiętuje odbierany plik od pierwszego bajtu, a nie dopiero przy zerwaniu połączenia.',
      'Resuming also works after the app is closed or crashes: MOST remembers a download from its first byte, not only when the connection drops.'),
  ]),
  ChangeEntry('0.3.20-dev', '18.12.2026', [
    ('Naprawiono błąd „Nie udało się uruchomić UDP (bind)” po zamknięciu i ponownym otwarciu MOST: zamknięcie kończy teraz całą aplikację, po dokończeniu trwającego zapisu.',
      'Fixed “UDP startup failed (bind)” after closing and reopening MOST: closing now ends the whole app, after any save in progress.'),
    ('Przesunięcie MOST z listy ostatnich aplikacji zatrzymuje też usługę w tle.',
      'Swiping MOST away from recent apps also stops the background service.'),
    ('Gdy port jest zajęty, MOST mówi wprost, co zrobić.',
      'When a port is busy, MOST says plainly what to do.'),
    ('Połączone urządzenie nie znika z listy w trakcie sesji, więc widać jego nazwę zamiast „Drugie urządzenie”.',
      'The connected device stays listed during the session, so its name shows instead of “Other device”.'),
  ]),
  ChangeEntry('0.3.19-dev', '18.12.2026', [
    ('Zamknięcie okna zapisu nie gubi odebranego pliku: wyślij go ponownie, a MOST tylko sprawdzi SHA-256 i od razu zapyta, gdzie zapisać.',
      'Closing the save dialog no longer loses the received file: send it again and MOST only checks SHA-256 and asks where to save it.'),
    ('Zmiana sieci nie czyści już listy urządzeń ani zaznaczenia, gdy tylko dochodzi nowy adres (VPN, WSL); połączone urządzenie zostaje na liście.',
      'A network change no longer clears the device list or the selection when only an address is added (VPN, WSL); the connected device stays listed.'),
    ('Długie zapisywanie nie kończy się limitem czasu: odbiorca podtrzymuje połączenie, także gdy okno zapisu na Androidzie jest otwarte dłużej.',
      'Long saves no longer time out: the recipient keeps the session alive, also while the Android save dialog stays open.'),
    ('Pozostałości po awarii lub wymuszonym zamknięciu w trakcie odbioru są usuwane przy starcie.',
      'Leftovers of a crash or a forced close during a download are removed at startup.'),
    ('Kontrola wolnego miejsca liczy zachowaną część tylko wtedy, gdy naprawdę zostanie wznowiona.',
      'The free space check counts a kept part only when it will really be continued.'),
  ]),
  ChangeEntry('0.3.18-dev', '17.12.2026', [
    ('Wznawianie przerwanych transferów: po zerwaniu połączenia wyślij plik ponownie, a odbiór ruszy od miejsca przerwania.',
      'Resuming interrupted transfers: after a dropped connection, send the file again and it continues where it stopped.'),
    ('Odebrana część jest trzymana w prywatnym folderze MOST 1 lub 24 godziny (Ustawienia → Przerwane transfery). Cały plik nadal sprawdza SHA-256.',
      'The received part is kept in MOST\'s private folder for 1 or 24 hours (Settings → Interrupted transfers). SHA-256 still checks the whole file.'),
    ('Sprawdzanie wolnego miejsca przed odbiorem; nadawca dowie się, dlaczego plik odrzucono.',
      'Free space is checked before receiving; the sender learns why the file was declined.'),
    ('Anulowanie widać po obu stronach jako anulowanie, a nie jako zerwane połączenie.',
      'A cancellation shows as a cancellation on both sides, not as a broken connection.'),
    ('Zmiana sieci Wi-Fi lub adresu jest wykrywana: lista urządzeń odświeża się od razu.',
      'A change of Wi-Fi network or address is detected: the device list refreshes at once.'),
    ('Urządzenia, które wyłączą wykrywanie lub zamkną MOST, znikają z listy od razu, pozostałe po 8 s ciszy zamiast 15.',
      'Devices that turn discovery off or close MOST leave the list at once, others after 8 s of silence instead of 15.'),
    ('Te same komunikaty o błędach w wersji Android i Windows.', 'The same error messages on Android and Windows.'),
  ]),
  ChangeEntry('0.3.17-dev', '17.12.2026', [
    ('Powiadomienie, gdy komputer chce się połączyć albo plik czeka na decyzję, także przy zablokowanym ekranie.',
      'A notification when a computer wants to connect or a file waits for a decision, also with the screen locked.'),
    ('Nowa opcja „Czekaj na połączenia w tle” (domyślnie włączona, działa przy włączonym wykrywaniu).',
      'New option "Wait for connections in the background" (on by default, works while discovery is on).'),
    ('Model telefonu jest domyślnie widoczny w sieci lokalnej.', 'The phone model is visible on the local network by default.'),
    ('Okno połączenia pokazuje oba urządzenia; nowa ikona telefonu.', 'The connection window shows both devices; a new phone icon.'),
  ]),
  ChangeEntry('0.3.16-dev', '17.12.2026', [
    ('Połączenie z komputerem nie zrywa się po wyjściu z aplikacji ani po zablokowaniu telefonu.',
      'The connection to the computer survives leaving the app and locking the phone.'),
    ('Podczas połączenia widać powiadomienie MOST; telefon może wtedy normalnie usypiać.',
      'A MOST notification is shown while connected; the phone can still sleep normally.'),
  ]),
  ChangeEntry('0.3.15-dev', '17.12.2026', [
    ('Diagnostyka transferu: czasy przygotowania, przesyłu i zapisu, prędkość średnia i najwyższa.',
      'Transfer diagnostics: preparation, transfer and save times, average and peak speed.'),
    ('Anonimowy raport do skopiowania, bez nazw plików i adresów. Ustawienia → Zaawansowane.',
      'An anonymous report to copy, without file names or addresses. Settings → Advanced.'),
  ]),
  ChangeEntry('0.3.14-dev', '17.12.2026', [
    ('Nowy wybór języka, motywu i ustawień historii: wszystkie opcje widoczne naraz, równo wyrównane.',
      'New picker for language, theme and history settings: all options visible at once, evenly aligned.'),
    ('O aplikacji otwiera etap rozwoju i dziennik zmian jako zwykłą stronę.',
      'About opens the development stage and changelog as a regular page.'),
  ]),
  ChangeEntry('0.3.13-dev', '17.12.2026', [
    ('Ekran nowości z etapem rozwoju i tym dziennikiem zmian.', 'This screen: development stage and changelog.'),
    ('Więcej miejsca wokół podpowiedzi i opisów w Ustawieniach, Wyślij i Odbierz.', 'More room around hints and captions in Settings, Send and Receive.'),
  ]),
  ChangeEntry('0.3.11-dev', '17.12.2026', [
    ('Aktualizator przekazuje pobraną wersję systemowemu instalatorowi.', 'The updater hands the download to the system installer.'),
    ('Błędy aktualizacji pokazują kod przyczyny.', 'Update errors show a reason code.'),
  ]),
  ChangeEntry('0.3.9-dev', '17.12.2026', [
    ('Aktualizacje z aplikacji: Ustawienia → Aktualizacje.', 'In-app updates: Settings → Updates.'),
    ('Android instaluje tylko wersje podpisane tym samym kluczem.', 'Android installs only builds signed with the same key.'),
  ]),
  ChangeEntry('0.3.8-dev', '17.12.2026', [
    ('Suma SHA-256 liczona w tle, na osobnym rdzeniu procesora.', 'SHA-256 computed in the background on a separate CPU core.'),
    ('Odbiór z komputera w testach ok. 2,5× szybszy (48–58 MiB/s).', 'Receiving from a computer about 2.5× faster in tests (48–58 MiB/s).'),
  ]),
  ChangeEntry('0.3.7-dev', '17.12.2026', [
    ('Tryb wydajnego Wi-Fi podczas odbierania plików.', 'High-performance Wi-Fi mode while receiving files.'),
  ]),
  ChangeEntry('0.3.5-dev', '17.12.2026', [
    ('Natywne szyfrowanie AES-GCM bloków z danymi.', 'Native AES-GCM encryption of data blocks.'),
    ('Średnia prędkość także w Mbit/s.', 'Average speed also in Mbit/s.'),
  ]),
  ChangeEntry('0.3.4-dev', '17.12.2026', [
    ('Procent, prędkość i czas do końca dla każdego pliku.', 'Percentage, speed and time left for every file.'),
  ]),
  ChangeEntry('0.3.3-dev', '16.12.2026', [
    ('Ostrzeżenie i osobna zgoda przy instalatorach i skryptach.', 'Warning and separate approval for installers and scripts.'),
    ('Odrzucanie nieprawidłowych kluczy i znaków sterujących w nazwach.', 'Invalid keys and control characters in names are rejected.'),
  ]),
  ChangeEntry('0.3.1-dev', '16.12.2026', [
    ('Tryb binarny z blokami 64 KiB, zgodny ze starszymi wersjami.', 'Binary mode with 64 KiB blocks, compatible with older versions.'),
  ]),
  ChangeEntry('0.3.0-dev', '16.12.2026', [
    ('Transfer strumieniowy: pliki większe niż 16 MiB.', 'Streaming transfer: files larger than 16 MiB.'),
  ]),
  ChangeEntry('0.2.7-dev', '16.12.2026', [
    ('Wyszukiwanie i filtry w historii transferów.', 'Search and filters in transfer history.'),
  ]),
  ChangeEntry('0.2.6-dev', '16.12.2026', [
    ('Łączenie od razu po zeskanowaniu kodu QR.', 'Connect right after scanning a QR code.'),
  ]),
  ChangeEntry('0.2.0-dev', '16.12.2026', [
    ('Nowy wygląd GUI 2.0 na Androidzie.', 'New GUI 2.0 look on Android.'),
  ]),
];

const _now = <NewsLine>[
  ('Bezpieczeństwo: zaufane urządzenia, parowanie przez QR, klucz w sejfie systemu', 'Security: trusted devices, QR pairing, the key in the system vault'),
  ('Testy na prawdziwych urządzeniach i poprawki', 'Tests on real devices and fixes'),
];
const _next = <NewsLine>[
  ('Wersja na iOS (po uzgodnieniu)', 'An iOS version (once agreed)'),
];

extension _News on MostHomeState {
  void closeNews() {
    pulse();
    final never = newsNever;
    update(() {
      showNews = false;
      newsLogOpen = false;
    });
    if (never) unawaited(persist('newsSeen', appVersion));
  }

  Widget _bullet(String text, {Color? dot}) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(padding: const EdgeInsets.only(top: 6, right: 12),
        child: Container(width: 10, height: 10,
          decoration: BoxDecoration(color: dot ?? brandOrange, borderRadius: BorderRadius.circular(3.5)))),
      Expanded(child: Text(text, style: const TextStyle(height: 1.4))),
    ]),
  );

  Widget _statusCard() => card([
    cardTitle(tr('Etap: bezpieczeństwo i testy', 'Stage: security and testing')),
    quiet(tr('Flit jest w fazie testowej. W testach na urządzeniach autora transfer Windows ↔ Android osiąga ok. 48–66 MiB/s. Aplikacja nie przeszła niezależnego audytu bezpieczeństwa.',
      'Flit is in testing. On the author\'s devices, Windows ↔ Android transfers reach about 48–66 MiB/s. The app has not had an independent security audit.')),
    const SizedBox(height: 16),
    Text(tr('Teraz', 'Now'), style: const TextStyle(fontWeight: FontWeight.w700)),
    const SizedBox(height: 8),
    for (final item in _now) _bullet(tr(item.$1, item.$2)),
    const SizedBox(height: 8),
    Text(tr('Następnie', 'Next'), style: const TextStyle(fontWeight: FontWeight.w700)),
    const SizedBox(height: 8),
    for (final item in _next) _bullet(tr(item.$1, item.$2), dot: look.muted),
  ]);

  Widget _entry(ChangeEntry entry, {bool current = false}) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text.rich(TextSpan(text: entry.version, style: displayStyle(19, color: current ? look.accent : null),
        children: [TextSpan(text: '   ${entry.date}', style: TextStyle(fontFamily: textFont, color: look.muted,
          fontSize: 14, fontWeight: FontWeight.w400, letterSpacing: 0))])),
      const SizedBox(height: 8),
      for (final item in entry.items) _bullet(tr(item.$1, item.$2), dot: current ? null : look.muted),
    ]),
  );

  // Settings → About → Development stage and changelog: a normal page,
  // without the launch sheet's "don't show again" and "let's go".
  Widget changelogPage() => listPage(tr('Etap rozwoju', 'Development stage'), [
    _statusCard(),
    card([
      cardTitle(tr('Dziennik zmian', 'Changelog')),
      for (var i = 0; i < changelog.length; i++) _entry(changelog[i], current: i == 0),
    ]),
  ], subtitle: '${tr('Wersja', 'Version')} $appVersion', gap: 10);

  Widget _newsSheet() {
    final latest = changelog.first;
    final sheet = Material(
      key: const ValueKey('news-sheet'),
      color: look.bg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(36))),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(top: false, child: Column(mainAxisSize: MainAxisSize.min, children: [
        Flexible(child: Padding(padding: const EdgeInsets.fromLTRB(12, 12, 12, 4), child: ClipRRect(
          borderRadius: BorderRadius.circular(28), child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(height: 180, child: TileBox(color: brandOrange, radius: 28, padding: const EdgeInsets.all(22),
              art: const [Positioned(right: -26, top: -24, child: WingArt(size: 190, color: orangeShade))],
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(child: Align(alignment: Alignment.bottomLeft,
                  child: BigTitle(tr('Co nowego\nwe Flit', 'What\'s new\nin Flit'), size: 46))),
                const SizedBox(height: 8),
                Text('${tr('Wersja', 'Version')} $appVersion, ${latest.date}', maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w500)),
              ]))),
            const SizedBox(height: 10),
            card([
              cardTitle(tr('W tej wersji', 'In this version')),
              const SizedBox(height: 4),
              for (final item in latest.items) _bullet(tr(item.$1, item.$2)),
            ]),
            const SizedBox(height: 10),
            _statusCard(),
            const SizedBox(height: 10),
            PanelTile(key: const ValueKey('news-log-toggle'),
              onTap: () { pulse(); update(() => newsLogOpen = !newsLogOpen); },
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(child: Text(tr('Dziennik zmian', 'Changelog'), style: displayStyle(22))),
                  AnimatedRotation(turns: newsLogOpen ? .5 : 0,
                    duration: animate ? const Duration(milliseconds: 200) : Duration.zero,
                    child: Icon(Icons.expand_more_rounded, color: look.muted, size: 28)),
                ]),
                AnimatedSize(
                  duration: animate ? const Duration(milliseconds: 260) : Duration.zero,
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: newsLogOpen ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    for (final entry in changelog.skip(1)) _entry(entry),
                  ]) : const SizedBox(width: double.infinity),
                ),
              ])),
          ]),
        )))),
        Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 12), child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            CheckboxListTile(
              key: const ValueKey('news-never'),
              contentPadding: const EdgeInsets.symmetric(horizontal: 6),
              controlAffinity: ListTileControlAffinity.leading,
              value: newsNever,
              onChanged: (v) => update(() => newsNever = v ?? false),
              title: Text(tr('Nie pokazuj ponownie', 'Don\'t show again')),
              subtitle: Text(tr('Wróci dopiero po kolejnej aktualizacji.', 'It returns only after the next update.')),
            ),
            ActionTile(key: const ValueKey('news-close'), color: brandOrange, glyph: Glyph.check,
              label: tr('Zaczynajmy', 'Let\'s go'), onPressed: closeNews),
          ])),
      ])),
    );
    return Stack(fit: StackFit.expand, children: [
      Positioned.fill(child: Veil(onDismiss: closeNews)),
      SafeArea(bottom: false, child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 600, maxHeight: MediaQuery.sizeOf(context).height * .92),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: animate ? 1 : 0, end: 0),
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutCubic,
            builder: (_, offset, child) => FractionalTranslation(translation: Offset(0, offset), child: child),
            child: sheet,
          ),
        ),
      )),
    ]);
  }
}
