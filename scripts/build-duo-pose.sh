#!/bin/bash
# Builds duo-pose (app/Tools/duo-pose): the tool Bezelcut runs inside an iPhone Duo simulator to
# fold and turn it. It's an iOS Simulator program, so it needs Xcode's simulator SDK; without
# one this says so and leaves no file, and Bezelcut's pose buttons only mark the poses.
#
#   scripts/build-duo-pose.sh <output file>
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:?usage: build-duo-pose.sh <output file>}"
if ! xcrun --sdk iphonesimulator --show-sdk-path >/dev/null 2>&1; then
    echo "build-duo-pose: no iOS Simulator SDK; skipping duo-pose" >&2
    exit 0
fi
mkdir -p "$(dirname "$OUT")"
xcrun --sdk iphonesimulator clang -arch arm64 -arch x86_64 -mios-simulator-version-min=17.0 \
    -fobjc-arc -O2 -framework Foundation -framework CoreGraphics "$REPO_ROOT/app/Tools/duo-pose/main.m" -o "$OUT"
codesign --force --sign - "$OUT" >/dev/null 2>&1 || true
