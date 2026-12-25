#!/bin/bash
# Puts the photoreal desk rooms (stagebake/rooms, not in git) in the R2 bucket the site serves
# them from, at /rooms/<version>/<room>/<file>. Files the site already serves are left alone, and
# only files that match the app's own list (RoomFiles.swift) are sent: a room that has changed
# needs a new version there. deploy-site.sh runs this; --check only says what's missing.
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LIST="$REPO_ROOT/app/Sources/AnimatorKit/RoomFiles.swift"
ROOMS="$REPO_ROOT/stagebake/rooms"
export BUCKET=bezelcut-downloads SITE="${SITE:-https://bezelcut.com}" ROOMS
[ -f "$LIST" ] || exit 0
VERSION="$(sed -n 's/.*version = \([0-9]*\).*/\1/p' "$LIST")"
export VERSION

# "<room>/<file> <bytes> <sha256>" for each file in the list.
wanted() {
    sed -nE -e 's/^ *"([a-z-]+)": \[$/room \1/p' -e 's/.*name: "([^"]+)", bytes: ([0-9]+), sha256: "([0-9a-f]+)".*/file \1 \2 \3/p' "$LIST" |
        awk '$1 == "room" { r = $2 } $1 == "file" { print r "/" $2, $3, $4 }'
}
served() {
    curl -sI "$SITE/rooms/$VERSION/$1" | tr -d '\r' | awk 'tolower($1) == "x-store:" && $2 == "r2" { r2 = 1 } tolower($1) == "content-length:" { n = $2 } END { if (r2) print n }'
}
missing() { [ "$(served "$1")" = "$2" ] || echo "$1 $2 $3"; }
put() {
    [ "$(shasum -a 256 "$ROOMS/$1" 2>/dev/null | cut -d' ' -f1)" = "$3" ] || { echo "$ROOMS/$1 isn't the file the app's list has" >&2; return 1; }
    wrangler r2 object put "$BUCKET/rooms/$VERSION/$1" --file "$ROOMS/$1" --content-type application/octet-stream --remote >/dev/null && echo "    $1"
}
export -f served missing put

todo="$(wanted | xargs -P 8 -L 1 bash -c 'missing "$@"' _ | sort)"
if [ -z "$todo" ]; then echo "==> rooms: all in the bucket already"; exit 0; fi
echo "==> rooms: $(printf '%s\n' "$todo" | wc -l | tr -d ' ') files to send"
[ "${1:-}" = --check ] && exit 1
printf '%s\n' "$todo" | xargs -P 4 -L 1 bash -c 'put "$@"' _
