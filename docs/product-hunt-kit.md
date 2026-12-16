# Bezelcut — Product Hunt Launch Kit (v1.6.1)

Everything needed to submit, promote, and run Bezelcut's Product Hunt launch. Every claim and number is checked against Bezelcut 1.6.1 (tag `v1.6.1`), in Bezelcut's voice (plain, concrete, specific, zero hype).

---

## 1. Product Hunt Listing Fields (Exact Character Limits)

### Name (max 40 chars)
`Bezelcut` *(8 chars)*

### Tagline (max 60 chars)
**Primary (57 chars):**
`Turn any app screen recording into a 3D demo video on Mac`

**Alternates:**
- `Native Mac app & MCP server for 3D app demos. $49 once.` *(55 chars)*
- `Turn screen recordings into 3D app demos on Mac, locally` *(56 chars)*

### Description (max 260 chars)
**Primary (249 chars):**
`Drop in an iPhone, Android, iPad or Mac recording. Bezelcut trims pauses, zooms in on every tap, stages it on a 3D device or studio desk, checks App Store rules and exports every shape locally. Ships with a 33-tool MCP server. Free to use, $49 once.`

### URL
`https://bezelcut.com/?ref=producthunt`
*(Triggers the subtle Product Hunt welcome banner on the site with one-click copy for the `PRODUCTHUNT` launch discount code.)*

### Topics (pick up to 3 on Product Hunt)
1. `Developer Tools`
2. `Mac`
3. `Video`
*(Optional swap if you want broader design reach: replace `Video` with `Design Tools`.)*

### Pricing & Launch Offer
- **Pricing model:** Free options / Paid (`Free to use, $49 once`)
- **Product Hunt Special Offer:**
  - **Offer title:** `25% off Bezelcut for Product Hunt launch week ($36.75 once)`
  - **Promo code:** `PRODUCTHUNT`
  - **What it unlocks:** Lifetime 1.x licence (no watermark, up to 3 Macs, client/commercial work included, 15-day refund, no subscription).
  - **Polar setup (before launch):** In Polar Dashboard → Products → Discounts → Create Discount → Code `PRODUCTHUNT`, `25%` off, one-time, valid for 7–14 days, attached to the Bezelcut Licence product.

### Links to Add on the Listing
- **Website:** `https://bezelcut.com/?ref=producthunt`
- **Free App Store Preview Checker:** `https://bezelcut.com/tools/app-store-preview-checker`
- **MCP Video Agent Reference:** `https://bezelcut.com/mcp-video-agent`

---

## 2. Visual Assets Checklist (in `docs/product-hunt/`)

Upload in this exact order on Product Hunt:

1. **Thumbnail (240×240 px):**
   - `docs/product-hunt/thumbnail-240.png` (crisp static icon) or `docs/product-hunt/thumbnail-240.gif` (the icon with a slow glow behind it, < 2 MB)
2. **Slide 1 — Launch Video (YouTube URL):**
   - Use `promo/out/bezelcut-ph-launch-v3.mp4` (3840×2160, 60 fps, 28.5 s) and upload to YouTube as **Public** (or Unlisted while drafting, switch to Public before 12:01 AM PT).
   - Paste the YouTube URL as the first gallery item so hunters can play it inline.
3. **Slide 2 — Hero / Before → After (`slide-1-hero.png`, 1270×760):**
   - Raw iPhone screen recording → Bezelcut 3D staged demo. "The first export is already good."
4. **Slide 3 — 3D Studio Desks & Realistic Hardware (`slide-2-desks.png`, 1270×760):**
   - Architectural 3D desks (Obsidian Desk, Warm Desk, Ecosystem Desk) + iPhone 18 Pro, foldable iPhone Duo, Pixel 10 Pro, Galaxy S26 Ultra, MacBook, Apple Watch & Studio Display.
5. **Slide 4 — Every Shape in One Click + App Store Rules (`slide-3-formats.png`, 1270×760):**
   - 16:9, 9:16, 4:5, 1:1, App Store previews (886×1920 & 1080×1920, 15–30 s checked), GIF & ProRes 4444 with transparency.
6. **Slide 5 — Built-in 33-Tool MCP Server (`slide-4-mcp.png`, 1270×760):**
   - One-line Claude Code / Cursor setup (`bezelcut-mcp`), live tool workflow, and **Make Videos of My App** on Xcode Simulator.
7. **Slide 6 — Native Speed, Zero Uploads, $49 Once (`slide-5-pricing.png`, 1270×760):**
   - 0 files uploaded, 3.4 s render for a 12.5 s 1080p60 demo on M4 Pro, Free to use, $49 once (3 Macs, no subscription).

---

## 3. Maker's First Comment (Post Within 2 Minutes of Going Live)

