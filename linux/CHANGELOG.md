# Historia zmian Flit dla Linuksa

## 0.4.0-beta · b5 · 26.12.2026

- Pierwsza beta. Numer wersji jest wspólny dla Windows, Androida i Linuksa; numery build zostają osobne.
- Ostrzeżenie przy starcie mówi „Wersja beta”. Nadal nie ma niezależnego audytu bezpieczeństwa.
- Szyfrowanie, parowanie i protokół transferu bez zmian.

## 0.1.3-dev · b4 · 25.12.2026

- Wysyłanie do kilku urządzeń (`several.dart`): zaznaczone urządzenia dostają te same pliki i tekst po kolei, każde w zwykłym połączeniu, z własnym sprawdzeniem klucza albo kodu i według własnych ustawień odbioru. Odbiorcy nie potrzebują nowej wersji. „Ponów nieudane” wysyła tylko to, czego dane urządzenie nie potwierdziło. Na końcu jest jedno powiadomienie.
- Zaufany klucz wystarcza bez pytania tylko urządzeniu wybranemu na liście (`Choice`, `openDevice`), także przy jednym. Gdy tę samą nazwę ma więcej niż jedno urządzenie, Flit prosi o porównanie kodu przy każdym nowym połączeniu, a po zmianie nazwy zaufanego urządzenia raz (z zaznaczonym „Zapamiętaj to urządzenie”).
- Wykrywanie (`discovery.dart`) samo otwiera port ponownie, a adres, do którego nie ma drogi, pomija przez 30 s. Zamiast „Błąd UDP” jest „Brak sieci”. Działa też bez bramy.
- Ekran „Odebrane!” zostaje po rozłączeniu nadawcy, a komunikat na końcu podaje prawdziwy powód.
- Pliki i tekst ruszają także wtedy, gdy druga strona potwierdziła kod pierwsza.
- Szyfrowanie, parowanie i protokół transferu bez zmian.

## 0.1.2-dev · b3 · 24.12.2026

- Ctrl+V i Shift+Insert (`clipboard.dart`, `flit_shell.cc`): pliki skopiowane w menedżerze plików albo obraz ze schowka trafiają tam, gdzie po upuszczeniu na okno, a tekst do okna „Wyślij tekst”. PNG idzie bajt w bajt, a BMP i JPEG ze schowka Flit zapisuje jako PNG. Samego GIF-a nie wkleja. Limity: 1000 pozycji, 64 MiB i 64 mln pikseli.
- Miniatury zdjęć (`thumbnail.dart`) powstają tylko w pamięci, a po odebraniu dopiero po sprawdzeniu SHA-256 i zapisie. Rodzaj, rozmiar (do 40 MiB) i wymiary są sprawdzane przed dekodowaniem.
- Odbiór bez pytania (`auto_receive.dart`): domyślnie wyłączony, włączany osobno przy zaufanym urządzeniu. Zgoda leży na liście zaufanych urządzeń, objętej HMAC. Pliki, które mogą coś uruchomić, i listy z choć jednym takim plikiem dalej wymagają zgody.
- Więcej typów plików wymaga osobnej zgody (`reviewExtension`): programy i skrypty Linuksa, skrypty popularnych programów i reszta typów z list Outlooka i Chrome'a. Plik z nazwą od kropki dostaje własny folder `MOST-xxxx`.
- Szyfrowanie, parowanie i protokół transferu bez zmian.

## 0.1.1-dev · b2 · 24.12.2026

- Folder w archiwum `.tar.gz` nazywa się `flit-transfer` zamiast `Flit`, żeby nie mieszał się z folderem na odebrane pliki o tej samej nazwie. Paczka `.deb` instaluje się jak wcześniej.

## 0.1.0-dev · b1 · 24.12.2026

- Pierwsza wersja testowa: aplikacja z `windows/` z własnym oknem GTK. Szyfrowanie, parowanie i protokół transferu są takie same.
- Klucz tożsamości zaszyfrowany AES-256-GCM kluczem z pęku kluczy systemu (`KeyringVault`, libsecret).
- Zasobnik (StatusNotifier) i powiadomienia bez nazw plików (`flit_shell.cc`). Okno chowa się tylko wtedy, gdy pulpit pokazuje ikonę, i wraca, gdy zasobnik zniknie.
- Zamykanie: wtyczka `window_manager` odłączała obsługę zamykania Fluttera, przez co Flit nie żegnał się z urządzeniami w pobliżu, a proces kończył się błędem.
- Upuszczanie: okno przyjmuje tylko listę plików. `desktop_drop` prosił najpierw o zwykły tekst i gubił nazwy z `#` lub `%`.
- Informacja o nowej wersji bez samodzielnej instalacji.
- Paczki `.deb` (`flit-transfer`) i `.tar.gz`, podpisane kluczem aktualizacji.
