#!/bin/sh
# The holds of an iPhone Duo, to app/Resources/Hands: duo.txt by its right half, open and shut
# (duo.py), from the largest iPhone's (grip_max.txt), the thumb along the edge; and duo_tall.txt open
# and turned a quarter, from the iPad's (settled/tablet.txt). Half a minute.
# usage: duo.sh        (PY: a python with numpy; Blender's by default)
set -e
here=$(cd "$(dirname "$0")" && pwd); to=$here/../../app/Resources/Hands; tmp=$(mktemp -d); trap 'rm -r "$tmp"' EXIT
PY=${PY:-/Applications/Blender.app/Contents/Resources/5.3/python/bin/python3.13}; export OPENBLAS_NUM_THREADS=1
seat() { "$PY" "$here/side.py" "$to/hand_r.glb" "$here/settled/tablet.txt" 214.9 281.6 5.1 "$@" middle; }
awk 'NF==1{exit} {print}' "$to/grip_max.txt" | grep -v ^thumb > "$tmp/max.txt"        # its hold alone
upright() { "$PY" "$here/side.py" "$to/hand_r.glb" "$tmp/max.txt" 78.1 163.4 8.75 "$@"; }
TURN=14 BEHIND=17 upright "$tmp/open.txt" 164.6 117.8 5.2 bottom 12 12 12 0 > "$tmp/open.log" 2>&1 & a=$!
BACK=1 upright "$tmp/shut.txt" 82.3 117.8 11.3 bottom > "$tmp/shut.log" 2>&1 & b=$!
THUMB=0,-8 seat "$to/duo_tall.txt" 117.8 164.6 5.2 > "$tmp/tall.log" 2>&1 & c=$!
wait $a; wait $b; wait $c; cat "$tmp/open.log" "$tmp/shut.log" "$tmp/tall.log"
"$PY" "$here/duo.py" "$to/hand_r.glb" "$tmp/open.txt" "$tmp/shut.txt" "$to/duo.txt"
