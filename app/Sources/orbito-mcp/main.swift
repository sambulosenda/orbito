import AVFoundation
import AnimatorKit
import Foundation

// MARK: - Orbito MCP Server (JSON-RPC 2.0 over stdio)
//
// Connects Orbito directly to Claude Code, Claude Desktop, Cursor, ChatGPT and VS Code so AI
// agents can inspect recordings, run on-device tap/privacy/speech analysis, create .orbito
// projects, and render 3D multi-device demo videos on the Apple Silicon GPU.

let serverName = "orbito"
let serverVersion = "1.0.0"
let protocolVersion = "2024-11-05"

func logErr(_ msg: String) {
    if let data = ("[orbito-mcp] " + msg + "\n").data(using: .utf8) {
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
        "description": "List all 39 3D motion presets, built-in studio looks, multi-device layouts, caption styles, and export aspect ratios supported by Orbito.",
        "inputSchema": ["type": "object", "properties": [:]]
    ],
    [
        "name": "list_simulators",
        "description": "List all currently booted iOS Simulators available on this Mac.",
        "inputSchema": ["type": "object", "properties": [:]]
    ],
    [
        "name": "analyze_recording",
        "description": "Run on-device analysis on a screen recording: detect recorded touch indicators (taps/drags), find private PII info (emails, phones, cards, API keys), and/or detect idle pauses.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "path": ["type": "string", "description": "Absolute path to the screen recording."],
                "detect_taps": ["type": "boolean", "description": "Detect recorded touch indicators for ripples & auto-zoom."],
                "find_private_info": ["type": "boolean", "description": "Run on-device Vision OCR scan for emails, phones, keys, card/bank numbers."],
                "find_pauses": ["type": "boolean", "description": "Detect still/idle stretches that can be trimmed."]
            ],
            "required": ["path"]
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
        "description": "Create an editable .orbito project file (single or multi-device, motion preset, look, titles, rotation markers, captions, music) that can be opened in the Orbito Mac app.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "input_path": ["type": "string", "description": "Absolute path to the primary screen recording or screenshot."],
                "output_project_path": ["type": "string", "description": "Absolute path to save the .orbito project: a package (a folder Finder shows as one file) holding Project.json. Orbito copies the recordings into it when the project is first saved there."],
                "extra_devices": [
                    "type": "array",
                    "items": ["type": "string"],
                    "description": "Optional list of additional recording/screenshot paths to composite as extra 3D devices."
                ],
                "layout": ["type": "string", "description": "Multi-device layout: angledPair, sideBySide, heroAndSupport, fan, or sequence."],
                "preset": ["type": "string", "description": "Motion preset name (e.g. tilt-slide, float, spin-reveal, orbit-glide)."],
                "look": ["type": "string", "description": "Named studio look: studio, daylight, dramatic, floating, mirror, or mockup."],
                "aspect": ["type": "string", "description": "Output aspect: 16:9, 9:16, 4:5, 1:1, appstore-886x1920, appstore-1080x1920."],
                "title": ["type": "string", "description": "Optional headline text."],
                "rotation_markers": [
                    "type": "array",
                    "description": "Mid-clip rotation markers: [{at: seconds, angle_deg: 90, duration: 0.65, rotate_content: false}].",
                    "items": ["type": "object"]
                ],
                "captions_srt": ["type": "string", "description": "Optional raw SRT/VTT caption string."],
                "caption_style": ["type": "string", "description": "Caption style preset: boldPop, cleanPill, editorial, outline, minimal."],
                "music_path": ["type": "string", "description": "Optional background music file path."]
            ],
            "required": ["input_path", "output_project_path"]
        ]
    ],
    [
        "name": "open_in_orbito",
        "description": "Open an .orbito project or screen recording directly inside the Orbito Mac app.",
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
        "description": "Check a saved .orbito project the way Orbito's Polish Whole Video does, all on-device: stretches where nothing happens, an ending that cuts off, zooms that flash by, an App Store preview outside 15-30 s, titles too brief or small to read, titles overlapping, and titles or captions off the frame, near its edge, or under the buttons social apps draw over 9:16. Returns each issue with its time (video seconds from the in point) and a plain description. Polish Whole Video in the app (Insert menu) fixes most of them in one undoable step.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "project_path": ["type": "string", "description": "Absolute path to the .orbito project."],
                "export_shapes": [
                    "type": "array",
                    "items": ["type": "string"],
                    "description": "Other shapes the video will be exported in too (16:9, 9:16, 4:5, 1:1, appstore-886x1920, appstore-1080x1920): their title and caption placement is checked as well."
                ]
            ],
            "required": ["project_path"]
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
                "aspect": ["type": "string", "description": "16:9, 9:16, 4:5, 1:1, appstore-886x1920, appstore-1080x1920."],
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
                "layout": ["type": "string", "description": "Multi-device layout: angledPair, sideBySide, heroAndSupport, fan, sequence."],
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
                "caption_style": ["type": "string", "description": "boldPop, cleanPill, editorial, outline, or minimal."],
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

