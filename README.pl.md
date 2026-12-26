# Flit

**Różne urządzenia. Jedno połączenie.**

Flit przesyła pliki i tekst prosto między Twoimi komputerami i telefonami w sieci lokalnej. Wszystko jest szyfrowane od końca do końca, bez kont, chmury, reklam i telemetrii.

[**Pobierz**](https://3mmajestic.github.io/MOST-Website/download/) · [Strona](https://3mmajestic.github.io/MOST-Website/) · [Demo w przeglądarce](https://3mmajestic.github.io/MOST-Website/demo/) · [Bezpieczeństwo](https://3mmajestic.github.io/MOST-Website/security/) · [English](README.md)

![Okno Flit na komputerze z trzema plikami i dwoma wybranymi urządzeniami, a obok telefon wysyłający plik, 64%](docs/images/pl/hero.png)

> **Wersja beta.** Flit jest wciąż testowany i nie przeszedł niezależnego audytu bezpieczeństwa. Nie wysyłaj poufnych danych ani jedynej kopii pliku.

## Gdzie działa

| System | Stan | Pobieranie |
| --- | --- | --- |
| Windows 10 i 11 | Beta, aktualizuje się sama | [ZIP](https://3mmajestic.github.io/MOST-Website/download/#windows) |
| Android | Beta, aktualizuje się sama | [APK](https://3mmajestic.github.io/MOST-Website/download/#android) |
| Linux (x86-64) | Beta, informuje o nowych wersjach | [DEB albo TAR.GZ](https://3mmajestic.github.io/MOST-Website/download/#linux) |
| iPhone | Wersja testowa. Działa na prawdziwym iPhonie, ma kilka znanych błędów. Podpisujesz ją i instalujesz samodzielnie, poza App Store | [IPA](https://3mmajestic.github.io/MOST-Website/download/#ios) |

## Jak to działa

1. **Wybierz** pliki, folder, zdjęcie albo tekst.
2. **Dotknij urządzenia.** Te z tej samej sieci pojawiają się same. Działa też kod QR i adres IP.
3. **Porównaj kod.** Za pierwszym razem sprawdź, czy wszystkie 16 znaków jest takich samych na obu ekranach, i rozłącz się, jeśli choć jeden się różni. Zeskanowanie kodu QR z drugiego urządzenia zastępuje to porównanie. Możesz zapamiętać urządzenie i później to pominąć.
4. **Gotowe.** Druga osoba się zgadza, a pliki lecą prosto na jej urządzenie.

<p align="center">
  <img src="docs/images/pl/phone-start.png" width="31%" alt="Telefon: trzy pliki do wysłania i kafle z urządzeniami w pobliżu">
  <img src="docs/images/pl/phone-code.png" width="31%" alt="Telefon: 16-znakowy kod do porównania z drugim urządzeniem">
  <img src="docs/images/pl/phone-offer.png" width="31%" alt="Telefon: prośba o odebranie czterech plików z nazwami i rozmiarami">
</p>

## Co potrafi

- **Pliki, foldery i tekst.** Całe kolejki plików, folder jako jeden ZIP, linki, notatki i schowek. Kolejne pliki dorzucisz w trakcie wysyłania.
- **Kilka urządzeń za jednym razem.** Flit wyśle te same pliki do każdego z nich, po kolei.
- **Wznawianie.** Po przerwaniu wyślij ten sam plik jeszcze raz, a ruszy od miejsca, w którym stanął, o ile drugie urządzenie nadal ma odebraną część.
- **Nietknięte pliki.** Zdjęcia nie są konwertowane ani kompresowane, a przed zapisem Flit sprawdza SHA-256 całego pliku.
- **Zaufane urządzenia.** Łączą się bez kodu, chyba że kilka urządzeń ma tę samą nazwę. Wybranemu możesz pozwolić wysyłać bez pytania, ale o programy i skrypty Flit zapyta zawsze.
- **Skróty Twojego systemu.** Przeciąganie i Ctrl+V na komputerze, Udostępnij i kafelek w szybkich ustawieniach na Androidzie.
- **Po polsku i angielsku, ciemny i jasny.**

![Wysyłanie do trzech urządzeń z komputera: pierwsze ma już pliki, drugie jest na 81%, trzecie czeka](docs/images/pl/desktop-several.png)

<sub>Obrazki to prawdziwe ekrany aplikacji z przykładowymi urządzeniami, plikami i prędkościami.</sub>

## Bezpieczeństwo w skrócie

- Każde połączenie ma własne klucze: X25519, HKDF-SHA256 i AES-256-GCM.
- Nikt nie wejdzie niezauważony między urządzenia, jeśli porównasz wszystkie 16 znaków albo zeskanujesz kod QR z drugiego urządzenia.
- Zapamiętane urządzenie potwierdza się podpisem Ed25519. Kluczy pilnuje system: DPAPI, Android Keystore, pęk kluczy iPhone'a albo Linuksa, jeśli jest dostępny.
- Historia jest domyślnie wyłączona i nigdy nie przechowuje kopii plików.

Szczegóły i ograniczenia są na stronie [Bezpieczeństwo](https://3mmajestic.github.io/MOST-Website/security/). Szyfrowanie nie przeszło niezależnego audytu.

## Skąd nazwa MOST?

Do wersji 0.1.28 (Windows) i 0.3.30 (Android) włącznie Flit nazywał się MOST. To ta sama aplikacja; identyfikatory pakietów, teksty protokołu i nazwy pobieranych plików zachowują starą nazwę, żeby działały aktualizacje i starsze wersje.

## Układ repozytorium

| Folder | Co zawiera |
| --- | --- |
| [`windows/`](windows/README.pl.md) | Aplikacja Windows (Flutter): okno i jego ustawienia, upuszczanie plików, integracja z powłoką Windows, DPAPI i aktualizator. |
| [`android/`](android/README.pl.md) | Aplikacja Android (Flutter + Kotlin): ustawienia, skaner QR, usługa pierwszoplanowa, Android Keystore i aktualizator. |
| [`linux/`](linux/README.pl.md) | Aplikacja na Linuksa (beta): aplikacja z `windows/` z własnym oknem GTK, zasobnikiem, pękiem kluczy i paczkami. |
| [`ios/`](ios/README.md) | Aplikacja na iPhone'a (wersja testowa): aplikacja mobilna z `android/` z własną częścią natywną w Swifcie. |
| `shared/` | Kod używany przez wszystkie aplikacje, w jednej kopii: protokół i szyfrowanie sesji, zaufane urządzenia, parowanie QR, wznawianie, ekrany (`look.dart`, `tiles.dart`, `screens.dart`), komunikaty, centrum bezpieczeństwa, czcionki i testy. |
| `.github/workflows/` | `windows.yml` i `android.yml` budują aplikację, gdy zmieni się ona albo `shared/` na `main`; `check.yml` analizuje i testuje obie na innych gałęziach; `linux.yml` buduje, instaluje i testuje aplikację na Linuksa na każdej gałęzi, a publikuje ją z `main`; `ios.yml` buduje i testuje aplikację na iPhone'a, uruchamiany ręcznie. |

Pliki z `shared/` są `part of 'main.dart'` we wszystkich aplikacjach. Workflowy kopiują je obok plików danej aplikacji przed analizą, testami i kompilacją, więc zmiana w `shared/` jest sprawdzana na każdej platformie.

## Kompilacja i wydania

Push do `main` uruchamia analizę Fluttera i wszystkie testy, a potem buduje aplikację. Podpisana wersja beta trafia jako pre-release do [Releases](https://github.com/3mmajestic/MOST-Project/releases), skąd aplikacje Windows i Android same się aktualizują; wersja na Linuksa tylko informuje o nowej. Publikacja wymaga sekretów repozytorium:

- Windows i Linux: `UPDATE_KEYSTORE_BASE64`, `UPDATE_KEYSTORE_PASSWORD`
- Android: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`

Bez nich aplikacje są analizowane, testowane i budowane, ale nie publikowane.

Flit jest udostępniony na [licencji MIT](LICENSE). Czcionki w `shared/fonts`, Bricolage Grotesque i DM Sans, są na licencji SIL Open Font License 1.1; jej tekst leży obok nich i jest w aplikacjach.
