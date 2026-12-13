# Bezelcut Launch Pack (v1.5.0)

Ready-to-paste copy tailored to each channel in Bezelcut's voice (plain, concrete, specific, zero hype).
For the dedicated Product Hunt checklist, visual asset order, Q&A bank, and launch-day timeline, see [product-hunt-kit.md](product-hunt-kit.md).

Pair every post with `promo/out/bezelcut-ph-launch.mp4` (or a 30–60 s cut showing: raw recording → Bezelcut 3D demo + 3D desk → multi-shape export + MCP prompt).

---

## 1. Product Hunt

**Name:** `Bezelcut`

**Tagline (57 chars — max 60):**
`Turn any app screen recording into a 3D demo video on Mac`

**Description (249 chars — max 260):**
`Drop in an iPhone, Android, iPad or Mac recording. Bezelcut trims pauses, zooms in on every tap, stages it on a 3D device or studio desk, checks App Store rules and exports every shape locally. Ships with a 33-tool MCP server. Free to use, $49 once.`

**Topics (max 3):**
`Developer Tools`, `Mac`, `Video`

**URL:**
`https://bezelcut.com/?ref=producthunt`

**Special Offer:**
`PRODUCTHUNT` — 25% off for launch week ($36.75 once, up to 3 Macs, no subscription).

