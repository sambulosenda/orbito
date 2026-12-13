#!/bin/zsh
# Renders one shot's plate (beauty + screen UVs) and the two spill passes.
# usage: render_shot.sh OUT_DIR [shot] [res] [samples]
set -e
OUT=$1; SHOT=${2:-front_push}; RES=${3:-1920x1080}; SPP=${4:-192}
B=/Applications/Blender.app/Contents/MacOS/Blender
HERE=${0:A:h}
mkdir -p $OUT/plate $OUT/spill_disp $OUT/spill_phone
$B -b --factory-startup -P $HERE/build_scene.py -- --shot $SHOT --anim $OUT/plate --res $RES --samples $SPP 2>&1 | grep -E "Saved|Error|Traceback"
for w in disp phone; do
  $B -b --factory-startup -P $HERE/build_scene.py -- --shot $SHOT --anim $OUT/spill_$w --pass spill_$w --res 480x270 --samples 128 2>&1 | grep -E "Saved|Error|Traceback"
done
echo DONE
