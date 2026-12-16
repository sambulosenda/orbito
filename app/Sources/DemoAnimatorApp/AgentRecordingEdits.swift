import AnimatorKit
import Foundation

/// What agents change on the recording itself (see AgentBridge): blurred areas, the crop, the
/// touches drawn on it (taps, swipes, pinches added to footage recorded without them) and how
/// touches look. Times are seconds of the video from its in point; positions fractions of the
/// recording, 0...1 from its top left (before any crop).
extension AgentBridge {
    func editRecording(_ args: [String: Any], agent: String) async throws -> [String: Any] {
        let model = try window(args, change: true)
        guard model.input != nil else { throw Refusal("NO_VIDEO", "This window has no recording open yet.") }
        let op = args["op"] as? String ?? "list"
        switch op {
        case "list":
            return describe(model).merging(recordingState(model)) { $1 }

        case "blur_add":
            try unlocked(model, .blur)
            let rect = try area(args)
            var c = Censor(rect: rect, start: 0, end: 0, label: (args["label"] as? String).map { String($0.prefix(20)) } ?? "Area",
                           wholeVideo: true)
            try timeSpan(args, model, into: &c)
            let made = c
            _ = try await model.agentStep("Blur an Area", agent: agent, group: group(args)) { model.censors.append(made) }
            return describe(model).merging(["blur": Self.blur(made, model)]) { $1 }

        case "blur_set":
            try unlocked(model, .blur)
            let ids = try targets(args, in: model.censors.map(\.id))
            var changed = model.censors
            for i in changed.indices where ids.contains(changed[i].id) {
                if args["area"] != nil { changed[i].rect = try area(args) }
                try timeSpan(args, model, into: &changed[i])
            }
            _ = try await model.agentStep("Blur Change", agent: agent, group: group(args)) { model.censors = changed }
            return describe(model).merging(["blurs": model.censors.map { Self.blur($0, model) }]) { $1 }

        case "blur_delete":
            try unlocked(model, .blur)
            let ids = try targets(args, in: model.censors.map(\.id))
            _ = try await model.agentStep("Delete Blur", agent: agent, group: group(args)) {
                model.censors.removeAll { ids.contains($0.id) }
            }
            return describe(model).merging(["blurs": model.censors.map { Self.blur($0, model) }]) { $1 }

        case "blur_find":
            // The same scan as Find Private Info: replaces what an earlier scan found, keeps areas
            // blurred by hand.
            try unlocked(model, .blur)
            guard let footage = model.footage else { throw Refusal("NO_VIDEO", "This window has no recording open yet.") }
            let found = try await PrivacyScan.scan(footage).map { c in
                var c = c
                c.rect = CropSettings.turn(c.rect, by: model.crop.turns)
                return c
            }
            _ = try await model.agentStep("Blur Private Info", agent: agent, group: group(args)) {
                model.censors.removeAll { $0.label != "Area" }
                model.censors += found
            }
            return describe(model).merging([
                "blurs": model.censors.map { Self.blur($0, model) },
                "note": found.isEmpty
                    ? "No emails, phone numbers, card or bank numbers or keys found. Names, addresses and passwords aren't looked for: blur_add them."
                    : "Blurred \(found.count). Names, addresses and passwords aren't looked for: blur_add them.",
            ]) { $1 }

        case "crop":
            try unlocked(model, .video)
            var crop = model.crop
            if args["reset"] as? Bool == true {
                crop = CropSettings()
            } else if args["area"] != nil {
                let r = try area(args)
                guard r[2] >= 0.1, r[3] >= 0.1 else { throw Refusal("BAD_REQUEST", "Keep at least a tenth of the recording each way.") }
                crop.left = r[0]; crop.top = r[1]
                crop.right = max(0, 1 - r[0] - r[2]); crop.bottom = max(0, 1 - r[1] - r[3])
            } else {
                var any = false
                for (key, path) in [("top", \CropSettings.top), ("bottom", \.bottom), ("left", \.left), ("right", \.right)] as [(String, WritableKeyPath<CropSettings, Float>)] {
                    if let v = Self.number(args[key]) { crop[keyPath: path] = Float(min(max(v, 0), 0.45)); any = true }
                }
                if let turn = args["rotate"] {
                    guard let deg = Self.number(turn), [0.0, 90, 180, 270].contains(deg) else {
                        throw Refusal("BAD_REQUEST", "rotate is 0, 90, 180 or 270 (degrees clockwise).")
                    }
                    let turns = UInt32(Int(deg) / 90)
                    // Edges not given turn with the picture.
                    if !["top", "bottom", "left", "right"].contains(where: { args[$0] != nil }) {
                        let r = CropSettings.turn(crop.rect, by: (turns + 4 - crop.turns) % 4)
                        crop.left = r[0]; crop.top = r[1]; crop.right = max(0, 1 - r[0] - r[2]); crop.bottom = max(0, 1 - r[1] - r[3])
                    }
                    crop.turns = turns
                    any = true
                }
                guard any else { throw Refusal("BAD_REQUEST", "Say what to keep: area [x, y, w, h], or top/bottom/left/right to trim; rotate to turn it; or reset.") }
            }
            let made = crop
            let turned = made.turns != model.crop.turns
            _ = try await model.agentStep(turned ? "Rotate Recording" : made.isNone ? "Reset Crop" : "Crop", agent: agent, group: group(args)) {
                model.setCrop(made)
            }
            return describe(model).merging(["crop": Self.crop(model.crop)]) { $1 }

        case "tap", "swipe", "pinch":
            try unlocked(model, .taps)
            let content = max(0.1, model.preview.trimEnd - model.preview.trimStart)
            guard let t = Self.number(args["time"]), (0...content).contains(t) else {
                throw Refusal("BAD_REQUEST", "time is needed: when it happens, 0-\(Int(content.rounded(.up))) seconds of the video.")
            }
            guard let x = Self.number(args["x"]), let y = Self.number(args["y"]), (0...1).contains(x), (0...1).contains(y) else {
                throw Refusal("BAD_REQUEST", "x and y are needed: where on the recorded screen, 0-1 from its top left.")
            }
            let defaultLength = op == "tap" ? 0.12 : op == "swipe" ? 0.35 : 0.6
            let length = min(max(Self.number(args["duration"]) ?? defaultLength, 0.05), 3)
            let start = source(model, at: t)
            let end = max(start + 0.05, source(model, at: t + length))
            let tracks: [TouchTrack]
            switch op {
            case "tap":
                tracks = [Self.path(from: (x, y), to: (x, y), start: start, end: end)]
            case "swipe":
                guard let tx = Self.number(args["to_x"]), let ty = Self.number(args["to_y"]) else {
                    throw Refusal("BAD_REQUEST", "A swipe needs to_x and to_y: where the finger lifts.")
                }
                tracks = [Self.path(from: (x, y), to: (min(max(tx, 0), 1), min(max(ty, 0), 1)), start: start, end: end)]
            default:
                // Two fingers along a diagonal, as far apart on screen one way as the other.
                let out = (args["direction"] as? String ?? "out") != "in"
                let size = model.preview.videoSize
                let aspect = size.height > 0 ? Double(size.width / size.height) : 0.5
                let (near, far) = (0.05, 0.2)
                let (a, b) = out ? (near, far) : (far, near)
                func finger(_ sign: Double) -> TouchTrack {
                    let dx = sign * 0.7, dy = sign * 0.7 * aspect
                    return Self.path(from: (x + dx * a, y + dy * a), to: (x + dx * b, y + dy * b), start: start, end: end)
                }
                tracks = [finger(1), finger(-1)]
            }
            var set = model.touches
            set.tracks += tracks
            set.tracks.sort { $0.begin < $1.begin }
            if set.source == .none { set.source = .manual }
            let made = set
            let name = op == "tap" ? "Add Tap" : op == "swipe" ? "Add Swipe" : "Add Pinch"
            _ = try await model.agentStep(name, agent: agent, group: group(args)) { model.setTouches(made) }
            var r = describe(model).merging(["touches": touches(model)]) { $1 }
            if model.style.rippleSize == 0 { r["note"] = "Touches aren't drawn while tap_style size is 0: set a size to show them." }
            return r

        case "delete_touches":
            try unlocked(model, .taps)
            let all = model.touches.tracks.count
            guard let indices = (args["indices"] as? [Any])?.compactMap({ Self.number($0).flatMap { abs($0) < 1e6 ? Int($0) : nil } }), !indices.isEmpty else {
                throw Refusal("BAD_REQUEST", "indices is needed: which touches, by index from list.")
            }
            guard indices.allSatisfy({ (0..<all).contains($0) }) else {
                throw Refusal("NOT_FOUND", "There are \(all) touches (indices 0-\(max(0, all - 1))): list shows them.")
            }
            _ = try await model.agentStep(indices.count == 1 ? "Delete Tap" : "Delete Taps", agent: agent, group: group(args)) {
                model.removeTaps(at: indices, step: false)
            }
            return describe(model).merging(["touches": touches(model)]) { $1 }

        case "tap_style":
            try unlocked(model, .taps)
            var style = model.style
            var any = false
            if let s = args["shape"] as? String {
                guard let i = ["ripple", "dot", "ring"].firstIndex(of: s) else { throw Refusal("BAD_REQUEST", "shape is ripple, dot or ring.") }
                style.rippleShape = UInt32(i); any = true
            }
            if let v = Self.number(args["size"]) { style.rippleSize = Float(min(max(v, 0), 1)); any = true }
            if let v = Self.number(args["opacity"]) { style.rippleOpacity = Float(min(max(v, 0.05), 1)); any = true }
            if let c = args["color"] as? String {
                if c == "auto" { style.rippleAutoColor = true } else { style.rippleColor = try Self.rgb(c); style.rippleAutoColor = false }
                any = true
            }
            if let h = args["hide_recorded"] as? Bool { style.hideIndicators = h; any = true }
            if let p = Self.number(args["pointer_scale"]) {
                guard model.touches.pointer != nil else {
                    throw Refusal("NO_POINTER", "This recording has no pointer path: only a Mac window recorded in Bezelcut has one.")
                }
                let scale = Float(min(max(p, 0), 3))
                _ = try await model.agentStep("Pointer Size", agent: agent, group: group(args)) { model.setPointerScale(scale) }
            }
            guard any || args["pointer_scale"] != nil else {
                throw Refusal("BAD_REQUEST", "Say what to change: shape, size (0 hides them), opacity, color (#RRGGBB or auto), hide_recorded or pointer_scale.")
            }
            if any {
                let made = style
                _ = try await model.agentStep("Tap Style", agent: agent, group: group(args)) { model.style = made }
            }
            return describe(model).merging(["tap_style": Self.tapStyle(model)]) { $1 }

        default:
            throw Refusal("BAD_REQUEST", "op is blur_add, blur_set, blur_delete, blur_find, crop, tap, swipe, pinch, delete_touches, tap_style or list.")
        }
    }

