# Orbito (spike)

Turns a screen recording into a demo video: a brandless 3D phone with the recording on its screen,
gradient background, soft shadow, spring motion. Rust core (wgpu/Metal) + Swift host via UniFFI.

## Layout
- `core/crates/engine` – wgpu renderer, procedural phone mesh, motion presets (pure functions of t).
  `cargo run -p engine --release --example still -- <out_dir>` renders PNG stills without Swift.
- `core/crates/ffi` – UniFFI API: `FrameRenderer(settings).renderFrame(t, inputSurface, outputSurface)`.
  Surfaces are IOSurfaceRef pointers; Rust wraps them as Metal textures, so frames are never copied.
- `app/` – SwiftPM: `AnimatorKit` (AVAssetReader -> render -> AVAssetWriter, plus titles, audio,
  tap and privacy detection), `demo-animator-cli`, `DemoAnimatorApp` (the Mac app, Orbito).

## App

One window, three modes (the control in the toolbar, or View > Style / Edit / Share):

- **Style** – pick how it looks. A tray of templates, 39 motions (searchable) and looks under the
  live canvas; resting the pointer on a card plays it on your recording. Fine-tune has the
  background, device, shadow and light.
- **Edit** – a timeline with the recording's clips (split, cut, speed, freeze, trim), titles and
  cards, camera and device moves, taps, music and sound, and blurs. The inspector (⌥⌘I) has a tab
  for each: Text, Camera, Taps, Audio, Blur. Blur > Find Private Info looks for email addresses,
  phone numbers, keys, card numbers and bank account numbers (IBAN); it does not look for names,
  addresses or passwords.
- **Share** (⌘E) – choose where it's going (YouTube 4K, Website 1080p, Reels & TikTok, Instagram
  Feed, App Store Preview, GIF, poster image) and export one or several at once, or Custom Export
  for one file with your own settings. An export only replaces a file once it has finished.

Drop a recording or screenshot on the window, press ⌘O, or record a running Simulator from the
empty window. A new recording gets a first edit by itself (taps found, zooms suggested); Settings
(⌘,) turns that off. Work is saved as a project (`.orbito`, JSON) that points at the recording;
unsaved changes are also kept aside as you go and offered back if the app didn't quit normally.
Screenshots: docs/screenshots/. `./scripts/bundle-app.sh` builds build/Orbito.app; run that, not
the bare binary, which has no app bundle to take its window style from.

Screenshots are produced by the app itself: `DEMO_ANIMATOR_SHOTS=docs/screenshots DEMO_ANIMATOR_INPUT=clip.mp4
build/Orbito.app/Contents/MacOS/Orbito`.

## Build & run
    ./scripts/build-ffi.sh
    cd app && swift build -c release
    .build/release/demo-animator-cli in.mov out.mp4 --res 4k --codec hevc --preset spin-reveal
    cd .. && ./scripts/bundle-app.sh && open build/Orbito.app [--args clip.mov]

## Release
    ./scripts/release.sh

Builds the app, signs it with a Developer ID (hardened runtime), has Apple's notary service
check it, staples the ticket on and packs `build/Orbito-<version>.dmg`, which is what people
download. The notary credentials are stored once in the keychain; the script's first lines say
how. `NOTARIZE=0` stops once the app is signed, `VERSION=0.2.0` sets the version. Apple silicon
only. It isn't sandboxed and isn't for the Mac App Store: recording a Simulator runs Xcode's own
tool, which a sandboxed app may not.

## Test
    ./scripts/test.sh

Runs the engine's tests (`cargo test`) and the Swift package's (`swift test`). The Swift tests
make their own recordings and include end-to-end runs of the command-line tool, comparing
rendered stills; they need a Mac with a GPU and take about a quarter of a minute.

Motion presets are springs, pure functions of t. There are 39; `demo-animator-cli` with no
arguments lists them with every other option. Portrait recordings with a rotation flag are
displayed upright.

Debug: `DEMO_ANIMATOR_SNAPSHOT=/tmp/p DEMO_ANIMATOR_PRESET=float DemoAnimatorApp clip.mp4` saves two
preview frames and logs the preview frame rate.

## Spike results (M4 Pro, 15 s 1206x2622 60 fps input, full-motion test pattern)
| output          | wall time | throughput |
|-----------------|-----------|------------|
| 4K60 HEVC 40Mb  | 15.5 s    | 58 fps     |
| 4K60 H.264 70Mb | 14.5 s    | 62 fps     |
| 1080p60 HEVC    | 4.1 s     | 219 fps    |

GPU render is ~3.4 ms/frame at 4K with 4x MSAA. The hardware encoder is the bottleneck (~80% of wall time).

## Known gaps
- Mirrored (front camera) transforms are ignored; arm64 only; no mipmaps on the video texture
  (shimmer on fine text when downscaled at 1080p); zoom-to-area always targets the top of the screen.
