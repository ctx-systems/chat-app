#!/bin/sh
# Sets the iOS app's name and identifiers in the working tree, before a build.
# Run from the repository root:
#
#   APP_NAME="My Chat" IOS_BUNDLE_ID=org.example.chat ./ios/scripts/configure-app.sh
#
# It changes the working tree only; never commit its result.
#
#   APP_NAME                name under the icon (required)
#   IOS_BUNDLE_ID           bundle ID of the app (required). The share extension becomes
#                           <id>.share, the notification extension <id>.notifications and
#                           the app group they share group.<id>
#   APPLE_TEAM_ID           Apple developer team (optional; needed for a signed build)
#   BUILD_NUMBER            build number of the app and its extensions (optional)
#   IOS_ASSOCIATED_DOMAIN   host whose links open the app (optional)
#   IOS_APP_GROUP           "none" builds without the app group: only to test signing while
#                           the group does not exist yet. Such a build does not start: it
#                           stays on a white screen, because the app's storage is in the group.
set -eu

cd "$(dirname "$0")/../.."

: "${APP_NAME:?APP_NAME is not set}"
: "${IOS_BUNDLE_ID:?IOS_BUNDLE_ID is not set}"
APPLE_TEAM_ID="${APPLE_TEAM_ID:-}"
BUILD_NUMBER="${BUILD_NUMBER:-}"
IOS_ASSOCIATED_DOMAIN="${IOS_ASSOCIATED_DOMAIN:-}"
IOS_APP_GROUP="${IOS_APP_GROUP:-}"

fail() { echo "configure-app.sh: $1" >&2; exit 1; }
matches() { printf '%s' "$1" | grep -Eq "$2"; }

matches "$IOS_BUNDLE_ID" '^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$' || fail "IOS_BUNDLE_ID is not a bundle ID"
[ -z "$APPLE_TEAM_ID" ] || matches "$APPLE_TEAM_ID" '^[A-Z0-9]{10}$' || fail "APPLE_TEAM_ID is not a team ID"
[ -z "$BUILD_NUMBER" ] || matches "$BUILD_NUMBER" '^[0-9]+(\.[0-9]+){0,2}$' || fail "BUILD_NUMBER is not a build number"
[ -z "$IOS_ASSOCIATED_DOMAIN" ] || matches "$IOS_ASSOCIATED_DOMAIN" '^[A-Za-z0-9.-]+$' || fail "IOS_ASSOCIATED_DOMAIN is not a host name"
case "$APP_NAME" in *"
"*) fail "APP_NAME has a line break" ;; esac

export APP_NAME IOS_BUNDLE_ID APPLE_TEAM_ID BUILD_NUMBER IOS_ASSOCIATED_DOMAIN

UPSTREAM_ID=im.fluffychat.app
PROJECT=ios/Runner.xcodeproj/project.pbxproj
SHARE="ios/FluffyChat Share"
NOTIFY="ios/Notification Service Extension"

# has <file> <text>: the text must be in the file, so a change upstream can't silently drop a step
has() { grep -qF -- "$2" "$1" || fail "could not patch $1 (expected: $2)"; }
# gone <file> <text>: the text must not be in the file any more
gone() { ! grep -qF -- "$2" "$1" || fail "still in $1: $2"; }

# 1. Bundle IDs, team and build number of the three targets.
perl -pi -e '
  s/PRODUCT_BUNDLE_IDENTIFIER = "?im\.fluffychat\.app\.FluffyChat-Share"?;/PRODUCT_BUNDLE_IDENTIFIER = "$ENV{IOS_BUNDLE_ID}.share";/;
  s/PRODUCT_BUNDLE_IDENTIFIER = "?im\.fluffychat\.app\.Notification-Service-Extension"?;/PRODUCT_BUNDLE_IDENTIFIER = "$ENV{IOS_BUNDLE_ID}.notifications";/;
  s/PRODUCT_BUNDLE_IDENTIFIER = "?im\.fluffychat\.app"?;/PRODUCT_BUNDLE_IDENTIFIER = "$ENV{IOS_BUNDLE_ID}";/;
  s/DEVELOPMENT_TEAM = "?[A-Z0-9]{10}"?;/DEVELOPMENT_TEAM = $ENV{APPLE_TEAM_ID};/ if $ENV{APPLE_TEAM_ID};
  s/CURRENT_PROJECT_VERSION = [0-9.]+;/CURRENT_PROJECT_VERSION = $ENV{BUILD_NUMBER};/ if $ENV{BUILD_NUMBER};
