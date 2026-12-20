#!/bin/sh
# Copies the built hand (out/) to where the app finds it: app/Resources/Hands, which
# scripts/bundle-app.sh puts in the app's Resources. usage: install.sh [painted | photo]
#   painted: the painted skins (out/hand_painted_<tone>.png, from project.py) take the drawn ones' places.
#   photo: one painted skin (out/hand_photo.png) takes the dark skin's place.
set -e
here=$(cd "$(dirname "$0")" && pwd)
to=$here/../../app/Resources/Hands
mkdir -p "$to"
for f in hand_r.glb hand_detail.png hand_light.png hand_medium.png hand_dark.png pointer.txt; do
    cp "$here/out/$f" "$to/$f"
done
# The grips the app reads hold and type (regrip.py's held.txt); a hold alone where none was joined.
for g in "" _max; do
    if [ -f "$here/out/held$g.txt" ]; then cp "$here/out/held$g.txt" "$to/grip$g.txt"; else cp "$here/out/grip$g.txt" "$to/grip$g.txt"; fi
done
if [ "$1" = photo ]; then cp "$here/out/hand_photo.png" "$to/hand_dark.png"; fi
if [ "$1" = painted ]; then
    for t in light medium dark; do cp "$here/out/hand_painted_$t.png" "$to/hand_$t.png"; done
fi
du -sh "$to"
