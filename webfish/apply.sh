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

# 5. Visible strings in every language (webfish/brand-strings.py: the name in its forms, no link to
#    FluffyChat's website; ARB keys such as newMessageInFluffyChat stay).
python3 "$HERE/brand-strings.py" "$WEBFISH_APP_NAME"

# 6. No "Set up crypto identity" screen after login. The Webfish homeserver runs without end-to-end
#    encryption, so the recovery-key step only confuses clients. After login the app goes to the chats.
#    The screen itself stays reachable from the settings. Set WEBFISH_KEY_SETUP_AFTER_LOGIN=1 to keep it.
#    Someone who came from the invite screen ("Go to sign in") goes back to it instead, with the code
#    still there (webfish/overlay/lib/utils/webfish_invite.dart).
AFTER_LOGIN=/rooms
[ "$WEBFISH_KEY_SETUP_AFTER_LOGIN" = "1" ] && AFTER_LOGIN=/backup
for f in lib/pages/login/login.dart lib/widgets/matrix.dart \
         lib/utils/sign_in_flows/check_homeserver.dart lib/pages/intro/intro_page_presenter.dart; do
  grep -q "go('/backup')" "$f" || { echo "webfish/apply.sh: no go('/backup') in $f any more; check the login flow" >&2; exit 1; }
  sed -i "s|go('/backup')|go(webfishAfterSignIn('$AFTER_LOGIN'))|" "$f"
  sed -i "0,/^import 'package:/s||import 'package:fluffychat/utils/webfish_invite.dart';\n&|" "$f"
  grep -q "^import 'package:fluffychat/utils/webfish_invite.dart';" "$f" || { echo "webfish/apply.sh: could not add the import to $f" >&2; exit 1; }
done

# 7. Upstream bug (v2.11.6) with a preset homeserver: "Add account" ends on "no routes for location
#    /rooms/settings/login". The login route is built by dropping the last path segment unless it is
#    "home"; that is only right on the server picker (sign_in / sign_up). Drop it only there.
sub lib/utils/sign_in_flows/check_homeserver.dart \
  "s/if (pathSegments.last != 'home') pathSegments.removeLast();/if (pathSegments.last == 'sign_in' \\|\\| pathSegments.last == 'sign_up') {pathSegments.removeLast();}/" \
  "pathSegments.last == 'sign_up') {pathSegments.removeLast();}"

# 8. Invites by code and QR code: the page webfish/overlay/lib/pages/join/join_page.dart (copied in
#    step 1) gets its routes, a button on the first screen, and, when the app has its own server,
#    an Android App Link so https://<chat host>/join/<code> opens the app. The pieces are in
#    webfish/patches/; each anchor line must still exist upstream.
# ins <file> <sed address of the anchor line> <patch file> <text that must be in the file afterwards>
ins() {
  sed -i "$2 r $HERE/patches/$3" "$1"
  grep -qF -- "$4" "$1" || { echo "webfish/apply.sh: could not patch $1 with $3 (anchor gone?)" >&2; exit 1; }
}
R=lib/config/routes.dart
sub $R "s|^import 'package:fluffychat/pages/login/login.dart';|import 'package:fluffychat/pages/join/join_page.dart';\n&|" "pages/join/join_page.dart"
ins $R "/static final List<RouteBase> routes = \[/" join-routes.dart.txt "path: '/join/:code'"
# in front of the router's other redirects
A=lib/widgets/fluffy_chat_app.dart
ins $A "/^    redirect: (context, state) {\$/" join-redirect.dart.txt "pathSegments.first == 'join'"
# under the "Sign in" button: the anchor is its child line, the patch goes after the closing line
I=lib/pages/intro/intro_page.dart
sed -i "/child: Text(L10n.of(context).signIn),/{n;r $HERE/patches/join-intro-button.dart.txt
}" $I
grep -qF "context.go('/join')" $I || { echo "webfish/apply.sh: could not add the code button to $I" >&2; exit 1; }
# the button's text comes from the invite page (Dutch, or English on an English device)
sub $I "s|^import 'package:fluffychat/pages/intro/flows/restore_backup_flow.dart';|import 'package:fluffychat/pages/join/join_page.dart';\n&|" "pages/join/join_page.dart"
JOIN_HOST="${WEBFISH_JOIN_HOST:-$WEBFISH_HOMESERVER}"
if [ -n "$WEBFISH_JOIN_HOST" ] && [ "$WEBFISH_JOIN_HOST" != "$WEBFISH_HOMESERVER" ]; then
  # the invite screen must know this host too: it accepts links to it and asks it about the code
  case "$WEBFISH_JOIN_HOST" in
    *[!A-Za-z0-9.-]*) echo "webfish/apply.sh: WEBFISH_JOIN_HOST must be a bare host name (got: $WEBFISH_JOIN_HOST)" >&2; exit 1 ;;
  esac
  sub lib/pages/join/join_page.dart "s|static const _joinHost = '';|static const _joinHost = '$WEBFISH_JOIN_HOST';|" "static const _joinHost = '$WEBFISH_JOIN_HOST';"
