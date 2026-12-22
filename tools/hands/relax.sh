#!/bin/sh
# The hold of each phone a hand is drawn round, from the two fitted ones (settled/: regrip.py's
# held.txt and held_max.txt as they were chosen by eye) to app/Resources/Hands. Each has its fingers
# arranged a little differently and its tips pressed on that phone's own width and thickness.
# usage: relax.sh        (PY: a python with numpy; Blender's by default)
set -e
here=$(cd "$(dirname "$0")" && pwd); to=$here/../../app/Resources/Hands
PY=${PY:-/Applications/Blender.app/Contents/Resources/5.3/python/bin/python3.13}
hold() { "$PY" "$here/relax.py" "$to/hand_r.glb" "$here/settled/$2.txt" "$to/$1.txt" $3 $4 $5 $6 $7; }
#    file            from      phone, mm         tips up    middle joints
hold grip            held      71.9 150   8.75   "3 -3 4"   "-8 6 4"
hold grip_17         held      71.9 150   7.95   "0 2 -3"   "5 -5 7"
hold grip_air        held      71.8 150   5.4    "6 0 2"    "-10 3 0"
hold grip_pixel      held      70.3 150   8.4    "1 -4 1"   "-4 7 5"
hold grip_max        held_max  78.1 163.4 8.75   "3 -2 6"   "-5 7 3"
hold grip_pixel_xl   held_max  76.6 163.4 8.5    "-1 3 -1"  "6 -4 8"
hold grip_galaxy     held_max  78.1 163.4 7.9    "6 -1 4"   "-7 4 0"
