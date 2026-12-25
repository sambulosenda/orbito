#!/usr/bin/env bash
# Publishes bezelcut.com: the page in site/, the latest disk image as /Bezelcut.dmg, every
# release under /releases/, and the update feed /appcast.xml that the downloaded app reads.
# The disk images go to the R2 bucket bezelcut-downloads, which site/worker.js serves at those
# addresses: a static file on Cloudflare may be 25 MiB at most, and the app is past that.
# Then deploys site/redirect, which sends orbitostudio.app (the name before Bezelcut) and
# www.bezelcut.com to the same path on bezelcut.com.
#
#   ./scripts/deploy-site.sh
#
# Releases are the disk images in build/releases/ (scripts/release.sh puts each one there). The
# feed is made from them by Sparkle's generate_appcast and signed with the update key in this
# Mac's keychain, the private half of app/Resources/sparkle-public-key.txt, when a disk image is
# new to it; otherwise the signed feed is reused and no key is needed. With no release the
# script stops, since every Download button and the app's update check would find nothing:
# ALLOW_NO_RELEASE=1 puts the page up anyway.
set -euo pipefail
shopt -s nullglob
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STAGE="$REPO_ROOT/build/site-deploy"
RELEASES="$REPO_ROOT/build/releases"
SPARKLE_BIN="$REPO_ROOT/app/.build/artifacts/sparkle/Sparkle/bin"

BUCKET="bezelcut-downloads"
SITE="https://bezelcut.com"

# The size of a disk image the live site serves from the bucket (worker.js marks those with
# X-Store: r2); nothing for one it doesn't.
stored() {
    curl -sI "$SITE/$1" | tr -d '\r' | awk 'tolower($1) == "x-store:" && $2 == "r2" { r2 = 1 } tolower($1) == "content-length:" { n = $2 } END { if (r2) print n }'
}

# The MD5 of a disk image the live site serves from the bucket: what R2 gives as the ETag of a
# file put in one piece, as wrangler puts these. Nothing for one it doesn't serve from there.
stored_md5() {
    curl -sI "$SITE/$1" | tr -d '\r' | awk 'tolower($1) == "x-store:" && $2 == "r2" { r2 = 1 } tolower($1) == "etag:" { e = $2 } END { gsub(/^W\/|"/, "", e); if (r2) print e }'
}