fi
if [ -n "$JOIN_HOST" ]; then
  M=android/app/src/main/AndroidManifest.xml
  sed "s|@JOIN_HOST@|$(esc "$JOIN_HOST")|g" "$HERE/patches/join-intent-filter.xml.txt" > /tmp/webfish-join-filter.xml
  # the anchor line is inside the main activity; the filter goes in front of it
  LINE=$(grep -n -m1 -F '<!-- App can open on notification action -->' $M | cut -d: -f1)
  [ -n "$LINE" ] || { echo "webfish/apply.sh: no anchor for the invite link filter in $M" >&2; exit 1; }
  sed -i "$((LINE - 1)) r /tmp/webfish-join-filter.xml" $M
  grep -qF "android:host=\"$JOIN_HOST\" android:pathPrefix=\"/join\"" $M || { echo "webfish/apply.sh: could not add the invite link filter to $M" >&2; exit 1; }
fi
# The link that opened the app (Android hands it over as a VIEW intent) is not something to share:
# without this, the chat list offers the invite link in its "Share" screen right after the login.
C=lib/pages/chat_list/chat_list.dart
sub $C "s#^\\( *\\)Uri.tryParse(file.path)?.scheme == 'matrix',\$#\\1Uri.tryParse(file.path)?.scheme == 'matrix' ||\\n\\1(file.type == SharedMediaType.url \\&\\& Uri.tryParse(file.path)?.pathSegments.firstOrNull == 'join'),#" "pathSegments.firstOrNull == 'join'"

# 9. The web version: keep the page an address asks for, such as an invite link (/#/join/<code>).
#    Upstream's start-up "sanitizes" the part after # for its OIDC sign-in, but its test is always true
#    (that part starts with "#", never with "/"), so every address was sent to the start page.
sub lib/main.dart "s|if (hash.isNotEmpty \&\& !hash.startsWith('/')) {|if (hash.isNotEmpty \&\& !hash.startsWith('#/')) {|" "!hash.startsWith('#/')"

# 9b. A refused sign-in is explained in the person's language (Dutch, or English on an English
#     device) instead of with the server's English sentence ("Invalid username or password").
sub lib/pages/login/login.dart "s|setState(() => passwordError = exception.errorMessage);|setState(() => passwordError = webfishLoginError(exception));|" "passwordError = webfishLoginError(exception)"
sub lib/pages/login/login.dart "s|^import 'package:fluffychat/l10n/l10n.dart';|&\nimport 'package:fluffychat/pages/join/join_page.dart';|" "pages/join/join_page.dart"

