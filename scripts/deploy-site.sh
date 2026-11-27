#!/usr/bin/env bash
# Publishes orbitostudio.app: the page in site/, the latest disk image as /Orbito.dmg, every
# release under /releases/, and the update feed /appcast.xml that the downloaded app reads.
#
#   ./scripts/deploy-site.sh
#
# Releases are the disk images in build/releases/ (scripts/release.sh puts each one there). The
# feed is made from them by Sparkle's generate_appcast and signed with the update key in this
# Mac's keychain, the private half of app/Resources/sparkle-public-key.txt. With no release the
# script stops, since every Download button and the app's update check would find nothing:
# ALLOW_NO_RELEASE=1 puts the page up anyway.
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STAGE="$REPO_ROOT/build/site-deploy"
RELEASES="$REPO_ROOT/build/releases"
SPARKLE_BIN="$REPO_ROOT/app/.build/artifacts/sparkle/Sparkle/bin"

if ! ls "$RELEASES"/Orbito-*.dmg >/dev/null 2>&1 && [ "${ALLOW_NO_RELEASE:-}" != 1 ]; then
    echo "No release in $RELEASES: /Orbito.dmg and /appcast.xml would be missing. Run scripts/release.sh first, or ALLOW_NO_RELEASE=1 to deploy the page alone." >&2
    exit 1
fi

python3 "$REPO_ROOT/scripts/site-pages.py"
rm -rf "$STAGE"
mkdir -p "$STAGE" "$RELEASES"
rsync -a --exclude img --exclude wrangler.jsonc --exclude .wrangler "$REPO_ROOT/site/" "$STAGE/"

LATEST="$(ls -t "$RELEASES"/Orbito-*.dmg 2>/dev/null | head -1 || true)"
if [ -n "$LATEST" ]; then
    if [ ! -x "$SPARKLE_BIN/generate_appcast" ]; then
        echo "Sparkle's tools aren't built yet: run scripts/bundle-app.sh once." >&2
        exit 1
    fi
    # Keeps the entries already in build/releases/appcast.xml and adds the new disk images.
    "$SPARKLE_BIN/generate_appcast" \
        --download-url-prefix "https://orbitostudio.app/releases/" \
        --link "https://orbitostudio.app" \
        --maximum-deltas 0 \
        "$RELEASES"
    mkdir "$STAGE/releases"
    cp "$RELEASES"/Orbito-*.dmg "$STAGE/releases/"
    cp "$RELEASES/appcast.xml" "$STAGE/appcast.xml"
    cp "$LATEST" "$STAGE/Orbito.dmg"
    echo "==> download: $(basename "$LATEST")"
else
    echo "==> no release in $RELEASES yet: the page goes up without a download"
fi

cd "$REPO_ROOT/site"
wrangler deploy
