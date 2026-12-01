import AnimatorKit
import AppKit

/// What agents change in the cut, the sound and the captions of a window's project, and Polish
/// and Save (see AgentBridge). Times are seconds of the video from its in point, except where a
/// recording's own seconds are asked for (`source`).
extension AgentBridge {
    func editMore(_ op: String, args: [String: Any], agent: String) async throws -> [String: Any]? {
        switch op {
        case "edit_timeline": return try await editTimeline(args, agent: agent)
        case "edit_audio": return try await editAudio(args, agent: agent)
        case "edit_captions": return try await editCaptions(args, agent: agent)
        case "polish": return try await polish(args, agent: agent)
        case "make": return try await make(args, agent: agent)
        case "save": return try await save(args)
        case "export": return try await export(args)
        default: return nil
        }
    }

    // MARK: Timeline

    private func editTimeline(_ args: [String: Any], agent: String) async throws -> [String: Any] {
        let model = try window(args, change: true)
        let op = args["op"] as? String ?? "list"
        if op == "list" { return describe(model).merging(["clips": clips(model)]) { $1 } }
        try unlocked(model, .video)
        let t0 = model.preview.trimStart, content = max(0.1, model.preview.trimEnd - t0)
        if op == "trim" {
            // Past either end is the end: what an agent means by 0 or 999.
            let start = max(0, Self.number(args["in_point"]) ?? t0)
            let end = min(Self.number(args["out_point"]) ?? model.preview.trimEnd, model.preview.duration)
            guard end - start >= 0.5 else {
                throw Refusal("BAD_REQUEST", "in_point and out_point are seconds of the edited timeline (0 to \(String(format: "%.2f", model.preview.duration))), at least 0.5 s apart.")
            }
            _ = try await model.agentStep("Trim", agent: agent, group: group(args)) {
                model.setTrim(start: start, end: min(end, model.preview.duration))
                try await Task.sleep(for: .milliseconds(100))
            }
            return describe(model).merging(["clips": clips(model)]) { $1 }
        }
        if op == "snap_to_beat" {
            try unlocked(model, .music)
            guard model.beatClip != nil else {
                throw Refusal("NO_BEAT", model.audio.clips.contains { $0.lane == .music }
                              ? "The music has no steady beat (or it's still being found: try again in a moment)."
                              : "Add music with a beat first (edit_audio op add).")
            }
            var did: [String] = []
            _ = try await model.agentStep("Snap to the Beat", agent: agent, group: group(args)) { did = await model.lineUpWithBeat() }
            return describe(model).merging(["did": did.isEmpty ? ["Everything was on the beat already."] : did, "clips": clips(model)]) { $1 }
        }
        if op == "ending" {
            // How the device leaves at the end (or stays, holding the last frame), and how it
            // arrives at the start.
            func kind(_ key: String, still: String) throws -> TransitionKind?? {
                guard let name = args[key] as? String else { return .none }
                if name == still { return .some(nil) }
                guard let k = TransitionKind.named(name) else {
                    throw Refusal("BAD_REQUEST", "\(key) is \(still), \(TransitionKind.names.map(\.0).joined(separator: ", "))")
                }
                return .some(k)
            }
            let exit = try kind("exit", still: "hold"), entrance = try kind("entrance", still: "none")
            guard exit != nil || entrance != nil else { throw Refusal("BAD_REQUEST", "Say exit (hold, slide, flip, tumble, drop, push) or entrance (none, or the same moves).") }
            _ = try await model.agentStep(exit != nil && entrance == nil ? "Ending" : entrance != nil && exit == nil ? "Entrance" : "Entrance & Ending",
                                          agent: agent, group: group(args)) {
                if let entrance { model.setEntrance(entrance) }
                if let exit { model.setExit(exit) }
                try await Task.sleep(for: .milliseconds(200))
            }
            return describe(model).merging(["exit": model.exitMove.map { k in TransitionKind.names.first { $0.1 == k }?.0 ?? "" } ?? "hold"]) { $1 }
        }
        guard model.canEdit else { throw Refusal("NOT_A_RECORDING", "A screenshot has no timeline to cut; only recordings do.") }
        var e = model.workingEdits
        let starts = e.starts
        func clip(_ args: [String: Any]) throws -> Int {
            guard let name = args["id"] as? String, let id = UUID(uuidString: name),
                  let i = e.segments.firstIndex(where: { $0.id == id }) else {
                throw Refusal("NOT_FOUND", "Say which clip: id, from describe_project's clips.")
            }
            return i
        }
        func time(_ key: String) throws -> Double {
            guard let t = Self.number(args[key]) else { throw Refusal("BAD_REQUEST", "\(key) is needed (seconds of the video from its in point)") }
            return t
        }
        let name: String
        switch op {
        case "split":
            let t = try time("time")
            guard e.split(at: t0 + t) else { throw Refusal("BAD_REQUEST", "\(t) s is on a cut or an end: split inside a clip.") }
            name = "Split"
        case "delete_range":
            // Up to the end of the edit, past the out point too: cutting the tail is how a video
            // ends sooner and still lets its last frame hold (an out point set by hand stays put).
            let whole = max(content, model.preview.duration - t0)
            let from = try time("from"), to = min(try time("to"), whole)
            guard to - from > 0.05, from >= 0 else { throw Refusal("BAD_REQUEST", "from and to are within the video, at least 0.05 s apart.") }
            e.cut(from: t0 + from, to: t0 + to)
            name = "Cut"
        case "delete_clip":
            let i = try clip(args)
            guard e.segments.count > 1 else { throw Refusal("BAD_REQUEST", "That's the only clip: delete_range takes a part of it.") }
            e.delete(segment: i)
            name = "Delete Clip"
        case "keep":
            guard let ranges = args["ranges"] as? [[NSNumber]], !ranges.isEmpty,
                  ranges.allSatisfy({ $0.count == 2 && $0[1].doubleValue - $0[0].doubleValue >= 0.1 && $0[0].doubleValue >= 0
                      && $0[1].doubleValue <= model.sourceDuration + 0.01 }) else {
                throw Refusal("BAD_REQUEST", "ranges are [[start, end], …] in seconds of the recording (0 to \(String(format: "%.2f", model.sourceDuration))), each at least 0.1 s, played in that order.")
            }
            e.segments = ranges.map { EditSegment(sourceStart: $0[0].doubleValue, sourceEnd: min($0[1].doubleValue, model.sourceDuration)) }
            name = "Keep Ranges"
        case "speed":
            let i = try clip(args)
            guard let rate = Self.number(args["rate"]), rate >= 0.1, rate <= 8 else { throw Refusal("BAD_REQUEST", "rate is 0.1 to 8 (1 is as recorded).") }
            guard !e.segments[i].freeze else { throw Refusal("BAD_REQUEST", "A held frame has no speed.") }
            e.setSpeed(rate, segment: i)
            name = "Speed Change"
        case "freeze":
            let t = try time("time")
            e.freeze(at: t0 + t, seconds: min(max(Self.number(args["seconds"]) ?? 1, 0.1), 10))
            name = "Freeze Frame"
        case "slip":
            let i = try clip(args)
            guard let by = Self.number(args["by"]) else { throw Refusal("BAD_REQUEST", "by is needed: recording seconds to shift the clip's footage (negative for earlier).") }
            guard e.slip(segment: i, by: by, recordingLength: model.sourceDuration) else {
                throw Refusal("BAD_REQUEST", "The recording has no footage that far \(by < 0 ? "before" : "after") this clip that isn't in another clip.")
            }
            name = "Slip"
        case "roll":
            let i = try clip(args)
            guard i > 0 else { throw Refusal("BAD_REQUEST", "The first clip has no cut before it: name the clip after the cut to move.") }
            let now = starts[i] - t0
            let by = Self.number(args["by"]) ?? Self.number(args["to"]).map { $0 - now }
            guard let by else { throw Refusal("BAD_REQUEST", "to (where the cut goes, in video seconds) or by is needed.") }
            guard e.roll(cut: i - 1, by: by, recordingLength: model.sourceDuration) else {
                throw Refusal("BAD_REQUEST", "The footage either side of the cut doesn't reach that far.")
            }
            name = "Roll Cut"
        default:
            throw Refusal("BAD_REQUEST", "op is split, delete_range, delete_clip, keep, speed, freeze, slip, roll, trim, ending, snap_to_beat or list")
        }
        let edited = e
        _ = try await model.agentStep(name, agent: agent, group: group(args)) { await model.applyEdits(edited) }
        return describe(model).merging(["clips": clips(model)]) { $1 }
    }