# 10. "Password forgotten" opens the chat server's own page (WEBFISH_FORGOT_PASSWORD_PATH on the
#     homeserver's host) instead of the Matrix e-mail flow, which this server does not offer.
if [ -n "$WEBFISH_FORGOT_PASSWORD_PATH" ]; then
  L=lib/pages/login/login.dart
  sed "s|@FORGOT_PATH@|$(esc "$WEBFISH_FORGOT_PASSWORD_PATH")|g" "$HERE/patches/forgot-password.dart.txt" > /tmp/webfish-forgot.dart
  sub $L "s|^import 'package:matrix/matrix.dart';|&\nimport 'package:url_launcher/url_launcher.dart';|" "package:url_launcher/url_launcher.dart"
  sed -i "/^  Future<void> passwordForgotten() async {\$/ r /tmp/webfish-forgot.dart" $L
  grep -qF "webfishServer.replace(path: '$WEBFISH_FORGOT_PASSWORD_PATH')" $L || { echo "webfish/apply.sh: could not patch $L" >&2; exit 1; }
fi

# 11. Essentials only: clients do not know (or need to know) that this is Matrix. Takes away words and
#     entries that only make sense when you do. Set WEBFISH_ESSENTIALS_ONLY=0 to keep upstream's screens.
# at <file> <text>: the line number of the text, which must be there exactly once
at() {
  n=$(grep -n -F -- "$2" "$1" | cut -d: -f1)
  [ "$(echo "$n" | wc -w)" = 1 ] || { echo "webfish/apply.sh: expected once in $1: $2" >&2; return 1; }
  echo "$n"
}
# first_is <file> <line number> <text>: that line must hold the text (the block still looks as expected)
first_is() {
  sed -n "$2p" "$1" | grep -qF -- "$3" || { echo "webfish/apply.sh: $1 line $2 is not '$3' any more" >&2; exit 1; }
}
# cut <file> <text> <lines before> <lines after> <text on the first line>: remove that block
cut_block() {
  n=$(at "$1" "$2"); first_is "$1" $((n - $3)) "$5"
  sed -i "$((n - $3)),$((n + $4))d" "$1"
}
# hide <file> <text> <lines before> <text on the first line>: the widget that starts there is left out
hide() {
  n=$(at "$1" "$2"); first_is "$1" $((n - $3)) "$4"
  sed -i "$((n - $3))s|^\( *\)|\1if (false) /* webfish: essentials only */ |" "$1"
}
if [ "$WEBFISH_ESSENTIALS_ONLY" = "1" ]; then
  # the message box says "Write a message…", not "Unencrypted message"
  sub lib/pages/chat/chat_input_row.dart \
    "s/L10n.of(context).encryptedMessage/L10n.of(context).writeAMessage/; s/L10n.of(context).unencryptedMessage/L10n.of(context).writeAMessage/" \
    ": L10n.of(context).writeAMessage,"
  # first screen: no "Secure [matrix] Communication" line
  cut_block lib/pages/intro/intro_page.dart "L10n.of(context).appSubtitle," 1 3 "Text("
  # under the sign-in screens: only the privacy link (no upstream website, help or about)
  F=lib/widgets/layouts/login_scaffold.dart
  cut_block $F "onPressed: () => launchUrlString(AppSettings.website.value)," 1 2 "TextButton("
  cut_block $F "onPressed: () => launchUrlString(AppConfig.supportUrl)," 1 2 "TextButton("
  cut_block $F "child: Text(L10n.of(context).about, style: shadowTextStyle)," 2 1 "TextButton("
  # sign-in: "Login" and an e-mail address, not "Log in to <server>" and a Matrix ID
  V=lib/pages/login/login_view.dart
  sub $V "s/L10n.of(context).logInTo(homeserver)/L10n.of(context).login/" ": L10n.of(context).login;"
  sub $V "/hintText: '@username:domain',/d; s/labelText: L10n.of(context).matrixId,/labelText: L10n.of(context).webfishEmail,/" "L10n.of(context).webfishEmail,"
  sed -i '1a\    "webfishEmail": "Email address",' lib/l10n/intl_en.arb
  sed -i '1a\    "webfishEmail": "E-mailadres",' lib/l10n/intl_nl.arb
  # chat list: "Search", not "Search for #chats, @users..."
  sub lib/pages/chat_list/chat_list_header.dart "s/L10n.of(context).searchChatsRooms/L10n.of(context).search/" "? L10n.of(context).search"
  # no "one of your devices is not verified" bar: there is nothing to verify without encryption
  sub lib/pages/chat_list/chat_list.dart \
    "s|(device) => !device.verified \&\& !device.blocked,|(device) => false, // webfish: essentials only|" "(device) => false, // webfish"
  # no "push notifications not available" dialog with a technical error at start-up
  sub lib/widgets/matrix.dart \
    "s|^\( *\)onFcmError: (errorMsg, {Uri? link}) async {\$|&\n\1  if (errorMsg.isNotEmpty) return; // webfish: essentials only|" "if (errorMsg.isNotEmpty) return; // webfish"
  # settings: no chat backup (recovery key), device list or server details
  S=lib/pages/settings/settings_view.dart
  hide $S "title: Text(L10n.of(context).chatBackup)," 4 "SwitchListTile.adaptive("
  hide $S "title: Text(L10n.of(context).devices)," 2 "ListTile("
  hide $S "L10n.of(context).aboutHomeserver(" 3 "ListTile("
  # chat list: the All / Unread / Groups / Messages filters only from four chats on, and no side
  # rail (spaces and its "+" for a new one): a space is a company here, shown above the chats (step 12)
  sub lib/pages/chat_list/chat_list_body.dart \
    "s/if (client.rooms.isNotEmpty \&\& !controller.isSearchMode)/if (client.rooms.length > 3 \&\& !controller.isSearchMode)/" \
    "if (client.rooms.length > 3 && !controller.isSearchMode)"
  W=lib/pages/chat_list/chat_list_view.dart
  sub $W "s/FluffyThemes.isColumnMode(context) ||\$/false \&\& FluffyThemes.isColumnMode(context) || \/\/ webfish: no side rail/" \
    "false && FluffyThemes.isColumnMode(context) || // webfish: no side rail"
  sub $W "s/^\( *\)AppSettings.displayNavigationRail.value)\$/\1false) \/\/ webfish: no side rail/" "false) // webfish: no side rail"
  [ "$(grep -c 'webfish: no side rail' $W)" = 4 ] || { echo "webfish/apply.sh: expected four places for the side rail in $W" >&2; exit 1; }
  # and on a phone no menu icon that opens it: the search icon, as for someone in no space
  sub lib/pages/chat_list/chat_list_header.dart "s/^\( *\): isColumnMode ||\$/\1: true || isColumnMode || \/\/ webfish: no side rail/" ": true || isColumnMode || // webfish: no side rail"
  # the menu behind your own picture: only Settings and your name (no new group, status, invite,
  # archive, or a second account; the "Support" entry goes in every mode, step 15)
  U=lib/pages/chat_list/client_chooser_button.dart
  for a in newGroup setStatus invite archive addAccount; do
    hide $U "value: SettingsAction.$a," 1 "PopupMenuItem("
  done
  # a chat's menu: details and search (no encryption screen, no "Leave": a client who leaves by
  # accident loses the chat and needs a new invite)
  P=lib/widgets/chat_settings_popup_menu.dart
  hide $P "value: ChatPopupMenuActions.encryption," 1 "PopupMenuItem<ChatPopupMenuActions>("
  hide $P "value: ChatPopupMenuActions.leave," 1 "PopupMenuItem<ChatPopupMenuActions>("
  # the "+" next to the message box: photo, video, file (and camera, location on a phone); no poll
  B=lib/pages/chat/chat_input_row.dart
  hide $B "value: AddPopupMenuActions.poll," -13 "PopupMenuDivider(),"
  hide $B "value: AddPopupMenuActions.poll," 1 "PopupMenuItem("
  # in a chat: no lines about who was invited or joined, or who changed the room's settings
  sub lib/utils/matrix_sdk_extensions/filtered_timeline_extension.dart \
    "s/^\( *\){PollEventContent.responseType}.contains(type) ||\$/\1const {'m.room.member', 'm.room.create', 'm.room.power_levels', 'm.room.join_rules', 'm.room.history_visibility', 'm.room.guest_access', 'm.room.name', 'm.room.topic', 'm.room.avatar', 'm.room.canonical_alias', 'm.room.server_acl'}.contains(type) || \/\/ webfish: essentials only\n&/" \
    "'m.room.server_acl'}.contains(type) ||"
  # settings: no Matrix address (@name:server) under your name
  hide $S "onPressed: () => FluffyShare.share(mxid, context)," 1 "TextButton("
  # first screen: no three-dot menu (restore a backup file, about); privacy stays below the card
  hide lib/pages/intro/intro_page.dart "useRootNavigator: true," 1 "PopupMenuButton("
  # settings > security: no key sharing, no public keys, no "export session and wipe device", and no
  # "delete account" (an account is removed by the company, so its register stays right)
  Y=lib/pages/settings_security/settings_security_view.dart
  hide $Y "L10n.of(context).shareKeysWith," 3 "Divider("
  hide $Y "L10n.of(context).shareKeysWith," 2 "ListTile("
  hide $Y "child: DropdownButton<ShareKeysWith>(" 6 "ListTile("
  hide $Y "title: Text(L10n.of(context).yourPublicKey)," 1 "ListTile("
  hide $Y "title: Text(L10n.of(context).deviceIdentityKey)," 1 "ListTile("
  hide $Y "L10n.of(context).dehydrate," 4 "ListTile("
  hide $Y "L10n.of(context).deleteAccount," 4 "ListTile("
  # settings > chat: no "hide rooms that are in a space", no custom emoji packs
  H=lib/pages/settings_chat/settings_chat_view.dart
  hide $H "title: L10n.of(context).hideRoomsInSpaces," 1 "SettingsSwitchListTile.adaptive("
  hide $H "L10n.of(context).customEmojisAndStickers," 3 "Divider("
  hide $H "L10n.of(context).customEmojisAndStickers," 2 "ListTile("
  hide $H "title: Text(L10n.of(context).customEmojisAndStickers)," 1 "ListTile("
  # the "something went wrong" dialog: no "report" (it opens FluffyChat's issue tracker), and a text
  # that does not ask for it
  hide lib/utils/error_reporter.dart "final existingIssueUrl = stackTrace == null" 2 "AdaptiveDialogAction("
  sub lib/l10n/intl_en.arb 's|^\( *"reportErrorDescription": \)".*",$|\1"Something went wrong. Please try again in a moment.",|' '"reportErrorDescription": "Something went wrong. Please try again in a moment.",'
  sub lib/l10n/intl_nl.arb 's|^\( *"reportErrorDescription": \)".*",$|\1"Er ging iets mis. Probeer het zo nog eens.",|' '"reportErrorDescription": "Er ging iets mis. Probeer het zo nog eens.",'
  # logging out: no warning about a chat backup and encrypted messages (there are none to lose)
  sub lib/l10n/intl_en.arb 's|^\( *"noBackupWarning": \)".*",$|\1"You can sign in again with your email address and password.",|' '"noBackupWarning": "You can sign in again with your email address and password.",'
  sub lib/l10n/intl_nl.arb 's|^\( *"noBackupWarning": \)".*",$|\1"Je kunt daarna weer inloggen met je e-mailadres en wachtwoord.",|' '"noBackupWarning": "Je kunt daarna weer inloggen met je e-mailadres en wachtwoord.",'
  # settings > security: no "share crash reports with the developers" (they would go to FluffyChat's)
  hide $Y "title: L10n.of(context).shareCrashReports," 1 "SettingsSwitchListTile.adaptive("
  # first screen: the welcome line in English on an English device (WEBFISH_WELCOME_TEXT_EN)
  if [ -n "$WEBFISH_WELCOME_TEXT_EN" ]; then
    sub lib/pages/intro/intro_page.dart "s|^\( *\)welcomeText ?? L10n.of(context).appDescription,\$|\1webfishText(welcomeText ?? L10n.of(context).appDescription, '$(esc "$WEBFISH_WELCOME_TEXT_EN")'),|" "webfishText(welcomeText ?? L10n.of(context).appDescription,"
  fi
  # chat list: no "New chat" button. Chats are made by the company (the chat server); upstream's screen
  # behind it shows the Matrix ID, an invite link and "Create group"
  sub $W "s|^\( *\)!controller.isSearchMode \&\&\$|\1false \&\& // webfish: essentials only, no New chat\n&|" "false && // webfish: essentials only, no New chat"
  # search: no "Public chats" and "Public spaces" (the server has none), and no button with the
  # server's name to search another server; people and the person's own chats stay
  B=lib/pages/chat_list/chat_list_body.dart
  hide $B "title: L10n.of(context).publicRooms," 1 "SearchTitle("
  hide $B "title: L10n.of(context).publicSpaces," 1 "SearchTitle("
  sub $B "s|^\( *\)PublicRoomsHorizontalList(publicRooms: publicRooms),\$|\1if (false) /* webfish: essentials only */ PublicRoomsHorizontalList(publicRooms: publicRooms),|" "if (false) /* webfish: essentials only */ PublicRoomsHorizontalList(publicRooms: publicRooms),"
  sub $B "s|^\( *\)PublicRoomsHorizontalList(publicRooms: publicSpaces),\$|\1if (false) /* webfish: essentials only */ PublicRoomsHorizontalList(publicRooms: publicSpaces),|" "if (false) /* webfish: essentials only */ PublicRoomsHorizontalList(publicRooms: publicSpaces),"
  sub lib/pages/chat_list/chat_list_header.dart "s|^\( *\)suffixIcon: controller.isSearchMode \&\& globalSearch\$|\1suffixIcon: false \&\& controller.isSearchMode \&\& globalSearch // webfish: essentials only|" "suffixIcon: false && controller.isSearchMode && globalSearch // webfish: essentials only"
