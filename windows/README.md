# MOST

**Different devices. One connection.** · [Polski](README.pl.md)

MOST for Windows: direct, encrypted file sharing with Android and other computers over a local network, without accounts, cloud storage or ads.

> **Development build.** MOST is still being tested and has not had an independent security audit. Every new version starts with a risk warning. Do not send confidential data or the only copy of a file.

**Current version: 0.1.29-dev** · [Download](https://3mmajestic.github.io/MOST-Website/download/) · [Devlog](https://3mmajestic.github.io/MOST-Website/devlog/windows/) · [Roadmap](https://3mmajestic.github.io/MOST-Website/roadmap/) · [Version history](CHANGELOG.md)

## What works today

- Discovery of nearby devices (UDP 45873), a QR code for phones and connection by IP address (TCP 45874).
- Trusted devices: after the first code comparison a remembered device connects without the code, proving itself with an Ed25519 signature over each session.
- QR pairing: the QR code carries the device key and a one-time token, so scanning it replaces the code comparison; a different key stops the connection.
- The identity key is sealed by Windows DPAPI; the trusted-devices list is protected by HMAC-SHA256.
- Text sharing: links, notes and the clipboard, encrypted like files.
- Folders packed into one ZIP (Add folder or drag and drop).
- Mutual verification: X25519 key exchange (version 3, with a key commitment and signed device identity), HKDF-SHA256, AES-256-GCM and a 16-character code compared on both screens.
- Streaming transfers in encrypted 64 KiB blocks and file queues; SHA-256 of the whole file is computed natively in the background and checked before saving.
- Resuming: an interrupted transfer continues where it stopped, also after a crash. Parts are kept for 1 or 24 hours (default) or not at all.
- Quick drop: a dialog over the dimmed window; drop files on a device, or anywhere while connected.
- Free space check before receiving, clear status messages and MOST-style notices.
- File types shown by icon, kind and extension in the queue, requests, sessions and history.
- Tray mode, Windows notifications without file names or codes, keyboard shortcuts.
- Settings → Security: active protections, a cryptography self-test and a memory-only security log.
- Optional local history (names, sizes, dates; never file contents) and transfer diagnostics.
- Self-updates from RSA-signed test builds (Settings → Updates).

## Sending multiple files

1. Add files on Send, drag them into the window or use Quick drop.
2. Compare all 16 characters on both devices, approve on both sides, then send the queue.
3. The recipient approves single files or the whole list. After a confirmed save the next file is offered. Files with identical names go to separate subfolders.
4. Declining a file stops the queue. If the connection drops, send the same file again: it continues where it stopped.

## Shortcuts

| Shortcut | Action |
| --- | --- |
| Ctrl + 1 / 2 / 3 | Send / Receive / History |
| Ctrl + , | Settings |
| Ctrl + O | Add files |
| Ctrl + F | Search history |
| Ctrl + Shift + D | Toggle Quick drop |

## Build and test

Every push to `main` that changes `windows/` or `shared/` runs the [Windows workflow](https://github.com/3mmajestic/MOST-Project/actions/workflows/windows.yml): Flutter analysis, all tests, a Windows build and a signed package published as a pre-release in [MOST-Website](https://github.com/3mmajestic/MOST-Website/releases). Running it by hand with `snapshots` set also renders screen snapshots.

For local builds, work in the `windows` folder of MOST-Project (the code shared with Android is in `../shared`) and use Flutter 3.32.8 and Visual Studio with Desktop development with C++:

```powershell
# NASM (nasm.exe) must be on PATH
flutter create --platforms=windows --project-name most --org pl.majestic --no-pub generated
& ./app/windows/setup.ps1
Set-Location generated
flutter pub add file_picker:8.3.7 desktop_drop:0.5.0 shared_preferences:2.5.3 cryptography:2.7.0 webcrypto:0.6.0 ffi:2.2.0 window_manager:0.5.1 qr_flutter:4.1.0
flutter analyze
dart run webcrypto:setup
flutter test
flutter run -d windows
```

The tests include loopback transfers over TCP on 127.0.0.1 (0 B to tens of MiB, queues, declining, simultaneous offers, lost acknowledgements), stability tests (long, repeated, cancelled and resumed transfers) and a check that the protocol files shared with Android are byte-identical.

Allow MOST through Windows Firewall for private networks only; do not disable the firewall.

## Security and limitations

- Discovery shows the device name, a temporary ID and the local IP address on the local network while it is on. Discovered peers are not trusted until the code is compared.
- Files are saved only after the SHA-256 check, in a new `MOST-…` subfolder of the chosen folder. Unfinished parts sit in a hidden folder and are deleted when they expire.
- The protocol is experimental and has no independent security audit.
- The application repository is private for now; a public source release and the final license are planned.
