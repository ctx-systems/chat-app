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

## Invite links on iOS (Universal Links)

So that `https://<chat host>/join/<code>` opens the app on an iPhone, like the Android App Links:

- An **Apple developer team ID** and the app's **bundle ID**. The chat server already serves `/.well-known/apple-app-site-association` (only for `/join/*`) once `IOS_APP_ID=<Team ID>.<bundle ID>` is in its settings.
- The **Associated Domains** capability in the app, with `applinks:<chat host>` in `ios/Runner/Runner.entitlements` (the overlay must add it per host, as it does for Android).
- The file must be reachable **from the internet, over HTTPS, without a redirect**, with content type `application/json`: Apple's servers fetch it, not the phone. A VPN-only test host can't be verified; for development, `applinks:<chat host>?mode=developer` makes the phone fetch it itself (developer mode on the phone, a development-signed build).
- Nothing else in the app: the same `/join` route and screen handle the link (Flutter passes it to the router).
