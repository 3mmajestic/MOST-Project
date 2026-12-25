# Flit

**Different devices. One connection.** · [Polski](README.pl.md)

Flit for Windows: direct, encrypted file sharing with Android and other computers over a local network, without accounts, cloud storage or ads.

> **Development build.** Flit is still being tested and has not had an independent security audit. Every new version starts with a risk warning. Do not send confidential data or the only copy of a file.

**Current version: 0.1.37-dev** · [Download](https://3mmajestic.github.io/MOST-Website/download/) · [Devlog](https://3mmajestic.github.io/MOST-Website/devlog/windows/) · [Roadmap](https://3mmajestic.github.io/MOST-Website/roadmap/) · [Version history](CHANGELOG.md)

## What works today

- GUI 3.0: tiles instead of menus, the same screens as on Android. Choose files, a folder or a text, then a device; every device has its own colour and screen.
- Discovery of nearby devices (UDP 45873), a QR code for phones and connection by IP address (TCP 45874). It works without a router too, and goes on by itself after the network was gone for a moment.
- Trusted devices: after the first code comparison a remembered device connects without the code, proving itself with an Ed25519 signature over each session. If you pick a device from the list and another one has the same name, Flit still asks for the code. After a trusted device gets a new name it asks once and remembers it if “Remember this device” stays selected.
- Receiving without asking from trusted devices: off by default, turned on for each one separately (Settings → Security). Flit always asks about programs, scripts and other files that can run something. It recognises them by their name.
- QR pairing: the QR code carries the device key and a one-time token, so scanning it replaces the code comparison; a different key stops the connection.
- The identity key is sealed by Windows DPAPI; the trusted-devices list is protected by HMAC-SHA256.
- Sending the same files and text to several devices, one after another. Each has its own connection, key or code check and consent, and the recipients do not need the newest version.
- Text sharing: links, notes and the clipboard, encrypted like files.
- Folders packed into one ZIP (the Folder button or drag and drop).
- Mutual verification: X25519 key exchange (version 3, with a key commitment and signed device identity), HKDF-SHA256, AES-256-GCM and a 16-character code compared on both screens.
- Streaming transfers in encrypted 64 KiB blocks and file queues; SHA-256 of the whole file is computed natively in the background and checked before saving.
- Resuming: an interrupted transfer continues where it stopped, also after a crash. Parts are kept for 1 or 24 hours (default) or not at all.
- Drag and drop on the start screen, on a device or on an open connection. “Add more” adds files while others are on their way.
- Ctrl+V: files copied in File Explorer or a picture from the clipboard, such as a screenshot. Copied text opens “Send text”. Flit reads the clipboard only when you press the keys.
- Free space check before receiving, clear status messages and notices.
- File types shown by icon, kind and extension on the list and in requests; a separate warning for files that can run code.
- Photo previews on the list to send and after receiving, made in memory only.
- Tray mode and Windows notifications without file names or codes.
- Settings → Security: active protections, a cryptography self-test and a memory-only security log.
- Optional local history (file and device names, sizes, dates; never file contents) and transfer diagnostics.
- Transfer progress on the taskbar button.
- Self-updates from RSA-signed test builds (Settings → Updates); a failed or interrupted update is undone.

## Sending multiple files

1. Choose files on the start screen or drop them there, then click a device. Files dropped on a device go to it right away.
2. With a new device, compare all 16 characters on both screens and approve on both sides. The files go after that.
3. The recipient approves single files or the whole list. After a confirmed save the next file is offered. A name that is taken gets a number, like `report (2).pdf`, so nothing is overwritten.
4. Declining a file stops the queue. If the connection drops, send the same file again: it continues where it stopped.

## Build and test

Every push to `main` that changes `windows/` or `shared/` runs the [Windows workflow](https://github.com/3mmajestic/MOST-Project/actions/workflows/windows.yml): Flutter analysis, all tests, a Windows build and a signed package published as a pre-release in [Releases](https://github.com/3mmajestic/MOST-Project/releases). Running it by hand with `snapshots` set also renders screen snapshots.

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

The tests include loopback transfers over TCP on 127.0.0.1 (0 B to tens of MiB, queues, declining, simultaneous offers, lost acknowledgements), stability tests (long, repeated, cancelled and resumed transfers) and tests with a hostile device that breaks the protocol.

Allow Flit through Windows Firewall for private networks only; do not disable the firewall.

## Security and limitations

- Discovery shows the device name, a temporary ID and the local IP address on the local network while it is on. Discovered peers are not trusted until the code is compared.
- Files are saved only after the SHA-256 check, straight into the chosen folder. Files that can run code or affect files next to them (such as `.exe` and `.dll`) get a `MOST-…` subfolder of their own. Unfinished parts sit in a hidden folder and are deleted when they expire.
- The protocol is experimental and has no independent security audit.
