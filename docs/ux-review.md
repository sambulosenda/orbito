# Demo Animator — UI/UX review

Build reviewed: `build/DemoAnimator.app` at commit 0c81554 (8 Nov 2026).
Screenshots: `docs/screenshots/review/` (captured from the app itself, driven through the full flow with a real iPhone 16 Pro Max Simulator recording of Settings, plus a fake "account" recording for privacy).
Compared with: Matte (from its own feature guide; I couldn't drive its window), Screen Studio, Final Cut Pro, CleanShot X, Pixelmator Pro.

## Overall: 6 / 10

The engine is the strongest part of the product: 60 fps preview, 4K export faster than realtime, springs that feel good, a palette taken from the recording, and preview that always matches export. The UI around it has grown one feature at a time. Each feature works on its own, but together they make a long control panel rather than an editor: a single 10-section inspector scroll, a 40 pt timeline that can't show or move most of what's on it, no undo, and controls named after engine parameters instead of what the user is trying to achieve. A first-time user gets to a good export quickly (3 clicks). A user trying to edit a 30-second launch video will struggle.

## Scores by area

| Area | Score | Why |
|---|---|---|
| First run / onboarding | 6 | Clear drop target and ⌘O hint (01, 02), but the whole inspector is live and editable before there is a video, and there's no sample to play with. |
| Layout and hierarchy | 5.5 | The three columns are right, but the inspector is one long scroll of 10 sections. Motion, the core choice, sits at the bottom and repeats the sidebar (03, 21). |
| Visual polish | 6.5 | Native controls and consistent 8/12/16 spacing. Let down by a mid-grey stage, a weak primary button, near-identical preset thumbnails and a cramped timeline (03, 24). |
| Inspector | 5 | Exposes engine knobs (Softness 50%, Light angle −35°, Corner radius 42%) and always shows empty sections ("No taps yet", 03). Editors for titles and moves are long slider lists. |
| Timeline | 4.5 | A single filmstrip. Titles, taps, camera moves and censors appear as dots or bars at most and can't be dragged. Clips can't be selected. No zoom, no lanes (24, 25). |
| Presets / motion feel | 7 | The springs read as premium and hover previews are lovely. But the first paused frame is often an empty background (the entrance hasn't started, 03), and the thumbnails look alike. |
| Editing tools | 5.5 | Split, speed, freeze, cut, titles, camera moves and blur all exist. They're spread across the transport bar, menus and inspector, act on "whatever is under the playhead", and none can be undone. |
| Export flow | 7.5 | 3 clicks from import to file. The sheet is clear, with size estimate, time remaining, Show in Finder, and App Store rules applied automatically (06–09, 11, 12). No saved presets or multi-format batch. |
| Accessibility / keyboard | 4.5 | Space, I/O, ⌘B, ⌘E, ⌘O are good. But preset and format tiles aren't focusable buttons, there's no ⌘Z, no J/K/L or frame stepping, and tertiary text is low-contrast in light mode. |
| Performance feel | 8 | Preview at 60 fps, sliders live, 4K60 export ~realtime. Text scanning takes ~25 s with only a tiny spinner, and every edit reloads the preview with a visible hitch. |

## Top 10 fixes (worst first)

1. **No undo or redo anywhere.**
   *Problem:* Delete Clip, Remove All Taps, deleting a title or move, Reset All Styling and every slider are permanent. The Edit menu has no Undo.
   *Why it matters:* An editor without undo is unsafe to explore in, and exploring is how people find a good look. Every Mac editor (FCP, Pixelmator Pro, Matte) treats undo as table stakes.
   *Fix:* Keep the document state (style, motion, edits, titles, shots, censors, taps, audio, crop) in one value type and register each change with `UndoManager`. Merge a slider drag into one undo step, name each step ("Undo Split", "Undo Change Shadow Softness"), and support ⌘Z / ⇧⌘Z.

2. **The inspector is one 10-section scroll, with the core choices at the bottom.**
   *Problem:* Background, Device, Shadow & Light, Taps, Camera, Text, Intro & Outro, Audio, Privacy and Motion all stack in one column (03, 21, 25, 27). Motion, the most important choice, is last and repeats the sidebar. Text and Camera are below the fold on a 900 pt window.
   *Why it matters:* People can't find features they don't know exist; the inspector reads like a settings dump.
   *Fix:* Use a tabbed inspector like Pixelmator Pro and FCP (segmented control at the top): **Style** (background, device, shadow, reflection), **Motion** (preset + camera moves), **Overlays** (text, cards, taps), **Audio**, **Privacy**. Drop the duplicate Motion picker. Hide sections that are empty until something is added.

3. **The timeline can't show or move what's on it.**
   *Problem:* A 40 pt filmstrip with tap dots, purple move bars and clip dividers (24, 25). Titles, cards, music and censors don't appear at all. Timing is set with "Starts / Lasts" sliders in the inspector, and moves can't be dragged, trimmed or snapped.
   *Why it matters:* Timing is the craft of a demo video. Matte, FCP and Screen Studio all let you work directly on the timeline.
   *Fix:* A collapsible timeline about 120–160 pt tall, with lanes under the video for Text, Camera, Taps, Audio and Privacy. Bars should drag and resize with snapping to the playhead, cuts and taps; double-clicking one opens its inspector. Add pinch / ⌘± zoom and a playhead time readout.

4. **The first frame is often an empty background.**
   *Problem:* On load the playhead sits at the start, where entrance presets (Tilt & Slide, Slide In, Spin Reveal) have the device off-screen or showing its back. Screenshot 03 is a plain gradient; 04 shows the phone's grey back.
   *Why it matters:* The first impression of the product is "nothing happened".
   *Fix:* Autoplay once on import, and whenever paused before the entrance finishes, show the settled frame. Or place the playhead at the preset's hero time (already defined per preset) on load. The timeline thumbnail should match the settled look too.

5. **Keyboard and accessibility gaps.**
   *Problem:*
   - Preset and format tiles respond to clicks only (not focusable, no keyboard selection).
   - The trim handles and timeline bars can't be reached by keyboard.
   - No J/K/L shuttle and no ←/→ frame stepping.
   - Tertiary text (row times, "Phone (automatic)") is around 3:1 contrast in light mode (16, 25).
   *Why it matters:* This breaks Full Keyboard Access and VoiceOver flows and slows down power users. Apple's HIG expects every control to be reachable.
   *Fix:* Turn the tiles into `Button`s with focus rings and arrow-key navigation; give the timeline an accessibility-adjustable trim; add J/K/L, ←/→ (one frame) and ⇧←/→ (one second); use `.secondary` instead of `.tertiary` for anything that carries information.

6. **Controls speak engine, not intent.**
   *Problem:* Softness 50%, Opacity 75%, Light angle −35°, Corner radius 42%, Size 78%, Bounciness "Normal", Speed 1.0×. Each is meaningful, but together they make the user do art direction with sliders.
   *Why it matters:* Screen Studio's success comes from great defaults plus a few named looks. Pixelmator Pro leads with presets and keeps sliders as refinement.
   *Fix:* Add a **Look** strip at the top of the Style tab with 6–8 named styles shown as live thumbnails (Studio, Soft Daylight, Dramatic, Floating, Flat Mockup, Glass Reflection) that set background, shadow, light and reflection together. Fold the individual sliders into an "Adjust" disclosure. Replace the light-angle slider with a direction puck.

7. **Editing acts invisibly on "the clip under the playhead".**
   *Problem:* The transport bar's scissors, gauge, snowflake, trash and ⋯ are small, unlabeled icons (24). Speed and delete apply to whichever clip the playhead is in, but clips can't be selected and nothing shows which one is affected.
   *Why it matters:* People can't predict what a button will do, which makes the editing tools feel risky (and with no undo, they are risky).
   *Fix:* Make clips selectable in the timeline (click selects, with a yellow outline as in Photos and FCP) and show their speed or freeze on the clip. Put the actions in a right-click menu and in a labeled contextual bar ("Split · Speed · Freeze · Delete") shown when a clip is selected. Keep the shortcuts.

8. **The stage wastes space and gives no framing help.**
   *Problem:* A mid-grey backdrop (`underPageBackgroundColor`) surrounds a fixed-size preview that uses about 60% of the stage (03, 05, 24). 9:16 output shows no safe zones for the Reels/TikTok interface.
   *Why it matters:* The canvas is the product; it should feel like a lit stage, not a gap. Social exports are often ruined by platform UI covering titles.
   *Fix:* Use a darker neutral stage in both appearances (as FCP's viewer does) and let the preview fill the available space with a 24 pt margin. Add an optional "Safe Zones" overlay for 9:16 and 4:5 (top ~10%, bottom ~20%) and warn when a title sits inside it.

9. **The primary action is weak, and exporting several formats means repeating the export.**
   *Problem:* Export renders as a quiet toolbar button (it looks disabled in 03 and 13). Each format means reopening the sheet and changing four pickers.
   *Why it matters:* Most launches need 16:9 + 9:16 + App Store. Screen Studio and CleanShot keep exporting to one step.
   *Fix:* Make Export a tinted, prominent button. Add export presets (YouTube 4K, Reels, App Store Preview, GIF for README) and "Export All Selected" to render several aspects in one go. Remember the last settings per project.

10. **Status and error messages are engineer-speak, and long tasks are hidden.**
    *Problem:*
    - Raw errors reach the UI ("Couldn't read the screen: unknownError", "nilError").
    - Tap detection reports itself as "No recorded touch indicators found" (03).
    - The ~25 s privacy scan shows only a small spinner inside the inspector, with no cancel button.
    *Why it matters:* People don't trust tools that fail cryptically, and a long silent task feels like a hang.
    *Fix:* Write human messages with a next step ("Couldn't read text — free up disk space and try again"). Show long tasks in a toolbar activity area with progress and Cancel. Show tap detection only when it finds something ("Found 3 taps — ripples added").

## Smaller notes

- Preset thumbnails all look like the same tilted phone. Show each preset's characteristic moment (Spin Reveal mid-spin, Zoom to Area zoomed), or a faint motion path.
- Format tiles are tiny (about 30 pt glyphs) and the two App Store sizes are easy to confuse; label them "App Store 6.7″" and "App Store 6.5″".
- New titles default to the top-centre and overlap the device (22). Shrink the device or place the title in free space.
- The intro card covers the first ~2.5 s of the recording; Matte shifts the video instead. Make that an option ("Add time before video").
- Detected private regions (39 for one recording) collapse well into three rows (27), but the user can't see where they are. Highlight them on the canvas while the Privacy tab is open.
- The Ripples toggle is on, with a size slider and colour picker, even when there are no taps (03).

## Quick wins (a day or two)

- Prominent tinted Export button; remember export settings.
- Autoplay on import, or show the settled frame when paused before the entrance (fix 4).
- Hide empty sections; only mention tap detection when it finds taps.
- Human-readable errors; Cancel for the privacy scan.
- Make tiles `Button`s with focus; arrow keys, J/K/L, frame stepping; contrast tweaks.
- Label the edit buttons (or a right-click menu) and add tooltips with shortcuts.
- Darker stage, preview fills the available space, safe-zone overlay.
- Smarter default title placement.

## Bigger redesigns (a week or more each)

- Undo/redo built on a single document model (fix 1). Do this first; everything else gets safer afterwards.
- Tabbed inspector with named Looks and an "Adjust" disclosure (fixes 2 and 6).
- A real timeline: lanes, direct manipulation, clip selection, zoom (fixes 3 and 7).
- Export presets and multi-format batch (fix 9).
- A project document (save/reopen a `.demoanimator` file), which also unlocks autosave and Versions.

## How we compare

| | Demo Animator | Matte | Screen Studio | FCP |
|---|---|---|---|---|
| Time to first good export | **3 clicks** | a few clicks | 2 clicks | many |
| Motion quality | **springs, deterministic** | hand-tuned presets + keyframes | auto-zoom on clicks | manual |
| Timeline | single strip | 16 video / 5 text / 6 audio tracks | clips + zoom lane | magnetic, lanes |
| Undo | **none** | yes | yes | yes |
| Inspector | one long scroll | sections + presets | compact, preset-first | tabbed |
| Privacy (detect + blur) | **yes, on device** | censor regions | blur | no |
| Tap visualisation | **detected, auto-zoom** | from scripted takes | from cursor / clicks | no |

The motion and the privacy and tap features are differentiated and good. The editor shell is what holds the experience back.

## Progress since this review (8 Nov 2026)

| Area | Before | Now | What changed |
|---|---|---|---|
| First run / onboarding | 6 | 6.5 | Picking a preset replays it; empty sections collapse; tabs say what needs a recording. |
| Layout and hierarchy | 5.5 | 7 | Tabbed inspector (Style, Motion, Overlays, Audio, Privacy); duplicate preset picker removed. |
| Visual polish | 6.5 | 7.5 | Dark stage, Looks thumbnails, consistent clip actions, clearer format labels. |
| Inspector | 5 | 7 | Named Looks first, sliders as refinement; compact empty states. |
| Timeline | 4.5 | 7.5 | Lanes for text, camera, taps, audio and blurs; drag, resize, snap, zoom; selectable clips. |
| Presets / motion feel | 7 | 7.5 | Presets replay on selection. |
| Editing tools | 5.5 | 8 | Undo/redo everywhere; clip selection with labelled actions and context menus; project files. |
| Export flow | 7.5 | 8.5 | Presets and multi-format batch export; remembered settings. |
| Accessibility / keyboard | 4.5 | 6.5 | Focusable tiles, J/K/L, frame stepping, keys never fire while typing, better contrast. |
| Performance feel | 8 | 8 | Long scans now show progress and can be cancelled. |

**Overall: about 7.6 / 10** (from 6).

Still open: autosave and Versions, reordering clips, keyframe and easing curves for camera moves, a device catalog (laptop, watch, Android), captions from speech, and a VoiceOver pass over the new timeline.
