#!/bin/sh
# Renders the hand's skin from three fixed views and puts them side by side, to judge it by eye:
# close on the fingers round the left edge, the back of the phone on dark (the fingers behind it),
# the whole frame with the second hand pressing, and the hand shifted to type, its thumb on the
# glass. usage: look.sh <out.jpg> [extra VAR=value ...]
set -e
out=$1; shift
here=$(cd "$(dirname "$0")" && pwd)
core=$here/../../core
tmp=$(mktemp -d)
hand=${HAND:-$here/out}
[ -n "$GRIP" ] || { [ -f "$hand/held.txt" ] && GRIP=held.txt || GRIP=grip.txt; }
still() { dir=$1; shift; env HAND="$hand" GRIP="$GRIP" "$@" "${STILL:-$core/target/release/examples/still}" "$dir" 1600 1200 >/dev/null; }
mkdir -p "$tmp/a" "$tmp/b" "$tmp/c"
still "$tmp/a" TIMES=2.0 CAM_DIST=0.42 CAM_PAN_X=-0.28 CAM_PAN_Y=0.12 "$@"
still "$tmp/b" TIMES=2.0 BG=dark COLOR=black YAW=160 PITCH=-10 CAM_DIST=0.9 "$@"
still "$tmp/c" TIMES=4.65 TAP="4.6,0.2,0.3" POINTER=1 CAM_DIST=0.8 "$@"
mkdir -p "$tmp/d"
still "$tmp/d" TIMES=4.65 TAP="4.6,0.55,0.62" CAM_DIST=0.8 "$@"
magick "$tmp/a"/*.png "$tmp/b"/*.png "$tmp/c"/*.png "$tmp/d"/*.png -resize 800x600 +append -quality 90 "$out"
rm -rf "$tmp"
echo "$out"
