# MOST Android · version history (0.2.3 – 0.3.18)

Newer versions are listed in the app (Settings → About → Changelog) and on the [Android devlog](https://3mmajestic.github.io/MOST-Website/devlog/android/).

## 0.3.18-dev · Resuming and reliability

Interrupted transfers can continue. If the connection drops while receiving, MOST keeps the part it already has in MOST's private storage; send the same file again and the transfer picks up where it stopped. The kept bytes are read back into SHA-256 and the whole file must still match the checksum from the offer, so a damaged part is caught and deleted. **Settings → Interrupted transfers** keeps parts for 1 or 24 hours (default) or turns this off, and deletes them on request. Only versions with this feature resume; with older versions a file starts over, as before.

Free space is checked before a file is accepted, and the sender sees why it was declined. A cancel is shown as a cancellation on both sides. When the Wi-Fi network or address changes, the device list refreshes at once and a session on the old address ends with a clear message. Devices that turn discovery off or close MOST leave the list immediately; silent ones after 8 seconds instead of up to 15. Both apps now share one table of status messages.

## 0.3.17-dev · Background notifications and connection view

With discovery on and **Wait for connections in the background** enabled (Settings, on by default), MOST stays reachable after you leave the app and with the screen locked. You get a notification when a computer wants to connect or a file waits for a decision. The text is generic: no names, addresses or codes on the lock screen. In Android's deep sleep the phone may drop off the computer's list; unlock it or connect via QR/IP. The phone model is now visible on the local network by default (Settings → Phone model turns it off). The connection window shows both devices and the session state; phones have a new icon in the style of the computer illustration.

## 0.3.16-dev · Background connection

Leaving the app (without closing it) or locking the phone ended the connection to the computer: Android froze MOST in the background and closed its network sockets. Now a foreground service with a "Connected on the local network" notification runs for the whole connected session. Without an active transfer it holds no wake lock, so the phone sleeps normally; the CPU and Wi-Fi locks return only while a file moves, as before. The service ends with the connection. Android 15+ allows such services up to 6 hours a day; after that MOST behaves as before this version.

## 0.3.15-dev · Transfer diagnostics

**Settings → Advanced → Transfer diagnostics** shows, for the last 10 transfers: direction, size, mode and block size, encryption, how SHA-256 is computed, time for file preparation, waiting for the recipient, transfer (pauses excluded), save with confirmation and the whole operation, average and peak (3 s) speed and the block count. Data stays in memory and disappears when the app closes. The copyable report has no file names, paths, IP addresses, codes or keys.

## 0.3.14-dev · New option picker

Language, theme, history limit and retention use a full-width control with every option visible instead of drop-down lists, so rows line up. Settings → About → Development stage and changelog opens a regular page instead of the launch sheet.

## 0.3.13-dev · What's new and spacing

A sliding sheet on launch shows the development stage, changes in this version and an expandable changelog. It returns on every start until you tick "Don't show again"; then it appears only after the next update. It is also available in Settings → About. It never covers verification or file decisions. Switch descriptions are now their subtitles, and messages under the device list and on the connect screen have spacing and alignment.

## 0.3.12-dev · Updater test

A build for testing the update from 0.3.11-dev. No changes apart from the number.

## 0.3.11-dev · Updater fix

In 0.3.9–0.3.10 the updater downloaded and verified the APK, but native code rejected the file: Flutter keeps temporary files in `code_cache` and the check allowed only `cache`. Now the app's private data directory is accepted, and only the `most-update` folder. Errors show a reason code. Install 0.3.11 manually from its release; no uninstall needed, the key is the same.

## 0.3.10-dev · Updater test

The first build delivered by the updater in 0.3.9-dev. The updates card shows the build number after a check.

## 0.3.9-dev · Updater

**Settings → Updates** checks test builds published as pre-releases in the public [MOST-Website](https://github.com/3mmajestic/MOST-Website/releases) repository. MOST downloads the APK, compares its SHA-256 with the published checksum and hands it to the system installer. Android installs the update only if the APK is signed with the same key as the installed app. The first time, MOST must be allowed to install apps. The startup check is off by default and contacts only api.github.com. The REQUEST_INSTALL_PACKAGES permission is used only by the updater; a Google Play build would have to omit it.

Results of 0.3.8-dev with Windows 0.1.7-dev (1.26 GiB file, two runs each): Windows → Android 48.0–57.9 MiB/s, Android → Windows 62.3–65.8 MiB/s. SHA-256 matched in every run.

## 0.3.8-dev · Background checksum

MOST computes file SHA-256 on a separate isolate (another CPU core) for files of 1 MiB or more, in parallel with reading, decryption and the network. Smaller files are hashed inline. The digest uses the same Dart implementation as older versions, so the protocol and compatibility are unchanged. Native SHA-256 from 0.3.6-dev/0.1.6-dev was withdrawn: a CI benchmark measured ~107 MiB/s against ~94 MiB/s in Dart, and in the user's test Android → Windows dropped from ~58 to ~40 MiB/s (it returned to 59–60 MiB/s with Windows 0.1.5-dev). The effect of this version still needs to be checked on devices.

## 0.3.7-dev · Wi-Fi lock only while receiving

Measurements of 0.3.6-dev with Windows 0.1.6-dev (1.26 GiB file): Windows → Android 27 MiB/s on average (previously 21), Android → Windows 42 MiB/s (previously 57). The slower upload coincided with the Wi-Fi lock, which 0.3.6-dev also held while sending. From 0.3.7-dev the lock is held only while receiving; sending behaves as in 0.3.5-dev. The cause is not confirmed yet and needs another measurement.

## 0.3.6-dev · Performance

MOST computes file SHA-256 natively (BoringSSL through webcrypto), before an offer and while receiving. The digest is identical to older versions, so the protocol and compatibility are unchanged. Data waiting for the digest is limited to 4 MiB. During an active transfer the background service holds a Wi-Fi lock that limits power saving of the Wi-Fi radio (Android 10+: low-latency mode, effective while the screen is on and MOST is in the foreground). The lock is released when the transfer ends. Measurements of 0.3.5-dev on the user's devices (1.26 GiB file): Android → Windows 57 MiB/s, Windows → Android 21 MiB/s, file preparation about 21 s. The effect still needs to be checked on devices.

## 0.3.3-dev · Receiving files

MOST rejects an all-zero X25519 result and filters control characters in file and device names. A list containing a recognized installer, script or other flagged type requires individual approval for each file. Warnings use extensions. MOST does not scan files for malware.Android builds set allowBackup=false to opt out of automatic app backup.

## 0.3.2-dev · Transfer speed

Live speed and remaining time use roughly the last 3 seconds of progress. The summary shows the per-file average and transfer time on this device, excluding preparation and the wait for storage.

## 0.3.1-dev · Binary transfers

Windows 0.1.1-dev and Android 0.3.1-dev negotiate binary transfers on each offer and acceptance. Encrypted binary frames carry up to 64 KiB. Older peers keep the 16 KiB Base64 format. Both modes require code comparison, AES-GCM encryption, SHA-256 verification and save confirmation.

## 0.3.0-dev · Streaming transfers

Update both devices for files over 16 MiB. Use Windows 0.1.0-dev or newer. MOST calculates SHA-256 before the offer and reads the file again after acceptance. Avoid modifying it during transfer. The receiver checks the length and SHA-256 before handing the file off to storage.

Android needs temporary space for incoming files over 64 KiB and room for the final copy. Allow roughly twice the file size on the same volume. Picking files, sharing and packing a ZIP can also use local cache space. Actual capacity depends on storage and document providers. Restart an interrupted file from the beginning.

## 0.2.7-dev · Search transfer history

Open **Settings → Transfer history** to search filenames and filter by **Sent** or **Received**. Search covers all retained entries. Filters are local to the screen. Remove one entry or clear all history, including hidden results. Removing entries or turning off history leaves your files intact.

## 0.2.6-dev · Connect after scanning

Choose **Connect via QR or IP → Scan MOST QR**. Point the camera at one MOST QR code. The phone enables discovery if necessary and starts connecting automatically. Compare the full verification code and confirm on both devices. If the connection fails, retry with the prefilled IP address or enter it manually.

## 0.2.5-dev · Queue stability

Pausing a send stops the speed measurement. Automatic resume after 75 seconds starts counting from the tap. **Pause after this file** waits for manual resume between files. A rejection or read failure shows a message and keeps files without a save confirmation in the queue. If the connection drops during confirmation, check whether the recipient saved the file before retrying.

## 0.2.4-dev · Send dialog and background waves

Once you select files and confirm a connection, **Send** appears above the bottom navigation. Progress and the save confirmation appear in a centered dialog. Choose **Next transfer** to stay connected with a compatible peer, or **Disconnect** to end the session. Turn off the shared background in **Settings → Motion and waves**.

## 0.2.3-dev · Receiving queues

Use **Settings → Phone model** to share a model name on the local network. You can replace a product code with a retail name. Sharing is off by default. Existing model names and sharing preferences are preserved. All phones use the same standard phone icon. Always compare the verification code.

**Accept all** starts unchecked and applies only to the displayed list in the current connection. The app checks each subsequent file against its position, count, name and size. Any mismatch, reconnection or two minutes waiting for the next offer restores individual decisions. Choose **Ask each time** between files to withdraw consent. Each file has a separate SHA-256 check. The initial list contains names and sizes and cannot detect replacement content of the same size and name.

- Polish and English UI, animated waves, light and dark themes and a MOST launcher icon. Discovery shares only the saved device name.
- Code comparison and file requests appear over any tab. Actions stay visible while the dialog content scrolls.
- A MOST QR code contains a local IPv4 address. Scanning requires camera access. Both people must still compare and approve the full verification code.
- Queue files from the picker or Android share sheet, archive a folder as ZIP and select a persistent destination folder.
- After verification, approve a single file or the displayed list when the sender supplies one. A change to order, name or size requires a fresh decision. Older peers may need a new connection per file.
- UDP device discovery on port 45873 and TCP connections on port 45874.
- X25519 key agreement, HKDF-SHA256, AES-256-GCM and a manual comparison/approval code.
- SHA-256 verification before confirming a received file.
- Android ↔ Windows discovery and bidirectional file transfer in an earlier build were manually confirmed on physical devices by the maintainer.

This is still a pre-release build. Android starts a user-visible foreground data-sync service and holds a partial wake lock during an active transfer, but background behavior still needs testing across Android versions and device manufacturers. Do not treat this build as security-audited or use it for sensitive files.

