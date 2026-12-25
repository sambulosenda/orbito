import AVFoundation
import AnimatorKit
import Foundation

// MARK: - Bezelcut MCP Server (JSON-RPC 2.0 over stdio)
//
// Connects Bezelcut directly to Claude Code, Claude Desktop, Cursor, ChatGPT and VS Code so AI
// agents can inspect recordings, run on-device tap/privacy/speech analysis, create .orbito
// projects, and render 3D multi-device demo videos on the Apple Silicon GPU.

let serverName = "bezelcut"
let serverVersion = "1.0.0"
let protocolVersion = "2024-11-05"

func logErr(_ msg: String) {
    if let data = ("[bezelcut-mcp] " + msg + "\n").data(using: .utf8) {
        FileHandle.standardError.write(data)
    }
}

func sendJSON(_ obj: [String: Any]) {
    guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
          var line = String(data: data, encoding: .utf8) else { return }
    line.append("\n")
    if let bytes = line.data(using: .utf8) {
        FileHandle.standardOutput.write(bytes)
    }
    fflush(stdout)
}

func sendResult(id: Any, result: Any) {
    sendJSON(["jsonrpc": "2.0", "id": id, "result": result])
}

func sendError(id: Any, code: Int, message: String) {
    sendJSON(["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": message]])
}

func toolResult(_ payload: Any, isError: Bool = false) -> [String: Any] {
    let text: String
    if let s = payload as? String {
        text = s
    } else if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
              let s = String(data: data, encoding: .utf8) {
        text = s
    } else {
        text = "\(payload)"
    }
    var out: [String: Any] = ["content": [["type": "text", "text": text]]]
    if isError { out["isError"] = true }
    return out
}

// MARK: - Tool Schemas

let toolDefinitions: [[String: Any]] = [
    [
        "name": "bezelcut_guide",
        "description": "Read this before making or editing a video with Bezelcut (sections 1-4 at least, and 11 to see it done): the brief, how to make it (map the recording, direct with a board, build it with apply_board, polish, critique twice, report), a recipe for each destination (Reels, App Store, website, launch, walkthrough), openings that hook, the craft floor every demo video should meet, camera craft, pace and the beat, music, looking and critique, what to do about each issue the review lists, a worked example call by call, then how Bezelcut works and counts. Whole, or one section at a time.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "section": ["type": "string", "description": "\"contents\" for the list, a section's number, or words from its title. Omit for the whole guide."]
            ]
        ]
    ],
    [
        "name": "bezelcut_status",
        "description": "Start here when working with Bezelcut (and read bezelcut_guide once). Says whether Bezelcut is running and lists the windows open in it, each with the project to pass to the other tools (\"live\" while only one window has a recording, else its own \"live:<id>\"), its name, file, shape, length and revision. Working on a project open in Bezelcut changes the user's window as they watch: each change is one step in its Edit › Undo, named for you, and undo takes back only yours.",
        "inputSchema": ["type": "object", "properties": [:]]
    ],
    [
        "name": "open_project",
        "description": "Open a saved .orbito project, a screen recording or a screenshot in a window of Bezelcut (starting Bezelcut if needed), or find the window it's already in, and wait until it's ready. Returns the project to pass to the other tools (\"live:<id>\"). A recording opens with Bezelcut's first pass done: long pauses shortened, zooms on the taps, and an ending.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "path": ["type": "string", "description": "Absolute path to an .orbito project, a .mov/.mp4 recording, or a .png/.jpg/.heic screenshot."]
            ],
            "required": ["path"]
        ]
    ],
    [
        "name": "describe_project",
        "description": "What's in a project, with the ids the editing tools take: its shape, motion, background and length; what was tapped (the control under each tap, its words and area, read off the screen, for a project open in Bezelcut); the clips (where each cut is, what part of the recording each shows, speed, freezes); every title (words, timing, place, size, layer, backing); every camera move; captions, music and sounds; the music's shape (`music`: tempo, bars, how loud each bar is, drops and quiet stretches, for a project open in Bezelcut with music that has a beat); and where the taps are. Times are seconds of the video from its in point, as review_project and render_frame use. Look at it with render_frame or render_contact_sheet, and run review_project for what to fix.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "project": ["type": "string", "description": "A project open in Bezelcut: \"live\" or \"live:<id>\" from bezelcut_status."],
                "project_path": ["type": "string", "description": "Or an absolute path to a saved .orbito project."],
                "include": ["type": "array", "items": ["type": "string", "enum": ["motion"]], "description": "motion: how the picture moves, read off the renderer 30 times a second (camera, device moves and blends together): each move with its timing, peak speed, travel and whether it eases in and out, the holds between, and what to look at (moves that start or stop dead, camera moves that overlap, ones that barely change the picture, rests too short to read, jumps). Speed is reported, not judged. Read it after adding or changing motion."],
                "start": ["type": "number", "description": "motion: from here (video seconds). Default: the start."],
                "end": ["type": "number", "description": "motion: to here. Default: the end."],
                "curves": ["type": "boolean", "description": "motion: also the speed ten times a second."]
            ],
            "required": []
        ]
    ],
    [
        "name": "undo",
        "description": "Take back your own latest changes to a project open in Bezelcut (op undo), or make them again (op redo), as ⌘Z does. It refuses (USER_EDITED_SINCE) when the newest step is the user's, so their work is never undone.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "project": ["type": "string", "description": "\"live\" or \"live:<id>\" from bezelcut_status."],
                "op": ["type": "string", "enum": ["undo", "redo"], "description": "Default undo."],
                "steps": ["type": "integer", "description": "How many steps (1-20, default 1)."]
            ],
            "required": ["project"]
        ]
    ],
    [
        "name": "user_context",
        "description": "What the user is doing in a project open in Bezelcut: what they have selected (clips, titles, callouts, camera moves, captions, sounds, with ids and times), the playhead, the stretch of timeline in view, the mode and inspector tab, and whether they're busy (playing, typing, dragging, exporting). Use it when the user says \"this\", \"here\" or \"the selected one\". Every result on a project open in Bezelcut also carries user_changes_since_last_read when the user changed it since your last call there: read it before editing over their work.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "project": ["type": "string", "description": "\"live\" or \"live:<id>\" from bezelcut_status."]
            ],
            "required": ["project"]
        ]
    ],
    [
        "name": "navigate",
        "description": "Take the user to something in a project open in Bezelcut: moves the playhead (time), selects things by id (clips, titles, callouts, camera moves, captions, sounds, blurs, devices; selecting one opens its settings in the inspector) and scrolls the timeline to them. Changes nothing in the project and is no undo step. Use it to show the user what you're talking about, or what you just changed.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "project": ["type": "string", "description": "\"live\" or \"live:<id>\" from bezelcut_status."],
                "time": ["type": "number", "description": "Where to put the playhead: seconds of the video from its in point."],
                "ids": ["type": "array", "items": ["type": "string"], "description": "What to select, ids from describe_project."]
            ],
            "required": ["project"]
        ]
    ],
    [
        "name": "progress",
        "description": "One short line in the Bezelcut window's toolbar about what you're doing when it isn't a Bezelcut call: reading the user's code or design, planning the shots, writing captions. Say it at the start of each stage and before any long stretch without calls; done: true on your last. Changes nothing and is no undo step; clears itself after 3 minutes without a new line.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "project": ["type": "string", "description": "\"live\" or \"live:<id>\" from bezelcut_status."],
                "step": ["type": "string", "description": "What you're doing now, one short line (up to 120 characters)."],
                "phase": ["type": "string", "enum": ["plan", "edit", "review", "export"]],
                "done": ["type": "boolean", "description": "Your last line: clears it."]
            ],
            "required": ["project"]
        ]
    ],
    [
        "name": "edit_title",
        "description": "Titles on a project open in Bezelcut: every word on screen that isn't spoken (headlines, labels, callouts), and pictures (a logo, a sticker). add puts one at `time`; set changes words, timing, place, size, colour, backing, layer or animation; delete removes; list lists. Each call is one step in the window's Undo, named for you. Positions are fractions of the frame (x, y of the title's centre, from the top left); size is the letters' height as a fraction of the frame's shorter side (0.075 is a headline; font_size takes points on a 1080 frame). layer front stays put while the camera moves, back sits behind the device, 3d is in the scene. Check placement with render_frame, and review_project for titles on the device, too small or too brief.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "project": ["type": "string", "description": "The project open in Bezelcut: \"live\" or \"live:<id>\" from bezelcut_status (open_project opens one)."],
                "undo_group": ["type": "string", "description": "A name for a change made over several calls (\"Rough cut\"): consecutive calls with the same group are one undo step, until the user edits in between."],
                "expected_revision": ["type": "integer", "description": "Only change it if the project is still at this revision (every result reports revision); otherwise STALE_STATE and nothing changes."],
"op": ["type": "string", "enum": ["add", "set", "match_style", "delete", "list", "presets"], "description": "presets lists the text presets (Bezelcut's and the user's saved ones); match_style copies from_id's look onto id/ids or all."],
                "id": ["type": "string", "description": "The title to set or delete (ids from describe_project)."],
                "all": ["type": "boolean", "description": "set / match_style: every title with words."],
                "from_id": ["type": "string", "description": "match_style: the title whose look to copy."],
                "preset": ["type": "string", "description": "add / set: a text preset's id or name (op presets lists them): font, size, colours, background and animation in one go. Other settings in the same call change it."],
                "ids": ["type": "array", "items": ["type": "string"], "description": "Several titles to set or delete at once."],
                "text": ["type": "string", "description": "The words (\\n breaks a line)."],
                "picture": ["type": "string", "description": "add: an absolute path to a picture to show instead of words."],
                "time": ["type": "number", "description": "When it starts, in seconds of the video from its in point."],
                "duration": ["type": "number", "description": "How long it shows (at least 0.3 s)."],
                "end": ["type": "number", "description": "When it ends, instead of duration."],
                "x": ["type": "number"], "y": ["type": "number"],
                "size": ["type": "number", "description": "Letter height as a fraction of the frame's shorter side."],
                "font_size": ["type": "number", "description": "Letter height in points on a 1080 frame, instead of size."],
                "font": ["type": "string", "description": "A font family on this Mac (default SF Pro)."],
                "weight": ["type": "string", "enum": ["regular", "medium", "semibold", "bold", "heavy"]],
                "align": ["type": "string", "enum": ["left", "center", "right"]],
                "italic": ["type": "boolean"],
                "color": ["type": "string", "description": "#RRGGBB."],
                "gradient_color": ["type": "string", "description": "#RRGGBB to fill the letters with a gradient from color, or none."],
                "gradient_angle": ["type": "number", "description": "The letters' gradient direction in degrees, as in CSS: 180 top to bottom (default), 90 left to right."],
                "uppercase": ["type": "boolean", "description": "Show the words in capitals."],
                "tracking": ["type": "number", "description": "Extra letter spacing as a fraction of the font size (-0.1 to 0.5; 0.15 for spaced capitals)."],
                "line_height": ["type": "number", "description": "Line height as a multiple of the font's (0.6-1.8, default 0.95)."],
                "backing": ["type": "string", "enum": ["none", "pill", "box", "lines"], "description": "A shape behind the words, so they read over anything. lines: a box hugging each line (social captions, highlighter)."],
                "backing_color": ["type": "string", "description": "#RRGGBB."],
                "backing_gradient_color": ["type": "string", "description": "#RRGGBB to fill the backing with a gradient from backing_color, or none."],
                "backing_gradient_angle": ["type": "number", "description": "The backing gradient's direction in degrees (default 90, left to right)."],
                "backing_opacity": ["type": "number", "description": "0-1. 0 with backing_border gives an outline badge."],
                "backing_corner": ["type": "number", "description": "Box or lines corner radius as a fraction of the font size (0-1, default 0.28)."],
                "backing_border": ["type": "number", "description": "A border inside the backing, as a fraction of the font size (0-0.2)."],
                "backing_border_color": ["type": "string", "description": "#RRGGBB."],
                "outline": ["type": "boolean"], "outline_color": ["type": "string"],
                "shadow": ["type": "boolean"],
                "rotation": ["type": "number", "description": "Degrees."],
                "layer": ["type": "string", "enum": ["front", "back", "3d"]],
                "animation_in": ["type": "string", "description": "How it arrives: rise, fade, pop, slide, typewriter, words, pop-words, cascade, … (list_presets)."],
                "animation_out": ["type": "string", "description": "How it leaves (same names; none to stay until the cut)."],
                "keep_device_size": ["type": "boolean", "description": "add: keep the device's size. Bezelcut shrinks it to 64% for a first headline, to leave room above it."]
            ],
            "required": ["project", "op"]
        ]
    ],
    [
        "name": "edit_callout",
        "description": "Callouts on a project open in Bezelcut: each rings a control on the device's screen (an outline drawn on the screen itself, in perspective) and names it on a label beside the device, on a line from it. Both are pinned to the control, so they stay on it as the device turns and the camera moves; a close-up that would push the label out of the frame slides it back in. label_taps puts one on every tap's control, named from its words, each leading up to its tap and leaving as it happens (what the screen shows after a tap usually changes), in place of the callouts there were. add points one at a control: area ([x, y, w, h] of the recorded screen from its top left), words (found on screen at time) or tap_time (the control the nearest tap hit); set changes one; delete removes; list lists. style label (outline + label), outline (no label) or spotlight (outline + label, the rest of the screen dimmed). Each call is one undo step, named for you. Callouts go with the Titles row (switched off or locked with it).",
        "inputSchema": [
            "type": "object",
            "properties": [
                "project": ["type": "string", "description": "The project open in Bezelcut: \"live\" or \"live:<id>\" from bezelcut_status."],
                "undo_group": ["type": "string", "description": "A name for a change made over several calls: consecutive calls with the same group are one undo step."],
                "op": ["type": "string", "enum": ["label_taps", "add", "set", "delete", "list"]],
                "id": ["type": "string", "description": "The callout to set or delete (ids from list)."],
                "ids": ["type": "array", "items": ["type": "string"], "description": "Several callouts to set or delete at once."],
                "text": ["type": "string", "description": "The label's words (short: a control's name, 28 characters or so)."],
                "area": ["type": "array", "items": ["type": "number"], "description": "The control: [x, y, width, height], fractions of the recorded screen from its top left."],
                "words": ["type": "string", "description": "The control by the words on it, found on the screen at `time`."],
                "tap_time": ["type": "number", "description": "The control the tap nearest this time (seconds of the video) hit."],
                "time": ["type": "number", "description": "When it starts, in seconds of the video from its in point. A callout reads best starting 1.5–2.5 s before its tap and ending just after it."],
                "duration": ["type": "number", "description": "How long it shows (at least 0.3 s)."],
                "end": ["type": "number", "description": "When it ends, instead of duration."],
                "style": ["type": "string", "enum": ["label", "outline", "spotlight"]],
                "side": ["type": "string", "enum": ["auto", "left", "right", "above", "below"], "description": "Where the label goes: auto puts it on the side the control is nearer (above or below a wide screen)."],
                "color": ["type": "string", "description": "#RRGGBB for the outline, line and dot (default a blue that reads on light and dark screens)."]
            ],
            "required": ["project", "op"]
        ]
    ],
    [
        "name": "edit_camera",
        "description": "Camera moves on a project open in Bezelcut. add a zoom onto part of the recorded screen (area, or target_x/target_y with size) or another move (orbit, push-in, pull-back, sweep) at `time`; or kind custom: your own keyframed move of the camera (target camera) or of a device (target device), keys in seconds of the video, each setting the values it names (the others pass through it), with easing per key or for the whole move (curve: your own cubic bezier). The move blends in from rest over blend_in before its first key and back over blend_out after its last, or holds its last pose until the next custom move (hold). set changes one: for a custom move, keys merge into its keys (a key within a frame of one changes it; from_time moves one) or replace them all (replace), shift adds to every key's values keeping the shape, duration stretches it from its first key, start moves it whole; custom true turns an orbit, push-in, pull-back or sweep into keys to change from there. delete removes; direct replaces the camera moves (custom ones too, not device moves) with Bezelcut's director, one move that follows every tap; list lists, with each custom move's keys. Zoom areas and targets are fractions of the recorded screen from its top left (describe_project gives the taps' times; a zoom is best just before a tap and held through it). Two camera moves at once fight, as do two moves of one device: end one before the next starts (describe_project include motion checks). Each call is one undo step, named for you.",

        "inputSchema": [
            "type": "object",
            "properties": [
                "project": ["type": "string", "description": "The project open in Bezelcut: \"live\" or \"live:<id>\" from bezelcut_status (open_project opens one)."],
                "undo_group": ["type": "string", "description": "A name for a change made over several calls (\"Rough cut\"): consecutive calls with the same group are one undo step, until the user edits in between."],
                "expected_revision": ["type": "integer", "description": "Only change it if the project is still at this revision (every result reports revision); otherwise STALE_STATE and nothing changes."],
"op": ["type": "string", "enum": ["add", "set", "delete", "direct", "list"]],
                "id": ["type": "string"], "ids": ["type": "array", "items": ["type": "string"]],
                "kind": ["type": "string", "enum": ["zoom", "orbit", "push-in", "pull-back", "sweep", "custom"], "description": "add: default zoom (custom when keys are given)."],
                "target": ["type": "string", "enum": ["camera", "device"], "description": "add custom: what moves. camera (default) moves the view of the whole scene; device moves one device, added to its pose."],
                "device": ["type": "string", "description": "target device: one of the device's clip ids from edit_devices list; leave it out for Device 1."],
                "keys": ["type": "array", "items": ["type": "object"], "description": "Custom move: [{\"time\": seconds of the video, values…, \"easing\"?, \"curve\"?}, …], two or more to add. Camera values: yaw (degrees, positive goes round from the device's right), pitch (positive looks down from above), roll, zoom (1 rest, 2 twice as close), pan_x/pan_y (where it looks, device heights, x right, y down), lens (mm, 50 neutral; longer is flatter, the framing kept), blur (0-1 lens blur added), focus (-1 nearer ... 1 further). Device values: yaw (positive turns the screen to face right), pitch (positive tips it back), roll (clockwise), scale (1 its size), x, y (device heights, right and down), depth (device heights toward the camera). A key's easing shapes the stretch it starts. set: from_time moves the key at that time to time."],
                "replace": ["type": "boolean", "description": "set with keys: they replace all the move's keys instead of merging."],
                "shift": ["type": "object", "description": "set on a custom move: added to every key that sets the value, keeping the move's shape: {\"yaw\": 10, \"pan_x\": 0.1}."],
                "easing": ["type": "string", "enum": ["linear", "ease", "ease-in", "ease-out", "ease-in-out", "smooth", "spring"], "description": "Custom move: the easing of every key (a key's own easing in keys wins for it). Default smooth."],
                "curve": ["type": "array", "items": ["type": "number"], "description": "Custom move: your own easing for every key, a cubic bezier [x1, y1, x2, y2] as in CSS cubic-bezier (x 0-1; y past 0-1 overshoots). [0.05, 0.9, 0.3, 1] launches fast and lands softly."],
                "blend_in": ["type": "number", "description": "Custom move: seconds to come from the resting view into the first key (0 cuts to it; default 0.8)."],
                "blend_out": ["type": "number", "description": "Custom move: seconds to go back to rest after the last key (default: blend_in)."],
                "custom": ["type": "boolean", "description": "set: turn an orbit, push-in, pull-back or sweep into a custom move of the same shape first."],
                "time": ["type": "number", "description": "When it starts (seconds of the video from its in point)."],
                "duration": ["type": "number", "description": "How long, moving in and out included (at least 0.5 s; default 3)."],
                "end": ["type": "number"],
                "area": ["type": "array", "items": ["type": "number"], "description": "Zoom: [x, y, w, h] of the recorded screen to fill the frame with."],
                "target_x": ["type": "number", "description": "Zoom toward this point of the recorded screen (0-1 from its left)."],
                "target_y": ["type": "number"],
                "size": ["type": "number", "description": "With a target: how much of the screen's width the zoom shows (default 0.5; smaller is closer)."],
                "amount": ["type": "number", "description": "How strong the move is, 0-1 (default 0.5)."],
                "hold": ["type": "boolean", "description": "Stay zoomed (a custom move: on its last key) until the next move instead of easing out."]
            ],
            "required": ["project", "op"]
        ]
    ],
    [
        "name": "set_style",
        "description": "The look of a project open in Bezelcut, in one undo step: the intro and outro cards (name, tagline, icon), a template (the look, motion, placement and ending together: see `template`), a look (Studio, Daylight, Dramatic, Floating, Mirror, Mockup), a motion preset, the shape (16:9, 9:16, 4:5, 1:1, App Store), the background, or the device's size. Changing the shape refits titles and captions to it.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "project": ["type": "string", "description": "The project open in Bezelcut: \"live\" or \"live:<id>\" from bezelcut_status (open_project opens one)."],
                "undo_group": ["type": "string", "description": "A name for a change made over several calls (\"Rough cut\"): consecutive calls with the same group are one undo step, until the user edits in between."],
                "expected_revision": ["type": "integer", "description": "Only change it if the project is still at this revision (every result reports revision); otherwise STALE_STATE and nothing changes."],
