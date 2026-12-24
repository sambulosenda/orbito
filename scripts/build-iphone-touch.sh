#!/bin/bash
# Builds iphone-touch (app/Tools/iphone-touch): the tool Bezelcut runs to touch an iPhone on a
# cable. It links Xcode's CoreDevice framework; without that this says so and leaves no file, and
# an iPhone is recorded without being touched from the Mac.
#
#   scripts/build-iphone-touch.sh <output file>
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:?usage: build-iphone-touch.sh <output file>}"
FRAMEWORKS=/Library/Developer/PrivateFrameworks
if [ ! -e "$FRAMEWORKS/CoreDevice.framework" ]; then
    echo "build-iphone-touch: no CoreDevice framework (Xcode's); skipping iphone-touch" >&2
    exit 0
fi
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
SRC="$REPO_ROOT/app/Tools/iphone-touch"
TARGET=arm64-apple-macos14.0
xcrun swiftc -target $TARGET -emit-module -parse-as-library -enable-library-evolution -module-name CoreDevice \
    -emit-module-path "$TMP/CoreDevice.swiftmodule" "$SRC/stub/CoreDevice.swift"
mkdir -p "$(dirname "$OUT")"
xcrun swiftc -target $TARGET -O -I "$TMP" "$SRC/main.swift" -o "$OUT" \
    -F "$FRAMEWORKS" -framework CoreDevice -Xlinker -rpath -Xlinker "$FRAMEWORKS"
codesign --force --sign - "$OUT" >/dev/null 2>&1 || true