fi

# 12. The company above the chats: its logo, name, free text and website
#     (webfish/overlay/lib/widgets/company_card.dart, copied in by step 1). The chat server writes the
#     company's details into each chat as a state event of its own, which the app must be told to keep.
#     Someone in several companies first chooses one from a grid.
B=lib/pages/chat_list/chat_list_body.dart
sub $B "s|^import 'package:fluffychat/widgets/avatar.dart';|&\nimport 'package:fluffychat/widgets/company_card.dart';|" "widgets/company_card.dart"
sub $B "s|^\( *\)ChatListHeader(controller: controller),\$|&\n\1if (!controller.isSearchMode)\n\1  SliverToBoxAdapter(\n\1    // not const: built again when the rooms arrive\n\1    child: CompanyCard(\n\1      chosen: controller.activeSpaceId,\n\1      onChoose: controller.setActiveSpace,\n\1      onBack: controller.clearActiveSpace,\n\1    ),\n\1  ),|" \
  "chosen: controller.activeSpaceId,"
# someone in several companies chooses one from a grid: that choice is the chat list's "active
# space". Upstream's own page for a space (its rooms from the server, join buttons, space settings)
# is not used; the chat list shows the chosen company's card and chats instead.
sub $B "s|^\( *\)if (activeSpace != null) {\$|\1if (false \&\& activeSpace != null) { // webfish: a company is a page of our own|" "webfish: a company is a page of our own"
# choosing a company works with its id, which is not a room this person is in
sub lib/pages/chat_list/chat_list.dart "s|getRoomById(spaceId)!.postLoad();|getRoomById(spaceId)?.postLoad(); // webfish: a company id|" "getRoomById(spaceId)?.postLoad(); // webfish: a company id"
# one picture per chat: not the space's picture behind the chat's own
sub $B "s|^\( *\)space: space,\$|\1space: null, // webfish: one picture per chat|" "space: null, // webfish: one picture per chat"
# on the grid an empty list of other chats is normal: no "no more chats found" picture; and the
# filter chips count the chats on screen, not the companies
sub $B "s|^\( *\)rooms.isEmpty \&\&\$|& !CompanyCard.onGrid(client, controller.activeSpaceId) \&\&|" "!CompanyCard.onGrid(client, controller.activeSpaceId) &&"
if grep -q "if (client.rooms.length > 3 && !controller.isSearchMode)" $B; then
  sub $B "s|if (client.rooms.length > 3 \&\& !controller.isSearchMode)|if (client.rooms.where((r) => CompanyCard.shows(r, client, controller.activeSpaceId)).length > 3 \&\& !controller.isSearchMode)|" "CompanyCard.shows(r, client, controller.activeSpaceId)).length > 3"
