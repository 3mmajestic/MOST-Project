# Historia zmian MOST

## 0.4.0-beta · v53 · 26.12.2026

- Wspólny numer wersji beta dla Windows, Androida i Linuksa. Każda platforma zachowuje własną numerację kompilacji.
- W aplikacji zmieniliśmy opisy wersji. Ostrzeżenie o ryzyku pozostaje.

## 0.1.37-dev · v52 · 25.12.2026

- Wysyłanie do kilku urządzeń (`several.dart`): zaznaczone urządzenia dostają te same pliki i tekst po kolei, każde w zwykłym połączeniu, z własnym sprawdzeniem klucza albo kodu i według własnych ustawień odbioru. Odbiorcy nie potrzebują nowej wersji. „Ponów nieudane” wysyła tylko to, czego dane urządzenie nie potwierdziło. Pasek zadań pokazuje postęp całej kolejki, a na końcu jest jedno powiadomienie.
- Zaufany klucz wystarcza bez pytania tylko urządzeniu wybranemu na liście (`Choice`, `openDevice`), także przy jednym. Gdy tę samą nazwę ma więcej niż jedno urządzenie, Flit prosi o porównanie kodu przy każdym nowym połączeniu, a po zmianie nazwy zaufanego urządzenia raz (z zaznaczonym „Zapamiętaj to urządzenie”).
- Wykrywanie (`discovery.dart`) samo otwiera port ponownie, a adres, do którego nie ma drogi, pomija przez 30 s. Zamiast „Błąd UDP” jest „Brak sieci”. Działa też bez bramy.
- Ekran „Odebrane!” zostaje po rozłączeniu nadawcy, a komunikat na końcu podaje prawdziwy powód.
- Pliki i tekst ruszają także wtedy, gdy druga strona potwierdziła kod pierwsza.
- Szyfrowanie, parowanie i protokół transferu bez zmian.

## 0.1.36-dev · v51 · 24.12.2026

- Ctrl+V i Shift+Insert (`clipboard.dart`, `most_clipboard.h`): pliki (`CF_HDROP`) albo obraz (PNG, DIBV5, DIB) trafiają tam, gdzie po upuszczeniu na okno, a tekst do okna „Wyślij tekst”. Schowek jest czytany tylko po naciśnięciu skrótu. Limity: 1000 pozycji, 64 MiB i 64 mln pikseli.
- Miniatury zdjęć (`thumbnail.dart`) powstają tylko w pamięci, a po odebraniu dopiero po sprawdzeniu SHA-256 i zapisie. Rodzaj, rozmiar (do 40 MiB) i wymiary są sprawdzane przed dekodowaniem.
- Odbiór bez pytania (`auto_receive.dart`): domyślnie wyłączony, włączany osobno przy zaufanym urządzeniu. Zgoda leży na liście zaufanych urządzeń, objętej HMAC. Pliki, które mogą coś uruchomić, i listy z choć jednym takim plikiem dalej wymagają zgody.
- Więcej typów plików wymaga osobnej zgody (`reviewExtension`): programy i skrypty Linuksa, skrypty popularnych programów i reszta typów z list Outlooka i Chrome'a. Plik z nazwą od kropki dostaje własny folder `MOST-xxxx`.
- Szyfrowanie, parowanie i protokół transferu bez zmian.

## 0.1.35-dev · v50 · 24.12.2026

- Odbiór plików od 1 MiB w blokach binarnych: zapis na dysk przez jeden bufor 256 KiB zamiast osobno dla każdego bloku 64 KiB.
- Końcówka trafia na dysk przed zamknięciem pliku i przy zachowaniu części do wznowienia. Po awaryjnym zamknięciu aplikacji wznowienie może przesłać ponownie do 256 KiB więcej.
- Szyfrowanie, parowanie, SHA-256 i protokół transferu bez zmian.

## 0.1.34-dev · v49 · 23.12.2026

