#!/bin/sh
# The holds of a device by its side edge, from the two fitted ones (settled/: grip.py's side.txt, a
# phone turned on its side, and tablet.txt, a 13" iPad upright) to app/Resources/Hands: one for each
# phone turned on its side, and for each iPad upright and turned, its fingertips pressed on that
# device's own faces. Six at a time: about a minute.
# usage: side.sh        (PY: a python with numpy; Blender's by default)
set -e
here=$(cd "$(dirname "$0")" && pwd); to=$here/../../app/Resources/Hands
PY=${PY:-/Applications/Blender.app/Contents/Resources/5.3/python/bin/python3.13}; export OPENBLAS_NUM_THREADS=1 PY here to
{ cat <<'LIST'
side        150   71.9  8.75 3,-3,4,0
side_17     150   71.9  7.95 -2,4,-3,3
side_air    150   71.8  5.4  4,0,-4,2
side_pixel  150   70.3  8.4  -3,3,2,-2
side_max    163.4 78.1  8.75 2,-4,3,1
side_pixel_xl 163.4 76.6 8.5 -4,2,-2,3
side_galaxy 163.4 78.1  7.9  4,-2,0,-3
tablet_13      214.9 281.6 5.1 2,-3,3,0
tablet_13_wide 281.6 214.9 5.1 -3,3,-2,2
tablet_11      177.5 249.7 5.3 3,0,-4,2
tablet_11_wide 249.7 177.5 5.3 -2,-3,3,-2
LIST
} | xargs -P 6 -L 1 sh -c '
  case $1 in tablet*) from=tablet; was="214.9 281.6 5.1"; at=middle; thumb=0,-10; out=0;; *) from=side; was="150 71.9 8.75"; at=bottom; thumb=-8,-12; out=3;; esac
  OUT=$out THUMB=$thumb "$PY" "$here/side.py" "$to/hand_r.glb" "$here/settled/$from.txt" $was "$to/$1.txt" $2 $3 $4 $at $(echo $5 | tr , " ") | sed "s/^/$1: /"' sh
