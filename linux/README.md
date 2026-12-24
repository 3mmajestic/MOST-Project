# Flit

**Different devices. One connection.** · [Polski](README.pl.md)

Flit for Linux: direct, encrypted file transfer with Windows, Android and other computers on the local network, without accounts, a cloud or ads.

> **First test version.** Flit has not had an independent security audit. Do not send confidential data or the only copy of a file.

**Version: 0.1.1-dev** · [Download](https://3mmajestic.github.io/MOST-Website/download/) · [Version history](CHANGELOG.md)

This is the app of [`windows/`](../windows/README.md) with a window and a system side of its own. The screens, encryption and protocol are the same.

## Install

64-bit computers (x86-64). Ubuntu 22.04 or newer, Linux Mint 21 or newer, Debian 12 or newer:

```bash
sudo apt install ./MOST-Linux-0.1.1-dev-b2-amd64.deb
```

The app is then in the menu as Flit, and in a terminal as `flit-transfer` (Debian already has another package called `flit`). `sudo apt remove flit-transfer` removes it.

On another system with glibc 2.35, unpack the `.tar.gz` and run `most` from the unpacked folder. It needs GTK 3, libsecret, Python 3, `xdg-open` and one of `zenity`, `kdialog` or `qarma` (the file chooser).

If your firewall is on, let Flit in from your home network. For `ufw`, with the address of your network:

```bash
sudo ufw allow from 192.168.1.0/24 to any port 45873 proto udp
sudo ufw allow from 192.168.1.0/24 to any port 45874 proto tcp
```

## Check the signature

The files are signed with the same key as the Windows version. Its public key: [`flit-public-key.pem`](flit-public-key.pem).

```bash
openssl dgst -sha256 -verify flit-public-key.pem \
  -signature MOST-Linux-0.1.1-dev-b2-amd64.deb.sig MOST-Linux-0.1.1-dev-b2-amd64.deb
```

## What differs from Windows

- The device key is encrypted, and what opens it is kept in the system keyring (GNOME Keyring or KWallet). Without a keyring, Flit says in Settings → Security that the key is not protected this way.
- Flit does not install updates by itself. It shows that there is a new version and opens the download page.
- The tray icon works where the desktop shows one (Cinnamon, KDE, Xfce, GNOME in Ubuntu). GNOME without an extension has none, and × then ends the app.
- Received files are not marked executable.
- Settings are in `~/.local/share/most`, open to your account only.

## Not checked yet

Flit has been used on Linux Mint 22.3 (Cinnamon, X11). The installation, the window and the tray are tested automatically on Ubuntu 22.04, 24.04 and 26.04 and on Debian 12 and 13, without a real desktop. Wayland, KDE, GNOME and Xfce have not been checked by hand.

## Build and test

You need Flutter 3.32.8 and `clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev`.

```bash
app/setup.sh                  # makes generated/; run it again after each change
cd generated
flutter analyze
dart run webcrypto:setup
flutter test
flutter build linux --release
../app/package.sh             # .deb and .tar.gz in dist/
dbus-run-session -- xvfb-run -a python3 ../app/test/shell_test.py build/linux/x64/release/bundle/most
```

[`linux.yml`](../.github/workflows/linux.yml) does the same after every push, installs the package on five systems and, on `main`, signs and publishes a new version.