- Pakowanie całego dysku zachowuje końcowy ukośnik (`D:\`). Bez niego PowerShell brał bieżący folder tego dysku.
- Plik upuszczony na urządzenie nie zabiera czekającego tekstu. Flit prosi, aby najpierw wysłać lub usunąć tekst, i sprawdza to ponownie po odczytaniu plików.
- Systemowe sprawdzanie łącza TCP (30 s ciszy, potem co 10 s, 6 prób) wykrywa urządzenie, które zniknęło z sieci.
- Osobny komunikat, gdy drugie urządzenie odrzuci połączenie, zanim odpowie.
- Szyfrowanie, parowanie i protokół transferu bez zmian.

## 0.1.33-dev · v48 · 23.12.2026

- Suma SHA-256 plików od 1 MiB przy wysyłaniu i odbieraniu liczy się kodem natywnym (`webcrypto`), w osobnym izolacie (`FileDigest`, `HashBlock`). Gdy kod natywny nie działa, Flit wraca do poprzedniego sposobu.
- Odbiorca dalej sprawdza sumę całego pliku przed zapisaniem go w folderze. Aktualizator liczy sumy tak jak wcześniej.
- Szyfrowanie, parowanie i protokół transferu bez zmian.

## 0.1.32-dev · v47 · 23.12.2026

- Do urządzenia idzie tylko to, co czekało przy kliknięciu (`Waiting`, `waitingNow`, `HeldText`). Wcześniej tekst albo plik dodany przed potwierdzeniem połączenia szedł razem z resztą. To, co zdjęto z listy przed potwierdzeniem, nie idzie.
- Aktualizator: pobieranie nie usuwa planu ani kopii zapasowej niedokończonej aktualizacji, także innej instalacji (`prepareDownload`). Po niepełnym przywróceniu plan i kopie zostają do kolejnej próby. Nieczytelny plan, albo plan bez wyniku po ręcznej zmianie na inną kompilację, trafia z całym folderem do `update-backup-*`.
- Pliki tymczasowe aktualizatora mają losowe nazwy tworzone na wyłączność, zapisane w planie (`suffix=`). Plan z 0.1.31 nadal się czyta.
- `start-update.ps1` w UTF-8 z BOM: polskie litery w ścieżkach działają w Windows PowerShell 5.1.
- Aktualizację z 0.1.31 wykonuje jeszcze skrypt z 0.1.31.
- Szyfrowanie, parowanie i protokół transferu bez zmian.

## 0.1.31-dev · v46 · 23.12.2026

- Odebrany plik trafia prosto do wybranego folderu (`publish`, `flat`). Zajęta nazwa dostaje numer (`_reserve`), a istniejący plik nigdy nie jest nadpisywany. Pliki, które mogą uruchamiać kod albo wpływać na pliki obok (`needsOwnFolder`: exe, dll, desktop.ini i podobne), dalej dostają podfolder `MOST-xxxx`.
- Postęp na przycisku paska zadań.
- Aktualizator: jedna instalacja naraz i nigdy pod działającą aplikacją (`instance.lock`). Każda zmiana trafia z sumą kontrolną do `plan.txt`, zanim folder się zmieni; po błędzie albo zaniku prądu wracają poprzednie pliki, a znikają tylko te, które dodała ta aktualizacja. Wolne miejsce sprawdzane na początku. Zapisane pliki zostają, aż nowa wersja pokaże okno. Aktualizację z 0.1.30 wykonuje jeszcze stary skrypt.
- Tekst za długi na jedną wiadomość można wysłać jako plik `.txt`, tworzony tylko w pamięci. Odbiorca przyjmuje go jak każdy plik.
- Plik zmieniony na dysku i wybrany ponownie zastępuje stary wpis na liście (wcześniej kończyło się to błędem o rozmiarze).
- Sprzątanie niedokończonych części nie przerywa się, gdy zaczyna się lub kończy transfer, i nie rusza części właśnie wznawianej.
- PowerShell do odczytu masek podsieci uruchamiany pełną ścieżką.
- Szyfrowanie, parowanie i protokół transferu bez zmian.

## 0.1.30-dev · v45 · 23.12.2026

- W trakcie transferu działa ekran startowy: pliki i foldery czekają na liście (`waitingFiles`), a kliknięcie połączonego urządzenia ustawia je za wysyłanymi (`_sendMeanwhile`, `follow`). Gdy ten komputer odbiera, czekają do końca. „Wyczyść” nie rusza plików, które już lecą.
- Tekst można wysłać w każdej fazie transferu. Protokół bez zmian: starsze wersje już go tak przyjmują.
- Pauza (`pauseSending`, `pauseAfter`) przeniesiona z Androida do `transfer_flow.dart` i włączona na Windows. Limit 75 s zostaje, bo odbiorca czeka na dane 2 minuty.
- Opisy pod przełącznikami w kolorze przygaszonym (motyw bez `textColor`), odmiana liczebników (`polishCount`), więcej nazw na liście do wysłania.

## 0.1.29-dev · v44 · 23.12.2026

- GUI 3.0: nowy wygląd z kafli. Ekrany są teraz wspólne dla obu aplikacji (`look.dart`: kolory, czcionki, ikony kreskowe, motyw; `tiles.dart`: kafle i przyciski; `screens.dart`: start, urządzenie, transfer, kod, prośba o odbiór, lista do wysłania). W `interface.dart` zostały pasek okna, ustawienia i bezpieczeństwo. Zniknęły `transfers.dart`, `artwork.dart`, dolna i boczna nawigacja, fale i wykres prędkości.
- Każde urządzenie ma stały kolor w sesji (`ToneBook`, z nazwy). To ozdoba: o tożsamości nadal decyduje kod albo klucz.
- Najpierw pliki albo tekst, potem urządzenie (`openDevice`, `sendWaiting`): to, co czeka na starcie, rusza po obustronnym potwierdzeniu i tylko w połączeniu, które zaczął użytkownik. Połączenie przychodzące niczego nie wysyła.
- „Dorzuć” (`following`): pliki dodane w trakcie idą jako kolejny transfer. Pliki, które trafiły na listę inaczej, czekają na osobne kliknięcie.
- Upuszczanie na start, na urządzenie i na otwarte połączenie zamiast okna Szybki zrzut.
- Pytanie o kod pojawia się dopiero wtedy, gdy jest co porównać: zaufane urządzenie i QR mają chwilę, żeby potwierdzić się same (`codeHeld`).
- W szerokim oknie plik, który może uruchomić kod, ma duży przycisk „Odrzuć” zamiast „Odbierz”. Przy ostrzeżeniu o innym kluczu pierwsza i czerwona jest odpowiedź „Różni się, rozłącz”.
- Historia zapisuje też nazwę drugiego urządzenia (piąte pole wpisu); starsze wpisy nadal się czytają.
- Czcionki Bricolage Grotesque i DM Sans (SIL OFL 1.1) w `shared/fonts`, dołączane przez workflowy.
- Szyfrowanie, parowanie i protokół transferu bez zmian.
- Wydania i aktualizacje w MOST-Project zamiast MOST-Website (`updateFeed`, `updateDownloads`); publikuje osobne zadanie `publish` z tokenem GitHuba na czas jednego uruchomienia, bez `MOST_RELEASES_TOKEN`. Wersje do 0.1.28 szukają aktualizacji w starym miejscu, więc 0.1.29 instaluje się ręcznie.
- Nowa nazwa: Flit (dawniej MOST) i nowe logo (`brand.dart`, wspólny). Zmieniło się tylko to, co widać. Bez zmian: `pl.majestic.most`, `most://`, teksty protokołu, foldery `MOST-xxxx` i ustawień, `most.exe`, nazwy plików wydań i adres aktualizacji.
- Jedno repozytorium MOST-Project: `windows/`, `android/` i `shared/` (wspólny kod i testy w jednej kopii). Workflow kopiuje `shared/` obok plików aplikacji przed analizą, testami i kompilacją.
- `session_flow.dart` (wspólny): cały przebieg sesji jako rozszerzenie `SessionFlow` na `MostHomeState`: wymiana kluczy, tożsamość, zaufane urządzenia, QR, zatwierdzenie, pętla ramek, wysyłanie tekstu. Różnica platform tylko w `sessionReachedCode`.
- Nowy klucz tożsamości (`IdentityStore.renew`, `TrustStore.restart`): nowe ziarno zapieczętowane jak poprzednie, nowy klucz HMAC listy, lista zaufanych pusta; bez sejfu stara zapieczętowana kopia jest usuwana. W Centrum bezpieczeństwa z drugim potwierdzeniem.
- `TrustStore.prune`: urządzenia nieużywane przez 90 dni są zapominane przy starcie (wpis w dzienniku).
- `AttemptGuard`: 5 nieudanych uzgodnień (zły klucz, zobowiązanie, tożsamość, potwierdzenie, QR, przekroczony czas kroku) z jednego adresu w 10 minut blokuje nowe połączenia z niego na 10 minut.
- Sejf: `SeedVault.open` rozróżnia „nigdy nie otworzę” (null) i „teraz nie mogę” (wyjątek). Po trzech nieudanych próbach działa tymczasowy klucz na jedno uruchomienie, a zapieczętowany klucz i lista zaufanych zostają nietknięte; wcześniej chwilowy błąd trwale zastępował tożsamość.
- Kod QR na ekranie zmienia się po 8 minutach, token działa 10; po użyciu tokenu odświeżanie liczy się od nowego. Powiadomienie „porównaj kod” tylko wtedy, gdy naprawdę jest co porównać (0,75 s po pokazaniu kodu).
- Tekst: kolejka do 20 nieprzeczytanych tekstów (`textQueue`), szkic edytora w pamięci (`textDraft`), jedno powiadomienie na 3 s; okna tekstu wspólne dla obu platform (`sharedTextWindow`).
- Testy wznawiania przecinają połączenie przez przekaźnik po dokładnej liczbie bajtów zamiast odpytywać licznik (plik 16 MiB mógł dojść w całości przed zerwaniem).
- `transfer_flow.dart` (wspólny): cały przebieg transferu jako rozszerzenie `TransferFlow` na `MostHomeState`; różnice platform (zapis, powiadomienia, usługa Androida) w bloku „Platform side of transfers” każdego `main.dart`. Niepotwierdzony plik jest liczony (SHA-256) od nowa; plik zapisany mimo zerwanego połączenia trafia do historii.
- `send_again.dart` (wspólny): „Wyślij ponownie” w historii. Położenie wysłanego pliku tylko w pamięci (`sentFiles`), do zamknięcia aplikacji.
- Testy z wrogim urządzeniem (`attacker.dart`, `hostile_test.dart`, `hostile_app_test.dart`): prawdziwy protokół, 23 błędne wiadomości i 13 rodzajów błędnych danych po zgodzie; zawsze rozłączenie i zero plików.

## 0.1.28-dev · v43 · 18.12.2026

- Wspólna sesja (`secure_session.dart`, identyczny z Androidem): zatwierdzenie (`approve:<rola>[:qr:<HMAC>]`) i ramki AES-256-GCM (klucz na kierunek, AAD = transkrypt + rola + numer) w jednej klasie `SecureSession`; testy powtórzenia, przestawienia i odbicia ramek.
- Parowanie przez QR: `most://connect/<IPv4>?k=<klucz Ed25519>&t=<token 16 B>`. Skanujący sprawdza, że druga strona podpisuje tym kluczem (inaczej „QR mismatch” i rozłączenie), i dołącza do zatwierdzenia HMAC-SHA256(token, `MOST-qr-v1:<rola>` ‖ transkrypt). Wyświetlający przyjmuje dowód tylko z ważnym tokenem (10 min, jednorazowy). Obie strony zatwierdzają się same i zapamiętują. Stary kod QR (sam adres) nadal działa z porównaniem kodu.
- Sejf systemowy (`vault.dart`): ziarno tożsamości zapieczętowane przez DPAPI (`CryptProtectData`, konto bieżącego użytkownika, dodatkowa entropia `MOST-identity-v1`) w `identitySealed`; jawne `identitySeed` jest usuwane po udanym zapieczętowaniu i sprawdzeniu odczytu.
- Lista zaufanych urządzeń z HMAC-SHA256 (klucz z HKDF ziarna) jako ostatni wiersz `#mac:`; lista zmieniona poza MOST jest czyszczona i zapisywana w dzienniku bezpieczeństwa. Stan klucza w Ustawienia → Bezpieczeństwo.

## 0.1.27-dev · v42 · 18.12.2026 · protokół v3

- Zaufane urządzenia (`trust.dart`, wspólny z Androidem): stała tożsamość Ed25519 (ziarno w ustawieniach), po uzgodnieniu kluczy linia `MOST3-id` z kluczem i podpisem nad transkryptem (rola + `MOST-handshake-v3` ‖ zobowiązanie ‖ klucze), szyfrowana kluczem sesji `identity-v3`. Zaufana strona zatwierdza się sama; druga strona bez zaufania nadal porównuje kod. Ostrzeżenie, gdy znana nazwa ma inny klucz. Lista w Ustawienia → Bezpieczeństwo (odcisk, daty, usuwanie).
- Handshake v3: prefiksy `MOST3-commit` / `MOST3-key`, transkrypt `MOST-handshake-v3`; wersje 1 i 2 dostają komunikat o aktualizacji.
- Wysyłanie tekstu (`text_share.dart`): wiadomość `{"type":"text"}` w zweryfikowanej sesji, do 30 000 B; okno pisania (wklejanie ze schowka) i okno odebranego tekstu (kopiowanie, ostrzeżenie o linkach i ukrytych znakach kierunku). Powiadomienie bez treści.
- Foldery (`folders.dart`): ZIP przez ZipArchive w PowerShell bez okna; ścieżki w `job.json`, nazwy wpisów z `/`, bez punktów ponownej analizy (dowiązań), puste foldery zachowane; czyszczenie `%TEMP%\MOST-zip` przy starcie.

## 0.1.26-dev · v41 · 18.12.2026

- Ustawienia → Bezpieczeństwo (`security_center.dart`, wspólny z Androidem): zabezpieczenia, bieżące połączenie, test (RNG, SHA-256 KAT, handshake v2, odrzucenie podmienionego klucza, AES-256-GCM, wykrycie zmienionego bitu i powtórzonej ramki, filtr sieci lokalnej, nazwy plików; na Windows także klucz aktualizacji i Mark of the Web), dziennik zdarzeń tylko w pamięci, dobre praktyki.

## 0.1.25-dev · v40 · 18.12.2026

- „Co nowego”, potwierdzenie kodu i prośba o odbiór pliku jako okna nad obszarem roboczym (`OverlayWindow`), zamiast podmiany ekranu.
- Wspólne tło okien `Veil` (`veil.dart`, z Androidem): rozmycie 8 px i przyciemnienie; także pod Szybkim zrzutem i ostrzeżeniem o wersji rozwojowej.

## 0.1.24-dev · v39 · 18.12.2026 · bezpieczeństwo

- Uzgadnianie kluczy v2 (`handshake.dart`, wspólny z Androidem): `MOST2-commit` SHA-256("MOST-commit-v2" ‖ klucz inicjatora) → `MOST2-key` odpowiadającego → `MOST2-key` inicjatora, sprawdzany względem zobowiązania. Transkrypt `MOST-handshake-v2` ‖ zobowiązanie ‖ klucze. Usuwa atak „urodzinowy” na 64-bitowy kod (ok. 2^32 prób → jedna próba, 2^-64). Starsze wersje dostają komunikat o aktualizacji. Limit 15 s na każdy krok.
- Połączenia TCP tylko z adresów lokalnych (prywatne, link-local, loopback, 100.64/10, fc00::/7); pakiety wykrywania spoza sieci lokalnej pomijane; odpowiedzi „reply” najwyżej raz na sekundę na adres.
- Mark of the Web (`Zone.Identifier`, ZoneId=3) dla odebranych plików.
- Aktualizator: wymagany podpisany manifest `.release` (product, version, build, file, sha256); ponowna weryfikacja SHA-256 paczki tuż przed instalacją.
- `SetDllDirectoryW(L"")` w runnerze; akcje GitHub przypięte do commitów, `persist-credentials: false`.
- Rozszerzona lista typów plików wymagających osobnego potwierdzenia.

## 0.1.23-dev · v38 · 18.12.2026

- Ostrzeżenie o wersji rozwojowej: etykiety obu przycisków zmniejszają się zamiast ucinać („Zamknij” było ucięte na telefonie).

## 0.1.22-dev · v37 · 18.12.2026

- Powiadomienia w aplikacji w stylu MOST (`toast.dart`, wspólny z Androidem): pływająca karta na dole, na środku okna, z ikoną sukcesu, ostrzeżenia, błędu lub informacji (rozpoznawane po treści komunikatu).
- Ostrzeżenie o wersji rozwojowej mniejsze: ograniczone skalowanie tekstu, przyciski obok siebie, ikony przy punktach.
- Typ pliku: `fileTypeLabel` („Obraz · JPG”), `FileBadge` od 40 px pokazuje rozszerzenie, nowy `FileTile` w karcie sesji; typ w kolejce, ofercie i historii. Kolejka pokazuje łączny rozmiar.
- Komunikaty o połączeniu bez „TCP” („Rozłączono”, „Łączenie…”, „Brak połączenia”).

## 0.1.21-dev · v36 · 18.12.2026

- Ostrzeżenie o wersji rozwojowej przy starcie (`dev_warning.dart`, wspólny z Androidem): zaznaczenie „Rozumiem ryzyko”, przycisk „Akceptuję ryzyko” albo zamknięcie aplikacji. Akceptacja zapisana dla danej wersji, wraca po aktualizacji. Wykrywanie startuje dopiero po akceptacji.

## 0.1.20-dev · v35 · 18.12.2026

- Przygotowanie pliku: `FileHashes` liczy SHA-256 całego pliku w tle od chwili dodania (pliki od 8 MiB), pamięta wynik według ścieżki, rozmiaru i czasu modyfikacji, a po nieukończonym wysłaniu go zapomina. Windows liczy przez CNG (`bcrypt.dll`, instrukcje SHA procesora) w osobnym izolacie, Android przez systemowy `MessageDigest` (Conscrypt/BoringSSL); każdy błąd wraca do sumy w Dart. Sumowanie w trakcie odbioru bez zmian. Protokół bez zmian.
- Ikony plików według rozszerzenia (`file_kinds.dart`, wspólny z Androidem) w kolejce, ofercie, karcie sesji i historii.
- Szybki zrzut: całe okno się przewija, lista urządzeń ukryta przy aktywnym połączeniu, łagodniejszy cień.
- Test zgodności sumy CNG z sumą w Dart (pliki 0 B – 33 MiB).

## 0.1.19-dev · v34 · 18.12.2026

- Wznawianie po zamknięciu lub awarii aplikacji odbiorcy: rekord części (`PartialStore.track`) powstaje przy akceptacji, przed pierwszym bajtem, a nie dopiero przy wykrytym zerwaniu. Wcześniej zabicie aplikacji (np. Android kończy proces po zamknięciu) nie zostawiało rekordu, a sprzątanie przy starcie usuwało plik jako pozostałość. Pobieranie w toku nie jest liczone jako niedokończone ani usuwane przez wygasanie; po zapisie rekord znika.

## 0.1.18-dev · v33 · 18.12.2026

- Szybki zrzut przy zweryfikowanej sesji: całe okno jest celem upuszczenia i wysyła pliki do połączonego urządzenia (wcześniej upuszczenie było ignorowane, bo obsługiwało tylko niepołączone urządzenia). Odbiorca nadal akceptuje lub odrzuca pliki.

## 0.1.17-dev · v32 · 18.12.2026

- Szybki zrzut jako okno dialogowe na przyciemnionym oknie (bariera zamyka je kliknięciem, pasek tytułu zostaje aktywny); układ aplikacji pod spodem się nie zmienia, weryfikacja kodu nadal zajmuje całe okno.
- „Nie pokazuj ponownie dla tej wersji” tylko przy automatycznym pokazaniu po aktualizacji; otwarcie z O aplikacji niczego nie zapisuje. Tytuł „Dziennik zmian” ma jawny kolor (był niewidoczny).

## 0.1.16-dev · v31 · 18.12.2026

- Urządzenie aktywnej sesji nie wygasa z listy i nie znika po pakiecie `bye`, więc karta połączenia pokazuje jego nazwę.
- Zajęty port (EADDRINUSE: 98 / 10048) daje czytelny komunikat zamiast „UDP (bind)” lub surowego błędu TCP.
- Android 0.3.20 naprawia przyczynę: po zamknięciu aktywności proces trzymany przez usługę w tle zostawiał otwarte gniazda Darta na portach 45873/45874.

## 0.1.15-dev · v30 · 18.12.2026

- Zmiana sieci: lista urządzeń i zaznaczenie zostają, gdy tylko przybywa adres; przy utracie adresu znikają urządzenia oprócz połączonego.
- Podtrzymanie sesji (`wait`) także podczas weryfikacji i zapisu, nie tylko przy sprawdzaniu zachowanej części; najwyżej 30 minut.
- Sprzątanie przy starcie: folder MOST-xxxx w folderze pobierania, który zawiera wyłącznie `.most-part` i nie jest zachowaną częścią. Nazwa `.most-part` jest zablokowana dla odbieranych plików, więc nie może to dotknąć pliku użytkownika.
- Wolne miejsce liczy zachowaną część tylko przy faktycznym wznowieniu.
- Można zachować i wznowić także kompletny, jeszcze niezapisany plik (wznowienie od pełnego rozmiaru wysyła tylko `end`).
- Wspólne pliki Windows/Android są identyczne bajt w bajt; test `shared_files_test` pilnuje ich sum SHA-256.
- Testy: dwa zerwania z rzędu, zerwanie podczas przygotowania odbioru, wznowienie od dokładnego przesunięcia, sprzątanie pozostałości, zablokowana nazwa.

## 0.1.14-dev · v29 · 17.12.2026

- Wznawianie przerwanych transferów. Odbiorca zachowuje odebraną część (od 1 MiB) w ukrytym folderze MOST-xxxx; ponowne wysłanie tego samego pliku (ta sama nazwa, rozmiar i SHA-256) zaczyna od miejsca przerwania. Zachowane bajty trafiają ponownie do SHA-256, więc weryfikacja obejmuje cały plik.
- Ustawienia → Przerwane transfery: przechowywanie 1 h / 24 h (domyślnie) / wyłączone, licznik i usuwanie niedokończonych plików. W preferencjach są tylko metadane; usuwany może być wyłącznie plik .most-part w folderze MOST-xxxx.
- Protokół: oferta i akceptacja niosą flagę `resume`, akceptacja opcjonalne `from`, nowe komunikaty `wait` (podtrzymanie podczas sprawdzania części) i `cancel`. Wysyłane tylko do wersji, które je ogłosiły; ze starszymi wszystko działa jak wcześniej.
- Sprawdzanie wolnego miejsca przed przyjęciem pliku (`reject` z powodem `space`).
- Anulowanie: druga strona dostaje informację i pokazuje „Nadawca/Odbiorca anulował transfer”; anulowany plik nigdy nie jest zachowywany. Wysyłanie bloków działa obok czytania komunikatów, więc anulowanie przez odbiorcę dociera od razu.
- Wykrywanie zmiany sieci: lista urządzeń i adresy broadcast odświeżają się od razu, sesja na utraconym adresie kończy się komunikatem.
- Pakiet `bye` przy wyłączeniu wykrywania i zamknięciu MOST; urządzenia bez sygnału znikają po 8 s (wcześniej do 15 s).
- Wspólna tabela komunikatów Windows/Android i test sprawdzający tłumaczenia.
- Testy: wznowienie po zerwaniu, uszkodzona część, starszy nadawca i odbiorca, wznawianie wyłączone, brak miejsca, anulowanie z komunikatem, wygasanie urządzeń.

## 0.1.13-dev · v28 · 17.12.2026

- Ekran nowości przy starcie (jak w Androidzie): wersja, etap rozwoju, rozwijany dziennik zmian, „Nie pokazuj ponownie dla tej wersji”. Dostępny też z karty „O aplikacji”.
- Szybki zrzut otwiera się jako panel nad aplikacją, w stylu okna porównania kodu. Okno nie zmienia już rozmiaru ani nie przypina się nad innymi.
- Widok połączenia pokazuje ten komputer i drugie urządzenie z ikonami, nazwą, modelem telefonu i stanem (weryfikacja / zaszyfrowane). Nowa ikona telefonu w stylu ilustracji komputera.
- Ustawienia zaawansowane: tryb zgodności (bloki 16 KiB Base64), stan wykrywania i połączenia, adresy IPv4, szczegóły protokołu, diagnostyka transferu, dziennik sieci do skopiowania.
- Usunięto skróty klawiaturowe i przycisk języka z paska okna (język jest w Ustawieniach).
- Paczka zawiera biblioteki Visual C++ (MSVCP140, VCRUNTIME140, VCRUNTIME140_1); wcześniej MOST mógł nie uruchomić się na czystym Windows.
- Aktualizacja: kopia zapasowa podmienianych plików i przywrócenie po błędzie, rozpakowanie przez .NET (działa także po uruchomieniu MOST z PowerShell 7), skrypt startuje bez migającego okna PowerShell, pobieranie można przerwać.
- Testy stabilności: 24 pliki w sesji, 64 MiB, 8 sesji pod rząd, anulowanie przez każdą ze stron, zerwane połączenie.

## 0.1.12-dev · v27 · 17.12.2026

- Karta Diagnostyka transferu w Ustawieniach: czasy etapów, prędkość średnia i najwyższa, liczba bloków, anonimowy raport do skopiowania.
- Ten sam model diagnostyki co w Androidzie 0.3.15-dev.

## 0.1.11-dev · v26 · 17.12.2026

- Wersja testowa aktualizatora, bez innych zmian.

## 0.1.10-dev · v25 · 17.12.2026

- Skrypt aktualizacji uruchamiany przez WMI, poza procesem MOST; MOST zamyka się dopiero po potwierdzeniu startu skryptu.
- Skrypt zapisuje znacznik startu, zawsze uruchamia MOST ponownie, a przerwana aktualizacja jest zgłaszana przy następnym starcie.

## 0.1.9-dev · v24 · 17.12.2026

- Wybór języka i motywu jako kontrolka segmentowa zamiast rozwijanych list, spójnie z Androidem.
- Pierwsza wersja instalowana przez aktualizator.

## 0.1.8-dev · v23 · 17.12.2026

- Aktualizator w Ustawieniach: pobieranie wersji testowych z MOST-Website, weryfikacja podpisu RSA i SHA-256, podmiana plików po zamknięciu i ponowne uruchomienie.
- CI pakuje wydanie do ZIP, podpisuje je kluczem MOST, sprawdza podpis kluczem z aplikacji i publikuje pre-release; zostawia 5 najnowszych wersji Windows.
- Wersja i numer kompilacji pochodzą z `appVersion` i `appBuild`.
- Testy: wybór wydania, odrzucanie niepodpisanych i obcych paczek, weryfikacja podpisu, skrypt podmiany.

## 0.1.7-dev · v22 · 17.12.2026

- SHA-256 plików od 1 MiB liczone na osobnym izolacie, równolegle z odbiorem i odczytem. Implementacja Dart jak w 0.1.5, protokół bez zmian.
- Wycofano natywne SHA-256 z 0.1.6: benchmark CI ~107 MiB/s wobec ~94 MiB/s w Dart; na urządzeniach odbiór Android → Windows spadł do ~40 MiB/s (0.1.5: 57–60 MiB/s).
- Testy obejmują ścieżkę w izolacie i bez niego, ograniczoną kolejkę i przerwanie.

## 0.1.6-dev · v21 · 17.12.2026

- Natywne SHA-256 (BoringSSL przez webcrypto) zastępuje implementację Dart przy przygotowaniu oferty i odbiorze. Suma i protokół bez zmian, zgodność ze starszymi wersjami zachowana.
- Kolejka danych dla sumy kontrolnej ograniczona do 4 MiB, porzucona suma zwalnia kontekst natywny.
- Nowe testy: wektory wzorcowe, zgodność z implementacją Dart dla różnych podziałów danych, ograniczona kolejka, porzucenie, odbiór i zapis pliku.
- Wersje 0.1.1–0.1.5 opisuje README.

## 0.0.7-dev · v11 · 16.12.2026

- Kolejka wysyła po jednym pliku do 16 MiB, po jednorazowym porównaniu kodu i osobnej zgodzie odbiorcy na każdą ofertę. Kolejny plik wymaga potwierdzenia zapisu poprzedniego oraz obsługi kolejki po obu stronach.
- Dodano zatrzymanie po odrzuceniu, anulowanie z rozłączeniem, wysyłkę zwrotną i obsługę wielu plików w Szybkim zrzucie.
- Opcjonalny zasobnik i powiadomienia w tle używają bibliotek systemowych Windows. Integracja z szablonem Flutter znajduje się w `app/windows/setup.ps1`. Ustawienia są domyślnie wyłączone.
- Dodano filtrowanie historii po nazwie i kierunku, skróty klawiaturowe, kopiowanie adresów IP i otwieranie folderów w Eksploratorze.
- Nowe testy obejmują kolejkę TCP i obsługę interfejsu. Działanie powiadomień na pulpicie oraz fizyczna sieć LAN wymagają osobnego sprawdzenia.
- [Build #21](https://github.com/3mmajestic/MOST/actions/runs/49701099063) przeszedł analizę, 41/41 testów i kompilację Windows x64. Dodano osobny test startu EXE, blokady drugiej kopii i ponownego uruchomienia do kolejnych kompilacji.

## 0.0.6-dev · v10 · GUI 2.0 · 16.12.2026

- Drugie uruchomienie na Windows wyświetla systemowe okno błędu z przyciskiem OK. Proces kończy się przed wywołaniem `runApp`. Blokada plikowa z v9 pozostaje aktywna w pierwszym procesie.
- Komunikat rozróżnia zajętą blokadę i błąd dostępu do danych. Język komunikatu wynika z ustawień systemu Windows. Dodano dwa testy wyboru treści.
- Weryfikacja po kompilacji będzie wymagać uruchomienia drugiej kopii, zamknięcia komunikatu i potwierdzenia, że pierwsze okno nadal działa. Po jego zamknięciu należy sprawdzić ponowny start.
- Dodano ikonę MOST, własny pasek okna Windows, animowane powitanie i fale, responsywną nawigację, wybór języka PL/EN oraz motywu. Animacje można wyłączyć.
- Przy pierwszym starcie użytkownik wybiera, czy włączać wykrywanie automatycznie. Preferencję można zmienić w ustawieniach.
- Szybki zrzut przypina okno nad innymi. Upuszczenie pliku na urządzeniu rozpoczyna połączenie. Weryfikacja kodu, wysłanie i odbiór wymagają świadomej decyzji.
- Dodano opcjonalną historię lokalną do 50 wpisów, dźwięk zakończenia i domyślny folder pobierania. Odbiorca nadal zatwierdza każdy plik.
- Ręczny workflow Windows pobiera commit wybranej gałęzi i kopiuje wszystkie moduły GUI oraz ikonę. Dodano window_manager 0.5.1, testy historii i testy widżetów.
- Po poprawce walidacji wpisów historii [build #17](https://github.com/3mmajestic/MOST/actions/runs/49696664319) przeszedł analizę, 26/26 testów i kompilację Windows x64. Dwie instancje w jednym procesie testowym przesłały przez lokalne TCP pliki 0 B i 32 805 B. Test na dwóch urządzeniach pozostaje otwarty.
- Po #17 poprawiono kolejność odpowiedzi przy równoczesnych ofertach, gdy jedna strona jeszcze odczytuje plik. Rozszerzono testy o zmianę rozmiaru źródła, przerwanie sesji, jednoczesne oferty i transfer 16 MiB.
- [Build #18](https://github.com/3mmajestic/MOST/actions/runs/49697479891) zakończył się czystą analizą, wynikiem 29/29 i kompilacją Windows x64. Test maksymalnego rozmiaru porównał wszystkie 16 777 216 bajtów zapisanego pliku z danymi źródłowymi.
- Dodano dwa testy przerwania połączenia TCP podczas wysyłania danych i przy wysyłaniu potwierdzenia. Symulacja błędów działa wyłącznie w testach.
- [Build #19](https://github.com/3mmajestic/MOST/actions/runs/49698252240) zakończył się wynikiem 31/31 i kompilacją Windows x64. Potwierdzono przerwanie transferu oraz zachowanie pliku po utracie potwierdzenia na lokalnym TCP.

## 0.0.5.1-dev · v9 · 15.12.2026

- [GitHub Actions](https://github.com/3mmajestic/MOST/actions/runs/49643532618) potwierdził czystą analizę, 17/17 testów automatycznych, kompilację Windows x64 i zapis artefaktu. Transfer między fizycznymi urządzeniami pozostaje do sprawdzenia.
- Odbiorca zapisuje plik w unikalnym podfolderze. Błąd potwierdzenia nie usuwa zapisanego pliku.
- Dodano kolejkę wysyłania, obsługę równoczesnych ofert i ochronę przed wyścigiem podczas akceptacji. Zmieniono bufory oraz diagnostykę.
- Dodano 15 testów regresji obejmujących sesję, ramki, limity, nazwy plików i zapis.

## 0.0.5-dev

- Pierwsza eksperymentalna implementacja szyfrowanego transferu jednego pliku do 16 MiB. Osobne klucze kierunkowe, zgoda odbiorcy, kontrola SHA-256 i potwierdzenie zapisu.

## 0.0.4.2-dev · v8

- Poprawiono odliczanie 90 sekund i widok akceptacji obu urządzeń. Dodano blokadę drugiej instancji. Użytkownik potwierdził 18/18 testów funkcjonalnych.

## 0.0.4 – 0.0.4.1

- Połączenie TCP, uzgadnianie kluczy, kod weryfikacyjny i obustronna akceptacja.

## 0.0.1 – 0.0.3.2

- Pierwszy prototyp Windows, wybór i przeciąganie plików, zapis nazwy urządzenia, wykrywanie UDP oraz diagnostyka sieci lokalnej.

## Wczesne etapy (0.0.1 – 0.0.7)

| Version | Milestone | Status |
| --- | --- | --- |
| 0.0.1 | Foundation | Build and runtime verified |
| 0.0.2 | Visual Foundation | Build and user tests passed |
| 0.0.3 | Discovery | Build passed; one-way discovery confirmed between Ethernet PC and Wi-Fi laptop |
| 0.0.3.1 | Discovery Fix | Superseded by 0.0.3.2 |
| 0.0.3.2 | UDP Diagnostics | Build and bidirectional discovery verified |
| 0.0.4 | TCP Foundation | Build, bidirectional connections and disconnection verified |
| 0.0.4.1 | Secure Handshake | 9/10 functional checks |
| 0.0.4.2 | Handshake Fix & UI Polish | Windows build confirmed, 18/18 functional checks |
| 0.0.5 | First Encrypted File Transfer | Initial implementation, real transfer unverified |
| 0.0.5.1 | Transfer Stability | Windows build v9 passed 17/17 automated tests. Device transfer pending |
| 0.0.6 | GUI 2.0 | [Windows #19](https://github.com/3mmajestic/MOST/actions/runs/49698252240), 31/31 tests including 7 loopback scenarios |
| 0.0.7 | File queues and Windows | [Windows #21](https://github.com/3mmajestic/MOST/actions/runs/49701099063), 41/41 tests. Physical LAN testing is pending |
