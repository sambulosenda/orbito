#!/usr/bin/env bash
# Updates sambulosenda/homebrew-tap (Casks/bezelcut.rb) to the latest Bezelcut-<version>.dmg
# in build/releases/ (or the explicit VERSION=<x.y.z>).
#
#   ./scripts/update-homebrew.sh
#   VERSION=1.8.1 ./scripts/update-homebrew.sh
set -euo pipefail
shopt -s nullglob

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RELEASES="$REPO_ROOT/build/releases"
TAP_URL="${HOMEBREW_TAP_URL:-https://github.com/sambulosenda/homebrew-tap.git}"

if [ -n "${VERSION:-}" ]; then
    DMG="$RELEASES/Bezelcut-$VERSION.dmg"
else
    DMGS=("$RELEASES"/Bezelcut-*.dmg)
    if [ ${#DMGS[@]} = 0 ]; then
        echo "No Bezelcut-*.dmg found in $RELEASES. Run scripts/release.sh first." >&2
        exit 1
    fi
    DMG="$(ls -t "${DMGS[@]}" | head -1)"
    VERSION="$(basename "$DMG" | sed -E 's/^Bezelcut-(.*)\.dmg$/\1/')"
fi

if [ ! -f "$DMG" ]; then
    echo "Missing release DMG: $DMG" >&2
    exit 1
fi

SHA="$(shasum -a 256 "$DMG" | awk '{ print $1 }')"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

git clone --depth 1 "$TAP_URL" "$WORK/tap"
CASK="$WORK/tap/Casks/bezelcut.rb"
if [ ! -f "$CASK" ]; then
    echo "Expected $CASK in $TAP_URL" >&2
    exit 1
fi

python3 - "$CASK" "$VERSION" "$SHA" <<'PY'
import pathlib, re, sys
cask_path, version, sha = pathlib.Path(sys.argv[1]), sys.argv[2], sys.argv[3]
text = cask_path.read_text()
text, n1 = re.subn(r'^  version ".*"$', f'  version "{version}"', text, count=1, flags=re.M)
text, n2 = re.subn(r'^  sha256 ".*"$', f'  sha256 "{sha}"', text, count=1, flags=re.M)
if n1 != 1 or n2 != 1:
    sys.exit(f"Could not update version/sha256 in {cask_path} (matches: {n1}, {n2})")
cask_path.write_text(text)
PY

if git -C "$WORK/tap" diff --quiet -- Casks/bezelcut.rb; then
    echo "==> homebrew-tap already at Bezelcut $VERSION ($SHA)"
    exit 0
fi

git -C "$WORK/tap" add Casks/bezelcut.rb
git -C "$WORK/tap" commit -m "chore: bump bezelcut to $VERSION"
git -C "$WORK/tap" push origin main
echo "==> homebrew-tap updated to Bezelcut $VERSION ($SHA)"