> Hey Product Hunt 👋
>
> I'm Sambulo, the solo developer behind Bezelcut.
>
> Every time I finished building a feature for an iOS app, turning a raw screen recording into an App Store preview and a few social clips took longer than I wanted — either wrestling with keyframes in a video editor, paying a recurring subscription for a mockup tool, or having App Store Connect reject a clip for being 14.8 seconds or two pixels off.
>
> So I built **Bezelcut** — a native macOS app (SwiftUI + a Rust/Metal rendering engine) that runs 100% locally on Apple silicon.
>
> **What's inside Bezelcut 1.6:**
> 1. **The first cut is done before you start.** Record an Xcode Simulator, a cabled iPhone/iPad, or any Mac window — or drop in any recording. Bezelcut trims long pauses, moves the camera in on every tap, blurs private test info (emails, keys, card numbers) on-device, and stages your app in its own colours. You can even point **Make Videos of My App (Beta)** at a running Simulator and let Bezelcut play your app and cut a Reel, App Store preview, and website video for you.
> 2. **Procedural 3D hardware & studio desks.** iPhone 18 Pro/Pro Max, foldable iPhone Duo (folds mid-take), Pixel 10 Pro, Galaxy S26 Ultra, MacBook (key the lid open or shut on the timeline), Apple Watch, and Studio Display — plus 16 templates including 7 architectural 3D desks (Obsidian Desk, Warm Desk, Golden Loft, Ecosystem Desk) and looping animated backgrounds (Silk, Flow, Rays, Horizon). All rendered procedurally in Rust/Metal: a 12.5-second 1080p60 demo renders in 3.4 seconds on an M4 Pro.
> 3. **Every shape in one click.** Export App Store previews (886×1920 & 1080×1920, checked against Apple's 15–30 s rules before export), 16:9, 9:16, 4:5, 1:1, README GIFs, PNG stills, and ProRes 4444 with alpha from a single project.
> 4. **Built-in 33-tool local MCP server (`bezelcut-mcp`).** Add it to Claude Code with one command, or to Claude Desktop and Cursor with one click in Settings (any other MCP client takes the JSON), so your coding agent can record a Simulator, detect taps, write local captions, visually inspect rendered contact sheets, and export or open an editable project in Bezelcut.
> 5. **Private & $49 once.** Zero uploads, no account, no analytics. Every feature works free with no time limit (small corner mark on exports). Removing the mark is a one-time $49 licence for up to 3 Macs (commercial/client work included, 15-day refund).
>
> **Launch week offer:** Use code **`PRODUCTHUNT`** at checkout for **25% off** ($36.75 once).
>
> Even if you don't need a 3D demo maker today, there's also a free browser-only App Store Preview Video Checker (nothing is uploaded): https://bezelcut.com/tools/app-store-preview-checker
>
> I'll be around all day — would love to hear what you think, especially if you drop in a recording of your own app!

---

## 4. Anticipated Questions & Ready Replies (Q&A Bank)

### "How is this different from Screen Studio, Matte, or Rotato?"
> Screen Studio is brilliant for desktop screencasts with a cursor, whereas Bezelcut is built primarily around mobile + multi-device app demos (iPhone, foldable iPhone Duo, Pixel, Galaxy, Apple Watch, iPad, MacBook, Studio Display, and Mac windows) with 3D studio desks, App Store Connect validation, and an MCP server.
> Compared to Matte ($96/yr or $199 lifetime) and Rotato, Bezelcut is $49 once for 3 Macs, runs 100% locally in a custom Rust/Metal engine (no account, no uploads), includes automatic tap-zoom + private-info blur + multi-aspect batch export, and ships with a 33-tool local MCP server for AI coding agents.

### "Why Apple silicon / macOS 14+ only? Any Windows or Intel plans?"
> Bezelcut's 3D rendering core is written in Rust on top of Metal (`wgpu`), and its recording, speech-to-text captions, and Vision private-info detection all run natively on Apple silicon so exports stay fast (3.4 s for a 12.5 s 1080p60 clip on M4 Pro) without uploading anything. Focusing on Apple silicon lets a solo dev keep performance and polish tight — no Intel or Windows build planned right now.

### "Wait — if it works with Claude Code, does anything leave my Mac?"
> Bezelcut itself uploads nothing: rendering, tap detection, private-detail blur, and on-device captions all stay local, and there is no account or analytics. The bundled `bezelcut-mcp` server talks locally over stdio to whatever MCP client you already run (Claude Code, Cursor, Claude Desktop, VS Code). Only if you explicitly ask an AI client or enable Claude Code inside Make Videos of My App does that client see the tool outputs/frames you ask it to inspect.

### "Can I really use it free without hitting a paywall?"
> Yes — every single feature, device, 3D desk, 4K60 export, and all 33 MCP tools work in the free download with no time limit and no account. Exports simply include a small "Made with Bezelcut" mark in the corner until you enter a licence key. That way you can run your real app through the full workflow before spending a penny.

### "What does the $49 licence include? What about future updates?"
> One licence covers up to 3 Macs (you can deactivate and move it anytime), commercial and client work, all 1.x updates via the built-in updater, and a 15-day no-questions refund. With code `PRODUCTHUNT` during launch week it's $36.75 once.

### "Wasn't this called Orbito?"
> Yes. Bezelcut was called Orbito until December 2026. It is the same app: licence keys, projects (.orbito files) and settings carry over, and the old site's links lead here.

### "How does the MCP server work?"
> Run one command in Claude Code:
> `claude mcp add bezelcut -- "/Applications/Bezelcut.app/Contents/MacOS/bezelcut-mcp"`
> (or use one-click setup for Claude Desktop / Cursor in Bezelcut › Settings). Your agent gets 33 tools: it can list/record Simulators, play an app with `make_videos_for_app`, detect taps and private info, edit titles/cameras/styles/devices/timelines, inspect rendered frames with `render_contact_sheet`, and export or open the finished `.orbito` project in the app. Full list: https://bezelcut.com/mcp-video-agent

---

## 5. Pre-Launch & Launch-Day Playbook

### Phase A — Pre-Launch (T-5 to T-1 days)
- [x] **Cut & notarise Bezelcut 1.6.1** (live 2026-12-14). For a fix before launch:
  ```bash
  VERSION=1.6.2 ./scripts/release.sh
  ```
  Verify Gatekeeper (`spctl --assess`), verify `samples/sample.mp4` is bundled so "Try Sample" works, and test-install the `.dmg` on a clean drag-to-Applications check.
- [ ] **Create Polar Discount Code:**
  In Polar dashboard, create `PRODUCTHUNT` (25% off, 14-day window or until end of launch week) and verify it works at checkout (`https://buy.polar.sh/polar_cl_MVBE1tMIeI9XySDZPBKv6Hy4R3SfPT4Sk79HG40VYNa`).
- [ ] **Deploy updated site + DMG + Sparkle appcast:**
  ```bash
  ./scripts/deploy-site.sh
  ```
  Verify `https://bezelcut.com/?ref=producthunt` displays the PH welcome banner and copies `PRODUCTHUNT`, `/Bezelcut.dmg` downloads 1.6.1, `/whats-new` shows 1.6, `/mcp-video-agent` shows all 33 tools, and `/tools/app-store-preview-checker` works cleanly.
- [ ] **Upload YouTube launch video:**
  Upload `promo/out/bezelcut-ph-launch-v3.mp4` (4K60, 28.5 s) to YouTube with a clean title (`Bezelcut — Turn any app screen recording into a 3D demo video on Mac`) and link to `https://bezelcut.com/?ref=producthunt` in the description.
- [ ] **Publish Product Hunt Coming Soon (Teaser) page (3–5 days before launch):**
  Upload thumbnail, tagline, and 1–2 teaser slides. Share the teaser link once on X / indie dev Discords so early followers click "Notify me".
- [ ] **Schedule the launch:**
  - **Best days:** **Tuesday, Wednesday, or Thursday** for peak traffic and press/newsletter discovery (or **Saturday/Sunday** if optimising purely for #1 Product of the Day with lower competition).
  - **Exact time:** **12:01 AM PT** (Pacific Time) so Bezelcut gets the full 24-hour leaderboard cycle.

### Phase B — Launch Day Timeline (All Times PT)
- **12:01 AM PT (08:01 AM GMT):** Launch goes live.
  - Immediately verify the listing renders cleanly (thumbnail, YouTube embed, all 5 gallery slides, `bezelcut.com/?ref=producthunt` link, `PRODUCTHUNT` promo offer).
  - Post the **Maker's First Comment** within 2 minutes.
- **12:15 AM – 4:00 AM PT:** The crucial early-ranking window.
  - Post the **X / Twitter launch thread** (native video upload of `bezelcut-ph-launch-v3.mp4` in Tweet 1, PH link in the reply — remember X suppresses external links in Tweet 1!).
  - Share in relevant indie/iOS/Mac communities you genuinely participate in (ask for **feedback**, never ask directly for upvotes — Product Hunt actively penalises upvote solicitation).
  - Reply to **every single comment** thoughtfully within 15–30 minutes.
- **6:00 AM – 10:00 AM PT (US morning wave):**
  - Post a short follow-up on X sharing an interesting detail (e.g. a 15-second clip of the 3D Ecosystem Desk or a real Claude Code `bezelcut-mcp` session) and linking to the PH discussion.
  - Keep monitoring Polar checkout, download logs/Cloudflare analytics, and `support` email for any first-time Mac install or Gatekeeper questions.
- **12:00 PM – 6:00 PM PT:**
  - Share a mid-day update/thank-you tweet with one concrete piece of feedback you heard and already fixed or noted for the next update.

### Phase C — Staggered Launch-Week Rollout (Don't Burn Every Channel on Day 1)
- **Day 1 (Launch Day):** Product Hunt + X Launch Thread
- **Day 2:** Hacker News (`Show HN` — aim for 8:00–10:00 AM ET / 13:00–15:00 GMT, technical Rust/Metal + MCP focus)
- **Day 3:** `r/macapps` + `r/iOSProgramming` / `r/SwiftUI` (lead with the free zero-upload App Store Preview Checker + Bezelcut)
- **Day 4:** `r/ClaudeAI` / `r/cursor` (lead with the 33-tool local `bezelcut-mcp` server + one-line setup)
- **Day 5:** Short 4-sentence pitch emails to iOS/Mac newsletters (iOS Dev Weekly, SwiftLee Weekly, MacStories, TidBITS, Indie Dev Monday)
