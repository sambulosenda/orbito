#!/bin/zsh
# Packs finished bakes for the app: out/<bake>/ -> app/Resources/Stages/<name>/, pictures as JPEG
# (a tenth of the PNGs' size). usage: pack.sh <bake folder> <name>   e.g. pack.sh out/oak-desk oak-desk
set -e
here=${0:A:h}; from=${1:A}; to=$here/../app/Resources/Stages/$2
[ -f "$from/stage.bin" ] || { echo "no stage.bin in $from"; exit 1; }
rm -rf "$to"; mkdir -p "$to"
cp "$from/stage.bin" "$from/env.hdr" "$to/"
for png in "$from"/atlas_*.png(N); do
  magick "$png" -sampling-factor 4:4:4 -quality 90 "$to/${${png#$from/}%.png}.jpg"
done
for png in "$from"/shade_*.png(N); do
  magick "$png" -colorspace Gray -quality 88 "$to/${${png:t}%.png}.jpg"
done
/usr/bin/du -sh "$to"
