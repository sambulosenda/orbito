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
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.video</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST
codesign --force --sign - "$APP" >/dev/null
echo "==> $APP"