"template": ["type": "string", "description": "Showcase, Straight, Headline, Feature, Spotlight, Midnight, Vertical, Launch, Stage; lit rooms: Blinds, Palm Shade, Morning (headline), Poolside, Golden Hour, Neon; Clay; In Hand (a hand plays the taps); with camera shots of their own: Keynote, Orbit, Close-Up, Quick Cuts; Night Reel (9:16, headline); desks: Epic Concrete, Warm Desk, Daylight Desk, Obsidian Desk, Golden Loft, Midnight Studio, Ecosystem Desk. Or one the user saved, by name (the result's user_templates)."],
                "save_template": ["type": "string", "description": "Saves the whole scene as it is after this call (device, light, background, motion, camera, titles, cards, ending) under this name, for the user to use on any recording. Only when they ask for it."],
                "look": ["type": "string"],
                "motion": ["type": "string", "description": "A motion preset name from list_presets."],
                "aspect": ["type": "string", "description": "16:9, 21:9, 4:3, 3:2, 9:16, 4:5, 3:4, 2:3, 1:1, appstore-886x1920, appstore-1080x1920, appstore-1920x886, appstore-iphone-1290x2796, appstore-ipad-2064x2752, appstore-mac-2880x1800, or custom (with width & height)."],
                "width": ["type": "integer", "description": "Custom canvas width in pixels (320-3840, even; sets aspect to custom when paired with height)."],
                "height": ["type": "integer", "description": "Custom canvas height in pixels (320-3840, even; sets aspect to custom when paired with width)."],
                "background": ["type": "string", "enum": ["auto", "gradient", "solid", "blur", "transparent"]],
                "color1": ["type": "string", "description": "#RRGGBB: the solid colour, or the gradient's top."],
                "color2": ["type": "string", "description": "#RRGGBB: the gradient's bottom."],
                "gradient_style": ["type": "string", "enum": ["linear", "radial", "mesh"], "description": "Shape of a gradient or automatic background: linear, radial (soft centre glow) or mesh (four blended colour fields)."],
                "gradient_angle": ["type": "number", "description": "Angle in degrees (-180 to 180) for linear and mesh gradients (0 is top to bottom)."],
                "background_blur": ["type": "number", "description": "0-1: softens an image or video background so the device stays the subject."],
                "background_dim": ["type": "number", "description": "0-0.9: darkens an image or video background."],
                "background_blend": ["type": "string", "enum": ["none", "multiply", "screen", "overlay", "soft-light", "color"], "description": "Blends a colour tint over a media background (image, wallpaper, video or blurred video)."],
                "background_blend_color": ["type": "string", "description": "#RRGGBB tint colour for background_blend."],
                "background_blend_opacity": ["type": "number", "description": "0-1: strength of the background_blend tint."],
                "background_motion": ["type": "string", "enum": ["none", "aurora", "silk", "flow", "sweep", "rays", "orbs", "horizon"], "description": "The background alive, looping over the whole video. On colour and gradient backgrounds only: aurora (soft fields of its colours drifting), silk (satin folds rolling, a sheen on the crests), flow (its colours marbling like slow ink). Over anything: sweep (a band of light crossing now and then), rays (soft beams fanning down from above), orbs (out-of-focus orbs floating up), horizon (a glowing grid floor running to a horizon). Calm: keep it behind the device, not competing with it."],
                "background_speed": ["type": "number", "description": "Its pace, 0.25-3 (1: a cycle about every 10 s)."],
                "background_intensity": ["type": "number", "description": "0.1-2: how strongly the motion shows (1 as designed; lower stays closer to the plain background)."],
                "parallax": ["type": "number", "description": "0-1: how far the background shifts as the camera turns, pans and pushes in, as a distant backdrop does (0 flat to the frame; new projects 0.6). Makes camera moves read as depth."],
                "grain": ["type": "number", "description": "0-1: fine moving film grain over the background."],
                "grain_whole_frame": ["type": "boolean", "description": "The grain over the whole picture (device and titles too), as film has; false: the background only."],
                "background_even": ["type": "boolean", "description": "The background is the same brightness all over, so white is pure white into the corners (default false: the corners are a little darker). For a product shot on pure white: a solid #FFFFFF background and this."],
                "vignette": ["type": "number", "description": "0-1: darkens the picture towards its corners, under titles in front (0 off; 0.3-0.5 is a gentle frame). Not on transparent exports."],
                "bloom": ["type": "number", "description": "0-1: a soft glow round the bright parts of the screen and highlights (0 off; 0.2-0.4 is gentle, dark stages suit it)."],
                "bloom_threshold": ["type": "number", "description": "0.5-1.5: how bright a part must be to glow (default about 1)."],
                "bloom_spread": ["type": "number", "description": "0-1: how far the glow reaches."],
                "motion_blur": ["type": "number", "description": "0-1: smears fast moves as a camera's shutter does (0 off; 0.5 the default)."],
                "hand": ["type": "string", "enum": ["none"] + Hands.Skin.allCases.map { $0.title.lowercased() }, "description": "A hand holds the device, in that skin (fair to deep; none takes it away): 3D phones upright or sideways, iPads and the iPhone Duo. On an upright phone its thumb plays the recording's taps; sideways, on an iPad and on the Duo the other hand's finger does. It holds the Duo by its right half as it opens and shuts, and lets go for tabletop, tent and handheld poses. On a 3D laptop the hand opens the lid: it reaches in when the lid opens from shut (as the laptop enters, or at a lid key), pushes it up and leaves; then its finger works the trackpad, following the recording's pointer and pressing at the clicks (`hand_trackpad`)."],
                "hand_left": ["type": "boolean", "description": "The left hand holds it, or opens the laptop (default the right; always the right on the Duo)."],
                "hand_second": ["type": "boolean", "description": "A second hand reaches in to press the taps the thumb can't reach (default true)."],
                "hand_trackpad": ["type": "boolean", "description": "On a 3D laptop: the hand's finger follows the recording's pointer on the trackpad and presses at the clicks, and two fingers push what's scrolled; it comes and goes with them (default true). With such a hand the camera looks down at the deck, as long as it wasn't moved by hand: the directed move is made again with the whole laptop in every shot, or an untouched camera tilts 28 degrees."],
                "hand_touch_screen": ["type": "boolean", "description": "On a 3D laptop: a finger touches the screen at each of the recording's clicks, in place of working the trackpad (default false). The hand on that side of the screen does it, so neither arm crosses the picture."],
                "hand_types": ["type": "array", "items": ["type": "object", "properties": ["text": ["type": "string"], "start": ["type": "number", "description": "The recording's second the first key is pressed at."], "speed": ["type": "number", "description": "Keys a second, 2-14 (default 7)."]], "required": ["text"]], "description": "On a 3D laptop with a `hand`: what both hands type on its keyboard, each key by the finger a typist has for it. Time it to what appears on the screen. Replaces what was typed before (a Mac recording's own typing too); an empty list: nothing. The camera then looks down at the deck, as with hand_trackpad."],
                "hand_taps": ["type": "string", "enum": ["both", "thumb", "finger"], "description": "Whose fingers press the taps. both (default): the holding hand's thumb where it reaches, the other hand's finger elsewhere. thumb: the far taps show as ripples only. finger: the other hand presses them all and the holding hand only holds."],
                "hand_hold": ["type": "boolean", "description": "true (default): the hand holds the phone or iPad. false: the device floats and only a pointing hand reaches in for each tap (`hand_left`: the left one) and leaves again; without taps no hand is seen."],
                "hand_both": ["type": "boolean", "description": "iPhone Duo only: true holds it in two hands while it lies open (open or book, 100 degrees or more), one on each half; shut, it is in the right hand (default false: the right hand only). Taps on the open phone then show as ripples only: no finger is free."],
                "hand_times": ["type": "array", "items": ["type": "array", "items": ["type": "number"]], "description": "When the hand is in the picture: a list of [from, to] in the recording's seconds (each 2 s or more). It reaches in to take the phone at from, and lets go and leaves at to; taps outside those times show as ripples only. An empty list: it holds the phone throughout (the default)."],
                "vignette_softness": ["type": "number", "description": "0-1: how gradually the vignette sets in (0 a tight edge, 1 from near the middle; 0.5 by default)."],
                "face_cam": ["type": "string", "description": "Absolute path to a video of the presenter: shown as a face cam, a bubble in a corner over everything (the cards too), unmoved by the camera, from the video's start; its sound goes on the Voice row. Replaces a face cam there was; \"\" removes it."],
                "face_cam_corner": ["type": "string", "enum": ["bottom_right", "bottom_left", "top_right", "top_left"], "description": "Its corner: the one farthest from the device and the titles."],
                "face_cam_size": ["type": "number", "description": "Its diameter, 0.12-0.5 of the frame's height (0.28 by default)."],
                "face_cam_shape": ["type": "string", "enum": ["circle", "rounded"]],
                "glow": ["type": "number", "description": "0-1: a soft glow of light round the device, behind it, hugging its outline wherever it goes (0 off). On a dark background, 0.5-0.8 in the app's own accent colour lifts the device off the stage."],
                "glow_color": ["type": "string", "description": "The glow's colour, #RRGGBB: the app's accent (from analyze_recording's palette, or its brand)."],
                "camera_orbit": ["type": "number", "description": "The scene camera's place round the devices, degrees, the whole video (-180 to 180: 0 in front, 180 behind; camera moves add to it)."],
                "camera_tilt": ["type": "number", "description": "The scene camera's height, degrees (-85 from below to 85 from above)."],
                "camera_pan_x": ["type": "number", "description": "-1 to 1: the camera looks across, in device heights."],
                "camera_pan_y": ["type": "number", "description": "-1 to 1: the camera looks down (+) or up, in device heights."],
                "camera_distance": ["type": "number", "description": "0.3-3: nearer (below 1) or further."],
                "camera_focal": ["type": "number", "description": "The lens, 20-150 mm (50 neutral): longer flattens, shorter widens."],
                "lens_blur": ["type": "number", "description": "0-1: what's away from the focus goes soft, like a real lens (0 off)."],
                "focus": ["type": "number", "description": "-2 to 2: the lens blur's focus nearer (-) or further (+), in device heights from where the camera looks."],
                "focus_on": ["type": "array", "items": ["type": "number"], "description": "[x, y] in the frame (0-1, y down) at the playhead: the device there comes into focus (Click to Focus). Applied after the camera arguments; lens blur turns on if it was off."],
                "studio": ["type": "string", "enum": ["soft", "strips", "ring", "rim", "bright", "halo"], "description": "The studio lighting the device and in its reflections (drops a custom lighting picture). halo: big round softboxes in a dark room, a glowing backdrop with light_as_background."],
                "stage": ["type": "string", "enum": ["none", "concrete", "walnut", "oak", "obsidian", "loft", "midnight"], "description": "Procedural 3D architectural desk stage surrounding the device (concrete, walnut, oak, obsidian, loft, midnight, or none). Pairs with studio-display, laptop, or phones."],
                "stage_room": ["type": "boolean", "description": "The desk in its photoreal room (true for any stage set here): needs stage_mood auto and every prop on, and is downloaded the first time (about 13 MB). false: the simpler drawn desk, which projects made before Bezelcut 1.10 keep."],
                "stage_props": ["type": "boolean", "description": "Master toggle for workspace studio props on the 3D desk (true by default)."],
                "stage_mood": ["type": "string", "enum": ["auto", "daylight", "golden-hour", "night"], "description": "Time-of-day lighting mood override on any 3D desk stage (auto, daylight, golden-hour, or night)."],
                "stage_peripherals": ["type": "boolean", "description": "Show desk peripherals (keyboard, trackpad, coffee cup, notebook, or MagSafe stand)."],
                "stage_lamp": ["type": "boolean", "description": "Show the cantilevered architectural desk lamp and its warm tungsten spotlight."],
                "stage_plant": ["type": "boolean", "description": "Show the ribbed stoneware planter and botanical foliage."],
                "stage_wall_art": ["type": "boolean", "description": "Show the gallery-framed wall art and floating architectural shelf."],
                "scene": ["type": "string", "description": "A pre-rendered, photographed-looking room the recordings play in, in place of the 3D devices: \"desk/front_push\" and the like (scene/shot), or none. Each shot is a camera move of a few seconds over a desk with a display and a phone; the main recording goes on the screen of its shape, another device's on the other. Only shots on this Mac can be chosen (a refusal lists them). The project takes the shot's shape (9:16 for the vertical ones)."],
                "scene_brightness": ["type": "number", "description": "0.4-1.3: how bright the scene's screens are (0.9 as usual; under 1 leaves the glass its reflections)."],
                "scene_screen": ["type": "string", "description": "The scene's screen the main recording plays on: display, phone, or auto (by its shape)."],
                "light_brightness": ["type": "number", "description": "0.2-6: the studio's brightness (1 as designed)."],
                "light_contrast": ["type": "number", "description": "0.5-2: darker darks and brighter lights (1 as designed)."],
                "light_turn": ["type": "number", "description": "-180 to 180: turns the studio round the device, degrees."],
                "light_tilt": ["type": "number", "description": "-90 to 90: tilts the studio, degrees."],
                "light_as_background": ["type": "boolean", "description": "The studio itself behind the devices, in place of the background: it swings round as the camera orbits."],
                "light_picture": ["type": "string", "description": "Your own lighting for 3D devices: the absolute path of a panorama (HDR or EXR best; JPEG or PNG work) in place of the studio; light_turn and light_tilt turn it, light_as_background shows it. \"\" goes back to the studio."],
                "apply_brand": ["type": "boolean", "description": "Put the video in the user's brand kit (bezelcut_status shows it): words in its font, cards and background in its colours with its logo, callouts, taps and highlighted caption words in its accent. brand_* given here override the kit for this video."],
                "save_brand": ["type": "boolean", "description": "Keep the brand_* given as the user's brand kit, for every project. Only when the user asks to set up or change their brand."],
                "brand_name": ["type": "string"],
                "brand_logo": ["type": "string", "description": "Absolute path to a logo or app icon (a see-through background); \"\" none."],
                "brand_color": ["type": "string", "description": "Primary colour, #RRGGBB: the background and cards (it falls to a deep shade of itself)."],
                "brand_accent": ["type": "string", "description": "Accent, #RRGGBB: callouts, taps, highlighted caption words, a face cam's ring."],
                "brand_font": ["type": "string", "description": "A font family on this Mac, e.g. \"SF Pro Rounded\", \"New York\", \"Avenir Next\"."],
                "brand_logo_in_corner": ["type": "boolean", "description": "The logo small in the top right for the whole video."],
                "device": ["type": "string", "enum": ["screen", "laptop", "macbook-pro-14", "macbook-pro-16", "macbook-pro-14-notch", "macbook-pro-16-notch", "imac-24", "studio-display", "studio-display-xdr", "iphone-pro", "iphone-pro-max", "iphone-17", "iphone-air", "iphone-duo", "pixel-10-pro", "pixel-10-pro-xl", "galaxy-s26-ultra", "watch", "watch-ultra", "watch-ultra-4"], "description": "What the recording plays on: the screen alone (with rounded corners and a shadow), a laptop (a Mac app's or a website's recording: the screen in its lid, a keyboard in front; laptop is the OLED MacBook Pro 14, as is macbook-pro-14, macbook-pro-16 the 16-inch, and -notch the older model with the notch), imac-24 (3D iMac 24 on its bent-plate stand, in silver, blue, green, yellow, orange, pink or purple), studio-display (3D Apple Studio Display on its aluminium stand) or studio-display-xdr (the thinner Studio Display XDR, on an arm and an upright plate), a phone (iphone-duo is the foldable: see duo_pose), or a watch (watch, watch-ultra or watch-ultra-4 for Apple Watch Ultra 4: the screen in its case, on a band fastened in a loop; it's the whole watch that's framed, so the screen is a smaller share of the frame than a phone's: raise device_scale for a closer look). A tablet-shaped recording plays on a tablet whichever phone is chosen."],
                "device_color": ["type": "string", "description": "The device's finish, OR any #RRGGBB hex string for a custom anodised metallic body finish. Named finishes — iPhone Pro: silver, black, glacier, burgundy, blue, orange. iPhone 17: lavender, sage, mist-blue, white, black. iPhone Air: sky-blue, light-gold, cloud-white, space-black. iPhone Duo: night-sky, star-white. Pixel: obsidian, porcelain, moonstone, jade. Galaxy: black, white, sky-blue, cobalt-violet, silver-shadow, pink-gold. MacBook Pro: silver, space-black. Studio Display / XDR: silver. iMac: silver, blue, green, yellow, orange, pink, purple. Apple Watch: jet-black, silver, space-gray, rose-gold. Apple Watch Ultra and Ultra 4: natural-titanium, black-titanium."],
                "hide_notch": ["type": "boolean", "description": "Hides the iPhone Dynamic Island, Android camera punch-hole, or MacBook notch for an uninterrupted screen."],
                "screen_sharpen": ["type": "number", "description": "0-1 (default 0.7): magnification-only close-up sharpening on tap-zooms and macro shots."],
                "exposure": ["type": "number", "description": "-2 to 2 EV (0 neutral): exposure grading across the whole frame."],
                "contrast": ["type": "number", "description": "0.5 to 1.5 (1 neutral): contrast grading across the whole frame."],
                "saturation": ["type": "number", "description": "0 to 2 (1 neutral, 0 monochrome): colour saturation grading across the whole frame."],
                "light_setup": LightLook.setupSchema,
                "lights": LightLook.lightsSchema,
                "room_light": LightLook.roomSchema,
                "real_shadows": LightLook.shadowsSchema,
                "status_bar": ["type": "string", "enum": ["off", "auto", "light", "dark"], "description": "Draws a clean transparent iOS status bar (9:41, signal, Wi-Fi, battery) directly on the 3D screen. auto picks light or dark ink from the top of the recording."],
                "status_bar_time": ["type": "string", "description": "Clock text shown in the status bar or menu bar (default \"9:41\")."],
                "browser_frame": ["type": "string", "enum": ["off", "light", "dark"], "description": "Wraps a web/SaaS recording in a macOS browser toolbar with traffic lights and URL pill."],
                "browser_url": ["type": "string", "description": "Address displayed inside the browser URL bar (e.g. \"bezelcut.app\")."],
                "menu_bar": ["type": "boolean", "description": "Adds the macOS menu bar along the top of the screen: Apple menu, the app's menus, status icons, date and clock."],
                "menu_bar_app": ["type": "string", "description": "The app named in the menu bar when there is no browser frame (with one it is Safari). Left out, a recording Bezelcut made of a Mac window uses that app's name, anything else Finder. Turns menu_bar on."],
                "dock": ["type": "boolean", "description": "Adds a floating frosted macOS Dock along the bottom of the screen."],
                "screen_padding": ["type": "number", "description": "0-0.16: insets the recording over a desktop wallpaper with soft window shadow."],
                "screen_backdrop": ["type": "string", "enum": ["gradient", "solid", "image"], "description": "Desktop wallpaper style behind padded/browser/menu-bar chrome."],
                "screen_backdrop_image": ["type": "string", "description": "The desktop picture: a wallpaper that comes with the app (Aurora, Bloom, Lagoon, Dusk, Midnight, Graphite, Ruby, Forest, Citrus, Sand, Sky, Pastel) or a picture file's path. Sets screen_backdrop to image."],
                "screen_backdrop_color1": ["type": "string", "description": "#RRGGBB primary desktop wallpaper colour."],
                "screen_backdrop_color2": ["type": "string", "description": "#RRGGBB secondary desktop wallpaper gradient colour."],
                "outer_video": ["type": "string", "description": "Absolute path to a paired outer cover display video or screenshot for the foldable iPhone Duo (auto-switches device to iphone-duo; \"\" or \"none\" removes it)."],
                "outer_video_offset": ["type": "number", "description": "-10 to 10: sync offset in seconds for the paired iPhone Duo outer cover video relative to the inner screen."],
                "duo_pose": ["type": "string", "enum": ["closed", "book", "open", "open-portrait", "handheld", "tabletop", "tent"], "description": "The foldable's pose for the whole video (it makes the device an iphone-duo): closed (the cover screen), book (part open, hinge upright), open (flat, the inner screen wide), open-portrait (flat, stood upright), handheld (upright and leaning back, as held), tabletop (the lower half flat on a table, the upper standing), tent. A recording made in Bezelcut of a foldable's Simulator comes with its folds on the timeline; edit_timeline op fold adds or changes them."],
                "duo_fold_deg": ["type": "number", "description": "How far the foldable's hinge is open, 0 (shut) to 180 (flat), when the pose's own angle isn't it."],
                "duo_hinge_shade": ["type": "boolean", "description": "The foldable's screens follow its hinge: the turning half and the cover blur and fall to black towards their free edge by how far it's folded, even held still (off: they soften only while folding)."],
                "lid_opens": ["type": "boolean", "description": "A Realistic laptop starts shut and swings its lid open as it enters (true by default)."],
                "key_light": ["type": "number", "description": "A Realistic laptop's keyboard light, 0 (off) to 1: its keys' letters glow white. Giving it turns key_light_auto off."],
                "key_light_auto": ["type": "boolean", "description": "The keys light up in a dark scene and go out in a bright one, as a Mac's do (on in a new project, off in one made before the light)."],
                "device_scale": ["type": "number", "description": "The device's size (0.2-1.5; 0.9 fills a 16:9 frame's height)."],
                "pointer_scale": ["type": "number", "description": "A Mac window recorded in Bezelcut: how big Bezelcut draws its pointer along the path it took (1 the system's size, 1.5 the default, up to 3; 0 hides it). describe_project says whether there is one."],
                "intro": ["type": "boolean", "description": "An intro card before the video (the app's name, a line under it, its icon)."],
                "outro": ["type": "boolean", "description": "An outro card after it."],
                "card_name": ["type": "string", "description": "The app's name on the intro (and the outro, unless outro_name). Giving it turns both cards on, unless intro or outro say otherwise; with template Launch, pass it in the same call."],
                "tagline": ["type": "string", "description": "The line under the name."],
                "outro_name": ["type": "string"],
                "outro_tagline": ["type": "string", "description": "The outro's call to action, e.g. \"Download on the App Store\"."],
                "logo": ["type": "string", "description": "Absolute path to the app's icon or logo for the cards."],
                "intro_style": ["type": "string", "enum": ["title", "features", "stat", "end_card"], "description": "What the intro shows: title (name and line), features (card_name as a heading and up to four `features`, ticked in turn), stat (`stat_value` counting up, `stat_label` under it: a hook), end_card (logo, name, the line on a button, `url`)."],
                "outro_style": ["type": "string", "enum": ["title", "features", "stat", "end_card"], "description": "What the outro shows (end_card suits it: what to do next on a button, and the web address)."],
                "card_text_size": ["type": "number", "description": "The cards' words, times their usual size: 0.7-1.6 (1). 1.2-1.4 makes an app's name the ending's hero."],
                "card_background": ["type": "string", "enum": ["colours", "scene", "product"], "description": "The cards' own gradient; the scene's background (moving, with background_motion), the device out of the frame while a card is up; or product: the outro over the app itself, the device easing low and holding the last screen under the logo, name and line (the strongest ending)."],
                "features": ["type": "array", "items": ["type": "string"], "description": "A feature list card's lines (four at most, a few words each)."],
                "stat_value": ["type": "string", "description": "A stat card's number as it should read: \"10×\", \"2,500+\", \"99.9%\". It counts up from zero."],
                "stat_label": ["type": "string", "description": "What the number counts: \"faster than by hand\"."],
                "url": ["type": "string", "description": "An end card's web address, under its call to action."],
                "outro_line": ["type": "string", "description": "An outro end card's line between the name and the button (its call to action, outro_tagline): the video's headline, say."],
                "intro_length": ["type": "number", "description": "How long the intro plays, 1.5-6 s (2.5)."],
                "outro_length": ["type": "number", "description": "How long the outro plays, 1.5-6 s (3). A short video ends better on 2-2.5."],
                "logo_from_recording": ["type": "array", "items": ["type": "number"], "description": "The cards' logo cut from the recording when there's no icon file: [time (video seconds), x, y, w, h], the area 0...1 of the recorded screen (the app's own glyph, a website's logo), its corners rounded like an app icon's."]
            ],
            "required": ["project"]
        ]
    ],
    [
        "name": "edit_timeline",
        "description": "Cut and arrange the recording of a project open in Bezelcut, each call one undo step named for you; titles, camera moves and sounds follow the footage they're on. split at a time (split_all: the video and every device clip there); delete_range from-to (closing the gap); delete_clip (closing up; with gap true it leaves the clip's time as a gap, where the device leaves the frame and the background shows, and nothing after it moves; on a gap it closes the gap); close_gaps; keep (only the stretches of the recording you list, by its own seconds, back to back: one step for a whole rough cut); speed of a clip; freeze (hold a frame); slip (show earlier or later footage in a clip's place); roll (move the cut before a clip, the video keeping its length); trim (the in and out points); ending (how the device leaves at the end, or holds; and how it arrives); snap_to_beat (line the cuts, titles and camera moves up with the music's beat); fold (a foldable phone eases to a pose at a time, e.g. closed at 0 and open at 2: the unfolding; with id, changes that fold) and delete_fold; row (switch a timeline row off or on, or lock it: only the user unlocks); list (the clips, the folds, and each row's on and locked). Times are seconds of the video from its in point, except keep's ranges and slip's by, which are the recording's own seconds (describe_project gives both for each clip).",
        "inputSchema": [
            "type": "object",
            "properties": [
                "project": ["type": "string", "description": "The project open in Bezelcut: \"live\" or \"live:<id>\" from bezelcut_status (open_project opens one)."],
                "undo_group": ["type": "string", "description": "A name for a change made over several calls (\"Rough cut\"): consecutive calls with the same group are one undo step, until the user edits in between."],
                "expected_revision": ["type": "integer", "description": "Only change it if the project is still at this revision (every result reports revision); otherwise STALE_STATE and nothing changes."],
"op": ["type": "string", "enum": ["split", "split_all", "delete_range", "delete_clip", "close_gaps", "keep", "speed", "freeze", "slip", "roll", "trim", "ending", "snap_to_beat", "fold", "delete_fold", "lid", "row", "list"]],
                "row": ["type": "string", "enum": ["titles", "captions", "camera", "device", "rotation", "blur", "video", "taps", "music", "voice", "effects", "cover"], "description": "row: the timeline row. list gives each row's on and locked."],
                "on": ["type": "boolean", "description": "row: false leaves the row out of the preview and export (its things stay, to switch back on); true plays it again. Blurs and the video can't be switched off."],
                "locked": ["type": "boolean", "description": "row: true locks it, so neither the user's drags nor agents change it. Only the user unlocks."],
                "lid_deg": ["type": "number", "description": "lid (a Realistic laptop): the angle its lid eases to from `time`, degrees from shut: 0 shut, 92 as it rests open, up to 135 leaning back; `seconds` is how long it takes (1.2). Keys take over from the lid's own opening (set_style lid_opens) at the first one. A slow reveal: time 0 lid_deg 0 seconds 0.1, then time 0.4 lid_deg 101 seconds 2.5. A close to end on: lid_deg 0 seconds 2, about 2.5 s before the end. With id it changes a key; delete_fold with its id removes it (ids: describe_project's lid_keys)."],
                "lid_open": ["type": "number", "description": "lid: the same as a share, 0 shut to 1 at rest."],
                "pose": ["type": "string", "enum": ["closed", "book", "open", "open-portrait", "handheld", "tabletop", "tent"], "description": "fold: the pose the phone eases to."],
                "fold_deg": ["type": "number", "description": "fold: the hinge's angle, 0-180, when the pose's own isn't it."],
                "exit": ["type": "string", "enum": ["hold", "slide", "flip", "tumble", "drop", "push", "fade", "dip-to-black"], "description": "ending: how the device leaves at the end; hold keeps it on the last frame; fade dissolves through the background; dip-to-black fades the whole scene to black."],
                "entrance": ["type": "string", "enum": ["none", "slide", "flip", "tumble", "drop", "push", "fade", "dip-to-black"], "description": "ending: how the device arrives at the start (none: the motion preset's own arrival)."],
                "id": ["type": "string", "description": "The clip (ids from describe_project); for roll, the clip after the cut. fold, delete_fold: the fold (describe_project's folds)."],
                "time": ["type": "number", "description": "split, freeze: where. fold: when the phone starts to move."],
                "gap": ["type": "boolean", "description": "delete_clip: leave the clip's time empty (the background shows) instead of closing up."],
                "from": ["type": "number"], "to": ["type": "number", "description": "delete_range: the stretch to cut; roll: where the cut goes."],
                "ranges": ["type": "array", "items": ["type": "array", "items": ["type": "number"]], "description": "keep: [[start, end], …] in the recording's seconds, played in this order."],
                "rate": ["type": "number", "description": "speed: 0.1-8 (2 is twice as fast)."],
                "seconds": ["type": "number", "description": "freeze: how long to hold (default 1). fold: how long the move takes (default 0.75)."],
                "by": ["type": "number", "description": "slip: recording seconds to shift the clip's footage (negative is earlier); roll: seconds to move the cut."],
                "in_point": ["type": "number", "description": "trim: seconds of the edited timeline where the video starts."],
                "out_point": ["type": "number", "description": "trim: where it ends."]
            ],
            "required": ["project", "op"]
        ]
    ],
    [
        "name": "edit_devices",
        "description": "The extra devices of a project open in Bezelcut (Device 2, 3…, and a face cam), each call one undo step named for you. add a device for a recording or screenshot (or, with after, more clips on that same device, played one after another); set where it stands, how it turns, its style, name and timing; layout (arrange all the devices); delete a clip (its time on the device stays empty) or (whole_device) the device; ripple_delete a clip (the device's later clips move up); close_gaps (a device's clips back to back); split_clip at a time (two clips on the device, each to delete, move or trim); move_to_row (a clip onto another device, row: the id of any clip there, taking that device's look; or row \"new\", a device of its own); reorder; cut a device's own recording: split, delete_part, speed, freeze at a time on its clip; move: a device move (it eases to a pose and holds it, or back), for any device (no id: Device 1); list (each device: place, style, clips with their parts, moves). Times are seconds of the video from its in point. Positions are in device heights from the centre (x right, y down, z toward the camera).",
        "inputSchema": [
            "type": "object",
            "properties": [
                "project": ["type": "string", "description": "The project open in Bezelcut: \"live\" or \"live:<id>\" from bezelcut_status (open_project opens one)."],
                "undo_group": ["type": "string", "description": "A name for a change made over several calls: consecutive calls with the same group are one undo step, until the user edits in between."],
                "expected_revision": ["type": "integer", "description": "Only change it if the project is still at this revision; otherwise STALE_STATE and nothing changes."],
                "op": ["type": "string", "enum": ["add", "set", "layout", "delete", "ripple_delete", "close_gaps", "split_clip", "move_to_row", "reorder", "split", "delete_part", "speed", "freeze", "move", "list"]],
                "id": ["type": "string", "description": "The device clip (ids from list). move: the device to move (none: Device 1)."],
                "path": ["type": "string", "description": "add: absolute path of a recording or screenshot."],
                "paths": ["type": "array", "items": ["type": "string"], "description": "add: several files (with after: played one after another)."],
                "after": ["type": "string", "description": "add: a clip id: the files play on that device after its last clip."],
                "layout": ["type": "string", "enum": ["angledPair", "sideBySide", "heroAndSupport", "fan", "sequence", "ecosystemDesk"], "description": "add, layout: how the devices are arranged at real sizes, no screen covered, inside the frame (ecosystemDesk stands them on a 3D desk, a phone on its MagSafe stand; on a desk every layout but sequence does)."],
                "x": ["type": "number"], "y": ["type": "number"], "z": ["type": "number"],
                "scale": ["type": "number", "description": "Size against Device 1 (0.9 is a little smaller)."],
                "yaw": ["type": "number", "description": "set: the device's turn, degrees. move: degrees to turn to."],
                "pitch": ["type": "number"], "roll": ["type": "number"],
                "style": ["type": "string", "enum": ["realistic", "flat", "screen"], "description": "screen: the recording alone, no device round it."],
                "device": ["type": "string", "enum": ["laptop", "macbook-pro-14", "macbook-pro-16", "macbook-pro-14-notch", "macbook-pro-16-notch", "imac-24", "studio-display", "studio-display-xdr", "iphone-pro", "iphone-pro-max", "iphone-17", "iphone-air", "iphone-duo", "pixel-10-pro", "pixel-10-pro-xl", "galaxy-s26-ultra", "watch", "watch-ultra", "watch-ultra-4"], "description": "set: which device it is."],
                "device_color": ["type": "string", "description": "set: its named finish OR any #RRGGBB hex string for a custom anodised metallic body colour. Named finishes — iPhone Pro: silver, black, glacier, burgundy, blue, orange. iPhone 17: lavender, sage, mist-blue, white, black. iPhone Air: sky-blue, light-gold, cloud-white, space-black. iPhone Duo: night-sky, star-white. Pixel: obsidian, porcelain, moonstone, jade. Galaxy: black, white, sky-blue, cobalt-violet, silver-shadow, pink-gold. MacBook Pro: silver, space-black. Studio Display / XDR: silver. iMac: silver, blue, green, yellow, orange, pink, purple. Apple Watch: jet-black, silver, space-gray, rose-gold. Apple Watch Ultra and Ultra 4: natural-titanium, black-titanium."],
                "hide_notch": ["type": "boolean", "description": "set: hides Dynamic Island, camera punch-hole, or MacBook notch on this device."],
                "linked": ["type": "boolean", "description": "Moves with Device 1 (its motion and moves) or on its own."],
                "hidden": ["type": "boolean"],
                "name": ["type": "string", "description": "set: the device's name on the timeline."],
                "start": ["type": "number", "description": "set, add: when the clip appears. move: when the move starts."],
                "duration": ["type": "number", "description": "set: how long the clip shows. move: how long the move takes (2)."],
                "whole_device": ["type": "boolean", "description": "delete: the device and all its clips, not only this clip."],
                "row": ["type": "string", "description": "move_to_row: the id of a clip on the device to move onto, or \"new\" for a device of its own."],
                "by": ["type": "integer", "description": "reorder: -1 up, 1 down."],
                "time": ["type": "number", "description": "split, delete_part, speed, freeze: where, on the clip's span."],
                "rate": ["type": "number", "description": "speed: 0.1-8."],
                "seconds": ["type": "number", "description": "freeze: how long to hold (1)."],
                "pan_x": ["type": "number"], "pan_y": ["type": "number", "description": "move: shift across the frame, fractions of it."],
                "zoom": ["type": "number", "description": "move: nearer (above 1) or further (0.3-3)."],
                "hold": ["type": "boolean", "description": "move: keep the pose after (true), or ease back."],
                "visible_until": ["type": ["number", "null"], "description": "set with no id: Device 1 leaves the scene at this time (seconds of the video), so later scenes can be other devices alone; null brings it back to the end."]
            ],
            "required": ["project", "op"]
        ]
    ],
    [
        "name": "edit_recording",
        "description": "The recording itself, on a project open in Bezelcut, each call one undo step named for you. Blur areas: blur_add an area (whole video, or time to end), blur_set, blur_delete, blur_find (finds emails, phone, card and bank numbers, keys; names, addresses and passwords aren't looked for). crop: keep an area, or trim top/bottom/left/right; rotate turns footage recorded sideways; reset. Touches: tap, swipe or pinch add them to footage recorded without them (drawn as the tap style shows them, and zoomed to like recorded ones); delete_touches by index. tap_style: shape (ripple, dot, ring), size (0 hides them), opacity, color, hide_recorded (paint over indicators recorded into the video), pointer_scale (Mac recordings). list shows all of it. Positions are fractions of the recording, 0-1 from its top left (before any crop); times are seconds of the video.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "project": ["type": "string", "description": "The project open in Bezelcut: \"live\" or \"live:<id>\" from bezelcut_status (open_project opens one)."],
                "undo_group": ["type": "string", "description": "A name for a change made over several calls (\"Rough cut\"): consecutive calls with the same group are one undo step, until the user edits in between."],
                "expected_revision": ["type": "integer", "description": "Only change it if the project is still at this revision (every result reports revision); otherwise STALE_STATE and nothing changes."],
                "op": ["type": "string", "enum": ["blur_add", "blur_set", "blur_delete", "blur_find", "crop", "tap", "swipe", "pinch", "delete_touches", "tap_style", "list"]],
                "id": ["type": "string"], "ids": ["type": "array", "items": ["type": "string"]],
                "area": ["type": "array", "items": ["type": "number"], "description": "blur_add, blur_set: [x, y, w, h] to blur. crop: [x, y, w, h] to keep."],
                "label": ["type": "string", "description": "blur_add: what it hides (\"Email\"). Default Area."],
                "whole_video": ["type": "boolean", "description": "Blur for the whole video (blur_add's default when no time is given)."],
                "time": ["type": "number", "description": "Seconds of the video: when a blur starts, or when a touch happens."],
                "end": ["type": "number", "description": "Blur: when it ends."],
                "duration": ["type": "number", "description": "Touch: how long the finger is down (tap 0.12, swipe 0.35, pinch 0.6 s). Blur: length when end isn't given."],
                "x": ["type": "number", "description": "Touch: where it starts on the recording, 0-1 from the left."],
                "y": ["type": "number", "description": "0-1 from the top."],
                "to_x": ["type": "number", "description": "Swipe: where the finger lifts."],
                "to_y": ["type": "number"],
                "direction": ["type": "string", "enum": ["out", "in"], "description": "Pinch: out spreads the fingers (zoom in), in closes them. Default out."],
                "indices": ["type": "array", "items": ["type": "integer"], "description": "delete_touches: which, by index from list."],
                "top": ["type": "number", "description": "crop: share of the recording to trim off the top (0-0.45)."],
                "bottom": ["type": "number"], "left": ["type": "number"], "right": ["type": "number"],
                "rotate": ["type": "integer", "enum": [0, 90, 180, 270], "description": "crop: turn the recording clockwise, for footage recorded sideways."],
                "reset": ["type": "boolean", "description": "crop: remove the crop and any turn."],
                "shape": ["type": "string", "enum": ["ripple", "dot", "ring"], "description": "tap_style: ripple a dot with a ring spreading from it; dot and ring stay while the finger is down."],
                "size": ["type": "number", "description": "tap_style: 0-1; 0 hides them."],
                "opacity": ["type": "number", "description": "tap_style: 0.05-1."],
                "color": ["type": "string", "description": "tap_style: #RRGGBB, or auto (from the background)."],
                "hide_recorded": ["type": "boolean", "description": "tap_style: paint over touch indicators recorded into the video."],
                "pointer_scale": ["type": "number", "description": "tap_style: a Mac recording's pointer size, 0 hides it (1.5 default)."]
            ],
            "required": ["project", "op"]
        ]
    ],
    [
        "name": "code_clip",
        "description": "Code clips: app screens (or any designed motion) Bezelcut draws from a web page you write, filmed at a device's screen size on a clock of the page's own and played like a recording: on Device 1, on a device of its own, or after another clip. Use them when there's no recording: a made-up app, a screen not built yet, a watch face, a desktop. create: name, source (a whole HTML document: inline CSS and JS; pictures by `images`), controls (at least one: what anyone would change later, its words, colours, numbers), size (the device), duration; place says where it plays (new_project opens a window playing it as Device 1; new_device adds a device; device1 adds it after Device 1's last clip; after follows a device clip). Time: CSS animations, transitions, setTimeout and requestAnimationFrame all run on the clip's clock, and `function render(t, controls)` (seconds) is called every frame. Controls reach the page as `bezelcut.controls.<id>`, CSS `var(--<id>)`, and the words or picture of any element with data-control=\"<id>\". create, update and edit return a filmstrip (look at it), warnings (stretches where nothing moves) and the page's errors with line numbers (nothing changes then). update: new source, values, name, duration, size; edit: exact find/replace `edits` on the source; preview: the filmstrip again; get: the source and controls; list: the project's code clips. Each change is one undo step; the clip's movie is filmed again and swapped in wherever it plays. Read bezelcut_guide section \"code clips\" first.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "project": ["type": "string", "description": "\"live\" or \"live:<id>\" from bezelcut_status; with place new_project (the default with no project), none."],
                "undo_group": ["type": "string", "description": "A name for a change made over several calls: consecutive calls with the same group are one undo step."],
                "expected_revision": ["type": "integer", "description": "Only change it if the project is still at this revision; otherwise STALE_STATE."],
                "op": ["type": "string", "enum": ["create", "update", "edit", "preview", "get", "list"]],
                "id": ["type": "string", "description": "update, edit, preview, get: the code clip (ids from list or create)."],
                "name": ["type": "string", "description": "What the clip is, in a word or three (\"Now Playing\", \"Watch Face\"): its name on the timeline."],
                "source": ["type": "string", "description": "The page: a whole HTML document, its CSS and JS inline. Lay it out at the size's CSS pixels (css_size in the result: an iPhone is 402×874)."],
                "controls": ["type": "array", "items": ["type": "object"], "description": "[{id, type: text|color|number|toggle|choice|image, label, default, min?, max?, step?, options?}]: what people would change about this clip. A color is #RRGGBB; an image's value is a picture's absolute path."],
                "values": ["type": "object", "description": "Control values by id, e.g. {\"title\": \"Midnight Bloom\", \"accent\": \"#FF4FA3\"}. update merges them into the clip's."],
                "reset_values": ["type": "boolean", "description": "update: every control back to its default first."],
                "images": ["type": "object", "description": "Pictures the page uses, by the file name it uses for them: {\"cover.png\": \"/abs/path/cover.png\"}."],
                "size": ["type": "string", "enum": ["iphone", "iphone-pro-max", "iphone-duo", "iphone-duo-cover", "watch", "watch-ultra", "laptop", "mac-window", "pixel-10-pro", "pixel-10-pro-xl", "galaxy-s26-ultra"], "description": "The screen it's drawn for (default iphone). The device it plays on is picked from it, as for a recording."],
                "width": ["type": "integer", "description": "Instead of size: the movie's width in pixels."],
                "height": ["type": "integer"],
                "pixel_scale": ["type": "number", "description": "With width and height: pixels per CSS pixel (2)."],
                "duration": ["type": "number", "description": "Seconds (0.2-60; default 5)."],
                "fps": ["type": "number", "enum": [24, 25, 30, 60], "description": "Frames a second (30; 60 for fast motion)."],
                "place": ["type": "string", "enum": ["new_project", "new_device", "device1", "after", "cover", "none"], "description": "create: where it plays. cover: an iPhone Duo's cover screen, seen while it's shut (size iphone-duo-cover)."],
                "after": ["type": "string", "description": "place after: the device clip it follows (edit_devices list)."],
                "start": ["type": "number", "description": "place new_device: when the device appears, seconds of the video."],
                "layout": ["type": "string", "enum": ["angledPair", "sideBySide", "heroAndSupport", "fan", "sequence"], "description": "place new_device: arrange all the devices."],
                "x": ["type": "number"], "y": ["type": "number"], "z": ["type": "number"],
                "yaw": ["type": "number"], "pitch": ["type": "number"], "roll": ["type": "number"],
                "device_scale": ["type": "number", "description": "place new_device: its size against Device 1."],
                "edits": ["type": "array", "items": ["type": "object"], "description": "edit: [{find, replace, all?}], applied in order; each find copied exactly from get's source."],
                "frames": ["type": "integer", "description": "How many moments the filmstrip shows (2-10, default 6)."]
            ],
            "required": ["op"]
        ]
    ],
    [
        "name": "edit_audio",
        "description": "Music, voice-over and sounds on a project open in Bezelcut, each call one undo step named for you. recording sets the volume of the recording's own sound (0 mutes it). add a file on a lane (music starts at 0, loops, fades and ducks under the voice, as Bezelcut adds it; its beat is found for snap_to_beat); set volume, start, fades, loop, ducking or length; delete; list.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "project": ["type": "string", "description": "The project open in Bezelcut: \"live\" or \"live:<id>\" from bezelcut_status (open_project opens one)."],
                "undo_group": ["type": "string", "description": "A name for a change made over several calls (\"Rough cut\"): consecutive calls with the same group are one undo step, until the user edits in between."],
                "expected_revision": ["type": "integer", "description": "Only change it if the project is still at this revision (every result reports revision); otherwise STALE_STATE and nothing changes."],
