# Demo Animator — UX and UI audit for an Apple Design Award

Build audited: branch `observable-models` at `48a5c55` (8 Nov 2026), debug build, macOS 27.
Evidence:
- 25 screenshots captured by the app's own `ShotScript` harness: empty, loaded, portrait, looks, export, batch export, timeline, keys and safe zones, privacy, camera, edits, titles, intro card and taps. Light and dark.
- A read of the SwiftUI code.

The harness draws the window itself, so Liquid Glass (the toolbar, the sidebar and the glass Export button) may not appear as it does on screen. Those points are marked **verify on screen**.

Earlier review: `docs/ux-review.md` (self-scored 7.6 / 10). This audit uses a stricter bar: what an Apple Design Award jury would notice in the first five minutes.

## Verdict

**UX 7 / 10, UI 6.5 / 10. Not yet competitive for an Apple Design Award.**

What's award-grade already:
- The engine: 60 fps live preview that matches the export, deterministic springs, colours picked from the recording.
- On-device privacy detection.
- Tap detection with auto-zoom.
- Batch export to every social and App Store format.

These are a strong **Innovation** story.

What holds the app back:
- **It can't be submitted:** it isn't sandboxed and isn't packaged for the App Store.
- **A few trust breakers:** silent data loss when opening a new file, and no Reduce Motion.
- **The editor is still driven through panels.** Things on the canvas can't be grabbed and moved, timing lives in sliders, and the timeline bars are small and truncated.
- **Little delight around the edges:** the first-run moment, export, and feedback while you edit.

ADA winners feel inevitable. Here the core feels inevitable, but the shell around it still feels assembled.

## Apple Design Award categories

| Category | Now | What a jury sees | What gets it to a winner |
|---|---|---|---|
| Innovation | **8** | GPU device mockups with spring motion, privacy blur that finds text on device, detected taps that drive the camera. Nothing else does all three. | Make the "magic" one click: detect taps, find private info, choose motion and pick a look automatically on import ("Auto-Direct"). |
| Interaction | **6** | Good keyboard coverage and undo. But titles, camera areas and blurs are positioned with sliders or a Redraw… button, not on the canvas. Export blocks the app with a sheet. | Move and resize titles, zoom areas and blurs directly on the canvas. Export in the background. Haptics when timeline items snap. |
| Delight and Fun | **5.5** | The empty first screen asks you to find a file. Five UI animations in the whole app. Export ends with a file path. | A sample project that plays on first launch, a reveal animation when a recording lands, an export finish that previews the result with Share and drag-out. |
| Visuals and Graphics | **6.5** | The rendered output is beautiful. The chrome around it is uneven: mixed weights in the clip bar, truncated lane labels, empty grey Looks tiles, a generic app icon. | A visual polish pass (below), an Icon Composer icon that shows motion, and Liquid Glass verified on screen. |
| Inclusivity | **4.5** | No Reduce Motion support in a motion app. VoiceOver on the timeline isn't verified. Keyboard focus may get trapped in the sidebar. | Respect Reduce Motion everywhere. Do a VoiceOver and Full Keyboard Access pass. Add accessibility labels to every icon. |
| Social Impact | n/a | Not the pitch, but on-device privacy blur ("never leak a customer's email in a demo") is a story worth telling. | Lead the submission with privacy. |

## P0 — blocks the submission or breaks trust

### 1. Can't ship to the App Store
- **Evidence:** `scripts/bundle-app.sh` builds a SwiftPM binary, signs it ad hoc and writes the Info.plist by hand.
  - No sandbox entitlements.
  - No asset catalog.
  - No privacy manifest.
  - Projects store the video's absolute path, which won't work in a sandbox.
- **Why it matters:** ADA entries have to be on the App Store, and sandboxing changes how files are opened and saved.
- **Fix:**
  - Add an Xcode app target, keeping the Swift package as a dependency, with App Sandbox and user-selected read/write file access.
  - Store the recording as a **security-scoped bookmark** (or copy it into a package-format project).
  - Add a `PrivacyInfo.xcprivacy`, an Icon Composer `.icon`, and notarisation.
  - Do this first: it changes the file and project model that everything else depends on.

### 2. Opening a file throws away unsaved work
- **Evidence:** `AppModel.open(_:)` resets the project state with no save prompt. The only prompt is on quit (`applicationShouldTerminate`).
- **Fix (short term):** ask "Save changes to …?" before replacing an edited project.
- **Fix (right fix):** move to `DocumentGroup`, or the `NSDocument` architecture. That gives autosave, Versions, Revert To, tabs, several projects at once, window restoration, and "Edited" in the title bar for free. All are Mac table stakes that a jury would expect, and the app is currently a single `Window`.

### 3. No Reduce Motion
- **Evidence:** no `accessibilityReduceMotion` anywhere. Preset tiles play on hover, playback starts on open, and presets replay on selection.
- **Fix:**
  - When Reduce Motion is on: no autoplay on open or on preset change, no hover playback (show a static "hero" frame), and cross-fades instead of motion in UI transitions.
  - The exported video is the user's content; leave it unchanged.

