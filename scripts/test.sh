#!/usr/bin/env bash
# Runs every test: the Rust engine's, then the Swift package's. The Swift tests include
# end-to-end runs of the command-line tool, so the Rust core is built for them first.
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

(cd "$REPO_ROOT/core" && cargo test --workspace)
"$REPO_ROOT/scripts/build-ffi.sh"
(cd "$REPO_ROOT/app" && swift test)