"op": ["type": "string", "enum": ["add", "set", "delete", "recording", "list"], "description": "recording sets the recording's own sound (taps, the app's sounds) with volume."],
                "id": ["type": "string"], "ids": ["type": "array", "items": ["type": "string"]],
                "path": ["type": "string", "description": "add: an audio file (or a video, for its sound)."],
                "lane": ["type": "string", "enum": ["music", "voice", "effects"], "description": "add: default music."],
                "time": ["type": "number", "description": "Where it starts, in seconds of the video."],
                "volume": ["type": "number", "description": "0-2 (1 is as recorded)."],
                "fade_in": ["type": "number"], "fade_out": ["type": "number"],
                "loop": ["type": "boolean"], "duck": ["type": "boolean", "description": "Music: quieter under the voice."],
                "source_in": ["type": "number", "description": "Where in the file it starts playing."],
                "length": ["type": "number", "description": "How long it plays."]
            ],
            "required": ["project", "op"]
        ]
    ],
    [
        "name": "edit_captions",
        "description": "Captions (the words spoken, on screen) on a project open in Bezelcut, each call one undo step named for you: transcribe (on this Mac, from the recording's sound or the voice-overs), set_srt (SRT or WebVTT text, or a file, timed from the video's in point), lines (every line as JSON, replacing all), edit (one line's words or times, by index or id), delete (one line), density (split the same words into lines again, words_per_line), style (preset: a built-in look, or the name of one the user saved; list_presets lists the built-ins, and an unknown name answers with every choice, the user's own included), on, off, clear, list (every line, numbered, with times in seconds of the video).",
        "inputSchema": [
            "type": "object",
            "properties": [
                "project": ["type": "string", "description": "The project open in Bezelcut: \"live\" or \"live:<id>\" from bezelcut_status (open_project opens one)."],
                "undo_group": ["type": "string", "description": "A name for a change made over several calls (\"Rough cut\"): consecutive calls with the same group are one undo step, until the user edits in between."],
                "expected_revision": ["type": "integer", "description": "Only change it if the project is still at this revision (every result reports revision); otherwise STALE_STATE and nothing changes."],
"op": ["type": "string", "enum": ["transcribe", "set_srt", "lines", "edit", "delete", "density", "style", "on", "off", "clear", "list"]],
                "srt": ["type": "string"], "path": ["type": "string", "description": "set_srt: a .srt or .vtt file."],
                "index": ["type": "integer", "description": "edit, delete: the line's number from list (1 is the first)."],
                "id": ["type": "string", "description": "edit, delete: the line's id from list, in place of index."],
                "text": ["type": "string", "description": "edit: the line's new words (their highlight timings spread evenly over it)."],
                "start": ["type": "number", "description": "edit: when the line shows, in seconds of the video (its words move with it)."],
                "end": ["type": "number", "description": "edit: when it goes."],
                "lines": ["type": "array", "items": ["type": "object"], "description": "lines: every line, replacing all: [{\"text\": …, \"start\": seconds, \"end\": seconds}, …]."],
                "words_per_line": ["type": "integer", "description": "density: the most words to a line, 1-12: 3 for punchy social captions, 5 the default, 8 or more for full sentences. Lines also break at pauses."],
                "preset": ["type": "string", "description": "A built-in look (boldPop, cleanPill, editorial, outline, minimal, karaoke, socialLines, highlighter, smokeGlass, gradientPill, subtitle, neon, mono, punchYellow) or the name of one the user saved."]
            ],
            "required": ["project", "op"]
        ]
    ],
    [
        "name": "apply_board",
        "description": "Your storyboard, built in one call and one undo step, on a project open in Bezelcut: the shots' stretches of the recording in order become the cut (each at its speed); each shot is framed as you say by Bezelcut's director, who moves, turns and lands the camera (on the music's beat), cuts on the action and pulls back where it would hide a title or graze the frame's edge; and each shot's words become a title, placed clear of the device. Plan it from analyze_recording's map (its moments, and the controls tapped). Returns each shot as it plays and how it was framed, the clips, and what's left to check. Run polish_project after: it keeps your framing.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "project": ["type": "string", "description": "The project open in Bezelcut: \"live\" or \"live:<id>\" from bezelcut_status (open_project opens one)."],
                "shots": ["type": "array", "description": "The shots, in the order they play (1-40).", "items": [
                    "type": "object",
                    "properties": [
                        "from": ["type": "number", "description": "Where the shot starts in the recording, in seconds of the recording."],
                        "to": ["type": "number", "description": "Where it ends in the recording (at least 0.3 s after from)."],
                        "frame": ["description": "What the camera frames: \"auto\" (default: each tap in the shot, on its control, else what changes), \"close\" (the first thing that happens, close), \"wide\" (the whole device), {\"control\": \"General\"} (those words on screen, tapped or not), or {\"area\": [x, y, w, h]} (0...1 of the screen from its top left; it fills the frame: on a page or a window, half the screen's width or less reads)."],
                        "words": ["type": "string", "description": "A title over this shot (the same words on shots in a row are one title across them). Any shot with words replaces the project's titles (pictures stay)."],
                        "speed": ["type": "number", "description": "0.25-4, 1 as recorded."],
                    ],
                    "required": ["from", "to"],
                ]],
                "app_name": ["type": "string", "description": "The app's name. A 9:16 video of a phone then ends on an end card: the name, your first words and where to get it. Without it, the brand kit's name is used, and with neither there's no ending."],
                "undo_group": ["type": "string", "description": "A name for a change made over several calls: consecutive calls with the same group are one undo step, until the user edits in between."],
                "expected_revision": ["type": "integer", "description": "Only change it if the project is still at this revision; otherwise STALE_STATE and nothing changes."],
            ],
            "required": ["project", "shots"]
        ]
    ],
    [
        "name": "make_video",
        "description": "Make It for Me: the finished video for where it's going, in one call and one undo step, on a project open in Bezelcut. It keeps the stretch of the recording where the most happens (for the destination's length), picks the template that suits the destination, titles it with the headline given (over a phone, the first seconds' hook, big and on two lines; on an opening card for a launch or a wide recording), ends a reel of a phone's recording, or a website's hero, on an end card over the app (app_name, the headline, a button), adds the music and cuts to its beat, directs the camera onto each control tapped, polishes it, reviews it and exports every shape the destination takes. Returns what it did, the files, notes and anything left to check. Undo takes it all back. Start here for a first version; refine with the editing tools after.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "project": ["type": "string", "description": "The project open in Bezelcut: \"live\" or \"live:<id>\" from bezelcut_status (open_project opens one)."],
                "destination": ["type": "string", "enum": ["reels", "appStore", "website", "launch", "walkthrough"], "description": "reels: 9:16, about 15 s. appStore: both App Store preview sizes, 15-30 s. website: 16:9 hero, about 12 s. launch: 16:9 and 1:1, about 20 s, with cards naming the app. walkthrough: 16:9, the whole recording."],
                "headline": ["type": "string", "description": "The headline: a few words on what the app does (describe_project's tapped words help). Omit for none."],
                "app_name": ["type": "string", "description": "The app's name: a launch's opening and closing cards (the headline under it), and the end card a reel or a website's hero ends on."],
                "button": ["type": "string", "description": "The end card's button, e.g. \"Try it free\" (default: the App Store's for a phone, \"Download for Mac\" for a Mac window, \"Get started\" for a website)."],
                "logo": ["type": "string", "description": "Absolute path of the app's icon (a picture) for the end card, beside its name. Without one (or a brand kit's), the card has no icon."],
                "logo_from_recording": ["type": "array", "items": ["type": "number"], "description": "Or the icon cut from the recording: [time (video seconds), x, y, w, h], the area 0...1 of the recorded screen (the app's own glyph, a website's logo), its corners rounded like an app icon's."],
                "music": ["type": "string", "description": "Absolute path of a music file to add and cut to."],
                "folder": ["type": "string", "description": "Absolute path of the folder to export into (default: the project's folder, or Movies/Orbito)."],
                "undo_group": ["type": "string", "description": "A name for a change made over several calls: consecutive calls with the same group are one undo step, until the user edits in between."],
                "expected_revision": ["type": "integer", "description": "Only change it if the project is still at this revision; otherwise STALE_STATE and nothing changes."],
            ],
            "required": ["project", "destination"]
        ]
    ],
    [
        "name": "polish_project",
        "description": "Run Bezelcut's Polish Whole Video on a project open in it, as one undo step named for you: it cuts where nothing happens, directs the camera onto the taps, gives the ending time to land, moves titles off the device and makes them readable, fixes cuts through a gesture, a device at the edge or turned away, too many typefaces, and lines the video up with the music's beat. It never rewords anything. Returns what it did and what's left to check (by hand, or with the editing tools).",
        "inputSchema": [
            "type": "object",
            "properties": [
                "project": ["type": "string", "description": "The project open in Bezelcut: \"live\" or \"live:<id>\" from bezelcut_status (open_project opens one)."],
                "undo_group": ["type": "string", "description": "A name for a change made over several calls (\"Rough cut\"): consecutive calls with the same group are one undo step, until the user edits in between."],
                "expected_revision": ["type": "integer", "description": "Only change it if the project is still at this revision (every result reports revision); otherwise STALE_STATE and nothing changes."],

            ],
            "required": ["project"]
        ]
    ],
    [
        "name": "export_project",
        "description": "Write a project open in Bezelcut to a file, as Share does: .mp4 (HEVC, or H.264 for the App Store), .mov (ProRes 4444, keeps a transparent background), .gif, or .png (one frame). It waits until the file is written and shows progress in the user's window. Refuses (STAND_IN_TITLES) while a title still has a template's stand-in words, and (PREVIEW_LENGTH) an App Store preview outside 15-30 s: fix those first. start and end export part of the video (the motion and moves play as they do there). preview true makes a quick 1080p 30 fps H.264 for the user to watch (path optional) and returns a contact sheet of it to look at. Unlicensed copies of Bezelcut mark the video (watermarked: true).",
        "inputSchema": [
            "type": "object",
            "properties": [
                "project": ["type": "string", "description": "\"live\" or \"live:<id>\" from bezelcut_status."],
                "path": ["type": "string", "description": "Absolute path of the file to write; its extension picks the format (optional with preview)."],
                "replace": ["type": "boolean", "description": "Write over a file already there (default false)."],
                "aspect": ["type": "string", "description": "Export in another shape than the project's (16:9, 21:9, 4:3, 3:2, 9:16, 4:5, 3:4, 2:3, 1:1, appstore-886x1920, appstore-1080x1920, appstore-1920x886, appstore-iphone-1290x2796, appstore-ipad-2064x2752, appstore-mac-2880x1800, or custom with width & height). Check it first with review_project export_shapes."],
                "width": ["type": "integer", "description": "Custom export width in pixels (320-3840, even; paired with height)."],
                "height": ["type": "integer", "description": "Custom export height in pixels (320-3840, even; paired with width)."],
                "quality": ["type": "string", "enum": ["1080p", "1440p", "4k"], "description": "The shorter side: 1080, 1440 or 2160 px. Default: the project's export setting."],
                "codec": ["type": "string", "enum": ["hevc", "h264"], "description": ".mp4: HEVC (default, smaller) or H.264 (plays everywhere, older browsers and social uploads)."],
                "max_mbps": ["type": "number", "description": ".mp4: the most the video averages, in megabits a second, for a small web file: about 4-8 for a 1080p hero, 10-16 for 4K. Default: Bezelcut's own (about 40 for 4K60 HEVC)."],
                "fps": ["type": "integer", "description": "24, 25, 30, 50 or 60 (App Store previews are always 30)."],
                "time": ["type": "number", "description": ".png: the moment, in seconds of the video from its in point (default its final pose)."],
                "gif_width": ["type": "integer", "description": ".gif: width in pixels (240-1920; it shrinks to keep the file small)."],
                "start": ["type": "number", "description": "Export from here: seconds of the video from its in point (an intro card plays before 0; leave start out to begin with it)."],
                "end": ["type": "number", "description": "Export up to here (leave it out to run to the end, end card included)."],
                "preview": ["type": "boolean", "description": "A quick preview for the user: 1080p, 30 fps, H.264, written over the last preview unless you give path; a contact sheet of it comes back too."]
            ],
            "required": ["project"]
        ]
    ],
    [
        "name": "save_project",
        "description": "Save a project open in Bezelcut: to its own file, or (path) as a new .orbito package, which takes copies of its recordings and media with it. Bezelcut also saves by itself as it goes.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "project": ["type": "string", "description": "\"live\" or \"live:<id>\" from bezelcut_status."],
                "path": ["type": "string", "description": "Where to save it as a new .orbito package (needed for a project never saved)."]
            ],
            "required": ["project"]
        ]
    ],
    [
        "name": "inspect_media",
        "description": "Inspect a screen recording or screenshot (resolution, aspect ratio, duration, detected device type, audio presence).",
        "inputSchema": [
            "type": "object",
            "properties": [
                "path": ["type": "string", "description": "Absolute path to a .mov/.mp4 screen recording or .png/.jpg/.heic screenshot."]
            ],
            "required": ["path"]
        ]
    ],
    [
        "name": "list_presets",
        "description": "List all 39 3D motion presets, built-in studio looks, multi-device layouts, caption styles, and export aspect ratios supported by Bezelcut.",
        "inputSchema": ["type": "object", "properties": [:]]
    ],
    [
        "name": "list_simulators",
        "description": "List all currently booted iOS Simulators available on this Mac.",
        "inputSchema": ["type": "object", "properties": [:]]
    ],
    [
        "name": "make_videos_for_app",
        "description": "Zero touch: finished videos of an iOS app from nothing but the app, in one call. Bezelcut builds it (project) or installs it (app_path) or takes it installed (bundle_id) on a booted Simulator, sets the status bar to Apple's 9:41 and grants its permissions, opens it, gets past its first-run screens (Continue, Get started, Not now), and reads its screens to find what to show: its main button (never one that buys, deletes, signs out or leaves the app; never a paywall) and up to three of its tabs, scrolling where there's more below. Then it records a clean take of that from the app's start, opens it as a project and makes a finished video of it for each destination (default reels, appStore and website, each exported in its shapes), titled with the headline given or else the app's own first heading, ending on the app's name. Takes a few minutes. Stops with SIGN_IN if the app wants signing into first (sign in once on the Simulator, then run it again). Needs Bezelcut running (bezelcut_status) with a window open. For more control, do the same by hand: simulator_app, record, gesture, make_video.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "bundle_id": ["type": "string", "description": "An app installed on the Simulator (simulator_app list)."],
                "project": ["type": "string", "description": "Or: a .xcodeproj or .xcworkspace to build and install."],
                "scheme": ["type": "string"],
                "app_path": ["type": "string", "description": "Or: a .app built for the Simulator."],
                "source": ["type": "string", "description": "The Simulator (from list_simulators); with one booted it can be left out."],
                "headline": ["type": "string", "description": "The video's words (default: the one Claude gives the take, else the app's first heading, if it has one of 2-7 words)."],
                "show": ["type": "string", "description": "What the take should show, in a sentence (\"adding a habit and ticking it off\"). Default: what the app is for, as its screens say."],
                "explorer": ["type": "string", "enum": ["claude", "rules"], "description": "Who chooses what the take shows. claude (default when Claude Code is installed): reads each screen and picks one move at a time (taps, typing, scrolling), Bezelcut refusing what it never does by itself. rules: the largest safe button three deep, then the tabs. The reply's chosen_by says which it was."],
                "look": ["type": "boolean", "description": "Send Claude a picture of every screen as well as its words. Default: only for screens drawn mostly without names (a game, a canvas, icon-only buttons), where it may then tap a spot on the picture."],
                "keep_changes": ["type": "boolean", "description": "Default false: the app's data is copied aside once it's past its first run and put back before the take and after the run, so exploring leaves no trace (in the take or in the app). true leaves whatever the run did in the app."],
                "location": ["type": "string", "description": "\"latitude,longitude\" for an app with a map or nearby places."],
                "fresh": ["type": "boolean", "description": "Wipe the app's data first so it opens as on first install: onboarding, free uses not yet spent. Signs it out and loses what's in it: only for a test copy, never an app someone uses."],
                "destinations": ["type": "array", "items": ["type": "string", "enum": ["reels", "appStore", "website", "launch", "walkthrough"]], "description": "Default reels, appStore, website."],
                "folder": ["type": "string", "description": "Absolute path of the folder to export into."]
            ]
        ]
    ],
    [
        "name": "simulator_app",
        "description": "Get the app to film onto a booted iOS Simulator and ready for a take, with no Bezelcut window needed. list: the apps installed that aren't Apple's. build: builds an Xcode project or workspace (project, optional scheme) for that simulator and installs it, returning its bundle_id (a first build can take minutes). install: installs a built .app (app_path). launch: opens bundle_id from its start (closed first); fresh wipes its data first so it opens as on first launch (onboarding included). stage: the status bar as Apple's own pictures show it (9:41, full bars and battery, no carrier) and bundle_id given every permission it asks for, so no alert comes up mid-take (granting closes the app: an open one is opened again), and with location (\"latitude,longitude\") where the simulator is, for an app with a map or nearby places; unstage puts the status bar back. Order: build or install, stage, launch, read. Name the Simulator with source (from list_simulators or record sources: a UDID, name or simulator:<udid>); with one booted it can be left out.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "op": ["type": "string", "enum": ["list", "build", "install", "launch", "stage", "unstage"]],
                "source": ["type": "string"],
                "project": ["type": "string", "description": "build: path to a .xcodeproj or .xcworkspace."],
                "scheme": ["type": "string", "description": "build: the scheme (default: the one named like the project, else its first app scheme)."],
                "app_path": ["type": "string", "description": "install: path to a .app built for the simulator."],
                "bundle_id": ["type": "string"],
                "fresh": ["type": "boolean", "description": "launch: wipe the app's data first (default false)."],
                "grant": ["type": "boolean", "description": "stage: grant the app every permission (default true)."],
                "location": ["type": "string", "description": "stage: where the simulator is, \"latitude,longitude\" (e.g. \"51.5246,-0.0786\" for a London street)."]
            ],
            "required": ["op"]
        ]
    ],
    [
        "name": "record",
        "description": "Record a running iOS Simulator from Bezelcut, as its Record menu does, and open the take as a project. sources lists the Simulators; start begins recording one (nothing else may be recording); stop finishes it and opens it in a window, returning that project (\"live:<id>\") with the still time between touches already cut (Bezelcut's first pass: its Undo is the first step); cancel abandons it; status says what's being recorded. Play the take yourself with gesture: each tap and swipe is noted where and when it landed, so the video's tap rings and zooms follow them. An iPhone Duo is folded and turned with pose (closed, book, open, …) like the pose buttons in Bezelcut's menu bar: during a take each fold is marked on the timeline, and before one (name the Duo with source) it sets the starting pose. A fold takes a moment, seconds on a simulator just started: gesture look shows when it's made. Needs Bezelcut running (bezelcut_status).",
        "inputSchema": [
            "type": "object",
            "properties": [
                "op": ["type": "string", "enum": ["sources", "start", "stop", "cancel", "status", "pose"]],
                "source": ["type": "string", "description": "start, and pose before a take: the Simulator, by its source from sources (simulator:<udid>) or its name. May be left out when only one is running."],
                "pose": ["type": "string", "enum": ["closed", "book", "open", "open-portrait", "handheld", "tabletop", "tent"], "description": "pose: closed (shut, the cover screen showing), book (half open), open (flat, the inner screen), open-portrait (flat and upright), handheld and tabletop (like a small laptop), tent."]
            ],
            "required": ["op"]
        ]
    ],
    [
        "name": "gesture",
        "description": "Look at a running iOS Simulator's screen and touch it, with no mouse and no Simulator window. look returns a picture of the screen and, by name, what's on it as VoiceOver reads it (elements: role, label, value, id, selected, frame and center as 0-1 of the screen); read returns only the elements, faster, with no picture. tap, long-press and swipe land at x, y given as 0-1 of the screen from its top left: tap an element at its center. A swipe is a finger drawn from one point to another that eases to a stop (a list stays where it's let go); with flick it's lifted at speed and the list runs on. While record is recording that Simulator, each touch is noted in the take where and when it landed; otherwise name the Simulator with source, to set the app up before a take. Look again after each touch: the app may still be moving. An iPhone Duo takes screen inner or outer (default: the one that's lit); touches on its cover aren't drawn in the video, which shows the inner screen. type types text into the field that has the keyboard (tap the field first), a key at a time as a person would; key presses one key (return to submit, delete, tab, escape, arrows). Only what a US keyboard has can be typed: no accents or emoji.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "op": ["type": "string", "enum": ["look", "read", "tap", "long-press", "swipe", "type", "key"]],
                "text": ["type": "string", "description": "type: what to type. A line break presses return."],
                "key": ["type": "string", "enum": ["return", "tab", "delete", "escape", "space", "up", "down", "left", "right"], "description": "key: the key to press."],
                "source": ["type": "string", "description": "The Simulator, when it isn't being recorded: its source from record sources (simulator:<udid>) or its name. May be left out when only one is running."],
                "screen": ["type": "string", "enum": ["inner", "outer"], "description": "iPhone Duo: which screen. Default: the one that's lit."],
                "x": ["type": "number", "description": "tap, long-press: across the picture, 0-1."],
                "y": ["type": "number", "description": "Down the picture, 0-1."],
                "from_x": ["type": "number"], "from_y": ["type": "number"],
                "to_x": ["type": "number"], "to_y": ["type": "number", "description": "swipe: where the finger starts and ends. Swiping up (to_y smaller) scrolls a list down."],
                "seconds": ["type": "number", "description": "How long the finger is down: a swipe's travel (0.45; a flick 0.22), a long-press's hold (0.8). type: the time between keys (0.06)."],
                "flick": ["type": "boolean", "description": "swipe: lift at speed so the list keeps scrolling."]
            ],
            "required": ["op"]
        ]
    ],
    [
        "name": "analyze_recording",
        "description": "What happens in a recording, read on this Mac: start here to plan a video. Returns what_happens: each screen it shows (when, its title read off it, its most prominent words), every tap and swipe (when, where, the control it's on by its words and area, the screen it opens), scrolls, stretches where nothing moves, and the moments most worth a close-up, ranked with why. Also finds private info to blur (emails, phones, cards, API keys) and, asked, idle pauses. Takes a video file (path), a saved project (project_path) or one open in Bezelcut (project, which also knows a Mac recording's clicks). Times are seconds of the recording, as edit_timeline keep takes them. Usually a few seconds; the first call in a while can take up to a minute while macOS loads text recognition.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "path": ["type": "string", "description": "Absolute path to the screen recording."],
                "project_path": ["type": "string", "description": "A saved .orbito project: its recording, with the taps it has."],
                "project": ["type": "string", "description": "A project open in Bezelcut (\"live\" or \"live:<id>\"): its recording, with the taps it has."],
                "what_happens": ["type": "boolean", "description": "The map of screens, taps, scrolls, still stretches and ranked moments (default true)."],
                "detect_taps": ["type": "boolean", "description": "Detect recorded touch indicators for ripples & auto-zoom."],
                "find_private_info": ["type": "boolean", "description": "Run on-device Vision OCR scan for emails, phones, keys, card/bank numbers."],
                "find_pauses": ["type": "boolean", "description": "Detect still/idle stretches that can be trimmed."]
            ],
            "required": []
        ]
    ],
    [
        "name": "generate_captions",
        "description": "Transcribe spoken audio from a recording or voice-over file 100% on-device into word-timed caption cues and optional SRT file.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "path": ["type": "string", "description": "Absolute path to a video or audio file with speech."],
                "max_words_per_cue": ["type": "integer", "description": "Maximum words per caption cue (default 5)."],
                "locale": ["type": "string", "description": "BCP-47 locale identifier, e.g. en-US (defaults to system locale)."],
                "save_srt_path": ["type": "string", "description": "Optional absolute path to write a .srt subtitle file."]
            ],
            "required": ["path"]
        ]
    ],
    [
        "name": "create_project",
        "description": "Create an editable .orbito project file (single or multi-device, motion preset, look, titles, rotation markers, captions, music) that can be opened in the Bezelcut Mac app.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "input_path": ["type": "string", "description": "Absolute path to the primary screen recording or screenshot."],
                "output_project_path": ["type": "string", "description": "Absolute path to save the .orbito project: a package (a folder Finder shows as one file) holding Project.json. Bezelcut copies the recordings into it when the project is first saved there."],
                "extra_devices": [
                    "type": "array",
                    "items": ["type": "string"],
                    "description": "Optional list of additional recording/screenshot paths to composite as extra 3D devices."
                ],
                "layout": ["type": "string", "description": "Multi-device layout: angledPair, sideBySide, heroAndSupport, fan, sequence, or ecosystemDesk."],
                "preset": ["type": "string", "description": "Motion preset name (e.g. tilt-slide, float, spin-reveal, orbit-glide)."],
                "look": ["type": "string", "description": "Named studio look: studio, daylight, dramatic, floating, mirror, or mockup."],
                "aspect": ["type": "string", "description": "Output aspect: 16:9, 21:9, 4:3, 3:2, 9:16, 4:5, 3:4, 2:3, 1:1, appstore-886x1920, appstore-1080x1920, appstore-1920x886, appstore-iphone-1290x2796, appstore-ipad-2064x2752, appstore-mac-2880x1800, or custom (with width & height)."],
                "width": ["type": "integer", "description": "Custom pixel width (320-3840, even; paired with height)."],
                "height": ["type": "integer", "description": "Custom pixel height (320-3840, even; paired with width)."],
                "outer_video": ["type": "string", "description": "Optional paired outer cover screen recording or screenshot for iPhone Duo."],
                "outer_video_offset": ["type": "number", "description": "Optional sync offset in seconds for outer_video."],
                "title": ["type": "string", "description": "Optional headline text."],
                "rotation_markers": [
                    "type": "array",
                    "description": "Mid-clip rotation markers: [{at: seconds, angle_deg: 90, duration: 0.65, rotate_content: false}].",
                    "items": ["type": "object"]
                ],
                "captions_srt": ["type": "string", "description": "Optional raw SRT/VTT caption string."],
                "caption_style": ["type": "string", "description": "Caption style preset: boldPop, cleanPill, editorial, outline, minimal, karaoke, socialLines, highlighter, smokeGlass, gradientPill, subtitle, neon, mono, punchYellow."],
                "music_path": ["type": "string", "description": "Optional background music file path."]
            ],
            "required": ["input_path", "output_project_path"]
        ]
    ],
    [
        "name": "open_in_bezelcut",
        "description": "Open an .orbito project or screen recording directly inside the Bezelcut Mac app.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "path": ["type": "string", "description": "Absolute path to an .orbito project, recording, or screenshot."]
            ],
            "required": ["path"]
        ]
    ],
    [
        "name": "review_project",
        "description": "Check a saved .orbito project the way Bezelcut's Polish Whole Video does, all on-device: stretches where nothing happens, an ending that cuts off, zooms that flash by, cuts in the middle of a tap or swipe, an App Store preview outside 15-30 s, the device touching the frame's edge or turned away from its title, too many typefaces, titles too brief or small to read, titles overlapping, over the device or hard to read over the app's screen, and titles or captions off the frame, near its edge, or under the buttons social apps draw over 9:16. Where the device sits is worked out by the same renderer an export uses, in every shape checked. Returns each issue with its time (video seconds from the in point) and a plain description; look at one with render_frame at its time. Polish Whole Video in the app (Insert menu) fixes most of them in one undoable step.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "project_path": ["type": "string", "description": "Absolute path to a saved .orbito project (or give project)."],
                "project": ["type": "string", "description": "A project open in Bezelcut: \"live\" (the one window with a recording) or \"live:<id>\" from bezelcut_status. Shows it as it stands now, unsaved changes included. Or give project_path."],
                "export_shapes": [
                    "type": "array",
                    "items": ["type": "string"],
                    "description": "Other shapes the video will be exported in too (16:9, 9:16, 4:5, 1:1, appstore-886x1920, appstore-1080x1920): their title and caption placement is checked as well."
                ]
            ],
            "required": []
        ]
    ],
    [
        "name": "render_frame",
        "description": "Render one frame of a saved .orbito project exactly as an export draws it (same renderer, titles, captions, cards, camera moves and blur), and show it. Use it to look at your work: at an issue review_project found, after a change, or in another export shape. Also says what's on screen then: the titles (with ids, as review_project names them), the caption, and where the device's screen and body are (corners as 0-1 of the frame, y down). The picture is saved as PNG too.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "project_path": ["type": "string", "description": "Absolute path to a saved .orbito project (or give project)."],
                "project": ["type": "string", "description": "A project open in Bezelcut: \"live\" (the one window with a recording) or \"live:<id>\" from bezelcut_status. Shows it as it stands now, unsaved changes included. Or give project_path."],
                "time": ["type": "number", "description": "Seconds of the video from its in point, as review_project reports times. Below 0 reaches into the intro card, past the video's length into the outro card."],
                "aspect": ["type": "string", "description": "Render in another shape than the project's own (16:9, 9:16, 4:5, 1:1, appstore-886x1920, appstore-1080x1920), framed as an export in that shape would be."],
                "size": ["type": "integer", "description": "The picture's longer side in pixels (default 960, at most 1920)."],
                "output_path": ["type": "string", "description": "Optional absolute path for the PNG (default: a temporary folder)."],
                "inline": ["type": "boolean", "description": "Return the picture itself in the answer (default true). False returns only its path."]
            ],
            "required": ["time"]
        ]
    ],
    [
        "name": "render_contact_sheet",
        "description": "Render a grid of frames across a saved .orbito project (or the times you give), each labelled with its time, exactly as an export draws them, and show it: the whole video's flow, pacing and framing at a glance, for critiquing it as a piece. The sheet is saved as PNG too.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "project_path": ["type": "string", "description": "Absolute path to a saved .orbito project (or give project)."],
                "project": ["type": "string", "description": "A project open in Bezelcut: \"live\" (the one window with a recording) or \"live:<id>\" from bezelcut_status. Shows it as it stands now, unsaved changes included. Or give project_path."],
                "count": ["type": "integer", "description": "How many frames, evenly spaced from `from` to `to` (default 12, 2-48)."],
                "from": ["type": "number", "description": "First frame, in seconds of the video from its in point (default 0; with include_cards, the intro card's start)."],
                "to": ["type": "number", "description": "Last frame, in seconds of the video from its in point (default its end; with include_cards, the outro card's end)."],
                "times": ["type": "array", "items": ["type": "number"], "description": "Exact times to show instead (seconds from the in point), up to 48."],
                "include_cards": ["type": "boolean", "description": "Span the intro and outro cards too (default false)."],
                "columns": ["type": "integer", "description": "Frames across (default 4, or 6 for a tall shape)."],
                "cell_size": ["type": "integer", "description": "Each frame's longer side in pixels (default 360)."],
                "aspect": ["type": "string", "description": "Render in another shape than the project's own (16:9, 9:16, 4:5, 1:1, appstore-886x1920, appstore-1080x1920)."],
                "output_path": ["type": "string", "description": "Optional absolute path for the PNG (default: a temporary folder)."],
                "inline": ["type": "boolean", "description": "Return the sheet itself in the answer (default true). False returns only its path."]
            ],
            "required": []
        ]
    ],
    [
        "name": "render_demo",
        "description": "Render a finished 3D app demo video (.mp4, .mov ProRes 4444, .gif, or .png poster) on the Apple Silicon GPU. Supports multi-device compositing, layouts, mid-clip rotations, titles, intro/outro cards, music, privacy blur, tap ripples, and on-device captions.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "input_path": ["type": "string", "description": "Absolute path to primary recording or screenshot."],
                "output_path": ["type": "string", "description": "Absolute path to output (.mp4, .mov, .gif, or .png)."],
                "preset": ["type": "string", "description": "Motion preset name (default tilt-slide). Call list_presets for all 39."],
                "look": ["type": "string", "description": "Named look: studio, daylight, dramatic, floating, mirror, mockup."],
                "aspect": ["type": "string", "description": "16:9, 21:9, 4:3, 3:2, 9:16, 4:5, 3:4, 2:3, 1:1, appstore-886x1920, appstore-1080x1920, appstore-1920x886, appstore-iphone-1290x2796, appstore-ipad-2064x2752, appstore-mac-2880x1800, or custom (with width & height)."],
                "width": ["type": "integer", "description": "Custom output width in pixels (320-3840, even; paired with height)."],
                "height": ["type": "integer", "description": "Custom output height in pixels (320-3840, even; paired with width)."],
                "outer_video": ["type": "string", "description": "Optional paired outer cover screen video or screenshot for iPhone Duo."],
                "outer_video_offset": ["type": "number", "description": "Sync offset in seconds for outer_video."],
                "device_color": ["type": "string", "description": "Named finish or #RRGGBB custom metallic body colour."],
                "hide_notch": ["type": "boolean", "description": "Hide Dynamic Island, punch-hole camera, or MacBook notch."],
                "exposure": ["type": "number", "description": "-2..2 EV colour grading exposure."],
                "contrast": ["type": "number", "description": "0.5..1.5 colour grading contrast."],
                "saturation": ["type": "number", "description": "0..2 colour grading saturation."],
                "light_setup": LightLook.setupSchema,
                "lights": LightLook.lightsSchema,
                "room_light": LightLook.roomSchema,
                "real_shadows": LightLook.shadowsSchema,
                "status_bar": ["type": "string", "enum": ["off", "auto", "light", "dark"]],
                "browser_frame": ["type": "string", "enum": ["off", "light", "dark"]],
                "browser_url": ["type": "string"],
                "menu_bar": ["type": "boolean"],
                "menu_bar_app": ["type": "string", "description": "The app named in the menu bar (Finder when left out; Safari with a browser frame)."],
                "dock": ["type": "boolean"],
                "screen_padding": ["type": "number"],
                "resolution": ["type": "string", "description": "4k or 1080p (default 1080p)."],
                "codec": ["type": "string", "description": "hevc, h264, or prores4444 (use .mov for prores4444)."],
                "fps": ["type": "integer", "description": "Frame rate (30 or 60, default 60)."],
                "background": ["type": "string", "description": "auto, gradient, solid, blur, or transparent."],
                "color1": ["type": "string", "description": "Hex #RRGGBB top/solid color."],
                "color2": ["type": "string", "description": "Hex #RRGGBB bottom gradient color."],
                "extra_devices": [
                    "type": "array",
                    "items": ["type": "string"],
                    "description": "Additional recordings/screenshots composited as extra 3D devices."
                ],
                "layout": ["type": "string", "description": "Multi-device layout: angledPair, sideBySide, heroAndSupport, fan, sequence, or ecosystemDesk."],
                "rotation_markers": [
                    "type": "array",
                    "description": "Mid-clip rotations: [{at: seconds, angle_deg: 90, duration: 0.65, rotate_content: false}].",
                    "items": ["type": "object"]
                ],
                "title": ["type": "string", "description": "Headline text to overlay on the video."],
                "title_position": ["type": "string", "description": "top, middle, or bottom."],
                "intro_name": ["type": "string", "description": "Optional intro card with this app name. It plays before the video, which gets longer by it."],
                "outro_name": ["type": "string", "description": "Optional outro card with this app name. It plays after the video, which gets longer by it."],
                "tagline": ["type": "string", "description": "Optional line under the name on the intro (and the outro, unless outro_tagline is given)."],
                "outro_tagline": ["type": "string", "description": "Optional call to action under the outro's name, e.g. 'Download on the App Store'."],
                "music_path": ["type": "string", "description": "Optional background music file path."],
                "captions_srt": ["type": "string", "description": "Optional inline SRT/VTT captions."],
                "captions_file": ["type": "string", "description": "Optional path to a .srt or .vtt caption file."],
                "auto_captions": ["type": "boolean", "description": "Automatically transcribe spoken audio on-device into animated captions."],
                "caption_style": ["type": "string", "description": "boldPop, cleanPill, editorial, outline, minimal, karaoke, socialLines, highlighter, smokeGlass, gradientPill, subtitle, neon, mono, punchYellow."],
                "detect_taps": ["type": "boolean", "description": "Detect recorded touch indicators and render tap ripples."],
                "auto_zoom": ["type": "number", "description": "Auto-zoom intensity toward detected taps (0..1)."],
                "find_private_info": ["type": "boolean", "description": "Automatically blur detected PII (emails, phones, keys, cards) on-device."],
                "hide_status_bar": ["type": "boolean", "description": "Crop off the iOS status bar."],
                "start": ["type": "number", "description": "Trim start in seconds."],
                "end": ["type": "number", "description": "Trim end in seconds."],
                "still_time": ["type": "number", "description": "For .png output, timestamp in seconds to capture."]
            ],
            "required": ["input_path", "output_path"]
        ]
    ]
]

