/// What orbito_guide gives an agent before it works on a video: how to work with Orbito, and what
/// makes an app demo video good. Read whole once, or a section at a time (`section`). The numbers
/// in it are the ones Orbito's review checks (AnimatorKit's Review), so what the guide asks for is
/// what review_project holds a video to.
let guideSections: [(title: String, body: String)] = [
    ("Introduction", """
    Orbito turns a screen recording of an app (from a Simulator, an iPhone on a cable, a Mac
    window or a website) into a demo video: the recording plays on a 3D device in a lit studio,
    with titles, captions, music, camera moves and an ending. Everything renders on this Mac.

    You work on the project the user has open in Orbito, live. They watch each change land in
    their window, and each is one step in its Edit › Undo, named for you. So work as a good
    editor sitting beside them would: look before you change anything, change things for a
    reason you can say, and say what you did.

    Two parts follow. Sections 1-7 are how to make a video that's worth watching. Sections 8-14
    are how Orbito works and how its tools count. Read 1-3 before anything else.
    """),
    ("The brief", """
    Before you build, know these. Ask the user what you can't work out; otherwise decide and say
    what you decided.

    - **Who watches it, and where.** The destination sets the shape and length:
      - App Store preview: its own shape (`appstore-886x1920` or `appstore-1080x1920`), 15-30 s
        (the App Store refuses anything outside that), no talk of prices or other platforms.
      - Reels, TikTok, Shorts: 9:16, 10-20 s, the point in the first second.
      - A launch post on X or LinkedIn: 16:9 or 1:1, 15-30 s.
      - A website's hero: 16:9, a loop of 8-15 s, often silent.
      - A walkthrough for users: 16:9, as long as the task takes, captions on.
    - **The one thing it should show.** One feature, one outcome, said in a sentence: "planning a
      week takes three taps". Everything that doesn't serve that sentence goes.
    - **The voice.** Calm and precise, or bold and fast. It sets the music, the motion preset, the
      title animations and the pace.
    - **Brand.** Take the colours from the app itself (look at its screens with render_frame),
      never invent a palette. The background is usually a deep shade or soft tint of the app's
      own accent colour, or Orbito's automatic background, made from the recording's colours.

    With no brief at all: a 16:9 video of about 15-20 s for the web, the app's most interesting
    stretch of the recording, one headline, and an ending that lands.
    """),
    ("How to make it", """
    "Make a video" means all of these, in order. A first pass is the start, never the finish.
    `make_video` with a destination (reels, appStore, website, launch, walkthrough) does them in
    one call and one undo step: the best stretch, a template, a headline, the music, the camera on
    each control tapped, Polish, review and every export shape. Use it for a strong first version,
    look at it, then refine with the steps below.

    1. **Gather.** `orbito_status`; `open_project` for a recording (it opens with Orbito's first
       pass done: long pauses shortened, the director's shots on each control tapped, an ending
       held on the result). `describe_project` lists what's there with ids, the taps' times
       and what each tap was on (`tapped`: its words and area). `analyze_recording` (project
       "live") maps what happens: each screen and its title, every tap and the control it's on
       and the screen it opens, scrolls and where they land, still stretches, and the moments
       most worth a close-up, ranked with why. `render_contact_sheet` shows the whole recording
       at a glance. Look at what happens and when before you decide anything.
    2. **Direct.** Pitch yourself two or three concepts (a fast tour, one feature in depth, a
       before and after) and keep the strongest; the map's first moments are the hero shots,
       and its screens' words are the raw material for the headline (say what the user gets,
       don't paste a label). Then write a board: each shot with its time
       range, the stretch of the recording it shows (recording seconds), the framing and camera
       move, the words on screen, and the beat it lands on. Pick the tempo (section 5).
    3. **Build the board.** `apply_board` takes the board's shots and builds them in one step:
       each shot's stretch of the recording (in order, at its speed) as the cut, its framing by
       Orbito's director (auto, close, wide, a control by its words, or an area), and its words
       as a title (on a backing over a close-up). It refuses a shot it can't frame and changes
       nothing then. Then refine with `edit_timeline`: speed up waits, freeze a frame worth
       reading, slip a clip to show a better moment, roll a cut onto a beat.
    4. **Shape and look.** `set_style`: a template (section 9) sets the look, motion, placement
       and ending together; then a look, a motion preset, the shape.
    5. **Camera, words, sound.** `edit_camera` (or op direct for Orbito's director), `edit_title`,
       `edit_audio`, `edit_captions`. Build the two or three hero moments first and look at each
       full size with render_frame before building the rest.
    6. **Polish and review.** `polish_project` fixes what Orbito knows how to fix: dead air, the
       ending, cuts through a gesture, titles and the device in each other's way, zooms that
       crop the device by a sliver, too many typefaces. Then `review_project` for what's left.
    7. **Critique, fix, look again,** at least twice (section 7).
    8. **Deliver:** `export_project` when the user wants the file.
    9. **Report** (section 14), and offer another pass.

    Group each stage's calls with `undo_group` ("Rough cut", "Titles"), so the user can take a
    stage back in one Undo.
    """),
    ("The craft floor", """
    The minimum before you start polishing, never the finish line. review_project checks the
    ones it can; the rest are yours to look for.

    - **One idea per frame.** Decide what the viewer should notice first in each shot, and build
      the frame around it. Cut what competes: a title that says what the picture already shows,
      a second title fighting the first.
    - **The first second hooks.** Something lands, moves or is revealed in it: the device arriving
      with the app already doing something, or a headline that says what it is.
    - **No dead air.** Never more than about 2 s with nothing new on screen and nothing said
      (Orbito cuts a still stretch to 1 s; at the start, to 0.5 s). A held shot still drifts.
    - **Real footage, real pace.** Show the app at the speed it really runs; speed up only waits
      (loading, typing a long string), never the moment that sells it.
    - **Zoom to what's tapped, before it's tapped,** and hold through it: a zoom that starts on
      the tap is late. A zoom lasts at least 1.2 s, or it flashes by.
    - **Never cut through a gesture.** A cut in the middle of a tap or a swipe reads as a glitch.
    - **The device never grazes the frame's edge.** Either it has room all round, or a close-up
      crops it well past the edge (a tenth of it or more). Just touching, or a sliver cut off,
      reads as a mistake. The device faces the title beside it, never away.
    - **Titles read.** 2-6 words for a headline. On screen long enough to read: half a second plus
      a second for every 15 characters, never under 1.2 s. Large enough on a phone: a headline
      about 0.06-0.09 of the frame's shorter side, nothing under 0.041 (44 px on a 1080 frame);
      captions at least 0.03. Key text stays 7% of the shorter side in from every edge.
    - **Titles stay clear of the device,** or sit on a backing (a pill or a box) when they're over
      the app's screen. A title behind the device is never hidden by it, even for a second while
      the camera pushes in.
    - **9:16 safe area.** Reels, TikTok and Shorts draw over the top 10% and the bottom 20% of a
      vertical video, and the right side: nothing that matters goes there.
    - **One or two typefaces,** used the same way throughout.
    - **The ending lands.** At least 1.5 s on the result after the last thing happens, the device
      leaving, or an outro card. A video that stops on an action feels cut off.
    - **Sound that serves it.** Music under the picture, never over a voice; cuts on the beat.
    - **Captions when someone speaks,** since many people watch without sound.
    """),
    ("Camera craft", """
    The camera is how an Orbito video moves. There are three kinds of move:

    - **The motion preset** (set_style motion): how the device arrives, sways while it plays, and
      leaves. Calm presets (float, tilt-slide) suit most product videos; energetic ones (spin
      reveals, orbits) suit a launch. One preset for the video: it's its style, not a shot.
    - **Zooms** (edit_camera op add, kind zoom): fill the frame with an area of the recorded
      screen. Use `area` [x, y, w, h] for a region (a form, a list, a card), or `target_x`,
      `target_y` with `size` around a tap. Start it about 0.3-0.5 s before the tap and hold it
      through the result. `hold` keeps it close until the next move.
    - **Orbit, push-in, pull-back, sweep** (edit_camera op add, kind ...): whole-scene moves for
      a reveal or an ending. Use them sparingly: one per moment that deserves it.

    Orbito's **director** (edit_camera op direct) makes one flowing move that visits every tap,
    alternating its angle shot to shot, and pulls back wherever going closer would hide a title
    or cut the device off by a sliver. It's the quickest good camera for a recording with taps;
    polish_project uses it when there are no camera moves.

    Rules that hold for every move:

    - Every shot has its own framing, decisively different from the last: a nudge of the same
      framing reads as a mistake, not a cut.
    - A push-in is worth it only if it goes at least a quarter closer.
    - A close-up crops the device well past the frame's edge, or keeps it clear: never just
      touching. review_project checks this through every move.
    - The camera settles before the video ends, on a framing worth ending on.
    - Look at each move frame by frame (render_frame every 0.25 s across it), not only its ends.
    """),
    ("Pace and the beat", """
    Cut to a tempo, with music or without. At 120 BPM a beat is 0.5 s and a bar (4 beats) 2 s;
    at 100 BPM, 0.6 s and 2.4 s. Shots change on a bar or a beat; titles land on a beat; zooms
    start on one.

    - Product demos: 90-110 BPM; calm, a shot every 2-3 bars.
    - Launches and social: 120-130 BPM; a shot every bar or two.
    - A website loop: slow (80-100 BPM), few cuts, long holds.

    With music in the project, `edit_timeline` op snap_to_beat moves the music by less than a beat
    so the most cuts land on its beats, rolls each remaining cut onto the nearest beat (keeping the
    video's length, never cutting through a tap), and starts titles and camera moves on the beat.
    It refuses (NO_BEAT) for music without a steady beat: then cut by eye, on phrases.

    Length: say it in the brief and hold to it. Trim from the middle, never by cutting off the
    ending (section 3).
    """),
    ("Music and sound", """
    - **The user's music first.** Ask for a track when the brief calls for one; Orbito doesn't
      generate music. `edit_audio` op add puts it on the music lane: it starts at 0, loops, fades
      in and out, and ducks under a voice-over, as Orbito adds it. Its beat is found in the
      background for snap_to_beat.
    - **Volume.** Music under a voice sits low (0.3-0.5); music alone around 0.8. A voice-over at
      1. The recording's own sound plays too: `edit_audio` op recording sets its volume (0 mutes
      it, when it's just noise or fights the music).
    - **Shape it to the cut.** The video's big moment lands on a strong beat (a bar line, or where
      the music lifts), and the music ends with the video: fade it out over the last 1-2 s, or
      end the video on the music's own ending.
    - **A voice-over** (`edit_audio` lane voice) is timed to what it describes; transcribe it
      (`edit_captions` op transcribe) for captions.
    - **Silence is fine** for a website loop or an App Store preview many watch muted: then the
      picture must tell the story on its own.
    """),
    ("Looking and critique", """
    review_project catches what can be measured. Looking is the rest of the job.

    - **The whole piece:** `render_contact_sheet` across the video (count 12-24) shows the pacing
      and what each moment is about. Then with `include_cards` to see the intro and outro.
    - **Every seam:** render_frame just before and after each cut, at each zoom's start, middle
      and end, and as each title arrives and leaves.
    - **Every shape it goes out in:** render_frame and review_project with `aspect` (or
      `export_shapes`) for each.

    Critique it as a viewer would, out loud, and fix what you find. Ask:
    - Is the point clear in the first two seconds? Would someone scrolling stop?
    - Does every shot earn its time? Where does it drag; where does it rush?
    - Is anything hard to read: too small, too brief, over the app's screen, behind the device?
    - Does the camera move for a reason each time, and land somewhere worth looking at?
    - Does it end, or just stop?

    Then fix, look again, and critique again: at least two passes. The first pass always has
    something the second catches.
    """),
    ("How an Orbito video is built", """
    - **The scene:** one recording (or several clips of it, back to back) plays on the screen of
      a 3D device in a studio: the device model and size, its finish and placement, the light,
      the background, a reflection. `set_style` changes the look; Orbito picks the device from
      the recording's size (a Mac window or a website shows as the window alone).
    - **The timeline:** the clips (cut from the recording), then titles, captions, camera moves,
      music, voice and sound effects, each on its own row. The in and out points trim the whole.
    - **Cards:** an intro card before the video and an outro card after it, with the app's name,
      a line under it and its icon (`set_style` intro, outro, card_name, tagline, outro_tagline,
      logo). The Launch template turns both on. An outro with a call to action ("Download on the
      App Store") is the usual ending for a launch; the video gets longer by the cards.
    - **The first pass:** opening a recording shortens long pauses, zooms on the taps, and sends
      the device off at the end. It's one undo step, and a starting point.
    - **Rows the user locked** on the timeline refuse changes (LOCKED): ask before going round
      them.
    """),
    ("Templates, looks and motion", """
    A **template** (set_style template) sets the look, the motion, where the device sits and
    the titles go, and the ending, in one step:

    - **Showcase:** the device centred, the recording's own colours, a clean exit. Nothing but the
      app: for a recording that speaks for itself.
    - **Headline:** the device on the right, turned toward a headline on the left (16:9).
    - **Feature:** the device on the left, with a headline and a second line on the right, to say
      what a feature does.
    - **Spotlight:** the device on the left under a low, hard light, a headline on the right:
      dramatic.
    - **Midnight:** the device centred on a dark stage with a floor reflection. Premium, quiet.
    - **Vertical:** 9:16 for Reels, Shorts and TikTok: a big headline over the device.
    - **Launch:** opens and closes on a card with the app's name, the app on a bright background
      between.

    A template's headline starts as stand-in words ("Your headline"): replace them
    (edit_title op set), or delete the title. Orbito asks the user before exporting stand-ins.

    **Looks** (set_style look): Studio (the recording's colours, a soft key light), Daylight
    (bright, airy), Dramatic (low hard light, deep shadow), Floating (hovering over a wide soft
    shadow), Mirror (a dark stage with a glossy floor), Mockup (flat and matte, like a 2D mock-up).

    **Motion presets** (set_style motion): `list_presets` lists all 39, with what each does.
    """),
    ("Words", """
    Every word on screen that isn't spoken is a title (`edit_title`); spoken words are captions
    (`edit_captions`).

    - **Headlines:** 2-6 words, saying what the viewer gets ("Plan your week in seconds"), not
      what the app is called. Size about 0.075 of the frame's shorter side; bold or heavy.
    - **A second line** (smaller, about 0.045) when the headline needs one; never a paragraph.
    - **Place:** x, y are the title's centre as fractions of the frame from the top left.
      Beside the device in 16:9 (the side it faces), above it in 9:16 (below the top 10%).
    - **Layer:** `front` stays put on top while the camera moves; `back` sits behind the device
      (the device can hide it: keep the camera off it while it shows); `3d` is in the scene and
      moves with the camera.
    - **Backing:** `pill` or `box` behind the words, so they read over anything: needed whenever
      a title sits over the app's screen.
    - **Animation:** in and out (`animation_in`, `animation_out`): rise and fade are calm;
      pop-words, words and cascade build a line word by word; typewriter for something typed.
      The arrival lands on a beat.
    - **Timing:** half a second plus a second per 15 characters at least; a headline usually
      stays 2-4 s. Start it once the shot has settled, not mid-move.
    - **Typefaces:** one family (SF Pro is Orbito's default), two at most.
    - **Captions:** `transcribe` from the recording's speech or the voice-overs, or `set_srt`.
      Styles: boldPop, cleanPill, editorial, outline, minimal. In 9:16 they sit above the bottom
      20%.
    """),
    ("The timeline", """
    `edit_timeline` cuts the recording. Titles, camera moves and sounds follow the footage they're
    on, as when the user edits.

    - **keep** takes the stretches of the recording to play, by the recording's own seconds, in
      order: [[2.0, 5.5], [9.0, 12.4]]. One step for a whole rough cut; describe_project gives
      each clip's recording seconds, and analyze_recording where the taps and pauses are.
    - **split** at a time; **delete_range** from-to (the gap closes); **delete_clip** by id.
    - **speed** a clip (0.1-8): for waits only.
    - **freeze** a frame for some seconds: to let a result be read.
    - **slip** a clip by recording seconds: the same place in the video shows earlier or later
      footage (the best moment of a take).
    - **roll** the cut before a clip, to a time or by seconds: one clip gets longer as the other
      gets shorter, and the video keeps its length.
    - **trim** the in and out points (seconds of the edited timeline). To end the video sooner,
      prefer **delete_range** from that moment to the end (any `to` past the end means the end):
      an out point set by hand stays where it is, so Polish won't hold the last frame there.
    - **ending**: how the device leaves (`exit` slide, flip, tumble, drop, push) or stays on the
      last frame (`hold`), and how it arrives (`entrance`). Ending on the result, held, suits a
      video that ends on what the app did; a device leaving suits one that hands over to an
      outro card or a loop. The first pass and some templates leave by dropping out, which ends
      on an empty background: choose it, don't inherit it.
    - **snap_to_beat** with music in (section 5).

    Times are seconds of the video from its in point unless said otherwise; describe_project
    after a cut shows where everything now is.
    """),
    ("Shapes and delivery", """
    - **Shapes** (set_style aspect): 16:9, 9:16, 4:5, 1:1, and the App Store's
      appstore-886x1920 and appstore-1080x1920. Changing it refits titles and captions to the
      new frame; look at it again afterwards.
    - **Several shapes from one video:** review_project with `export_shapes` checks titles and
      the device in each, and render_frame with `aspect` shows any frame in any of them.
    - **App Store previews:** 15-30 s, H.264 at 30 fps (Orbito sets these), the app's own screens
      only.
    - **Saving:** Orbito saves the project as it goes; `save_project` with a path saves it as a
      new .orbito package (a copy of its recordings and media goes with it).
    - **The finished file:** `export_project` writes it as Share does: .mp4, .mov (ProRes 4444,
      for a transparent background), .gif or .png (one frame), in the project's shape or another,
      at 1080p or 4K. It refuses while a template's stand-in words remain, and an App Store
      preview outside 15-30 s. Run review_project (for every shape it goes out in) and look at
      it before exporting, not after. A copy of Orbito without a licence marks the video.
    """),
    ("Working in the user's open project", """
    - **Name the project:** "live" while only one window has a recording, else its own
      "live:<id>" from orbito_status. Never guess between windows.
    - **Each call is one undo step,** named for you ("Claude: Add Title"). Calls with the same
      `undo_group` are one step together, until the user edits something in between.
    - **Undo takes back only yours.** The `undo` tool refuses (USER_EDITED_SINCE) when the newest
      step is the user's: their work is never undone. Ask them instead.
    - **They may change things while you work.** Pass `expected_revision` (every result reports
      `revision`) when you act on something you looked at earlier: if the project has moved on,
      the call fails with STALE_STATE and nothing changes. Look again, then decide.
    - **Every change reports `changed`:** false means it was already so.
    - **Locked rows** refuse changes (LOCKED).
    - **Save only when asked.** Orbito saves as it goes; saving as a new file is the user's call.
    - **Say what you're doing** as you go, in a line, so they can stop you.
    """),
    ("How Orbito counts, and reporting", """
    - **Time:** seconds of the video from its in point, the intro card not counted, as
      review_project, render_frame, describe_project and the editing tools use them. Exceptions:
      `keep` ranges and `slip` are the recording's own seconds; `trim` is the edited timeline's.
    - **Position and size:** fractions of the frame from its top left. A title's size is its
      letter height as a fraction of the frame's shorter side.
    - **The recorded screen:** zoom areas, zoom targets and taps are fractions of the recording's
      own screen from its top left, so a tap's position can be used as a zoom target as it is.

    **Report** at the end, in a few lines: the concept and why; what each pass changed; what the
    review still lists and why it's fine or what it needs from the user; what you'd improve next,
    ranked. Offer another pass.
    """),
]

/// The whole guide, or one section: "contents", a number, or words from a title.
func orbitoGuide(section: String?) -> String {
    let contents = "The Orbito guide, by section (orbito_guide section <number>):\n"
        + guideSections.enumerated().map { "\($0.offset). \($0.element.title)" }.joined(separator: "\n")
    guard let raw = section?.trimmingCharacters(in: .whitespaces).lowercased(), !raw.isEmpty else {
        return "# Making an app demo video with Orbito\n\n" + contents + "\n\n"
            + guideSections.enumerated().map { "## \($0.offset). \($0.element.title)\n\n\($0.element.body)" }.joined(separator: "\n\n")
    }
    if raw == "contents" { return contents }
    let index = Int(raw) ?? guideSections.firstIndex { $0.title.lowercased().contains(raw) }
    guard let index, guideSections.indices.contains(index) else { return "No section “\(raw)”.\n\n" + contents }
    let s = guideSections[index]
    return "## \(index). \(s.title)\n\n\(s.body)\n\n---\n" + contents
}
