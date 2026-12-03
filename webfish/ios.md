# iOS: what is needed

Nothing for iOS is built or changed yet. The overlay leaves `ios/` as upstream has it.

## From the owner
- **The Apple Developer account.** The owner has one. Still to confirm: whether it is enrolled as a company or as an individual. The seller name in the App Store is the enrolled name, and moving to a company enrolment needs a D-U-N-S number and takes days to weeks.
- **Bundle identifiers**, permanent once in the App Store: the app, plus the share extension and the notification service extension, and an app group they share.
- **A check of Apple's terms against the AGPL** before the first App Store submission. TestFlight for internal testers can come first.

## To build
- **macOS with Xcode.** iOS apps cannot be built on Linux. Either a Mac, or a CI service with macOS runners (GitHub Actions `macos-latest`, Codemagic, Xcode Cloud).
- **Signing:** a distribution certificate and provisioning profiles for the three targets. Keep them in the secrets manager or the CI's secret store (for example fastlane match with a private repo), never in this repository.
- **An App Store Connect API key** for uploading builds to TestFlight from CI.

## To change in the code (extends `apply.sh`)
- Bundle IDs and the app group in `ios/Runner.xcodeproj/project.pbxproj`, the entitlements files, `ios/Runner/Info.plist` (display name, URL schemes), the share extension and the notification service extension.
- iOS icons in `ios/Runner/Assets.xcassets` (generate with `flutter_launcher_icons` from the overlay's logo files).
- Upstream's `scripts/build-ios.sh` and `scripts/release-ios-testflight.sh` carry FluffyChat's identifiers.

## For push on iOS
- An APNs key from the Apple developer account, configured in our own push gateway (Sygnal). Without it the app works but shows no notifications while closed.
