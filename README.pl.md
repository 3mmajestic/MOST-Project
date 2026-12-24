# Flit

**Różne urządzenia. Jedno połączenie.**

Flit przesyła pliki i tekst bezpośrednio między Windows, Androidem i Linuksem w sieci lokalnej: szyfrowane od końca do końca, bez kont, chmury i telemetrii.

Do wersji 0.1.28 (Windows) i 0.3.30 (Android) włącznie Flit nazywał się MOST. To ta sama aplikacja; identyfikatory pakietów, teksty protokołu i nazwy pobieranych plików zachowują starą nazwę, żeby działały aktualizacje i starsze wersje.

> **Wersja rozwojowa.** Flit jest wciąż testowany i nie przeszedł niezależnego audytu bezpieczeństwa. Nie wysyłaj poufnych danych ani jedynej kopii pliku.

[Strona](https://3mmajestic.github.io/MOST-Website/) · [Pobierz](https://3mmajestic.github.io/MOST-Website/download/) · [Bezpieczeństwo](https://3mmajestic.github.io/MOST-Website/security/) · [English](README.md)

## Układ repozytorium

| Folder | Co zawiera |
| --- | --- |
| [`windows/`](windows/README.pl.md) | Aplikacja Windows (Flutter): okno i jego ustawienia, upuszczanie plików, integracja z powłoką Windows, DPAPI i aktualizator. |
| [`android/`](android/README.pl.md) | Aplikacja Android (Flutter + Kotlin): ustawienia, skaner QR, usługa pierwszoplanowa, Android Keystore i aktualizator. |
| [`linux/`](linux/README.pl.md) | Aplikacja na Linuksa (pierwsza wersja testowa): aplikacja z `windows/` z własnym oknem GTK, zasobnikiem, pękiem kluczy i paczkami. |
| [`ios/`](ios/README.md) | Aplikacja na iPhone'a (prototyp): aplikacja mobilna z `android/` z własną częścią natywną w Swifcie. |
| `shared/` | Kod używany przez wszystkie aplikacje, w jednej kopii: protokół i szyfrowanie sesji, zaufane urządzenia, parowanie QR, wznawianie, ekrany (`look.dart`, `tiles.dart`, `screens.dart`), komunikaty, centrum bezpieczeństwa, czcionki i testy. |
| `.github/workflows/` | `windows.yml` i `android.yml` budują aplikację, gdy zmieni się ona albo `shared/` na `main`; `check.yml` analizuje i testuje obie na innych gałęziach; `linux.yml` buduje, instaluje i testuje aplikację na Linuksa na każdej gałęzi, a publikuje ją z `main`; `ios.yml` rusza ręcznie. |

Pliki z `shared/` są `part of 'main.dart'` we wszystkich aplikacjach. Workflowy kopiują je obok plików danej aplikacji przed analizą, testami i kompilacją, więc zmiana w `shared/` jest sprawdzana na każdej platformie.

## Kompilacja i wydania

Push do `main` uruchamia analizę Fluttera i wszystkie testy, a potem buduje aplikację. Podpisana wersja testowa trafia jako pre-release do [Releases](https://github.com/3mmajestic/MOST-Project/releases), skąd aplikacje Windows i Android same się aktualizują; wersja na Linuksa tylko informuje o nowej. Publikacja wymaga sekretów repozytorium:

- Windows i Linux: `UPDATE_KEYSTORE_BASE64`, `UPDATE_KEYSTORE_PASSWORD`
- Android: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`

Bez nich aplikacje są analizowane, testowane i budowane, ale nie publikowane.

Flit jest udostępniony na [licencji MIT](LICENSE). Czcionki w `shared/fonts`, Bricolage Grotesque i DM Sans, są na licencji SIL Open Font License 1.1; jej tekst leży obok nich i jest w aplikacjach.