/// What review_project reads of a saved project (the app's ProjectFile; the rest is ignored).
struct ReviewedProject: Decodable {
    struct Clip: Decodable {
        var path: String
        var duration: Double
        var sourceIn: Double?
    }

    var video: String
    var clips: [Clip]?
    var motion: MotionPreset?
    var aspect: OutputAspect
    var titles: [Title]
    var cards: CardSettings
    var shots: [CameraShot]
    var touches: TouchSet
    var edits: EditList?
    var trimStart: Double
    var trimEnd: Double
    var captions: CaptionTrack?
    var audio: AudioSettings
    var offLanes: [String]?
    /// The copies in the package (version 4): file named above to "Media/…" in the package.
    var packaged: [String: String]?

    /// Reads the project at `url`: Project.json in a package, with its recordings found at their
    /// copies there, or a project file from before packages.
    static func read(_ url: URL) throws -> ReviewedProject {
        var p = try JSONDecoder().decode(ReviewedProject.self, from: Data(contentsOf: ProjectPackage.jsonURL(for: url)))
        guard ProjectPackage.isPackage(url) else { return p }
        let copies = ProjectPackage.packagedURLs(p.packaged, in: url)
        p.video = copies[p.video]?.path ?? p.video
        for i in (p.clips ?? []).indices { p.clips![i].path = copies[p.clips![i].path]?.path ?? p.clips![i].path }
        return p
    }
}

