#!/usr/bin/env bash
# Builds the Rust core and the SwiftUI app, and wraps the app in build/DemoAnimator.app
# (ad-hoc signed, runs locally; not notarised).
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$REPO_ROOT/build/DemoAnimator.app"

"$REPO_ROOT/scripts/build-ffi.sh"
(cd "$REPO_ROOT/app" && swift build -c release --product DemoAnimatorApp)

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$REPO_ROOT/app/.build/release/DemoAnimatorApp" "$APP/Contents/MacOS/DemoAnimator"
# SwiftPM records the deployment target (14.0) as the SDK version. macOS uses that number to
# decide whether an app gets the current design, so without this the app runs in the old look
# (no Liquid Glass). Record the SDK it was really built with; the minimum stays 14.0.
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
xcrun vtool -set-build-version macos 14.0 "$SDK_VERSION" -replace \
    -output "$APP/Contents/MacOS/DemoAnimator" "$APP/Contents/MacOS/DemoAnimator"
# Device models (<family>-<colour>.glb), when present. They aren't in git (licences vary).
if compgen -G "$REPO_ROOT/samples/models/*.glb" >/dev/null; then
    mkdir -p "$APP/Contents/Resources/Devices"
    cp "$REPO_ROOT"/samples/models/*.glb "$APP/Contents/Resources/Devices/"
fi
# App icon from app/Resources/AppIcon.png (1024 px, rendered by the engine; see ShotScript.renderIcon).
ICONSET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
    sips -z $s $s "$REPO_ROOT/app/Resources/AppIcon.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s * 2)) $((s * 2)) "$REPO_ROOT/app/Resources/AppIcon.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -r "$(dirname "$ICONSET")"
VERSION="0.1.0"
BUILD="$(git -C "$REPO_ROOT" rev-list --count HEAD 2>/dev/null || echo 1)"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>com.sambulosenda.demoanimator</string>
    <key>CFBundleName</key><string>Demo Animator</string>
    <key>CFBundleDisplayName</key><string>Demo Animator</string>
    <key>CFBundleExecutable</key><string>DemoAnimator</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.video</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key><string>Demo Animator Project</string>
            <key>CFBundleTypeRole</key><string>Editor</string>
            <key>LSHandlerRank</key><string>Owner</string>
            <key>LSItemContentTypes</key><array><string>com.sambulosenda.demoanimator.project</string></array>
        </dict>
    </array>
    <key>UTExportedTypeDeclarations</key>
    <array>
        <dict>
            <key>UTTypeIdentifier</key><string>com.sambulosenda.demoanimator.project</string>
            <key>UTTypeDescription</key><string>Demo Animator Project</string>
            <key>UTTypeConformsTo</key><array><string>public.json</string></array>
            <key>UTTypeTagSpecification</key>
            <dict><key>public.filename-extension</key><array><string>demoanimator</string></array></dict>
        </dict>
    </array>
</dict>
</plist>
PLIST
codesign --force --sign - "$APP" >/dev/null
echo "==> $APP"