fi
sub lib/utils/client_manager.dart "s|^\( *\)MatrixRtcCallMember.eventType,\$|&\n\1// The company's free text and contact details (webfish)\n\1'm.room.topic',\n\1'systems.ctx.company',|" "'systems.ctx.company',"
# the company is the card, not also a row between the chats; with several companies only the
# chosen one's chats (on the grid: the chats that belong to none)
sub $B "s|^\( *\)final rooms = controller.filteredRooms\$|&\n\1    .where((room) => CompanyCard.shows(room, client, controller.activeSpaceId, searching: controller.isSearchMode)) // webfish|" "CompanyCard.shows(room, client, controller.activeSpaceId, searching: controller.isSearchMode)"

# 13. A chat's title depends on who looks: someone of the client sees the company's name, the
#     company's staff see the client's name, and a subject goes before both
#     (webfish/overlay/lib/utils/webfish_title.dart). Everywhere the app shows a room's name.
for f in $(grep -rl --include='*.dart' 'getLocalizedDisplayname(' lib | grep -v 'lib/utils/webfish_title.dart'); do
  sed -i "s/getLocalizedDisplayname(/webfishTitle(/g; 1i import 'package:fluffychat/utils/webfish_title.dart';" "$f"
done
# ... except the box to rename a chat: it shows and writes the chat's real name, never a viewer's title
D=lib/pages/chat_details/chat_details.dart
sub $D "s|initialText: room.webfishTitle(MatrixLocals(l10n)),|initialText: room.getLocalizedDisplayname(MatrixLocals(l10n)),|" "initialText: room.getLocalizedDisplayname(MatrixLocals(l10n)),"
if ! grep -q 'webfishTitle(' $D; then sed -i "1{/webfish_title.dart/d}" $D; fi
grep -q 'webfishTitle(' lib/pages/chat_list/chat_list_item.dart || { echo "webfish/apply.sh: could not patch the chat titles" >&2; exit 1; }