/// The review Polish Whole Video runs, on a saved project: where the recording holds still is
/// found here, on the device.
func reviewIssues(_ p: ReviewedProject, otherShapes: [OutputAspect]) async throws -> [ReviewIssue] {
    let footage: Footage
    if let clips = p.clips, !clips.isEmpty {
        footage = Footage(clips.map { FootageClip(url: URL(fileURLWithPath: $0.path), duration: $0.duration, sourceIn: $0.sourceIn ?? 0) })
    } else {
        footage = .single(URL(fileURLWithPath: p.video))
    }
    for clip in footage.clips where !FileManager.default.fileExists(atPath: clip.url.path) {
        throw NSError(domain: "orbito-mcp", code: 1, userInfo: [NSLocalizedDescriptionKey: "recording not found: \(clip.url.path)"])
    }
    let isStill = try await MediaInput.load(footage.clips[0].url).isStill
    let off = Set(p.offLanes ?? [])
    let t0 = p.trimStart, content = max(0.1, p.trimEnd - p.trimStart)
    var input = ReviewInput(aspect: p.aspect, timing: p.cards.timing(content: content))
    input.otherAspects = otherShapes
    input.titles = off.contains("titles") ? [] : p.titles
    input.captions = off.contains("captions") ? CaptionTrack() : (p.captions ?? CaptionTrack())
    input.trimStart = t0
    input.shots = p.shots.filter { !off.contains($0.isDevice ? "device" : "camera") }
    input.taps = (p.edits?.remap(p.touches) ?? p.touches).tracks.map { $0.begin - t0 }.filter { $0 > -1 && $0 < content + 1 }
    input.gestures = p.touches.tracks.map { $0.begin...max($0.begin, $0.end) }
    input.edits = p.edits
    if !isStill {
        let pauses = try await IdleDetection.find(footage, breaks: p.touches.tracks.map(\.begin))
        let spans: [(Double, Double)]
        if let e = p.edits {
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
    for clip in p.audio.clips where clip.lane != .music && !off.contains(clip.lane == .voice ? "voice" : "effects") {
        var length = clip.duration
        if length == nil, !clip.loop, let file = try? await AVURLAsset(url: clip.url).load(.duration).seconds {
            length = (file - clip.sourceIn) / clip.rate
        }
        sounds.append(clip.start...(clip.start + max(0.05, min(length ?? content, content - clip.start))))
    }
    input.sounds = sounds
    input.entrance = (p.motion ?? .tiltSlide) != .static || input.timing.lead > 0
    input.exit = p.edits?.exit != nil
    return Review.check(input)
}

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

func callTool(name: String, args: [String: Any]) async -> [String: Any] {
    do {
        switch name {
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
                "captionStyles": CaptionPreset.allCases.map { ["id": $0.rawValue, "title": $0.title] },
                "aspects": OutputAspect.allCases.map(\.rawValue),
                "codecs": ["hevc", "h264", "prores4444"],
            ])

        case "list_simulators":
            let sims = await SimulatorRecording.booted()
            return toolResult([
                "count": sims.count,
                "simulators": sims.map { ["udid": $0.id, "name": $0.name] }
            ])

        case "analyze_recording":
            guard let path = args["path"] as? String else { return toolResult("missing required parameter: path", isError: true) }
            let url = URL(fileURLWithPath: path)
            guard FileManager.default.fileExists(atPath: url.path) else { return toolResult("file not found: \(path)", isError: true) }
            let doTaps = (args["detect_taps"] as? Bool) ?? true
            let doPrivacy = (args["find_private_info"] as? Bool) ?? true
            let doPauses = (args["find_pauses"] as? Bool) ?? false
            var result: [String: Any] = ["path": url.path]
            if doTaps {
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
                let pauses = try await IdleDetection.find(Footage.single(url), breaks: [])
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

        case "open_in_orbito":
            guard let path = args["path"] as? String else { return toolResult("missing required parameter: path", isError: true) }
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            p.arguments = ["-a", "Orbito", path]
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
            guard let path = args["project_path"] as? String else { return toolResult("missing required parameter: project_path", isError: true) }
            let projectURL = URL(fileURLWithPath: path)
            guard FileManager.default.fileExists(atPath: projectURL.path) else { return toolResult("project not found: \(path)", isError: true) }
            let p = try ReviewedProject.read(projectURL)
            let issues = try await reviewIssues(p, otherShapes: (args["export_shapes"] as? [String] ?? []).compactMap(OutputAspect.init(rawValue:)))
            return toolResult([
                "projectPath": projectURL.path,
                "aspect": p.aspect.rawValue,
                "length": p.cards.timing(content: max(0.1, p.trimEnd - p.trimStart)).total,
                "issueCount": issues.count,
                "issues": issues.map { i -> [String: Any] in
                    var d: [String: Any] = ["kind": i.kind.rawValue, "start": i.start, "end": i.end, "aspect": i.aspect.rawValue, "message": i.message]
                    switch i.target {
                    case .title(let id): d["titleId"] = id.uuidString
                    case .shot(let id): d["cameraMoveId"] = id.uuidString
                    case .captions: d["captions"] = true
                    case nil: break
                    }
                    return d
                },
                "note": "Times are seconds of the video from its in point (intro card not counted). Polish Whole Video in Orbito (Insert menu) fixes stretches where nothing happens, a short ending, brief zooms, and title and caption size, timing and placement; it never rewords anything.",
            ])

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
            style.deviceLogo = false
            style.deviceSize = .matching(pixels: px)
            // A Mac app or a website shows as the screen alone, as the app does.
            style.screenOnly = DeviceSize.isComputerScreen(pixels: px)
            var bgChoice: BackgroundChoice = .auto
            if let look = args["look"] as? String { applyNamedLook(look, style: &style, background: &bgChoice) }
            let preset = (args["preset"] as? String).flatMap { name in motionPresets.first { $0.name == name }?.preset } ?? .tiltSlide
            let aspect = (args["aspect"] as? String).flatMap(OutputAspect.init(rawValue:)) ?? .landscape
            var primaryPlacement = PrimaryPlacement()
            var primaryVisibleEnd: Double? = nil
            var extraTracks: [DeviceTrack] = []
            if let extraPaths = args["extra_devices"] as? [String] {
                for ep in extraPaths {
                    let eurl = URL(fileURLWithPath: ep)
                    if let em = try? await MediaInput.load(eurl) {
                        var tr = DeviceTrack(url: eurl, duration: em.duration, start: 0)
                        if let epx = try? await em.pixelSize() { tr.deviceSize = .matching(pixels: epx) }
                        extraTracks.append(tr)
                    }
                }
                if !extraTracks.isEmpty {
                    let layout = (args["layout"] as? String).flatMap(MultiDeviceLayout.init(rawValue:)) ?? .angledPair
                    primaryVisibleEnd = layout.apply(primaryDuration: media.duration, primaryStyle: &style,
                                                     primaryPlacement: &primaryPlacement, tracks: &extraTracks)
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
                captions: captions.isEmpty ? nil : captions
            )
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            // A package holding Project.json; the recording stays where it is until the project
            // is first saved in Orbito, which copies it in.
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
            if let p = args["preset"] as? String, let found = motionPresets.first(where: { $0.name == p }) {
                options.motion = found.preset
            }
            options.style.deviceLogo = false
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
                    tr.deviceSize = .matching(pixels: try await em.pixelSize())
                    tracks.append(tr)
                }
                let layout = (args["layout"] as? String).flatMap(MultiDeviceLayout.init(rawValue:)) ?? .angledPair
                options.primaryVisibleEnd = layout.apply(
                    primaryDuration: media.duration,
                    primaryStyle: &options.style,
                    primaryPlacement: &options.primaryPlacement,
                    tracks: &tracks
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