// MARK: - Helpers

struct ToolError: Error, CustomStringConvertible {
    var description: String
    init(_ description: String) { self.description = description }
}

/// A project to look at: a saved one, read as the app reads it, or one open in Bezelcut's window
/// as it stands (`live`), with its recordings found.
struct OpenedProject {
    var file: ProjectFile
    var footage: Footage
    /// The saved file (nil for a window whose project was never saved).
    var url: URL?
    /// "live:<id>" for a project open in Bezelcut.
    var live: String?
    var revision: Int?
    var name: String
    /// What the app knows besides the file: the controls tapped (a project open in Bezelcut).
    var tapped: [[String: Any]] = []
    /// And the shape of its music, when it has a beat (bars, how loud each is, drops).
    var music: [String: Any]?
    /// When it was last changed (its file's date, or the window's revision): a renderer kept for
    /// it serves while this is the same.
    var stamp: String

    /// How results name it.
    var identity: [String: Any] {
        var d: [String: Any] = [:]
        if let live { d["project"] = live }
        if let revision { d["revision"] = revision }
        if let url { d["projectPath"] = url.path }
        return d
    }
}

/// The name the agent goes by in Bezelcut's Undo menu ("Claude: Add Title"), from the client that
/// connected.
nonisolated(unsafe) var agentName = "Agent"

