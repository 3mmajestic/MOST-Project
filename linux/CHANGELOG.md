# Historia zmian Flit dla Linuksa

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