## P1 — interaction, the biggest UX gains

### 4. Direct manipulation on the canvas
- **Titles:** "Across 50%" and "Down 9%" sliders (22). Dragging the title on the canvas should move it, with snap guides to centre, the thirds and the safe zones.
- **Zoom to Area:** "Area — Redraw…" (25). Show the area as a handle box on the canvas while the move is selected.
- **Blurs:** let people resize and move the blur rectangles on the canvas. Highlight detected regions while the Privacy tab is open.
- **Timing:** "Starts" and "Lasts" sliders sit in the inspector, while the timeline already supports dragging. Replace the sliders with a read-only time range plus nudge steppers (or drop them).

### 5. Export blocks the app
- **Evidence:** the batch export sheet stays modal for the whole render (32.7 s for 4 files, 07–08). The finished state is a raw path (`/Users/…/samples/`) with Show in Finder and Done.
- **Fix:**
  - Export in the background, with progress in the toolbar's activity area (already built for the privacy scan). Keep editing while it runs.
  - When it finishes: a notification, plus a result popover with a playing thumbnail, a **Share** button (AirDrop, Messages, Photos), **drag-out** of the file, and Reveal in Finder.
  - Show the App Store footnote only when App Store is selected.

### 6. The inspector loses context
- The camera-move editor (25) shows Starts / Lasts / Area under the list, with no header naming which move it edits.
- The "Zoom to Area" row wraps onto two lines.
- **Fix:** put a header on the editor ("Zoom to Area · 0:05–0:08") and keep each row on one line (`lineLimit(1)`, with layout priority on the title).

### 7. The App Store export rule only applies inside the sheet
- `ExportSheet.onChange(of: aspect)` switches to H.264 at 30 fps, but only while the sheet is open.
- Picking App Store from the sidebar Format grid keeps HEVC at 60 fps.
- **Fix:** move the rule into `AppModel.aspect`'s `didSet`.

### 8. Keyboard focus can trap playback keys
- **Evidence:** `AppModel.handleKey` ignores keys when the first responder is an `NSTableView` or `NSControl`. The sidebar `List` is a table view.
- So after clicking a preset tile, Space and the arrow keys probably do nothing until you click the canvas. **Verify:** click a preset, then press Space.
- **Fix:** handle playback keys unless a **text** input has focus (`NSText`/`NSTextView` only), or give the canvas focus after picking a preset.

### 9. Defaults that leak into exports
- **Intro card name:** defaults to the literal text "App Name" (`CardSettings.name`). Turn the card on, forget to change it, and the export says "App Name".
- **Fix:** leave the value empty with "App Name" as the prompt, and pre-fill it from the recording's file name or the app in the recording (the status bar or the first screen's title, which on-device text recognition can read).

### 10. Leftover engineer-speak
- Tap import errors show `"\(error)"` raw (`AppModel.swift:608`).
- The Import Tap Log panel's message is a JSON schema.
- "No recorded touch indicators found" still appears.
- **Fix:** plain-language messages that say what to do next. Put the JSON format in Help.

## P2 — visual polish (each item is visible in the screenshots)

1. **Clip action bar weights:** Speed and Freeze are `Menu`s and render larger and bolder than the Split and Delete buttons in every screenshot. Use one style for all four (for example `.menuStyle(.borderlessButton)` with the same font).
2. **Lane labels truncated:** "Came…" in every timeline screenshot. Widen the label column (76 pt is too narrow) or use icons only with tooltips.
3. **Timeline bars:**
   - Bars are 20 pt tall, so labels truncate ("Settings, simp…") and taps are 8 pt dots.
   - Add a lane height setting (S/M/L) and show the full label on hover.
   - The privacy lane is a row of grey blocks with no meaning (27). Colour them and label each one by type (Email, Key, Phone).
4. **Colours fight in the video lane:** the yellow trim frame, the accent-coloured clip selection and the orange/cyan badges all collide in the first clip (30, 31).
   - Use one selection treatment.
   - Make the trim frame thinner when it's not being dragged.
   - Move badges below the frame edge.
5. **Empty Looks tiles:** before a recording is loaded (01, 02) they're blank grey or black boxes, and they look broken. Render them with the built-in sample screen, like the preset tiles already do.
6. **Selection is shown three ways:** a red border, red text and a checkmark (sidebar presets and Looks). Pick two.
7. **Empty-state button:** "Choose File…" is a grey button on a dark stage. Make it prominent, and add **"Try a Sample"** next to it.
8. **Format tiles:** "App Store 886×1920" and "1080×1920" mean nothing to most people. Use "App Store · iPhone" and "App Store · Large iPhone" (or 6.5″ / 6.9″), with the pixel size in the tooltip.
9. **Safe-zone overlay:** a thin red dashed line that's barely visible (28). Shade the unsafe bands (black at about 35% opacity) and label them ("Caption area").
10. **Floating caption:** "A starting point. Fine-tune it below." is right-aligned and floats away from what it describes. Remove it or left-align it as section footer text.
11. **Timeline zoom and collapse icons:** tiny and low-contrast. Use standard 13 pt symbols with `.secondary`.
12. **Liquid Glass (verify on screen):**
    - The toolbar Export button should read as glass-prominent and tinted. In the harness it renders grey.
    - Check the sidebar, the inspector and the timeline's top bar against macOS 26 materials.
    - Let the canvas run edge to edge under the glass toolbar (`backgroundExtensionEffect`).