    /// The clips as they play: where each is in the video and what part of the recording it shows.
    private func clips(_ model: AppModel) -> [[String: Any]] {
        let e = model.workingEdits, t0 = model.preview.trimStart, content = max(0.1, model.preview.trimEnd - t0)
        return zip(e.segments, e.starts).compactMap { seg, start in
            let a = start - t0, b = a + seg.duration
            guard b > 0, a < content else { return nil }
            var c: [String: Any] = ["id": seg.id.uuidString, "start": a, "end": b, "source_start": seg.sourceStart, "source_end": seg.sourceEnd]
            if abs(seg.speed - 1) > 1e-4 { c["speed"] = seg.speed }
            if seg.freeze { c["freeze"] = seg.hold }
            return c
        }
    }

    // MARK: Audio

    private func editAudio(_ args: [String: Any], agent: String) async throws -> [String: Any] {
        let model = try window(args, change: true)
        let op = args["op"] as? String ?? "list"
        if op == "list" {
            return describe(model).merging(["audio": model.audio.clips.map(Self.audioClip),
                                            "recording_volume": Double(model.audio.recordingVolume)]) { $1 }
        }
        var touched: UUID?
        switch op {
        case "recording":
            // The recording's own sound (taps, the app's sounds, a voice recorded with it).
            guard let v = Self.number(args["volume"]) else { throw Refusal("BAD_REQUEST", "volume is needed: 0 mutes the recording, 1 is as recorded, up to 2.") }
            try unlocked(model, .video)
            _ = try await model.agentStep(v == 0 ? "Mute Recording" : "Recording Volume", agent: agent, group: group(args)) {
                model.audio.recordingVolume = Float(min(max(v, 0), 2))
            }
            return describe(model).merging(["recording_volume": Double(model.audio.recordingVolume)]) { $1 }
        case "add":
            guard let path = args["path"] as? String, FileManager.default.fileExists(atPath: path) else {
                throw Refusal("NOT_FOUND", "path is an audio (or video) file on this Mac.")
            }
            let laneName = args["lane"] as? String ?? "music"
            let lane: AudioLane = laneName == "voice" ? .voice : laneName == "effects" ? .effects : .music
            try unlocked(model, TrackLane(lane))
            let url = URL(fileURLWithPath: path)
            // As the app adds one: music at the start, looping under the voice; a voice at full volume.
            var clip = AudioClip(url: url, lane: lane, start: max(0, Self.number(args["time"]) ?? 0))
            switch lane {
            case .music: clip.volume = 0.8; clip.fadeIn = 0.5; clip.fadeOut = 1.5; clip.loop = true; clip.duck = true
            case .voice: clip.volume = 1
            case .effects: clip.volume = 0.9
            }
            try apply(args, to: &clip)
            let made = clip
            touched = made.id
            _ = try await model.agentStep(lane == .music ? "Add Music" : lane == .voice ? "Add Voice-Over" : "Add Sound", agent: agent, group: group(args)) {
                model.audio.clips.append(made)
                model.loadAudioInfo(url)
            }
        case "set":
            let ids = try targets(args, in: model.audio.clips.map(\.id))
            for lane in Set(model.audio.clips.filter { ids.contains($0.id) }.map(\.lane)) { try unlocked(model, TrackLane(lane)) }
            var changed = model.audio.clips
            for i in changed.indices where ids.contains(changed[i].id) { try apply(args, to: &changed[i]) }
            touched = ids.count == 1 ? ids[0] : nil
            _ = try await model.agentStep("Audio Change", agent: agent, group: group(args)) { model.audio.clips = changed }
        case "delete":
            let ids = try targets(args, in: model.audio.clips.map(\.id))
            for lane in Set(model.audio.clips.filter { ids.contains($0.id) }.map(\.lane)) { try unlocked(model, TrackLane(lane)) }
            _ = try await model.agentStep("Delete Audio", agent: agent, group: group(args)) { model.audio.clips.removeAll { ids.contains($0.id) } }
        default:
            throw Refusal("BAD_REQUEST", "op is add, set, delete, recording or list")
        }
        var r = describe(model)
        if let touched, let c = model.audio.clips.first(where: { $0.id == touched }) {
            r["clip"] = Self.audioClip(c)
            if c.lane == .music { r["note"] = "Its beat is found in the background; edit_timeline op snap_to_beat then cuts to it." }
        }
        return r
    }

