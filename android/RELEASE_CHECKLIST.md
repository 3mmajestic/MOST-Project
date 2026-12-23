# Flit Android — release checklist

## Before a public beta

- [ ] Confirm the permanent application ID: `pl.majestic.most`.
- [ ] Confirm the app name, icon, version name and version code.
- [ ] Run Flutter analysis and all automated tests.
- [ ] Install the APK on several physical Android versions and device manufacturers.
- [ ] Verify Android ↔ Windows discovery and bidirectional transfers.
- [ ] Test empty, small and multi-gigabyte files, cancellation, rejection and disconnects.
- [ ] Test Wi-Fi changes, mobile data, screen lock and app background/foreground transitions.
- [ ] Confirm the foreground transfer notification appears and the transfer continues with the screen locked and app backgrounded.
- [ ] Confirm the transfer service stops and releases its wake lock after completion, cancellation and disconnect.
- [ ] Confirm that incoming files are written only to a location selected by the user.
- [ ] Review all Android permissions and explain each one in the store listing/privacy policy.
- [ ] Complete an independent security review before making strong security claims.

## 0.2.0-dev device checks

- [ ] Pair Windows and Android from both sides with Settings scrolled down, landscape orientation and large text. Decline a code and a file, then retry. Verify both decisions stay accessible.
- [ ] Watch the Windows device list while entering a name, leaving without saving and then saving. Only the saved name should appear.
- [ ] On two Android devices that do not trust each other yet, deny camera permission, connect by manual IP entry and compare the codes. Then forget the device on both sides and scan a Flit QR code: it replaces the code comparison and saves the trust.
- [ ] Send a queue to Windows and between two Android devices. Check per-file decisions, full-list approval, changed second offer, pause, disconnect and retry.
- [ ] Test sharing from another app with Flit closed and open. Try a nested folder, duplicate names, and a file and a folder larger than the free space.
- [ ] Confirm destination persistence, revoked folder access, cancelled save and insufficient space. Check the original file survives any name conflict.
- [ ] Check the launcher icon, both languages, themes, reduced motion and notification progress on a physical phone.
- [ ] Test history off, on, trimmed and cleared after restart. Check that failed transfers appear only in diagnostics.
- [ ] Verify API 21 compatibility and native library alignment on a device with 16 KiB pages before release. Revisit the QR scanner dependency pin.

## Upload-key setup

Create an upload keystore locally and keep a secure offline backup. Never commit it to Git.

Add the following repository secrets under **Settings → Secrets and variables → Actions**:

- `ANDROID_KEYSTORE_BASE64`
- `ANDROID_KEYSTORE_PASSWORD`
- `ANDROID_KEY_ALIAS`
- `ANDROID_KEY_PASSWORD`

To create the Base64 value locally:

```bash
base64 -w 0 most-upload-key.jks
```

The CI workflow creates a signed APK and Android App Bundle only when all four secrets are present. Without them, it builds a debug-key-signed APK for development testing only.

## Google Play preparation

- [ ] Create/verify the Play Console developer account.
- [ ] Enable Play App Signing and upload the signed AAB from CI.
- [ ] Complete the Data safety form accurately.
- [ ] Complete the content rating questionnaire.
- [ ] Provide a privacy policy URL and support contact.
- [ ] Prepare store icon, feature graphic, phone screenshots and short/full descriptions.
- [ ] Complete the internal testing track and install from Google Play.
- [ ] Verify the production signing and update path before wider rollout.

## Known items not yet production-ready

- Android foreground-service support with a persistent user-visible notification is implemented. Background reliability, screen-lock behavior and wake-lock release still need verification on physical devices and multiple Android versions.
- Files travel in encrypted blocks of up to 64 KiB (16 KiB with older versions). They are decrypted on arrival: files up to 64 KiB stay in memory, larger ones are written to a private part file. The whole file is checked with SHA-256 before it is saved. There is no fixed size limit in practice; free space is the limit. A new transfer to the phone needs twice the file size plus 16 MiB, because the checked file is then copied to the chosen place; a resumed one needs less by the part already kept. Behavior with very large files and nearly full storage still needs verification on more devices.
- The cryptographic protocol has not received an independent security audit.
- The current CI APK without upload-key secrets is not suitable for Play Store publication.
