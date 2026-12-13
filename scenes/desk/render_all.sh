#!/bin/zsh
# Renders every shot of the desk scene, one after another. Per shot: plates -> a preview video with the sample
# recordings -> the scene pack the app plays -> the heavy frames are deleted.
# usage: render_all.sh WORK_DIR DISP_FRAMES PHONE_FRAMES [shots...]
# Packs land in scenes/packs/desk/SHOT, previews in scenes/out/video/SHOT.mp4. A shot with a pack is skipped.
WORK=$1; DISP=$2; PHONE=$3; shift 3
HERE=${0:A:h}; ROOT=${HERE:h}
if (( $# )); then SHOTS=("$@"); else
  SHOTS=(front_push wide_left top_down right_phone display_close v_desk v_phone phone_close low_left left_plant)
fi
mkdir -p $WORK $ROOT/packs/desk $ROOT/out/video
for SHOT in $SHOTS; do
  PACK=$ROOT/packs/desk/$SHOT
  if [ -f $PACK/shot.json ]; then echo "$(date +%H:%M) skip $SHOT"; continue; fi
  echo "$(date +%H:%M) render $SHOT"
  $HERE/render_shot.sh $WORK/$SHOT $SHOT 1920x1080 192 > $WORK/$SHOT.log 2>&1 || { echo "render failed: $SHOT"; continue; }
  echo "$(date +%H:%M) preview $SHOT"
  $ROOT/finish_shot.sh $WORK/$SHOT $DISP $PHONE $ROOT/out/video/$SHOT.mp4 >> $WORK/$SHOT.log 2>&1 || echo "preview failed: $SHOT"
  while [ ! -x $ROOT/pack_shot.sh ]; do sleep 30; done
  echo "$(date +%H:%M) pack $SHOT"
  if $ROOT/pack_shot.sh $WORK/$SHOT $SHOT $PACK >> $WORK/$SHOT.log 2>&1; then
    rm -rf $WORK/$SHOT
  else
    echo "pack failed: $SHOT (frames kept in $WORK/$SHOT)"
  fi
done
echo "$(date +%H:%M) ALL DONE"