func agentName(fromClient name: String?) -> String {
    guard let name = name?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return "Agent" }
    let lower = name.lowercased()
    for known in ["Claude", "Cursor", "ChatGPT", "Codex", "Copilot", "Gemini", "Windsurf", "Zed"] where lower.contains(known.lowercased()) {
        return known
    }
    return String(name.prefix(24))
}

func openProject(_ path: String) throws -> OpenedProject {
    let url = URL(fileURLWithPath: path)
    guard FileManager.default.fileExists(atPath: url.path) else { throw ToolError("project not found: \(path)") }
    var file = try ProjectFile.read(from: url)
    let dir = url.deletingLastPathComponent()
    let footage = try file.footage(savedIn: dir)
    try file.findExtraTracks(savedIn: dir)
    let date = (try? FileManager.default.attributesOfItem(atPath: ProjectPackage.jsonURL(for: url).path)[.modificationDate] as? Date) ?? .distantPast
    return OpenedProject(file: file, footage: footage, url: url, live: nil, revision: nil,
                         name: url.deletingPathExtension().lastPathComponent, stamp: "\(date.timeIntervalSince1970)")
}

/// The project open in Bezelcut's window `name` ("live" or "live:<id>"), as it stands now.
func liveProject(_ name: String) throws -> OpenedProject {
    let r = try AgentLink.call("project", args: ["project": name], agent: agentName)
    guard let json = r["json"] as? String, let id = r["project"] as? String else { throw ToolError("Bezelcut sent no project") }
    var file = try ProjectFile.decode(Data(json.utf8))
    let url = (r["path"] as? String).map { URL(fileURLWithPath: $0) }
    let dir = url?.deletingLastPathComponent()
    let footage = try file.footage(savedIn: dir)
    try file.findExtraTracks(savedIn: dir)
    let revision = (r["revision"] as? NSNumber)?.intValue
    return OpenedProject(file: file, footage: footage, url: url, live: id, revision: revision,
                         name: r["name"] as? String ?? id, tapped: r["tapped"] as? [[String: Any]] ?? [], music: r["music"] as? [String: Any], stamp: "\(id)@\(revision ?? -1)")
}

/// A recording's map (RecordingAnalysis) as a tool returns it.
func whatHappens(_ map: RecordingMap) -> [String: Any] {
    func area(_ r: CGRect?) -> [Double]? {
        guard let r else { return nil }
        let parts: [CGFloat] = [r.minX, r.minY, r.width, r.height]
        return parts.map { (Double($0) * 1000).rounded() / 1000 }
    }
    return [
        "length": secs(map.duration),
        "screens": map.screens.map { s -> [String: Any] in
            var d: [String: Any] = ["start": secs(s.start), "end": secs(s.end), "words": s.words]
            if let t = s.title { d["title"] = t }
            return d
        },
        "taps": map.taps.map { t -> [String: Any] in
            var d: [String: Any] = ["time": secs(t.start), "end": secs(t.end), "kind": t.isDrag ? "swipe" : "tap",
                                    "x": secs(Double(t.x)), "y": secs(Double(t.y))]
            if let c = t.control { d["control"] = c }
            if let a = area(t.area) { d["area"] = a }
            if let o = t.opens { d["opens"] = o }
            return d
        },
        "scrolls": map.scrolls.map { s -> [String: Any] in
            var d: [String: Any] = ["start": secs(s.start), "end": secs(s.end)]
            if let r = s.reaches { d["reaches"] = r }
            return d
        },
        "still": map.still.map { ["start": secs($0.start), "end": secs($0.end)] },
        "moments": map.moments.map { m -> [String: Any] in
            var d: [String: Any] = ["time": secs(m.time), "why": m.why]
            if let a = area(m.area) { d["area"] = a }
            return d
        },
        "note": "Seconds of the recording (edit_timeline keep takes them). moments are best first: build the hero shots on them, framing each one's area (edit_camera). Words are what the app's screens say: material for a headline about what the user gets, not one to paste. still stretches are where a cut goes.",
    ]
}

/// The project a tool's arguments name: `project` ("live", "live:<id>") or `project_path`.
func project(_ args: [String: Any]) throws -> OpenedProject {
    if let live = args["project"] as? String, !live.isEmpty { return try liveProject(live) }
    if let path = args["project_path"] as? String, !path.isEmpty { return try openProject(path) }
    throw ToolError("name the project: project (\"live\", or \"live:<id>\" from bezelcut_status) for one open in Bezelcut, or project_path for a saved .orbito file")
}

extension OpenedProject {
    /// The files a render or review of the project reads that aren't in the folder the project
    /// is in (its package included): a project from elsewhere can name any picture or video on
    /// this Mac, so what it reached for is said, for the agent and its user to see.
    var outsideFiles: [String] {
        let f = file
        var shown: [URL?] = [f.environmentImage]
        if f.backgroundMode == .image { shown.append(f.backgroundImage) }
        if f.backgroundMode == .video { shown.append(f.backgroundVideo) }
        if f.cards.intro || f.cards.outro { shown.append(f.cards.logo) }
        let urls = footage.clips.map(\.url) + (f.extraTracks ?? []).filter { !$0.hidden }.map(\.url)
            + shown.compactMap { $0 } + f.liveTitles.compactMap(\.image) + f.liveAudio.clips.map(\.url)
        // A project open in the user's own window is theirs: only a file's folder is checked.
        guard live == nil, let url else { return [] }
        let root = url.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath().path + "/"
        let paths = urls.map { $0.standardizedFileURL.resolvingSymlinksInPath().path }.filter { !$0.hasPrefix(root) }
        return Array(Set(paths)).sorted()
    }

    /// `info` with the files from outside the project's folder named, when there are any.
    func noting(_ info: [String: Any]) -> [String: Any] {
        let outside = outsideFiles
        guard !outside.isEmpty else { return info }
        var info = info
        info["filesOutsideProjectFolder"] = outside
        info["filesOutsideNote"] = "This project reads these files from outside its own folder. Usual for a recording kept elsewhere; for a project from someone else, check they are the files you expect before showing its frames."
        return info
    }
}

/// The renderer of each project looked at lately, kept while it's unchanged: an agent looks at
/// one project many times in a row, and setting one up reads the recordings.
var stillsCache: [String: (stamp: String, stills: FrameStills)] = [:]

@MainActor
func stills(for p: OpenedProject) async throws -> FrameStills {
    let key = p.live ?? p.url?.path ?? p.name
    if let hit = stillsCache[key], hit.stamp == p.stamp { return hit.stills }
    let made = try await FrameStills(footage: p.footage, options: p.file.renderOptions())
    if stillsCache.count >= 4 { stillsCache.removeAll() }
    stillsCache[key] = (p.stamp, made)
    return made
}