# Disk images from before the rename are called Orbito-<version>.dmg; they stay in the feed.
DMGS=("$RELEASES"/Orbito-*.dmg "$RELEASES"/Bezelcut-*.dmg)
if [ ${#DMGS[@]} = 0 ] && [ "${ALLOW_NO_RELEASE:-}" != 1 ]; then
    echo "No release in $RELEASES: /Bezelcut.dmg and /appcast.xml would be missing. Run scripts/release.sh first, or ALLOW_NO_RELEASE=1 to deploy the page alone." >&2
    exit 1
fi

if [ ! -d "$REPO_ROOT/site/node_modules" ]; then
    (cd "$REPO_ROOT/site" && npm ci)
fi
(cd "$REPO_ROOT/site" && npm run build)
rm -rf "$STAGE"
mkdir -p "$STAGE" "$RELEASES"
rsync -a --exclude .DS_Store "$REPO_ROOT/site/dist/" "$STAGE/"

# The rooms the app downloads: there before the app that asks for them is.
"$REPO_ROOT/scripts/upload-rooms.sh"

LATEST=""
[ ${#DMGS[@]} = 0 ] || LATEST="$(ls -t "${DMGS[@]}" | head -1)"
if [ -n "$LATEST" ]; then
    # The feed is rebuilt, and signed with the update key in the keychain, only when a disk image
    # isn't in it yet at its current size. Deploying the page alone reuses the signed feed, so it
    # needs no key (the keychain refuses it to a shell that can't show its prompt).
    stale=0
    [ -f "$RELEASES/appcast.xml" ] || stale=1
    for dmg in "${DMGS[@]}"; do
        entry="url=\"https://bezelcut.com/releases/$(basename "$dmg")\" length=\"$(stat -f %z "$dmg")\""
        grep -qF "$entry" "$RELEASES/appcast.xml" 2>/dev/null || stale=1
    done
    if [ "$stale" = 1 ]; then
        if [ ! -x "$SPARKLE_BIN/generate_appcast" ]; then
            echo "Sparkle's tools aren't built yet: run scripts/bundle-app.sh once." >&2
            exit 1
        fi
        # Keeps the entries already in build/releases/appcast.xml and adds the new disk images.
        "$SPARKLE_BIN/generate_appcast" \
            --download-url-prefix "https://bezelcut.com/releases/" \
            --link "https://bezelcut.com" \
            --maximum-deltas 0 \
            "$RELEASES"
        # generate_appcast keeps the newest few and moves older disk images to old_updates/:
        # list again, so one it moved isn't copied from where it no longer is.
        DMGS=("$RELEASES"/Orbito-*.dmg "$RELEASES"/Bezelcut-*.dmg)
    else
        echo "==> update feed: every release is in it already, kept as signed"
    fi
    # The disk images, into the bucket: each release under its own name, where it never changes,
    # so one the site already serves from the bucket, byte for byte, is left alone. Before the
    # page and the feed, so neither ever points at what isn't there.
    for dmg in "${DMGS[@]}"; do
        name="$(basename "$dmg")"
        if [ "$(stored_md5 "releases/$name")" = "$(md5 -q "$dmg")" ]; then
            echo "==> $name: in the bucket already"
        else
            wrangler r2 object put "$BUCKET/releases/$name" --file "$dmg" --content-type application/octet-stream --remote
        fi
    done
    cp "$RELEASES/appcast.xml" "$STAGE/appcast.xml"
    echo "==> download: $(basename "$LATEST")"
else
    echo "==> no release in $RELEASES yet: the page goes up without a download"
fi

cd "$REPO_ROOT/site"
wrangler deploy
(cd "$REPO_ROOT/site/redirect" && wrangler deploy)

# The latest as Bezelcut.dmg, which every Download button gives. Only now: the app in it asks this
# version of the site for its rooms.
if [ -n "$LATEST" ]; then
    if [ "$(stored Bezelcut.dmg)" = "$(stat -f %z "$LATEST")" ] && [ "$(curl -s https://bezelcut.com/Bezelcut.dmg | shasum -a 256 | cut -d' ' -f1)" = "$(shasum -a 256 "$LATEST" | cut -d' ' -f1)" ]; then
        echo "==> Bezelcut.dmg: in the bucket already"
    else
        wrangler r2 object put "$BUCKET/Bezelcut.dmg" --file "$LATEST" --content-type application/octet-stream --remote
    fi
fi

# Safari plays video only from a server that answers Range with 206 (worker.js does it): check the
# live site does, allowing a few seconds for the new version to reach the edge.
for try in 1 2 3 4 5; do
    code="$(curl -s -o /dev/null -w '%{http_code}' -H 'Range: bytes=0-1' https://bezelcut.com/media/unwalked-raw.mp4)"
    [ "$code" = 206 ] && break
    sleep 3
done
if [ "$code" != 206 ]; then
    echo "/media answers Range with $code, not 206: Safari won't play or seek the videos. See site/worker.js." >&2
    exit 1
fi
echo "==> range requests: 206"

# The download is the latest release, whole, from the bucket. The version before this one can go on
# answering for a few seconds, and the check above doesn't tell them apart: ask again.
if [ -n "$LATEST" ]; then
    for try in 1 2 3 4 5 6 7 8 9 10; do
        live="$(stored Bezelcut.dmg)"
        [ "$live" = "$(stat -f %z "$LATEST")" ] && break
        sleep 3
    done
    if [ "$live" != "$(stat -f %z "$LATEST")" ]; then
        echo "/Bezelcut.dmg is \"$live\" bytes from the bucket, not the $(stat -f %z "$LATEST") of $(basename "$LATEST"). See site/worker.js and the bucket $BUCKET." >&2
        exit 1
    fi
    echo "==> download: $live bytes, from the bucket"
fi

# The old name must answer with a 301 to the same path, or copies of the app from before the
# rename stop finding updates.
moved="$(curl -s -o /dev/null -w '%{http_code} %{redirect_url}' https://orbitostudio.app/appcast.xml)"
if [ "$moved" != "301 https://bezelcut.com/appcast.xml" ]; then
    echo "orbitostudio.app/appcast.xml answers \"$moved\", not a 301 to bezelcut.com. See site/redirect/." >&2
    exit 1
fi
echo "==> orbitostudio.app redirects: 301"