# 15. No FluffyChat promotion, in any mode: no "update installed, thanks to your support" dialog (with its
#     banner picture, donation link and FluffyChat's changelog), no "Support FluffyChat" menu entry,
#     and no link to FluffyChat's website, help, tutorials or issue tracker. The licence notice and the
#     attribution to FluffyChat stay (the About dialog, below). webfish/check-branding.sh keeps it so.
# the update dialog and the Windows update check: webfish/overlay/lib/utils/show_update_snackbar.dart
# (copied over upstream's by step 1) does nothing; the pictures only it used go too
rm -f assets/logo/img/banner.png assets/logo/img/mascot.png assets/logo/mini/banner.png assets/logo/mini/mascot.png
# the donation entry in the menu behind your own picture
hide lib/pages/chat_list/client_chooser_button.dart "value: SettingsAction.support," 1 "PopupMenuItem("
sub lib/pages/chat_list/client_chooser_button.dart "s|'https://ko-fi.com/post/[^']*'|'$(esc "$WEBFISH_WEBSITE_URL")'|" "'$WEBFISH_WEBSITE_URL'"
# links: the product's website instead of fluffychat.im, ko-fi.com and FluffyChat's issue tracker
SITE="$(esc "$WEBFISH_WEBSITE_URL")"
SRC_PATH="${WEBFISH_SOURCE_URL#https://github.com/}"
C=lib/config/app_config.dart
sed -i "s|'https://ko-fi.com/[^']*'|'$SITE'|; s|'https://fluffychat.im/changelog/'|'$SITE'|; s|'https://github.com/krille-chan/fluffychat/issues'|'$SITE'|; s|repos/krille-chan/fluffychat/releases|repos/$SRC_PATH/releases|" $C
sub $C "/static final Uri newIssueUrl = Uri(/,/^  );/c\\  static final Uri newIssueUrl = Uri.parse('$SITE');" "newIssueUrl = Uri.parse('$WEBFISH_WEBSITE_URL');"
! grep -qE "ko-fi|fluffychat.im|krille-chan/fluffychat/(issues|releases)" $C || { echo "webfish/apply.sh: an upstream link is left in $C" >&2; exit 1; }
K=lib/config/setting_keys.dart
sub $K "s|'https://fluffychat.im/assets/favicon.png'|'$(esc "$WEBFISH_LOGO_URL")'|" "'$WEBFISH_LOGO_URL'"
sub $K "s|'https://fluffychat.im/privacy'|'$(esc "$WEBFISH_PRIVACY_URL")'|" "'$WEBFISH_PRIVACY_URL'"
sub $K "s|'https://fluffychat.im/tos'|'$SITE'|; s|'chat.fluffy.website_url', 'https://fluffychat.im'|'chat.fluffy.website_url', '$SITE'|" "'chat.fluffy.website_url', '$WEBFISH_WEBSITE_URL'"
# names the user can see: the Android "loading messages" notification, the file names of an exported
# backup and of a saved recovery key, the issue search of the error dialog (no 'report' dialog is
# shown with the essentials, but without them it must not search FluffyChat's tracker)
sub lib/utils/start_push_foreground_service.dart "s|notificationTitle: 'FluffyChat',|notificationTitle: '$NAME',|" "notificationTitle: '$WEBFISH_APP_NAME',"
sub lib/utils/ogg_opus_remuxer.dart "s|String vendor = 'FluffyChat'|String vendor = '$NAME'|" "String vendor = '$WEBFISH_APP_NAME'"
sub lib/utils/error_reporter.dart "s|repo:krille-chan/fluffychat+|repo:$SRC_PATH+|" "repo:$SRC_PATH+"
sub lib/widgets/matrix.dart "s|'fluffychat-export-|'export-|" "'export-\${DateFormat"
sub lib/pages/bootstrap/view_model/bootstrap_view_model.dart "s|'FluffyChat-Recovery-Key-|'Recovery-Key-|" "'Recovery-Key-"
# About: the attribution FluffyChat's licence asks for, next to our source-code link (step 2)
sub lib/utils/platform_infos.dart \
  "s|^\( *\)applicationName: AppSettings.applicationName.value,\$|\1applicationLegalese: 'Based on FluffyChat, © 2019-Present Christian Kußowski and contributors. Licensed under the GNU AGPL-3.0-or-later.', // webfish: attribution\n&|" \
  "// webfish: attribution"

# 14. The app's own version: webfish/VERSION, for every platform (the iPhone app, the Android app
#     and the web version all read pubspec.yaml). The build number after the + stays as it is; a
#     build sets its own with --build-number.
VERSION="$(tr -d '[:space:]' < "$HERE/VERSION")"
case "$VERSION" in
  *[!0-9.]*|.*|*.|*..*|*.*.*.*) VERSION_OK=0 ;;
  *.*.*) VERSION_OK=1 ;;
  *) VERSION_OK=0 ;;
esac
[ "$VERSION_OK" = 1 ] || { echo "webfish/apply.sh: webfish/VERSION must look like 1.2.3 (got: $VERSION)" >&2; exit 1; }
sub pubspec.yaml "s|^version: [^+]*+|version: $VERSION+|" "version: $VERSION+"

echo "webfish/apply.sh: applied ($WEBFISH_APP_NAME $VERSION, homeserver: ${WEBFISH_HOMESERVER:-none}, app id: $WEBFISH_ANDROID_APP_ID)"
