#!/bin/zsh
# usage: show.sh name w h t [grip.py extra args]  -> out/name.jpg
cd ${0:h}; n=$1; shift; w=$1 h=$2 t=$3; shift 3
/Applications/Blender.app/Contents/Resources/5.3/python/bin/python3.13 grip.py out/hand_r.glb out/grip_$n.json $w $h $t --obj out/$n.obj "$@"
/Applications/Blender.app/Contents/MacOS/Blender -b --python preview.py -- $PWD/out/$n.obj $PWD/out/${SKIN:-hand_light}.png $PWD/out/$n $w $h $t 2>&1 | grep -E "Error|Traceback"
magick out/${n}_front.png out/${n}_left.png out/${n}_top.png out/${n}_back.png +append -quality 85 out/$n.jpg; rm out/${n}_*.png
