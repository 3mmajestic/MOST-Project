# Flit

**Different devices. One connection.**

Flit shares files and text directly between Windows, Android and Linux over the local network: encrypted end to end, without accounts, cloud storage or telemetry.

Flit was called MOST up to and including versions 0.1.28 (Windows) and 0.3.30 (Android). It is the same app; package ids, protocol texts and download file names keep the old name so that updates and older versions keep working.

> **Development build.** Flit is still being tested and has not had an independent security audit. Do not send confidential data or the only copy of a file.

[Website](https://3mmajestic.github.io/MOST-Website/) · [Download](https://3mmajestic.github.io/MOST-Website/download/) · [Security](https://3mmajestic.github.io/MOST-Website/security/) · [Polski](README.pl.md)

## Repository layout

| Folder | What it holds |
| --- | --- |
| [`windows/`](windows/README.md) | The Windows app (Flutter): the window and its settings, dropping files, the Windows shell integration, DPAPI and the updater. |
| [`android/`](android/README.md) | The Android app (Flutter + Kotlin): its settings, the QR scanner, the foreground service, Android Keystore and the updater. |
| [`linux/`](linux/README.md) | The Linux app (first test version): the app of `windows/` with its own GTK window, tray icon, keyring and packages. |
| [`ios/`](ios/README.md) | The iPhone app (prototype): the mobile app of `android/` with its own native side in Swift. |
| `shared/` | Code all apps use, one copy: the protocol and session encryption, trusted devices, QR pairing, resuming, the screens (`look.dart`, `tiles.dart`, `screens.dart`), messages, the security centre, the fonts and the tests. |
| `.github/workflows/` | `windows.yml` and `android.yml` build an app when it or `shared/` changes on `main`; `check.yml` analyses and tests both on other branches; `linux.yml` builds, installs and tests the Linux app on every branch and publishes it from `main`; `ios.yml` starts by hand. |

The files in `shared/` are `part of 'main.dart'` in all apps. The workflows copy them next to each app's own files before analysis, tests and the build, so a change in `shared/` is checked on each platform.

## Build and releases

A push to `main` runs Flutter analysis and all tests, then builds the app. A signed development build is published as a pre-release in [Releases](https://github.com/3mmajestic/MOST-Project/releases), from where the Windows and Android apps update themselves; the Linux app only tells that there is a new version. Publishing needs these repository secrets:

- Windows and Linux: `UPDATE_KEYSTORE_BASE64`, `UPDATE_KEYSTORE_PASSWORD`
- Android: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`

Without them the apps are still analysed, tested and built, but not published.

Flit is released under the [MIT licence](LICENSE). The fonts in `shared/fonts`, Bricolage Grotesque and DM Sans, are under the SIL Open Font License 1.1; its text is next to them and inside the apps.