' "$PROJECT"
has "$PROJECT" "PRODUCT_BUNDLE_IDENTIFIER = \"$IOS_BUNDLE_ID\";"
has "$PROJECT" "PRODUCT_BUNDLE_IDENTIFIER = \"$IOS_BUNDLE_ID.share\";"
has "$PROJECT" "PRODUCT_BUNDLE_IDENTIFIER = \"$IOS_BUNDLE_ID.notifications\";"
[ "$IOS_BUNDLE_ID" = "$UPSTREAM_ID" ] || gone "$PROJECT" "PRODUCT_BUNDLE_IDENTIFIER = $UPSTREAM_ID"
[ -z "$APPLE_TEAM_ID" ] || has "$PROJECT" "DEVELOPMENT_TEAM = $APPLE_TEAM_ID;"
[ -z "$BUILD_NUMBER" ] || has "$PROJECT" "CURRENT_PROJECT_VERSION = $BUILD_NUMBER;"

# 2. The app group: in the entitlements of the three targets, in the notification extension
#    and in the app's own storage code. They must all name the same group.
for f in ios/Runner/Runner.entitlements \
         "$SHARE/FluffyChat Share.entitlements" \
         "$NOTIFY/Notification Service Extension.entitlements" \
         "$NOTIFY/NotificationService.swift" \
         lib/utils/matrix_sdk_extensions/flutter_matrix_dart_sdk_database/builder.dart \
         lib/utils/matrix_sdk_extensions/flutter_matrix_dart_sdk_database/cipher.dart; do
  [ -f "$f" ] || fail "no such file: $f"
  perl -pi -e 's/group\.im\.fluffychat\.app/group.$ENV{IOS_BUNDLE_ID}/g' "$f"
  has "$f" "group.$IOS_BUNDLE_ID"
done
if grep -rlF "group.$UPSTREAM_ID" ios lib >/dev/null 2>&1 && [ "$IOS_BUNDLE_ID" != "$UPSTREAM_ID" ]; then
  fail "the upstream app group is still named in: $(grep -rlF "group.$UPSTREAM_ID" ios lib | tr '\n' ' ')"
fi

if [ "$IOS_APP_GROUP" = "none" ]; then
  for f in ios/Runner/Runner.entitlements \
           "$SHARE/FluffyChat Share.entitlements" \
           "$NOTIFY/Notification Service Extension.entitlements"; do
    perl -0pi -e 's/\s*<key>com\.apple\.security\.application-groups<\/key>\s*<array>.*?<\/array>//s' "$f"
    gone "$f" "application-groups"
  done
  echo "configure-app.sh: WITHOUT the app group (a signing test, not a build to use)"
fi

# 3. The link the share extension uses to hand a file to the app carries the bundle ID.
F=lib/widgets/fluffy_chat_app.dart
perl -pi -e 's/sharemedia-im\.fluffychat\.app/"sharemedia-" . lc($ENV{IOS_BUNDLE_ID})/e' "$F"
has "$F" "sharemedia-$(printf '%s' "$IOS_BUNDLE_ID" | tr '[:upper:]' '[:lower:]')"

# 4. The name: under the icon, in the share sheet and in the permission questions.
perl -pi -e '
  BEGIN { $n = $ENV{APP_NAME}; $n =~ s/&/&amp;/g; $n =~ s/</&lt;/g; $n =~ s/>/&gt;/g; }
  s/\bFluffyChat Share\b/$n/g; s/\bFluffyChat\b/$n/g if /<string>/;
' ios/Runner/Info.plist "$SHARE/Info.plist"
gone ios/Runner/Info.plist ">FluffyChat<"
gone "$SHARE/Info.plist" "FluffyChat Share"

# 5. The host whose links open the app.
if [ -n "$IOS_ASSOCIATED_DOMAIN" ]; then
  F=ios/Runner/Runner.entitlements
  perl -pi -e 's/applinks:example\.com/applinks:$ENV{IOS_ASSOCIATED_DOMAIN}/' "$F"
  has "$F" "applinks:$IOS_ASSOCIATED_DOMAIN"
fi

echo "configure-app.sh: applied (name: $APP_NAME, build: ${BUILD_NUMBER:-unchanged})"
