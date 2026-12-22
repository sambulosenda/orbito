import AnimatorKit
import AppKit

/// What agents change in the cut, the sound and the captions of a window's project, and Polish
/// and Save (see AgentBridge). Times are seconds of the video from its in point, except where a
/// recording's own seconds are asked for (`source`).
extension AgentBridge {
    func editMore(_ op: String, args: [String: Any], agent: String) async throws -> [String: Any]? {
        switch op {
        case "edit_timeline": return try await editTimeline(args, agent: agent)
        case "edit_devices": return try await editDevices(args, agent: agent)
        case "edit_audio": return try await editAudio(args, agent: agent)
        case "edit_captions": return try await editCaptions(args, agent: agent)
        case "polish": return try await polish(args, agent: agent)
        case "make": return try await make(args, agent: agent)
        case "board": return try await board(args, agent: agent)
        case "save": return try await save(args)
        case "export": return try await export(args)
        default: return nil
        }
    }

    // MARK: Timeline

    private func editTimeline(_ args: [String: Any], agent: String) async throws -> [String: Any] {
        let model = try window(args, change: true)
        let op = args["op"] as? String ?? "list"
        if op == "list" { return describe(model).merging(["clips": clips(model), "folds": folds(model), "lid_keys": lidKeys(model), "rows": rows(model)]) { $1 } }
        if op == "row" {
            // A timeline row: switched off (left out of the preview and export) or locked.
            let name = args["row"] as? String ?? ""
            guard let lane = TrackLane(rawValue: name) else {
                throw Refusal("BAD_REQUEST", "row is \(TrackLane.allCases.map(\.rawValue).joined(separator: ", ")).")
            }
            let on = args["on"] as? Bool
            let locked = args["locked"] as? Bool
            guard on != nil || locked != nil else { throw Refusal("BAD_REQUEST", "Give on (true or false) or locked (true).") }
            if locked == false, model.isLocked(lane) {
                // The user's lock keeps a row from changing, agents included: theirs to lift.
                throw Refusal("LOCKED", "Only the user unlocks a row: ask them to click the lock beside \(lane.title) on the timeline.")
            }
            if let on {
                guard lane.canSwitchOff else {
                    throw Refusal("BAD_REQUEST", lane == .blur ? "Blurs can't be switched off: they hide private things. Delete one instead (edit_recording)." : "The video can't be switched off.")
                }
                try unlocked(model, lane)
                if model.isOff(lane) == on {
                    _ = try await model.agentStep(on ? "Show \(lane.title)" : "Hide \(lane.title)", agent: agent, group: group(args)) {
                        model.setOff(lane, !on)
                    }
                }
            }
            // A lock is how the timeline behaves, not part of the video: no undo step (as in the app).
            if locked == true { model.setLocked(lane, true) }
            return describe(model).merging(["rows": rows(model)]) { $1 }
        }
        if op == "lid" {
            // A laptop's lid: each key eases it to an angle from its time on.
            try unlocked(model, .rotation)
            let id = (args["id"] as? String).flatMap(UUID.init(uuidString:))
            if let id {
                guard model.foldMarkers.contains(where: { $0.id == id && $0.isLid }) else {
                    throw Refusal("NOT_FOUND", "Say which lid key: id, from describe_project's lid_keys.")
                }
            }
            guard model.style.deviceSize.isLaptop, !model.style.flat, !model.style.screenOnly else {
                throw Refusal("NOT_A_LAPTOP", "Only a Realistic laptop has a lid: set_style device laptop first.")
            }
            let t0 = model.preview.trimStart
            let at = Self.number(args["time"]).map { max(0, min(t0 + $0, model.preview.duration)) }
            var degrees = Self.number(args["lid_deg"]).map { Float(min(max($0, 0), Double(DeviceFold.lidMaxDeg))) }
            if let open = Self.number(args["lid_open"]) { degrees = Float(min(max(open, 0), 1)) * DeviceFold.lidRestDeg }
            let length = Self.number(args["seconds"]).map { min(max($0, 0.1), 8) }
            if let id {
                guard at != nil || degrees != nil || length != nil else { throw Refusal("BAD_REQUEST", "Say what to change: time, lid_deg (or lid_open) or seconds.") }
                _ = try await model.agentStep("Change Lid", agent: agent, group: group(args)) {
                    guard let i = model.foldMarkers.firstIndex(where: { $0.id == id }) else { return }
                    if let at { model.foldMarkers[i].at = at }
                    if let degrees { model.foldMarkers[i].foldDeg = degrees }
                    if let length { model.foldMarkers[i].duration = length }
                    model.foldMarkers.sort { $0.at < $1.at }
                }
            } else {
                guard model.input != nil else { throw Refusal("BAD_REQUEST", "There's nothing on the timeline.") }
                guard let at, let degrees else { throw Refusal("BAD_REQUEST", "lid needs time (seconds of the video from its in point) and lid_deg (0 shut, 92 open) or lid_open (0-1); or id, to change a key that's there.") }
                _ = try await model.agentStep("Add Lid Key", agent: agent, group: group(args)) {
                    model.foldMarkers.append(DeviceFold(lidAt: at, degrees: degrees, duration: length ?? 1.2))
                    model.foldMarkers.sort { $0.at < $1.at }
                }
            }
            return describe(model).merging(["lid_keys": lidKeys(model)]) { $1 }
        }
        if op == "fold" || op == "delete_fold" {
            // A foldable's folds: each eases the phone to a pose from its time on.
            try unlocked(model, .rotation)
            let id = (args["id"] as? String).flatMap(UUID.init(uuidString:))
            if op == "delete_fold" || id != nil {
                guard let id, model.foldMarkers.contains(where: { $0.id == id }) else {
                    throw Refusal("NOT_FOUND", "Say which fold: id, from describe_project's folds.")
                }
            }
            var pose: DuoPose?
            if let name = args["pose"] as? String {
                guard let p = DuoPose.named(name) else {
                    throw Refusal("BAD_REQUEST", "pose is \(DuoPose.names.map(\.0).joined(separator: ", ")).")
                }
                pose = p
            }
            let t0 = model.preview.trimStart
            let at = Self.number(args["time"]).map { max(0, min(t0 + $0, model.preview.duration)) }
            let degrees = Self.number(args["fold_deg"]).map { Float(min(max($0, 0), 180)) }
            let length = Self.number(args["seconds"]).map { min(max($0, 0.1), 5) }
            if op == "fold", id == nil {
                guard model.input != nil else { throw Refusal("BAD_REQUEST", "There's nothing on the timeline to fold.") }
                guard let pose, let at else { throw Refusal("BAD_REQUEST", "fold needs time (seconds of the video from its in point) and pose; or id, to change a fold that's there.") }
                _ = try await model.agentStep("Add Fold", agent: agent, group: group(args)) {
                    if model.style.deviceSize != .duo { model.style.deviceSize = .duo }
                    model.foldMarkers.append(DeviceFold(at: at, pose: pose, foldDeg: degrees, duration: length ?? 0.75))
                    model.foldMarkers.sort { $0.at < $1.at }
                }
            } else if op == "fold", let id {
                guard pose != nil || at != nil || degrees != nil || length != nil else { throw Refusal("BAD_REQUEST", "Say what to change: time, pose, fold_deg or seconds.") }
                _ = try await model.agentStep("Change Fold", agent: agent, group: group(args)) {
                    guard let i = model.foldMarkers.firstIndex(where: { $0.id == id }) else { return }
                    if let at { model.foldMarkers[i].at = at }
                    if let pose, pose != model.foldMarkers[i].pose {
                        model.foldMarkers[i].pose = pose
                        model.foldMarkers[i].foldDeg = pose.defaultFoldDeg
                        // Chosen afterwards, the recording wasn't turned for it.
                        model.foldMarkers[i].turned = nil
                    }
                    if let degrees { model.foldMarkers[i].foldDeg = degrees }
                    if let length { model.foldMarkers[i].duration = length }
                    model.foldMarkers.sort { $0.at < $1.at }
                }
            } else if let id {
                _ = try await model.agentStep("Delete Fold", agent: agent, group: group(args)) { model.foldMarkers.removeAll { $0.id == id } }
            }
            return describe(model).merging(["folds": folds(model)]) { $1 }
        }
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
            guard exit != nil || entrance != nil else { throw Refusal("BAD_REQUEST", "Say exit (hold, slide, flip, tumble, drop, push, fade, dip-to-black) or entrance (none, or the same moves).") }
            _ = try await model.agentStep(exit != nil && entrance == nil ? "Ending" : entrance != nil && exit == nil ? "Entrance" : "Entrance & Ending",
                                          agent: agent, group: group(args)) {
                if let entrance { model.setEntrance(entrance) }
                if let exit { model.setExit(exit) }
                try await Task.sleep(for: .milliseconds(200))
            }
            return describe(model).merging(["exit": model.exitMove.map { k in TransitionKind.names.first { $0.1 == k }?.0 ?? "" } ?? "hold"]) { $1 }
        }
        if op == "split_all" {
            guard let at = Self.number(args["time"]) else { throw Refusal("BAD_REQUEST", "time is needed (seconds of the video from its in point)") }
            let t = model.preview.trimStart + at
            guard model.canSplitAllTracks(at: t) else { throw Refusal("BAD_REQUEST", "No clip on any track is under \(at) s (away from its ends).") }
            _ = try await model.agentStep("Split All Tracks", agent: agent, group: group(args)) { await model.splitAllTracks(at: t) }
            return describe(model).merging(["clips": clips(model)]) { $1 }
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
            if e.segments[i].isGap {
                e.deleteGap(segment: i)
                name = "Delete Gap"
            } else if (args["gap"] as? Bool) == true {
                guard e.deleteLeavingGap(segment: i) else {
                    throw Refusal("BAD_REQUEST", "No gap to leave: it's the only clip or the last one (delete it without gap).")
                }
                name = "Delete Clip"
            } else {
                guard e.clipCount > 1 else { throw Refusal("BAD_REQUEST", "That's the only clip: delete_range takes a part of it.") }
                e.delete(segment: i)
                name = "Ripple Delete"
            }
        case "close_gaps":
            guard e.closeGaps() else { throw Refusal("BAD_REQUEST", "There are no gaps on the video track.") }
            name = "Close Gaps"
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
            throw Refusal("BAD_REQUEST", "op is split, delete_range, delete_clip, close_gaps, keep, speed, freeze, slip, roll, trim, ending, snap_to_beat, fold, delete_fold, lid, row or list")
        }
        let edited = e
        _ = try await model.agentStep(name, agent: agent, group: group(args)) { await model.applyEdits(edited) }
        return describe(model).merging(["clips": clips(model)]) { $1 }
    }

    /// Every row of the timeline: whether it plays and whether the user locked it.
    func rows(_ model: AppModel) -> [[String: Any]] {
        TrackLane.allCases.map { lane in
            var d: [String: Any] = ["row": lane.rawValue, "locked": model.isLocked(lane)]
            if lane.canSwitchOff { d["on"] = !model.isOff(lane) }
            return d
        }
    }

    /// The clips as they play: where each is in the video and what part of the recording it shows.
    private func clips(_ model: AppModel) -> [[String: Any]] {
        let e = model.workingEdits, t0 = model.preview.trimStart, content = max(0.1, model.preview.trimEnd - t0)
        return zip(e.segments, e.starts).compactMap { seg, start in
            let a = start - t0, b = a + seg.duration
            guard b > 0, a < content else { return nil }
            var c: [String: Any] = ["id": seg.id.uuidString, "start": a, "end": b, "source_start": seg.sourceStart, "source_end": seg.sourceEnd]
            if abs(seg.speed - 1) > 1e-4 { c["speed"] = seg.speed }
            if seg.isGap { c["gap"] = true; c.removeValue(forKey: "source_start"); c.removeValue(forKey: "source_end") }
            else if seg.freeze { c["freeze"] = seg.hold }
            return c
        }
    }

    /// A foldable's folds, in video seconds from the in point.
    private func lidKeys(_ model: AppModel) -> [[String: Any]] {
        let t0 = model.preview.trimStart
        return model.foldMarkers.filter(\.isLid).map { m in
            ["id": m.id.uuidString, "time": m.at - t0, "lid_deg": Double(m.foldDeg), "seconds": m.duration]
        }
    }

    private func folds(_ model: AppModel) -> [[String: Any]] {
        let t0 = model.preview.trimStart
        return model.foldMarkers.filter { !$0.isLid }.map { m in
            ["id": m.id.uuidString, "time": m.at - t0, "pose": DuoPose.names.first { $0.1 == m.pose }?.0 ?? "open",
             "fold_deg": Double(m.foldDeg), "seconds": m.duration]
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
        // Every line, numbered from 1 in time order, in seconds of the video from its in point.
        func lines() -> [[String: Any]] {
            model.captions.cues.sorted { $0.start < $1.start }.enumerated().map { i, c in
                ["index": i + 1, "id": c.id.uuidString, "start": c.start - t0, "end": c.end - t0, "text": c.text]
            }
        }
        if op == "list" {
            return describe(model).merging(["captions": ["on": model.captions.enabled, "words_per_line": model.captions.style.maxWordsPerCue, "lines": lines()]]) { $1 }
        }
        try unlocked(model, .captions)
        let content = max(0.1, model.preview.trimEnd - t0)
        /// The line `index` (1-based, as list numbers them) or `id` names.
        func line() throws -> UUID {
            let sorted = model.captions.cues.sorted { $0.start < $1.start }
            if let name = args["id"] as? String {
                guard let c = sorted.first(where: { $0.id.uuidString == name }) else { throw Refusal("NOT_FOUND", "No caption line has id \(name): list gives them.") }
                return c.id
            }
            guard let n = Self.number(args["index"]).map({ Int($0) }), n >= 1, n <= sorted.count else {
                throw Refusal("NOT_FOUND", sorted.isEmpty ? "There are no captions yet." : "index is a line number from list, 1 to \(sorted.count).")
            }
            return sorted[n - 1].id
        }
        var showLines = false
        switch op {
        case "edit":
            // One line: its words, and when it shows (its words' timings go with it).
            let id = try line()
            guard var cue = model.captions.cues.first(where: { $0.id == id }) else { throw Refusal("NOT_FOUND", "That line is gone.") }
            let start = Self.number(args["start"]).map { min(max(0, $0), content) + t0 } ?? cue.start
            let end = Self.number(args["end"]).map { min(max(0, $0), content + 1) + t0 } ?? (cue.end + start - cue.start)
            guard end >= start + 0.1 else { throw Refusal("BAD_REQUEST", "A caption line shows for at least 0.1 s: end after start.") }
            if start != cue.start || end != cue.end { cue.retime(start: start, end: end) }
            if let text = args["text"] as? String {
                let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !words.isEmpty else { throw Refusal("BAD_REQUEST", "text is empty: delete the line instead.") }
                if words != cue.text { cue.setText(words) }
            }
            let edited = cue
            _ = try await model.agentStep("Caption Change", agent: agent, group: group(args)) {
                if let i = model.captions.cues.firstIndex(where: { $0.id == id }) { model.captions.cues[i] = edited }
                model.captions.cues.sort { $0.start < $1.start }
            }
            showLines = true
        case "delete":
            let id = try line()
            _ = try await model.agentStep("Delete Caption", agent: agent, group: group(args)) {
                model.captions.cues.removeAll { $0.id == id }
            }
            showLines = true
        case "lines":
            // Every line given, in place of the captions there were.
            guard let raw = args["lines"] as? [[String: Any]], !raw.isEmpty else {
                throw Refusal("BAD_REQUEST", "lines is every line: [{\"text\": …, \"start\": seconds, \"end\": seconds}, …], in seconds of the video.")
            }
            let cues = try raw.map { d -> CaptionCue in
                guard let text = (d["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty,
                      let a = Self.number(d["start"]), let b = Self.number(d["end"]), b >= a + 0.1 else {
                    throw Refusal("BAD_REQUEST", "Each line has text, start and end (seconds, end at least 0.1 s after start).")
                }
                var c = CaptionCue(start: min(max(0, a), content) + t0, end: min(max(0, b), content + 1) + t0, text: text)
                c.setText(text)
                return c
            }
            _ = try await model.agentStep("Add Captions", agent: agent, group: group(args)) {
                model.captions.cues = cues.sorted { $0.start < $1.start }
                model.captions.enabled = true
            }
            showLines = true
        case "density":
            // The same words split into lines again: punchy (3 words) to full sentences.
            guard let n = Self.number(args["words_per_line"]).map({ Int($0.rounded()) }) else {
                throw Refusal("BAD_REQUEST", "words_per_line is needed: the most words to a line, 1-12 (3 punchy, 5 the default, 8+ full sentences).")
            }
            guard !model.captions.cues.isEmpty else { throw Refusal("NOT_FOUND", "There are no captions to split: transcribe first.") }
            let words = min(12, max(1, n))
            let cues = CaptionSRT.regroup(model.captions.cues, maxWords: words)
            _ = try await model.agentStep("Caption Lines", agent: agent, group: group(args)) {
                model.captions.cues = cues
                model.captions.style.maxWordsPerCue = words
            }
            showLines = true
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
            let name = (args["preset"] as? String) ?? ""
            let saved = model.presets.captionLooks ?? []
            let builtIn = CaptionPreset(rawValue: name)
                ?? CaptionPreset.allCases.first { $0.title.caseInsensitiveCompare(name) == .orderedSame }
            let mine = saved.first { $0.id == name || $0.name.caseInsensitiveCompare(name) == .orderedSame }
            guard builtIn != nil || mine != nil else {
                let ids = CaptionPreset.allCases.map(\.rawValue) + saved.map { "\($0.name) (\($0.id))" }
                throw Refusal("NOT_FOUND", "preset is one of \(ids.joined(separator: ", "))")
            }
            _ = try await model.agentStep("Caption Style", agent: agent, group: group(args)) {
                if let builtIn { builtIn.apply(to: &model.captions.style) } else if let mine { model.captions.style.takeLook(mine.style) }
            }
        case "on", "off":
            _ = try await model.agentStep(op == "on" ? "Show Captions" : "Hide Captions", agent: agent, group: group(args)) {
                model.captions.enabled = op == "on"
            }
        case "clear":
            _ = try await model.agentStep("Delete Captions", agent: agent, group: group(args)) { model.captions.cues = [] }
        default:
            throw Refusal("BAD_REQUEST", "op is transcribe, set_srt, lines, edit, delete, density, style, on, off, clear or list")
        }
        var caps: [String: Any] = ["on": model.captions.enabled, "cues": model.captions.cues.count]
        if showLines { caps["lines"] = lines() }
        return describe(model).merging(["captions": caps]) { $1 }
    }

    // MARK: Polish and save

    private func polish(_ args: [String: Any], agent: String) async throws -> [String: Any] {
        let model = try window(args, change: true)
        var ran = false
        _ = try await model.agentStep("Polish Whole Video", agent: agent, group: group(args)) { ran = await model.polishNow() }
        guard ran else { throw Refusal("BUSY", "Bezelcut is still looking at the recording (or polishing already): try again in a moment.") }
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
        guard !model.detectingTaps, !model.polishing else { throw Refusal("BUSY", "Bezelcut is still looking at the recording (or polishing): try again in a moment.") }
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
        // The end card's icon: a picture file, or cut from the recording (as set_style takes them).
        var logo: URL?
        if let path = args["logo"] as? String, !path.isEmpty {
            guard FileManager.default.fileExists(atPath: path) else { throw Refusal("NOT_FOUND", "No picture at \(path).") }
            logo = URL(fileURLWithPath: path)
        } else if let spec = args["logo_from_recording"] {
            logo = try await logoFromRecording(spec, model: model)
        }
        var made = MadeVideo()
        _ = try await model.agentStep("Make It for Me", agent: agent, group: group(args)) {
            made = try await model.makeVideo(for: destination, headline: args["headline"] as? String,
                                             appName: args["app_name"] as? String, music: music, folder: folder,
                                             button: args["button"] as? String, logo: logo)
        }
        return describe(model).merging([
            "did": made.summary,
            "exported": made.files.map(\.path),
            "notes": made.notes,
            "left_to_check": made.left.map { ["kind": $0.kind.rawValue, "start": $0.start, "end": $0.end, "message": $0.message] },
        ]) { $1 }
    }

    /// A storyboard in one step (apply_board): the shots' stretches of the recording, in order,
    /// as the cut (at their speeds); each framed as it asks by the director, who moves, turns and
    /// lands it (on the music's beat) and pulls back where it would hide a title or graze the
    /// frame's edge; and its words as titles, clear of the device. Everything is resolved before
    /// anything changes, so a shot it can't frame changes nothing.
    private func board(_ args: [String: Any], agent: String) async throws -> [String: Any] {
        let model = try window(args, change: true)
        try unlocked(model, .video)
        try unlocked(model, .camera)
        guard let raw = args["shots"] as? [[String: Any]], (1...40).contains(raw.count) else {
            throw Refusal("BAD_REQUEST", "shots is a list of 1-40 shots, in the order they play: {from, to, frame, words, speed}.")
        }
        let length = model.sourceDuration
        struct Shot { var from: Double; var to: Double; var speed: Double; var words: String? }
        var shots: [Shot] = []
        for (i, s) in raw.enumerated() {
            guard let from = Self.number(s["from"]), let to = Self.number(s["to"]), from >= 0, to <= length + 0.01, to - from >= 0.3 else {
                throw Refusal("BAD_REQUEST", String(format: "Shot %d: from and to are seconds of the recording (0 to %.2f), at least 0.3 s apart.", i + 1, length))
            }
            let speed = Self.number(s["speed"]) ?? 1
            guard (0.25...4).contains(speed) else { throw Refusal("BAD_REQUEST", "Shot \(i + 1): speed is 0.25 to 4 (1 is as recorded).") }
            let words = (s["words"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            shots.append(Shot(from: from, to: min(to, length), speed: speed, words: words?.isEmpty == false ? words : nil))
        }
        if shots.contains(where: { $0.words != nil }) { try unlocked(model, .titles) }
        if model.tapTargets.count < model.touches.tracks.count { await model.findTapTargets() }

        // What each shot frames, in recording seconds.
        var plan: [PlannedBeat] = []
        var framed: [String] = []
        var hints: [Int: String] = [:]
        for (i, s) in shots.enumerated() {
            let taps = model.touches.tracks.filter { $0.begin >= s.from && $0.begin < s.to }.sorted { $0.begin < $1.begin }
            func target(_ tap: TouchTrack) -> TapTarget? {
                model.tapTargets.first { abs($0.sourceTime - tap.begin) < 0.25 }
            }
            let lead = s.from + min(0.4, (s.to - s.from) / 3)
            // What happens in it, as the director would frame it on its own: each tap (on its
            // control), else where the screen changes.
            func happening(first only: Bool) -> [PlannedBeat] {
                var out: [PlannedBeat] = []
                for tap in taps where !tap.isDrag || out.isEmpty {
                    if let last = out.last, tap.begin - last.at < 1.4 { continue }
                    let p = tap.points.first.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) }
                    out.append(PlannedBeat(from: s.from, to: s.to, at: tap.begin, target: tap.isDrag ? nil : target(tap)?.rect, point: p, result: !only))
                    if only { break }
                }
                if out.isEmpty, let a = model.activities.first(where: { $0.start >= s.from && $0.start < s.to && $0.rect.count == 4 }) {
                    let r = CGRect(x: CGFloat(a.rect[0]), y: CGFloat(a.rect[1]), width: CGFloat(a.rect[2]), height: CGFloat(a.rect[3]))
                    out.append(PlannedBeat(from: s.from, to: s.to, at: a.start, target: r.width > 0.15 && r.height > 0.08 ? r : nil,
                                           point: CGPoint(x: r.midX, y: r.midY)))
                }
                return out
            }
            let frame = raw[i]["frame"]
            if let name = frame as? String, name == "wide" {
                plan.append(PlannedBeat(from: s.from, to: s.to, at: lead, wide: true))
                framed.append("wide")
                // Seconds of the whole phone, small, while things are tapped on it: said, not changed.
                let run = shots.indices.filter { j in j <= i && (raw[j]["frame"] as? String) == "wide" && (j...i).allSatisfy { (raw[$0]["frame"] as? String) == "wide" } }
                let length = run.reduce(0.0) { $0 + (shots[$1].to - shots[$1].from) / shots[$1].speed }
                if !taps.isEmpty, length >= 3 {
                    let names = taps.compactMap { target($0)?.text }.prefix(2).map { "“\($0)”" }.joined(separator: ", ")
                    hints[i] = "\(taps.count == 1 ? "A tap" : "\(taps.count) taps")\(names.isEmpty ? "" : " (\(names))") in \(String(format: "%.0f", length)) s of wide shots: what's tapped is small and the camera doesn't move. frame \"auto\" closes in on each tap and pulls back to show what it did."
                }
            } else if let name = frame as? String, name == "close" {
                let found = happening(first: true)
                plan += found.isEmpty ? [PlannedBeat(from: s.from, to: s.to, at: lead, point: CGPoint(x: 0.5, y: 0.45))] : found
                framed.append(found.first.flatMap { b in taps.first { $0.begin == b.at }.flatMap(target)?.text.map { "close on “\($0)”" } }
                              ?? (found.isEmpty ? "close on the middle of the screen" : "close on what happens"))
            } else if let spec = frame as? [String: Any], let words = spec["control"] as? String {
                let wanted = words.lowercased()
                if let tap = taps.first(where: { target($0)?.text?.lowercased().contains(wanted) == true }), let t = target(tap) {
                    plan.append(PlannedBeat(from: s.from, to: s.to, at: tap.begin, target: t.rect, point: t.point))
                    framed.append("close on “\(t.text ?? words)”, tapped")
                } else {
                    // Not tapped: wherever those words are on screen in the shot (found by the MCP
                    // server, which reads text accurately: `found`).
                    let found = (spec["found"] as? [NSNumber]).flatMap { a in
                        a.count == 4 ? CGRect(x: a[0].doubleValue, y: a[1].doubleValue, width: a[2].doubleValue, height: a[3].doubleValue) : nil
                    }
                    guard let r = found else {
                        let tapped = taps.compactMap { target($0)?.text }
                        throw Refusal("NOT_FOUND", "Shot \(i + 1): “\(words)” isn't on the screen in that stretch"
                                      + (tapped.isEmpty ? "." : ". Tapped there: \(tapped.map { "“\($0)”" }.joined(separator: ", ")).")
                                      + " analyze_recording lists each screen's words.")
                    }
                    plan.append(PlannedBeat(from: s.from, to: s.to, at: lead, target: r, point: CGPoint(x: r.midX, y: r.midY)))
                    framed.append("close on “\(words)”")
                }
            } else if let spec = frame as? [String: Any], let a = spec["area"] as? [NSNumber], a.count == 4 {
                let r = CGRect(x: a[0].doubleValue, y: a[1].doubleValue, width: a[2].doubleValue, height: a[3].doubleValue)
                guard r.minX >= -0.001, r.minY >= -0.001, r.maxX <= 1.001, r.maxY <= 1.001, r.width >= 0.05, r.height >= 0.03 else {
                    throw Refusal("BAD_REQUEST", "Shot \(i + 1): area is [x, y, width, height], 0...1 of the screen from its top left.")
                }
                let at = taps.first?.begin ?? lead
                plan.append(PlannedBeat(from: s.from, to: s.to, at: at, target: r, point: CGPoint(x: r.midX, y: r.midY), area: true))
                framed.append("close on the area")
            } else if frame == nil || (frame as? String) == "auto" {
                let found = happening(first: false)
                plan += found.isEmpty ? [PlannedBeat(from: s.from, to: s.to, at: lead, wide: true)] : found
                let names = found.compactMap { b in taps.first { $0.begin == b.at }.flatMap(target)?.text }
                framed.append(found.isEmpty ? "wide (nothing happens to close in on)"
                              : names.isEmpty ? "close on what happens" : "close on " + names.map { "“\($0)”" }.joined(separator: ", then "))
            } else {
                throw Refusal("BAD_REQUEST", "Shot \(i + 1): frame is \"auto\", \"wide\", \"close\", {\"control\": \"words on screen\"} or {\"area\": [x, y, w, h]}.")
            }
        }

        // A tall video of a phone ends on the app (as Make It for Me ends a reel): its name, the
        // board's first words and where to get it, when the name is given or the brand kit has one.
        let named = ((args["app_name"] as? String) ?? model.brandKit.name).trimmingCharacters(in: .whitespacesAndNewlines)
        let cardName = !named.isEmpty && model.aspect == .portrait && !model.recordingIsWide && !model.isLocked(.titles) ? named : nil

        // The cut, the words, the camera, then the words placed clear of the device as it now moves.
        let made = shots
        let finalPlan = plan
        // A shot's words stay beside the device, never over its screen, even where the shot is
        // framed close: the director pulls the camera back while they're up rather than cover the
        // part of the app the close-up is there to show.
        let close = shots.indices.map { i in plan.contains { $0.from == shots[i].from && $0.to == shots[i].to && !$0.wide } }
        _ = try await model.agentStep("Storyboard", agent: agent, group: group(args)) {
            var e = model.workingEdits
            e.segments = made.map { EditSegment(sourceStart: $0.from, sourceEnd: $0.to) }
            for (i, s) in made.enumerated() where abs(s.speed - 1) > 1e-3 { e.setSpeed(s.speed, segment: i) }
            await model.applyEdits(e)
            model.preview.setTrim(start: 0, end: model.preview.duration)
            let starts = model.workingEdits.starts, segs = model.workingEdits.segments
            if made.contains(where: { $0.words != nil }) {
                let style = model.titles.first { !$0.isPicture } ?? Title()
                var added: [Title] = []
                for (i, s) in made.enumerated() {
                    guard let words = s.words, i < starts.count else { continue }
                    let a = starts[i], b = a + segs[i].duration
                    // The same words over shots in a row: one title across them.
                    if i > 0, made[i - 1].words == words, var last = added.popLast() {
                        last.duration = max(Review.readingTime(words), b - 0.15 - last.start)
                        added.append(last)
                        continue
                    }
                    var t = style
                    t.id = UUID()
                    t.text = words
                    t.start = a + 0.15
                    t.duration = max(Review.readingTime(words), b - a - 0.3)
                    // Over a close shot, in front with a backing of its own: behind the device (a
                    // tall template's headline) the close-up hides it, and the director then pulls
                    // the shot back wide to show it, so the board framed close played wide.
                    if close[i], t.depth == .back {
                        t.depth = .front
                        if !Review.carriesItsOwnContrast(t) {
                            let light = 0.3 * t.color.r + 0.59 * t.color.g + 0.11 * t.color.b > 0.5
                            t.background = .pill
                            t.backgroundColor = light ? Rgb(r: 0.07, g: 0.07, b: 0.09) : Rgb(r: 1, g: 1, b: 1)
                            t.shadow = false
                        }
                    }
                    added.append(t)
                }
                // With the device to one side of a wide frame, the words go on the other side (as a
                // template puts its headline), not centred above it.
                let side = model.style.deviceX
                if model.aspect.isWide(custom: model.customSize), abs(side) > 0.05 {
                    added = added.map { t in
                        guard t.background == .none else { return t } // the template's own backing: where it put it
                        return Template.beside(t, deviceOnRight: side > 0, wide: model.deviceIsWide)
                    }
                }
                model.titles = model.titles.filter(\.isPicture) + added
                model.selectedTitle = nil
                model.editingTitle = nil
            }
            if let name = cardName {
                // An end card already made (its line and length set with edit_cards) keeps them:
                // a board made again after it reset both.
                let had = model.cards.outro && model.cards.outroStyle == .endCard ? model.cards : nil
                let line = had.map(\.outroLine).flatMap { $0.isEmpty ? nil : $0 } ?? made.first { $0.words != nil }?.words ?? ""
                model.endOnCard(name: name, line: line)
                if let had { model.cards.outroDuration = had.outroDuration }
            }
            model.applyDirector(plan: finalPlan)
            if !model.isLocked(.titles), !model.offLanes.contains(.titles) {
                let content = max(0.1, model.preview.trimEnd - model.preview.trimStart)
                model.titles = Review.fixTitles(model.titles, aspect: model.aspect, content: content, device: model.deviceSamples()).titles
            }
        }
        let left = await model.fullReview()
        let starts = model.workingEdits.starts, segs = model.workingEdits.segments
        // A recording too small to close in on sharply: the director keeps every shot wide. Said,
        // so the board isn't read as framed close when it plays wide.
        let wideOnly = !model.directorClosesIn
        let small = "wide: the recording is \(Int(model.preview.videoSize.width)) px across, too few to close in without blurring"
        let list: [[String: Any]] = shots.indices.map { i in
            var d: [String: Any] = ["shot": i + 1, "framed": wideOnly && close[i] ? small : framed[i]]
            if i < starts.count { d["start"] = starts[i] - model.preview.trimStart; d["end"] = starts[i] + segs[i].duration - model.preview.trimStart }
            if let w = shots[i].words { d["words"] = w }
            if let h = hints[i] { d["hint"] = h }
            return d
        }
        let ending = cardName.map { "It ends on \($0)'s end card." }
            ?? (model.aspect == .portrait && !model.recordingIsWide && !model.cards.outro ? "No ending yet: pass app_name for an end card (the app's name, your first words, where to get it)." : nil)
        return describe(model).merging([
            "ending": ending as Any? ?? NSNull(),
            "shots": list,
            "clips": clips(model),
            "left_to_check": left.map { ["kind": $0.kind.rawValue, "start": $0.start, "end": $0.end, "message": $0.message] },
            "close_ups": wideOnly && close.contains(true)
                ? "None: the recording is \(Int(model.preview.videoSize.width)) px across, so every shot plays wide. A recording at the Mac's full (Retina) size closes in; a zoom added with edit_camera magnifies the recording's pixels." as Any
                : NSNull(),
            "note": "The camera is the director's, made from your board, and is made again from it when the shape or template changes. polish_project keeps it, holds the ending, lines it up with the music and makes the titles readable; it also cuts stretches inside your shots where nothing happens.",
        ]) { $1 }
    }

    /// The video written to a file, as Share would write it (the licence's mark included).
    private func export(_ args: [String: Any]) async throws -> [String: Any] {
        let model = try window(args)
        // A preview: quick (1080p, 30 fps, H.264) for the user to watch, by default in a folder of its own.
        let preview = args["preview"] as? Bool ?? false
        var path = args["path"] as? String
        if preview, path == nil {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Bezelcut Previews", isDirectory: true)
            let name = ((describe(model)["name"] as? String) ?? "Bezelcut").replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            path = folder.appendingPathComponent("\(name) preview.mp4").path
        }
        guard let path, path.hasPrefix("/") else {
            throw Refusal("BAD_REQUEST", "path is needed: an absolute path ending in .mp4, .mov, .gif or .png.")
        }
        let url = URL(fileURLWithPath: path)
        let ext = url.pathExtension.lowercased()
        guard ["mp4", "m4v", "mov", "gif", "png"].contains(ext) else { throw Refusal("BAD_REQUEST", "The file ends in .mp4, .mov (ProRes 4444, keeps transparency), .gif or .png (one frame).") }
        if preview, ext != "mp4" { throw Refusal("BAD_REQUEST", "A preview is an .mp4.") }
        if FileManager.default.fileExists(atPath: url.path), args["replace"] as? Bool != true, !(preview && args["path"] == nil) {
            throw Refusal("EXISTS", "Something is already at \(url.path): pass replace true to write over it, or choose another path.")
        }
        // Part of the video: start and end in seconds of the video from its in point (an intro
        // card plays before 0, an end card after the video).
        let timing = model.preview.cardTiming
        var window: ClosedRange<Double>?
        if args["start"] != nil || args["end"] != nil {
            guard ext != "png" else { throw Refusal("BAD_REQUEST", "A .png is one frame: give time, not start and end.") }
            let a = min(max(Self.number(args["start"]) ?? -timing.lead, -timing.lead), timing.total - timing.lead)
            let b = min(max(Self.number(args["end"]) ?? timing.total - timing.lead, -timing.lead), timing.total - timing.lead)
            guard b - a >= 0.1 else { throw Refusal("BAD_REQUEST", "end comes at least 0.1 s after start (seconds of the video from its in point).") }
            window = (a + timing.lead)...(b + timing.lead)
        }
        var shape: OutputAspect?
        if let a = args["aspect"] as? String {
            guard let s = OutputAspect(rawValue: a) else { throw Refusal("BAD_REQUEST", "aspect is one of \(OutputAspect.allCases.map(\.rawValue).joined(separator: ", "))") }
            shape = s
        }
        var customSize: CustomExportSize?
        if args["width"] != nil || args["height"] != nil {
            guard let w = Self.number(args["width"]).map(Int.init), let h = Self.number(args["height"]).map(Int.init) else {
                throw Refusal("BAD_REQUEST", "Give both width and height (320-3840 px) for a custom export size.")
            }
            customSize = CustomExportSize(width: w, height: h)
            shape = .custom
        }
        var quality: OutputPreset?
        if let q = args["quality"] as? String {
            guard let p = OutputPreset(rawValue: q) else { throw Refusal("BAD_REQUEST", "quality is 1080p, 1440p or 4k.") }
            quality = p
        }
        var codec: OutputCodec?
        if let c = args["codec"] as? String {
            guard c == "h264" || c == "hevc" else { throw Refusal("BAD_REQUEST", "codec is h264 or hevc (a .mov is ProRes 4444).") }
            guard ext == "mp4" || ext == "m4v" else { throw Refusal("BAD_REQUEST", "codec is for an .mp4: a .mov is always ProRes 4444.") }
            codec = OutputCodec(rawValue: c)
        }
        var cap: Int?
        if let mbps = Self.number(args["max_mbps"]) {
            guard mbps >= 0.5, mbps <= 200 else { throw Refusal("BAD_REQUEST", "max_mbps is 0.5-200 megabits a second (about 4-8 for a 1080p web hero, 10-16 for 4K).") }
            cap = Int(mbps * 1_000_000)
        }
        let fps = Self.number(args["fps"]).map { Int($0) }
        let still = Self.number(args["time"])
        let lead = model.preview.cardTiming.lead
        let gifWidth = Self.number(args["gif_width"]).map { Int($0) }
        if window != nil, (shape ?? model.aspect).isAppStore {
            throw Refusal("BAD_REQUEST", "An App Store preview is the whole video (15-30 s): cut it with edit_timeline rather than exporting part of it.")
        }
        let stats: ExportStats
        do {
            stats = try await model.agentExport(to: url) { o in
                o.window = window
                if preview { o.preset = .hd1080; o.fps = 30; o.codec = .h264; o.tenBit = false }
                if let shape { o.aspect = shape }
                if let customSize { o.customSize = customSize }
                if let quality { o.preset = quality }
                if let fps, [24, 25, 30, 50, 60].contains(fps) { o.fps = fps }
                if ext == "mov" { o.codec = .prores4444 } else if o.codec == .prores4444 { o.codec = .hevc }
                if let codec { o.codec = codec }
                o.maxBitrate = cap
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
        var r = describe(model).merging([
            "exported": url.path, "bytes": bytes, "frames": stats.frames, "seconds": stats.outputSeconds,
            "took": stats.wallSeconds, "watermarked": Licence.shared.marksExports,
        ]) { $1 }
        if let window { r["range"] = [window.lowerBound - timing.lead, window.upperBound - timing.lead] }
        if preview { r["preview"] = true }
        return r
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
