#!/usr/bin/env bash
# Builds the Rust core and the SwiftUI app, and wraps the app in build/Bezelcut.app
# (ad-hoc signed, runs locally; not notarised: scripts/release.sh makes the one to hand out).
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$REPO_ROOT/build/Bezelcut.app"
# A test copy can go elsewhere under its own bundle id, so it keeps its own settings, recents and
# autosaved documents, and a copy you have open from build/ is left running:
#   ORBITO_APP_PATH=/tmp/qa/Bezelcut.app ORBITO_BUNDLE_ID=com.sambulosenda.orbito.qa scripts/bundle-app.sh
APP="${ORBITO_APP_PATH:-$APP}"
BUNDLE_ID="${ORBITO_BUNDLE_ID:-com.sambulosenda.orbito}"

"$REPO_ROOT/scripts/build-ffi.sh"
# The App Store's build (without Sparkle) has a build folder of its own, and doesn't reuse the
# package description SwiftPM caches: that cache doesn't notice ORBITO_APP_STORE, and would build
# the other copy's app.
if [ "${ORBITO_APP_STORE:-0}" = 1 ]; then
    SWIFT_BUILD=(swift build -c release --scratch-path .build-appstore --manifest-cache none)
else
    SWIFT_BUILD=(swift build -c release)
fi
(cd "$REPO_ROOT/app" && "${SWIFT_BUILD[@]}" --product DemoAnimatorApp)
if [ "${ORBITO_APP_STORE:-0}" != 1 ]; then
    (cd "$REPO_ROOT/app" && "${SWIFT_BUILD[@]}" --product bezelcut-mcp)
fi
BIN="$(cd "$REPO_ROOT/app" && "${SWIFT_BUILD[@]}" --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/DemoAnimatorApp" "$APP/Contents/MacOS/Bezelcut"
if [ "${ORBITO_APP_STORE:-0}" != 1 ] && [ -f "$BIN/bezelcut-mcp" ]; then
    cp "$BIN/bezelcut-mcp" "$APP/Contents/MacOS/bezelcut-mcp"
    # Its name from before the app was renamed (Orbito to Bezelcut), for agents set up with it.
    ln -s bezelcut-mcp "$APP/Contents/MacOS/orbito-mcp"
fi
# Sparkle, the updater of the copy downloaded directly (ORBITO_APP_STORE=1 builds without it:
# see app/Package.swift). The framework goes in Contents/Frameworks, copied with its symlinks.
# Its XPC services are only for sandboxed apps, which this copy isn't: they are left out, which
# Sparkle allows ("Removing XPC Services" in its sandboxing guide), and leaves less to sign.
if [ "${ORBITO_APP_STORE:-0}" = 1 ]; then
    if otool -L "$APP/Contents/MacOS/Bezelcut" | grep -q Sparkle; then
        echo "The App Store build links Sparkle. Remove app/.build and build again." >&2
        exit 1
    fi
else
    SPARKLE="$BIN/Sparkle.framework"
    mkdir -p "$APP/Contents/Frameworks"
    ditto "$SPARKLE" "$APP/Contents/Frameworks/Sparkle.framework"
    rm -rf "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices" "$APP/Contents/Frameworks/Sparkle.framework/XPCServices"
    install_name_tool -add_rpath @executable_path/../Frameworks "$APP/Contents/MacOS/Bezelcut"
fi
# SwiftPM records the deployment target (14.0) as the SDK version. macOS uses that number to
# decide whether an app gets the current design, so without this the app runs in the old look
# (no Liquid Glass). Record the SDK it was really built with; the minimum stays 14.0.
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
xcrun vtool -set-build-version macos 14.0 "$SDK_VERSION" -replace \
    -output "$APP/Contents/MacOS/Bezelcut" "$APP/Contents/MacOS/Bezelcut"
