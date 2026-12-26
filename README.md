# Flit

**Different devices. One connection.**

Flit sends files and text straight between your computers and phones over the local network. Everything is encrypted end to end, and there are no accounts, cloud, ads or telemetry.

[**Download**](https://3mmajestic.github.io/MOST-Website/download/) · [Website](https://3mmajestic.github.io/MOST-Website/) · [Demo in the browser](https://3mmajestic.github.io/MOST-Website/demo/) · [Security](https://3mmajestic.github.io/MOST-Website/security/) · [Polski](README.pl.md)

![The Flit window on a computer with three files and two chosen devices, and a phone sending a file at 64%](docs/images/en/hero.png)

> **Beta version.** Flit is still being tested and has not had an independent security audit. Do not send confidential data or the only copy of a file.

## Where it runs

| System | Status | Get it |
| --- | --- | --- |
| Windows 10 and 11 | Beta, updates itself | [ZIP](https://3mmajestic.github.io/MOST-Website/download/#windows) |
| Android | Beta, updates itself | [APK](https://3mmajestic.github.io/MOST-Website/download/#android) |
| Linux (x86-64) | Beta, tells you about new versions | [DEB or TAR.GZ](https://3mmajestic.github.io/MOST-Website/download/#linux) |
| iPhone | Test version. It works on a real iPhone, with a few known bugs. You sign and install it yourself, outside the App Store | [IPA](https://3mmajestic.github.io/MOST-Website/download/#ios) |

## How it works

1. **Choose** files, a folder, a photo or a text.
2. **Tap a device.** The ones on the same network appear by themselves. A QR code or an IP address works too.
3. **Compare the code.** The first time, check that all 16 characters are the same on both screens, and disconnect if even one differs. Scanning the QR code from the other device replaces this check. You can remember the device and skip it later.
4. **Done.** The other person accepts, and the files go straight to their device.

<p align="center">
  <img src="docs/images/en/phone-start.png" width="31%" alt="Phone: three files to send and tiles with nearby devices">
  <img src="docs/images/en/phone-code.png" width="31%" alt="Phone: the 16-character code to compare with the other device">
  <img src="docs/images/en/phone-offer.png" width="31%" alt="Phone: a request to receive four files, with their names and sizes">
</p>

## What it can do

- **Files, folders and text.** Whole queues of files, folders as one ZIP, links, notes and the clipboard. You can add more while others are on their way.
- **Several devices in one go.** Flit sends the same files to each of them, one after another.
- **Resuming.** Send the same file again after an interruption and it continues where it stopped, as long as the other device still keeps the received part.
- **Untouched files.** Photos are not converted or compressed, and SHA-256 of the whole file is checked before it is saved.
- **Trusted devices.** They connect without the code, unless several devices share the same name. You can let a chosen one send files without asking; Flit still asks about programs and scripts.
- **Your system's shortcuts.** Drag and drop and Ctrl+V on a computer, Share and a quick settings tile on Android.
- **Polish and English, dark and light.**

![Sending to three devices from a computer: one has the files, the second is at 81%, the third is waiting](docs/images/en/desktop-several.png)

<sub>The pictures come from the real screens of the apps, filled with example devices, files and speeds.</sub>

## Security in short

- Each connection has its own keys: X25519, HKDF-SHA256 and AES-256-GCM.
- Nobody can stand between the two devices unnoticed, as long as you compare all 16 characters or scan the QR code from the other device.
- A remembered device proves itself with an Ed25519 signature. The keys are protected by the system: DPAPI, Android Keystore, the iPhone Keychain or the Linux keyring when there is one.
- The history is off by default and never keeps copies of files.

The details and the limits are on the [Security](https://3mmajestic.github.io/MOST-Website/security/) page. The cryptography has not had an independent audit.

## Why MOST?

Flit was called MOST up to and including versions 0.1.28 (Windows) and 0.3.30 (Android). It is the same app; package ids, protocol texts and download file names keep the old name so that updates and older versions keep working.

## Repository layout

| Folder | What it holds |
| --- | --- |
| [`windows/`](windows/README.md) | The Windows app (Flutter): the window and its settings, dropping files, the Windows shell integration, DPAPI and the updater. |
| [`android/`](android/README.md) | The Android app (Flutter + Kotlin): its settings, the QR scanner, the foreground service, Android Keystore and the updater. |
| [`linux/`](linux/README.md) | The Linux app (beta): the app of `windows/` with its own GTK window, tray icon, keyring and packages. |
| [`ios/`](ios/README.md) | The iPhone app (test version): the mobile app of `android/` with its own native side in Swift. |
| `shared/` | Code all apps use, one copy: the protocol and session encryption, trusted devices, QR pairing, resuming, the screens (`look.dart`, `tiles.dart`, `screens.dart`), messages, the security centre, the fonts and the tests. |
| `.github/workflows/` | `windows.yml` and `android.yml` build an app when it or `shared/` changes on `main`; `check.yml` analyses and tests both on other branches; `linux.yml` builds, installs and tests the Linux app on every branch and publishes it from `main`; `ios.yml` builds and tests the iPhone app, started by hand. |

The files in `shared/` are `part of 'main.dart'` in all apps. The workflows copy them next to each app's own files before analysis, tests and the build, so a change in `shared/` is checked on each platform.

## Build and releases

A push to `main` runs Flutter analysis and all tests, then builds the app. A signed beta version is published as a pre-release in [Releases](https://github.com/3mmajestic/MOST-Project/releases), from where the Windows and Android apps update themselves; the Linux app only tells that there is a new version. Publishing needs these repository secrets:

- Windows and Linux: `UPDATE_KEYSTORE_BASE64`, `UPDATE_KEYSTORE_PASSWORD`
- Android: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`

Without them the apps are still analysed, tested and built, but not published.

Flit is released under the [MIT licence](LICENSE). The fonts in `shared/fonts`, Bricolage Grotesque and DM Sans, are under the SIL Open Font License 1.1; its text is next to them and inside the apps.