*(Full Maker's First Comment and Q&A replies are in `docs/product-hunt-kit.md`.)*

---

## 2. Hacker News — Show HN

**Title (76 chars):**
`Show HN: Bezelcut – Native Mac app & local MCP server for 3D app demo videos`

**URL:**
`https://bezelcut.com`

**First comment (post immediately after submitting):**
Hi HN — I built Bezelcut because every time I shipped an iOS app update, turning a raw Simulator screen recording into an App Store preview and a few social clips meant either wrestling with keyframes in a video editor or paying a recurring subscription for a mockup tool.

Bezelcut is a native macOS app (SwiftUI + a Rust/wgpu Metal rendering core) that runs 100% locally on Apple silicon:

- **Automatic first pass (and autonomous Simulator takes):** Drop in a recording (or record a running Xcode Simulator, a cabled iPhone/iPad, or a Mac window directly from Bezelcut). It shrinks dead pauses to a second, detects taps (or reads exact clicks when recorded inside Bezelcut), zooms the camera onto each tap, and stages your app on a procedural 3D device or architectural studio desk in your app's own colours. One Cmd+Z reverts everything. There's also Make Videos of My App (Beta), which can drive an Xcode Simulator itself, restore app state afterwards, and output a Reel, App Store preview, and website clip.
- **Procedural 3D hardware & studio desks (no heavy model files):** iPhone 18 Pro/Pro Max, foldable iPhone Duo (folds mid-take), Pixel 10 Pro, Galaxy S26 Ultra, MacBook, Apple Watch, Studio Display, and 7 architectural 3D desk stages are all generated procedurally in Rust with continuous G2 squircle corners, contoured rails, camera optics, and geometric specular anti-aliasing so they adapt to any recording's exact aspect ratio without cropping. On an M4 Pro, a 12.5 s 1080p 60 fps export renders in ~3.4 s (~200 fps).
- **App Store preview validation:** Checks Apple's 886×1920 / 1080×1920 pixel dimensions and 15–30 s duration rules before exporting. There's also a free browser-only checker at https://bezelcut.com/tools/app-store-preview-checker (zero uploads).
- **Local 33-tool MCP server (`bezelcut-mcp`):** Bundled inside the app so Claude Code, Cursor, Claude Desktop, ChatGPT, or VS Code can record Simulators, detect taps and private info (emails/keys/cards to blur), generate on-device captions, edit titles/cameras/devices/styles/timelines, render contact sheets to visually inspect framing, and export videos locally.
- **Pricing & privacy:** Every feature works free with no time limit and no account (exports carry a small corner mark). Removing the mark is $49 once for up to 3 Macs, commercial work included, 15-day refund. Nothing is uploaded and there's no analytics.

Happy to answer anything about the Rust/Metal pipeline, procedural squircle/hardware/desk generation, or building a 33-tool MCP server for video editing.

---

## 3. X / Twitter Launch Thread

**Tweet 1 (Attach `bezelcut-ph-launch.mp4` natively — put PH link in Tweet 2/reply so X doesn't throttle reach):**
Every time I shipped an iOS app, making a 15-second demo video took longer than the feature itself.

So I built Bezelcut — a native Mac app that turns a raw screen recording into a 3D app demo in seconds.

• Auto tap zooms, pause trimming & 3D studio desks
• Batch export: App Store + 16:9 + 9:16 + GIF
• Built-in 33-tool local MCP server for Claude Code & Cursor
• 100% offline. Free to use, $49 once (no subscription)

Launching Bezelcut 1.5 today ↓

**Tweet 2 (Link to PH + website):**
We're live on Product Hunt today — would love your feedback if you build apps for iOS, Android, or Mac:
[PRODUCT_HUNT_URL]

Or download it free directly (no account needed): https://bezelcut.com/?ref=producthunt
(Use code PRODUCTHUNT this week for 25% off — $36.75 once for 3 Macs.)

**Tweet 3 (Attach a 3D Desk or Ecosystem Desk clip):**
Built with SwiftUI + a custom Rust/Metal engine on Apple silicon.

All hardware (iPhone 18 Pro, foldable Duo, Pixel 10 Pro, Galaxy S26 Ultra, MacBook, Studio Display, Apple Watch) and 3D architectural desks are rendered procedurally.

A 12.5-second 1080p60 demo renders in 3.4 seconds on an M4 Pro. Zero uploads.

**Tweet 4 (Attach MCP terminal snippet or agent demo):**
My favourite part: Bezelcut ships with a local 33-tool MCP server.

One line in Claude Code:
`claude mcp add bezelcut -- "/Applications/Bezelcut.app/Contents/MacOS/bezelcut-mcp"`

Your agent can record a Simulator, detect taps, blur private emails/keys, write local captions, inspect rendered frames via contact sheets, and hand you an editable project.

**Tweet 5 (Link to free tool):**
Even if you don't need a 3D demo maker yet, I also built a free, browser-only tool to check if your `.mp4`/`.mov` passes Apple's App Store Connect preview rules (886×1920, 1080×1920, 15–30 s, 500 MB) before uploading:

https://bezelcut.com/tools/app-store-preview-checker

---

## 4. Reddit Posts (Staggered across Launch Week)

### r/iOSProgramming & r/SwiftUI
**Title:** `I built a free browser App Store preview video checker + a native Mac app that turns Simulator recordings into 3D app demos (no subscription)`

**Body:**
Got tired of App Store Connect rejecting preview uploads for being 14.9 seconds or raw Simulator pixel dimensions, and tired of hand-keyframing 3D mockups every release.

Two things I built that might save you time:

1. **Free browser-only App Store Preview Checker** (nothing gets uploaded — reads metadata locally in JS): https://bezelcut.com/tools/app-store-preview-checker
   Checks exact iPhone/iPad pixel dimensions (886×1920, 1080×1920, 1200×1600, etc.), 15–30 s duration window, container format, and 500 MB ceiling.

2. **Bezelcut** (native SwiftUI + Rust/Metal Mac app): https://bezelcut.com
   - Record a running Xcode Simulator or cabled iPhone/iPad directly from the app (logs exact tap coordinates) — or let **Make Videos of My App (Beta)** drive your Simulator and cut a Reel, App Store preview, and website clip automatically
   - First pass automatically trims dead pauses, zooms onto each tap, and stages your app on a 3D iPhone (or foldable iPhone Duo, MacBook, Studio Display, or 3D studio desk)
   - Automatically finds & blurs private details (test emails, keys, card numbers) locally on-device
   - Exports App Store previews (checked before export), 16:9, 9:16, 4:5, 1:1, and README GIFs in one go
   - Ships with a local 33-tool MCP server for Claude Code / Cursor

Every feature is free to try with no time limit or account (small corner mark on exports); removing the mark is $49 once for 3 Macs. Would love feedback from fellow iOS devs.

---

### r/macapps
**Title:** `Bezelcut 1.5 – Native Apple silicon app (SwiftUI + Rust/Metal) that turns screen recordings into 3D app demo videos ($49 one-time, 100% offline)`

**Body:**
Sharing Bezelcut (https://bezelcut.com) — a native macOS 14+ app I built for indie developers and designers who need clean app demo videos without subscriptions or cloud uploads.

- **Works with iPhone, Android, iPad, Watch, MacBook, Studio Display, and Mac windows:** Record an Xcode Simulator, a cabled iPhone/iPad, or any Mac window (with click tracking), or drop in any MOV/MP4/screenshot.
- **16 templates including 7 architectural 3D studio desks** (Obsidian Desk, Warm Desk, Daylight Desk, Golden Loft, Midnight Studio, Epic Concrete, and Ecosystem Desk pairing a Mac display + MagSafe iPhone) plus looping animated backgrounds (Silk, Flow, Rays, Horizon).
- **Fast native Metal rendering:** Renders a 12.5 s 1080p 60 fps demo in ~3.4 s on an M4 Pro.
- **Zero manual keyframes needed:** Automatic pause trimming, tap zooms, beat-snapped music, on-device captions, and local private-info blur.
- **Built-in 33-tool MCP server:** Works with Claude Code, Claude Desktop, Cursor, ChatGPT, and VS Code locally.
- **Pricing & privacy:** No account, no analytics, zero uploads. Every feature works free (small "Made with Bezelcut" mark on exports). One-time $49 licence covers 3 Macs and commercial/client work (15-day refund).

Happy to answer questions or hear what's missing for your workflow!

---

### r/ClaudeAI / r/cursor
**Title:** `I built a local 33-tool MCP server inside a native Mac app so Claude Code / Cursor can record Simulators and render 3D app demo videos`

**Body:**
After shipping a feature with Claude Code, I still had to manually edit a demo video for the changelog, X, and App Store. So I bundled a local 33-tool MCP server (`bezelcut-mcp`) inside my native Mac demo video app, Bezelcut.

Setup in Claude Code is one line:
`claude mcp add bezelcut -- "/Applications/Bezelcut.app/Contents/MacOS/bezelcut-mcp"`

What the agent can do locally (zero uploads, zero cloud video API keys):
- `list_simulators`, `simulator_app`, `record`, `gesture` & `make_videos_for_app` — launch, play, and record an app on an Xcode Simulator directly
- `inspect_media` & `analyze_recording` — detect taps, dead pauses, and private on-screen text (emails, keys, notifications)
- `generate_captions`, `edit_title`, `edit_callout`, `edit_camera`, `set_style`, `edit_devices`, `edit_timeline`, `edit_audio` — full control over 16 templates (including 3D desks), camera orbits, lens blur, and multi-device scenes
- `polish_project`, `review_project`, `render_frame` & `render_contact_sheet` — check App Store Connect rules and visually inspect rendered frames before exporting so text never overlaps the device
- `export_project`, `render_demo` or `open_in_bezelcut` — export 16:9, 9:16, 4:5, 1:1, App Store sizes, GIF, or ProRes 4444, or pop the project open in the Mac UI for final tweaks

Full tool reference: https://bezelcut.com/mcp-video-agent
Free to download and test every feature (no account needed): https://bezelcut.com

---

## 5. Short Press / Newsletter Pitch Email (4 sentences)

**Subject:** `Bezelcut: Native Mac app (+ 33-tool local MCP server) that turns app recordings into 3D demos`

Hi [Name],

I'm an indie developer and just launched **Bezelcut 1.5** (https://bezelcut.com) — a native SwiftUI + Rust/Metal Mac app that turns an iOS Simulator, cabled iPhone/iPad, or Mac window recording into a 3D app demo video in seconds.

It automatically trims pauses, zooms in on every tap, stages apps on procedural 3D hardware or architectural studio desks, blurs private test data on-device, validates Apple's App Store preview rules (886×1920 / 15–30 s), and ships with a local 33-tool MCP server so Claude Code or Cursor can cut and visually review demos alongside your code.

Everything stays 100% offline with no account; every feature is free to try (with a small corner mark) and a one-time licence is $49 (no subscription). I also built a free browser-only App Store preview validator here: https://bezelcut.com/tools/app-store-preview-checker

Happy to send a complimentary licence key if you'd like to take it for a spin.

Best,
Sambulo
