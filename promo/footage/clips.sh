#!/usr/bin/env bash
# Renders the promo's phone clips with Orbito's own command-line tool. Run from the repo root.
set -u
P=promo/public; IN=promo/footage/pace.mp4; CLI=app/.build/release/demo-animator-cli
C="--res 1080p --codec h264 --fps 60 --shadow-opacity 0.4 --shadow-soft 0.7 --no-logo --taps promo/footage/taps.json"
r(){ "$CLI" "$IN" "$@" $C 2>&1 | grep -iE "error|usage|unknown|frames \(" ; }
# The hero clip and the template clip in the app's canvas share a phone size: one dissolves into the other.
r $P/hero.mp4  --preset float --camera orbit@0.6-5.6:0.3 --scale 0.76 --bg auto --end 9.5
r $P/taps.mp4  --aspect 1:1 --preset static --auto-zoom 0.4 --bg solid --color1 '#E7E1D2' --start 2 --end 9
r $P/f169.mp4  --aspect 16:9 --preset tilt-slide --bg solid --color1 '#E7E1D2' --end 7
r $P/f916.mp4  --aspect 9:16 --preset rise-up --bg solid --color1 '#E7E1D2' --end 7
r $P/f11.mp4   --aspect 1:1 --preset parallax-tilt --bg solid --color1 '#E7E1D2' --end 7
ffmpeg -v error -y -i "$IN" -vf scale=600:-2 -c:v libx264 -pix_fmt yuv420p -crf 16 -an $P/raw.mp4
# The two clips that play inside the app window's canvas.
r $P/canvasA.mp4 --aspect 16:9 --preset tilt-slide --bg auto --end 9
# Held on its last screen for five more seconds: it plays under the whole export.
r $P/canvasB.mp4 --aspect 16:9 --preset float --scale 0.76 --bg auto --freeze 9.4:5.5
# The Feature cut (src/feature). The exported video: it starts in the app's "Exported" preview and
# is then the whole picture, so the orbit is held back until it fills the frame.
r $P/result.mp4 --preset float --camera orbit@4.2-8.6:0.3 --scale 0.76 --bg auto --end 9.5
# A closer look that follows the taps, held on its last screen so it can run under the format tiles.
# It follows only the first two (taps-two.json): by the third it is a small tile, and a zoom
# towards the top corner there carries the phone half out of it.
"$CLI" "$IN" $P/tapzoom.mp4 --aspect 16:9 --preset static --auto-zoom 0.4 --bg auto --freeze 9.9:1.5 --start 1.3 \
  ${C/taps.json/taps-two.json} 2>&1 | grep -iE "error|usage|unknown|frames \("
# The other two shapes named in the export sheet, in the same look.
r $P/o916.mp4  --aspect 9:16 --preset rise-up --bg auto --end 7
r $P/o45.mp4   --aspect 4:5 --preset parallax-tilt --bg auto --end 7