/// The review Polish Whole Video runs, on a saved project: where the recording holds still is
/// found here, on the device, and where the device sits by the renderer an export uses.
func reviewIssues(_ p: OpenedProject, otherShapes: [OutputAspect]) async throws -> [ReviewIssue] {
    let f = p.file
    let scene = try await stills(for: p)
    let off = f.off
    let t0 = f.trimStart, content = f.content
    var input = ReviewInput(aspect: f.aspect, timing: f.cards.timing(content: content))
    input.outroOverApp = f.cards.background == .product && input.timing.outro > 0
    input.otherAspects = otherShapes
    input.titles = f.liveTitles
    input.callouts = f.liveCallouts
    let crop = f.crop.rect.map { CGFloat($0) }
    input.screen = CGRect(x: crop[0], y: crop[1], width: crop[2], height: crop[3])
    input.screenAspect = scene.displayAspect * crop[2] / crop[3]
    input.captions = off.contains(.captions) ? CaptionTrack() : (f.captions ?? CaptionTrack())
    input.trimStart = t0
    input.shots = f.liveShots
    input.taps = (f.edits?.remap(f.touches) ?? f.touches).tracks.map { $0.begin - t0 }.filter { $0 > -1 && $0 < content + 1 }
    input.gestures = f.touches.tracks.map { $0.begin...max($0.begin, $0.end) }
    input.edits = f.edits
    input.folds = f.liveFolds.map { ($0.at - t0)...($0.at - t0 + $0.duration) }
    if !scene.isStill {
        let pauses = try await IdleDetection.find(p.footage, breaks: f.touches.tracks.map(\.begin))
        let spans: [(Double, Double)]
        if let e = f.edits {
            spans = pauses.flatMap { e.editedSpans(sourceStart: $0.start, sourceEnd: $0.end) }
                + zip(e.segments, e.starts).filter { $0.0.freeze }.map { ($0.1, $0.1 + $0.0.duration) }
        } else {
            spans = pauses.map { ($0.start, $0.end) }
        }
        input.stills = spans.compactMap { span in
            let a = max(0, span.0 - t0), b = min(content, span.1 - t0)
            return b > a ? a...b : nil
        }
    }
    var sounds: [ClosedRange<Double>] = []
    for clip in f.liveAudio.clips where clip.lane != .music {
        var length = clip.duration
        if length == nil, !clip.loop, let file = try? await AVURLAsset(url: clip.url).load(.duration).seconds {
            length = (file - clip.sourceIn) / clip.rate
        }
        sounds.append(clip.start...(clip.start + max(0.05, min(length ?? content, content - clip.start))))
    }
    input.sounds = sounds
    input.entrance = f.motion != .static || input.timing.lead > 0
    input.exit = f.edits?.exit != nil
    input.endIsOpen = f.trimEnd >= scene.length - 0.01
    let times = Review.deviceTimes(content: content, entrance: input.entrance, exit: input.exit)
    for shape in Set([f.aspect] + otherShapes) { input.device[shape] = try scene.deviceSamples(at: times, aspect: shape) }
    // Titles hard to read over the app's screen: read from the recording, as the app does.
    let probes = Review.contrastProbes(f.liveTitles, content: content)
    var low: [UUID] = []
    if !probes.isEmpty {
        let frames = await scene.recordingFrames(at: probes.map { t0 + $0.t })
        low = Review.lowContrastTitles(probes, frames: frames, aspect: f.aspect) { t, x, y in
            try? scene.screenPoint(at: t, x: x, y: y, aspect: f.aspect)
        }
    }
    // Close-ups on an empty part of the screen: read from the recording too.
    var empty: [ReviewIssue] = []
    let views = Review.closeUpViews(input.device[f.aspect] ?? [])
    if !views.isEmpty {
        let frames = await scene.recordingFrames(at: views.map { t0 + $0.time })
        let pointer = (f.edits?.remap(f.touches) ?? f.touches).pointer
        empty = Review.emptyCloseUps(views, frames: frames, taps: input.taps, shots: f.liveShots, aspect: f.aspect,
                                     pointer: pointer.map { p in { p.position(at: t0 + $0) } })
    }
    let issues = Review.check(input) + f.liveTitles.filter { low.contains($0.id) }.map { Review.lowContrastIssue($0, aspect: f.aspect) } + empty
    return issues.sorted { ($0.start, $0.kind.rawValue) < ($1.start, $1.kind.rawValue) }
}

// MARK: - Live projects

/// Starts Bezelcut (the copy this server came with, else the installed one) when nothing answers,
/// and waits until it does.
func ensureOrbitoRunning() async throws {
    do {
        _ = try AgentLink.call("status", agent: agentName, timeout: 5)
        return
    } catch AgentLink.LinkError.notRunning {}
    let me = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
    let app = me.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let launch = Process()
    launch.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    launch.arguments = app.pathExtension == "app" ? ["-a", app.path] : ["-b", AgentLink.mainBundleID]
    try launch.run()
    launch.waitUntilExit()
    for _ in 0..<60 {
        try await Task.sleep(nanoseconds: 500_000_000)
        if (try? AgentLink.call("status", agent: agentName, timeout: 5)) != nil { return }
    }
    throw ToolError("Bezelcut didn't start in 30 s (or Settings › AI & MCP Server has agents off).")
}

/// What's in a project, with ids, for an agent about to change it.
/// How the picture moves (describe_project include motion): the device's screen in the frame,
/// sampled 30 times a second as the renderer draws it, read as moves, holds and what to fix.
func motionReport(_ p: OpenedProject, _ args: [String: Any]) async throws -> [String: Any] {
    let f = p.file
    let content = f.content
    let lo = max(0, (args["start"] as? NSNumber)?.doubleValue ?? 0)
    let hi = min(content, (args["end"] as? NSNumber)?.doubleValue ?? content)
    guard hi - lo >= 0.2 else { return ["error": "start to end is too short to read motion in."] }
    let step = 1.0 / 30
    let times = stride(from: lo, through: hi, by: step).map { $0 }
    let scene = try await stills(for: p)
    let samples = try scene.deviceSamples(at: times, aspect: f.aspect)
    guard samples.count >= 3 else { return ["error": "The device isn't on screen in that stretch."] }
    let size = f.aspect.size(.hd1080)
    let r = MotionReport.analyze(samples, aspect: Double(size.width / size.height), shots: f.liveShots, step: step)
    var d: [String: Any] = [
        "range": [secs(lo), secs(hi)],
        "units": "speed and travel in frame heights (a second); size_change is the screen's size at the end over the start",
        "moves": r.moves.map { m -> [String: Any] in
            ["start": secs(m.start), "end": secs(m.end), "peak_speed": secs(m.peakSpeed), "peak_at": secs(m.peakAt),
             "travel": secs(m.travel), "size_change": secs(m.sizeChange), "eases_in": m.easesIn, "eases_out": m.easesOut,
             "camera_move_ids": m.shotIDs.map(\.uuidString)]
                .merging(m.fromOffFrame ? ["enters_from_off_frame": true] : [:]) { $1 }
                .merging(m.toOffFrame ? ["leaves_the_frame": true] : [:]) { $1 }
        },
        "holds": r.holds.map { [secs($0.start), secs($0.end)] },
        "to_look_at": r.issues.map { i -> [String: Any] in
            var x: [String: Any] = ["kind": i.kind.rawValue, "time": secs(i.time), "message": i.message]
            if let e = i.end { x["end"] = secs(e) }
            if !i.shotIDs.isEmpty { x["camera_move_ids"] = i.shotIDs.map(\.uuidString) }
            return x
        },
    ]
    if (args["curves"] as? Bool) == true {
        // Speed ten times a second.
        var last = -1.0
        d["speed_curve"] = r.speeds.compactMap { s -> [Double]? in
            guard s.time - last >= 0.099 else { return nil }
            last = s.time
            return [Double(truncating: secs(s.time)), Double(truncating: secs(s.speed))]
        }
    }
    return d
}

func describeProject(_ p: OpenedProject) -> [String: Any] {
    let f = p.file
    let t0 = f.trimStart, content = f.content
    let timing = f.cards.timing(content: content)
    var d = p.identity
    d["name"] = p.name
    d["aspect"] = f.aspect.rawValue
    d["motion"] = motionPresets.first { $0.preset == f.motion }?.name ?? "\(f.motion)"
    d["background"] = f.backgroundMode.rawValue
    if f.style.stage != .none { d["stage"] = f.style.stage.id }
    if let scene = f.scene { d["scene"] = ["id": scene.id, "brightness": secs(Double(scene.brightness)), "screen": scene.mainScreen ?? "auto"] as [String: Any] }
    var devDict: [String: Any] = ["size": "\(f.style.deviceSize)", "scale": secs(Double(f.style.deviceScale)), "screen_only": f.style.screenOnly, "flat": f.style.flat]
    if f.style.deviceSize.isLaptop && !f.style.flat && !f.style.screenOnly {
        devDict["lid_opens"] = f.style.lidIntro
        devDict["key_light"] = f.style.keyLightAuto ? "auto" : Double(f.style.keyLight)
    }
    if f.style.deviceSize == .duo {
        devDict["duo_pose"] = DuoPose.names.first { $0.1 == f.style.duoPose }?.0 ?? "open"
        devDict["duo_fold_deg"] = secs(Double(f.style.duoFoldDeg))
        if let outer = f.outerVideo { devDict["outer_video"] = outer.path }
        // Each eases the phone to its pose from its time on (edit_timeline op fold).
        let lidKeys = f.liveFolds.filter(\.isLid).sorted { $0.at < $1.at }
        if !lidKeys.isEmpty, f.style.deviceSize.isLaptop {
            d["lid_keys"] = lidKeys.map { m -> [String: Any] in
                ["id": m.id.uuidString, "time": secs(m.at - t0), "lid_deg": secs(Double(m.foldDeg)), "seconds": secs(m.duration)]
            }
        }
        let folds = f.liveFolds.filter { !$0.isLid }.sorted { $0.at < $1.at }
        if !folds.isEmpty {
            d["folds"] = folds.map { m -> [String: Any] in
                ["id": m.id.uuidString, "time": secs(m.at - t0), "pose": DuoPose.names.first { $0.1 == m.pose }?.0 ?? "open",
                 "fold_deg": secs(Double(m.foldDeg)), "seconds": secs(m.duration)]
            }
        }
    }
    d["device"] = devDict
    d["video"] = ["length": secs(content), "in_point": secs(t0), "out_point": secs(f.trimEnd),
                  "intro_card": f.cards.intro, "outro_card": f.cards.outro, "total_with_cards": secs(timing.total)]
    if let e = f.edits {
        d["clips"] = zip(e.segments, e.starts).compactMap { seg, start -> [String: Any]? in
            let a = start - t0, b = a + seg.duration
            guard b > 0, a < content else { return nil }
            var c: [String: Any] = ["id": seg.id.uuidString, "start": secs(a), "end": secs(b),
                                    "source_start": secs(seg.sourceStart), "source_end": secs(seg.sourceEnd)]
            if abs(seg.speed - 1) > 1e-4 { c["speed"] = secs(seg.speed) }
            if seg.isGap { c = ["id": seg.id.uuidString, "start": secs(a), "end": secs(b), "gap": true] }
            else if seg.freeze { c["freeze"] = secs(seg.hold) }
            return c
        }
        if let exit = e.exit { d["exit"] = "\(exit)" }
    }
    d["titles"] = f.titles.map { t -> [String: Any] in
        var x: [String: Any] = ["id": t.id.uuidString, "start": secs(t.start), "end": secs(t.start + t.duration),
                                "x": secs(Double(t.x)), "y": secs(Double(t.y)), "size": secs(Double(t.size)),
                                "layer": "\(t.depth)", "animation_in": "\(t.animIn)", "animation_out": "\(t.animOut)"]
        if t.isPicture { x["picture"] = t.image?.lastPathComponent } else { x["text"] = t.text }
        if t.background != .none { x["backing"] = "\(t.background)" }
        return x
    }
    d["camera_moves"] = f.shots.map { m -> [String: Any] in
        var x: [String: Any] = ["id": m.id.uuidString, "kind": "\(m.kind)", "on": m.isDevice ? "device" : "camera",
                                "start": secs(m.start), "end": secs(m.start + m.duration), "amount": secs(Double(m.amount))]
        if m.kind == .zoomToArea { x["area"] = m.rect.map { secs(Double($0)) } }
        return x
    }
    let captions = f.captions ?? CaptionTrack()
    d["captions"] = ["on": captions.enabled && !captions.cues.isEmpty, "cues": captions.cues.count]
    var audio: [[String: Any]] = f.audio.clips.map { c in
        var x: [String: Any] = ["id": c.id.uuidString, "lane": "\(c.lane)", "file": c.url.lastPathComponent, "start": secs(c.start)]
        if let length = c.duration { x["length"] = secs(length) }
        if c.loop { x["loop"] = true }
        return x
    }
    if let music = f.audio.music { audio.insert(["lane": "music", "file": music.lastPathComponent, "start": 0], at: 0) }
    d["audio"] = audio
    let taps = (f.edits?.remap(f.touches) ?? f.touches).tracks.map { $0.begin - t0 }.filter { $0 >= 0 && $0 <= content }
    d["taps"] = taps.prefix(60).map(secs)
    if let pointer = p.file.touches.pointer {
        d["pointer"] = ["scale": Double(pointer.scale),
                        "note": "Bezelcut draws this Mac recording's pointer along the path it took (smoothed, fading when still); set_style pointer_scale sizes or hides it."]
    }
    if !p.tapped.isEmpty {
        // The control under each tap, read off the screen: what to call it in a title, and the area
        // a zoom on it should frame (edit_camera area).
        d["tapped"] = p.tapped.map { t -> [String: Any] in
            var x: [String: Any] = ["time": secs((t["time"] as? NSNumber)?.doubleValue ?? 0)]
            if let words = t["text"] { x["text"] = words }
            if let a = t["area"] as? [NSNumber] { x["area"] = a.map { secs($0.doubleValue) } }
            return x
        }
    }
    if let m = p.music {
        // The music's shape: where a cut, a close-up or the payoff lands hardest.
        var x: [String: Any] = [:]
        if let bpm = m["bpm"] { x["bpm"] = bpm }
        for key in ["bars", "drops"] { if let v = m[key] as? [NSNumber] { x[key] = v.map { secs($0.doubleValue) } } }
        if let e = m["bar_energy"] { x["bar_energy"] = e }
        if let q = m["quiet"] as? [[NSNumber]] { x["quiet"] = q.map { $0.map { secs($0.doubleValue) } } }
        x["note"] = "bar_energy: a digit a bar, in the order of bars (0 quiet, 9 the loudest). drops: bar lines where the music hits after something quieter. quiet: [start, end] of an intro, a breakdown or a fade."
        d["music"] = x
    }
    if !f.off.isEmpty { d["rows_off"] = f.off.map(\.rawValue).sorted() }
    d["note"] = "Times are seconds of the video from its in point (the intro card not counted). Positions and sizes are fractions of the frame (x, y from its top left; a title's size of its shorter side)."
    return d
}

// MARK: - Pictures

/// Where a picture goes: the path asked for, or a folder of the server's own.
func picturePath(_ given: String?, name: String) throws -> URL {
    let url: URL
    if let given, !given.isEmpty {
        url = URL(fileURLWithPath: given)
    } else {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("bezelcut-mcp", isDirectory: true).appendingPathComponent(name)
    }
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    return url
}

/// A picture as a tool's answer: saved as PNG, and (with `inline`) shown to the agent itself.
func imageResult(_ image: CGImage, savedTo url: URL, info: [String: Any], inline: Bool) throws -> [String: Any] {
    guard let png = image.pngData() else { throw ToolError("couldn't encode the picture") }
    try png.write(to: url)
    var info = info
    info["path"] = url.path
    info["width"] = image.width
    info["height"] = image.height
    var result = toolResult(info)
    if inline, let text = result["content"] as? [[String: Any]] {
        result["content"] = [["type": "image", "data": png.base64EncodedString(), "mimeType": "image/png"]] + text
    }
    return result
}

/// The pixel size of a picture of `shape` whose longer side is `long`.
func pictureSize(_ shape: OutputAspect, long: Int, customSize: CustomExportSize? = nil) -> (width: Int, height: Int) {
    let full = shape.size(.hd1080, custom: customSize)
    let long = min(max(long, 64), 3840) / 2 * 2
    if full.width >= full.height {
        return (long, max(2, Int((Double(long) * Double(full.height) / Double(full.width) / 2).rounded()) * 2))
    }
    return (max(2, Int((Double(long) * Double(full.width) / Double(full.height) / 2).rounded()) * 2), long)
}

/// A number to three places, written as such in the JSON (a Double is written to 17 digits).
func secs(_ t: Double) -> NSDecimalNumber { NSDecimalNumber(string: String(format: "%.3f", t.isFinite ? t : 0)) }

/// What part of the output video time `t` (from the in point) falls in.
func part(_ t: Double, timing: CardTiming) -> String {
    let at = timing.lead + t
    if timing.lead > 0, at < timing.lead { return "intro card" }
    if timing.outro > 0, at >= timing.outroStart { return "outro card" }
    return "video"
}

/// What's on screen at video time `t` besides the device: the titles and the caption showing.
func showing(_ f: ProjectFile, at t: Double) -> [String: Any] {
    var out: [String: Any] = [:]
    let titles = f.liveTitles.filter { t >= $0.start && t < $0.start + $0.duration }
    if !titles.isEmpty {
        out["titles"] = titles.map { title -> [String: Any] in
            ["id": title.id.uuidString, "text": title.isPicture ? "(picture)" : title.text, "x": secs(Double(title.x)), "y": secs(Double(title.y)),
             "start": secs(title.start), "end": secs(title.start + title.duration)]
        }
    }
    if let captions = f.captions, captions.enabled,
       let cue = captions.cues.first(where: { t + f.trimStart >= $0.start && t + f.trimStart < $0.end }) {
        out["caption"] = cue.text
    }
    return out
}

func corners(_ points: [CGPoint]) -> [[NSDecimalNumber]] { points.map { [secs(Double($0.x)), secs(Double($0.y))] } }

func applyNamedLook(_ name: String, style: inout Style, background: inout BackgroundChoice) {
    switch name.lowercased() {
    case "studio":
        style.shadowSoftness = 0.5; style.shadowOpacity = 0.72; style.lightAngleDeg = -35
        style.reflection = 0; style.flat = false; style.studio = .soft
        background = .auto
    case "daylight":
        style.shadowSoftness = 0.85; style.shadowOpacity = 0.35; style.lightAngleDeg = -20
        style.reflection = 0; style.flat = false; style.studio = .bright
        background = .gradient(top: Rgb(r: 0.96, g: 0.97, b: 0.99), bottom: Rgb(r: 0.86, g: 0.89, b: 0.94))
    case "dramatic":
        style.shadowSoftness = 0.2; style.shadowOpacity = 0.92; style.lightAngleDeg = -60
        style.reflection = 0; style.flat = false; style.studio = .rim
        background = .gradient(top: Rgb(r: 0.14, g: 0.15, b: 0.21), bottom: Rgb(r: 0.04, g: 0.04, b: 0.06))
    case "floating":
        style.deviceScale = 0.68; style.shadowSoftness = 1.0; style.shadowOpacity = 0.45; style.lightAngleDeg = 0
        style.reflection = 0; style.flat = false; style.studio = .soft
        background = .auto
    case "mirror":
        style.shadowSoftness = 0.5; style.shadowOpacity = 0.5; style.lightAngleDeg = -30
        style.reflection = 0.7; style.flat = false; style.studio = .strips
        background = .gradient(top: Rgb(r: 0.11, g: 0.12, b: 0.16), bottom: Rgb(r: 0.02, g: 0.02, b: 0.03))
    case "mockup":
        style.shadowSoftness = 0.4; style.shadowOpacity = 0.45; style.lightAngleDeg = -35
        style.reflection = 0; style.flat = true; style.studio = .soft
        background = .solid(Rgb(r: 0.96, g: 0.96, b: 0.97))
    default:
        break
    }
}

func parseRotationMarkers(_ raw: Any?) -> [DeviceRotation] {
    guard let list = raw as? [[String: Any]] else { return [] }
    return list.compactMap { item -> DeviceRotation? in
        guard let at = (item["at"] as? NSNumber)?.doubleValue else { return nil }
        let angle = (item["angle_deg"] as? NSNumber)?.floatValue ?? 90
        let duration = (item["duration"] as? NSNumber)?.doubleValue ?? 0.65
        let rotateContent = (item["rotate_content"] as? Bool) ?? false
        return DeviceRotation(at: at, angleDeg: angle, duration: duration, rotateContent: rotateContent)
    }
}

// MARK: - Tool Execution

/// Set when Bezelcut's own Notes chat runs this server (ORBITO_NOTES_PROJECT = the window's
/// "live:<id>"): the agent there reads words out of the project, which anyone's recording can
/// put there, so the server itself holds it to looking at that one project and editing it,
/// whatever it's talked into asking for. No files written where it says, no other project.
let notesProject = ProcessInfo.processInfo.environment["ORBITO_NOTES_PROJECT"].flatMap { $0.isEmpty ? nil : $0 }
let notesTools: Set<String> = ["describe_project", "bezelcut_guide", "bezelcut_status", "list_presets", "render_frame",
                               "render_contact_sheet", "review_project", "edit_title", "edit_camera", "edit_timeline",
                               "edit_callout", "edit_audio", "edit_captions", "edit_devices", "set_style", "apply_board",
                               "polish_project", "generate_captions", "undo", "user_context", "navigate", "edit_recording"]

/// Arguments that name a file or folder, in any tool: refused outright in Notes mode, whatever
/// their value (deny by name, as well as by value below).
let notesPathKeys: Set<String> = ["app_path", "brand_logo", "captions_file", "face_cam", "folder", "input_path", "logo",
                                  "music_path", "output_path", "output_project_path", "path", "paths", "picture",
                                  "project_path", "save_srt_path", "output_dir", "extra_devices"]

/// A file path or file URL anywhere in a call's arguments (nested too), for Notes mode to refuse:
/// a known path argument by its name, or any value that could resolve to a file.
func notesPath(in value: Any, key: String? = nil) -> String? {
    if let key, notesPathKeys.contains(key) { return key }
    switch value {
    case let text as String:
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        let lower = t.lowercased()
        if t.hasPrefix("/") || t.hasPrefix("~") || t.hasPrefix("$") || lower.hasPrefix("file:") || t.contains("..") { return t }
        // A relative path to something that's there (from where this server runs), or that reads
        // as one ("folder/name.ext").
        if t.contains("/") {
            if FileManager.default.fileExists(atPath: URL(fileURLWithPath: t).standardized.path) { return t }
            if let last = t.split(separator: "/").last, last.contains("."), !last.hasSuffix(".") { return t }
        }
        return nil
    case let list as [Any]:
        return list.lazy.compactMap { notesPath(in: $0) }.first
    case let dict as [String: Any]:
        return dict.lazy.compactMap { notesPath(in: $0.value, key: $0.key) }.first
    default:
        return nil
    }
}

/// The tools' names from before the app was renamed (Orbito to Bezelcut), still answered so an agent
/// or prompt written with them keeps working. Not listed.
let renamedTools = ["orbito_guide": "bezelcut_guide", "orbito_status": "bezelcut_status", "open_in_orbito": "open_in_bezelcut"]

