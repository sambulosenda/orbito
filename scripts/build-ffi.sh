#!/usr/bin/env bash
# Builds the Rust core as a static library and generates the Swift bindings into app/Generated/
# (git-ignored), which the Swift package links:
#   app/Generated/lib/libanimator_ffi.a
#   app/Generated/include/{animator_ffiFFI.h,module.modulemap}
#   app/Generated/swift/animator_ffi.swift
# Spike: Apple silicon only (aarch64-apple-darwin). Add x86_64 + lipo when shipping.
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CORE_DIR="$REPO_ROOT/core"
GEN_DIR="$REPO_ROOT/app/Generated"
TARGET=aarch64-apple-darwin
export MACOSX_DEPLOYMENT_TARGET=14.0

cd "$CORE_DIR"
cargo build -p ffi --lib --release --target "$TARGET"
mkdir -p "$GEN_DIR/lib" "$GEN_DIR/include" "$GEN_DIR/swift"
cp "$CORE_DIR/target/$TARGET/release/libanimator_ffi.a" "$GEN_DIR/lib/"

TMP_DIR="$(mktemp -d)"
trap 'rm -r "$TMP_DIR"' EXIT
cargo run -q -p ffi --release --target "$TARGET" --features bindgen --bin uniffi-bindgen -- generate \
    --library "$CORE_DIR/target/$TARGET/release/libanimator_ffi.dylib" \
    --language swift --out-dir "$TMP_DIR"
mv -f "$TMP_DIR/animator_ffi.swift" "$GEN_DIR/swift/animator_ffi.swift"
mv -f "$TMP_DIR/animator_ffiFFI.h" "$GEN_DIR/include/animator_ffiFFI.h"
mv -f "$TMP_DIR/animator_ffiFFI.modulemap" "$GEN_DIR/include/module.modulemap"
echo "==> FFI ready in $GEN_DIR"