    // MARK: Helpers

    private func recordingState(_ model: AppModel) -> [String: Any] {
        ["blurs": model.censors.map { Self.blur($0, model) }, "crop": Self.crop(model.crop),
         "touches": touches(model), "tap_style": Self.tapStyle(model),
         "note": "Positions are fractions of the recording (before any crop), 0-1 from its top left; times seconds of the video."]
    }

    /// Recording seconds at `t` seconds of the video.
    private func source(_ model: AppModel, at t: Double) -> Double {
        let at = t + model.preview.trimStart
        return model.edits?.sourceTime(at: at) ?? at
    }

    /// Seconds of the video at recording seconds `s` (nil where it was cut out).
    private func video(_ model: AppModel, ofSource s: Double) -> Double? {
        model.editedTime(ofSource: s).map { $0 - model.preview.trimStart }
    }

    private func area(_ args: [String: Any]) throws -> [Float] {
        guard let a = (args["area"] as? [Any])?.compactMap({ Self.number($0) }), a.count == 4,
              a.allSatisfy({ $0.isFinite }), a[2] > 0.005, a[3] > 0.005 else {
            throw Refusal("BAD_REQUEST", "area is [x, y, w, h], fractions of the recording from its top left.")
        }
        let x = min(max(a[0], 0), 1), y = min(max(a[1], 0), 1)
        return [x, y, min(a[2], 1 - x), min(a[3], 1 - y)].map(Float.init)
    }