    private func apply(_ args: [String: Any], to c: inout AudioClip) throws {
        if let t = Self.number(args["start"] ?? args["time"]) { c.start = max(0, t) }
        if let v = Self.number(args["volume"]) { c.volume = Float(min(max(v, 0), 2)) }
        if let f = Self.number(args["fade_in"]) { c.fadeIn = max(0, f) }
        if let f = Self.number(args["fade_out"]) { c.fadeOut = max(0, f) }
        if let loop = args["loop"] as? Bool { c.loop = loop }
        if let duck = args["duck"] as? Bool { c.duck = duck }
        if let s = Self.number(args["source_in"]) { c.sourceIn = max(0, s) }
        if let d = Self.number(args["length"]) { c.duration = max(0.05, d) }
    }

    static func audioClip(_ c: AudioClip) -> [String: Any] {
        var d: [String: Any] = ["id": c.id.uuidString, "lane": "\(c.lane)", "file": c.url.path, "start": c.start,
                                "volume": Double(c.volume), "loop": c.loop, "duck": c.duck]
        if let length = c.duration { d["length"] = length }
        return d
    }

    // MARK: Captions

    private func editCaptions(_ args: [String: Any], agent: String) async throws -> [String: Any] {
        let model = try window(args, change: true)
        let op = args["op"] as? String ?? "list"
        let t0 = model.preview.trimStart
        if op == "list" {
            return describe(model).merging(["captions": [
                "on": model.captions.enabled,
                "cues": model.captions.cues.map { ["start": $0.start - t0, "end": $0.end - t0, "text": $0.text] },
            ]]) { $1 }
        }
        try unlocked(model, .captions)
        switch op {
        case "transcribe":
            // On this Mac, from the recording's sound or the voice-overs.
            var failed: String?
            _ = try await model.agentStep("Add Captions", agent: agent, group: group(args)) {
                model.generateCaptions()
                await model.captionTask?.value
                if model.captions.cues.isEmpty { failed = model.captionStatus.isEmpty ? "No speech was found." : model.captionStatus }
            }
            if let failed { throw Refusal("NO_SPEECH", failed) }
        case "set_srt":
            var raw = args["srt"] as? String
            if raw == nil, let path = args["path"] as? String { raw = try? String(contentsOfFile: path, encoding: .utf8) }
            guard let raw else { throw Refusal("BAD_REQUEST", "srt (SRT or WebVTT text) or path to a .srt/.vtt file is needed.") }
            let cues = CaptionSRT.parse(raw).map { cue -> CaptionCue in
                // The file's times are the video's, from its in point.
                var c = cue
                c.start += t0
                c.end += t0
                c.words = cue.words.map { w in var w = w; w.start += t0; w.end += t0; return w }
                return c
            }
            guard !cues.isEmpty else { throw Refusal("BAD_REQUEST", "No captions could be read from that.") }
            _ = try await model.agentStep("Add Captions", agent: agent, group: group(args)) {
                model.captions.cues = cues
                model.captions.enabled = true
            }
        case "style":
            guard let name = args["preset"] as? String, let preset = CaptionPreset(rawValue: name) else {
                throw Refusal("BAD_REQUEST", "preset is one of \(CaptionPreset.allCases.map(\.rawValue).joined(separator: ", "))")
            }
            _ = try await model.agentStep("Caption Style", agent: agent, group: group(args)) { preset.apply(to: &model.captions.style) }
        case "on", "off":
            _ = try await model.agentStep(op == "on" ? "Show Captions" : "Hide Captions", agent: agent, group: group(args)) {
                model.captions.enabled = op == "on"
            }
        case "clear":
            _ = try await model.agentStep("Delete Captions", agent: agent, group: group(args)) { model.captions.cues = [] }
        default:
            throw Refusal("BAD_REQUEST", "op is transcribe, set_srt, style, on, off, clear or list")
        }
        return describe(model).merging(["captions": ["on": model.captions.enabled, "cues": model.captions.cues.count]]) { $1 }
    }