func callTool(name: String, args given: [String: Any]) async -> [String: Any] {
    let name = renamedTools[name] ?? name
    var args = given
    if let notesProject {
        guard notesTools.contains(name) else {
            return toolResult("\(name) isn't available from Bezelcut's Notes: it's done with the app's own buttons.", isError: true)
        }
        // Nor a file of its choosing, read or written, under any argument: judged by the values, not
        // by a list of names, so a path argument added to a tool later is refused here too.
        if let path = notesPath(in: args) {
            return toolResult("Files can't be used from Bezelcut's Notes (“\(path.prefix(60))”): add pictures, music or logos with the app's own buttons.", isError: true)
        }
        // And nothing kept beyond this project, where Undo can't reach it (the user's brand kit).
        if args["save_brand"] as? Bool == true {
            return toolResult("The brand kit is changed in Settings, not from Bezelcut's Notes; brand_* without save_brand changes this video only.", isError: true)
        }
        // Nor un-blurring: words read off the recording reach the agent, and a blur taken away
        // shows what the user hid. Adding blurs is fine; removing or moving one is the app's.
        if name == "edit_recording", ["blur_delete", "blur_set", "blur_find"].contains(args["op"] as? String ?? "") {
            return toolResult("Blurs are removed, moved or re-found with the app's own buttons, not from Bezelcut's Notes; blur_add can add one.", isError: true)
        }
        if !["bezelcut_guide", "bezelcut_status", "list_presets"].contains(name) { args["project"] = notesProject }
    }
    do {
        switch name {
        case "bezelcut_guide":
            return toolResult(orbitoGuide(section: args["section"] as? String))

        case "bezelcut_status":
            do {
                var r = try AgentLink.call("status", agent: agentName)
                r["running"] = true
                return toolResult(r)
            } catch AgentLink.LinkError.notRunning {
                return toolResult(["running": false, "note": "Bezelcut isn't running (or Settings › AI & MCP Server has agents off). open_project starts it with a project or recording; the tools that take project_path work on saved projects without it."])
            }

        case "open_project":
            guard let path = args["path"] as? String, !path.isEmpty else { return toolResult("missing required parameter: path", isError: true) }
            let url = URL(fileURLWithPath: path)
            guard FileManager.default.fileExists(atPath: url.path) else { return toolResult("not found: \(path)", isError: true) }
            try await ensureOrbitoRunning()
            return toolResult(try AgentLink.call("open", args: ["path": url.path], agent: agentName))

        case "describe_project":
            let p = try project(args)
            var d = describeProject(p)
            if (args["include"] as? [String] ?? []).contains("motion") {
                d["motion"] = try await motionReport(p, args)
            }
            return toolResult(d)

        case "undo":
            guard let name = args["project"] as? String else { return toolResult("missing required parameter: project", isError: true) }
            var a: [String: Any] = ["project": name, "steps": (args["steps"] as? NSNumber)?.intValue ?? 1]
            if let r = args["expected_revision"] as? NSNumber { a["expected_revision"] = r }
            return toolResult(try AgentLink.call((args["op"] as? String) == "redo" ? "redo" : "undo", args: a, agent: agentName))

        case "apply_board":
            guard let name = args["project"] as? String else { return toolResult("missing required parameter: project (\"live\" or \"live:<id>\" from bezelcut_status)", isError: true) }
            // Words named on screen ({"control": …}) are found here, where text is read accurately
            // (see textWarmup), as an area beside them; Bezelcut prefers the tap on those words.
            var a = args
            if var shots = args["shots"] as? [[String: Any]],
               shots.contains(where: { ($0["frame"] as? [String: Any])?["control"] is String }) {
                await readyToReadText()
                let media = try await MediaInput.load(try liveProject(name).footage)
                for i in shots.indices {
                    guard var spec = shots[i]["frame"] as? [String: Any], let words = spec["control"] as? String, spec["area"] == nil,
                          let from = (shots[i]["from"] as? NSNumber)?.doubleValue, let to = (shots[i]["to"] as? NSNumber)?.doubleValue,
                          to > from else { continue }
                    let lead = from + min(0.4, (to - from) / 3), mid = (from + to) / 2
                    let frames = await RecordingAnalysis.frames(media, at: [lead + 0.3, mid, max(mid, to - 0.3)])
                    if let r = frames.compactMap({ $0.flatMap { TapTargets.find(words, in: $0) } }).first {
                        spec["found"] = [r.minX, r.minY, r.width, r.height].map(Double.init)
                        shots[i]["frame"] = spec
                    }
                }
                a["shots"] = shots
            }
            return toolResult(try AgentLink.call("board", args: a, agent: agentName, timeout: 600))

        case "make_videos_for_app":
            try await ensureOrbitoRunning()
            return toolResult(try AgentLink.call("make_for_app", args: args, agent: agentName, timeout: 3600))

        case "make_video":
            guard args["project"] is String else { return toolResult("missing required parameter: project (\"live\" or \"live:<id>\" from bezelcut_status)", isError: true) }
            return toolResult(try AgentLink.call("make", args: args, agent: agentName, timeout: 1800))

        case "user_context", "navigate", "progress":
            guard args["project"] is String else { return toolResult("missing required parameter: project (\"live\" or \"live:<id>\" from bezelcut_status)", isError: true) }
            return toolResult(try AgentLink.call(name, args: args, agent: agentName))

        case "edit_title", "edit_callout", "edit_camera", "set_style", "edit_timeline", "edit_devices", "edit_audio", "edit_captions", "edit_recording", "polish_project", "save_project", "export_project":
            guard args["project"] is String else { return toolResult("missing required parameter: project (\"live\" or \"live:<id>\" from bezelcut_status)", isError: true) }
            let op = ["polish_project": "polish", "save_project": "save", "export_project": "export"][name] ?? name
            var result = toolResult(try AgentLink.call(op, args: args, agent: agentName, timeout: name == "export_project" ? 1800 : 300))
            if name == "export_project", args["preview"] as? Bool == true {
                // A preview comes with a contact sheet of the same stretch, to see as the user watches.
                var sheet: [String: Any] = ["project": args["project"] as Any, "count": 8, "include_cards": args["start"] == nil, "inline": true]
                if let a = args["start"] { sheet["from"] = a }
                if let b = args["end"] { sheet["to"] = b }
                if let shape = args["aspect"] { sheet["aspect"] = shape }
                let made = await callTool(name: "render_contact_sheet", args: sheet)
                if made["isError"] == nil, let image = (made["content"] as? [[String: Any]])?.first(where: { $0["type"] as? String == "image" }) {
                    result["content"] = [image] + (result["content"] as? [[String: Any]] ?? [])
                }
            }
            return result

        case "code_clip":
            guard args["op"] is String else { return toolResult("missing required parameter: op", isError: true) }
            try await ensureOrbitoRunning()
            var r = try AgentLink.call("code_clip", args: args, agent: agentName, timeout: 900)
            // The filmstrip, as a picture.
            guard let path = r["preview"] as? String, let png = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return toolResult(r) }
            r["preview"] = path
            var result = toolResult(r)
            if let text = result["content"] as? [[String: Any]] {
                result["content"] = [["type": "image", "data": png.base64EncodedString(), "mimeType": "image/png"]] + text
            }
            return result

        case "inspect_media":
            guard let path = args["path"] as? String else { return toolResult("missing required parameter: path", isError: true) }
            let url = URL(fileURLWithPath: path)
            guard FileManager.default.fileExists(atPath: url.path) else {
                return toolResult("file not found: \(path)", isError: true)
            }
            let media = try await MediaInput.load(url)
            let px = try await media.pixelSize()
            var hasAudio = false
            if case .video(let asset, _) = media.kind {
                hasAudio = !((try? await asset.loadTracks(withMediaType: .audio)) ?? []).isEmpty
            }
            let size = DeviceSize.matching(pixels: px)
            return toolResult([
                "path": url.path,
                "width": Int(px.width.rounded()),
                "height": Int(px.height.rounded()),
                "displayAspect": media.displayAspect,
                "duration": media.duration,
                "isStill": media.isStill,
                "deviceName": media.deviceName,
                "recommendedDeviceSize": DeviceSize.names.first { $0.1 == size }?.0 ?? "pro",
                "hasAudio": hasAudio,
            ])

        case "list_presets":
            return toolResult([
                "motions": motionPresets.map { ["name": $0.name, "title": $0.title, "summary": $0.summary] },
                "looks": ["studio", "daylight", "dramatic", "floating", "mirror", "mockup"],
                "multiDeviceLayouts": MultiDeviceLayout.allCases.map { ["id": $0.rawValue, "title": $0.title, "help": $0.help] },
                "captionStyles": CaptionPreset.allCases.map { ["id": $0.rawValue, "title": $0.title, "summary": $0.summary] },
                "aspects": OutputAspect.allCases.map(\.rawValue),
                "transitions": TransitionKind.names.map(\.0),
                "codecs": ["hevc", "h264", "prores4444"],
                "device_screen_sizes": [
                    "iphone-pro": ["width": 1206, "height": 2622],
                    "iphone-pro-max": ["width": 1320, "height": 2868],
                    "iphone-17": ["width": 1206, "height": 2622],
                    "iphone-air": ["width": 1260, "height": 2736],
                    "iphone-duo": ["inner": ["width": 2007, "height": 2853], "outer": ["width": 1398, "height": 2034]],
                    "pixel-10-pro": ["width": 1280, "height": 2856],
                    "pixel-10-pro-xl": ["width": 1344, "height": 2992],
                    "galaxy-s26-ultra": ["width": 1440, "height": 3120],
                    "macbook-pro-14": ["width": 3024, "height": 1964],
                    "macbook-pro-16": ["width": 3456, "height": 2234],
                    "imac-24": ["width": 4480, "height": 2520],
                    "studio-display": ["width": 5120, "height": 2880],
                    "studio-display-xdr": ["width": 6016, "height": 3384],
                    "watch": ["width": 416, "height": 496],
                    "watch-ultra": ["width": 410, "height": 502],
                    "watch-ultra-4": ["width": 422, "height": 514],
                ],
            ])

        case "record":
            guard args["op"] is String else { return toolResult("missing required parameter: op", isError: true) }
            try await ensureOrbitoRunning()
            return toolResult(try AgentLink.call("record", args: args, agent: agentName, timeout: 180))

        case "gesture":
            guard args["op"] is String else { return toolResult("missing required parameter: op", isError: true) }
            try await ensureOrbitoRunning()
            var seen = try AgentLink.call("gesture", args: args, agent: agentName, timeout: 60)
            // Places as 0.07, not 0.07000000000000001.
            if let elements = seen["elements"] as? [[String: Any]] {
                func short(_ v: Any) -> Any {
                    guard let list = v as? [NSNumber] else { return v }
                    return list.map { NSDecimalNumber(string: String(format: "%.3f", $0.doubleValue)) }
                }
                seen["elements"] = elements.map { e in e.merging(["frame": short(e["frame"] ?? []), "center": short(e["center"] ?? [])]) { _, new in new } }
            }
            // A look's picture, as a picture.
            guard let png = seen.removeValue(forKey: "png") as? String else { return toolResult(seen) }
            var result = toolResult(seen)
            if let text = result["content"] as? [[String: Any]] {
                result["content"] = [["type": "image", "data": png, "mimeType": "image/png"]] + text
            }
            return result

        case "simulator_app":
            let sims = await SimulatorRecording.booted()
            let named = ((args["source"] as? String) ?? "").replacingOccurrences(of: "simulator:", with: "")
            let device: SimulatorDevice
            if named.isEmpty {
                guard sims.count == 1, let only = sims.first else {
                    return toolResult(sims.isEmpty ? "no Simulator is booted: boot one in Xcode or with simctl boot" : "several Simulators are booted: name one with source (\(sims.map(\.name).joined(separator: ", ")))", isError: true)
                }
                device = only
            } else {
                guard let found = sims.first(where: { $0.id == named || $0.name == named }) else {
                    return toolResult("no booted Simulator is \(named): \(sims.map(\.name).joined(separator: ", "))", isError: true)
                }
                device = found
            }
            let source = "simulator:\(device.id)"
            do {
                switch args["op"] as? String ?? "" {
                case "list":
                    let apps = try await SimulatorApps.installed(on: device)
                    return toolResult(["source": source, "apps": apps.map { ["bundle_id": $0.bundleID, "name": $0.name] }])
                case "build":
                    guard let path = args["project"] as? String, !path.isEmpty else { return toolResult("project is needed: a .xcodeproj or .xcworkspace", isError: true) }
                    let project = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
                    let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Orbito/Builds")
                    let key = project.deletingPathExtension().lastPathComponent + "-" + String(project.path.utf8.reduce(UInt64(14_695_981_039_346_656_037)) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 } % 1_000_000)
                    let app = try await SimulatorApps.build(project, scheme: args["scheme"] as? String, for: device,
                                                            into: caches.appendingPathComponent(key), log: caches.appendingPathComponent(key + ".log"))
                    let id = try await SimulatorApps.install(app, on: device)
                    return toolResult(["source": source, "bundle_id": id, "app_path": app.path, "note": "Installed. launch it (fresh for a first-run take), stage the simulator, then record."])
                case "install":
                    guard let path = args["app_path"] as? String, !path.isEmpty else { return toolResult("app_path is needed: a .app built for the simulator", isError: true) }
                    let id = try await SimulatorApps.install(URL(fileURLWithPath: (path as NSString).expandingTildeInPath), on: device)
                    return toolResult(["source": source, "bundle_id": id])
                case "launch":
                    guard let id = args["bundle_id"] as? String, !id.isEmpty else { return toolResult("bundle_id is needed (list shows them)", isError: true) }
                    try await SimulatorApps.launch(id, on: device, fresh: args["fresh"] as? Bool ?? false)
                    try? await Task.sleep(for: .seconds(1.5))
                    return toolResult(["source": source, "bundle_id": id, "launched": true, "note": "gesture read shows what it opened on."])
                case "stage":
                    var location: (Double, Double)?
                    if let text = args["location"] as? String, !text.isEmpty {
                        let parts = text.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
                        guard parts.count == 2, abs(parts[0]) <= 90, abs(parts[1]) <= 180 else { return toolResult("location is \"latitude,longitude\", e.g. \"51.5246,-0.0786\"", isError: true) }
                        location = (parts[0], parts[1])
                    }
                    await SimulatorApps.stage(device, for: args["bundle_id"] as? String, grant: args["grant"] as? Bool ?? true, location: location)
                    return toolResult(["source": source, "staged": true])
                case "unstage":
                    await SimulatorApps.unstage(device)
                    return toolResult(["source": source, "staged": false])
                default:
                    return toolResult("op is list, build, install, launch, stage or unstage", isError: true)
                }
            } catch {
                return toolResult("\(error)", isError: true)
            }

        case "list_simulators":
            let sims = await SimulatorRecording.booted()
            return toolResult([
                "count": sims.count,
                "simulators": sims.map { ["udid": $0.id, "name": $0.name] }
            ])

        case "analyze_recording":
            await readyToReadText()
            // A video, or a project's recording (with the taps it knows: a Mac window's clicks).
            let footage: Footage
            var known: TouchSet?
            if let path = args["path"] as? String, !path.isEmpty {
                let url = URL(fileURLWithPath: path)
                guard FileManager.default.fileExists(atPath: url.path) else { return toolResult("file not found: \(path)", isError: true) }
                footage = Footage.single(url)
            } else if (args["project"] as? String).map({ !$0.isEmpty }) == true || (args["project_path"] as? String).map({ !$0.isEmpty }) == true {
                let p = try project(args)
                footage = p.footage
                if !p.file.touches.tracks.isEmpty { known = p.file.touches }
            } else {
                return toolResult("name the recording: path (a video), project_path (a saved project) or project (one open in Bezelcut)", isError: true)
            }
            guard let url = footage.first else { return toolResult("the project has no recording", isError: true) }
            let doMap = (args["what_happens"] as? Bool) ?? true
            let doTaps = (args["detect_taps"] as? Bool) ?? true
            let doPrivacy = (args["find_private_info"] as? Bool) ?? true
            let doPauses = (args["find_pauses"] as? Bool) ?? false
            var result: [String: Any] = ["path": url.path]
            if doMap {
                let map = try await RecordingAnalysis.map(footage, touches: known)
                result["what_happens"] = whatHappens(map)
                if doTaps {
                    result["taps"] = map.taps.map { t -> [String: Any] in
                        var d: [String: Any] = ["begin": secs(t.start), "end": secs(t.end), "isDrag": t.isDrag, "x": secs(Double(t.x)), "y": secs(Double(t.y))]
                        if let c = t.control { d["control"] = c }
                        return d
                    }
                }
            } else if doTaps {
                let touches = try await TouchDetection.detect(url)
                result["taps"] = touches.tracks.map { t in
                    ["begin": t.begin, "end": t.end, "isDrag": t.isDrag, "x": t.points.first?.x ?? 0.5, "y": t.points.first?.y ?? 0.5]
                }
            }
            if doPrivacy {
                let found = try await PrivacyScan.scan(url)
                result["privateRegions"] = found.map { c in
                    ["label": c.label, "start": c.start, "end": c.end, "rect": c.rect]
                }
            }
            if doPauses {
                let pauses = try await IdleDetection.find(footage, breaks: [])
                result["pauses"] = pauses.map { ["start": $0.start, "end": $0.end, "duration": $0.end - $0.start] }
            }
            return toolResult(result)

        case "generate_captions":
            guard let path = args["path"] as? String else { return toolResult("missing required parameter: path", isError: true) }
            let url = URL(fileURLWithPath: path)
            guard FileManager.default.fileExists(atPath: url.path) else { return toolResult("file not found: \(path)", isError: true) }
            let maxWords = (args["max_words_per_cue"] as? NSNumber)?.intValue ?? 5
            let locale = (args["locale"] as? String).map(Locale.init(identifier:)) ?? .current
            let cues = try await CaptionTranscriber.transcribe(url: url, locale: locale, maxWordsPerCue: maxWords)
            let srt = CaptionSRT.format(cues)
            if let outSRT = args["save_srt_path"] as? String {
                try srt.write(to: URL(fileURLWithPath: outSRT), atomically: true, encoding: .utf8)
            }
            return toolResult([
                "count": cues.count,
                "srt": srt,
                "cues": cues.map { ["start": $0.start, "end": $0.end, "text": $0.text] }
            ])

        case "open_in_bezelcut":
            guard let path = args["path"] as? String else { return toolResult("missing required parameter: path", isError: true) }
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            p.arguments = ["-b", AgentLink.mainBundleID, path] // by id: an updated copy may still be Orbito.app on disk
            try p.run()
            p.waitUntilExit()
            if p.terminationStatus != 0 {
                // Fallback: open with default handler.
                let fallback = Process()
                fallback.executableURL = URL(fileURLWithPath: "/usr/bin/open")
                fallback.arguments = [path]
                try fallback.run()
                fallback.waitUntilExit()
            }
            return toolResult(["opened": path])

        case "review_project":
            // A project open in Bezelcut: the app's own review, the one Polish fixes against.
            if let live = args["project"] as? String, !live.isEmpty {
                var a: [String: Any] = ["project": live]
                if let shapes = args["export_shapes"] as? [String] { a["export_shapes"] = shapes }
                let r = try AgentLink.call("review", args: a, agent: agentName)
                let issues = (r["issues"] as? [[String: Any]] ?? []).map { i -> [String: Any] in
                    var d = i
                    for k in ["start", "end"] { if let v = (i[k] as? NSNumber)?.doubleValue { d[k] = secs(v) } }
                    return d
                }
                return toolResult([
                    "project": r["project"] ?? live, "revision": r["revision"] ?? 0,
                    "aspect": r["aspect"] ?? "", "length": secs((r["total"] as? NSNumber)?.doubleValue ?? 0),
                    "issueCount": issues.count, "issues": issues,
                    "note": "Times are seconds of the video from its in point (intro card not counted); render_frame shows any of them. polish_project fixes stretches where nothing happens, a short ending, brief zooms, cuts mid-gesture, the device at the edge or turned away, too many typefaces, titles hard to read (a backing), and title and caption size, timing and placement; it never rewords anything.",
                ])
            }
            let p = try project(args)
            let issues = try await reviewIssues(p, otherShapes: (args["export_shapes"] as? [String] ?? []).compactMap(OutputAspect.init(rawValue:)))
            return toolResult(p.noting(p.identity.merging([
                "aspect": p.file.aspect.rawValue,
                "length": secs(p.file.cards.timing(content: p.file.content).total),
                "issueCount": issues.count,
                "issues": issues.map { i -> [String: Any] in
                    var d: [String: Any] = ["kind": i.kind.rawValue, "start": secs(i.start), "end": secs(i.end), "aspect": i.aspect.rawValue, "message": i.message]
                    switch i.target {
                    case .title(let id): d["titleId"] = id.uuidString
                    case .shot(let id): d["cameraMoveId"] = id.uuidString
                    case .captions: d["captions"] = true
                    case .callout(let id): d["calloutId"] = id.uuidString
                    case nil: break
                    }
                    return d
                },
                "note": "Times are seconds of the video from its in point (intro card not counted); render_frame shows any of them. Polish Whole Video in Bezelcut (Insert menu) fixes stretches where nothing happens, a short ending, brief zooms, cuts mid-gesture, the device at the edge or turned away, too many typefaces, titles hard to read (a backing), and title and caption size, timing and placement; it never rewords anything. On a project open in Bezelcut, polish_project runs it.",
            ]) { $1 }))

        case "render_frame":
            guard let time = (args["time"] as? NSNumber)?.doubleValue else { return toolResult("missing required parameter: time", isError: true) }
            let p = try project(args)
            let shape = (args["aspect"] as? String).flatMap(OutputAspect.init(rawValue:)) ?? p.file.aspect
            let scene = try await stills(for: p)
            let timing = scene.timing
            let t = min(max(time, -timing.lead), timing.content + timing.tail)
            let size = pictureSize(shape, long: min((args["size"] as? NSNumber)?.intValue ?? 960, 1920), customSize: p.file.customSize)
            guard let image = try scene.images(at: [timing.lead + t], width: size.width, height: size.height).first else {
                return toolResult("couldn't render that frame", isError: true)
            }
            var info: [String: Any] = p.identity.merging(["time": secs(t), "aspect": shape.rawValue,
                                       "videoLength": secs(timing.content), "part": part(t, timing: timing)]) { $1 }
            if t >= 0, t <= timing.content {
                info.merge(showing(p.file, at: t)) { $1 }
                if let d = try scene.deviceSamples(at: [t], aspect: shape).first {
                    info["device"] = ["screen": corners(d.screen), "body": corners(d.body)]
                }
            }
            let name = "\(p.name) \(String(format: "%.2f", t))s \(shape.rawValue.replacingOccurrences(of: ":", with: "x")).png"
            return try imageResult(image, savedTo: try picturePath(args["output_path"] as? String, name: name), info: p.noting(info),
                                   inline: (args["inline"] as? Bool) ?? true)

        case "render_contact_sheet":
            let p = try project(args)
            let shape = (args["aspect"] as? String).flatMap(OutputAspect.init(rawValue:)) ?? p.file.aspect
            let scene = try await stills(for: p)
            let timing = scene.timing
            let cards = (args["include_cards"] as? Bool) ?? false
            let first = -timing.lead, last = timing.content + timing.tail - 1.0 / 60
            var times: [Double]
            if let given = args["times"] as? [NSNumber], !given.isEmpty {
                times = given.prefix(48).map { min(max($0.doubleValue, first), last) }
            } else {
                let count = min(max((args["count"] as? NSNumber)?.intValue ?? 12, 2), 48)
                let from = min(max((args["from"] as? NSNumber)?.doubleValue ?? (cards ? first : 0), first), last)
                let to = min(max((args["to"] as? NSNumber)?.doubleValue ?? (cards ? last : timing.content - 1.0 / 60), from), last)
                times = (0..<count).map { from + (to - from) * Double($0) / Double(count - 1) }
            }
            let full = shape.size(.hd1080, custom: p.file.customSize)
            let tall = full.height > full.width
            let cell = pictureSize(shape, long: min(max((args["cell_size"] as? NSNumber)?.intValue ?? 360, 96), 960), customSize: p.file.customSize)
            let columns = min(max((args["columns"] as? NSNumber)?.intValue ?? (tall ? 6 : 4), 1), 12)
            let sheet = try scene.contactSheet(at: times.map { timing.lead + $0 }, aspect: shape, columns: columns, cellWidth: cell.width) { at in
                let t = at - timing.lead
                let where_ = part(t, timing: timing)
                return String(format: "%.2f s", t) + (where_ == "video" ? "" : " · \(where_)")
            }
            let info: [String: Any] = p.identity.merging(["aspect": shape.rawValue, "videoLength": secs(timing.content),
                                       "times": times.map(secs), "columns": columns,
                                       "note": "Frames run left to right, top to bottom; each is labelled with its time in seconds from the video's in point."]) { $1 }
            let name = "\(p.name) sheet \(shape.rawValue.replacingOccurrences(of: ":", with: "x")).png"
            return try imageResult(sheet, savedTo: try picturePath(args["output_path"] as? String, name: name), info: p.noting(info),
                                   inline: (args["inline"] as? Bool) ?? true)

        case "create_project":
            guard let inputPath = args["input_path"] as? String,
                  let outPath = args["output_project_path"] as? String else {
                return toolResult("missing required parameters: input_path, output_project_path", isError: true)
            }
            let inputURL = URL(fileURLWithPath: inputPath)
            guard FileManager.default.fileExists(atPath: inputURL.path) else {
                return toolResult("input not found: \(inputPath)", isError: true)
            }
            let media = try await MediaInput.load(inputURL)
            let px = try await media.pixelSize()
            var style = defaultStyle
            style.deviceSize = .matching(pixels: px)
            // A Mac app or a website shows as the screen alone, as the app does.
            style.screenOnly = DeviceSize.isComputerScreen(pixels: px)
            var bgChoice: BackgroundChoice = .auto
            if let look = args["look"] as? String { applyNamedLook(look, style: &style, background: &bgChoice) }
            let preset = (args["preset"] as? String).flatMap { name in motionPresets.first { $0.name == name }?.preset } ?? .tiltSlide
            var aspect = (args["aspect"] as? String).flatMap(OutputAspect.init(rawValue:)) ?? .landscape
            var customSize: CustomExportSize? = nil
            if let w = (args["width"] as? NSNumber)?.intValue, let h = (args["height"] as? NSNumber)?.intValue {
                aspect = .custom
                customSize = CustomExportSize(width: w, height: h)
            }
            var outerVideoURL: URL? = nil
            if let op = args["outer_video"] as? String, !op.isEmpty {
                let u = URL(fileURLWithPath: op)
                guard FileManager.default.fileExists(atPath: u.path) else {
                    return toolResult("outer_video not found: \(op)", isError: true)
                }
                outerVideoURL = u
                style.deviceSize = .duo
                style.screenOnly = false
            }
            let outerOffset = (args["outer_video_offset"] as? NSNumber)?.doubleValue
            var primaryPlacement = PrimaryPlacement()
            var primaryVisibleEnd: Double? = nil
            var extraTracks: [DeviceTrack] = []
            if let extraPaths = args["extra_devices"] as? [String] {
                for ep in extraPaths {
                    let eurl = URL(fileURLWithPath: ep)
                    if let em = try? await MediaInput.load(eurl) {
                        var tr = DeviceTrack(url: eurl, duration: em.duration, start: 0)
                        tr.mediaAspect = em.displayAspect
                        if let epx = try? await em.pixelSize() { tr.deviceSize = .hardware(pixels: epx) }
                        extraTracks.append(tr)
                    }
                }
                if !extraTracks.isEmpty {
                    let layout = (args["layout"] as? String).flatMap(MultiDeviceLayout.init(rawValue:)) ?? .angledPair
                    // Beside other devices a Mac's screen is on a Mac.
                    if style.screenOnly { (style.screenOnly, style.deviceSize) = (false, .hardware(pixels: px)) }
                    let frame = aspect.size(.hd1080, custom: customSize)
                    primaryVisibleEnd = layout.apply(primaryDuration: media.duration, primaryStyle: &style,
                                                     primaryPlacement: &primaryPlacement, tracks: &extraTracks,
                                                     frame: Float(frame.width) / Float(max(1, frame.height)), primaryAspect: media.displayAspect)
                }
            }
            var titles: [Title] = []
            if let titleText = args["title"] as? String, !titleText.isEmpty {
                var t = Title()
                t.text = titleText
                t.start = 0.4
                t.duration = max(2, media.duration - 0.8)
                titles.append(t)
            }
            var captions = CaptionTrack()
            if let srt = args["captions_srt"] as? String {
                captions.cues = CaptionSRT.parse(srt)
            }
            if let cs = args["caption_style"] as? String, let cp = CaptionPreset(rawValue: cs) {
                cp.apply(to: &captions.style)
            }
            var audio = AudioSettings()
            if let mp = args["music_path"] as? String {
                audio.clips.append(AudioClip(url: URL(fileURLWithPath: mp), lane: .music, start: 0))
            }
            let rotations = parseRotationMarkers(args["rotation_markers"])
            let totalDuration = max(media.duration, extraTracks.map { $0.start + $0.duration }.max() ?? 0)
            // Encode matching ProjectFile v3 schema.
            struct MCPProjectFile: Codable {
                var version = 3
                var video: String
                var motion: MotionPreset
                var aspect: OutputAspect
                var customSize: CustomExportSize?
                var backgroundMode: String
                var color1: Rgb
                var color2: Rgb
                var style: Style
                var audio: AudioSettings
                var titles: [Title]
                var cards: CardSettings
                var shots: [CameraShot]
                var crop: CropSettings
                var censors: [Censor]
                var touches: TouchSet
                var trimStart: Double
                var trimEnd: Double
                var extraTracks: [DeviceTrack]?
                var primaryPlacement: PrimaryPlacement?
                var primaryVisibleEnd: Double?
                var rotationMarkers: [DeviceRotation]?
                var outerVideo: URL?
                var outerVideoOffset: Double?
                var captions: CaptionTrack?
            }
            let (bgMode, c1, c2): (String, Rgb, Rgb) = {
                switch bgChoice {
                case .solid(let c): return ("solid", c, c)
                case .gradient(let a, let b): return ("gradient", a, b)
                case .blurredVideo: return ("blur", Rgb(r: 0.36, g: 0.42, b: 0.98), Rgb(r: 0.09, g: 0.07, b: 0.25))
                case .transparent: return ("transparent", Rgb(r: 0, g: 0, b: 0), Rgb(r: 0, g: 0, b: 0))
                default: return ("auto", Rgb(r: 0.36, g: 0.42, b: 0.98), Rgb(r: 0.09, g: 0.07, b: 0.25))
                }
            }()
            let project = MCPProjectFile(
                video: inputURL.path,
                motion: preset,
                aspect: aspect,
                customSize: customSize,
                backgroundMode: bgMode,
                color1: c1,
                color2: c2,
                style: style,
                audio: audio,
                titles: titles,
                cards: CardSettings(),
                shots: [],
                crop: CropSettings(),
                censors: [],
                touches: TouchSet(),
                trimStart: 0,
                trimEnd: totalDuration,
                extraTracks: extraTracks.isEmpty ? nil : extraTracks,
                primaryPlacement: primaryPlacement.isIdentity ? nil : primaryPlacement,
                primaryVisibleEnd: primaryVisibleEnd,
                rotationMarkers: rotations.isEmpty ? nil : rotations,
                outerVideo: outerVideoURL,
                outerVideoOffset: outerOffset,
                captions: captions.isEmpty ? nil : captions
            )
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            // A package holding Project.json; the recording stays where it is until the project
            // is first saved in Bezelcut, which copies it in.
            let outURL = URL(fileURLWithPath: outPath)
            try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: outURL.path), !ProjectPackage.isPackage(outURL) {
                try FileManager.default.removeItem(at: outURL)
            }
            try ProjectPackage.write(json: enc.encode(project), copies: [], to: outURL)
            return toolResult([
                "projectPath": outURL.path,
                "devices": 1 + extraTracks.count,
                "duration": totalDuration,
                "captions": captions.cues.count,
            ])

        case "render_demo":
            guard let inputPath = args["input_path"] as? String,
                  let outputPath = args["output_path"] as? String else {
                return toolResult("missing required parameters: input_path, output_path", isError: true)
            }
            let inputURL = URL(fileURLWithPath: inputPath)
            let outputURL = URL(fileURLWithPath: outputPath)
            guard FileManager.default.fileExists(atPath: inputURL.path) else {
                return toolResult("input not found: \(inputPath)", isError: true)
            }
            var options = ExportOptions()
            options.preset = (args["resolution"] as? String) == "4k" ? .uhd4k : .hd1080
            if let c = args["codec"] as? String, let codec = OutputCodec(rawValue: c) { options.codec = codec }
            if let f = (args["fps"] as? NSNumber)?.intValue { options.fps = f }
            if let a = args["aspect"] as? String, let aspect = OutputAspect(rawValue: a) {
                options.aspect = aspect
                if aspect.isAppStore { options.codec = .h264; options.fps = 30 }
            }
            if let w = (args["width"] as? NSNumber)?.intValue, let h = (args["height"] as? NSNumber)?.intValue {
                options.aspect = .custom
                options.customSize = CustomExportSize(width: w, height: h)
            }
            if let p = args["preset"] as? String, let found = motionPresets.first(where: { $0.name == p }) {
                options.motion = found.preset
            }
            let media = try await MediaInput.load(inputURL)
            let px = try await media.pixelSize()
            options.style.deviceSize = .matching(pixels: px)
            options.style.screenOnly = DeviceSize.isComputerScreen(pixels: px)
            if let look = args["look"] as? String {
                applyNamedLook(look, style: &options.style, background: &options.background)
            }
            if let bg = args["background"] as? String {
                let c1 = (args["color1"] as? String).flatMap { Rgb(hex: $0) } ?? Rgb(r: 0.36, g: 0.42, b: 0.98)
                let c2 = (args["color2"] as? String).flatMap { Rgb(hex: $0) } ?? Rgb(r: 0.09, g: 0.07, b: 0.25)
                switch bg {
                case "auto": options.background = .auto
                case "solid": options.background = .solid(c1)
                case "gradient": options.background = .gradient(top: c1, bottom: c2)
                case "blur": options.background = .blurredVideo
                case "transparent": options.background = .transparent
                default: break
                }
            }
            if (args["hide_status_bar"] as? Bool) == true { options.crop.top = CropSettings.statusBar }
            if let s = (args["start"] as? NSNumber)?.doubleValue { options.start = s }
            if let e = (args["end"] as? NSNumber)?.doubleValue { options.end = e }
            if let st = (args["still_time"] as? NSNumber)?.doubleValue { options.stillTime = st }
            if let az = (args["auto_zoom"] as? NSNumber)?.floatValue { options.style.autoZoom = az }
            if let op = args["outer_video"] as? String, !op.isEmpty {
                let u = URL(fileURLWithPath: op)
                guard FileManager.default.fileExists(atPath: u.path) else {
                    return toolResult("outer_video not found: \(op)", isError: true)
                }
                options.outerVideo = u
                options.style.deviceSize = .duo
                options.style.screenOnly = false
            }
            if let off = (args["outer_video_offset"] as? NSNumber)?.doubleValue {
                options.outerVideoOffset = min(max(off, -10), 10)
            }
            if let dc = args["device_color"] as? String {
                if dc.hasPrefix("#"), let rgb = Rgb(hex: dc) {
                    options.style.customFinish = true
                    options.style.customFinishColor = rgb
                    options.style.clay = false
                } else if let col = DeviceColor.named(dc) {
                    options.style.deviceColor = col
                }
            }
            if let hide = args["hide_notch"] as? Bool { options.style.hideNotch = hide }
            if let v = (args["exposure"] as? NSNumber)?.floatValue { options.style.gradeExposure = min(max(v, -2), 2) }
            if let v = (args["contrast"] as? NSNumber)?.floatValue { options.style.gradeContrast = min(max(v, 0.5), 1.5) }
            if let v = (args["saturation"] as? NSNumber)?.floatValue { options.style.gradeSaturation = min(max(v, 0), 2) }
            var lightLook = LightLook(options.style)
            try lightLook.apply(args)
            lightLook.put(on: &options.style)
            if let sb = args["status_bar"] as? String, let mode = ScreenChrome.StatusBarStyle(rawValue: sb) {
                options.screenChrome.statusBar = mode
            }
            if let bf = args["browser_frame"] as? String, let theme = ScreenChrome.ChromeTheme(rawValue: bf) {
                options.screenChrome.browserFrame = theme
            }
            if let u = args["browser_url"] as? String {
                options.screenChrome.browserURL = u
                if options.screenChrome.browserFrame == .off, !u.isEmpty { options.screenChrome.browserFrame = .dark }
            }
            if let on = args["menu_bar"] as? Bool { options.screenChrome.menuBar = on }
            if let app = args["menu_bar_app"] as? String, !app.isEmpty {
                options.screenChrome.menuBarApp = app
                if args["menu_bar"] == nil { options.screenChrome.menuBar = true }
            }
            if let on = args["dock"] as? Bool { options.screenChrome.dock = on }
            if let pad = (args["screen_padding"] as? NSNumber)?.floatValue {
                options.screenChrome.screenPadding = min(max(pad, 0), 0.16)
            }

            // Multi-device tracks + 1-click layout.
            if let extraPaths = args["extra_devices"] as? [String], !extraPaths.isEmpty {
                var tracks: [DeviceTrack] = []
                for ep in extraPaths {
                    let eurl = URL(fileURLWithPath: ep)
                    guard FileManager.default.fileExists(atPath: eurl.path) else {
                        return toolResult("extra device file not found: \(ep)", isError: true)
                    }
                    let em = try await MediaInput.load(eurl)
                    var tr = DeviceTrack(url: eurl, duration: em.duration, start: 0)
                    tr.mediaAspect = em.displayAspect
                    tr.deviceSize = .hardware(pixels: try await em.pixelSize())
                    tracks.append(tr)
                }
                let layout = (args["layout"] as? String).flatMap(MultiDeviceLayout.init(rawValue:)) ?? .angledPair
                // Beside other devices a Mac's screen is on a Mac.
                if options.style.screenOnly { (options.style.screenOnly, options.style.deviceSize) = (false, .hardware(pixels: px)) }
                let frame = options.aspect.size(.hd1080, custom: options.customSize)
                let shown = options.crop.rect
                options.primaryVisibleEnd = layout.apply(
                    primaryDuration: media.duration,
                    primaryStyle: &options.style,
                    primaryPlacement: &options.primaryPlacement,
                    tracks: &tracks,
                    frame: Float(frame.width) / Float(max(1, frame.height)),
                    primaryAspect: media.displayAspect * shown[2] / max(shown[3], 1e-3)
                )
                options.extraTracks = tracks
            }

            options.rotationMarkers = parseRotationMarkers(args["rotation_markers"])

            if let titleText = args["title"] as? String, !titleText.isEmpty {
                var t = Title()
                t.text = titleText
                t.start = 0.4
                t.duration = max(1.5, media.duration - 0.8)
                switch (args["title_position"] as? String) ?? "top" {
                case "middle", "center": t.y = 0.5
                case "bottom": t.y = 0.87
                default: t.y = 0.13
                }
                options.titles = [t]
            }
            if let intro = args["intro_name"] as? String { options.cards.intro = true; options.cards.name = intro }
            if let outro = args["outro_name"] as? String { options.cards.outro = true; options.cards.outroName = outro }
            if let tag = args["tagline"] as? String { options.cards.tagline = tag; options.cards.outroTagline = tag }
            if let cta = args["outro_tagline"] as? String { options.cards.outroTagline = cta }
            if let mp = args["music_path"] as? String {
                options.audio.music = URL(fileURLWithPath: mp)
            }
            if let cs = args["caption_style"] as? String, let cp = CaptionPreset(rawValue: cs) {
                cp.apply(to: &options.captions.style)
            }
            if let srt = args["captions_srt"] as? String {
                options.captions.cues = CaptionSRT.parse(srt)
            } else if let capFile = args["captions_file"] as? String {
                let raw = try String(contentsOf: URL(fileURLWithPath: capFile), encoding: .utf8)
                options.captions.cues = CaptionSRT.parse(raw)
            } else if (args["auto_captions"] as? Bool) == true {
                options.captions.cues = try await CaptionTranscriber.transcribe(url: inputURL)
            }
            if (args["detect_taps"] as? Bool) == true {
                options.touches = try await TouchDetection.detect(inputURL)
            }
            if (args["find_private_info"] as? Bool) == true {
                let found = try await PrivacyScan.scan(inputURL)
                options.censors = censorRegions(found, edits: nil)
            }

            try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let stats = try await Exporter().export(input: inputURL, output: outputURL, options: options)
            let bytes = (try? FileManager.default.attributesOfItem(atPath: outputURL.path)[.size] as? Int) ?? 0
            return toolResult([
                "outputPath": outputURL.path,
                "bytes": bytes,
                "frames": stats.frames,
                "outputSeconds": stats.outputSeconds,
                "wallSeconds": stats.wallSeconds,
                "fps": stats.wallSeconds > 0 ? Double(stats.frames) / stats.wallSeconds : 0,
                "devices": 1 + options.extraTracks.count,
                "captions": options.captions.cues.count,
            ])

        default:
            return toolResult("unknown tool: \(name)", isError: true)
        }
    } catch {
        return toolResult("error: \(error)", isError: true)
    }
}