    /// A blur's times: time and end (seconds of the video), or whole_video.
    private func timeSpan(_ args: [String: Any], _ model: AppModel, into c: inout Censor) throws {
        if args["whole_video"] as? Bool == true { c.wholeVideo = true; return }
        let t = Self.number(args["time"]), end = Self.number(args["end"])
        guard t != nil || end != nil else { return }
        let from = t ?? video(model, ofSource: c.start) ?? 0
        let to = end ?? from + (Self.number(args["duration"]) ?? 3)
        guard to > from else { throw Refusal("BAD_REQUEST", "end has to come after time.") }
        c.wholeVideo = false
        c.start = source(model, at: from)
        c.end = max(c.start + 0.05, source(model, at: to))
    }

    private func touches(_ model: AppModel) -> [[String: Any]] {
        let tracks = model.touches.tracks
        return tracks.enumerated().map { i, tr in
            let a = tr.points.first, b = tr.points.last
            let moved = hypot(Double((b?.x ?? 0) - (a?.x ?? 0)), Double((b?.y ?? 0) - (a?.y ?? 0))) > 0.01
            let together = tracks.indices.contains { j in j != i && tracks[j].begin < tr.end && tracks[j].end > tr.begin }
            var d: [String: Any] = ["index": i, "kind": together ? "two_fingers" : moved ? "swipe" : "tap",
                                    "x": Self.r(a?.x), "y": Self.r(a?.y), "duration": Self.r(tr.end - tr.begin)]
            if let at = video(model, ofSource: tr.begin) { d["time"] = Self.r(at) } else { d["cut_out"] = true }
            if moved { d["to_x"] = Self.r(b?.x); d["to_y"] = Self.r(b?.y) }
            return d
        }
    }

