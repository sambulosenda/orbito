#!/usr/bin/env bash
# Builds public/soundtrack.wav. Run from promo/: bash audio/build.sh
#
# The music is Schumann, Kinderszenen op. 15 no. 1, "Of Foreign Lands and Peoples": a Musopen
# recording, public domain, taken from Wikimedia Commons:
# https://commons.wikimedia.org/wiki/File:Robert_Schumann_-_scenes_from_childhood,_op._15_-_i._of_foreign_lands_and_peoples.ogg
#
# The whole piece runs 1:52. The promo uses its opening tune (the first 9 s) and then joins
# straight to the last 39 s (the tune again, the middle section, the tune once more, the end),
# which is the order the piece itself plays them in, so the video ends on the real final chord.
# The join is at 9.2 s of the recording into 72.3 s, a 100 ms crossfade just before a note.
set -euo pipefail
cd "$(dirname "$0")/.."
SECONDS_LONG=46.5
TMP="$(mktemp -d)"
node audio/sfx.mjs "$TMP/sfx.wav" "$SECONDS_LONG"
ffmpeg -v error -y -i audio/schumann-kinderszenen-1.ogg -i "$TMP/sfx.wav" -filter_complex "
  [0]atrim=0.2:9.20,asetpts=N/SR/TB[a];
  [0]atrim=72.30:111.88,asetpts=N/SR/TB[b];
  [a][b]acrossfade=d=0.10:c1=tri:c2=tri,volume=6dB,alimiter=limit=0.89,
    afade=t=in:d=0.08,afade=t=out:st=44.3:d=2.2,atrim=0:${SECONDS_LONG}[music];
  [1]aformat=channel_layouts=stereo[sfx];
  [music][sfx]amix=inputs=2:normalize=0:duration=first[out]" \
  -map "[out]" -ar 44100 -c:a pcm_s16le public/soundtrack.wav
rm -r "$TMP"
ffprobe -v error -show_entries format=duration -of csv=p=0 public/soundtrack.wav