    // MARK: Polish and save

    private func polish(_ args: [String: Any], agent: String) async throws -> [String: Any] {
        let model = try window(args, change: true)
        var ran = false
        _ = try await model.agentStep("Polish Whole Video", agent: agent, group: group(args)) { ran = await model.polishNow() }
        guard ran else { throw Refusal("BUSY", "Orbito is still looking at the recording (or polishing already): try again in a moment.") }
        let left = await model.fullReview()
        return describe(model).merging([
            "did": model.directedSummary ?? "Nothing needed changing.",
            "left_to_check": left.map { ["kind": $0.kind.rawValue, "start": $0.start, "end": $0.end, "message": $0.message] },
        ]) { $1 }
    }

    /// Make It for Me: the finished video for a destination, as one undo step, exported in each
    /// shape it takes.
    private func make(_ args: [String: Any], agent: String) async throws -> [String: Any] {
        let model = try window(args, change: true)
        guard let raw = args["destination"] as? String, let destination = Destination(rawValue: raw) else {
            throw Refusal("BAD_REQUEST", "destination is one of \(Destination.allCases.map(\.rawValue).joined(separator: ", ")).")
        }
        guard !model.detectingTaps, !model.polishing else { throw Refusal("BUSY", "Orbito is still looking at the recording (or polishing): try again in a moment.") }
        var music: URL?
        if let path = args["music"] as? String, !path.isEmpty {
            guard path.hasPrefix("/"), FileManager.default.fileExists(atPath: path) else { throw Refusal("NOT_FOUND", "No file at \(path) (an absolute path is needed).") }
            music = URL(fileURLWithPath: path)
        }
        var folder: URL?
        if let path = args["folder"] as? String, !path.isEmpty {
            guard path.hasPrefix("/") else { throw Refusal("BAD_REQUEST", "folder is an absolute path.") }
            folder = URL(fileURLWithPath: path, isDirectory: true)
        }
        var made = MadeVideo()
        _ = try await model.agentStep("Make It for Me", agent: agent, group: group(args)) {
            made = try await model.makeVideo(for: destination, headline: args["headline"] as? String,
                                             appName: args["app_name"] as? String, music: music, folder: folder)
        }
        return describe(model).merging([
            "did": made.summary,
            "exported": made.files.map(\.path),
            "notes": made.notes,
            "left_to_check": made.left.map { ["kind": $0.kind.rawValue, "start": $0.start, "end": $0.end, "message": $0.message] },
        ]) { $1 }
    }

