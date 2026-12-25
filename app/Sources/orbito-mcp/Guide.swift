/// What bezelcut_guide gives an agent before it works on a video: how to work with Bezelcut, and what
/// makes an app demo video good. Read whole once, or a section at a time (`section`). The numbers
/// in it are the ones Bezelcut's review checks (AnimatorKit's Review), so what the guide asks for is
/// what review_project holds a video to.
let guideSections: [(title: String, body: String)] = [
    ("Introduction", """
    Bezelcut turns a screen recording of an app (from a Simulator, an iPhone on a cable, a Mac
    window or a website) into a demo video: the recording plays on a 3D device in a lit studio,
    with titles, captions, music, camera moves and an ending. Everything renders on this Mac.

    You work on the project the user has open in Bezelcut, live. They watch each change land in
    their window, and each is one step in its Edit › Undo, named for you. So work as a good
    editor sitting beside them would: look before you change anything, change things for a
    reason you can say, and say what you did.

    Two parts follow. Sections 1-11 are how to make a video that's worth watching: the brief, the
    steps, a recipe for each destination, openings that hook, the craft, and how to fix what the
    review finds, ending on a worked example. Sections 12-20 are how Bezelcut works and how its
    tools count (16: code clips, for a video with no recording). Read 1-4 before anything else, and 11 to see it done.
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
      own accent colour, or Bezelcut's automatic background, made from the recording's colours.

    With no brief at all: a 16:9 video of about 15-20 s for the web, the app's most interesting
    stretch of the recording, one headline, and an ending that lands.
    """),
    ("How to make it", """
    "Make a video" means all of these, in order. A first pass is the start, never the finish.
    `make_video` with a destination (reels, appStore, website, launch, walkthrough) does them in
    one call and one undo step: the best stretch, a template, a headline, the music, the camera on
    each control tapped (and back out to show what the tap did), callouts, an end card with the
    app's name, Polish, review and every export shape.

    **Start there.** Once the recording is open and you know what happens in it (step 1), call
    `make_video` with the destination, a headline and the app's name; look at what it made; then
    refine with the steps below. Write your own board (steps 2 and 3) when you have a concept
    `make_video` can't make: a different order, a stretch it left out, words on each shot. A
    board gets only what you ask for, so ask for all of it: the camera on what's tapped, an
    ending.

    1. **Gather.** `bezelcut_status`; `open_project` for a recording (it opens with Bezelcut's first
       pass done: long pauses shortened, the director's shots on each control tapped, an ending
       held on the result). `describe_project` lists what's there with ids, the taps' times
       and what each tap was on (`tapped`: its words and area). `analyze_recording` (project
       "live") maps what happens: each screen and its title, every tap and the control it's on
       and the screen it opens, scrolls and where they land, still stretches, and the moments
       most worth a close-up, ranked with why. `render_contact_sheet` shows the whole recording
       at a glance. Look at what happens and when before you decide anything.
       **No recording yet?** Make the take yourself from a running Simulator: `record` op start,
       then play it with `gesture` (op look for a picture of the screen, then tap and swipe at
       0-1 of that picture, looking again after each: the app may still be moving), then
       `record` op stop, which opens it as a project with every touch known and the still time
       between them cut. Text is typed with `gesture` op type after a tap on its field (keep it short: typing is
       slow to watch). Set the app up first (the screen to start on, anything long already typed):
       `gesture` works before a take too. Give each result a beat on screen before the next
       touch. An iPhone Duo folds with `record` op pose, before a take or during it.
       **No app to record at all** (a made-up app, screens not built yet, a watch or a Mac you
       can't film)? Draw the screens with `code_clip` (section 16, Code clips).
    2. **Direct.** Pitch yourself two or three concepts (a fast tour, one feature in depth, a
       before and after) and keep the strongest; the map's first moments are the hero shots,
       and its screens' words are the raw material for the headline (say what the user gets,
       don't paste a label). Then write a board: each shot with its time
       range, the stretch of the recording it shows (recording seconds), the framing and camera
       move, the words on screen, and the beat it lands on. Pick the tempo (Pace and the beat) and
       the opening (Openings that hook).
    3. **Build the board.** `apply_board` takes the board's shots and builds them in one step:
       each shot's stretch of the recording (in order, at its speed) as the cut, its framing by
       Bezelcut's director (auto, close, wide, a control by its words, or an area), and its words
       as a title (on a backing over a close-up). Leave a shot where something is tapped on
       auto: the camera closes in on each tap and pulls back where the close-up would leave out
       what it did. Keep wide for a moment that needs the whole screen: seconds of wide shots
       in a row are a small phone and a still camera (the result says so in a shot's `hint`).
       Pass `app_name` and a 9:16 video of a phone ends on the app's end card. It refuses a shot it can't frame and changes
       nothing then. Then refine with `edit_timeline`: speed up waits, freeze a frame worth
       reading, slip a clip to show a better moment, roll a cut onto a beat.
       Fix the recording itself with `edit_recording`: blur private info (blur_find, or blur_add
       an area), crop or turn footage recorded sideways, add taps, swipes or pinches to footage
       recorded without them, and set how touches look (tap_style).
    4. **Shape and look.** `set_style`: a template (Templates, looks and motion) sets the look, motion, placement
       and ending together; then a look, a motion preset, the shape.
    5. **Camera, words, sound.** `edit_camera` (or op direct for Bezelcut's director), `edit_title`,
       `edit_callout` (a control named where it is pressed), `edit_audio`, `edit_captions`. Build the two or three hero moments first and look at each
       full size with render_frame before building the rest.
    6. **Polish and review.** `polish_project` fixes what Bezelcut knows how to fix: dead air, the
       ending, cuts through a gesture, titles and the device in each other's way, zooms that
       crop the device by a sliver, too many typefaces. Then `review_project` for what's left.
    7. **Critique, fix, look again,** at least twice (Looking and critique; Fixing what review
       finds).
    8. **Deliver:** `export_project` when the user wants the file.
    9. **Report** (How Bezelcut counts, and reporting), and offer another pass.

    Group each stage's calls with `undo_group` ("Rough cut", "Titles"), so the user can take a
    stage back in one Undo.
    """),
    ("Recipes by destination", """
    A starting shape for each destination: change it when the recording or the brief asks. Times
    are the video's. `make_video` with the destination builds a first version of each in one call;
    the board below is what to build when you direct it yourself (`apply_board`).

    **Reels, TikTok, Shorts** (9:16, 10-20 s; most watch muted, and scroll in a second)
    - Concept: one result, fast. The point lands in the first second.
    - Board: the most striking moment first, `close`, with a 3-5 word hook (0-3 s); then the
      steps, 2-3 s each, `auto` (each tap framed); the result last, `wide`, held 1.5 s or more.
    - Look: template Vertical. Music 120-130 BPM, `snap_to_beat`. The hook is the only headline,
      gone by about 3 s; keep words between the top 10% and the bottom 20%.

    **App Store preview** (appstore-886x1920 and appstore-1080x1920, 15-30 s; it autoplays muted
    in search, so the first 3 s carry it)
    - Concept: the app's two or three core jobs, most important first. Its own screens only: no
      prices, other platforms or hands.
    - Board: 4-6 shots of 3-5 s, each one job, each with a short line (2-5 words) that says what
      the user gets; a close-up on the control that does it; the last shot on the result.
    - Look: template Vertical, then the App Store shape. Words carry it; music is optional.
      Hold to 15-30 s or export refuses. Export both sizes.

    **A website's hero** (16:9, an 8-15 s loop, usually silent, beside the page's own headline)
    - Concept: the product in motion, calm. No words on it, or one line on the intro card.
    - Board: 3-4 shots with long holds (3-4 s), mostly `auto` and `wide`; end on a screen like the
      first, so the loop doesn't jump.
    - Look: Showcase or Midnight, a calm motion (float, tilt-slide), 80-100 BPM if there's music.

    **A launch post** (16:9 and 1:1, 15-30 s, for X and LinkedIn)
    - Concept: name it, show three things, call to action.
    - Board: 3-5 shots of 3-4 s, each a feature with its line; cards around them.
    - Look: template Launch with `card_name`, `tagline` and an outro line ("Download on the App
      Store"); bright and fast, 120 BPM. Check the 1:1 too (`export_shapes`).

    **A walkthrough** (16:9, as long as the task takes, for help pages and onboarding)
    - Concept: every step, in order, at a pace someone can follow. Nothing cut that a user needs.
    - Board: one shot per step, `auto`; speed up only the waits; freeze a frame where there's
      something to read.
    - Look: Showcase; captions on (a voice-over, transcribed, or the steps as short lines); in a
      Mac recording the keycaps show the shortcuts.
    """),
    ("Openings that hook", """
    The first second decides whether anyone watches the rest. Something lands, moves or is
    revealed in it. Never open on a still screen, a logo held, a loading spinner or a menu.

    - **The result first.** Open on the finished outcome (the full calendar, the sent invoice) for
      a second or so, then show how. On a board: the last stretch of the recording as shot 1,
      `close`, then the steps from the start.
    - **The tap.** A close-up that lands on the first tap within half a second: shot 1 starts
      just before it, framed on its control.
    - **The problem, in words.** A headline that names the pain over the first shot ("Still
      copying from spreadsheets?"), paid off by the next shots.
    - **The number.** A promise the cut keeps: "Three taps. Done." over shot 1, then exactly
      three taps.
    - **Before and after.** Two shots framed the same way: the old way (or the empty state), then
      the app's result.
    - **The reveal.** The device arrives with motion (a launch's entrance) as the headline lands
      on the first beat. For launches; too slow for Reels.

    Whichever you choose: at most five words, on screen by 0.3 s, and paid off before the end.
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
      (Bezelcut cuts a still stretch to 1 s; at the start, to 0.5 s). A held shot still drifts.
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
      leaving, or an outro card. A video that stops on an action feels cut off. The strongest
      endings show the product with its name: hold on the app with the headline beside or above
      it, or an outro card with the logo beside the name (`layout` logo-left) and the name big
      (`card_text_size` 1.2-1.4); a card with only small words reads as an afterthought. Best:
      `card_background` product, the outro over the app itself (the device eases low and holds
      the last screen, the logo, name and line above it), so the video ends on the product with
      its name. For a launch, a website or an ad, make that outro an end card (`outro_style`
      end_card): the app's icon beside its name, the headline under them (`outro_line`), what to
      do next on a button (`outro_tagline`: "Download free", "Try it free") and the web address
      (`url`). No icon file? Cut one from the recording with `logo_from_recording` (the app's own
      glyph, a website's logo in its header). On a short video keep the card brief
      (`outro_length` 2-2.5).
    - **Sound that serves it.** Music under the picture, never over a voice; cuts on the beat.
    - **Captions when someone speaks,** since many people watch without sound.
    """),
    ("Camera craft", """
    The camera is how a Bezelcut video moves. There are three kinds of move:

    - **The motion preset** (set_style motion): how the device arrives, sways while it plays, and
      leaves. Calm presets (float, tilt-slide) suit most product videos; energetic ones (spin
      reveals, orbits) suit a launch. One preset for the video: it's its style, not a shot.
    - **Zooms** (edit_camera op add, kind zoom): fill the frame with an area of the recorded
      screen. Use `area` [x, y, w, h] for a region (a form, a list, a card), or `target_x`,
      `target_y` with `size` around a tap. Start it about 0.3-0.5 s before the tap and hold it
      through the result. `hold` keeps it close until the next move.
    - **Close-ups on a page or a window** (a website, a Mac app): its words read only when the
      area is about half the screen's width or less: a section (a headline and its paragraph, a
      panel), not the whole width, which is a wide shot. An area fills the frame, up to the
      director's closest (about 3x on a wide recording).
    - **Orbit, push-in, pull-back, sweep** (edit_camera op add, kind ...): whole-scene moves for
      a reveal or an ending. Use them sparingly: one per moment that deserves it.
    - **Custom moves** (edit_camera op add, kind custom): your own keyframes, when no preset is
      the shot. `keys` in seconds of the video, each naming only the values it sets (yaw, pitch,
      roll, zoom, pan_x, pan_y, lens, blur, focus); the rest glide past it. Shape the timing with
      `easing` or a `curve` (a cubic bezier: [0.05, 0.9, 0.3, 1] launches fast and lands soft),
      per key or for the whole move. `hold` keeps the last pose until the next custom move;
      without it the camera blends back to rest over `blend_out`. `target device` moves a device
      instead (yaw, pitch, roll, scale, x, y, depth), on top of its pose: a turn to show its side,
      a lift as a feature lands. A preset is a starting point too: set `custom` true on an orbit
      or a push-in, then `shift` it or change its keys. Look at it with render_contact_sheet.

    Bezelcut's **director** (edit_camera op direct) makes one flowing move in shots: it holds a
    framing, moves fast and lands soft a moment before each tap, framing the control tapped (read
    off the screen) rather than the fingertip; it cuts into some close-ups on the action, turns
    to a new angle shot to shot, lands on the music's beat, and pulls back wherever going closer
    would hide a title or cut the device off by a sliver. It's the quickest good camera for a
    recording with taps; the first pass and polish_project use it. `apply_board` gives it your
    shots instead of the taps: you choose what each shot frames, it shoots it, and Polish, a
    template or a new shape frame your board again rather than replacing it.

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

    `describe_project` gives the music's shape under `music` (a project open in Bezelcut, music
    with a beat): `bars`, `bar_energy` (a digit a bar, 0 quiet to 9 the loudest), `drops` (bar
    lines where it hits after something quieter) and `quiet` stretches. A drop is where the video
    should land hardest: the payoff, the first close-up, the headline. To put one on a moment,
    move the music (`edit_audio` start or source_in), not the picture; calm stretches of the video
    go under the quiet ones. The director punches in on a drop that comes while a close-up holds.

    Length: say it in the brief and hold to it. Trim from the middle, never by cutting off the
    ending (The craft floor).
    """),
    ("Music and sound", """
    - **The user's music first.** Ask for a track when the brief calls for one; Bezelcut doesn't
      generate music. `edit_audio` op add puts it on the music lane: it starts at 0, loops, fades
      in and out, and ducks under a voice-over, as Bezelcut adds it. Its beat is found in the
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
      `describe_project` with include ["motion"] reads how the picture actually moves: each move
      with its speed and whether it eases, the holds between, and moves that start or stop dead,
      overlap, barely change the picture or leave too short a rest. Read it after camera work.
    - Does it end, or just stop?

    Then fix, look again, and critique again: at least two passes. The first pass always has
    something the second catches.
    """),
    ("Fixing what review finds", """
    review_project lists each issue with its kind, its time and what's wrong. polish_project fixes
    most of them in one step (and never rewords anything); what's left, or what you'd rather fix
    your own way:

    - `deadAir`: nothing new for over 2 s. Polish cuts it. Or `edit_timeline` delete_range, or
      speed the clip, or show something there (a zoom, a title).
    - `shortEnding`: under 1.5 s on the result. Polish holds the last frame, unless an out point
      was set by hand: then delete_range from there to the end instead, or `edit_timeline` freeze
      at the end, or ending exit to hand over to an outro card.
    - `briefZoom`: a zoom under 1.2 s. Polish lengthens it. Or `edit_camera` set its duration, or
      delete it.
    - `previewLength`: an App Store preview outside 15-30 s. Not Polish: cut (delete_range, keep)
      or add (freeze a result, slow a clip) until it fits.
    - `cutMidGesture`: a cut through a tap or swipe. Polish puts the gesture back whole. Or
      `edit_timeline` roll the cut clear of it (analyze_recording gives the taps' times).
    - `deviceAtEdge`: the device just past the frame's edge. Polish reframes the zooms,
      re-directs, or makes the device a little smaller. Or go closer (a crop well past the edge)
      or wider (`edit_camera`, or `apply_board` frame wide), or `set_style` device_scale.
    - `deviceTurnedAway`: the device faces away from the title beside it. Polish turns it. Or
      move the title to the side it faces, or a template that pairs them.
    - `tooManyFonts`: Polish sets the titles in the video's main typeface. Or `edit_title` font.
    - `titleBrief`, `titleSmall`: Polish lengthens and enlarges. Or `edit_title` duration (half a
      second plus a second per 15 characters) and size (0.041 at least; a headline 0.06-0.09).
    - `titleOffFrame`, `titleNearEdge`, `titleCovered`: Polish moves it in (out from under the
      bands social apps draw over 9:16). Or `edit_title` x, y: 7% in from each edge, and in 9:16
      the whole title between 0.1 and 0.8 of the height.
    - `titleOnDevice`: Polish moves it clear, or leaves it listed when nowhere is clear. Or put
      it beside or above the device, give it a `backing` and `layer` front, or keep the camera
      wide while it shows.
    - `titlesOverlap`: Polish lets the first leave as the next arrives. Or `edit_title` time,
      duration, or move one.
    - `titleLowContrast`: Polish gives it a backing. Or a darker or lighter `color`.
    - `captionsSmall`, `captionsCovered`, `captionsNearEdge`: Polish enlarges and moves them. Or
      another `edit_captions` style.
    - `calloutAfterTap`, `calloutBrief`: Polish ends the callout just after its tap, or starts it
      earlier. Or `edit_callout` time and duration.
    - `calloutOverTitle`, `calloutOnDevice`: Polish moves the label to the first side where it
      covers no title and has room beside the device. Or `edit_callout` side, or move the title.
    - `closeUpEmpty`: a close-up shows an empty part of the screen (a flat box, a blank canvas)
      for over half a second. Polish leaves it to you: frame what has content (`apply_board`
      another area or control), start the shot later when a scroll brings the content in, or
      frame it wide.

    After any fix: review_project again, and look at the moment with render_frame. A clean review
    is the floor, not the finish.
    """),
    ("A worked example", """
    A 16 s Settings recording with touch dots, for Reels. What an agent does, call by call:

    1. `bezelcut_status`: one window with a recording, so project "live".
    2. `analyze_recording` project "live": screens "Settings" (0-9.9 s) and "General" (9.9-15);
       taps on "General" at 2.0 s, "Privacy & Security" at 5.0 and the General page's
       description at 12.0; still stretches at 8.7-9.9; the moments ranked.
    3. Concept, said in a sentence: every setting is one tap away. Hook: the tap (shot 1 lands on
       "General"). Words from the screens, rewritten: "Every setting, one tap away".
    4. `set_style` template Vertical, undo_group "Look".
    5. `apply_board`, undo_group "Board":
       `[{"from": 0.5, "to": 3.0, "words": "Every setting, one tap away"},
         {"from": 9.8, "to": 11.4, "frame": {"control": "Keyboard"}, "words": "Find it in seconds"},
         {"from": 4.6, "to": 6.2, "frame": "wide", "words": "Find it in seconds"},
         {"from": 11.6, "to": 15.0, "frame": "close"}]`
       It returns each shot as it plays ("close on “General”, 0-2.5 s"), and a short ending to check.
    6. `edit_audio` op add the user's track (lane music), then `edit_timeline` op snap_to_beat.
    7. `polish_project`: it holds the last frame, re-frames the board for how the video is now,
       lines it up with the beat.
    8. `review_project`: nothing listed. `render_contact_sheet` count 12, then render_frame either
       side of each cut. Critique: shot 3 drags; `edit_timeline` speed that clip 1.4. Look again.
    9. `export_project` path ".../Settings Reel.mp4" when the user wants the file, then report:
       the concept, each pass, what's left, what you'd do next.
    """),
    ("How a Bezelcut video is built", """
    - **The scene:** one recording (or several clips of it, back to back) plays on the screen of
      a 3D device in a studio: the device model and size, its finish and placement, the light,
      the background, a reflection. `set_style` changes the look; Bezelcut picks the device from
      the recording's size: the iPhone, Pixel or Galaxy phone it was made on, a tablet, a watch, or for a Mac
      app full screen or a website a laptop, its keyboard in front, and a single Mac window (one
      recorded with Bezelcut's window recorder, or at a size no display has) floating as itself
      (`set_style` device: screen shows the recording alone, laptop (the OLED MacBook Pro 14; or macbook-pro-16, or -notch for the older model), imac-24, studio-display or
      studio-display-xdr (a display on its stand), a phone, watch, watch-ultra or watch-ultra-4;
      iphone-duo is the foldable, posed with `duo_pose`, paired with a cover recording via
      `outer_video` / `outer_video_offset`, and folded over time with `edit_timeline` op fold;
      `device_color` accepts named finishes or `#RRGGBB` for a custom anodised metallic finish,
      `hide_notch` hides the island/notch, `exposure`/`contrast`/`saturation` grade the whole
      frame, and `status_bar`/`browser_frame`/`menu_bar`/`dock`/`screen_padding` composite
      on-screen UI chrome in 3D). Keep a window
      floating: inside a laptop it plays as the laptop's whole screen and reads small.
    - **The timeline:** the clips (cut from the recording), then titles, captions, camera moves,
      music, voice and sound effects, each on its own row. The in and out points trim the whole.
    - **Cards:** an intro card before the video and an outro card after it, with the app's name,
      a line under it and its icon (`set_style` intro, outro, card_name, tagline, outro_tagline,
      logo). The Launch template turns both on. An outro with a call to action ("Download on the
      App Store") is the usual ending for a launch; the video gets longer by the cards.
    - **The first pass:** opening a recording shortens long pauses, frames each tapped control with
      the director's shots, and holds the ending on the result. It's one undo step, and a
      starting point.
    - **A Mac window recorded in Bezelcut** has its pointer drawn by Bezelcut along the path it took
      (smoothed, half as big again as the system's, fading when still; `set_style`
      pointer_scale sizes or hides it) and, when the user turned on Show Keyboard Shortcuts, the
      shortcuts pressed as keycap titles at the bottom (ordinary titles: edit or delete them).
    - **Rows the user locked** on the timeline refuse changes (LOCKED): ask before going round
      them.
    """),
    ("Templates, looks and motion", """
    A **template** (set_style template) sets the look, the motion, where the device sits and
    the titles go, and the ending, in one step:

    - **Showcase:** the device centred, the recording's own colours, an ending held on the result.
      Nothing but the app: for a recording that speaks for itself.
    - **Straight:** the device centred and dead straight, facing the camera square on, no turn
      or tilt: when the user wants the device straight.
    - **Headline:** the device on the right, turned toward a headline on the left (16:9).
    - **Feature:** the device on the left, with a headline and a second line on the right, to say
      what a feature does.
    - **Spotlight:** the device on the left under a low, hard light, a headline on the right:
      dramatic.
    - **Midnight:** the device centred on a dark stage with a floor reflection, orbs drifting up
      behind it. Premium, quiet.
    - **Vertical:** 9:16 for Reels, Shorts and TikTok: a big headline over the device, on a
      drifting aurora.
    - **Launch:** opens and closes on a card with the app's name, the app on a bright, drifting
      background between.
    - **Stage:** the device centred in a plain dark studio with a soft light pool under it.
    - **Epic Concrete:** raw architectural concrete 3D desk with a Studio Display (for wide/Mac
      recordings; adaptive for phones/tablets), optical lens blur, subtle film grain, and a
      multi-shot cinematic camera sequence.
    - **Warm Desk:** oiled dark walnut 3D desk with a MacBook Pro (for wide/Mac recordings), a
      charcoal felt desk mat, warm studio light, and a sweeping multi-shot camera glide.
    - **Daylight Desk:** pale Scandinavian oak 3D desk against a bright daylight plaster wall with
      a clean multi-shot push-in.
    - **Obsidian Desk:** honed dark Nero Marquina slate 3D desk with a stitched black leather mat,
      glowing architectural lamp, rim lighting, reflection and bloom, and keynote camera sweeps.
    - **Golden Loft:** a MacBook Pro in a golden-hour creative loft with smoked oak desk, Venetian blind
      sunset light, brushed brass lamp, terracotta botanical planter, and editorial camera cuts.
    - **Midnight Studio:** pro creator dark studio desk with acoustic slats, dual amber/indigo wall
      bias wash, glowing tungsten lamp, monitor lightbar, and dramatic launch cuts.
    - **Ecosystem Desk:** a MacBook Pro beside a companion iPhone docked on its own MagSafe stand,
      with editorial cuts between both screens. (With two devices every desk does this: the second
      stands on the desk at its real size and gets its own close-up.)
      Any desk stage also accepts `stage_mood` (`auto`, `daylight`, `golden-hour`, `night`) and
      individual prop toggles (`stage_peripherals`, `stage_lamp`, `stage_plant`, `stage_wall_art`).

    - **Lit by hand** (lights with real shadows; more light and pattern in `set_style lights`):
      Blinds, Palm Shade, Morning (with a headline), Poolside, Golden Hour, Neon, Clay (a white clay
      device), Night Reel (9:16, with a headline). The pattern falls on the wall behind a phone; round
      a laptop, on the desk only.
    - **In Hand:** a hand holds the phone and plays its taps, or works a laptop's trackpad.
    - **With shots of their own** (they replace the camera's moves): Keynote (one slow push out of the
      dark), Orbit (an arc round the device), Close-Up (a long lens over the screen, then the
      whole device), Quick Cuts (a cut about every second, for music).
    - **The user's own:** set_style's result lists `user_templates`; use one by its name.
      `save_template` keeps this project's whole scene as one, when they ask for it.

    A template's headline starts as stand-in words ("Your headline"): replace them
    (edit_title op set), or delete the title. Bezelcut asks the user before exporting stand-ins.
    The side-by-side templates (Headline, Feature, Spotlight) suit a phone; a wide recording (a
    website, a Mac app) fills a 16:9 frame, so put its headline on the intro card instead.

    **Looks** (set_style look): Studio (the recording's colours, a soft key light), Daylight
    (bright, airy), Dramatic (low hard light, deep shadow), Floating (hovering over a wide soft
    shadow), Mirror (a dark stage with a glossy floor), Mockup (flat and matte, like a 2D mock-up).

    **Motion presets** (set_style motion): `list_presets` lists all 39, with what each does.

    **Cards** (set_style) open and close the video. Besides a title (the name and a line), a
    card can be a feature list (`features`, ticked in turn under the name), a stat (`stat_value`
    counting up, `stat_label` under it: a strong hook for an intro) or an end card (logo, name,
    the line on a button, `url`: the outro's natural shape). `card_background` scene puts them on
    the scene's own background, moving when it moves, with the device out of the frame while a
    card is up: with an aurora or orbs, the whole video reads as one piece.

    **The background** can move and have depth (set_style):
    - `background_motion`: on colour and gradient backgrounds, aurora (soft fields of its
      colours drifting), silk (satin folds rolling, a sheen on the crests) or flow (its colours
      marbling like slow ink); over anything, sweep (a band of light now and then), rays (soft
      beams fanning down from above), orbs (out-of-focus orbs floating up) or horizon (a glowing
      grid floor running to a horizon: techy, best on dark). It loops over the whole video, so a
      looping hero has no seam. Keep it calm (`background_speed` 0.6-1, `background_intensity`
      below 1 if it pulls the eye): it sits behind the device, it isn't the subject.
    - `parallax` (0-1, new projects 0.6): the background shifts as the camera turns, pans and
      pushes in, as a distant backdrop would, so camera moves read as depth. Leave it on with
      camera moves; at 0 a turning camera makes the backdrop look pasted on.
    - `grain` (0-1): fine film grain; 0.2-0.3 on a dark or soft gradient hides banding.
      `grain_whole_frame` puts it over the device and titles too, for a filmic finish.
    - `vignette` (0-1, `vignette_softness` 0-1): darkens the corners so the eye settles on the
      middle; 0.3-0.5 is gentle. Titles in front stay clear of it.
    - `light_setup` lights the scene as a place would: blinds, window, palm, branches and water
      throw their shapes on the backdrop, the device and the hand; neon, sunset, spotlight and
      three-point are lamps. It dims the studio's own light (`room_light`) so the light tells.
      Use one when the backdrop is plain; a busy picture or a desk of its own needs none.
      `lights` places up to five by hand. `real_shadows` true has the device and hand cast
      their own shadows, on each other too: right with a hand or several devices.
    - `hand` (light, medium, dark; none): a hand holds the phone and its thumb plays the taps;
      a second hand reaches in for the far ones (`hand_second` false: ripples only there).
      `hand_left` for the left hand. `hand_taps` (both, thumb, finger) says whose fingers
      press; `hand_hold` false floats the device, with only a finger reaching in for each tap;
      `hand_both` true puts an open iPhone Duo in two hands, one on each half;
      `hand_times` ([[from, to], …], recording seconds) has the hand reach in to take
      the phone and let go again, in place of holding it throughout: a strong opening is the
      phone alone for a second or two, then the hand coming in. On a 3D laptop it opens the lid,
      then goes on to the trackpad: its finger follows the recording's pointer and presses at
      the clicks, and two fingers push what's scrolled (`hand_trackpad` false: the lid only).
      `hand_types` ([{text, start, speed}]) has both hands type on its keys, with the text as it
      appears on the screen (a Mac window recorded with Let Hands Type Along on brings its own); `hand_touch_screen`
      true has a finger touch the screen in place of the trackpad, each tap by the hand on its side. The
      directed camera then keeps the whole laptop in every shot, from over the deck (not with
      Front On, nor a storyboard: its shots stay as you framed them); with a camera of your own keep it 15-35 degrees down (from straight ahead the arm hides the
      screen) and don't zoom into the screen as it clicks. 3D phones, iPads and laptops only. Suits a hands-on demo; leave it off for
      App Store previews, which may show only the app.

    **A glow round the device** (set_style `glow` 0.5-0.8; `glow_color` defaults to the app's accent,
    which describe_project reports as `accent`, read off the recording): a soft
    halo of light behind the device that hugs it through every move. On a dark background it's the
    difference between a device placed on a backdrop and one lit on a stage; on a light one, leave
    it off.

    **A rendered scene** (set_style `scene`): a photographed-looking desk (a display, a laptop, a
    phone on a stand, daylight through a window) with the recordings on its screens, in place of
    the 3D devices. `scene` names the shot, "desk/front_push" and the like; each is a camera move
    of five or six seconds, and the picture holds on its last frame when the video runs longer, so
    trim the recording to about the shot's length. The main recording takes the screen of its
    shape (a Mac recording the display, a phone's the phone); a second device's recording
    (edit_devices) takes the other, and a screen with none stays dark. `scene_screen` forces the
    main one; `scene_brightness` sets the screens (0.9). In a scene the device's look, the
    background, the camera moves, tap ripples and callouts aren't drawn (titles, captions, cards
    and sound are), and a project with blurred regions won't render: take them off first.
    `scene: none` goes back to the devices.

    **The camera and the light** (set_style): `camera_orbit` (-180 to 180, 180 behind) and
    `camera_tilt` (-85 to 85) place the camera round the devices for the whole video, under any
    camera move; `camera_distance`, `camera_focal` and `camera_pan_x/y` frame it. `lens_blur` with
    `focus_on` [x, y] (what's there comes into focus) gives depth; a second device further back
    goes soft. `studio` picks the light (halo: big round softboxes in a dark room);
    `light_as_background` shows that studio behind the devices, swinging round as the camera
    orbits; `light_brightness`, `light_contrast`, `light_turn` and `light_tilt` shape it. A
    product-shot look: studio halo, light_as_background, contrast 1.3, a second phone turned to
    its back, the camera at orbit 30-40 with lens_blur 0.4 focused on the front phone.

    **A face cam** (set_style `face_cam`: a video of the presenter): a bubble in a corner over
    everything, the cards too, unmoved by the camera; its sound goes on the Voice row, so the
    presenter is heard, and music set to duck dips under it as under any voice-over. Put it
    in the corner away from the device and the titles (`face_cam_corner`); 0.22-0.3 of the frame's
    height (`face_cam_size`) reads as a person without competing with the app. It runs from the
    video's start for as long as its video. Callouts' labels and Front titles don't avoid it, so
    keep them on the other side.

    **The user's brand** (bezelcut_status `brand_kit`; set_style `apply_brand`): when they have a
    kit, put every video they make in it before you polish: their font on every word, their
    colours on the background and cards, their accent on callouts, taps and caption highlights,
    their logo on the cards (and in the corner if they want it). Polish after: a light primary can
    leave white words hard to read, and Polish fixes that. Pass `brand_*` to try a variant on one
    video; `save_brand` changes their kit for every project, so only when they ask.
    """),
    ("Words", """
    Every word on screen that isn't spoken is a title (`edit_title`); spoken words are captions
    (`edit_captions`).

    - **Headlines:** 2-6 words, saying what the viewer gets ("Plan your week in seconds"), not
      what the app is called. Big: 0.09-0.11 of the frame's shorter side, heavy, on two lines of
      two or three words ("Hit every\ntarget") so it can be large without running into the
      device. A small headline above a shrunken device is the weakest layout there is. Templates
      fade a white headline into the app's accent, top to bottom, where it stands out from the
      background (edit_title `gradient_color` does it by hand).
    - **A second line** (smaller, about 0.045) when the headline needs one; never a paragraph.
    - **Place:** x, y are the title's centre as fractions of the frame from the top left.
      Beside the device in 16:9 (the side it faces), above it in 9:16 (below the top 10%). In
      16:9 the Headline and Feature templates do this for you, for a phone and also for a wide
      device (a laptop or a floating window): device in one half, turned toward the words, the
      headline on two lines in the other. Prefer them to a headline centred above the device.
      In a video of 7 s or more a template's headline is two titles, over the opening and again
      over the ending, so the camera can close in between: change the words in both.
    - **Layer:** `front` stays put on top while the camera moves; `back` sits behind the device
      (the device can hide it: keep the camera off it while it shows); `3d` is in the scene and
      moves with the camera.
    - **Backing:** `pill` or `box` behind the words, so they read over anything: needed whenever
      a title sits over the app's screen. `lines` hugs each line (social captions, a highlighter);
      `backing_gradient_color`, `backing_opacity`, `backing_border` and `backing_corner` make
      badges (opacity 0 with a border is an outline badge).
    - **Presets:** `edit_title` op `presets` lists whole looks (Bezelcut's and the user's own):
      font, size, colours, background and animation together. Pass `preset` with add or set
      (other settings in the same call adjust it); `all` styles every title at once, and op
      `match_style` copies one title's look (`from_id`) onto others. Keep one look per role:
      every headline alike, every label alike. The user's saved presets are their house style:
      prefer them when there are any.
    - **Animation:** in and out (`animation_in`, `animation_out`): rise and fade are calm;
      pop-words, words and cascade build a line word by word; typewriter for something typed.
      The arrival lands on a beat.
    - **Timing:** half a second plus a second per 15 characters at least; a headline usually
      stays 2-4 s. Start it once the shot has settled, not mid-move.
    - **Typefaces:** one family (SF Pro is Bezelcut's default), two at most.
    - **Captions:** `transcribe` from the recording's speech or the voice-overs, or `set_srt`.
      `style` with a preset: boldPop, cleanPill, editorial, outline, minimal, karaoke (a box
      jumps to each spoken word), socialLines (a white box hugging each line), highlighter,
      smokeGlass, gradientPill, subtitle, neon, mono, punchYellow, or a look the user saved
      (by name; prefer theirs). Match the titles: a rounded, heavy title wants karaoke or boldPop,
      a serif one editorial. In 9:16 they sit above the bottom 20%. Read what transcribing heard
      (`list`) and fix misheard words with `edit` (index, text); `density` splits the lines again,
      3 words a line for punchy Reels, 8 or more for a walkthrough.
    - **Callouts** (`edit_callout`) point at a control rather than sit in the frame: an outline
      round it on the device's screen, its name on a label beside the device, and a line between,
      all pinned to the control as the device turns and the camera moves. Use one where the viewer
      must see *what* is pressed (a setting, a menu item, a small button); a headline says *why*.
      - `make_video` points out what's tapped itself (every step of a walkthrough, two or three
        in shorter videos); `label_taps` puts one on every tap's control, named from its words: the fastest way to
        make a walkthrough readable. Then trim it: two or three callouts on the taps that matter
        beat one on every tap (`delete` the rest).
      - Each leads up to its tap (1.5-2.5 s, enough to read) and leaves just after it, when the
        screen changes: an outline left up rings whatever slides under it.
      - Labels are short: the control's own name ("Privacy & Security"), or a 2-4 word action
        ("Turn on backups"). Rename with `set` text.
      - `spotlight` dims the rest of the screen: for the one moment that matters most, once.
      - Keep them clear of titles: a label goes on the side the control is nearer; put the
        headline on the other side, or set `side`.
      - Callouts ride the Titles row: switching it off or locking it covers them too.
    """),
    ("More devices", """
    `edit_devices` works on Device 2, 3… (and a face cam) as `edit_timeline` and the canvas do on
    Device 1.

    - **add** a recording or screenshot as another device (`layout` arranges them all), or with
      `after` (a clip's id) as the next clip on that same device: one phone showing one screen,
      then another. A device's clips share its place, look and motion.
    - **set** where it stands (x, y, z in device heights), its turn, size, `style` (screen: the
      recording alone), which `device` it is and its `device_color` (as `set_style`'s, for this
      device), name, when it shows and for how long; `linked` makes it move with Device 1.
    - **split**, **delete_part**, **speed**, **freeze** cut a device's own recording, at a time on
      its clip, without touching Device 1's.
    - **move** gives any device a move of its own (no id: Device 1): it eases to a turn, a shift or
      a zoom over `duration` and holds it. One or two per device; they read as deliberate.
    - **list** shows each device: place, style, clips with their parts, moves.
    """),
    ("Code clips", """
    A code clip is a screen Bezelcut draws from a web page you write, filmed at a device's screen
    size and played like a recording: on Device 1, on a device of its own, or after another clip
    on the same device. Use them when there's nothing to record: an app that's only an idea, a
    screen not built yet, the watch or Mac version. Everything else (devices, camera, titles,
    music, review) works on them as on a recording.

    **Make one.** `code_clip` op create: `name`, `source` (a whole HTML document; CSS and JS
    inline; no network), `controls`, `size`, `duration`, `place`. With no project, place
    new_project opens a window playing it as Device 1. Look at the filmstrip it returns every
    time; fix with op edit (exact find/replace) rather than sending the page again; op update
    changes `values`, the name, length or size. A page error comes back with its line, and
    nothing changes.

    **Sizes** (CSS pixels you lay out in; the movie is 2-3.75x that): iphone 402×874,
    iphone-pro-max 440×956, iphone-duo 669×951 (the foldable opened), iphone-duo-cover 466×678,
    watch 208×248, watch-ultra 211×257, laptop 1512×982 (the whole Mac screen, menu bar
    included), mac-window 1200×800 (a window floating as itself), pixel-10-pro 427×952,
    galaxy-s26-ultra 384×832. Bezelcut puts it on that device, as it would a recording that size.

    **Time.** The page runs on the clip's clock, frame by frame: CSS animations and
    transitions, `animation-delay`, Web Animations, `setTimeout`, `setInterval` and
    `requestAnimationFrame` all keep its time, so time things with them as you would on the web.
    Or define `function render(t, controls)`: called every frame with the clip's seconds, for
    anything worked out from time (`bezelcut.ease(from, to, t)` is 0 before `from`, 1 after `to`,
    eased between). `bezelcut.duration` is the clip's length. The clock starts at 9:41 on
    9 September.

    **Controls** are what anyone would change about the clip later, in Bezelcut's inspector or by
    asking an agent: its words (a title, a name), its colours (the accent), a number (a count, a
    speed), a choice. At least one. The page reads each as `bezelcut.controls.<id>`, as CSS
    `var(--<id>)` (a colour as itself; words as a quoted string, for `content:`), and any element
    with `data-control="<id>"` shows its words (or, an `<img>`, its picture). Keep the defaults
    what you mean: the clip films with them.

    **Make it look like a real app on a real device.**
    - The device draws its own frame, island and rounded corners: don't. Fill the whole screen.
    - iPhone: a status bar at the top (54 px: 9:41 left, signal, wifi and battery right) and
      nothing in the island's place (top centre, 126×37 px, 11 px down); the home indicator at
      the bottom (a 134×5 px bar 8 px from the bottom), content clear of the bottom 34 px.
      Corners are round (about 55 px): nothing in them.
    - Type: `font-family: -apple-system, system-ui` (SF), sizes as iOS uses them: 34 px bold
      large titles, 17 px body, 13 px captions; on a watch 15-17 px, on a Mac 13 px.
    - Real-feeling content: names, times, numbers, a tab bar or toolbar where the app would
      have one. Pictures by `images`, or drawn: gradients, SVG, blurred shapes make good album
      art, maps and photos.
    - One look across all the clips of a video: the same accent, type and corner radius on
      every device.
    - Laptop: draw the macOS menu bar (24 px, the app's name bold) and the app's window; keep
      the top centre (about 200×32 px) clear for the notch.

    **Motion is the point.** A screen that doesn't move reads as a screenshot (the result warns
    of still stretches). In 4-8 s give it one clear moment: a list settling in item by item
    (60-90 ms apart), a progress or a waveform moving, a number counting up, a button pressed
    (scale 0.96 and back) and the screen it opens sliding in (300-400 ms, ease-out), a card
    expanding. Start moving in the first half second; hold the result a beat at the end.
    Ease everything (cubic-bezier(.2,.8,.2,1)); nothing linear but progress.

    **A video with no recording,** several devices: each scene its own clip and device.
    1. The opening clip with place new_project (Device 1). For a scene with other devices,
       `code_clip` create place new_device with `start` (when it appears); `edit_devices` set
       places it (`duration`: how long it shows) and turns it; layout fan or sideBySide for
       several at once.
    2. Device 1 can step out after its scene: `edit_devices` op set with no id and
       `visible_until` (seconds).
       A foldable opening: Device 1 an iphone-duo clip, a second clip (size iphone-duo-cover,
       place cover) for its cover screen, and `edit_timeline` folds: closed at 0, open later.
       A laptop that's another device opens its lid as it appears (Realistic look).
    3. Titles (`edit_title`), a word behind the device (layer back), camera moves, music and an
       end card as for any video; then review_project, render_contact_sheet, and look again.
    """),
    ("The timeline", """
    `edit_timeline` cuts the recording. Titles, camera moves and sounds follow the footage they're
    on, as when the user edits.

    - **keep** takes the stretches of the recording to play, by the recording's own seconds, in
      order: [[2.0, 5.5], [9.0, 12.4]]. One step for a whole rough cut; describe_project gives
      each clip's recording seconds, and analyze_recording where the taps and pauses are.
    - **split** at a time; **delete_range** from-to (the gap closes); **delete_clip** by id (gap true leaves its time empty, the device out of the frame;
      on a gap it closes it); **close_gaps**.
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
      outro card or a loop. The first pass and the templates end held; a saved project may have
      the device leave, which ends on an empty background: choose that, don't inherit it.
    - **snap_to_beat** with music in (Pace and the beat).

    Times are seconds of the video from its in point unless said otherwise; describe_project
    after a cut shows where everything now is.
    """),
    ("Shapes and delivery", """
    - **Shapes** (set_style aspect): 16:9, 21:9, 4:3, 3:2, 9:16, 4:5, 3:4, 2:3, 1:1, the App
      Store's preview shapes (appstore-886x1920, appstore-1080x1920, appstore-1920x886), App
      Store screenshots (appstore-iphone-1290x2796, appstore-ipad-2064x2752,
      appstore-mac-2880x1800), or custom (`width` & `height`). Changing it refits titles and
      captions to the new frame; look at it again afterwards.
    - **Several shapes from one video:** review_project with `export_shapes` checks titles and
      the device in each, and render_frame with `aspect` shows any frame in any of them.
    - **App Store previews:** 15-30 s, H.264 at 30 fps (Bezelcut sets these), the app's own screens
      only.
    - **Saving:** Bezelcut saves the project as it goes; `save_project` with a path saves it as a
      new .orbito package (a copy of its recordings and media goes with it).
    - **The finished file:** `export_project` writes it as Share does: .mp4, .mov (ProRes 4444,
      for a transparent background), .gif or .png (one frame), in the project's shape or another,
      at 1080p or 4K. It refuses while a template's stand-in words remain, and an App Store
      preview outside 15-30 s. Run review_project (for every shape it goes out in) and look at
      it before exporting, not after. A copy of Bezelcut without a licence marks the video.
      `start` and `end` export part of it (a clip of one moment, a GIF of one gesture).
    - **A preview to watch:** `export_project` with `preview` true writes a quick 1080p 30 fps
      file (no path needed) and returns a contact sheet of it. Give the user its path when they
      should see the motion before you go on, and pass `start`/`end` to preview one stretch.
    """),
    ("Working in the user's open project", """
    - **Name the project:** "live" while only one window has a recording, else its own
      "live:<id>" from bezelcut_status. Never guess between windows.
    - **Each call is one undo step,** named for you ("Claude: Add Title"). Calls with the same
      `undo_group` are one step together, until the user edits something in between.
    - **Undo takes back only yours.** The `undo` tool refuses (USER_EDITED_SINCE) when the newest
      step is the user's: their work is never undone. Ask them instead.
    - **They may change things while you work.** Pass `expected_revision` (every result reports
      `revision`) when you act on something you looked at earlier: if the project has moved on,
      the call fails with STALE_STATE and nothing changes. Look again, then decide.
    - **Every change reports `changed`:** false means it was already so.
    - **Locked rows** refuse changes (LOCKED).
    - **Save only when asked.** Bezelcut saves as it goes; saving as a new file is the user's call.
    - **"This" and "here" mean what they're on.** `user_context` gives their selection (with
      ids), the playhead, the timeline in view and whether they're busy (playing, typing,
      dragging). Read it when they point at something; while they're busy, keep changes small.
    - **Their changes come to you.** Results carry `user_changes_since_last_read` (the steps they
      made since your last call) when there are any: take them in before going on, and never
      redo what they undid.
    - **Take them to it.** `navigate` moves their playhead and selects what you mean (or what you
      just changed), opening it in the inspector. It changes nothing.
    - **Say what you're doing** as you go: a line in chat, and `progress` in their window for
      stretches without Bezelcut calls (reading their code, planning shots), `done: true` at the
      end, so they can see you working and stop you.
    """),
    ("How Bezelcut counts, and reporting", """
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
    let contents = "The Bezelcut guide, by section (bezelcut_guide section <number>):\n"
        + guideSections.enumerated().map { "\($0.offset). \($0.element.title)" }.joined(separator: "\n")
    guard let raw = section?.trimmingCharacters(in: .whitespaces).lowercased(), !raw.isEmpty else {
        return "# Making an app demo video with Bezelcut\n\n" + contents + "\n\n"
            + guideSections.enumerated().map { "## \($0.offset). \($0.element.title)\n\n\($0.element.body)" }.joined(separator: "\n\n")
    }
    if raw == "contents" { return contents }
    let index = Int(raw) ?? guideSections.firstIndex { $0.title.lowercased().contains(raw) }
    guard let index, guideSections.indices.contains(index) else { return "No section “\(raw)”.\n\n" + contents }
    let s = guideSections[index]
    return "## \(index). \(s.title)\n\n\(s.body)\n\n---\n" + contents
}
