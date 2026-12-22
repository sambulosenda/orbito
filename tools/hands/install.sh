#!/bin/sh
# Copies the built hand (out/) to where the app finds it: app/Resources/Hands, which
# scripts/bundle-app.sh puts in the app's Resources. usage: install.sh [painted | photo]
#   painted: the painted skins (out/hand_painted_<tone>.png, from project.py) take the drawn ones' places.
#   photo: one painted skin (out/hand_photo.png) takes the dark skin's place.
# The pictures go as JPEG (ImageMagick's `magick`): a painted skin is 15 MB as PNG and under 2 as
# JPEG, with nothing to tell them apart in a render at any zoom. The detail map's fourth channel
# (the nails) goes beside it as a grey PNG, a JPEG having three. The engine reads either.
set -e
here=$(cd "$(dirname "$0")" && pwd)
to=$here/../../app/Resources/Hands
mkdir -p "$to"
rm -f "$to"/hand_*.png "$to"/hand_*.jpg
cp "$here/out/hand_r.glb" "$to/hand_r.glb"
cp "$here/settled/pointer.txt" "$to/pointer.txt"
for t in light medium dark; do
    from=$here/out/hand_$t.png
    if [ "$1" = painted ]; then from=$here/out/hand_painted_$t.png; fi
    if [ "$1" = photo ] && [ $t = dark ]; then from=$here/out/hand_photo.png; fi
    magick "$from" -alpha off -quality 90 -sampling-factor 4:4:4 "$to/hand_$t.jpg"
done
magick "$here/out/hand_detail.png" -alpha off -quality 92 -sampling-factor 4:4:4 "$to/hand_detail.jpg"
magick "$here/out/hand_detail.png" -alpha extract -depth 8 -define png:color-type=0 "$to/hand_detail_a.png"
# The scan's burr between two fingers comes off, then each phone gets its hold (from settled/, not
# out/: copy regrip.py's held*.txt there to take up a new fit).
"${PY:-/Applications/Blender.app/Contents/Resources/5.3/python/bin/python3.13}" "$here/web.py" "$to/hand_r.glb"
"$here/relax.sh"
# And its hold by the side edge (sideways, an iPad), a Duo's, and the skins between the painted three.
"$here/side.sh"
"$here/duo.sh"
"${PY:-/Applications/Blender.app/Contents/Resources/5.3/python/bin/python3.13}" "$here/shades.py" "$to"
# The hand that opens a laptop's lid.
"${PY:-/Applications/Blender.app/Contents/Resources/5.3/python/bin/python3.13}" "$here/lid.py" "$to/hand_r.glb" "$to/lid.txt"
du -sh "$to"
