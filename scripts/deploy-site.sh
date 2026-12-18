#!/usr/bin/env bash
# Publishes bezelcut.com: the page in site/, the latest disk image as /Bezelcut.dmg, every
# release under /releases/, and the update feed /appcast.xml that the downloaded app reads.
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
    mkdir "$STAGE/releases"
    cp "${DMGS[@]}" "$STAGE/releases/"
    cp "$RELEASES/appcast.xml" "$STAGE/appcast.xml"
    cp "$LATEST" "$STAGE/Bezelcut.dmg"
    echo "==> download: $(basename "$LATEST")"
else
    echo "==> no release in $RELEASES yet: the page goes up without a download"
fi

cd "$REPO_ROOT/site"
wrangler deploy
(cd "$REPO_ROOT/site/redirect" && wrangler deploy)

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

# The old name must answer with a 301 to the same path, or copies of the app from before the
# rename stop finding updates.
moved="$(curl -s -o /dev/null -w '%{http_code} %{redirect_url}' https://orbitostudio.app/appcast.xml)"
if [ "$moved" != "301 https://bezelcut.com/appcast.xml" ]; then
    echo "orbitostudio.app/appcast.xml answers \"$moved\", not a 301 to bezelcut.com. See site/redirect/." >&2
    exit 1
fi
echo "==> orbitostudio.app redirects: 301"
