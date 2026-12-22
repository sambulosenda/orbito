#!/bin/bash
# Builds app/Resources/AppleModels from Apple's own AR models on apple.com: the MacBook Pro (OLED)
# the iPhone 18 Pro and Pro Max (one file holds both, in four colours), the iPhone 17 and the
# iPhone Air (one colour each, tinted by the engine); and from Samsung's own on samsung.com the
# Galaxy S26 Ultra (its shape alone: lenses, flash and finishes are the engine's). Blender
# (export.py) reads each .usdz, convert_laptop.py, convert_phone.py, convert_iphone.py and
# convert_galaxy.py pose and pack them (format: common.py).
# Needs Blender and a python3 with numpy and Pillow.  scripts/device-model/convert.sh [python3]
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="$(cd "$HERE/../.." && pwd)/app/Resources/AppleModels"
PY="${1:-python3}"
BLENDER="${BLENDER:-/Applications/Blender.app/Contents/MacOS/Blender}"
MAC="https://www.apple.com/105/media/us/macbook-pro/proled-xdr-display/2026/6d28dc1b-b32e-419e-8706-47639678b6da/ar/macbook-pro-14-in-space-black-variant.usdz"
PHONE="https://www.apple.com/105/media/us/iphone-18-pro/2026/591df885-5ee2-4173-86e6-401021249f7c/ar/iphone-18-pro-e-sim.usdz"
IPHONE17="https://www.apple.com/105/media/us/iphone-17/2025/b2c72de3-1cbc-4e24-b4d3-23c7abcec4ec/ar/iphone-17-e-sim.usdz"
AIR="https://www.apple.com/105/media/us/iphone-air/2025/731189b1-a606-493f-afa4-7c766a8fd08d/ar/iphone-air-e-sim.usdz"
GALAXY="https://images.samsung.com/common/smartphones/compare/galaxy-s26/viewer/models/galaxy-s26-ultra/galaxy-s26-ultra-black.usdz"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$OUT" "$WORK/src" "$WORK/tex"
curl -fsSL -o "$WORK/src/macbook-pro.usdz" "$MAC"
curl -fsSL -o "$WORK/src/iphone.usdz" "$PHONE"
export_usd() { (cd "$WORK" && "$BLENDER" -b --python-exit-code 1 --python "$HERE/export.py" -- "$1" "$2" >/dev/null); }
convert() { (cd "$WORK" && PYTHONDONTWRITEBYTECODE=1 "$PY" -I "$@"); }

export_usd "$WORK/src/macbook-pro.usdz" "$WORK/macbook-pro"
convert "$HERE/convert_laptop.py" "$WORK/macbook-pro" "$OUT/macbook-pro-oled.bclm" "$HERE"

# The phone's colours are the file's own Color variants: one export each, through a layer that
# picks it.
(cd "$WORK/tex" && unzip -q "$WORK/src/iphone.usdz")
ROOT="$(cd "$WORK" && usdcat "$WORK/src/iphone.usdz" 2>/dev/null | sed -n 's/^    defaultPrim = "\(.*\)"/\1/p' || true)"
ROOT="${ROOT:-KvFiGLnoDCgrTiu}"
STEMS=()
for c in Black Burgundy Glacier Silver; do
    cat > "$WORK/$c.usda" <<USDA
#usda 1.0
(
    defaultPrim = "$ROOT"
    metersPerUnit = 0.01
    upAxis = "Y"
    subLayers = [@$WORK/src/iphone.usdz@]
)
over "$ROOT" (
    variants = {
        string Color = "$c"
    }
)
{
}
USDA
    export_usd "$WORK/$c.usda" "$WORK/iphone-$c"
    STEMS+=("$(echo "$c" | tr 'A-Z' 'a-z')=$WORK/iphone-$c")
done
convert "$HERE/convert_phone.py" pro "$OUT/iphone-18-pro.bclm" "$WORK/tex" "${STEMS[@]}"
convert "$HERE/convert_phone.py" max "$OUT/iphone-18-pro-max.bclm" "$WORK/tex" "${STEMS[@]}"

for one in "17 iphone-17 $IPHONE17" "air iphone-air $AIR"; do
    read -r which name url <<<"$one"
    curl -fsSL -o "$WORK/src/$name.usdz" "$url"
    mkdir -p "$WORK/$name-tex"
    (cd "$WORK/$name-tex" && unzip -q "$WORK/src/$name.usdz")
    export_usd "$WORK/src/$name.usdz" "$WORK/$name"
    convert "$HERE/convert_iphone.py" "$which" "$OUT/$name.bclm" "$WORK/$name-tex" "$WORK/$name"
done

curl -fsSL -o "$WORK/src/galaxy-s26-ultra.usdz" "$GALAXY"
export_usd "$WORK/src/galaxy-s26-ultra.usdz" "$WORK/galaxy-s26-ultra"
convert "$HERE/convert_galaxy.py" "$OUT/galaxy-s26-ultra.bclm" "$WORK/galaxy-s26-ultra"
