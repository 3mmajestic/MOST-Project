# Flit

**Różne urządzenia. Jedno połączenie.** · [English](README.md)

Flit dla Linuksa: bezpośrednie, szyfrowane przesyłanie plików z Windows, Androidem i innymi komputerami w sieci lokalnej, bez kont, chmury i reklam.

> **Pierwsza wersja testowa.** Flit nie przeszedł niezależnego audytu bezpieczeństwa. Nie przesyłaj poufnych danych ani jedynych kopii plików.

**Wersja: 0.1.0-dev** · [Pobierz](https://3mmajestic.github.io/MOST-Website/download/) · [Historia wersji](CHANGELOG.md)

To aplikacja z [`windows/`](../windows/README.pl.md) z własnym oknem i częścią systemową. Ma te same ekrany, szyfrowanie i protokół.

## Instalacja

Komputery 64-bitowe (x86-64). Ubuntu 22.04 lub nowsze, Linux Mint 21 lub nowszy, Debian 12 lub nowszy:

```bash
sudo apt install ./MOST-Linux-0.1.0-dev-b1-amd64.deb
```

Program jest potem w menu jako Flit, a w terminalu jako `flit-transfer` (Debian ma już inny pakiet `flit`). Usuwa go `sudo apt remove flit-transfer`.

Na innym systemie z glibc 2.35 rozpakuj `.tar.gz` i uruchom `most` z rozpakowanego folderu. Potrzebne są GTK 3, libsecret, Python 3, `xdg-open` i jeden z programów `zenity`, `kdialog` albo `qarma` (okno wyboru plików).

Jeżeli masz włączoną zaporę, wpuść Flit z sieci domowej. Dla `ufw`, ze swoim adresem sieci:

```bash
sudo ufw allow from 192.168.1.0/24 to any port 45873 proto udp
sudo ufw allow from 192.168.1.0/24 to any port 45874 proto tcp
```

## Sprawdzenie podpisu

Pliki są podpisane tym samym kluczem co wersja Windows. Klucz publiczny: [`flit-public-key.pem`](flit-public-key.pem).

```bash
openssl dgst -sha256 -verify flit-public-key.pem \
  -signature MOST-Linux-0.1.0-dev-b1-amd64.deb.sig MOST-Linux-0.1.0-dev-b1-amd64.deb
```

## Co jest inne niż w Windows

- Klucz urządzenia jest zaszyfrowany, a hasło do niego leży w pęku kluczy systemu (GNOME Keyring albo KWallet). Bez pęku kluczy Flit pokazuje w Ustawieniach → Bezpieczeństwo, że klucz nie jest tak chroniony.
- Flit nie instaluje aktualizacji sam. Pokazuje, że jest nowa wersja, i otwiera stronę pobierania.
- Ikona w zasobniku działa tam, gdzie pulpit ją pokazuje (Cinnamon, KDE, Xfce, GNOME w Ubuntu). GNOME bez rozszerzenia jej nie ma i wtedy × kończy program.
- Odebrane pliki nie dostają prawa uruchamiania.
- Ustawienia są w `~/.local/share/most`, dostępne tylko dla Twojego konta.

## Czego jeszcze nie sprawdzono

Flit był używany na Linux Mint 22.3 (Cinnamon, X11). Instalacja, okno i zasobnik są testowane automatycznie na Ubuntu 22.04, 24.04 i 26.04 oraz Debianie 12 i 13, bez prawdziwego pulpitu. Wayland, KDE, GNOME i Xfce nie były sprawdzane ręcznie.

## Budowanie i testy

Potrzebny jest Flutter 3.32.8 oraz `clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev`.

```bash
app/setup.sh                  # tworzy generated/, uruchom też po każdej zmianie
cd generated
flutter analyze
dart run webcrypto:setup
flutter test
flutter build linux --release
../app/package.sh             # .deb i .tar.gz w dist/
dbus-run-session -- xvfb-run -a python3 ../app/test/shell_test.py build/linux/x64/release/bundle/most
```

[`linux.yml`](../.github/workflows/linux.yml) robi to samo po każdym pushu, instaluje paczkę na pięciu systemach, a na `main` podpisuje i publikuje nową wersję.
