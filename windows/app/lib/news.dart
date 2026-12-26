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
  ChangeEntry('0.4.0-beta', '26.12.2026', [
    ('Flit na Windows, Androidzie i Linuksie ma teraz wspólny numer wersji beta. Numery kompilacji mogą się różnić.',
      'Flit now shares one beta version number across Windows, Android and Linux. Build numbers may differ.'),
    ('Nadal testujemy aplikację. Zachowaj kopie plików i nie przesyłaj poufnych danych.',
      'Testing is still in progress. Keep copies of your files and avoid sending sensitive data.'),
  ]),
  ChangeEntry('0.1.37-dev', '25.12.2026', [
    ('Wysyłanie do kilku urządzeń: zaznacz kółko na każdym z nich, a te same pliki i tekst pójdą do nich po kolei. Flit za każdym razem sprawdza klucz albo prosi o porównanie kodu. „Ponów nieudane” wysyła jeszcze raz tylko tam, gdzie nie ma potwierdzenia, że wszystko doszło. Odbiorcy nie muszą mieć nowej wersji.',
      'Sending to several devices: select the circle on each of them, and the same files and text go to them one after another. Flit checks the key or asks you to compare the code every time. “Try the rest again” sends only where there is no confirmation that everything arrived. The recipients do not need the new version.'),
    ('Flit zostaje widoczny, gdy sieć na chwilę zniknie, i sam wraca do szukania urządzeń. Szuka ich też bez routera, na przykład gdy dwa komputery łączy kabel. Zanik sieci nie kończy się już komunikatem „Błąd UDP”.',
      'Flit stays visible when the network disappears for a moment and goes back to looking for devices by itself. It also looks for them without a router, for example when a cable connects two computers. Losing the network no longer ends with “UDP error”.'),
    ('Gdy wybierzesz z listy urządzenie, a inne ma tę samą nazwę, Flit prosi o porównanie kodu przy każdym nowym połączeniu, także gdy wysyłasz tylko do jednego. Po zmianie nazwy zaufanego urządzenia pyta raz i zapamiętuje nową, jeśli zostawisz zaznaczone „Zapamiętaj to urządzenie”. Nadaj urządzeniom różne nazwy albo usuń stary wpis (Ustawienia → Bezpieczeństwo → Zaufane urządzenia), a przestanie pytać.',
      'When you pick a device from the list and another one has the same name, Flit asks you to compare the code on every new connection, also when you send to a single one. After a trusted device gets a new name it asks once and remembers it if “Remember this device” stays selected. Give the devices different names or remove the old entry (Settings → Security → Trusted devices), and it stops asking.'),
    ('Ekran „Odebrane!” nie znika już, gdy nadawca się rozłączy.',
      'The “Received!” screen no longer disappears when the sender disconnects.'),
    ('Naprawione: gdy druga osoba potwierdziła kod pierwsza, wybrane pliki i tekst czekały na liście zamiast ruszyć.',
      'Fixed: when the other person confirmed the code first, the chosen files and text stayed on the list instead of going.'),
  ]),
  ChangeEntry('0.1.36-dev', '24.12.2026', [
    ('Ctrl+V: skopiuj pliki w Eksploratorze albo zrób zrzut ekranu i wklej je do Flita. Na ekranie połączonego urządzenia pliki idą od razu do niego. Skopiowany tekst trafi do okna „Wyślij tekst”. Nic nie wyjdzie, dopóki nie potwierdzisz.',
      'Ctrl+V: copy files in File Explorer or take a screenshot and paste them into Flit. On the screen of a connected device the files go to it right away. Copied text goes into the “Send text” window. Nothing is sent until you confirm.'),
    ('Miniatury zdjęć na liście do wysłania i po odebraniu zdjęcia. Flit robi je tylko w pamięci, a samego pliku nie zmienia.',
      'Photo previews on the list to send and after a photo arrives. Flit makes them in memory only and does not change the file.'),
    ('Odbiór bez pytania od Twoich zaufanych urządzeń. Włączasz go osobno przy każdym: Ustawienia → Bezpieczeństwo → Zaufane urządzenia. O programy, skrypty i inne pliki, które mogą coś uruchomić, Flit i tak zapyta. Rozpoznaje je po nazwie.',
      'Receiving without asking from your trusted devices. You turn it on for each one separately: Settings → Security → Trusted devices. Flit still asks about programs, scripts and other files that can run something. It recognises them by their name.'),
    ('Więcej rodzajów plików wymaga osobnego „Odbierz”, bo mogą coś uruchomić, na przykład programy dla Linuksa i skrypty popularnych programów.',
      'More kinds of files need an “Accept” of their own because they can run something, for example programs for Linux and scripts of popular programs.'),
  ]),
  ChangeEntry('0.1.35-dev', '24.12.2026', [
    ('Odbieranie dużych plików: Flit zapisuje dane na dysk większymi porcjami, więc robi to rzadziej. Sprawdzanie, czy plik dotarł w całości, jest takie samo. Ile zyskasz, zależy od sieci i urządzeń.',
      'Receiving large files: Flit writes data to storage in larger portions, so it does so less often. The check that a file arrived complete stays the same. How much you gain depends on the network and the devices.'),
  ]),
  ChangeEntry('0.1.34-dev', '23.12.2026', [
    ('Wysyłanie całego dysku, na przykład D:, pakuje teraz na pewno ten dysk. Wcześniej mógł spakować się inny folder z tego dysku.',
      'Sending a whole drive, such as D:, now always packs that drive. Before, another folder of that drive could be packed.'),
    ('Plik upuszczony na urządzenie nie zabiera już ze sobą czekającego tekstu. Flit poprosi, aby najpierw wysłać lub usunąć ten tekst.',
      'A file dropped on a device no longer takes a waiting text along. Flit asks you to send or remove that text first.'),
    ('Zerwane połączenie: gdy drugie urządzenie zniknie z sieci, Flit sam to zauważy, zwykle po około półtorej minuty. Urządzenie uśpione na dłużej też może stracić połączenie.',
      'Lost connections: when the other device disappears from the network, Flit notices by itself, usually after about a minute and a half. A device that sleeps for longer may also lose its connection.'),
    ('Gdy drugie urządzenie nie przyjmie połączenia, Flit podpowie, że może być już połączone z innym.',
      'When the other device does not accept a connection, Flit points out that it may already be connected to another one.'),
  ]),
  ChangeEntry('0.1.33-dev', '23.12.2026', [
    ('Szybsze odbieranie dużych plików: Flit dużo sprawniej sprawdza, czy plik dotarł w całości. Samo sprawdzanie jest tak samo dokładne jak wcześniej. Ile zyskasz, zależy od sieci i urządzeń.',
      'Faster receiving of large files: Flit checks much more efficiently that a file arrived complete. The check itself is as strict as before. How much you gain depends on the network and the devices.'),
  ]),
  ChangeEntry('0.1.32-dev', '23.12.2026', [
    ('Do urządzenia idzie tylko to, co czekało, gdy je klikasz. Plik albo tekst dodany później, także przed potwierdzeniem połączenia, zostaje na ekranie startowym i czeka na osobne kliknięcie.',
      'A device gets only what was waiting when you clicked it. A file or a text added later, also before the connection is confirmed, stays on the start screen and waits for a click of its own.'),
    ('Aktualizacje lepiej chronią Twoje pliki: pobranie nowej wersji nie usuwa kopii zapasowej po niedokończonej aktualizacji. Działa to od następnej aktualizacji.',
      'Updates protect your files better: downloading a new version does not remove the backup of an unfinished update. This works from the next update on.'),
    ('Aktualizacja działa też w folderach z polskimi literami w nazwie, również od następnej aktualizacji.',
      'Updating also works in folders with Polish letters in their names, from the next update on as well.'),
  ]),
  ChangeEntry('0.1.31-dev', '23.12.2026', [
    ('Odebrane pliki lądują prosto w wybranym folderze, bez podfolderów MOST-xxxx. Zajęta nazwa dostaje numer, np. „raport (2).pdf”, więc nic nie jest nadpisywane. Pliki, które mogą uruchomić kod, dalej trafiają do własnego podfolderu.',
      'Received files land straight in the chosen folder, without MOST-xxxx subfolders. A name that is taken gets a number, like “report (2).pdf”, so nothing is overwritten. Files that can run code still get a subfolder of their own.'),
    ('Postęp przesyłania widać na ikonie Flit na pasku zadań, także przy zminimalizowanym oknie.',
      'The progress of a transfer shows on the Flit icon on the taskbar, also when the window is minimised.'),
    ('Nieudana albo przerwana aktualizacja jest cofana w całości, a poprzednia wersja zostaje na miejscu. Działa to od następnej aktualizacji.',
      'A failed or interrupted update is undone completely and the previous version stays in place. This works from the next update on.'),
    ('Tekst za długi na jedną wiadomość wyślesz jednym przyciskiem jako plik .txt.',
      'A text too long for one message can be sent as a .txt file with one button.'),
    ('Poprawki: plik zmieniony na dysku i wybrany ponownie zastępuje stary wpis na liście, a wznawianie jest pewniejsze.',
      'Fixes: a file changed on the disk and chosen again replaces the old entry on the list, and resuming is more reliable.'),
  ]),
  ChangeEntry('0.1.30-dev', '23.12.2026', [
    ('W trakcie transferu nic nie jest już zablokowane: na ekranie startowym wybierzesz kolejne pliki, folder albo tekst. Kliknij urządzenie, a pliki polecą zaraz po obecnych.',
      'Nothing is locked during a transfer any more: choose more files, a folder or a text on the start screen. Click the device and the files follow the current ones.'),
    ('Pauza wysyłania, dotąd tylko na Androidzie: przycisk na ekranie transferu i „Pauza po tym pliku”. Wstrzymany transfer rusza sam po 75 sekundach.',
      'Pausing, so far only on Android: a button on the transfer screen and “Pause after this file”. A paused transfer goes on by itself after 75 seconds.'),
    ('Tekst dociera od razu, także gdy w tym czasie leci duży plik.',
      'A text arrives right away, even while a large file is moving.'),
    ('Czytelniej: opisy pod przełącznikami są przygaszone, na liście do wysłania widać więcej nazw plików, a liczebniki się odmieniają („37 znaków”, „3 wpisy”).',
      'Easier to read: hints under switches are dimmed, the files to send show more names, and counts are written out (“3 entries”).'),
  ]),
  ChangeEntry('0.1.29-dev', '23.12.2026', [
    ('MOST nazywa się teraz Flit i ma nowe logo: skrzydło. To ta sama aplikacja: ustawienia, zaufane urządzenia i historia zostają, a połączenie z urządzeniem, które ma jeszcze MOST 0.1.27 / 0.3.29 lub nowszy, działa jak dotąd.',
      'MOST is now called Flit and has a new logo: a wing. It is the same app: settings, trusted devices and history stay, and connecting to a device that still has MOST 0.1.27 / 0.3.29 or newer works as before.'),
    ('GUI 3.0: całkiem nowy wygląd z kolorowych kafli, ten sam na Windows i Androidzie. Każde urządzenie ma swój kolor i swój ekran: stamtąd wysyłasz pliki, foldery i tekst, i tam widzisz, co ostatnio wymieniliście.',
      'GUI 3.0: a completely new look made of colourful tiles, the same on Windows and Android. Every device has its own colour and its own screen: from there you send files, folders and text, and there you see what you exchanged last.'),
    ('Najpierw pliki, potem urządzenie: wybierz, co wysyłasz, i kliknij urządzenie. Pliki ruszą, gdy oba urządzenia potwierdzą połączenie, a odbiorca nadal decyduje, czy je przyjąć.',
      'Files first, then the device: choose what to send and click a device. The files go once both devices confirm the connection, and the recipient still decides whether to take them.'),
    ('Pliki upuścisz na ekran startowy, na wybrane urządzenie albo na otwarte połączenie. Zastępuje to okno „Szybki zrzut”.',
      'Drop files on the start screen, on a device or on an open connection. This replaces the “Quick drop” window.'),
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
    ('Poprawki: chwilowy błąd sejfu systemu nie zastępuje już klucza tożsamości nowym, kod QR na ekranie zawsze jest aktualny, a plik zapisany tuż przed zerwaniem połączenia trafia do historii. Pod spodem: wspólny kod z Androidem i nowe testy z wrogim urządzeniem.',
      'Fixes: a passing failure of the system vault no longer replaces the identity key, the QR code on screen is always current, and a file saved just before the connection dropped appears in the history. Under the hood: code shared with Android and new tests with a hostile device.'),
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
    if (never) unawaited(persist('newsSeen', ownVersion));
  }

  Widget _bullet(String text, Color dot) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(padding: const EdgeInsets.only(top: 6, right: 12),
        child: Container(width: 10, height: 10, decoration: BoxDecoration(color: dot, borderRadius: BorderRadius.circular(3.5)))),
      Expanded(child: Text(text, style: const TextStyle(height: 1.4))),
    ]),
  );

  List<ChangeEntry> get _changes => linuxApp ? linuxChangelog : changelog;
  List<NewsLine> get _plans => linuxApp ? linuxNext : _next;

  // The versions before this one.
  List<Widget> _earlier(int limit) => [
    for (final entry in _changes.skip(1).take(limit)) ...[
      Text('${entry.version}, ${entry.date}', style: displayStyle(18, color: look.accent)),
      const SizedBox(height: 8),
      for (final line in entry.items) _bullet(tr(line.$1, line.$2), look.muted),
      const SizedBox(height: 10),
    ],
  ];

  Widget newsPanel() => Column(key: const ValueKey('news'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    SizedBox(height: 190, child: TileBox(color: brandOrange, radius: 32, padding: const EdgeInsets.all(26),
      art: const [Positioned(right: -28, top: -30, child: WingArt(size: 230, color: orangeShade))],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: Align(alignment: Alignment.bottomLeft,
          child: BigTitle(tr('Co nowego\nwe Flit', "What's new\nin Flit"), size: 52))),
        const SizedBox(height: 8),
        Text('${tr("Wersja", "Version")} $ownVersion, build $ownBuild', style: const TextStyle(fontWeight: FontWeight.w500)),
      ]))),
    const SizedBox(height: 10),
    card([
      cardTitle(tr('W tej wersji', 'In this version')),
      const SizedBox(height: 4),
      for (final item in _changes.first.items) _bullet(tr(item.$1, item.$2), brandOrange),
    ]),
    const SizedBox(height: 10),
    card([
      cardTitle(tr('Teraz', 'Now')),
      const SizedBox(height: 4),
      for (final item in _now) _bullet(tr(item.$1, item.$2), brandOrange),
      const SizedBox(height: 8),
      cardTitle(tr('W planach', 'Next')),
      const SizedBox(height: 4),
      for (final item in _plans) _bullet(tr(item.$1, item.$2), look.muted),
    ]),
    const SizedBox(height: 10),
    if (_changes.length > 1) ...[PanelTile(padding: const EdgeInsets.fromLTRB(22, 6, 16, 10), child: Theme(
      data: flitTheme(look).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        key: const ValueKey('news-log'),
        tilePadding: EdgeInsets.zero,
        initiallyExpanded: newsLogOpen,
        onExpansionChanged: (open) => newsLogOpen = open,
        iconColor: look.muted,
        collapsedIconColor: look.muted,
        title: Text(tr('Wcześniejsze wersje', 'Earlier versions'), style: displayStyle(22, color: look.ink)),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: _earlier(5),
      ),
    )),
    const SizedBox(height: 10),
    ],
    card([
      quiet(tr('Wersja beta bez niezależnego audytu bezpieczeństwa. Testuj na plikach bez poufnych danych.',
        'Beta version without an independent security audit. Test with non-sensitive files.')),
      // Only after an update, like on Android; not when opened from About.
      if (!newsFromAbout) CheckboxListTile(
        key: const ValueKey('news-never'),
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: newsNever,
        onChanged: (value) => update(() => newsNever = value ?? false),
        title: Text(tr('Nie pokazuj ponownie dla tej wersji', "Don't show again for this version")),
      ),
      const SizedBox(height: 12),
      Align(alignment: Alignment.centerRight, child: FilledButton(
        key: const ValueKey('news-close'),
        onPressed: closeNews,
        child: Text(tr('Zamknij', 'Close')),
      )),
    ]),
  ]);
}
