# Bezelcut

Native macOS app for turning screen recordings and iOS Simulator captures into studio-lit 3D app demo videos — rendered locally on Apple silicon with a Rust/Metal (`wgpu`) engine, SwiftUI editor, CLI, and 37-tool MCP server (`bezelcut-mcp`).

Website: [bezelcut.com](https://bezelcut.com) (formerly Orbito).

## Install

Download [Bezelcut.dmg](https://bezelcut.com/Bezelcut.dmg) directly, or install via Homebrew (also links `bezelcut-mcp` onto your `PATH`):

```bash
brew install --cask sambulosenda/tap/bezelcut
```

## Requirements

- macOS 14 Sonoma or later on Apple silicon (`arm64`)
- Xcode / Swift 5.10+ toolchain
- Rust toolchain (`cargo`) for the rendering core
- Node.js 20+ for the marketing site (`site/`)

## Repository Layout

- `core/` — Rust workspace:
  - `crates/engine` — offscreen `wgpu` Metal 3D renderer (procedural & loaded devices, 3D studio desks, spring motion, depth of field, bloom, motion blur, grain, overlays, touch detection)
  - `crates/ffi` — UniFFI bridge exposing zero-copy `IOSurface`-backed rendering to Swift
- `app/` — SwiftPM package (`DemoAnimator`):
  - `Sources/AnimatorKit` — media decoding, preview controller, exporter, tap/activity/privacy detection, captions, project packages (`.orbito`), simulator/device/window recording, `AgentLink` Unix socket IPC
  - `Sources/DemoAnimatorApp` — SwiftUI macOS document-based editor, timeline, director, live agent bridge, Notes (Claude Code)
  - `Sources/orbito-mcp` (`bezelcut-mcp`) — stdio MCP server with 37 tools
  - `Sources/demo-animator-cli` — headless render CLI
  - `Tests/` — unit and integration test suites
- `site/` — Astro website and Cloudflare Worker (`bezelcut.com` + `orbitostudio.app` redirect)
- `docs/` — release notes (`docs/site/`), launch materials, and audits
- `scripts/` — FFI build, app bundling, notarised release, testing, and site deployment

## Building & Testing

Run the full Rust + FFI + Swift test suite:

```bash
./scripts/test.sh
```

Build the FFI static library and Swift bindings after editing Rust code:

```bash
./scripts/build-ffi.sh
```

Bundle `build/Bezelcut.app`:

```bash
./scripts/bundle-app.sh
```

Build the marketing site locally:

```bash
cd site && npm run build
```

## Releases & Deployment

- `./scripts/release.sh` — builds, signs (Developer ID), notarises, and packs `build/releases/Bezelcut-<version>.dmg`
- `./scripts/deploy-site.sh` — builds `site/`, updates Sparkle `appcast.xml` if needed, puts the disk images in the R2 bucket `bezelcut-downloads` (served at `/Bezelcut.dmg` and `/releases/`; a static file may be 25 MiB at most), deploys to Cloudflare Workers, and verifies Range `206` video playback and `orbitostudio.app` `301` redirects
- `./scripts/update-homebrew.sh` — bumps `Casks/bezelcut.rb` in `sambulosenda/homebrew-tap` to the latest DMG version and SHA-256
