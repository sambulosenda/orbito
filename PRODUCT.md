# Product

<!-- impeccable:product-schema 1 -->

## Platform

web

The design surfaces this record steers are the website at orbitostudio.app (`site/`). The product itself is a native macOS app (SwiftUI with a Rust rendering core); its interface follows Apple's conventions and takes Matte (matte.app) as its reference for how panels look and work.

## Users

Indie app developers and small app teams, iOS first, with Android and iPad recordings too. They have a working app and need an App Store preview, a launch video or clips for social feeds, and they are not video editors. Designers and marketers on those teams are a secondary audience.

## Product Purpose

Orbito is a Mac app that turns a screen recording of an app into a demo video: the recording goes on a 3D phone, the camera moves to each tap, and the video exports in every shape a store, site or feed needs. Success is a video good enough to post from the first export, made in minutes by someone who has never used a video editor.

## Positioning

In order of weight:

1. **The first export is already good.** A first pass trims long pauses to a second, puts a zoom on each tap, adds an entrance and an exit, and says what it did, with one Undo. Nothing needs a keyframe.
2. **Everything stays on the Mac.** No account, no analytics, no uploads; analysis, captions and rendering run on the device. Exports take about as long as the video (a 15-second 4K clip in about 15 seconds on an M4 Pro).
3. **$49 once, not a subscription.** The closest competitor, Matte, sells yearly or lifetime plans at several times the price.
4. **AI agents can make the videos.** A built-in MCP server lets Claude, Cursor, ChatGPT and VS Code inspect recordings, write captions, build projects and render videos.

## Operating Context

- Recordings come from the iOS Simulator (recorded from inside Orbito, which keeps a tap log), from an iPhone's Screen Recording sent over by AirDrop, or from any MOV, MP4 or screenshot. Recording an iPhone over a cable is in progress for 1.1 and is not shipped.
- Outputs go to App Store Connect (preview sizes 886×1920 and 1080×1920), YouTube and websites (16:9), Reels, Shorts and TikTok (9:16), feed posts (4:5, 1:1), READMEs (GIF) and docs (PNG stills).
- People find and get Orbito at orbitostudio.app: a direct, notarised download (Mac App Store copy parked), licences sold through Polar's checkout, keys managed in Polar's customer portal, updates through the app's own update check (Sparkle).

## Capabilities and Constraints

- **Shipped in 1.0 (28 November 2026):** 39 spring motions (each editable as keyframes), 6 looks, 7 templates, titles with 40 animations, on-device captions, music and voice-over with ducking, camera moves (orbit, push, pull, sweep, zoom to a drawn box), intro and outro cards, private-detail detection and blur, several devices in one video, phone (Pro and Pro Max in four colours), Android phone and tablet bodies, a timeline (cut, speed, freeze), exports up to 4K at 60 fps in HEVC (10-bit optional), H.264 or ProRes 4444 with alpha, GIF and PNG, several shapes at once, and the MCP server with eight tools.
- **Requirements:** macOS 14 or later on Apple silicon.
- **Licensing:** free to use with every feature; exports carry a small "Made with Orbito" mark until a licence is added. A licence is $49 paid once, works on up to three Macs, and can be moved by removing it from one Mac. 15-day refund. Commercial and client work allowed. Teams of five or more get a volume price by quote.
- **Undecided:** whether future major versions (2.0) are included in a licence; launch or seasonal discounts.

## Brand Commitments

- **Name:** Orbito (the parked App Store copy is "Orbito Studio").
- **Voice:** plain, concrete and specific; real numbers over adjectives; no hype; British spelling (licence, colours, centre).
- **Icon:** a plain phone (no camera island, buttons or metal frame, so it shows no one maker's phone) held by an amber orbit ring, on indigo; rendered by the app's own engine (`ShotScript.renderIcon`), files in `app/Resources/AppIcon.png` and `AppIcon.icon`. The ring with its dot alone is the small mark, used in the export watermark.
- **Trademarks:** no Apple marks or iPhone likeness in Orbito's own branding.

## Evidence on Hand

- Real Orbito exports and window captures in `site/media/`, made from three made-up apps (Cairn, Tide, Runnel); the site says they are made up.
- A 12.5-second film made in Orbito from one 10-second recording, rendered in 3.4 s on an M4 Pro (`site/media/film.mp4`).
- Measured export times: 15.5 s (4K, 60 fps, HEVC), 14.5 s (4K, H.264), 4.1 s (1080p, HEVC) for a 15-second, 60 fps recording on an M4 Pro.
- The 39 motion names and descriptions, template names and descriptions, and MCP tool names, all from the app's source.
- **Absent:** customer testimonials, customer or company logos, press, download or user counts, ratings. Nothing of the kind may be invented; proof waits for real material.

## Product Principles

1. **The first export should already be good.** Every feature earns its place by making the default result better, not by adding settings.
2. **Nothing leaves the Mac.** Work, analysis and rendering stay on the device; the only network calls are the licence check and an opt-in update check.
3. **Every claim is checkable.** Numbers are measured, features are shipped, examples are real exports; what isn't true yet isn't said.
4. **Pay once, own it.** No subscription, no account, a watermark rather than a locked feature.
5. **Ready for agents.** What a person can do in the window, an agent should be able to do through the MCP server.
