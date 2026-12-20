#!/bin/bash
# Builds app/Resources/AppleModels from Apple's own AR models on apple.com: the MacBook Pro (OLED)
# and the iPhone 18 Pro and Pro Max (one file holds both, in four colours). Blender (export.py)
# reads each .usdz, convert_laptop.py and convert_phone.py pose and pack them (format: common.py).
# Needs Blender and a python3 with numpy and Pillow.  scripts/device-model/convert.sh [python3]
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="$(cd "$HERE/../.." && pwd)/app/Resources/AppleModels"
PY="${1:-python3}"
BLENDER="${BLENDER:-/Applications/Blender.app/Contents/MacOS/Blender}"
MAC="https://www.apple.com/105/media/us/macbook-pro/proled-xdr-display/2026/6d28dc1b-b32e-419e-8706-47639678b6da/ar/macbook-pro-14-in-space-black-variant.usdz"
PHONE="https://www.apple.com/105/media/us/iphone-18-pro/2026/591df885-5ee2-4173-86e6-401021249f7c/ar/iphone-18-pro-e-sim.usdz"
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
