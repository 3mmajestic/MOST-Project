# Flit Android

**Różne urządzenia. Jedno połączenie.**

Flit Android to wersja Flit na Androida: bezpośrednie, szyfrowane przesyłanie plików z Windows w sieci lokalnej, bez kont i chmury.

> **Wersja rozwojowa.** Flit jest wciąż testowany i nie przeszedł niezależnego audytu bezpieczeństwa. Każda nowa wersja zaczyna od ostrzeżenia o ryzyku. Nie przesyłaj poufnych danych ani jedynych kopii plików.

**Aktualna wersja: 0.3.40-dev** · [Pobierz](https://3mmajestic.github.io/MOST-Website/download/) · [Dziennik rozwoju](https://3mmajestic.github.io/MOST-Website/devlog/android/) · [Historia wersji przed 0.3.19](CHANGELOG.md) · [English](README.md)

## Co już działa

- GUI 3.0: kafle zamiast menu, te same ekrany co na Windows. Wybierz pliki, folder albo tekst, a potem urządzenie; każde ma swój kolor i swój ekran. „Dorzuć” dodaje pliki, gdy inne są w drodze.
- Parowanie przez QR: kod niesie klucz urządzenia i jednorazowy token, więc zeskanowanie zastępuje porównanie kodu; inny klucz przerywa połączenie.
- Klucz tożsamości zapieczętowany przez Android Keystore; lista zaufanych urządzeń chroniona HMAC-SHA256.
- Wykrywanie urządzeń w pobliżu (UDP 45873) oraz łączenie kodem QR lub adresem IP. Działa też bez routera i samo wraca po chwilowym zaniku sieci.
- Zaufane urządzenia: po pierwszym porównaniu kodu zapamiętane urządzenie łączy się bez kodu, potwierdzając się podpisem Ed25519 nad każdą sesją. Gdy wybierzesz z listy urządzenie, a inne ma tę samą nazwę, Flit i tak prosi o kod. Po zmianie nazwy zaufanego urządzenia prosi raz i zapamiętuje nową, jeśli zostawisz zaznaczone „Zapamiętaj to urządzenie”.
- Odbiór bez pytania od zaufanych urządzeń: domyślnie wyłączony, włączany osobno przy każdym (Ustawienia → Bezpieczeństwo). O programy, skrypty i inne pliki, które mogą coś uruchomić, Flit pyta zawsze. Rozpoznaje je po nazwie.
- Wysyłanie tych samych plików i tekstu do kilku urządzeń, po kolei. Każde ma własne połączenie, sprawdzenie klucza albo kodu i zgodę, a odbiorcy nie potrzebują najnowszej wersji.
- Wysyłanie tekstu: linki, notatki i schowek, szyfrowane jak pliki. Pliki, linki i tekst przyjmuje też z „Udostępnij” w innych aplikacjach.
- Wzajemna weryfikacja: uzgadnianie kluczy X25519 (wersja 3, z zobowiązaniem klucza i podpisaną tożsamością urządzenia), HKDF-SHA256, AES-256-GCM i 16-znakowy kod porównywany na obu ekranach.
- Transfer strumieniowy w szyfrowanych blokach 64 KiB, kolejki plików i foldery jako ZIP; przed zapisem sprawdzana jest suma SHA-256 całego pliku.
- Wznawianie: przerwany transfer rusza od miejsca przerwania, także po zamknięciu lub awarii aplikacji. Części są trzymane 1 lub 24 godziny (domyślnie) albo wcale.
- Kontrola wolnego miejsca przed odbiorem, jasne komunikaty i powiadomienia.
- Typ pliku pokazany ikoną, rodzajem i rozszerzeniem na liście i w prośbach; osobne ostrzeżenie przy plikach, które mogą uruchomić kod.
- Miniatury zdjęć na liście do wysłania i po odebraniu, tworzone tylko w pamięci.
- Kafelek „Flit” w szybkich ustawieniach telefonu od razu otwiera listę plików do wysłania. Dodasz go tam, gdzie edytuje się przyciski górnego panelu (Android 7 lub nowszy).
- Połączenie w tle (usługa pierwszoplanowa) i ogólne powiadomienia na ekranie blokady.
- Ustawienia → Bezpieczeństwo: aktywne zabezpieczenia, test kryptografii i dziennik bezpieczeństwa tylko w pamięci.
- Opcjonalna historia lokalna (nazwy plików i urządzeń, rozmiary, daty; nigdy treść plików) i diagnostyka transferu.
- Aktualizacje z podpisanych wersji testowych (Ustawienia → Aktualizacje).

Historia zmian każdej wersji jest w aplikacji: **Ustawienia → O aplikacji → Dziennik zmian**.

## Budowanie i testowanie

GitHub Actions uruchamia analizę i testy Flutter, buduje APK w trybie release podpisany stałym kluczem Flit z sekretów repozytorium i publikuje go jako wersję testową w [Releases](https://github.com/3mmajestic/MOST-Project/releases). Bez tych sekretów APK jest podpisany kluczem debug i służy tylko do testów lokalnych.

Uruchom workflow w **Actions → Flit Android · CI and release build → Run workflow** i pobierz artefakt `MOST-Android-build`.

Pracuj w folderze `android` repozytorium MOST-Project (kod wspólny z Windows jest w `../shared`). Lokalnie potrzebujesz Flutter 3.32.8, Android SDK i Java 17.

```bash
flutter create --platforms=android --project-name most --org pl.majestic --no-pub generated
cp app/pubspec.yaml generated/pubspec.yaml
cat ../shared/fonts/fonts.yaml >> generated/pubspec.yaml
mkdir -p generated/fonts && cp ../shared/fonts/*.ttf ../shared/fonts/*.txt generated/fonts/
cp app/analysis_options.yaml generated/analysis_options.yaml
cp app/lib/*.dart ../shared/lib/*.dart generated/lib/
cp app/test/*.dart ../shared/test/*.dart generated/test/
mkdir -p generated/android/app/src/main/kotlin/pl/majestic/most
cp app/android/*.kt generated/android/app/src/main/kotlin/pl/majestic/most/
cp -R app/android/res/. generated/android/app/src/main/res/
# Zastosuj także blok Pythona konfigurujący manifest i Gradle z .github/workflows/android.yml
cd generated
flutter pub get
flutter analyze
dart run webcrypto:setup
flutter test
flutter build apk --release
```

Workflow automatycznie ustawia też nazwę aplikacji, ikonę i wymagane uprawnienia sieciowe.

## Podpisywanie produkcyjne i Google Play

Wydanie w Google Play musi być podpisane prywatnym kluczem upload. Utwórz keystore i dodaj do sekretów repozytorium GitHub Actions:

- `ANDROID_KEYSTORE_BASE64` — plik keystore zakodowany Base64.
- `ANDROID_KEYSTORE_PASSWORD` — hasło keystore.
- `ANDROID_KEY_ALIAS` — alias klucza.
- `ANDROID_KEY_PASSWORD` — hasło klucza.

Nigdy nie commituj keystore, haseł ani plików z danymi podpisywania do repozytorium. Po skonfigurowaniu wszystkich czterech sekretów workflow podpisze APK i utworzy podpisany pakiet Android App Bundle (`.aab`). Bez nich powstanie wyłącznie testowy APK.

Przed publikacją należy potwierdzić docelowy identyfikator aplikacji (`pl.majestic.most`), założyć konto deweloperskie Play Console, skonfigurować Play App Signing, wypełnić formularze Data safety i klasyfikacji treści, przygotować politykę prywatności i stronę aplikacji oraz przetestować podpisany App Bundle w kanale testów wewnętrznych. Identyfikator aplikacji należy traktować jako stały po pierwszej publikacji.

## Sieć, prywatność i ograniczenia

- Urządzenia muszą być w tej samej sieci lokalnej.
- Wykrywanie rozgłasza nazwę urządzenia (i model telefonu, jeśli go nie wyłączysz) w sieci lokalnej.
- Android trzyma blokadę multicast Wi-Fi podczas wykrywania, a blokady CPU i Wi-Fi tylko podczas przesyłu.
- Odebrane pliki są zapisywane dopiero po sprawdzeniu SHA-256 i tylko w miejscu wybranym przez użytkownika.
- Niedokończone części leżą w prywatnej pamięci aplikacji; nie są widoczne jako pliki i znikają po wygaśnięciu.
- Historia jest domyślnie wyłączona i nigdy nie zapisuje treści plików ani kopii.
- Protokół kryptograficzny nie przeszedł niezależnego audytu bezpieczeństwa.

## Ręczna lista testów

1. Sprawdź, czy analiza i testy w GitHub Actions przechodzą.
2. Zainstaluj APK na fizycznym urządzeniu i zaakceptuj ostrzeżenie o wersji rozwojowej.
3. Sprawdź wykrywanie Android ↔ Windows w obu kierunkach.
4. Prześlij pliki w obie strony i porównaj sumy SHA-256.
5. Sprawdź anulowanie, odrzucenie, rozłączenie, wznawianie, przejścia tło/pierwszy plan i różne routery Wi-Fi.
