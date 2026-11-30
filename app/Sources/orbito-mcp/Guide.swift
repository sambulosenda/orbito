/// What orbito_guide gives an agent before it works on a video: how to work with Orbito, and what
/// a good app demo video is. Matte's agents are given one; this is Orbito's.
let orbitoGuide = """
# Making an app demo video with Orbito

Orbito turns a screen recording of an app (a Simulator, an iPhone, a Mac window, a website) into a
demo video on a 3D device, on this Mac. You work on the project the user has open, live: they
watch each change land in their window, and each is one step in its Edit › Undo, named for you.

## The way to work

1. **orbito_status.** See what's open. Use `open_project` for a recording or a saved project
   (Orbito starts if it isn't running). A recording opens with Orbito's first pass done: long
   pauses shortened, zooms on the taps, and an ending.
2. **Understand the material.** `describe_project` lists the clips, titles, camera moves,
   captions, music and taps, with ids. `render_contact_sheet` shows the whole video at a glance;
   `render_frame` any moment, as the export draws it. Look before you change anything.
3. **Ask, or settle, the brief.** Who is it for, where does it go (App Store preview, a launch
   post, a site's hero, Reels/TikTok), and the one thing it should show. The shape follows the
   destination: 16:9 for the web and YouTube, 9:16 for Reels/TikTok/Shorts, App Store previews
   in their own sizes and 15-30 s long.
4. **Cut first.** `edit_timeline`: keep only what shows the point (op keep takes the recording's
   own seconds, in order: one step for a whole rough cut), close dead air, speed up long waits.
5. **Then the camera, words and sound.** `edit_camera` (or op direct for Orbito's director),
   `edit_title`, `edit_audio`, `edit_captions`, `set_style` (a template sets look, motion,
   placement and ending together).
6. **polish_project**, then **review_project**, and fix what's left. Look again with
   `render_frame` at every issue's time: a check passing isn't the same as the frame looking good.
7. **save_project** when the user wants it kept as a file (Orbito also saves as it goes).

A first pass is never the finish: watch the whole piece (a contact sheet, then frames where
something happens) and critique it as a viewer would before calling it done.

## The craft floor

Every video should meet these:

- **The point in the first two seconds.** The device on screen, doing the thing, or a headline
  that says what it is. No slow build-up.
- **One idea per title, in few words.** Headlines of 2-6 words; a title on screen for at least
  1.5 s plus a moment per word. Large enough to read on a phone (Orbito's review flags smaller).
- **Titles clear of the device**, the frame's edges and (in 9:16) the buttons social apps draw
  over the right side and bottom. Over the app's screen only on a backing (`backing: pill`).
- **Zoom to what's tapped, before it's tapped**, and hold through it: a zoom that starts at the
  tap is late. One zoom per action, not every tap; not shorter than about 1.2 s.
- **No dead air.** A still screen with nothing happening and nothing said is cut or sped up.
- **Never cut through a gesture.** A cut in the middle of a tap or swipe reads as a glitch.
- **An ending that lands:** 1.5-2.5 s on the result after the last action, or an outro card.
- **One or two typefaces**, the same title style throughout.
- **Music under it, not over it:** a voice-over ducks the music; cuts on the beat feel deliberate
  (`edit_timeline` op snap_to_beat once music is in).
- **Captions when someone speaks**: many watch without sound.

## How Orbito counts

- **Times** are seconds of the video from its in point (the intro card not counted), as
  review_project, render_frame and describe_project report them. `keep` ranges and `slip` are
  in the recording's own seconds; `trim` in the edited timeline's.
- **Positions and sizes** are fractions of the frame, from its top left. A title's size is its
  letter height as a fraction of the frame's shorter side (0.075 is a headline). Zoom areas and
  targets are fractions of the *recorded screen*, so a tap's position from describe_project or
  analyze_recording can be used as it is.
- **Undo** takes back only your own steps. Calls with the same `undo_group` are one step. Pass
  `expected_revision` when you act on what you looked at earlier: a change the user made since
  then is reported (STALE_STATE) instead of overwritten.
- **Locked rows** on the user's timeline refuse changes (LOCKED): ask the user to unlock them.
- The user is watching the window. Make changes they'd want to see happen, and say what you did.
"""
