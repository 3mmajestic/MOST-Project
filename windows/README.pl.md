# MOST

**Różne urządzenia. Jedno połączenie.** · [English](README.md)

MOST dla Windows: bezpośrednie, szyfrowane przesyłanie plików z Androidem i innymi komputerami w sieci lokalnej, bez kont, chmury i reklam.

> **Wersja rozwojowa.** MOST jest wciąż testowany i nie przeszedł niezależnego audytu bezpieczeństwa. Każda nowa wersja zaczyna od ostrzeżenia o ryzyku. Nie przesyłaj poufnych danych ani jedynych kopii plików.

**Aktualna wersja: 0.1.29-dev** · [Pobierz](https://3mmajestic.github.io/MOST-Website/download/) · [Dziennik rozwoju](https://3mmajestic.github.io/MOST-Website/devlog/windows/) · [Plan rozwoju](https://3mmajestic.github.io/MOST-Website/roadmap/) · [Historia wersji](CHANGELOG.md)

## Co już działa

- Wykrywanie urządzeń w pobliżu (UDP 45873), kod QR dla telefonu i łączenie adresem IP (TCP 45874).
- Zaufane urządzenia: po pierwszym porównaniu kodu zapamiętane urządzenie łączy się bez kodu, potwierdzając się podpisem Ed25519 nad każdą sesją.
- Wysyłanie tekstu: linki, notatki i schowek, szyfrowane jak pliki.
- Foldery pakowane do jednego ZIP-a (Dodaj folder albo przeciągnięcie).
- Wzajemna weryfikacja: uzgadnianie kluczy X25519 (wersja 3, z zobowiązaniem klucza i podpisaną tożsamością urządzenia), HKDF-SHA256, AES-256-GCM i 16-znakowy kod porównywany na obu ekranach.
- Transfer strumieniowy w szyfrowanych blokach 64 KiB i kolejki plików; suma SHA-256 całego pliku liczy się natywnie w tle i jest sprawdzana przed zapisem.
- Wznawianie: przerwany transfer rusza od miejsca przerwania, także po awarii. Części są trzymane 1 lub 24 godziny (domyślnie) albo wcale.
- Szybki zrzut: okno nad przyciemnioną aplikacją; upuść pliki na urządzenie albo, przy połączeniu, w dowolne miejsce.
- Kontrola wolnego miejsca przed odbiorem, jasne komunikaty i powiadomienia w stylu MOST.
- Typ pliku pokazany ikoną, rodzajem i rozszerzeniem w kolejce, prośbach, sesji i historii.
- Zasobnik systemowy, powiadomienia Windows bez nazw plików i kodów, skróty klawiszowe.
- Ustawienia → Bezpieczeństwo: aktywne zabezpieczenia, test kryptografii i dziennik bezpieczeństwa tylko w pamięci.
- Opcjonalna historia lokalna (nazwy, rozmiary, daty; nigdy treść plików) i diagnostyka transferu.
- Aktualizacje z wersji testowych podpisanych RSA (Ustawienia → Aktualizacje).

## Wysyłanie wielu plików

1. Dodaj pliki na ekranie Wyślij, przeciągnij je do okna albo użyj Szybkiego zrzutu.
2. Porównaj wszystkie 16 znaków na obu urządzeniach, zatwierdź po obu stronach i wyślij kolejkę.
3. Odbiorca zatwierdza pojedyncze pliki albo całą listę. Po potwierdzonym zapisie idzie kolejny plik. Pliki o tych samych nazwach trafiają do osobnych podfolderów.
4. Odrzucenie pliku zatrzymuje kolejkę. Gdy połączenie się zerwie, wyślij ten sam plik ponownie: ruszy od miejsca przerwania.

## Skróty

| Skrót | Działanie |
| --- | --- |
| Ctrl + 1 / 2 / 3 | Wyślij / Odbierz / Historia |
| Ctrl + , | Ustawienia |
| Ctrl + O | Dodaj pliki |
| Ctrl + F | Szukaj w historii |
| Ctrl + Shift + D | Szybki zrzut |

## Budowanie i testy

Każdy push do `main`, który zmienia `windows/` albo `shared/`, uruchamia [workflow Windows](https://github.com/3mmajestic/MOST-Project/actions/workflows/windows.yml): analizę Fluttera, wszystkie testy, kompilację Windows i podpisaną paczkę publikowaną jako wersja testowa w [MOST-Website](https://github.com/3mmajestic/MOST-Website/releases). Uruchomiony ręcznie z opcją `snapshots` robi też zrzuty ekranów.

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

Testy obejmują transfery przez TCP na 127.0.0.1 (od 0 B do kilkudziesięciu MiB, kolejki, odrzucenia, jednoczesne oferty, zgubione potwierdzenia), testy stabilności (długie, wielokrotne, anulowane i wznowione transfery) oraz sprawdzenie, że pliki protokołu wspólne z Androidem są identyczne co do bajtu.

Zezwól MOST na dostęp w Zaporze Windows tylko w sieciach prywatnych; nie wyłączaj zapory.

## Bezpieczeństwo i ograniczenia

- Gdy wykrywanie jest włączone, sieć lokalna widzi nazwę urządzenia, tymczasowy identyfikator i lokalny adres IP. Wykryte urządzenia nie są zaufane, dopóki nie porównasz kodu.
- Pliki są zapisywane dopiero po sprawdzeniu SHA-256, w nowym podfolderze `MOST-…` wybranego folderu. Niedokończone części leżą w ukrytym folderze i znikają po wygaśnięciu.
- Protokół jest eksperymentalny i nie przeszedł niezależnego audytu bezpieczeństwa.
- Repozytorium aplikacji jest na razie prywatne; publiczny kod i ostateczna licencja są w planach.
