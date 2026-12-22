# Flit

**Różne urządzenia. Jedno połączenie.**

Flit przesyła pliki i tekst bezpośrednio między Windows a Androidem w sieci lokalnej: szyfrowane od końca do końca, bez kont, chmury i telemetrii.

Do wersji 0.1.28 (Windows) i 0.3.30 (Android), czyli ostatnich opublikowanych, Flit nazywał się MOST. To ta sama aplikacja; identyfikatory pakietów, teksty protokołu i nazwy pobieranych plików zachowują starą nazwę, żeby działały aktualizacje i starsze wersje.

> **Wersja rozwojowa.** Flit jest wciąż testowany i nie przeszedł niezależnego audytu bezpieczeństwa. Nie wysyłaj poufnych danych ani jedynej kopii pliku.

[Strona](https://3mmajestic.github.io/MOST-Website/) · [Pobierz](https://3mmajestic.github.io/MOST-Website/download/) · [Bezpieczeństwo](https://3mmajestic.github.io/MOST-Website/security/) · [English](README.md)

## Układ repozytorium

| Folder | Co zawiera |
| --- | --- |
| [`windows/`](windows/README.pl.md) | Aplikacja Windows (Flutter): własne ekrany, integracja z powłoką Windows, DPAPI i aktualizator. |
| [`android/`](android/README.pl.md) | Aplikacja Android (Flutter + Kotlin): własne ekrany, usługa pierwszoplanowa, Android Keystore i aktualizator. |
| [`ios/`](ios/README.md) | Aplikacja na iPhone'a (prototyp): aplikacja mobilna z `android/` z własną częścią natywną w Swifcie. |
| `shared/` | Kod używany przez obie aplikacje, w jednej kopii: protokół i szyfrowanie sesji, zaufane urządzenia, parowanie QR, wznawianie, komunikaty, centrum bezpieczeństwa i ich testy. |
| `.github/workflows/` | `windows.yml`, `android.yml` i `ios.yml`. Każdy rusza, gdy zmieni się jego aplikacja albo `shared/`. |

Pliki z `shared/` są `part of 'main.dart'` w obu aplikacjach. Workflowy kopiują je obok plików danej aplikacji przed analizą, testami i kompilacją, więc zmiana w `shared/` jest sprawdzana na obu platformach.

## Kompilacja i wydania

Push do `main` uruchamia analizę Fluttera i wszystkie testy, a potem buduje aplikację. Podpisana wersja testowa trafia jako pre-release do [MOST-Website](https://github.com/3mmajestic/MOST-Website/releases), skąd aplikacje same się aktualizują. Publikacja wymaga sekretów repozytorium:

- Windows: `UPDATE_KEYSTORE_BASE64`, `UPDATE_KEYSTORE_PASSWORD`, `MOST_RELEASES_TOKEN`
- Android: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`, `MOST_RELEASES_TOKEN`

Bez nich aplikacje są analizowane, testowane i budowane, ale nie publikowane.

Flit jest udostępniony na [licencji MIT](LICENSE).