// MARK: - Main JSON-RPC Stdio Loop

logErr("started (\(serverName) \(serverVersion))")

// Accurate text reading (analyze_recording, apply_board's words on screen), loaded in a process
// of its own while the agent gets going: the first time a build reads, macOS takes most of a
// minute and then fails in that process for good (an e5rt error; the next process reads fine).
if CommandLine.arguments.contains("--warm-text") {
    exit(ScreenText.warmUp() ? 0 : 2)
}
/// Whether accurate reading works: nil until the child has found out (in under a second, or
/// most of a minute the first time a build reads), then its answer.
nonisolated(unsafe) var textWorks: Bool?
ScreenText.allowed = false
let textWarmup = Task.detached { () -> Void in
    guard let me = Bundle.main.executableURL else { textWorks = false; return }
    let child = Process()
    child.executableURL = me
    child.arguments = ["--warm-text"]
    child.standardOutput = FileHandle.nullDevice
    child.standardError = FileHandle.nullDevice
    guard (try? child.run()) != nil else { textWorks = false; return }
    let start = Date()
    while child.isRunning, Date().timeIntervalSince(start) < 120 { try? await Task.sleep(for: .milliseconds(200)) }
    if child.isRunning { child.terminate() }
    textWorks = !child.isRunning && child.terminationStatus == 0
}

/// Before reading screens: waits a moment for the warm-up, then reads accurately if it found
/// that works, and quickly otherwise (for now: a later call reads accurately once it does).
func readyToReadText() async {
    let start = Date()
    while textWorks == nil, !waitedForText, Date().timeIntervalSince(start) < 10 { try? await Task.sleep(for: .milliseconds(100)) }
    waitedForText = true
    ScreenText.allowed = textWorks == true
}
/// The first call has waited for the warm-up: later ones don't (they read quickly until it's done).
nonisolated(unsafe) var waitedForText = false

while let line = readLine(strippingNewline: true) {
    let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty { continue }
    guard let data = trimmed.data(using: .utf8),
          let req = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let method = req["method"] as? String else {
        continue
    }
    let id = req["id"]
    let params = (req["params"] as? [String: Any]) ?? [:]

    switch method {
    case "initialize":
        agentName = agentName(fromClient: (params["clientInfo"] as? [String: Any])?["name"] as? String)
        guard let id else { continue }
        sendResult(id: id, result: [
            "protocolVersion": protocolVersion,
            "capabilities": ["tools": ["listChanged": false]],
            "serverInfo": ["name": serverName, "version": serverVersion],
        ])

    case "notifications/initialized":
        continue

    case "ping":
        if let id { sendResult(id: id, result: [:]) }

    case "tools/list":
        guard let id else { continue }
        sendResult(id: id, result: ["tools": toolDefinitions])

    case "tools/call":
        guard let id else { continue }
        guard let toolName = params["name"] as? String else {
            sendError(id: id, code: -32602, message: "missing tool name")
            continue
        }
        let toolArgs = (params["arguments"] as? [String: Any]) ?? [:]
        let result = await callTool(name: toolName, args: toolArgs)
        sendResult(id: id, result: result)

    case "resources/list":
        if let id { sendResult(id: id, result: ["resources": []]) }

    case "prompts/list":
        if let id { sendResult(id: id, result: ["prompts": []]) }

    default:
        if let id {
            sendError(id: id, code: -32601, message: "method not found: \(method)")
        }
    }
}