    /// The video written to a file, as Share would write it (the licence's mark included).
    private func export(_ args: [String: Any]) async throws -> [String: Any] {
        let model = try window(args)
        guard let path = args["path"] as? String, path.hasPrefix("/") else {
            throw Refusal("BAD_REQUEST", "path is needed: an absolute path ending in .mp4, .mov, .gif or .png.")
        }
        let url = URL(fileURLWithPath: path)
        let ext = url.pathExtension.lowercased()
        guard ["mp4", "m4v", "mov", "gif", "png"].contains(ext) else { throw Refusal("BAD_REQUEST", "The file ends in .mp4, .mov (ProRes 4444, keeps transparency), .gif or .png (one frame).") }
        if FileManager.default.fileExists(atPath: url.path), args["replace"] as? Bool != true {
            throw Refusal("EXISTS", "Something is already at \(url.path): pass replace true to write over it, or choose another path.")
        }
        var shape: OutputAspect?
        if let a = args["aspect"] as? String {
            guard let s = OutputAspect(rawValue: a) else { throw Refusal("BAD_REQUEST", "aspect is one of \(OutputAspect.allCases.map(\.rawValue).joined(separator: ", "))") }
            shape = s
        }
        let quality = (args["quality"] as? String).flatMap(OutputPreset.init(rawValue:))
        let fps = Self.number(args["fps"]).map { Int($0) }
        let still = Self.number(args["time"])
        let lead = model.preview.cardTiming.lead
        let gifWidth = Self.number(args["gif_width"]).map { Int($0) }
        let stats: ExportStats
        do {
            stats = try await model.agentExport(to: url) { o in
                if let shape { o.aspect = shape }
                if let quality { o.preset = quality }
                if let fps, [24, 25, 30, 50, 60].contains(fps) { o.fps = fps }
                if ext == "mov" { o.codec = .prores4444 } else if o.codec == .prores4444 { o.codec = .hevc }
                if o.aspect.isAppStore { o.codec = .h264; o.fps = 30; o.tenBit = false }
                if ext == "png" { o.stillTime = still.map { $0 + lead } }
                if let gifWidth { o.gifWidth = min(max(gifWidth, 240), 1920) }
            }
        } catch let refusal as AppModel.AgentExportRefusal {
            switch refusal {
            case .busy: throw Refusal("BUSY", "An export is already running in this window.")
            case .noVideo: throw Refusal("NO_VIDEO", "This window has no recording open.")
            case .standIns(let texts): throw Refusal("STAND_IN_TITLES", "These titles still have their stand-in words: \(texts.map { "“\($0)”" }.joined(separator: ", ")). Change or delete them (edit_title) first.")
            case .previewLength(let s): throw Refusal("PREVIEW_LENGTH", String(format: "An App Store preview is 15-30 s long; this one is %.1f s. Cut it (edit_timeline) first.", s))
            }
        }
        let bytes = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        return describe(model).merging([
            "exported": url.path, "bytes": bytes, "frames": stats.frames, "seconds": stats.outputSeconds,
            "took": stats.wallSeconds, "watermarked": Licence.shared.marksExports,
        ]) { $1 }
    }

    private func save(_ args: [String: Any]) async throws -> [String: Any] {
        let model = try window(args)
        guard let document = model.document else { throw Refusal("FAILED", "This window has no document.") }
        let url: URL
        let operation: NSDocument.SaveOperationType
        if let path = args["path"] as? String, !path.isEmpty {
            url = URL(fileURLWithPath: path.hasSuffix(".orbito") ? path : path + ".orbito")
            operation = .saveAsOperation
            guard !FileManager.default.fileExists(atPath: url.path) || url.standardizedFileURL == document.fileURL?.standardizedFileURL else {
                throw Refusal("EXISTS", "Something is already at \(url.path); choose another path.")
            }
        } else if let current = document.fileURL {
            url = current
            operation = .saveOperation
        } else {
            throw Refusal("NEEDS_PATH", "This project was never saved: give path, where its .orbito package goes.")
        }
        let failure: String? = await withCheckedContinuation { done in
            document.save(to: url, ofType: ProjectDocument.typeName, for: operation) { error in
                done.resume(returning: error?.localizedDescription)
            }
        }
        if let failure { throw Refusal("FAILED", "Saving failed: \(failure)") }
        return describe(model)
    }
}
