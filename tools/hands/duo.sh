#!/bin/sh
# The holds of an iPhone Duo, from the iPad's (settled/tablet.txt) to app/Resources/Hands: duo.txt by
# its right half, open and shut (duo.py), and duo_tall.txt open and turned a quarter. A few seconds.
# usage: duo.sh        (PY: a python with numpy; Blender's by default)
set -e
here=$(cd "$(dirname "$0")" && pwd); to=$here/../../app/Resources/Hands; tmp=$(mktemp -d); trap 'rm -r "$tmp"' EXIT
PY=${PY:-/Applications/Blender.app/Contents/Resources/5.3/python/bin/python3.13}; export OPENBLAS_NUM_THREADS=1
seat() { "$PY" "$here/side.py" "$to/hand_r.glb" "$here/settled/tablet.txt" 214.9 281.6 5.1 "$@" middle; }
THUMB=0,-14 seat "$tmp/open.txt" 164.6 117.8 5.2 > "$tmp/open.log" 2>&1 & a=$!
OUT=1.5 THUMB=0,-14 BACK=1 seat "$tmp/shut.txt" 82.3 117.8 11.3 > "$tmp/shut.log" 2>&1 & b=$!
THUMB=0,-8 seat "$to/duo_tall.txt" 117.8 164.6 5.2 > "$tmp/tall.log" 2>&1 & c=$!
wait $a; wait $b; wait $c; cat "$tmp/open.log" "$tmp/shut.log" "$tmp/tall.log"
"$PY" "$here/duo.py" "$to/hand_r.glb" "$tmp/open.txt" "$tmp/shut.txt" "$to/duo.txt"
