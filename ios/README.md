# Flit for iPhone (prototype)

The iPhone app is the mobile app shared with Android: the screens in `../android/app/lib`, the protocol and security code in `../shared/lib`, and a small native side here.

| File | What it does |
| --- | --- |
| `app/AppDelegate.swift` | Keychain vault for the identity key, SHA-256 with CryptoKit, free space, direct UDP packets, the check of the local network permission, photo and file pickers with private copies for sending, "Open in Flit", the share menu, screen kept on during a session |
| `../android/app/lib/ios_support.dart` | Discovery without broadcasts, the Flit folder in Files and the private one for unfinished files, model names, ports opened again after a break in the background |
| `app/pubspec.yaml` | The Android packages, with mobile_scanner 7 (Apple Vision) |
| `app/integration_test/ios_test.dart` | Tests that run in the iPhone simulator on CI |

`.github/workflows/ios.yml` generates the scaffold, analyses the code, runs the tests in a simulator and builds an **unsigned** `MOST-iOS-unsigned.ipa`. It starts after a push to a `claude/ios-…` branch or by hand, and publishes nothing. When GitHub has no free Mac, `codemagic.yaml` in the root runs the same steps on codemagic.io, started by hand; change both together. The app has not been tested on a real iPhone yet.

## Limits of iOS

- Broadcasts need a permission from Apple, so Flit asks each address of the network directly. The other device needs Windows 0.1.29 / Android 0.3.31 or newer to answer. QR pairing works with older versions too.
- iOS stops apps soon after they leave the screen. Keep Flit open during a transfer.
- "Open in Flit" works from the Files app. The share menu of Photos and Safari would need a separate share extension, which does not exist yet.
- Installing outside the App Store needs an Apple ID to sign the app: with a free one it works for 7 days at a time.
