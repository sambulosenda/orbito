#!/usr/bin/env bash
# Builds the copy of Bezelcut that goes to the Mac App Store: sandboxed, signed for distribution,
# in an installer package (build/Bezelcut-<version>.pkg) to upload with Transporter.
#
#   PROFILE=~/Downloads/Orbito_Mac_App_Store.provisionprofile ./scripts/appstore.sh
#   VERSION=0.2.0 PROFILE=… ./scripts/appstore.sh
#
# It needs, from the Apple Developer account:
# - an "Apple Distribution" (or "3rd Party Mac Developer Application") certificate and a
#   "3rd Party Mac Developer Installer" (or "Mac Installer Distribution") certificate in the
#   keychain. APP_IDENTITY and INSTALLER_IDENTITY name them when there are several;
# - the app's identifier (com.sambulosenda.orbito) registered, and a Mac App Store provisioning
#   profile for it, downloaded: PROFILE is its path;
# - the app's record in App Store Connect, which is where the package is uploaded to.
#
# What differs from the copy downloaded directly (scripts/release.sh): this one runs in the
# sandbox (app/Resources/Orbito-AppStore.entitlements). It keeps bookmarks to the files it is
# given, writes to the Orbito folder in Movies unless told otherwise, does not offer to record
# a Simulator, and starts a new recording with a plain device back.
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$REPO_ROOT/build/Bezelcut.app"

identity() { security find-identity -v | awk -F'"' -v want="$1" '$2 ~ want { print $2; exit }'; }
APP_IDENTITY="${APP_IDENTITY:-$(identity '^(Apple Distribution|3rd Party Mac Developer Application):')}"
INSTALLER_IDENTITY="${INSTALLER_IDENTITY:-$(identity '^(3rd Party Mac Developer Installer|Mac Installer Distribution):')}"
missing=0
[ -n "$APP_IDENTITY" ] || { echo "No Apple Distribution certificate in the keychain." >&2; missing=1; }
[ -n "$INSTALLER_IDENTITY" ] || { echo "No Mac Installer Distribution certificate in the keychain." >&2; missing=1; }
[ -f "${PROFILE:-}" ] || { echo "PROFILE isn't the path of a Mac App Store provisioning profile." >&2; missing=1; }
[ "$missing" = 0 ] || { echo "See the top of this script for what it needs." >&2; exit 1; }

# Without Sparkle: the store updates the app itself (see app/Package.swift).
ORBITO_APP_STORE=1 "$REPO_ROOT/scripts/bundle-app.sh"

# The name the copy that goes to the store carries: on its file, under its icon and in its menu
# bar. (As Orbito it was "Orbito Studio", "Orbito" alone being taken there.) Check the name is
# free in App Store Connect before uploading; if not, set it here.
STORE_NAME="Bezelcut"
BUILT="$APP"
APP="$REPO_ROOT/build/store/$STORE_NAME.app"
rm -rf "$REPO_ROOT/build/store"
mkdir -p "$REPO_ROOT/build/store"
cp -R "$BUILT" "$APP"
/usr/libexec/PlistBuddy -c "Set :CFBundleName $STORE_NAME" -c "Set :CFBundleDisplayName $STORE_NAME" "$APP/Contents/Info.plist"

# The team, as the certificate names it: "Apple Distribution: Name (TEAMID)".
TEAM="$(sed -E 's/.*\(([A-Z0-9]+)\)$/\1/' <<<"$APP_IDENTITY")"
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist")"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"

# The store wants the profile inside the app, and the app's entitlements to say whose it is.
cp "$PROFILE" "$APP/Contents/embedded.provisionprofile"
# A profile downloaded with a browser is marked as quarantined, and the mark comes along with
# the copy. The store refuses a package with it on any file (error 91109).
xattr -dr com.apple.quarantine "$APP"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cp "$REPO_ROOT/app/Resources/Orbito-AppStore.entitlements" "$WORK/entitlements.plist"
/usr/libexec/PlistBuddy -c "Add :com.apple.application-identifier string $TEAM.$BUNDLE_ID" "$WORK/entitlements.plist"
/usr/libexec/PlistBuddy -c "Add :com.apple.developer.team-identifier string $TEAM" "$WORK/entitlements.plist"

codesign --force --options runtime --timestamp --entitlements "$WORK/entitlements.plist" --sign "$APP_IDENTITY" "$APP"
codesign --verify --strict --verbose=2 "$APP"

PKG="$REPO_ROOT/build/Bezelcut-$VERSION.pkg"
productbuild --component "$APP" /Applications --sign "$INSTALLER_IDENTITY" "$PKG"
echo "==> $PKG"
echo "Upload it with the Transporter app (free on the Mac App Store), or:"
echo "    xcrun altool --upload-app -f \"$PKG\" -t macos --apiKey <key id> --apiIssuer <issuer id>"
