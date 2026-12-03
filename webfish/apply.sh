#!/bin/sh
# SPDX-FileCopyrightText: 2026 Webfish
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Applies the Webfish branding onto a clean FluffyChat tree. Run from the repository root,
# before `flutter pub get` / `flutter build`:   ./webfish/apply.sh
# It changes the working tree only; never commit its result. See webfish/README.md.
set -eu

HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE/.."
. "$HERE/brand.env"

# sub <file> <sed expression> <text that must be in the file afterwards>
# Fails loudly when upstream changed the line we patch, so a FluffyChat update can't silently
# drop a piece of the branding.
sub() {
  sed -i "$2" "$1"
  grep -qF -- "$3" "$1" || { echo "webfish/apply.sh: could not patch $1 (expected: $3)" >&2; exit 1; }
}
# escape a value for use in a sed replacement with | as the delimiter
esc() { printf '%s' "$1" | sed 's/[\\&|]/\\&/g'; }

NAME="$(esc "$WEBFISH_APP_NAME")"
WELCOME="$(esc "$WEBFISH_WELCOME_TEXT")"

# 1. Icons and logos: webfish/overlay/ mirrors the repository tree.
cp -r "$HERE/overlay/." .
# upstream's vector launcher icons would win over our PNGs on some densities
rm -f android/app/src/main/res/drawable/ic_launcher_foreground.xml \
      android/app/src/main/res/drawable/ic_launcher_monochrome.xml

# 2. Compiled-in defaults (mobile has no config.json; web can still override them there).
K=lib/config/setting_keys.dart
sub $K "s|'chat.fluffy.application_name', 'FluffyChat'|'chat.fluffy.application_name', '$NAME'|" "'chat.fluffy.application_name', '$WEBFISH_APP_NAME'"
sub $K "s|'chat.fluffy.color_scheme_seed', 0xFF5625BA|'chat.fluffy.color_scheme_seed', 0xFF$WEBFISH_COLOR_SEED|" "0xFF$WEBFISH_COLOR_SEED"
sub $K "s|'chat.fluffy.welcome_text', ''|'chat.fluffy.welcome_text', '$WELCOME'|" "'chat.fluffy.welcome_text', '$WEBFISH_WELCOME_TEXT'"
if [ -n "$WEBFISH_HOMESERVER" ]; then
  sub $K "s|'chat.fluffy.default_homeserver', 'matrix.org'|'chat.fluffy.default_homeserver', '$WEBFISH_HOMESERVER'|" "'chat.fluffy.default_homeserver', '$WEBFISH_HOMESERVER'"
  sub $K "s|'chat.fluffy.preset_homeserver', ''|'chat.fluffy.preset_homeserver', '$WEBFISH_HOMESERVER'|" "'chat.fluffy.preset_homeserver', '$WEBFISH_HOMESERVER'"
fi

C=lib/config/app_config.dart
sub $C "s|primaryColor = Color(0xFF261386)|primaryColor = Color(0xFF$WEBFISH_COLOR_PRIMARY)|" "Color(0xFF$WEBFISH_COLOR_PRIMARY)"
sub $C "/sourceCodeUrl =/{n;s|'https://github.com/krille-chan/fluffychat'|'$(esc "$WEBFISH_SOURCE_URL")'|}" "'$WEBFISH_SOURCE_URL';"

# 3. Web shell and the web runtime config.
sub web/index.html "s|<title>FluffyChat</title>|<title>$NAME</title>|; s|content=\"FluffyChat\"|content=\"$NAME\"|; s|The cutest messenger in the Matrix network.|$NAME chat|" "<title>$WEBFISH_APP_NAME</title>"
sub web/manifest.json "s|\"name\": \"FluffyChat\"|\"name\": \"$NAME\"|; s|\"short_name\": \"FluffyChat\"|\"short_name\": \"$NAME\"|; s|#41a2bc|#$WEBFISH_COLOR_SEED|; s|The cutest messenger in the Matrix network|$NAME chat|" "\"short_name\": \"$WEBFISH_APP_NAME\""
SEED_INT=$(printf '%d' "0xFF$WEBFISH_COLOR_SEED")
sed -e "s|@APP_NAME@|$NAME|; s|@HOMESERVER@|$WEBFISH_HOMESERVER|g; s|@WELCOME@|$WELCOME|; s|@PRIVACY_URL@|$(esc "$WEBFISH_PRIVACY_URL")|; s|@SEED_INT@|$SEED_INT|" \
  "$HERE/config.template.json" > web/config.json
[ -n "$WEBFISH_HOMESERVER" ] || sed -i 's|"defaultHomeserver": ""|"defaultHomeserver": "matrix.org"|' web/config.json

# 4. Android: launcher name and application ID (the Kotlin namespace stays upstream's).
sub android/app/src/main/AndroidManifest.xml "s|android:label=\"FluffyChat\"|android:label=\"$NAME\"|" "android:label=\"$WEBFISH_APP_NAME\""
sub android/app/build.gradle.kts "s|applicationId = \"chat.fluffy.fluffychat\"|applicationId = \"$WEBFISH_ANDROID_APP_ID\"|" "applicationId = \"$WEBFISH_ANDROID_APP_ID\""

# 5. Visible strings in every language (word-boundary, so ARB keys like newMessageInFluffyChat stay).
sed -i "s|\bFluffyChat\b|$NAME|g" lib/l10n/*.arb
! grep -q '": ".*\bFluffyChat\b' lib/l10n/intl_en.arb || { echo "webfish/apply.sh: FluffyChat still in intl_en.arb" >&2; exit 1; }

# 6. No "Set up crypto identity" screen after login. The Webfish homeserver runs without end-to-end
#    encryption, so the recovery-key step only confuses clients. After login the app goes to the chats.
#    The screen itself stays reachable from the settings. Set WEBFISH_KEY_SETUP_AFTER_LOGIN=1 to keep it.
if [ "$WEBFISH_KEY_SETUP_AFTER_LOGIN" != "1" ]; then
  for f in lib/pages/login/login.dart lib/widgets/matrix.dart \
           lib/utils/sign_in_flows/check_homeserver.dart lib/pages/intro/intro_page_presenter.dart; do
    grep -q "go('/backup')" "$f" || { echo "webfish/apply.sh: no go('/backup') in $f any more; check the login flow" >&2; exit 1; }
    sed -i "s|go('/backup')|go('/rooms')|" "$f"
  done
fi

# 7. Upstream bug (v2.11.6) with a preset homeserver: "Add account" ends on "no routes for location
#    /rooms/settings/login". The login route is built by dropping the last path segment unless it is
#    "home"; that is only right on the server picker (sign_in / sign_up). Drop it only there.
sub lib/utils/sign_in_flows/check_homeserver.dart \
  "s/if (pathSegments.last != 'home') pathSegments.removeLast();/if (pathSegments.last == 'sign_in' \\|\\| pathSegments.last == 'sign_up') {pathSegments.removeLast();}/" \
  "pathSegments.last == 'sign_up') {pathSegments.removeLast();}"

echo "webfish/apply.sh: applied ($WEBFISH_APP_NAME, homeserver: ${WEBFISH_HOMESERVER:-none}, app id: $WEBFISH_ANDROID_APP_ID)"
