# Orbito Launch Pack

Ready-to-paste copy tailored to each channel in Orbito's voice (plain, concrete, specific, zero hype).
Pair every post with a 30–60s video showing: raw 10s recording → drop into Orbito → finished 3D demo + multi-shape export + MCP prompt.

---

## 1. Hacker News — Show HN

**Title (77 chars):**
`Show HN: Orbito – Native Mac app & local MCP server for 3D app demo videos`

**URL:**
`https://orbitostudio.app`

**First comment (post immediately after submitting):**
Hi HN — I built Orbito because every time I shipped an iOS app update, turning a raw Simulator screen recording into an App Store preview and a few social clips meant either wrestling with keyframes in a video editor or paying a recurring subscription for a mockup tool.

Orbito is a native macOS app (SwiftUI + a Rust/wgpu Metal rendering core) that runs 100% locally on Apple silicon:

- **Automatic first pass:** Drop in a recording (or record a running Xcode Simulator, a cabled iPhone/iPad, or a Mac window directly from Orbito). It shrinks dead pauses to a second, detects taps (or reads exact clicks when recorded inside Orbito), zooms the camera onto each tap, and stages your app on a procedural 3D phone (or clean Mac window) in your app's own colours. One Cmd+Z reverts everything.
- **Procedural 3D hardware (no heavy model files):** The iPhone, iPad, Android, and laptop bodies are generated procedurally in Rust with continuous G2 squircle corners, contoured rails, camera optics, and geometric specular anti-aliasing so they adapt to any recording's exact aspect ratio without cropping. On an M4 Pro, a 12.5s 1080p 60fps export renders in ~3.4s (~200 fps).
- **App Store preview validation:** Checks Apple's 886×1920 / 1080×1920 pixel dimensions and 15–30s duration rules before exporting. There's also a free browser-only checker at https://orbitostudio.app/tools/app-store-preview-checker (zero uploads).
- **Local 11-tool MCP server (`orbito-mcp`):** Bundled inside the app so Claude Code, Cursor, Claude Desktop, or VS Code can inspect media, detect taps and private info (emails/keys/cards to blur), generate on-device captions, render contact sheets to visually review framing, and export videos locally.
- **Pricing & privacy:** Every feature works free with no time limit and no account (exports carry a small corner mark). Removing the mark is $49 once for up to 3 Macs, commercial work included, 15-day refund. Nothing is uploaded and there's no analytics.

Happy to answer anything about the Rust/Metal pipeline, procedural squircle/hardware generation, or building an MCP server for video editing.

---

## 2. Product Hunt

**Tagline (58 chars):**
`Turn any app screen recording into a 3D demo video on Mac`

**Short description:**
Drop in a screen recording of your iOS, Android, iPad, or Mac app. Orbito trims pauses, zooms in on every tap, stages it on a 3D phone or clean window, checks App Store preview rules, and exports every shape at once—100% locally on your Mac. Includes a built-in MCP server for Claude Code & Cursor. Free to use, $49 once.

**Topics:**
`Developer Tools`, `Mac`, `Video`, `Design Tools`, `iOS`

**Maker's first comment:**
Hey Product Hunt 👋

I'm Sambulo, the solo developer behind Orbito.

If you've ever finished building a feature and then spent two hours trying to make a decent 15-second demo video (only for App Store Connect to reject it for being 14.8 seconds or 2 pixels off), Orbito is built for you.

**What makes it different:**
1. **The first export is already good.** Record an Xcode Simulator, a cabled iPhone/iPad, or a Mac window—or drop in any video. Orbito trims dead pauses, moves the camera in on every tap, and stages your app in its own colours automatically.
2. **Every shape in one click.** Export App Store previews (886×1920 & 1080×1920, rule-checked before export), 16:9 for YouTube/web, 9:16 for Reels/TikTok, 4:5/1:1, GIFs for GitHub READMEs, and ProRes 4444 with transparency from one project.
3. **Built for AI coding agents.** Ships with a local 11-tool MCP server (`orbito-mcp`) so Claude Code, Cursor, or Claude Desktop can analyse recordings, blur private info, write captions, inspect rendered frames, and cut demos right alongside your code.
4. **Private & $49 once.** Everything runs locally on Apple silicon (no account, no uploads, no analytics). Every feature is free to try with no time limit (small corner mark on exports), and a one-time $49 licence covers 3 Macs with no subscription.

There's also a free browser-based App Store Preview Video Checker if you just want to validate an existing clip: https://orbitostudio.app/tools/app-store-preview-checker

Would love your feedback — especially if you try it on a recording of your own app!

---

## 3. X / Twitter Launch Thread

**Tweet 1 (Attach 45s demo video):**
Every time I shipped an iOS app, making a 15-second demo video took longer than the feature itself.

So I built Orbito — a native Mac app that turns a raw screen recording into a 3D app demo in seconds.

• Auto tap zooms & pause trimming
• Batch export: App Store + 16:9 + 9:16 + GIF
• Built-in local MCP server for Claude Code & Cursor
• 100% offline. Free to use, $49 once (no subscription)

Try it free: https://orbitostudio.app

**Tweet 2 (Attach before/after or back-camera close-up):**
Built with SwiftUI + a custom Rust/Metal engine on Apple silicon.

A 12.5-second 1080p 60fps demo renders in 3.4 seconds on an M4 Pro.

Zero uploads, no account, no analytics. Your unreleased builds never leave your Mac.

**Tweet 3 (Attach MCP terminal snippet or agent demo):**
My favourite part: Orbito ships with a local 11-tool MCP server.

