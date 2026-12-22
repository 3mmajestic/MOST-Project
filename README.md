# Flit

**Different devices. One connection.**

Flit shares files and text directly between Windows and Android over the local network: encrypted end to end, without accounts, cloud storage or telemetry.

Flit was called MOST until versions 0.1.28 (Windows) and 0.3.30 (Android), the latest published ones. It is the same app; package ids, protocol texts and download file names keep the old name so that updates and older versions keep working.

> **Development build.** Flit is still being tested and has not had an independent security audit. Do not send confidential data or the only copy of a file.

[Website](https://3mmajestic.github.io/MOST-Website/) · [Download](https://3mmajestic.github.io/MOST-Website/download/) · [Security](https://3mmajestic.github.io/MOST-Website/security/) · [Polski](README.pl.md)

## Repository layout

| Folder | What it holds |
| --- | --- |
| [`windows/`](windows/README.md) | The Windows app (Flutter): its own screens, the Windows shell integration, DPAPI and the updater. |
| [`android/`](android/README.md) | The Android app (Flutter + Kotlin): its own screens, the foreground service, Android Keystore and the updater. |
| [`ios/`](ios/README.md) | The iPhone app (prototype): the mobile app of `android/` with its own native side in Swift. |
| `shared/` | Code both apps use, one copy: the protocol and session encryption, trusted devices, QR pairing, resuming, messages, the security centre and their tests. |
| `.github/workflows/` | `windows.yml`, `android.yml` and `ios.yml`. Each runs when its app or `shared/` changes. |

The files in `shared/` are `part of 'main.dart'` in both apps. The workflows copy them next to each app's own files before analysis, tests and the build, so a change in `shared/` is checked on both platforms.

## Build and releases

A push to `main` runs Flutter analysis and all tests, then builds the app. A signed development build is published as a pre-release in [MOST-Website](https://github.com/3mmajestic/MOST-Website/releases), from where the apps update themselves. Publishing needs these repository secrets:

- Windows: `UPDATE_KEYSTORE_BASE64`, `UPDATE_KEYSTORE_PASSWORD`, `MOST_RELEASES_TOKEN`
- Android: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`, `MOST_RELEASES_TOKEN`

Without them the apps are still analysed, tested and built, but not published.

Flit is released under the [MIT licence](LICENSE).