    static func blur(_ c: Censor, _ model: AppModel) -> [String: Any] {
        var d: [String: Any] = ["id": c.id.uuidString, "label": c.label, "area": c.rect.map { r($0) }]
        if c.wholeVideo {
            d["whole_video"] = true
        } else {
            let t0 = model.preview.trimStart
            if let a = model.editedTime(ofSource: c.start) { d["time"] = r(a - t0) }
            if let b = model.editedTime(ofSource: c.end) { d["end"] = r(b - t0) }
        }
        return d
    }

    static func crop(_ c: CropSettings) -> [String: Any] {
        let k = c.rect
        return ["area": k.map { r($0) }, "rotate": Int(c.turns) * 90, "cropped": !c.isNone]
    }

    static func tapStyle(_ model: AppModel) -> [String: Any] {
        let s = model.style
        var d: [String: Any] = ["shape": ["ripple", "dot", "ring"][Int(min(s.rippleShape, 2))], "size": r(s.rippleSize),
                                "opacity": r(s.rippleOpacity), "hide_recorded": s.hideIndicators,
                                "color": s.rippleAutoColor ? "auto" : String(format: "#%02X%02X%02X", Int(s.rippleColor.r * 255), Int(s.rippleColor.g * 255), Int(s.rippleColor.b * 255))]
        if let p = model.touches.pointer { d["pointer_scale"] = r(p.scale) }
        return d
    }

    /// A finger from `a` to `b` over recording seconds start...end, eased, 60 points a second.
    static func path(from a: (Double, Double), to b: (Double, Double), start: Double, end: Double) -> TouchTrack {
        let n = max(2, Int(min(max(end - start, 0), 10) * 60))
        let points = (0...n).map { i -> TouchPoint in
            let u = Double(i) / Double(n)
            let e = u * u * (3 - 2 * u)
            return TouchPoint(t: Float(start + (end - start) * u),
                              x: Float(min(max(a.0 + (b.0 - a.0) * e, 0), 1)), y: Float(min(max(a.1 + (b.1 - a.1) * e, 0), 1)))
        }
        return TouchTrack(points: points)
    }

    private static func r(_ v: Float?) -> Double { r(Double(v ?? 0)) }
    private static func r(_ v: Float) -> Double { r(Double(v)) }
    private static func r(_ v: Double) -> Double { (v * 1000).rounded() / 1000 }
}
