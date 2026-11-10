# Orbito (spike)

Turns a screen recording into a demo video: a brandless 3D phone with the recording on its screen,
gradient background, soft shadow, spring motion. Rust core (wgpu/Metal) + Swift host via UniFFI.

## Layout
- `core/crates/engine` – wgpu renderer, procedural phone mesh, motion presets (pure functions of t).
  `cargo run -p engine --release --example still -- <out_dir>` renders PNG stills without Swift.
- `core/crates/ffi` – UniFFI API: `FrameRenderer(settings).renderFrame(t, inputSurface, outputSurface)`.
  Surfaces are IOSurfaceRef pointers; Rust wraps them as Metal textures, so frames are never copied.
- `app/` – SwiftPM: `AnimatorKit` (AVAssetReader -> render -> AVAssetWriter), `demo-animator-cli`,
  `DemoAnimatorApp` (minimal SwiftUI window).

## App

One window: motion presets and formats on the left, live 60 fps canvas with a filmstrip timeline and
trim handles in the centre, an inspector (background, device, shadow and light, motion) on the right,
and Export (⌘E) at the top right. Drop a video on the canvas or press ⌘O. Screenshots: docs/screenshots/.
`./scripts/bundle-app.sh` builds build/Orbito.app.

Screenshots are produced by the app itself: `DEMO_ANIMATOR_SHOTS=docs/screenshots DEMO_ANIMATOR_INPUT=clip.mp4
build/Orbito.app/Contents/MacOS/Orbito`.

## Build & run
    ./scripts/build-ffi.sh
    cd app && swift build -c release
    .build/release/demo-animator-cli in.mov out.mp4 --res 4k --codec hevc --preset spin-reveal
    .build/release/DemoAnimatorApp [clip.mov]      # live preview, motion picker, export

## Test
    ./scripts/test.sh

Runs the engine's tests (`cargo test`) and the Swift package's (`swift test`). The Swift tests
make their own recordings and include end-to-end runs of the command-line tool, comparing
rendered stills; they need a Mac with a GPU and take about a quarter of a minute.

Motion presets (all springs, pure functions of t): tilt-slide, float, parallax-tilt, zoom-to-area,
spin-reveal, slide-in, static. Portrait recordings with a rotation flag are displayed upright.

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
