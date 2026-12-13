#!/bin/zsh
# Makes a scene pack (what the app plays) from a rendered shot, and a preview video from the pack.
# usage: pack_shot.sh SHOT_DIR SHOT PACK_DIR [scene]
#   SHOT_DIR holds plate/, spill_disp/ and spill_phone/ from render_shot.sh.
# The preview uses the sample recordings in scenes/out/content/{disp,phone} when they are there.
set -e
WORK=$1; SHOT=$2; PACK=$3; SCENE=${4:-desk}
B=/Applications/Blender.app/Contents/MacOS/Blender
HERE=${0:A:h}
TMP=$WORK/pack_tmp
rm -rf $TMP $PACK; mkdir -p $TMP $PACK
$B -b --factory-startup -P $HERE/$SCENE/build_scene.py -- --shot $SHOT --dump $TMP/corners.json 2>&1 | grep -E "Error|Traceback|dumped" || true
[ -f $TMP/corners.json ]
$B -b --factory-startup -P $HERE/pack_shot.py -- --shot_dir $WORK --corners $TMP/corners.json --tmp $TMP 2>&1 | grep -E "Error|Traceback|corner check|spill gains|assert" || true
[ -f $TMP/shot.json ]
# Short groups of pictures and no B-frames: the app seeks into these while scrubbing, and reads frame
# times as they are.
X265="-c:v libx265 -preset slow -tag:v hvc1 -x265-params log-level=error:keyint=15:min-keyint=15:bframes=0 -movflags +faststart"
ffmpeg -v error -y -framerate 30 -start_number 1 -i $TMP/plate/%04d.png ${=X265} -crf 10 -pix_fmt yuv420p10le \
  -colorspace bt709 -color_primaries bt709 -color_trc bt709 $PACK/plate.mp4
ffmpeg -v error -y -framerate 30 -start_number 1 -i $TMP/matte/%04d.png ${=X265} -crf 14 -pix_fmt yuv420p \
  -color_range pc $PACK/matte.mp4
ffmpeg -v error -y -framerate 30 -start_number 1 -i $TMP/spill/%04d.png ${=X265} -crf 16 -pix_fmt yuv420p \
  -colorspace bt709 -color_primaries bt709 -color_trc bt709 $PACK/spill.mp4
ffmpeg -v error -y -i $PACK/plate.mp4 -frames:v 1 -vf scale=640:-2 $PACK/poster.jpg
cp $TMP/shot.json $PACK/shot.json
rm -rf $TMP
echo "packed $PACK ($(du -sh $PACK | cut -f1))"
CONTENT=$HERE/out/content
if [ -d $CONTENT/disp ]; then
  OUT=$HERE/out/video/$SHOT.mp4
  mkdir -p $HERE/out/video $HERE/out/linear
  [ -f $OUT ] && mv $OUT $HERE/out/linear/$SHOT.mp4
  $B -b --factory-startup -P $HERE/play_pack.py -- --pack $PACK --out $OUT --display $CONTENT/disp --phone $CONTENT/phone --brightness 0.9 2>&1 | grep -E "Error|Traceback" || true
  echo "preview $OUT"
  # The picker's picture: the scene with its screens lit, part-way through the move.
  if [ -f $OUT ]; then ffmpeg -v error -y -ss 2 -i $OUT -frames:v 1 -vf scale=640:-2 -q:v 3 $PACK/poster.jpg; fi
fi
