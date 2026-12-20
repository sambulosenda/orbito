#!/bin/sh
# Copies the built hand (out/) to where the app finds it: app/Resources/Hands, which
# scripts/bundle-app.sh puts in the app's Resources. usage: install.sh [photo]
#   photo: the painted skin (out/hand_photo.png, from project.py) takes the dark skin's place.
set -e
here=$(cd "$(dirname "$0")" && pwd)
to=$here/../../app/Resources/Hands
mkdir -p "$to"
for f in hand_r.glb hand_detail.png hand_light.png hand_medium.png hand_dark.png grip.txt grip_max.txt pointer.txt; do
    cp "$here/out/$f" "$to/$f"
done
if [ "$1" = photo ]; then cp "$here/out/hand_photo.png" "$to/hand_dark.png"; fi
du -sh "$to"