Run one command in Claude Code:
`claude mcp add orbito -- "/Applications/Orbito.app/Contents/MacOS/orbito-mcp"`

Your agent can detect taps, blur private emails/keys, write local captions, inspect rendered frames via contact sheets, and hand you an editable project.

**Tweet 4 (Link to free tool):**
Even if you don't need a 3D demo maker yet, I also put up a free, local browser tool to check if your `.mp4`/`.mov` passes Apple's App Store Connect preview video rules (886×1920, 1080×1920, 15–30s, 500 MB) before uploading:

https://orbitostudio.app/tools/app-store-preview-checker

---

## 4. Reddit Posts (Staggered across Launch Week)

### r/iOSProgramming & r/SwiftUI
**Title:** `I built a free browser App Store preview video checker + a native Mac app that turns Simulator recordings into 3D app demos (no subscription)`

**Body:**
Got tired of App Store Connect rejecting preview uploads for being 14.9 seconds or raw Simulator pixel dimensions, and tired of hand-keyframing 3D mockups every release.

Two things I built that might save you time:

1. **Free browser-only App Store Preview Checker** (nothing gets uploaded — reads metadata locally in JS): https://orbitostudio.app/tools/app-store-preview-checker
   Checks exact iPhone/iPad pixel dimensions (886×1920, 1080×1920, 1200×1600, etc.), 15–30s duration window, container format, and 500 MB ceiling.

2. **Orbito** (native SwiftUI + Rust/Metal Mac app): https://orbitostudio.app
   - Record a running Xcode Simulator or cabled iPhone/iPad directly from the app (logs exact tap coordinates)
   - First pass automatically trims dead pauses, zooms onto each tap, and stages your app on a 3D iPhone
   - Automatically finds & blurs private details (test emails, keys, card numbers) locally on-device
   - Exports App Store previews (checked before export), 16:9, 9:16, 4:5, 1:1, and README GIFs in one go
   - Also ships with a local MCP server for Claude Code / Cursor

Every feature is free to try with no time limit or account (small corner mark on exports); removing the mark is $49 once for 3 Macs. Would love feedback from fellow iOS devs.

---

### r/macapps
**Title:** `Orbito – Native Apple silicon app (SwiftUI + Rust/Metal) that turns screen recordings into 3D app demo videos ($49 one-time, 100% offline)`

**Body:**
Sharing Orbito (https://orbitostudio.app) — a native macOS 14+ app I built for indie developers and designers who need clean app demo videos without subscriptions or cloud uploads.

- **Works with iPhone, Android, iPad, and Mac windows:** Record an Xcode Simulator, a cabled iPhone/iPad, or any Mac window (with click tracking), or drop in any MOV/MP4/screenshot.
- **Fast native Metal rendering:** Renders a 12.5s 1080p 60fps demo in ~3.4s on an M4 Pro.
- **Zero manual keyframes needed:** Automatic pause trimming, tap zooms, beat-snapped music, on-device captions, and local private-info blur.
- **Built-in MCP server:** Works with Claude Code, Claude Desktop, Cursor, ChatGPT, and VS Code locally.
- **Pricing & privacy:** No account, no analytics, zero uploads. Every feature works free (small "Made with Orbito" mark on exports). One-time $49 licence covers 3 Macs and commercial/client work (15-day refund).

Happy to answer questions or hear what's missing for your workflow!

---

### r/ClaudeAI / r/cursor
**Title:** `I built a local 11-tool MCP server inside a native Mac app so Claude Code / Cursor can turn screen recordings into 3D app demo videos`

**Body:**
After shipping a feature with Claude Code, I still had to manually edit a demo video for the changelog, X, and App Store. So I bundled a local MCP server (`orbito-mcp`) inside my native Mac demo video app, Orbito.

Setup in Claude Code is one line:
`claude mcp add orbito -- "/Applications/Orbito.app/Contents/MacOS/orbito-mcp"`

What the agent can do locally (zero uploads, zero cloud video API keys):
- `inspect_media` & `analyze_recording` — detect taps, dead pauses, and private on-screen text (emails, keys, notifications)
- `generate_captions` — local on-device transcription
- `create_project` & `review_project` — build an editable demo and check App Store Connect rules
- `render_frame` & `render_contact_sheet` — visually inspect rendered frames before exporting so text never overlaps the device
- `render_demo` or `open_in_orbito` — export 16:9, 9:16, 4:5, 1:1, App Store sizes, GIF, or ProRes 4444, or pop the project open in the Mac UI for final tweaks

Full tool reference: https://orbitostudio.app/mcp-video-agent
Free to download and test every feature (no account needed): https://orbitostudio.app

---

## 5. Short Press / Newsletter Pitch Email (4 sentences)

**Subject:** `Orbito: Native Mac app (+ local MCP server) that turns Simulator recordings into 3D app demos`

Hi [Name],

I'm an indie developer and just launched **Orbito** (https://orbitostudio.app) — a native SwiftUI + Rust/Metal Mac app that turns an iOS Simulator, cabled iPhone/iPad, or Mac window recording into a 3D app demo video in seconds.

It automatically trims pauses, zooms in on every tap, blurs private test data on-device, validates Apple's App Store preview rules (886×1920 / 15–30s), and ships with a local 11-tool MCP server so Claude Code or Cursor can cut and visually review demos alongside your code.

Everything stays 100% offline with no account; every feature is free to try (with a small corner mark) and a one-time licence is $49 (no subscription). I also built a free browser-only App Store preview validator here: https://orbitostudio.app/tools/app-store-preview-checker

Happy to send a complimentary licence key if you'd like to take it for a spin.

Best,
Sambulo
