# Flit Android

**Different devices. One connection.**

Flit Android is the Android edition of Flit: direct, encrypted file sharing with Windows over a local network, without accounts or cloud storage.

> **Development build.** Flit is still being tested and has not had an independent security audit. Every new version starts with a risk warning. Do not send confidential data or the only copy of a file.

**Current version: 0.3.40-dev** · [Download](https://3mmajestic.github.io/MOST-Website/download/) · [Devlog](https://3mmajestic.github.io/MOST-Website/devlog/android/) · [Version history before 0.3.19](CHANGELOG.md) · [Polski](README.pl.md)

## What works today

- GUI 3.0: tiles instead of menus, the same screens as on Windows. Choose files, a folder or a text, then a device; every device has its own colour and screen. “Add more” adds files while others are on their way.
- Discovery of nearby devices (UDP 45873) and connection by QR code or IP address. It works without a router too, and goes on by itself after the network was gone for a moment.
- Trusted devices: after the first code comparison a remembered device connects without the code, proving itself with an Ed25519 signature over each session. If you pick a device from the list and another one has the same name, Flit still asks for the code. After a trusted device gets a new name it asks once and remembers it if “Remember this device” stays selected.
- Receiving without asking from trusted devices: off by default, turned on for each one separately (Settings → Security). Flit always asks about programs, scripts and other files that can run something. It recognises them by their name.
- QR pairing: the QR code carries the device key and a one-time token, so scanning it replaces the code comparison; a different key stops the connection.
- The identity key is sealed by Android Keystore; the trusted-devices list is protected by HMAC-SHA256.
- Sending the same files and text to several devices, one after another. Each has its own connection, key or code check and consent, and the recipients do not need the newest version.
- Text sharing: links, notes and the clipboard, encrypted like files. Files, links and text also come in through Share in other apps.
- Mutual verification: X25519 key exchange (version 3, with a key commitment and signed device identity), HKDF-SHA256, AES-256-GCM and a 16-character code compared on both screens.
- Streaming transfers in encrypted 64 KiB blocks, file queues and folders as ZIP archives, with SHA-256 of the whole file checked before saving.
- Resuming: an interrupted transfer continues where it stopped, also after the app was closed or crashed. Parts are kept for 1 or 24 hours (default) or not at all.
- Free space check before receiving, clear status messages and notices.
- File types shown by icon, kind and extension on the list and in requests; a separate warning for files that can run code.
- Photo previews on the list to send and after receiving, made in memory only.
- A “Flit” tile in the quick settings of the phone opens the list of files to send right away. Add it where the buttons of the top panel are edited (Android 7 or newer).
- Background connection with a foreground service and generic lock-screen notifications.
- Settings → Security: active protections, a cryptography self-test and a memory-only security log.
- Optional local history (file and device names, sizes, dates; never file contents) and transfer diagnostics.
- Self-updates from signed test builds (Settings → Updates).

The version history of each build is in the app under **Settings → About → Changelog**.

## Build and test

GitHub Actions runs Flutter analysis and tests, then builds a release-mode APK signed with the stable Flit key from the repository secrets and publishes it as a pre-release in [Releases](https://github.com/3mmajestic/MOST-Project/releases). Without those secrets the APK is signed with a debug key and is only for local testing.

Run the workflow from **Actions → Flit Android · CI and release build → Run workflow** and download the `MOST-Android-build` artifact.

Work in the `android` folder of MOST-Project (the code shared with Windows is in `../shared`). Local prerequisites: Flutter 3.32.8, Android SDK and Java 17.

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
# Also run the manifest and Gradle setup Python block from .github/workflows/android.yml
cd generated
flutter pub get
flutter analyze
dart run webcrypto:setup
flutter test
flutter build apk --release
```

The workflow also configures the app label, launcher icon and required network permissions.

## Production signing and Google Play

A Play Store release must be signed with a private upload key. Create an upload keystore and add these GitHub Actions repository secrets:

- `ANDROID_KEYSTORE_BASE64` — Base64-encoded keystore file.
- `ANDROID_KEYSTORE_PASSWORD` — keystore password.
- `ANDROID_KEY_ALIAS` — key alias.
- `ANDROID_KEY_PASSWORD` — key password.

Never commit the keystore, passwords or signing properties to the repository. When all four secrets are present, the workflow signs the APK and creates a signed Android App Bundle (`.aab`). Without them, it creates only a development APK.

Before publishing, confirm the permanent application ID (`pl.majestic.most`), create a Play Console developer account, configure Play App Signing, complete the Data safety and content-rating forms, provide a privacy policy and store listing, and test the signed App Bundle through an internal testing track. The application ID should be treated as permanent once published.

## Network, privacy and limitations

- Devices need to be on the same local network for discovery and direct transfer.
- Discovery broadcasts the device name (and, unless turned off, the phone model) on the local network.
- Android uses a Wi-Fi multicast lock while discovery is active, and CPU/Wi-Fi locks only while a file moves.
- Incoming files are saved only after SHA-256 verification and only to a location chosen by the user.
- Unfinished parts stay in private app storage; they are never visible as files and are deleted when they expire.
- Optional history is off by default and never stores file contents or copies.
- The cryptographic protocol has not had an independent security audit.

## Manual verification

1. Confirm that GitHub Actions analysis and tests pass.
2. Install the APK on a physical Android device and accept the development build warning.
3. Verify Android ↔ Windows discovery in both directions.
4. Transfer files in both directions and compare their SHA-256 hashes.
5. Test cancelling, declining, disconnects, resuming, background/foreground transitions and different Wi-Fi routers.