13. **App icon:** a static phone with list rows (`app/Resources/AppIcon.png`). It doesn't say "motion" and isn't layered for Liquid Glass. Make an Icon Composer icon: a tilted device mid-motion, a motion trail or spring arc, and light and dark variants.
14. **Name:** "Demo Animator" is descriptive but forgettable. Worth a decision before submitting.

## P3 — delight (what separates finalists from winners)

- **First launch:** a sample project already playing, with one coach mark ("Drop your recording here"). Time to first wow: under 5 seconds.
- **Arrival:** when a recording is dropped, the phone flies in with the chosen preset and a soft haptic. The palette swatches animate into place.
- **Haptics** (`NSHapticFeedbackManager`): when items snap to the playhead, cuts or taps; when trim hits its limits; when a clip is split.
- **Auto-Direct:** one button that runs tap detection, privacy detection, a Looks suggestion from the palette, and auto-zoom. Undoable as a single step.
- **Live thumbnails:** the Looks and preset tiles play the user's recording on hover (presets already do; Looks don't).
- **Export finish:** confetti-free, but a 1-second preview loop of the actual file and the Share sheet.

## Already good (keep)

- Undo and redo throughout, with one step per slider drag.
- Tabbed inspector, named Looks, compact empty states ("Open a recording to add …").
- Batch export with presets and remembered settings.
- Palette taken from the recording, live everywhere.
- On-device privacy detection, grouped by type with counts (27).
- Rendering performance: 60 fps preview, and after this week's work only the playhead views redraw during playback.
- Quit-time save prompt with the correct button order.

## Suggested order

1. **Ship blockers:** Xcode target, sandbox and bookmarks, `DocumentGroup` (fixes 1 and 2). About a week.
2. **Inclusivity:** Reduce Motion, VoiceOver and Full Keyboard Access pass, focus fix (3 and 8). 2–3 days.
3. **Quick fixes:** App Store rule, intro default, messages, clip bar, lane labels, Looks placeholders, format names, safe zones (7, 9, 10, P2 items 1–2 and 5–10). 2 days.
4. **Direct manipulation on the canvas** (4). About a week.
5. **Background export with a share-ready finish** (5). 2–3 days.
6. **Delight:** sample project, arrival animation, haptics, Auto-Direct (P3). About a week.
7. **Icon and name.**

After 1–5 I'd expect about UX 8.5 and UI 8. Steps 6–7 are what make it an award candidate.

## Editing gap vs Matte (8 Nov 2026)

Source: Matte 2.0.9 (build 239), installed at `/Applications/Matte.app`. Read from its interface strings and its built-in guide (`CraftGuide.md`); its interface wasn't driven and its code wasn't decompiled. So this lists which commands exist, not how well they work.

| Area | Matte | Demo Animator |
|---|---|---|
| Clips and tracks | Insert Clip, Move Clip to Track / New Track, separate video, text, audio and caption tracks, Split All Tracks, Blade tool, Trim to Playhead | One recording, fixed lanes, Split at Playhead |
| Timing tools | Slip and slide, Ripple Delete, Delete Gap, Duplicate, speed slider, Freeze Frame Here | Speed menu, freeze, cut, delete; Trim Pauses |
| Linked clips | Link Clips into groups that act as one device, move clips into and out of a group, Replace Clip Media (new take, edits kept) | None |
| Keyframes | Camera keyframes and targets, curve editor for easing, Select All Keyframes, nudge | 5 fixed camera moves with an Amount slider |
| Clipboard | Copy and Paste Properties, Text Style and Caption Style | None |
| Markers | Take markers, Rotation markers (portrait/landscape mid-clip) | None |
| Recording | Simulator (Device Hub), live iOS device, Mac screen and window, webcam overlay, screenshots | Import only |
| Mac-recording extras | Keystroke overlay and timeline, cursor designs and smoothing | Tap ripples |
| Built-in AI | "Ask Matte to edit": Claude Code or Codex chat inside the app | None |
| Presets | Save any clip as a preset, camera presets, transition in/out presets | Fixed presets |
| Devices | About 60 frames (iPhone 17 and 18, Air, Duo, iPad Pro, MacBook Pro, iMac, Watch, Galaxy, Pixel), 5 studio lighting setups | Generic phone and iPad |

Where we're ahead: automatic on-device privacy detection, taps detected from recorded indicators, Looks taken from the recording's palette, a preview that matches the export exactly, batch export, and pause trimming.

Worth building, in order: several clips on one timeline (with Insert, Move to Track and Ripple Delete), camera keyframes with a curve editor, Replace Clip Media, Copy and Paste Properties and Text Style, and real device frames. Probably skip: keystrokes, cursor designs, webcam and Mac recording, code clips, and the built-in AI chat.