# Device models are never bundled: the downloaded ones in samples/models are licensed for testing
# only, and the app's own phone is generated in code. To try a model locally, copy its .glb into
# ~/Library/Application Support/Orbito/Devices, which the app also reads.
# A recording to try the app with ("Try the Sample" in the empty window), when present. It isn't
# in git (samples/ is ignored).
if [ -f "$REPO_ROOT/samples/sample.mp4" ]; then
    cp "$REPO_ROOT/samples/sample.mp4" "$APP/Contents/Resources/Sample.mp4"
fi
# Background wallpapers (made by scripts/make-wallpapers.py).
ditto "$REPO_ROOT/app/Resources/Wallpapers" "$APP/Contents/Resources/Wallpapers"
# Apple's own models of the MacBook Pro and iPhones and Samsung's of the Galaxy, converted by
# scripts/device-model.
ditto "$REPO_ROOT/app/Resources/AppleModels" "$APP/Contents/Resources/AppleModels"
# The hand that holds a phone (tools/hands builds it; README there). Without the folder the app
# has no Hand section.
if [ -f "$REPO_ROOT/app/Resources/Hands/hand_r.glb" ]; then
    ditto "$REPO_ROOT/app/Resources/Hands" "$APP/Contents/Resources/Hands"
fi
# The photoreal rooms behind the desk templates (stagebake/ makes them; README there). Without
# them the desks are the simpler ones the renderer draws itself.
if [ -d "$REPO_ROOT/app/Resources/Stages" ]; then
    ditto "$REPO_ROOT/app/Resources/Stages" "$APP/Contents/Resources/Stages"
fi
# duo-pose: what folds an iPhone Duo simulator while Bezelcut records it (an iOS Simulator
# program; skipped, with a note, on a Mac without the simulator SDK).
"$REPO_ROOT/scripts/build-duo-pose.sh" "$APP/Contents/Resources/duo-pose"
# App icon. app/Resources/AppIcon.icon is the layered icon (Icon Composer document) and
# AppIcon.png the same picture flat at 1024 px; scripts/app-icon.swift draws both
# (swiftc -O scripts/app-icon.swift -o /tmp/app-icon && /tmp/app-icon app/Resources).
# Xcode's asset tool turns the layered one into Assets.car (system glass, dark and tinted looks on
# macOS 26 and later) plus an AppIcon.icns for older systems. Without a new enough Xcode, the flat
# picture is scaled into the icns instead.
if ! xcrun actool "$REPO_ROOT/app/Resources/AppIcon.icon" --compile "$APP/Contents/Resources" \
        --app-icon AppIcon --platform macosx --minimum-deployment-target 14.0 \
        --output-partial-info-plist "$(mktemp)" >/dev/null 2>&1 \
        || [ ! -f "$APP/Contents/Resources/AppIcon.icns" ]; then
    rm -f "$APP/Contents/Resources/Assets.car"
    ICONSET="$(mktemp -d)/AppIcon.iconset"
    mkdir -p "$ICONSET"
    for s in 16 32 128 256 512; do
        sips -z $s $s "$REPO_ROOT/app/Resources/AppIcon.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
        sips -z $((s * 2)) $((s * 2)) "$REPO_ROOT/app/Resources/AppIcon.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
    done
    iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
    rm -r "$(dirname "$ICONSET")"
fi
# The version people see. A release sets it (VERSION=0.2.0 ./scripts/release.sh).
VERSION="${VERSION:-0.1.0}"
BUILD="$(git -C "$REPO_ROOT" rev-list --count HEAD 2>/dev/null || echo 1)"
# Where updates are announced, and the public half of the key they are signed with (the private
# half is in the keychain of the Mac that makes releases: see scripts/release.sh). Without the
# key file the app is built without updates, and says nothing about them.
UPDATE_KEYS=""
PUBLIC_KEY_FILE="$REPO_ROOT/app/Resources/sparkle-public-key.txt"
if [ "${ORBITO_APP_STORE:-0}" != 1 ] && [ -s "$PUBLIC_KEY_FILE" ]; then
    UPDATE_KEYS="    <key>SUFeedURL</key><string>https://bezelcut.com/appcast.xml</string>
    <key>SUPublicEDKey</key><string>$(tr -d '[:space:]' < "$PUBLIC_KEY_FILE")</string>
    <key>SUVerifyUpdateBeforeExtraction</key><true/>"
