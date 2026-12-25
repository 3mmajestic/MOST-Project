# Flit

**Różne urządzenia. Jedno połączenie.** · [English](README.md)

Flit dla Windows: bezpośrednie, szyfrowane przesyłanie plików z Androidem i innymi komputerami w sieci lokalnej, bez kont, chmury i reklam.

> **Wersja rozwojowa.** Flit jest wciąż testowany i nie przeszedł niezależnego audytu bezpieczeństwa. Każda nowa wersja zaczyna od ostrzeżenia o ryzyku. Nie przesyłaj poufnych danych ani jedynych kopii plików.

**Aktualna wersja: 0.1.37-dev** · [Pobierz](https://3mmajestic.github.io/MOST-Website/download/) · [Dziennik rozwoju](https://3mmajestic.github.io/MOST-Website/devlog/windows/) · [Plan rozwoju](https://3mmajestic.github.io/MOST-Website/roadmap/) · [Historia wersji](CHANGELOG.md)

## Co już działa

- GUI 3.0: kafle zamiast menu, te same ekrany co na Androidzie. Wybierz pliki, folder albo tekst, a potem urządzenie; każde ma swój kolor i swój ekran.
- Wykrywanie urządzeń w pobliżu (UDP 45873), kod QR dla telefonu i łączenie adresem IP (TCP 45874). Działa też bez routera i samo wraca po chwilowym zaniku sieci.
- Zaufane urządzenia: po pierwszym porównaniu kodu zapamiętane urządzenie łączy się bez kodu, potwierdzając się podpisem Ed25519 nad każdą sesją. Gdy wybierzesz z listy urządzenie, a inne ma tę samą nazwę, Flit i tak prosi o kod. Po zmianie nazwy zaufanego urządzenia prosi raz i zapamiętuje nową, jeśli zostawisz zaznaczone „Zapamiętaj to urządzenie”.
- Odbiór bez pytania od zaufanych urządzeń: domyślnie wyłączony, włączany osobno przy każdym (Ustawienia → Bezpieczeństwo). O programy, skrypty i inne pliki, które mogą coś uruchomić, Flit pyta zawsze. Rozpoznaje je po nazwie.
- Wysyłanie tych samych plików i tekstu do kilku urządzeń, po kolei. Każde ma własne połączenie, sprawdzenie klucza albo kodu i zgodę, a odbiorcy nie potrzebują najnowszej wersji.
- Wysyłanie tekstu: linki, notatki i schowek, szyfrowane jak pliki.
- Foldery pakowane do jednego ZIP-a (przycisk Folder albo upuszczenie).
- Parowanie przez QR: kod niesie klucz urządzenia i jednorazowy token, więc zeskanowanie zastępuje porównanie kodu; inny klucz przerywa połączenie.
- Klucz tożsamości zapieczętowany przez Windows DPAPI; lista zaufanych urządzeń chroniona HMAC-SHA256.
- Wzajemna weryfikacja: uzgadnianie kluczy X25519 (wersja 3, z zobowiązaniem klucza i podpisaną tożsamością urządzenia), HKDF-SHA256, AES-256-GCM i 16-znakowy kod porównywany na obu ekranach.
- Transfer strumieniowy w szyfrowanych blokach 64 KiB i kolejki plików; suma SHA-256 całego pliku liczy się natywnie w tle i jest sprawdzana przed zapisem.
- Wznawianie: przerwany transfer rusza od miejsca przerwania, także po awarii. Części są trzymane 1 lub 24 godziny (domyślnie) albo wcale.
- Upuszczanie plików na ekran startowy, na urządzenie albo na otwarte połączenie. „Dorzuć” dodaje pliki, gdy inne są w drodze.
- Ctrl+V: pliki skopiowane w Eksploratorze albo obraz ze schowka, na przykład zrzut ekranu. Skopiowany tekst otwiera okno „Wyślij tekst”. Flit czyta schowek tylko po naciśnięciu skrótu.
- Kontrola wolnego miejsca przed odbiorem, jasne komunikaty i powiadomienia.
- Typ pliku pokazany ikoną, rodzajem i rozszerzeniem na liście i w prośbach; osobne ostrzeżenie przy plikach, które mogą uruchomić kod.
- Miniatury zdjęć na liście do wysłania i po odebraniu, tworzone tylko w pamięci.
- Zasobnik systemowy i powiadomienia Windows bez nazw plików i kodów.
- Ustawienia → Bezpieczeństwo: aktywne zabezpieczenia, test kryptografii i dziennik bezpieczeństwa tylko w pamięci.
- Opcjonalna historia lokalna (nazwy plików i urządzeń, rozmiary, daty; nigdy treść plików) i diagnostyka transferu.
- Postęp przesyłania na przycisku paska zadań.
- Aktualizacje z wersji testowych podpisanych RSA (Ustawienia → Aktualizacje); nieudana albo przerwana jest cofana.

## Wysyłanie wielu plików

1. Wybierz pliki na ekranie startowym albo je tam upuść, a potem kliknij urządzenie. Pliki upuszczone na urządzenie lecą do niego od razu.
2. Z nowym urządzeniem porównaj wszystkie 16 znaków na obu ekranach i zatwierdź po obu stronach. Pliki ruszą potem same.
3. Odbiorca zatwierdza pojedyncze pliki albo całą listę. Po potwierdzonym zapisie idzie kolejny plik. Zajęta nazwa dostaje numer, np. `raport (2).pdf`, więc nic nie jest nadpisywane.
4. Odrzucenie pliku zatrzymuje kolejkę. Gdy połączenie się zerwie, wyślij ten sam plik ponownie: ruszy od miejsca przerwania.

## Budowanie i testy

Każdy push do `main`, który zmienia `windows/` albo `shared/`, uruchamia [workflow Windows](https://github.com/3mmajestic/MOST-Project/actions/workflows/windows.yml): analizę Fluttera, wszystkie testy, kompilację Windows i podpisaną paczkę publikowaną jako wersja testowa w [Releases](https://github.com/3mmajestic/MOST-Project/releases). Uruchomiony ręcznie z opcją `snapshots` robi też zrzuty ekranów.

Kompilację lokalną robi się w folderze `windows` repozytorium MOST-Project (kod wspólny z Androidem jest w `../shared`). Potrzebny jest Flutter 3.32.8 i Visual Studio z „Desktop development with C++”:

```powershell
# NASM (nasm.exe) musi być w PATH
flutter create --platforms=windows --project-name most --org pl.majestic --no-pub generated
& ./app/windows/setup.ps1
Set-Location generated
flutter pub add file_picker:8.3.7 desktop_drop:0.5.0 shared_preferences:2.5.3 cryptography:2.7.0 webcrypto:0.6.0 ffi:2.2.0 window_manager:0.5.1 qr_flutter:4.1.0
flutter analyze
dart run webcrypto:setup
flutter test
flutter run -d windows
```

Testy obejmują transfery przez TCP na 127.0.0.1 (od 0 B do kilkudziesięciu MiB, kolejki, odrzucenia, jednoczesne oferty, zgubione potwierdzenia), testy stabilności (długie, wielokrotne, anulowane i wznowione transfery) oraz testy z wrogim urządzeniem, które łamie protokół.

Zezwól Flit na dostęp w Zaporze Windows tylko w sieciach prywatnych; nie wyłączaj zapory.

## Bezpieczeństwo i ograniczenia

- Gdy wykrywanie jest włączone, sieć lokalna widzi nazwę urządzenia, tymczasowy identyfikator i lokalny adres IP. Wykryte urządzenia nie są zaufane, dopóki nie porównasz kodu.
- Pliki są zapisywane dopiero po sprawdzeniu SHA-256, prosto w wybranym folderze. Pliki, które mogą uruchamiać kod albo wpływać na pliki obok (np. `.exe`, `.dll`), dostają własny podfolder `MOST-…`. Niedokończone części leżą w ukrytym folderze i znikają po wygaśnięciu.
- Protokół jest eksperymentalny i nie przeszedł niezależnego audytu bezpieczeństwa.
