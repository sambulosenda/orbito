#!/usr/bin/env bash
# Builds Bezelcut for people to download: signed with a Developer ID, checked by Apple's notary
# service, and packed in a disk image (build/Bezelcut-<version>.dmg).
#
#   ./scripts/release.sh               the whole of it
#   NOTARIZE=0 ./scripts/release.sh    stop once it is signed (to look at the signature locally)
#   VERSION=0.2.0 ./scripts/release.sh the version people see (default: the one in bundle-app.sh)
#
# It needs two things on this Mac:
# - A "Developer ID Application" certificate in the keychain. SIGN_IDENTITY names one when there
#   are several.
# - Credentials for the notary service, stored once in the keychain under a profile name:
#       xcrun notarytool store-credentials orbito-notary \
#           --apple-id <your Apple ID> --team-id <your team> --password <an app-specific password>
#   (NOTARY_PROFILE names a different profile.)
#
# The notary service is an automated check for malicious code and for a proper signature. It is
# not App Review: nobody looks at what the app does or how it looks.
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$REPO_ROOT/build/Bezelcut.app"
PROFILE="${NOTARY_PROFILE:-orbito-notary}"

IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/ { print $2; exit }')}"
if [ -z "$IDENTITY" ]; then
    echo "No Developer ID Application certificate in the keychain (Xcode > Settings > Accounts > Manage Certificates)." >&2
    exit 1
fi
# Before the long build, not after it.
if [ "${NOTARIZE:-1}" != 0 ] && ! xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1; then
    echo "No working notary credentials under the profile \"$PROFILE\". Store them once with:" >&2
    echo "    xcrun notarytool store-credentials $PROFILE --apple-id <your Apple ID> --team-id <your team> --password <an app-specific password>" >&2
    echo "or run with NOTARIZE=0 to stop once the app is signed." >&2
    exit 1
fi

# The empty window's Try Sample opens samples/sample.mp4, which isn't in git (samples/ is ignored):
# built without it, a release has no Try Sample, as 1.0 had none. ALLOW_NO_SAMPLE=1 builds anyway.
if [ ! -f "$REPO_ROOT/samples/sample.mp4" ] && [ "${ALLOW_NO_SAMPLE:-0}" != 1 ]; then
    echo "samples/sample.mp4 is missing, so this release would have no Try Sample. Copy it in (it isn't in git), or set ALLOW_NO_SAMPLE=1." >&2
    exit 1
fi

"$REPO_ROOT/scripts/bundle-app.sh"

# The hardened runtime and a timestamp from Apple are both conditions of notarisation. The app is
# one executable with the Rust core linked in, plus Sparkle. Of what the hardened runtime
# withholds it asks only for the camera and microphone (app/Resources/Orbito.entitlements): an
# iPhone recorded over a cable is a camera to macOS, and its sound a microphone.
# Inside out, never --deep (Sparkle's guide): its helpers, its framework, then the app.
F="$APP/Contents/Frameworks/Sparkle.framework"
if [ -d "$F" ]; then
    for part in "$F/Versions/B/Autoupdate" "$F/Versions/B/Updater.app" "$F"; do
        codesign --force --options runtime --timestamp --sign "$IDENTITY" "$part"
    done
fi
# The agent tools' server (bezelcut-mcp; orbito-mcp, its old name, is a link to it) is a second
# executable beside the app's: signing the app doesn't sign it, and the notary service turns the
# whole app down if it isn't.
if [ -f "$APP/Contents/MacOS/bezelcut-mcp" ]; then
    codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP/Contents/MacOS/bezelcut-mcp"
fi
# duo-pose (what folds an iPhone Duo simulator) is a program too, though one for the simulator.
if [ -f "$APP/Contents/Resources/duo-pose" ]; then
    codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP/Contents/Resources/duo-pose"
fi
codesign --force --options runtime --timestamp --entitlements "$REPO_ROOT/app/Resources/Orbito.entitlements" --sign "$IDENTITY" "$APP"
codesign --verify --strict --verbose=2 "$APP"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
echo "==> signed $APP ($VERSION) as $IDENTITY"
if [ "${NOTARIZE:-1}" = 0 ]; then
    echo "==> not notarised (NOTARIZE=0): Gatekeeper will refuse this copy on another Mac"
    exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# Sends a file to the notary service and waits. If Apple doesn't accept it, its reasons are
# printed and the script stops.
notarise() {
    local out id
    out="$(xcrun notarytool submit "$1" --keychain-profile "$PROFILE" --wait 2>&1 | tee /dev/stderr)"
    if ! grep -q "status: Accepted" <<<"$out"; then
        id="$(awk '$1 == "id:" { print $2; exit }' <<<"$out")"
        if [ -n "$id" ]; then
            xcrun notarytool log "$id" --keychain-profile "$PROFILE" "$WORK/notary-log.json" >/dev/null 2>&1 && cat "$WORK/notary-log.json" >&2
        fi
        echo "Apple's notary service didn't accept $(basename "$1")." >&2
        exit 1
    fi
}

# The app first: with its ticket stapled on, it opens on a Mac that can't reach Apple to ask.
ditto -c -k --keepParent "$APP" "$WORK/Bezelcut.zip"
notarise "$WORK/Bezelcut.zip"
xcrun stapler staple "$APP"

# Then the disk image it is downloaded in, with the usual shortcut to drag it onto.
DMG="$REPO_ROOT/build/Bezelcut-$VERSION.dmg"
mkdir "$WORK/Bezelcut"
cp -R "$APP" "$WORK/Bezelcut/"
ln -s /Applications "$WORK/Bezelcut/Applications"
# LZMA (ULMO, macOS 10.15+): a third smaller to download than the zlib image (UDZO), 19 MiB
# against 27.7 with Apple's device models bundled. The site serves disk images from an R2
# bucket (scripts/deploy-site.sh), so their size has no limit there.
hdiutil create -volname "Bezelcut" -srcfolder "$WORK/Bezelcut" -ov -format ULMO "$DMG" >/dev/null
codesign --force --timestamp --sign "$IDENTITY" "$DMG"
notarise "$DMG"
xcrun stapler staple "$DMG"

# What Gatekeeper will say on someone else's Mac.
spctl --assess --type execute --verbose=2 "$APP"
spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
# Where scripts/deploy-site.sh takes releases from, for the download and the update feed.
mkdir -p "$REPO_ROOT/build/releases"
cp "$DMG" "$REPO_ROOT/build/releases/"
echo "==> $DMG (publish it with scripts/deploy-site.sh)"
