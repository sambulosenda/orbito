#!/bin/zsh
# Composites recordings onto a rendered shot and encodes it.
# usage: finish_shot.sh SHOT_DIR DISP_FRAMES PHONE_FRAMES OUT.mp4 [screen_k] [exposure]
set -e
SHOT=$1; DISP=$2; PHONE=$3; OUT=$4; K=${5:-1.0}; EXP=${6:-0.42}
B=/Applications/Blender.app/Contents/MacOS/Blender
HERE=${0:A:h}
rm -rf $SHOT/comp
$B -b --factory-startup -P $HERE/composite.py -- --plate $SHOT/plate --out $SHOT/comp --disp $DISP --phone $PHONE \
  --spill_disp $SHOT/spill_disp --spill_phone $SHOT/spill_phone --screen_k $K --exposure $EXP 2>&1 | grep -E "Error|Traceback" || true
ffmpeg -v error -y -framerate 30 -start_number 1 -i $SHOT/comp/%04d.png -c:v libx264 -preset slow -crf 14 \
  -pix_fmt yuv420p -colorspace bt709 -color_primaries bt709 -color_trc bt709 -movflags +faststart $OUT
echo "wrote $OUT"