fi
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleName</key><string>Bezelcut</string>
    <key>CFBundleDisplayName</key><string>Bezelcut</string>
    <key>CFBundleExecutable</key><string>Bezelcut</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleIconName</key><string>AppIcon</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.video</string>
    <key>NSHumanReadableCopyright</key><string>© $(date +%Y) Sambulo Senda</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array>
    <key>ITSAppUsesNonExemptEncryption</key><false/>
    <key>NSSpeechRecognitionUsageDescription</key><string>Bezelcut transcribes spoken audio on your Mac to generate captions. Nothing is uploaded.</string>
    <key>NSCameraUsageDescription</key><string>Bezelcut records the screen of an iPhone or iPad connected by cable, when you click Record. Nothing is uploaded.</string>
    <key>NSMicrophoneUsageDescription</key><string>Bezelcut records the sound of an iPhone or iPad connected by cable, with its screen. Nothing is uploaded.</string>
    <key>NSPrincipalClass</key><string>NSApplication</string>
$UPDATE_KEYS
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key><string>Bezelcut Project</string>
            <key>CFBundleTypeRole</key><string>Editor</string>
            <key>LSHandlerRank</key><string>Owner</string>
            <key>NSDocumentClass</key><string>OrbitoProjectDocument</string>
            <key>LSTypeIsPackage</key><true/>
            <key>LSItemContentTypes</key><array><string>com.sambulosenda.orbito.project</string></array>
        </dict>
        <dict>
            <!-- Opens as a new project (Finder's Open With, the Dock); see ProjectDocumentController. -->
            <key>CFBundleTypeName</key><string>Screen Recording or Screenshot</string>
            <key>CFBundleTypeRole</key><string>Viewer</string>
            <key>LSHandlerRank</key><string>Alternate</string>
            <key>LSItemContentTypes</key><array><string>public.movie</string><string>public.image</string></array>
        </dict>
    </array>
    <key>UTExportedTypeDeclarations</key>
    <array>
        <dict>
            <key>UTTypeIdentifier</key><string>com.sambulosenda.orbito.project</string>
            <key>UTTypeDescription</key><string>Bezelcut Project</string>
            <!-- A folder shown as one file (Project.json and Media/); 1.0's were plain JSON files. -->
            <key>UTTypeConformsTo</key><array><string>com.apple.package</string><string>public.composite-content</string></array>
            <key>UTTypeTagSpecification</key>
            <dict><key>public.filename-extension</key><array><string>orbito</string><string>demoanimator</string></array></dict>
        </dict>
    </array>
</dict>
</plist>
PLIST
# SANDBOX=1 puts this copy in the App Store's sandbox (still ad-hoc signed, for this Mac only):
# the way to try what that copy can and can't reach before one is built for the store.
# Inside out, never --deep: Sparkle's helpers and its framework first, then the app.
# DEV_SIGN_IDENTITY (a certificate in the keychain) signs with it instead of ad hoc: macOS then
# keeps Screen Recording and Accessibility across rebuilds, which it ties to the signature.
SIGN="${DEV_SIGN_IDENTITY:--}"
if [ -d "$APP/Contents/Frameworks/Sparkle.framework" ]; then
    F="$APP/Contents/Frameworks/Sparkle.framework"
    codesign --force --sign "$SIGN" "$F/Versions/B/Autoupdate" "$F/Versions/B/Updater.app" "$F" >/dev/null
fi
if [ -f "$APP/Contents/MacOS/bezelcut-mcp" ]; then
    codesign --force --sign "$SIGN" "$APP/Contents/MacOS/bezelcut-mcp" >/dev/null
fi
if [ "${SANDBOX:-0}" = 1 ]; then
    codesign --force --sign - --entitlements "$REPO_ROOT/app/Resources/Orbito-AppStore.entitlements" "$APP" >/dev/null
    echo "==> $APP (sandboxed)"
else
    codesign --force --sign "$SIGN" "$APP" >/dev/null
    echo "==> $APP"
fi
