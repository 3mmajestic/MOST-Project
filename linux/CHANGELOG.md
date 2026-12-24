# Historia zmian Flit dla Linuksa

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
