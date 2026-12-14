# Webfish overlay

This repository is FluffyChat's history plus the Webfish branding: a fork of
[FluffyChat](https://github.com/krille-chan/fluffychat) (AGPL-3.0-or-later), kept as a normal repository.
FluffyChat's licence and copyright notices are unchanged; only the new files in `webfish/` carry a Webfish copyright.
Everything Webfish-specific lives in this `webfish/` folder. No upstream file is edited in git:
the branding is applied to the working tree at build time by `webfish/apply.sh`. That keeps
FluffyChat updates to a plain merge of the new release tag.
The one exception is a line in `analysis_options.yaml` that leaves `webfish/overlay/` out of the
plain `flutter analyze`: those files only fit the tree once applied. The web build workflow
analyzes and tests them after applying the overlay.

> The Webfish name and the whale logo are trademarks of Webfish and are **not** covered by the
> AGPL licence of the code. You may use the code under the AGPL; you may not ship it under our name or logo.

## What is in here

| File | What it does |
|---|---|
| `brand.env` | The brand values: app name, homeserver, welcome text, colours, Android application ID, source-code URL. Each can be overridden from the environment at build time. |
| `VERSION` | The app's version (such as `0.1.0`), the same on every platform. `apply.sh` writes it into `pubspec.yaml`; the build number comes from the build. |
| `apply.sh` | Applies the overlay onto a clean tree. It stops with an error when upstream changed a line it patches. |
| `overlay/` | Icons, logos and our own source files (`lib/pages/join/`: the invite screen) with their tests (`test/`; the web build runs them). It mirrors the repository tree and is copied over it. |
| `patches/` | Pieces of code that `apply.sh` inserts into upstream files (routes, the link redirect, a button, the Android intent filter). |
| `brand-strings.py` | Puts the app name in the visible strings of every language (also in the forms a language bends it in) and drops texts that still point at FluffyChat's website, so that language shows the English text. Called by `apply.sh`. |
| `check-branding.sh` | Applies the overlay to a copy of the tree and fails when FluffyChat's name, donation/help/website links or pictures would show in the app. Needs no Flutter; runs on every pull request (`.github/workflows/webfish-branding.yml`). |
| `make-icons.py` | Regenerates `overlay/` from `logo-src.jpg` (needs Pillow). |
| `make-ios-icon.py` | Draws the placeholder iPhone icon into `overlay/ios/` (needs Pillow). Replace it when there is a real logo. |
| `config.template.json` | The web runtime config; `apply.sh` writes it to `web/config.json`. |
| `decisions.md` | The decisions about this repository. |
| `ios.md` | What an iPhone build needs. Nothing for iOS is built yet. |

## What the overlay changes

- **Name:** "Webfish" as the compiled-in default, in the web shell and manifest, as the Android launcher label, and in the visible strings of every language.
- **Colours:** teal `#13C8C4` as the theme seed, navy `#0E3C4C` for chat bubbles.
- **Logo and icons:** the in-app logo, web favicon and PWA icons, the Android launcher (adaptive and monochrome), notification and splash icons.
- **Welcome text:** Dutch, on the first screen.
- **Homeserver:** with `WEBFISH_HOMESERVER` set, that server is compiled in as the default and as the preset, so the app skips the server picker and goes straight to the login form. Empty (the default in this repo) leaves FluffyChat's picker.
- **No key-setup screen after login:** FluffyChat sends every new login to "Set up crypto identity" (a recovery key). Our homeserver runs without end-to-end encryption, so the overlay sends the user to the chats instead. The screen stays reachable from the settings; `WEBFISH_KEY_SETUP_AFTER_LOGIN=1` restores upstream's behaviour.
- **Fix for "Add account" with a preset homeserver:** upstream v2.11.6 builds a login route that does not exist (`/rooms/settings/login`) and shows "Page Not Found". The overlay corrects the route. Worth offering upstream.
- **Invites by code and QR code:** a screen "Ik heb een code" (`/join`, button on the first screen). The person types the code from their agency, chooses a password, and the app logs in with their email address and goes to the chats. It talks to the chat server's invite API (`GET` and `POST /api/chat/invite`). The texts are Dutch and fixed in the file for now.
- **Add a company to the account you have:** someone who is signed in and gets a code or QR code from another company does not make a second account. "Bedrijf toevoegen" (a tile on the company grid, a button on the company bar) opens the invite screen signed in: it names the company and asks one confirmation, no password. An invite link opened while signed in goes to the same screen. Someone who has an account but is not signed in is told to sign in first, and comes back to the confirmation after the sign-in: the code is kept in memory for that (at most 15 minutes, never on disk). An invite link's code does not stay in the address bar or the browser's history: the screen takes it and goes on at `/join`. Signed in, the app also tells the server who asks about a code, so a code that is not for this account is refused before the company is named. The chat server must offer `POST /api/chat/memberships/redeem`; the app sends the code and its own sign-in to the server compiled into the app, and to no other.
- **A refused sign-in in the person's language:** a wrong password says so in Dutch (English on an English device) instead of the server's English sentence.
- **Invite links open the app (Android App Links):** the QR code holds `https://<chat host>/join/<code>`. With `WEBFISH_HOMESERVER` (or `WEBFISH_JOIN_HOST`) set, the app registers for that host's `/join` links with `autoVerify`, and opens the invite screen with the code filled in. With `WEBFISH_JOIN_HOST` different from the homeserver, the invite screen accepts links to that host and asks it about the code; signing in still goes to the homeserver. A link to any other host is refused. See "Invite links" below.
- **Android application ID:** `be.webfish.chat.dev`, a placeholder for test builds. The final ID is permanent once the app is on Google Play.
- **Source-code link:** points at this fork, as the AGPL requires. The About dialog also names FluffyChat and its licence (the attribution the AGPL asks for); copyright headers and `LICENSE` are untouched.
- **No FluffyChat promotion:** no "update installed, thanks to your support" dialog (banner picture, donation link, FluffyChat's changelog) and no Windows check of FluffyChat's releases (`overlay/lib/utils/show_update_snackbar.dart` replaces upstream's file with a no-op), no "Support" menu entry, no FluffyChat banner and mascot pictures, no invite text that sends people to fluffychat.im, and the help, tutorial, terms, changelog and issue links go to `WEBFISH_WEBSITE_URL` (default: the privacy URL's site). `check-branding.sh` keeps it that way after an upstream merge.

## Build

```sh
./webfish/apply.sh                                   # or: WEBFISH_HOMESERVER=chat.example.org ./webfish/apply.sh
./scripts/prepare-web.sh && flutter build web --dart-define=FLUTTER_WEB_CANVASKIT_URL=canvaskit/ --release
flutter build apk --debug
```

On GitHub, the workflow **Android APK** (`.github/workflows/android-apk.yml`) does this on every push to
`main` and keeps the APK as an artifact of the run; its header lists the variables and secrets it reads.
Without a keystore in the repository's secrets, each run signs with a test key of its own: fine to try the
app on a phone, not for Google Play (that needs a real upload key) and not for invite links (see below).

Use the Flutter version in `.fvmrc`. Run `apply.sh` on a clean checkout (CI or a container build), and
never commit its result; `git checkout . && git clean -fd web android assets` undoes it locally.

On the web, `web/config.json` is read at start-up, so the name, homeserver, welcome text and colour can be
changed on the server without a rebuild. Note that the app keeps settings in browser local storage, and a
stored value wins over `config.json`: test config changes in a fresh browser profile.

## Invite links (Android App Links)

For the phone to open `https://<chat host>/join/<code>` in the app instead of the browser, three things must agree:

1. **The app** has the intent filter for that host (`apply.sh`, step 8).
2. **The host** serves `https://<chat host>/.well-known/assetlinks.json` naming the application ID and the **SHA-256 of the key the APK is signed with**. The chat server makes that file from its settings.
3. **The signing key is the same for every build.** A debug build signed with a key of its own each time never verifies. Use one fixed keystore, kept out of Git: a debug-only one for test builds; the release key is a separate decision.

Android checks this when the app is installed. Check and help it on a test phone:

```sh
adb shell pm get-app-links <application ID>                  # "verified" for the host = it worked
adb shell pm verify-app-links --re-verify <application ID>   # ask again (wait some seconds)
adb shell am start -a android.intent.action.VIEW -d https://<chat host>/join/ABCDE23456   # must open the app
```

On phones with Google Play services the check is done by Google's servers, which **cannot reach a host that is only on a VPN**: there the link stays unverified. For a test, allow it by hand: `adb shell pm set-app-links-user-selection --user 0 --package <application ID> true <chat host>`, or in the phone's settings: the app → "Open by default" → add the link. A phone without Google services fetches the file itself, over the VPN.

Without the app, or unverified, the link opens the chat server's invite page in the browser, which works the same and offers the app.

## Updating to a new FluffyChat release

1. Once per clone: `git remote add upstream https://github.com/krille-chan/fluffychat`. Then `git fetch upstream --tags` and merge the release tag into the Webfish branch. Only `webfish/` is ours, so there is nothing to conflict with. Do it on a branch with a pull request; `main` moves only when the owner merges.
2. Run `./webfish/apply.sh` on the result. If it reports a line it could not patch, adjust that `sub` line in `apply.sh`.
3. Build web and Android and check the first screen, login and a chat.

## Not done yet

- iOS: see [ios.md](ios.md), also for Universal Links (the iOS side of invite links).
- The invite screen is not run on a phone yet (analysed with `flutter analyze` only): it needs a new build. Its texts are Dutch only, not in the l10n files.
- A camera scanner inside the app. Not needed for App Links (the phone's own camera opens the link), but useful where links don't verify.
- The final Android application ID (the owner's choice; `be.webfish.chat.dev` is a placeholder).
- Push notifications: the app still points at FluffyChat's push gateway, which does not work for another application ID. Needs our own gateway (Sygnal) and Firebase/APNs credentials.
- URL schemes for deep links and single sign-on (`im.fluffychat`, `im.fluffychat.auth`) and the Kotlin namespace are upstream's.
- Upstream web addresses the app still calls without showing them: the push gateway (`push.fluffychat.im`, see Push notifications above), the crash-report endpoint and the server list. They are named in `check-branding.sh` so a new one is noticed.
- A help page of our own: the help, tutorial and terms links go to the product's website until there is one.
- The icons are cut out of a JPEG. Replace them with the designer's vector artwork.
- A Webfish copyright line and a privacy policy of our own.
