# MOST for iPhone (prototype)

The iPhone app is the mobile app shared with Android: the screens in `../android/app/lib`, the protocol and security code in `../shared/lib`, and a small native side here.

| File | What it does |
| --- | --- |
| `app/AppDelegate.swift` | Keychain vault for the identity key, SHA-256 with CryptoKit, free space, direct UDP packets, screen kept on during a session |
| `../android/app/lib/ios_support.dart` | Discovery without broadcasts, the MOST folder in Files, photos |
| `app/pubspec.yaml` | The Android packages, with mobile_scanner 7 (Apple Vision) |
| `app/integration_test/ios_test.dart` | Tests that run in the iPhone simulator on CI |

`.github/workflows/ios.yml` generates the scaffold, analyses the code, runs the tests in a simulator and builds an **unsigned** `MOST-iOS-unsigned.ipa`. It has not been tested on a real iPhone yet.

## Limits of iOS

- Broadcasts need a permission from Apple, so MOST asks each address of the network directly. The other device needs Windows 0.1.29 / Android 0.3.31 or newer to answer. QR pairing works with older versions too.
- iOS stops apps soon after they leave the screen. Keep MOST open during a transfer.
- Installing outside the App Store needs an Apple ID to sign the app: with a free one it works for 7 days at a time.
