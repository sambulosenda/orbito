import AnimatorKit
import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

/// What agents change in a window's project (see AgentBridge): titles, camera moves and the look.
/// Each call is one undo step named for the agent, made through the same model the window edits.
/// Times are seconds of the video from its in point; positions and sizes fractions of the frame.
extension AgentBridge {
    func edit(_ op: String, args: [String: Any], agent: String) async throws -> [String: Any]? {
        switch op {
        case "edit_title": return try await editTitle(args, agent: agent)
        case "edit_callout": return try await editCallout(args, agent: agent)
        case "edit_camera": return try await editCamera(args, agent: agent)
        case "set_style": return try await setStyle(args, agent: agent)
        case "edit_recording": return try await editRecording(args, agent: agent)
        default: return try await editMore(op, args: args, agent: agent)
        }
    }

    // MARK: Titles

    private func editTitle(_ args: [String: Any], agent: String) async throws -> [String: Any] {
        let model = try window(args, change: true)
        let op = args["op"] as? String ?? "list"
        if op == "list" { return describe(model).merging(["titles": model.titles.map(Self.title)]) { $1 } }
        if op == "presets" {
            return ["presets": model.allTextPresets.map(Self.preset),
                    "note": "A preset sets font, size, weight, colours, outline, shadow, background and animation; never the words, place, timing or layer. Apply one with op set and preset (or add with preset); match_style copies one title's look onto others."]
        }
        try unlocked(model, .titles)
        let content = max(0.1, model.preview.trimEnd - model.preview.trimStart)
        var touched: UUID?
        var note: String?
        let name: String
        switch op {
        case "add":
            var t: Title
            if let path = args["picture"] as? String {
                let url = URL(fileURLWithPath: path)
                guard FileManager.default.fileExists(atPath: url.path) else { throw Refusal("NOT_FOUND", "No picture at \(path).") }
                t = Title.picture(url)
                name = "Add Picture"
            } else {
                guard let text = args["text"] as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw Refusal("BAD_REQUEST", "add needs text (or picture: a path)")
                }
                t = Title()
                t.text = text
                // Where the app puts a new headline: above the device.
                t.y = model.aspect == .landscape ? 0.09 : 0.1
                name = "Add Title"
            }
            t.start = min(max(0, Self.number(args["time"]) ?? 0), max(0, content - 0.3))
            t.duration = min(3, max(0.3, content - t.start))
            try apply(args, to: &t, content: content)
            let made = t
            touched = made.id
            let firstHeadline = !made.isPicture && !model.titles.contains { !$0.isPicture }
            _ = try await model.agentStep(name, agent: agent, group: group(args)) {
                // As the app does for the first headline: room above the device for it.
                if firstHeadline, model.style.deviceScale > 0.64, args["keep_device_size"] as? Bool != true {
                    model.style.deviceScale = 0.64
                    note = "The device was made smaller (64%) to leave room above it, as Bezelcut does for a first headline; pass keep_device_size to keep its size."
                }
                model.titles.append(made)
            }
        case "set":
            let ids = args["all"] as? Bool == true ? model.titles.filter { !$0.isPicture }.map(\.id)
                : try targets(args, in: model.titles.map(\.id))
            name = ids.count == 1 && model.titles.first(where: { $0.id == ids[0] })?.isPicture == true ? "Picture Change" : "Title Change"
            var changed = model.titles
            for i in changed.indices where ids.contains(changed[i].id) { try apply(args, to: &changed[i], content: content) }
            touched = ids.count == 1 ? ids[0] : nil
            _ = try await model.agentStep(name, agent: agent, group: group(args)) { model.titles = changed }
        case "match_style":
            guard let from = (args["from_id"] as? String).flatMap(UUID.init(uuidString:)),
                  let source = model.titles.first(where: { $0.id == from }), !source.isPicture else {
                throw Refusal("BAD_REQUEST", "match_style needs from_id: a title with words, from list.")
            }
            let words = model.titles.filter { !$0.isPicture && $0.id != from }.map(\.id)
            let ids = args["all"] as? Bool == true ? words : try targets(args, in: words)
            name = "Match Title Style"
            let style = TitleStyle(source)
            _ = try await model.agentStep(name, agent: agent, group: group(args)) {
                for i in model.titles.indices where ids.contains(model.titles[i].id) { style.apply(to: &model.titles[i], keepLayer: true) }
            }
        case "delete":
            let ids = try targets(args, in: model.titles.map(\.id))
            name = ids.count == 1 ? "Delete Title" : "Delete \(ids.count) Titles"
            _ = try await model.agentStep(name, agent: agent, group: group(args)) { model.titles.removeAll { ids.contains($0.id) } }
        default:
            throw Refusal("BAD_REQUEST", "op is add, set, match_style, delete, list or presets")
        }
        var r = describe(model)
        if let touched, let t = model.titles.first(where: { $0.id == touched }) { r["title"] = Self.title(t) }
        if let note { r["note"] = note }
        return r
    }

    /// The title's settings named in `args`, onto `t`. A preset goes first, so settings named
    /// with it change the preset's look.
    private func apply(_ args: [String: Any], to t: inout Title, content: Double) throws {
        if let key = args["preset"] as? String, !t.isPicture {
            let all = TextPreset.builtIn + (AppWide.shared.presets.texts ?? [])
            let k = key.lowercased()
            guard let preset = all.first(where: { $0.id == k || $0.name.lowercased() == k || $0.id == TextPreset.slug(key) }) else {
                throw Refusal("NOT_FOUND", "No text preset \(key). edit_title op presets lists them: \(all.map(\.id).joined(separator: ", ")).")
            }
            preset.style.apply(to: &t, keepLayer: true)
        }
        if let text = args["text"] as? String, !t.isPicture { t.text = text }
        if let start = Self.number(args["start"] ?? args["time"]) {
            t.start = min(max(0, start), max(0, content - 0.3))
            t.duration = min(t.duration, max(0.3, content - t.start))
        }
        if let d = Self.number(args["duration"]) { t.duration = d }
        if let end = Self.number(args["end"]) { t.duration = end - t.start }
        guard t.duration >= 0.3 else { throw Refusal("BAD_REQUEST", "A title shows for at least 0.3 s.") }
        t.duration = min(t.duration, max(0.3, content - t.start))
        if let x = Self.number(args["x"]) { t.x = Float(min(max(x, 0), 1)) }
        if let y = Self.number(args["y"]) { t.y = Float(min(max(y, 0), 1)) }
        if let size = Self.number(args["size"]) { t.size = Float(min(max(size, 0.01), 0.5)) }
        if let points = Self.number(args["font_size"]) { t.size = Float(min(max(points / 1080, 0.01), 0.5)) }
        if let font = args["font"] as? String {
            // The system's own faces (New York, SF Pro Rounded, SF Mono) aren't listed as
            // families, but the renderer draws them by name.
            guard NSFontManager.shared.availableFontFamilies.contains(font) || TitleRenderer.fontChoices.contains(font) else {
                throw Refusal("BAD_REQUEST", "No font family “\(font)” on this Mac. The system's: SF Pro, SF Pro Rounded, New York, SF Mono.")
            }
            t.font = font
        }
        if let w = args["weight"] as? String {
            guard let weight = TitleWeight(rawValue: w) else { throw Refusal("BAD_REQUEST", "weight is one of \(TitleWeight.allCases.map(\.rawValue).joined(separator: ", "))") }
            t.weight = weight
        }
        if let a = args["align"] as? String {
            guard let align = TitleAlign(rawValue: a) else { throw Refusal("BAD_REQUEST", "align is left, center or right") }
            t.align = align
        }
        if let italic = args["italic"] as? Bool { t.italic = italic }
        if let c = args["color"] as? String { t.color = try Self.rgb(c) }
        if let c = args["gradient_color"] as? String {
            if c == "none" { t.gradient = false } else { t.gradient = true; t.color2 = try Self.rgb(c) }
        }
        if let a = Self.number(args["gradient_angle"]) { t.gradientAngle = Float(a) }
        if let u = args["uppercase"] as? Bool { t.uppercase = u }
        if let v = Self.number(args["tracking"]) { t.tracking = Float(v) }
        if let v = Self.number(args["line_height"]) { t.lineHeight = Float(v) }
        if let b = args["backing"] as? String {
            guard let backing = TitleBackground(rawValue: b) else { throw Refusal("BAD_REQUEST", "backing is none, pill, box or lines") }
            t.background = backing
        }
        if let c = args["backing_color"] as? String { t.backgroundColor = try Self.rgb(c) }
        if let c = args["backing_gradient_color"] as? String {
            if c == "none" { t.backgroundGradient = false } else { t.backgroundGradient = true; t.backgroundColor2 = try Self.rgb(c) }
        }
        if let a = Self.number(args["backing_gradient_angle"]) { t.backgroundGradientAngle = Float(a) }
        if let v = Self.number(args["backing_opacity"]) { t.backgroundOpacity = Float(v) }
        if let v = Self.number(args["backing_corner"]) { t.backgroundCorner = Float(v) }
        if let v = Self.number(args["backing_border"]) { t.backgroundBorder = Float(v) }
        if let c = args["backing_border_color"] as? String { t.backgroundBorderColor = try Self.rgb(c) }
        if let s = args["outline"] as? Bool { t.stroke = s }
        if let c = args["outline_color"] as? String { t.strokeColor = try Self.rgb(c) }
        if let s = args["shadow"] as? Bool { t.shadow = s }
        if let r = Self.number(args["rotation"]) { t.rotation = Float(r) }
        if let l = args["layer"] as? String {
            guard let depth = LayerDepth.named(l == "3d" ? "scene" : l) else { throw Refusal("BAD_REQUEST", "layer is front, back or 3d") }
            t.depth = depth
        }
        for (key, keyPath) in [("animation_in", \Title.animIn), ("animation_out", \Title.animOut)] {
            if let n = args[key] as? String {
                guard let anim = TextAnim.named(n) else {
                    throw Refusal("BAD_REQUEST", "\(key) is one of \(TextAnim.names.map(\.0).joined(separator: ", "))")
                }
                t[keyPath: keyPath] = anim
            }
        }
        t.clampNumbers()
    }

    static func preset(_ p: TextPreset) -> [String: Any] {
        let s = p.style
        var d: [String: Any] = ["id": p.id, "name": p.name, "group": p.group.rawValue, "font": s.font, "weight": s.weight.rawValue,
                                "size": s.size, "color": s.color.hexString, "backing": s.background.rawValue,
                                "animation_in": "\(s.animIn)", "animation_out": "\(s.animOut)", "yours": p.group == .yours]
        if !p.summary.isEmpty { d["summary"] = p.summary }
        if s.gradient == true, let c2 = s.color2 { d["gradient_color"] = c2.hexString }
        return d
    }

    static func title(_ t: Title) -> [String: Any] {
        var d: [String: Any] = ["id": t.id.uuidString, "start": t.start, "end": t.start + t.duration,
                                "x": Double(t.x), "y": Double(t.y), "size": Double(t.size),
                                "layer": LayerDepth.names.first { $0.1 == t.depth }?.0 == "scene" ? "3d" : LayerDepth.names.first { $0.1 == t.depth }?.0 ?? "front",
                                "animation_in": TextAnim.names.first { $0.1 == t.animIn }?.0 ?? "",
                                "animation_out": TextAnim.names.first { $0.1 == t.animOut }?.0 ?? "",
                                "backing": t.background.rawValue, "font": t.font, "weight": t.weight.rawValue]
        if t.isPicture { d["picture"] = t.image?.path } else { d["text"] = t.text }
        return d
    }

    // MARK: Camera

    private func editCamera(_ args: [String: Any], agent: String) async throws -> [String: Any] {
        let model = try window(args, change: true)
        let op = args["op"] as? String ?? "list"
        if op == "list" { return describe(model).merging(["camera_moves": model.shots.map { Self.move($0, model) }]) { $1 } }
        let content = max(0.1, model.preview.trimEnd - model.preview.trimStart)
        var touched: UUID?
        var waited: String?
        switch op {
        case "add" where (args["kind"] as? String ?? (args["keys"] != nil ? "custom" : "zoom")) == "custom":
            // A custom move: keyframes in timeline seconds, on the camera or a device.
            var s = CameraShot(kind: .keyframes, start: 0, duration: 1)
            s.keys = []
            if args["target"] as? String == "device" {
                try unlocked(model, .device)
                s.target = .device
                s.deviceTrack = try Self.movedTrack(args, model)
            } else {
                try unlocked(model, .camera)
            }
            guard let raw = args["keys"] as? [[String: Any]], raw.count >= 2 else {
                throw Refusal("BAD_REQUEST", "A custom move needs keys: two or more [{\"time\": seconds, values…}], e.g. [{\"time\": 2, \"yaw\": 0}, {\"time\": 4, \"yaw\": 20, \"zoom\": 1.4}].")
            }
            try Self.place(raw, in: &s, replace: true, content: content)
            try Self.applyCustom(args, to: &s)
            let made = s
            touched = made.id
            _ = try await model.agentStep(made.isDevice ? "Add \(model.deviceMoveTitle(made))" : "Add Custom Move", agent: agent, group: group(args)) {
                model.shots.append(made)
            }
        case "add":
            try unlocked(model, .camera)
            let kindName = args["kind"] as? String ?? "zoom"
            guard let kind = CameraMoveKind.named(kindName), kind != .keyframes else {
                throw Refusal("BAD_REQUEST", "kind is zoom, orbit, push-in, pull-back, sweep or custom")
            }
            var s = CameraShot(kind: kind, start: min(max(0, Self.number(args["time"]) ?? 0), max(0, content - 0.5)))
            s.duration = min(3, max(0.5, content - s.start))
            try apply(args, to: &s, content: content)
            if kind == .zoomToArea, args["area"] == nil, args["target_x"] == nil {
                throw Refusal("BAD_REQUEST", "A zoom needs where: area [x, y, w, h] or target_x, target_y (fractions of the recorded screen, from its top left; taps from describe_project are good targets).")
            }
            if model.tapTargets.count < model.touches.tracks.count { await model.findTapTargets() }
            waited = Self.waitForPointer(&s, model)
            let made = s
            touched = made.id
            _ = try await model.agentStep(kind == .zoomToArea ? "Add Zoom" : "Add Camera Move", agent: agent, group: group(args)) {
                model.shots.append(made)
            }
        case "set":
            let ids = try targets(args, in: model.shots.map(\.id))
            var changed = model.shots
            for i in changed.indices where ids.contains(changed[i].id) {
                try unlocked(model, changed[i].isDevice ? .device : .camera)
                if args["custom"] as? Bool == true, changed[i].kind != .keyframes {
                    // A preset as keyframes of the same shape, to change from there.
                    guard changed[i].canEditAsKeyframes else {
                        throw Refusal("BAD_REQUEST", "A zoom frames an area of the screen, which keyframes don't describe: delete it and add a custom move instead.")
                    }
                    changed[i] = changed[i].asKeyframes()
                }
                if changed[i].kind == .keyframes {
                    try Self.editCustom(args, &changed[i], content: content)
                } else {
                    for key in Self.customOnly where args[key] != nil {
                        throw Refusal("BAD_REQUEST", "\(key) is for a custom move, and this one is a preset (\(CameraMoveKind.names.first { $0.1 == changed[i].kind }?.0 ?? "zoom")). Pass custom: true to turn it into keyframes first.")
                    }
                    try apply(args, to: &changed[i], content: content)
                    if let w = Self.waitForPointer(&changed[i], model) { waited = w }
                }
            }
            touched = ids.count == 1 ? ids[0] : nil
            _ = try await model.agentStep("Camera Move Change", agent: agent, group: group(args)) { model.shots = changed }
        case "delete":
            let ids = try targets(args, in: model.shots.map(\.id))
            for s in model.shots where ids.contains(s.id) { try unlocked(model, s.isDevice ? .device : .camera) }
            _ = try await model.agentStep(ids.count == 1 ? "Delete Camera Move" : "Delete \(ids.count) Camera Moves", agent: agent, group: group(args)) {
                model.shots.removeAll { ids.contains($0.id) }
            }
        case "direct":
            try unlocked(model, .camera)
            // Bezelcut's director: one move that follows every tap, in place of the camera moves.
            // What each tap is on, read first (as a video's first pass does): without it a tap on
            // a blank canvas is framed like any other, ahead of the pointer.
            if model.tapTargets.count < model.touches.tracks.count { await model.findTapTargets() }
            var directed = false
            _ = try await model.agentStep("Direct Camera", agent: agent, group: group(args)) { directed = model.applyDirector() }
            guard directed else { throw Refusal("NOTHING_TO_DIRECT", "There are no taps to direct the camera to.") }
        default:
            throw Refusal("BAD_REQUEST", "op is add, set, delete, direct or list")
        }
        var r = describe(model)
        if let touched, let s = model.shots.first(where: { $0.id == touched }) { r["camera_move"] = Self.move(s, model) }
        if let waited { r["note"] = waited }
        return r
    }

    // MARK: Custom moves

    /// Arguments only a custom move takes.
    static let customOnly = ["keys", "replace", "shift", "easing", "curve", "blend_in", "blend_out"]

    /// A value of a custom move's keyframe, by the name agents use for it. A device move reads
    /// the same values as the device's pose, so some go by other names there.
    private static func channel(_ name: String, device: Bool) -> CameraChannel? {
        switch name {
        case "yaw": return .yaw
        case "pitch": return .pitch
        case "roll": return .roll
        case "zoom": return .zoom
        case "pan_x": return .panX
        case "pan_y": return .panY
        case "scale": return device ? .zoom : nil
        case "x": return device ? .panX : nil
        case "y": return device ? .panY : nil
        case "depth": return device ? .lens : nil
        case "lens": return device ? nil : .lens
        case "focus": return device ? nil : .focus
        case "blur": return device ? nil : .blur
        default: return nil
        }
    }

    private static func channelName(_ c: CameraChannel, device: Bool) -> String {
        switch c {
        case .zoom: return device ? "scale" : "zoom"
        case .panX: return device ? "x" : "pan_x"
        case .panY: return device ? "y" : "pan_y"
        case .lens: return device ? "depth" : "lens"
        default: return "\(c)"
        }
    }

    /// An agent's value as stored, kept within what the engine draws well. A device's depth is
    /// stored as a lens (`50 * e^depth`), as its inspector does.
    private static func stored(_ c: CameraChannel, _ v: Double, device: Bool) -> Float {
        let v = Float(v)
        switch c {
        case .yaw, .roll: return min(max(v, device ? -720 : -180), device ? 720 : 180)
        case .pitch: return min(max(v, device ? -180 : -89), device ? 180 : 89)
        case .zoom: return device ? min(max(v, 0.1), 5) : min(max(v, 0.2), 10)
        case .panX, .panY: return min(max(v, -3), 3)
        case .lens: return device ? 50 * exp(min(max(v, -4), 2)) : min(max(v, 10), 300)
        case .focus: return min(max(v, -2), 2)
        case .blur: return min(max(v, 0), 1)
        }
    }

    private static func shown(_ c: CameraChannel, _ v: Float, device: Bool) -> Double {
        c == .lens && device ? Double(log(max(v, 1e-3) / 50)) : Double(v)
    }

    private static let easings: [(String, CameraEasing)] = [
        ("linear", .linear), ("ease", .ease), ("ease-in", .easeIn), ("ease-out", .easeOut),
        ("ease-in-out", .easeInOut), ("smooth", .smooth), ("spring", .spring), ("custom", .custom),
    ]

    /// An easing named in `d` (`easing`, or `curve` for a cubic bezier), if any.
    private static func easing(_ d: [String: Any]) throws -> (CameraEasing, [Float]?)? {
        if let raw = d["curve"] {
            guard let a = raw as? [Any], a.count == 4 else {
                throw Refusal("BAD_REQUEST", "curve is [x1, y1, x2, y2], a cubic bezier as in CSS cubic-bezier (x in 0-1).")
            }
            let v = try a.map { n -> Float in
                guard let x = number(n) else { throw Refusal("BAD_REQUEST", "curve's four numbers must be finite.") }
                return Float(x)
            }
            return (.custom, [min(max(v[0], 0), 1), min(max(v[1], -2), 3), min(max(v[2], 0), 1), min(max(v[3], -2), 3)])
        }
        guard let name = d["easing"] as? String else { return nil }
        guard let e = easings.first(where: { $0.0 == name })?.1, e != .custom else {
            throw Refusal("BAD_REQUEST", "easing is linear, ease, ease-in, ease-out, ease-in-out, smooth or spring (or give curve [x1, y1, x2, y2]).")
        }
        return (e, nil)
    }

    /// The extra device a device move moves (`device`: one of its clips' ids), or nil for Device 1.
    static func movedTrack(_ args: [String: Any], _ model: AppModel) throws -> UUID? {
        guard let name = args["device"] as? String else { return nil }
        guard let id = UUID(uuidString: name), let t = model.extraTracks.first(where: { $0.id == id }) else {
            throw Refusal("NOT_FOUND", "device is one of a device's clip ids, from edit_devices list (leave it out for Device 1).")
        }
        guard !t.isFaceCam else { throw Refusal("BAD_REQUEST", "A face cam doesn't turn: give a device's clip id.") }
        guard !model.isLocked(deviceTrack: t.id) else {
            throw Refusal("LOCKED", "\(model.trackTitle(t)) is locked. The user can unlock it beside its name on the timeline.")
        }
        return t.id
    }

    /// Puts keyframes given in timeline seconds into a custom move: each sets the values it names
    /// (the others pass through it, as in the keyframe editor). Merged into the move's keyframes,
    /// a key within a frame of an existing one (or naming one by `from_time`) changes that one;
    /// `replace` starts again from these. The move then spans its first key to its last.
    static func place(_ raw: [[String: Any]], in s: inout CameraShot, replace: Bool, content: Double) throws {
        let device = s.isDevice
        let frame = 1.0 / 60
        var timed: [(t: Double, key: CameraKeyframe)] = replace ? [] : s.keys.map { (s.start + $0.at * s.duration, $0) }
        let allowed = CameraChannel.allCases.filter { !device || CameraChannel.device.contains($0) }.map { channelName($0, device: device) }
        for d in raw {
            guard let t = number(d["time"]) else {
                throw Refusal("BAD_REQUEST", "Each key needs time: seconds of the video from its in point.")
            }
            let time = min(max(0, t), content)
            var named: [(CameraChannel, Float)] = []
            for (k, v) in d where !["time", "from_time", "easing", "curve"].contains(k) {
                guard let c = channel(k, device: device) else {
                    throw Refusal("BAD_REQUEST", "A \(device ? "device" : "camera") move's key takes time, \(allowed.joined(separator: ", ")), easing or curve; not \(k).")
                }
                guard let x = number(v) else { throw Refusal("BAD_REQUEST", "\(k) must be a finite number.") }
                named.append((c, stored(c, x, device: device)))
            }
            let ease = try easing(d)
            var i: Int?
            if let from = number(d["from_time"]) {
                guard let j = timed.indices.min(by: { abs(timed[$0].t - from) < abs(timed[$1].t - from) }),
                      abs(timed[j].t - from) <= frame else {
                    throw Refusal("NOT_FOUND", String(format: "No key at %.2f s to move: list gives the keys' times.", from))
                }
                timed[j].t = time
                i = j
            } else if let j = timed.indices.first(where: { abs(timed[$0].t - time) <= frame }) {
                i = j
            }
            guard !named.isEmpty || i != nil else {
                throw Refusal("BAD_REQUEST", String(format: "The key at %.2f s sets nothing: give it values (%@).", time, allowed.joined(separator: ", ")))
            }
            if i == nil {
                var k = CameraKeyframe(at: 0)
                k.keyed = 0
                timed.append((time, k))
                i = timed.count - 1
            }
            for (c, v) in named {
                timed[i!].key[keyPath: c.keyPath] = v
                timed[i!].key.keyed |= c.bit
            }
            if let (e, curve) = ease {
                timed[i!].key.easing = e
                if let curve { timed[i!].key.curve = curve }
            }
        }
        guard let lo = timed.map(\.t).min(), let hi = timed.map(\.t).max(), hi - lo >= 0.2 else {
            throw Refusal("BAD_REQUEST", "A custom move's keys span at least 0.2 s: give two or more at different times.")
        }
        s.start = lo
        s.duration = hi - lo
        s.keys = timed.sorted { $0.t < $1.t }.map { var k = $0.key; k.at = ($0.t - lo) / (hi - lo); return k }
        s.settle()
    }

    /// A custom move's own settings: the easing of every key (when the keys don't give theirs),
    /// holding the last pose, and how long it takes to come from rest and go back.
    static func applyCustom(_ args: [String: Any], to s: inout CameraShot) throws {
        if let (e, curve) = try easing(args) {
            for i in s.keys.indices {
                s.keys[i].easing = e
                if let curve { s.keys[i].curve = curve }
            }
        }
        if let hold = args["hold"] as? Bool { s.hold = hold }
        if let b = number(args["blend_in"]) { s.blend = min(max(b, 0), 5) }
        if let b = number(args["blend_out"]) { s.blendOut = min(max(b, 0), 5) }
    }

    /// set on a custom move: keys merged (or replaced), every key shifted by `shift`, moved
    /// (`start`), stretched (`duration` or `end`, from its first key), and its own settings.
    static func editCustom(_ args: [String: Any], _ s: inout CameraShot, content: Double) throws {
        if let raw = args["keys"] {
            guard let keys = raw as? [[String: Any]], !keys.isEmpty else {
                throw Refusal("BAD_REQUEST", "keys is a list of keys: [{\"time\": seconds, values…}].")
            }
            let replace = args["replace"] as? Bool ?? false
            if replace, keys.count < 2 { throw Refusal("BAD_REQUEST", "With replace, give two or more keys.") }
            try place(keys, in: &s, replace: replace, content: content)
        }
        if let shift = args["shift"] {
            guard let d = shift as? [String: Any], !d.isEmpty else {
                throw Refusal("BAD_REQUEST", "shift is the amounts to add to every key, by value: {\"yaw\": 10, \"pan_x\": 0.1}.")
            }
            for (k, v) in d {
                guard let c = channel(k, device: s.isDevice) else { throw Refusal("BAD_REQUEST", "shift can't move \(k) on this move.") }
                guard let x = number(v) else { throw Refusal("BAD_REQUEST", "shift's \(k) must be a finite number.") }
                for i in s.keys.indices where s.keys[i].sets(c) {
                    let now = shown(c, s.keys[i][keyPath: c.keyPath], device: s.isDevice)
                    s.keys[i][keyPath: c.keyPath] = stored(c, now + x, device: s.isDevice)
                }
            }
            s.settle()
        }
        if let start = number(args["start"] ?? args["time"]) { s.start = min(max(0, start), max(0, content - 0.2)) }
        if let d = number(args["duration"]) { s.duration = d }
        if let end = number(args["end"]) { s.duration = end - s.start }
        guard s.duration >= 0.2 else { throw Refusal("BAD_REQUEST", "A custom move lasts at least 0.2 s.") }
        s.duration = min(s.duration, max(0.2, content - s.start))
        try applyCustom(args, to: &s)
    }

    /// A zoom onto a tap with nothing round it beforehand starts as the pointer gets there (it
    /// would open on an empty patch of screen): moved, keeping its end, and said.
    private static func waitForPointer(_ s: inout CameraShot, _ model: AppModel) -> String? {
        guard let start = model.pointerReadyStart(s) else { return nil }
        let end = s.start + s.duration
        let was = s.start
        s.start = start
        s.duration = max(0.5, end - start)
        return String(format: "The zoom starts at %.2f s, not %.2f s: before then its area is empty (nothing has come into it yet).", start, was)
    }

    private func apply(_ args: [String: Any], to s: inout CameraShot, content: Double) throws {
        if let start = Self.number(args["start"] ?? args["time"]) { s.start = min(max(0, start), max(0, content - 0.5)) }
        if let d = Self.number(args["duration"]) { s.duration = d }
        if let end = Self.number(args["end"]) { s.duration = end - s.start }
        guard s.duration >= 0.5 else { throw Refusal("BAD_REQUEST", "A camera move lasts at least 0.5 s.") }
        s.duration = min(s.duration, max(0.5, content - s.start))
        if let amount = Self.number(args["amount"]) { s.amount = Float(min(max(amount, 0), 1)) }
        if let hold = args["hold"] as? Bool { s.hold = hold }
        if let area = args["area"] as? [NSNumber], area.count == 4 {
            let a = area.map { min(max($0.floatValue, 0), 1) }
            guard a[2] > 0.02, a[3] > 0.02 else { throw Refusal("BAD_REQUEST", "area is [x, y, w, h] with w and h above 0.02") }
            s.rect = [a[0], a[1], min(a[2], 1 - a[0]), min(a[3], 1 - a[1])]
        } else if let x = Self.number(args["target_x"]), let y = Self.number(args["target_y"]) {
            // An area round the point, as wide as the zoom's size (a fraction of the screen's width).
            let w = Float(min(max(Self.number(args["size"]) ?? 0.5, 0.1), 1)), h = w * 0.6
            s.rect = [min(max(Float(x) - w / 2, 0), 1 - w), min(max(Float(y) - h / 2, 0), 1 - h), w, h]
        }
    }

    static func move(_ s: CameraShot, _ model: AppModel? = nil) -> [String: Any] {
        var d: [String: Any] = ["id": s.id.uuidString, "kind": CameraMoveKind.names.first { $0.1 == s.kind }?.0 ?? "",
                                "on": s.isDevice ? "device" : "camera", "start": s.start, "end": s.start + s.duration]
        if s.kind != .keyframes { d["amount"] = Double(s.amount) }
        if s.kind == .zoomToArea { d["area"] = s.rect.map(Double.init) }
        if s.hold { d["hold"] = true }
        if s.isDevice {
            if let id = s.deviceTrack {
                d["device"] = id.uuidString
                if let model, let t = model.extraTracks.first(where: { $0.id == id }) { d["device_name"] = model.trackTitle(t) }
            } else {
                d["device_name"] = "Device 1"
            }
        }
        if s.kind == .keyframes {
            // Each key in timeline seconds with the values it sets (the others pass through it).
            let channels = CameraChannel.allCases.filter { !s.isDevice || CameraChannel.device.contains($0) }
            d["keys"] = s.keys.sorted { $0.at < $1.at }.map { k -> [String: Any] in
                var kd: [String: Any] = ["time": s.start + k.at * s.duration]
                for c in channels where k.sets(c) {
                    kd[channelName(c, device: s.isDevice)] = (shown(c, k[keyPath: c.keyPath], device: s.isDevice) * 1000).rounded() / 1000
                }
                kd["easing"] = easings.first { $0.1 == k.easing }?.0 ?? "smooth"
                if k.easing == .custom { kd["curve"] = k.curve.map { (Double($0) * 1000).rounded() / 1000 } }
                return kd
            }
            d["blend_in"] = s.blend
            d["blend_out"] = s.blendOut ?? s.blend
        }
        return d
    }

    // MARK: Look

    private func setStyle(_ args: [String: Any], agent: String) async throws -> [String: Any] {
        let model = try window(args, change: true)
        var parts: [String] = []
        var changes: [() -> Void] = []
        var handChange: (() -> Void)?, handCheck: (() throws -> Void)?
        var keepBrand: (() -> Void)?
        if let name = args["template"] as? String {
            parts.append("Template")
            if let template = Template.all.first(where: { $0.name.lowercased() == name.lowercased() }) {
                // A template with cards shows them once they have a name: given here, it's theirs.
                let name = args["card_name"] as? String
                changes.append { model.apply(template, cardName: name) }
            } else if let saved = model.savedTemplates.last(where: { $0.name.lowercased() == name.lowercased() }) {
                changes.append { model.apply(saved) }
            } else {
                let yours = model.savedTemplates.map(\.name)
                throw Refusal("BAD_REQUEST", "template is one of \(Template.all.map(\.name).joined(separator: ", "))"
                    + (yours.isEmpty ? "" : "; or one the user saved: \(yours.joined(separator: ", "))"))
            }
        }
        if let name = args["look"] as? String {
            guard let look = Look.all.first(where: { $0.name.lowercased() == name.lowercased() }) else {
                throw Refusal("BAD_REQUEST", "look is one of \(Look.all.map(\.name).joined(separator: ", "))")
            }
            parts.append("Look")
            changes.append { model.apply(look) }
        }
        if let name = args["motion"] as? String {
            guard let preset = MotionPreset.named(name) ?? motionPresets.first(where: { $0.name == name || $0.title.lowercased() == name.lowercased() })?.preset else {
                throw Refusal("BAD_REQUEST", "motion is a preset name from list_presets (tilt-slide, float, …)")
            }
            parts.append("Motion Preset")
            changes.append { model.motion = preset }
        }
        if let name = args["aspect"] as? String {
            guard let shape = OutputAspect(rawValue: name) else {
                throw Refusal("BAD_REQUEST", "aspect is one of \(OutputAspect.allCases.map(\.rawValue).joined(separator: ", "))")
            }
            parts.append("Format")
            changes.append { model.aspect = shape }
        }
        if args["width"] != nil || args["height"] != nil {
            guard let w = Self.number(args["width"]).map(Int.init), let h = Self.number(args["height"]).map(Int.init) else {
                throw Refusal("BAD_REQUEST", "Give both width and height (320-3840 px) for a custom canvas size.")
            }
            let size = CustomExportSize(width: w, height: h)
            parts.append("Format")
            changes.append {
                model.customSize = size
                model.aspect = .custom
            }
        }
        if let name = args["background"] as? String {
            guard let mode = BackgroundMode(rawValue: name), mode != .image, mode != .video else {
                throw Refusal("BAD_REQUEST", "background is auto, gradient, solid, blur or transparent")
            }
            let c1 = try (args["color1"] as? String).map(Self.rgb), c2 = try (args["color2"] as? String).map(Self.rgb)
            parts.append("Background")
            changes.append {
                if let c1 { model.color1 = model.color(c1) }
                if let c2 { model.color2 = model.color(c2) }
                model.backgroundMode = mode
            }
        }
        // A glow of light round the device.
        if args["glow"] != nil || args["glow_color"] != nil {
            let strength = Self.number(args["glow"]).map { Float(min(max($0, 0), 1)) }
            let colour = try (args["glow_color"] as? String).map(Self.rgb)
            parts.append("Glow")
            changes.append {
                let wasOff = model.style.glow == 0
                if let strength { model.style.glow = strength }
                if let colour {
                    model.style.glowColor = colour
                    if strength == nil, wasOff { model.style.glow = 0.6 }
                } else if wasOff, let accent = model.recordingAccent {
                    // Turned on with no colour given: the app's own.
                    model.style.glowColor = accent
                }
            }
        }
        // The scene camera, all the way round the devices.
        let orbit = Self.number(args["camera_orbit"]).map { Style.wrappedYaw(Float($0)) }
        let tilt = Self.number(args["camera_tilt"]).map { Float(min(max($0, -85), 85)) }
        let panX = Self.number(args["camera_pan_x"]).map { Float(min(max($0, -1), 1)) }
        let panY = Self.number(args["camera_pan_y"]).map { Float(min(max($0, -1), 1)) }
        let distance = Self.number(args["camera_distance"]).map { Float(min(max($0, 0.3), 3)) }
        let focal = Self.number(args["camera_focal"]).map { Float(min(max($0, 20), 150)) }
        if orbit != nil || tilt != nil || panX != nil || panY != nil || distance != nil || focal != nil {
            parts.append("Camera")
            changes.append {
                if let orbit { model.style.cameraYawDeg = orbit }
                if let tilt { model.style.cameraPitchDeg = tilt }
                if let panX { model.style.cameraPanX = panX }
                if let panY { model.style.cameraPanY = panY }
                if let distance { model.style.cameraDistance = distance }
                if let focal { model.style.cameraLens = focal / 50 }
            }
        }
        // The studio light, and the studio as the background.
        let studio = try (args["studio"] as? String).map { name -> Studio in
            guard let s = Studio.names.first(where: { $0.0 == name })?.1 else {
                throw Refusal("BAD_REQUEST", "studio is soft, strips, ring, rim, bright or halo")
            }
            return s
        }
        let brightness = Self.number(args["light_brightness"]).map { Float(min(max($0, 0.2), 6)) }
        let contrast = Self.number(args["light_contrast"]).map { Float(min(max($0, 0.5), 2)) }
        let turn = Self.number(args["light_turn"]).map { Style.wrappedYaw(Float($0)) }
        let lightTilt = Self.number(args["light_tilt"]).map { Float(min(max($0, -90), 90)) }
        let asBackground = args["light_as_background"] as? Bool
        // A picture of your own lighting the device (a panorama: HDR, EXR, JPEG or PNG); "" for the studio again.
        var picture: URL??
        if let path = args["light_picture"] as? String {
            if path.isEmpty { picture = .some(nil) } else {
                let url = URL(fileURLWithPath: path)
                guard path.hasPrefix("/"), FileManager.default.fileExists(atPath: url.path) else {
                    throw Refusal("NOT_FOUND", "light_picture is the absolute path of a picture on this Mac (\"\" goes back to the studio).")
                }
                guard UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true else {
                    throw Refusal("BAD_REQUEST", "light_picture is a picture: an HDR or EXR panorama, or a JPEG or PNG.")
                }
                guard studio == nil else { throw Refusal("BAD_REQUEST", "Give studio or light_picture, not both.") }
                picture = .some(url)
            }
        }
        if studio != nil || brightness != nil || contrast != nil || turn != nil || lightTilt != nil || asBackground != nil || picture != nil {
            parts.append("Studio Light")
            changes.append {
                if let picture { model.environmentImage = picture }
                if let studio {
                    model.environmentImage = nil
                    model.style.studio = studio
                }
                if let brightness { model.style.envIntensity = brightness }
                if let contrast { model.style.envContrast = contrast }
                if let turn { model.style.envYawDeg = turn }
                if let lightTilt { model.style.envPitchDeg = lightTilt }
                if let asBackground { model.style.envBackground = asBackground }
            }
        }
        // Bloom (a glow round the bright parts of the screen) and motion blur.
        let bloom = Self.number(args["bloom"]).map { Float(min(max($0, 0), 1)) }
        let bloomThreshold = Self.number(args["bloom_threshold"]).map { Float(min(max($0, 0.5), 1.5)) }
        let bloomSpread = Self.number(args["bloom_spread"]).map { Float(min(max($0, 0), 1)) }
        if bloom != nil || bloomThreshold != nil || bloomSpread != nil {
            parts.append("Bloom")
            changes.append {
                if let bloom { model.style.bloom = bloom }
                if let bloomThreshold { model.style.bloomThreshold = bloomThreshold }
                if let bloomSpread { model.style.bloomSpread = bloomSpread }
            }
        }
        if let blur = Self.number(args["motion_blur"]).map({ Float(min(max($0, 0), 1)) }) {
            parts.append("Motion Blur")
            changes.append { model.style.motionBlur = blur }
        }
        // The vignette.
        let vignette = Self.number(args["vignette"]).map { Float(min(max($0, 0), 1)) }
        let vignetteSoftness = Self.number(args["vignette_softness"]).map { Float(min(max($0, 0), 1)) }
        if vignette != nil || vignetteSoftness != nil {
            parts.append("Vignette")
            changes.append {
                if let vignette { model.style.vignette = vignette }
                if let vignetteSoftness { model.style.vignetteSoftness = vignetteSoftness }
            }
        }
        // A hand holding the phone.
        if ["hand", "hand_left", "hand_second", "hand_trackpad", "hand_taps", "hand_hold", "hand_both", "hand_times", "hand_touch_screen", "hand_types"].contains(where: { args[$0] != nil }) {
            var skin: UInt32?
            if let name = args["hand"] as? String {
                if name == "none" || name.isEmpty {
                    skin = 0
                } else if let s = Hands.Skin.allCases.first(where: { $0.title.lowercased() == name.lowercased() }) {
                    skin = s.rawValue
                } else {
                    throw Refusal("BAD_REQUEST", "hand is none, \(Hands.Skin.names)")
                }
            }
            let left = args["hand_left"] as? Bool, second = (args["hand_trackpad"] ?? args["hand_second"]) as? Bool
            var taps: Hands.Taps?
            if let name = args["hand_taps"] as? String {
                guard let t = Hands.Taps(rawValue: name.lowercased()) else { throw Refusal("BAD_REQUEST", "hand_taps is both, thumb or finger") }
                taps = t
            }
            let hold = args["hand_hold"] as? Bool, both = args["hand_both"] as? Bool
            let touch = args["hand_touch_screen"] as? Bool
            // What the hands type; an empty list: nothing (what the recording had typed too).
            let types = try (args["hand_types"] as? [Any])?.map { item -> TypedText in
                guard let o = item as? [String: Any], let text = o["text"] as? String, !text.isEmpty, text.count <= 2000 else {
                    throw Refusal("BAD_REQUEST", "hand_types is a list of {text, start, speed}: text to type, the recording's second it starts at, and keys a second")
                }
                return TypedText(text: text, start: Self.number(o["start"]) ?? 0, rate: Self.number(o["speed"]) ?? TypedText.defaultRate)
            }
            // Against the device this call leaves it with, once everything is changed: what a
            // refusal undoes.
            let gives = skin.map { $0 != 0 } ?? false
            handCheck = {
                if gives, !Hands.holds(model.style), !Hands.opensLid(model.style) {
                    throw Refusal("BAD_REQUEST", "A hand holds a 3D phone or iPad, or opens a 3D laptop's lid and works its trackpad: not a watch, a desktop display, a flat frame or the screen alone.")
                }
                if hold == false, !Hands.canOnlyPoint(model.style) {
                    throw Refusal("BAD_REQUEST", "hand_hold false (only a pointing hand) is for a 3D phone or iPad.")
                }
                if touch == true || types?.isEmpty == false, !Hands.opensLid(model.style) || model.style.hand == 0 {
                    throw Refusal("BAD_REQUEST", "hand_touch_screen and hand_types are for a hand on a 3D laptop: give it one with `hand`.")
                }
                if both == true, !Hands.canBeInBoth(model.style) {
                    throw Refusal("BAD_REQUEST", "hand_both (two hands) is for a 3D iPhone Duo.")
                }
            }
            // The times the hand is in the picture for, recording seconds; none: throughout.
            var times: [HandClip]?
            if let list = args["hand_times"] as? [Any] {
                let length = model.sourceDuration
                times = try list.map { item in
                    guard let pair = (item as? [Any])?.compactMap(Self.number), pair.count == 2 else { throw Refusal("BAD_REQUEST", "hand_times is a list of [from, to] in the recording's seconds") }
                    let from = max(0, pair[0]), to = min(length, pair[1])
                    guard to - from >= HandClip.shortest else {
                        throw Refusal("BAD_REQUEST", "A hand needs \(Int(HandClip.shortest)) seconds to come in and leave: [\(pair[0]), \(pair[1])] is too short (the recording is \(String(format: "%.1f", length)) s).")
                    }
                    return HandClip(start: from, end: to)
                }.sorted { $0.start < $1.start }
                if model.preview.isStill, times?.isEmpty == false { throw Refusal("BAD_REQUEST", "A screenshot's hand holds it throughout.") }
            }
            parts.append("Hand")
            // (After the device: what a hand does depends on it.)
            handChange = {
                if let left { model.style.handLeft = left }
                if Hands.opensLid(model.style) {
                    model.setLaptopHand(skin ?? model.style.hand, trackpad: second, touch: touch ?? (second == true ? false : nil))
                    if let types { model.setTyping(types) }
                } else {
                    if let second { model.style.handPointer = second }
                    if let skin { model.style.hand = skin }
                }
                if let taps { taps.apply(to: &model.style) }
                if let hold { model.style.handHold = hold }
                if let both { model.style.handBoth = both }
                if let times { model.hands = times }
            }
        }
        // Lens blur, and its focus: a distance, or what's at a point of the frame.
        let blur = Self.number(args["lens_blur"]).map { Float(min(max($0, 0), 1)) }
        let focus = Self.number(args["focus"]).map { Float(min(max($0, -2), 2)) }
        var focusOn: CGPoint?
        if let p = args["focus_on"] {
            guard let xy = p as? [Any], xy.count == 2, let x = Self.number(xy[0]), let y = Self.number(xy[1]),
                  (0...1).contains(x), (0...1).contains(y) else {
                throw Refusal("BAD_REQUEST", "focus_on is [x, y], each 0-1 of the frame (y down)")
            }
            focusOn = CGPoint(x: x, y: y)
        }
        if blur != nil || focus != nil || focusOn != nil {
            parts.append("Lens Blur")
            changes.append {
                if let blur { model.style.lensBlur = blur }
                if let focus { model.style.focusOffset = focus }
                // After the camera above: what's at the point once it has moved.
                if let p = focusOn, let f = model.preview.focusAt(x: Float(p.x), y: Float(p.y)), f.isFinite {
                    model.style.focusOffset = min(max(f, -2), 2)
                    if model.style.lensBlur == 0 && blur == nil { model.style.lensBlur = 0.3 }
                }
            }
        }
        // The user's brand kit, with any brand_* given for this video (and kept, with save_brand).
        if args["apply_brand"] as? Bool == true || args["save_brand"] as? Bool == true {
            var kit = model.brandKit
            if let name = args["brand_name"] as? String { kit.name = name }
            if let path = args["brand_logo"] as? String {
                if path.isEmpty { kit.logo = nil } else {
                    guard FileManager.default.fileExists(atPath: path) else { throw Refusal("NOT_FOUND", "No logo at \(path).") }
                    kit.logo = URL(fileURLWithPath: path)
                }
            }
            if let c = args["brand_color"] as? String { kit.primary = try Self.rgb(c) }
            if let c = args["brand_accent"] as? String { kit.accent = try Self.rgb(c) }
            if let f = args["brand_font"] as? String { kit.font = f }
            if let on = args["brand_logo_in_corner"] as? Bool { kit.logoInCorner = on }
            guard !kit.isEmpty else {
                throw Refusal("NOTHING_TO_DO", "There's no brand kit yet: give brand_name, brand_logo, brand_color, brand_accent or brand_font (save_brand keeps them).")
            }
            if args["save_brand"] as? Bool == true {
                // Once the step is made: it is for every project, so what a refusal undoes hasn't got it.
                keepBrand = { model.brandKit = kit }
                // The logo kept with Bezelcut's own files, as the app keeps one chosen there.
                changes.append {
                    if let logo = kit.logo, logo != model.brandKit.logo { kit.logo = AppModel.keepBrandLogo(logo) ?? logo }
                }
                if args["apply_brand"] as? Bool != true { parts.append("Brand Kit") }
            }
            if args["apply_brand"] as? Bool == true {
                try unlocked(model, .titles)
                let length = max(0.5, model.preview.trimEnd - model.preview.trimStart)
                parts.append("Brand Kit")
                changes.append { model.brandedSettings = kit.apply(to: model.brandedSettings, length: length, frame: model.brandFrame) }
            }
        }
        // A face cam: the presenter's video in a corner bubble, its sound as a voice.
        if ["face_cam", "face_cam_corner", "face_cam_size", "face_cam_shape"].contains(where: { args[$0] != nil }) {
            var adding: (track: DeviceTrack, voice: AudioClip?)?
            if let path = args["face_cam"] as? String, !path.isEmpty {
                guard FileManager.default.fileExists(atPath: path) else { throw Refusal("NOT_FOUND", "No video at \(path).") }
                let url = URL(fileURLWithPath: path)
                let asset = AVURLAsset(url: url)
                let length = (try? await asset.load(.duration).seconds) ?? 0
                guard length > 0.2 else { throw Refusal("BAD_REQUEST", "\(url.lastPathComponent) isn't a video Bezelcut can read.") }
                let content = max(0.5, model.preview.trimEnd - model.preview.trimStart)
                var track = DeviceTrack(name: "Face Cam", url: url, duration: min(length, content), start: model.preview.trimStart)
                track.face = FaceCam()
                track.linked = false
                var voice: AudioClip?
                if (try? await asset.loadTracks(withMediaType: .audio).isEmpty == false) == true {
                    var v = AudioClip(url: url, lane: .voice, start: 0)
                    v.volume = 1
                    v.duration = track.duration
                    voice = v
                }
                adding = (track, voice)
            }
            let removing = (args["face_cam"] as? String) == ""
            var corner: FaceCam.Corner?
            if let c = args["face_cam_corner"] as? String {
                let names: [String: FaceCam.Corner] = ["bottom_right": .bottomRight, "bottom_left": .bottomLeft, "top_right": .topRight, "top_left": .topLeft]
                guard let k = names[c] else { throw Refusal("BAD_REQUEST", "face_cam_corner is bottom_right, bottom_left, top_right or top_left") }
                corner = k
            }
            let size = Self.number(args["face_cam_size"]).map { Float(min(max($0, Double(FaceCam.sizes.lowerBound)), Double(FaceCam.sizes.upperBound))) }
            let rounded = (args["face_cam_shape"] as? String).map { $0 == "rounded" }
            parts.append("Face Cam")
            changes.append {
                if removing || adding != nil {
                    let gone = model.extraTracks.filter(\.isFaceCam).map(\.url)
                    model.extraTracks.removeAll(where: \.isFaceCam)
                    model.audio.clips.removeAll { $0.lane == .voice && gone.contains($0.url) }
                }
                if let adding {
                    model.extraTracks.append(adding.track)
                    if let voice = adding.voice { model.audio.clips.append(voice); model.loadAudioInfo(voice.url) }
                }
                for i in model.extraTracks.indices where model.extraTracks[i].isFaceCam {
                    if let corner { model.extraTracks[i].face?.corner = corner }
                    if let size { model.extraTracks[i].face?.size = size }
                    if let rounded { model.extraTracks[i].face?.rounded = rounded }
                }
            }
        }
        // The background alive, and how far it answers the camera.
        if args["background_motion"] != nil || args["background_speed"] != nil || args["background_intensity"] != nil
            || args["parallax"] != nil || args["grain"] != nil || args["grain_whole_frame"] != nil
            || args["gradient_style"] != nil || args["gradient_angle"] != nil
            || args["background_even"] != nil || args["background_blur"] != nil || args["background_dim"] != nil
            || args["background_blend"] != nil || args["background_blend_color"] != nil || args["background_blend_opacity"] != nil {
            var motion: BackgroundMotion?
            if let name = args["background_motion"] as? String {
                guard let m = BackgroundMotion.names.first(where: { $0.0 == name })?.1 else {
                    throw Refusal("BAD_REQUEST", "background_motion is none, aurora, silk, flow, sweep, rays, orbs or horizon")
                }
                motion = m
            }
            var gradient: GradientKind?
            if let name = args["gradient_style"] as? String {
                guard let g = GradientKind.named(name) else {
                    throw Refusal("BAD_REQUEST", "gradient_style is linear, radial or mesh")
                }
                gradient = g
            }
            var blend: BackgroundBlend?
            if let name = args["background_blend"] as? String {
                guard let b = BackgroundBlend.named(name) else {
                    throw Refusal("BAD_REQUEST", "background_blend is none, multiply, screen, overlay, soft-light or color")
                }
                blend = b
            }
            var blendColor: Rgb?
            if let hex = args["background_blend_color"] as? String {
                guard let c = Rgb(hex: hex) else { throw Refusal("BAD_REQUEST", "background_blend_color needs #RRGGBB") }
                blendColor = c
            }
            let speed = Self.number(args["background_speed"]), parallax = Self.number(args["parallax"]), grain = Self.number(args["grain"])
            let intensity = Self.number(args["background_intensity"]), grainEverywhere = args["grain_whole_frame"] as? Bool
            let gradAngle = Self.number(args["gradient_angle"]), even = args["background_even"] as? Bool
            let bgBlur = Self.number(args["background_blur"]), bgDim = Self.number(args["background_dim"])
            let blendOpacity = Self.number(args["background_blend_opacity"])
            parts.append("Background")
            changes.append {
                if let motion { model.style.bgMotion = motion }
                if let speed { model.style.bgMotionSpeed = Float(min(3, max(0.25, speed))) }
                if let parallax { model.style.bgParallax = Float(min(1, max(0, parallax))) }
                if let intensity { model.style.bgMotionAmount = Float(min(2, max(0.1, intensity))) }
                if let grain { model.style.bgGrain = Float(min(1, max(0, grain))) }
                if let grainEverywhere { model.style.grainWholeFrame = grainEverywhere }
                if let even { model.style.bgEven = even }
                if let gradient { model.style.bgGradient = gradient }
                if let gradAngle { model.style.bgGradientAngleDeg = Float(min(180, max(-180, gradAngle))) }
                if let bgBlur {
                    let v = Float(min(1, max(0, bgBlur)))
                    model.style.bgImageBlur = v
                    model.style.bgVideoBlur = v
                }
                if let bgDim {
                    let v = Float(min(0.9, max(0, bgDim)))
                    model.style.bgImageDim = v
                    model.style.bgVideoDim = v
                }
                if let blend { model.style.bgBlend = blend }
                if let blendColor { model.style.bgBlendColor = blendColor }
                if let blendOpacity { model.style.bgBlendOpacity = Float(min(1, max(0, blendOpacity))) }
            }
        }
        // The intro and outro cards: the app's name, a line under it, its icon.
        let cardKeys = ["intro", "outro", "card_name", "tagline", "outro_name", "outro_tagline", "logo",
                        "intro_style", "outro_style", "card_background", "features", "stat_value", "stat_label", "url", "card_text_size",
                        "outro_line", "intro_length", "outro_length", "logo_from_recording"]
        if cardKeys.contains(where: { args[$0] != nil }) {
            var logo: URL?
            if let path = args["logo"] as? String, !path.isEmpty {
                guard FileManager.default.fileExists(atPath: path) else { throw Refusal("NOT_FOUND", "No picture at \(path).") }
                logo = URL(fileURLWithPath: path)
            } else if let spec = args["logo_from_recording"] {
                logo = try await logoFromRecording(spec, model: model)
            }
            parts.append("Intro & Outro")
            changes.append {
                if let name = args["card_name"] as? String {
                    model.cards.name = name
                    // A name given is a card wanted, unless the call says which.
                    if !name.isEmpty, args["intro"] == nil, args["outro"] == nil { model.cards.intro = true; model.cards.outro = true }
                }
                if let on = args["intro"] as? Bool { model.cards.intro = on }
                if let on = args["outro"] as? Bool { model.cards.outro = on }
                if let line = args["tagline"] as? String { model.cards.tagline = line }
                if let name = args["outro_name"] as? String { model.cards.outroName = name }
                if let line = args["outro_tagline"] as? String { model.cards.outroTagline = line }
                if let logo { model.cards.logo = logo }
                if let s = (args["intro_style"] as? String).flatMap(Self.cardStyle) { model.cards.introStyle = s }
                if let s = (args["outro_style"] as? String).flatMap(Self.cardStyle) { model.cards.outroStyle = s }
                if let b = (args["card_background"] as? String).flatMap(CardBackground.init(rawValue:)) { model.cards.background = b }
                if let lines = args["features"] as? [String] { model.cards.features = Array(lines.prefix(4)) }
                if let v = args["stat_value"] as? String { model.cards.statValue = v }
                if let v = args["stat_label"] as? String { model.cards.statLabel = v }
                if let v = args["url"] as? String { model.cards.url = v }
                if let v = args["outro_line"] as? String { model.cards.outroLine = v }
                let lengths = CardSettings.lengths
                if let v = Self.number(args["intro_length"]) { model.cards.duration = min(max(v, lengths.lowerBound), lengths.upperBound) }
                if let v = Self.number(args["outro_length"]) { model.cards.outroDuration = min(max(v, lengths.lowerBound), lengths.upperBound) }
                if let v = Self.number(args["card_text_size"]) {
                    model.cards.textScale = Float(min(max(v, Double(CardSettings.textScales.lowerBound)), Double(CardSettings.textScales.upperBound)))
                }
            }
        }
        // The device the recording plays on.
        let choices = Self.deviceChoices
        if let name = args["device"] as? String {
            guard let choice = choices[name] else {
                throw Refusal("BAD_REQUEST", "device is screen (the recording alone), laptop (the OLED MacBook Pro 14), macbook-pro-14, macbook-pro-16, macbook-pro-14-notch, macbook-pro-16-notch, imac-24, studio-display, studio-display-xdr, iphone-pro, iphone-pro-max, iphone-duo, pixel-10-pro, pixel-10-pro-xl, galaxy-s26-ultra, watch, watch-ultra or watch-ultra-4.")
            }
            parts.append("Device")
            changes.append {
                model.style.screenOnly = choice.screenOnly
                if let size = choice.size {
                    model.style.deviceSize = size
                    model.style.deviceColor = size.fitting(model.style.deviceColor)
                    model.style.deviceModel = ""
                    // The Flat look shows the new phone's own frame.
                    if model.style.flat { model.pickBezel() }
                }
            }
        }
        if let handChange { changes.append(handChange) }
        if let name = args["device_color"] as? String {
            if name.hasPrefix("#") {
                let rgb = try Self.rgb(name)
                parts.append("Device Colour")
                changes.append {
                    model.style.clay = false
                    model.style.customFinish = true
                    model.style.customFinishColor = rgb
                }
            } else {
                // A finish the phone (the one this call picks, else the current one) comes in.
                let size = (args["device"] as? String).flatMap { choices[$0]?.size } ?? model.style.deviceSize
                let color = try Self.finish(name, on: size)
                parts.append("Device Colour")
                changes.append {
                    model.style.clay = false
                    model.style.customFinish = false
                    model.style.deviceColor = color
                    if model.style.flat, Bezels.bezelID(deviceModel: model.style.deviceModel)?.hasPrefix(Bezels.builtInPrefix) == true {
                        model.style.deviceModel = ""
                        model.pickBezel()
                    }
                }
            }
        }
        if let hide = args["hide_notch"] as? Bool {
            parts.append(hide ? "Hide Notch" : "Show Notch")
            changes.append { model.style.hideNotch = hide }
        }
        if let sharp = Self.number(args["screen_sharpen"]) {
            parts.append("Close-Up Sharpening")
            changes.append { model.style.screenSharpen = Float(min(max(sharp, 0), 1)) }
        }
        // Colour grading: exposure (EV -2..2), contrast (0.5..1.5), saturation (0..2).
        let gradeExp = Self.number(args["exposure"]).map { Float(min(max($0, -2), 2)) }
        let gradeCon = Self.number(args["contrast"]).map { Float(min(max($0, 0.5), 1.5)) }
        let gradeSat = Self.number(args["saturation"]).map { Float(min(max($0, 0), 2)) }
        if gradeExp != nil || gradeCon != nil || gradeSat != nil {
            parts.append("Colour")
            changes.append {
                if let gradeExp { model.style.gradeExposure = gradeExp }
                if let gradeCon { model.style.gradeContrast = gradeCon }
                if let gradeSat { model.style.gradeSaturation = gradeSat }
            }
        }
        // Lights set up round the device, how much of the studio stays on with them, real shadows.
        if ["light_setup", "lights", "room_light", "real_shadows"].contains(where: { args[$0] != nil }) {
            var look = LightLook(model.style)
            do { try look.apply(args) } catch let wrong as LightLook.Wrong { throw Refusal("BAD_LIGHT", wrong.message) }
            parts.append("Lights")
            // On the lights as they are by then: a template or look in this call may bring its own.
            changes.append {
                var look = LightLook(model.style)
                try? look.apply(args)
                look.put(on: &model.style)
            }
        }
        // On-screen UI chrome (iOS status bar, macOS browser frame, menu bar, dock, desktop padding).
        let chromeKeys = ["status_bar", "status_bar_time", "browser_frame", "browser_url", "menu_bar", "dock",
                          "screen_padding", "screen_backdrop", "screen_backdrop_color1", "screen_backdrop_color2",
                          "screen_backdrop_image", "menu_bar_app"]
        if chromeKeys.contains(where: { args[$0] != nil }) {
            var next = model.screenChrome
            if let sb = args["status_bar"] as? String {
                guard let s = ScreenChrome.StatusBarStyle(rawValue: sb) else {
                    throw Refusal("BAD_REQUEST", "status_bar is off, auto, light or dark.")
                }
                next.statusBar = s
            }
            if let t = args["status_bar_time"] as? String { next.statusBarTime = String(t.prefix(12)) }
            if let bf = args["browser_frame"] as? String {
                guard let theme = ScreenChrome.ChromeTheme(rawValue: bf) else {
                    throw Refusal("BAD_REQUEST", "browser_frame is off, light or dark.")
                }
                next.browserFrame = theme
            }
            if let u = args["browser_url"] as? String {
                next.browserURL = String(u.prefix(64))
                if args["browser_frame"] == nil, next.browserFrame == .off, !u.isEmpty { next.browserFrame = .dark }
            }
            if let on = args["menu_bar"] as? Bool { next.menuBar = on }
            if let app = args["menu_bar_app"] as? String {
                let name = String(app.trimmingCharacters(in: .whitespacesAndNewlines).prefix(28))
                next.menuBarApp = name.isEmpty ? nil : name
                if args["menu_bar"] == nil, !name.isEmpty { next.menuBar = true }
            } else if next.menuBar, next.menuBarApp == nil {
                next.menuBarApp = model.recordedAppName
            }
            if let on = args["dock"] as? Bool { next.dock = on }
            if let pad = Self.number(args["screen_padding"]) { next.screenPadding = Float(min(max(pad, 0), 0.16)) }
            if let bd = args["screen_backdrop"] as? String {
                guard let s = ScreenChrome.ScreenBackdropStyle(rawValue: bd) else {
                    throw Refusal("BAD_REQUEST", "screen_backdrop is gradient, solid or image.")
                }
                next.screenBackdrop = s
            }
            // A wallpaper that comes with the app, by name, or a picture file of the person's own.
            if let picture = args["screen_backdrop_image"] as? String {
                if let name = Wallpapers.available.first(where: { $0.caseInsensitiveCompare(picture) == .orderedSame }),
                   let url = Wallpapers.installed(name) {
                    next.screenBackdropImage = url.path
                } else if FileManager.default.fileExists(atPath: (picture as NSString).expandingTildeInPath) {
                    next.screenBackdropImage = (picture as NSString).expandingTildeInPath
                } else {
                    throw Refusal("NOT_FOUND", "screen_backdrop_image is a picture file, or one of the wallpapers: \(Wallpapers.available.joined(separator: ", ")).")
                }
                if args["screen_backdrop"] == nil { next.screenBackdrop = .image }
            }
            if next.screenBackdrop == .image, next.screenBackdropImage == nil, let first = Wallpapers.available.first {
                next.screenBackdropImage = Wallpapers.installed(first)?.path
            }
            if let hex = args["screen_backdrop_color1"] as? String { next.screenBackdropColor1 = try Self.rgb(hex) }
            if let hex = args["screen_backdrop_color2"] as? String { next.screenBackdropColor2 = try Self.rgb(hex) }
            let applied = next
            parts.append("Screen UI")
            changes.append { model.screenChrome = applied }
        }
        // Paired outer cover display video/screenshot for a foldable iPhone Duo.
        if args["outer_video"] != nil || args["outer_video_offset"] != nil {
            var newOuter: URL??
            if let path = args["outer_video"] as? String {
                let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty || trimmed.lowercased() == "none" {
                    newOuter = .some(nil)
                } else {
                    let url = URL(fileURLWithPath: trimmed)
                    guard trimmed.hasPrefix("/"), FileManager.default.fileExists(atPath: url.path) else {
                        throw Refusal("NOT_FOUND", "No cover recording or screenshot at \(trimmed).")
                    }
                    do {
                        _ = try await ClipCheck.info(url)
                    } catch {
                        throw Refusal("BAD_REQUEST", "Bezelcut couldn't read \(url.lastPathComponent) as a video or screenshot.")
                    }
                    newOuter = .some(url)
                }
            }
            let offset = Self.number(args["outer_video_offset"]).map { min(max($0, -10), 10) }
            parts.append("Cover Screen")
            changes.append {
                if let newOuter {
                    model.outerVideo = newOuter
                    if newOuter != nil {
                        model.style.deviceSize = .duo
                        model.style.screenOnly = false
                    } else if offset == nil {
                        model.outerVideoOffset = 0
                    }
                }
                if let offset { model.outerVideoOffset = offset }
            }
        }
        if let poseName = args["duo_pose"] as? String {
            guard let pose = DuoPose.named(poseName) else {
                throw Refusal("BAD_REQUEST", "duo_pose is open, open-portrait, book, closed, handheld, tabletop or tent.")
            }
            parts.append("Duo Pose")
            changes.append {
                model.style.deviceSize = .duo
                model.style.duoPose = pose
                model.style.duoFoldDeg = pose.defaultFoldDeg
            }
        }
        if let deg = Self.number(args["duo_fold_deg"]) {
            parts.append("Duo Fold")
            changes.append {
                model.style.deviceSize = .duo
                model.style.duoFoldDeg = Float(min(max(deg, 0), 180))
            }
        }
        if let on = args["duo_hinge_shade"] as? Bool {
            parts.append("Duo Screens")
            changes.append { model.style.duoHingeShade = on }
        }
        if let open = args["lid_opens"] as? Bool {
            parts.append("Lid Opening")
            changes.append { model.style.lidIntro = open }
        }
        if args["key_light"] != nil || args["key_light_auto"] != nil {
            // (A level given on its own is meant to show, so it takes over from the automatic one.)
            let level = Self.number(args["key_light"])
            let auto = args["key_light_auto"] as? Bool ?? (level == nil ? nil : false)
            guard level != nil || auto != nil else { throw Refusal("BAD_REQUEST", "key_light is a number, 0 to 1; key_light_auto is true or false.") }
            parts.append("Keyboard Light")
            changes.append {
                if let level { model.style.keyLight = Float(min(max(level, 0), 1)) }
                if let auto { model.style.keyLightAuto = auto }
            }
        }
        if let scale = Self.number(args["device_scale"]) {
            parts.append("Device Size")
            changes.append { model.style.deviceScale = Float(min(max(scale, 0.2), 1.5)) }
        }
        if let stageName = args["stage"] as? String {
            guard let stage = Stage.named(stageName.lowercased()) else {
                throw Refusal("BAD_REQUEST", "stage is one of \(Stage.names.map(\.0).joined(separator: ", ")).")
            }
            parts.append("Stage")
            changes.append {
                model.style.stage = stage
                model.style.stageRoom = true
                if stage != .none { model.scene = nil }
            }
        }
        // A pre-rendered scene in place of the 3D devices.
        let sceneName = (args["scene"] as? String)?.lowercased()
        let sceneBrightness = Self.number(args["scene_brightness"]).map { Float(min(max($0, 0.4), 1.3)) }
        let sceneScreen = (args["scene_screen"] as? String)?.lowercased()
        if sceneName != nil || sceneBrightness != nil || sceneScreen != nil {
            let shots = SceneLibrary.installed()
            let id = sceneName ?? model.scene?.id
            var chosen: SceneLibrary.Shot?
            if let id, id != "none" {
                guard let shot = shots.first(where: { $0.id == id }) else {
                    let have = shots.map(\.id).joined(separator: ", ")
                    throw Refusal("BAD_REQUEST", have.isEmpty ? "No scenes are on this Mac yet: download one under Scene › Rendered Scene."
                                                              : "scene is none or one of: \(have).")
                }
                chosen = shot
            } else if sceneName == nil {
                throw Refusal("BAD_REQUEST", "scene_brightness and scene_screen go with a scene: give scene too.")
            }
            if let sceneScreen, sceneScreen != "auto", let chosen, !chosen.screens.contains(sceneScreen) {
                throw Refusal("BAD_REQUEST", "scene_screen is auto or one of: \(chosen.screens.joined(separator: ", ")).")
            }
            parts.append("Rendered Scene")
            changes.append {
                guard let chosen else { model.scene = nil; return }
                var next = model.scene ?? SceneChoice(id: chosen.id)
                if next.id != chosen.id {
                    next.id = chosen.id
                    next.mainScreen = nil
                    // A scene is taken in its own shape.
                    if chosen.portrait != !model.aspect.isWide(custom: model.customSize) { model.aspect = chosen.portrait ? .portrait : .landscape }
                }
                if let sceneBrightness { next.brightness = sceneBrightness }
                if let sceneScreen { next.mainScreen = sceneScreen == "auto" ? nil : sceneScreen }
                model.scene = next
                if model.style.stage != .none { model.style.stage = .none }
            }
        }
        if let room = args["stage_room"] as? Bool {
            parts.append("Desk Room")
            changes.append { model.style.stageRoom = room }
        }
        if let props = args["stage_props"] as? Bool {
            parts.append("Desk Props")
            changes.append { model.style.stageProps = props }
        }
        if let moodName = args["stage_mood"] as? String {
            guard let mood = StageMood.named(moodName.lowercased()) else {
                throw Refusal("BAD_REQUEST", "stage_mood is one of \(StageMood.names.map(\.0).joined(separator: ", ")).")
            }
            parts.append("Desk Lighting")
            changes.append { model.style.stageMood = mood }
        }
        let propMap: [(String, StageProp)] = [
            ("stage_peripherals", .peripherals), ("stage_lamp", .lamp),
            ("stage_plant", .plant), ("stage_wall_art", .wallArt),
        ]
        for (key, prop) in propMap {
            if let on = args[key] as? Bool {
                parts.append(prop.title)
                changes.append {
                    if on { model.style.stagePropMask |= prop.rawValue }
                    else { model.style.stagePropMask &= ~prop.rawValue }
                }
            }
        }
        if let scale = Self.number(args["pointer_scale"]) {
            guard model.touches.pointer != nil else {
                throw Refusal("NO_POINTER", "This recording has no pointer path: only a Mac window recorded in Bezelcut (1.2 on) has one.")
            }
            parts.append("Pointer")
            changes.append { model.setPointerScale(Float(scale)) }
        }
        // Saved as the step leaves it, once that is made; alone, there is no step.
        let saveAs = (args["save_template"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let saveAs {
            guard !saveAs.isEmpty else { throw Refusal("BAD_REQUEST", "save_template is the name to save the whole scene under.") }
            guard !(Template.all.map(\.name) + model.savedTemplates.map(\.name)).contains(where: { $0.lowercased() == saveAs.lowercased() }) else {
                throw Refusal("BAD_REQUEST", "There's a template called \(saveAs) already: give another name.")
            }
        }
        guard !changes.isEmpty || saveAs != nil else {
            throw Refusal("BAD_REQUEST", "Say what to change: template, look, motion, aspect, background (with color1, color2), device, device_scale, lid_opens, key_light, pointer_scale, or the cards (intro, outro, card_name, tagline, outro_name, outro_tagline, logo).")
        }
        let name = parts.count == 1 ? parts[0] : "Style Change"
        if !changes.isEmpty { _ = try await model.agentStep(name, agent: agent, group: group(args)) {
            for change in changes { change() }
            try handCheck?()
            // The preview takes a moment to rebuild for a new shape or template.
            try await Task.sleep(for: .milliseconds(300))
        } }
        keepBrand?()
        var r = describe(model)
        if let saveAs {
            do { r["saved_template"] = try await model.saveTemplate(named: saveAs)?.name } catch {
                r["template_not_saved"] = error.localizedDescription
            }
        }
        if !model.savedTemplates.isEmpty { r["user_templates"] = model.savedTemplates.map(\.name) }
        r["motion"] = motionPresets.first { $0.preset == model.motion }?.name
        r["background"] = model.backgroundMode.rawValue
        r["device_scale"] = Double(model.style.deviceScale)
        r["device"] = model.style.screenOnly ? "screen"
            : ["pro": "iphone-pro", "proMax": "iphone-pro-max", "iphone17": "iphone-17", "air": "iphone-air", "duo": "iphone-duo", "android": "pixel-10-pro", "pixelXl": "pixel-10-pro-xl", "galaxy": "galaxy-s26-ultra", "laptop": "macbook-pro-14-notch", "laptop16": "macbook-pro-16-notch", "laptopOled": "macbook-pro-14", "laptop16Oled": "macbook-pro-16", "monitor": "studio-display", "monitorXdr": "studio-display-xdr", "imac": "imac-24", "watch": "watch", "watchUltra": "watch-ultra", "watchUltra4": "watch-ultra-4"]["\(model.style.deviceSize)"] ?? "\(model.style.deviceSize)"
        if let scene = model.scene {
            r["scene"] = ["id": scene.id, "brightness": Double(scene.brightness), "screen": scene.mainScreen ?? "auto"] as [String: Any]
        }
        if model.style.stage != .none {
            r["stage"] = model.style.stage.id
            r["stage_room"] = model.style.stageRoom
            r["stage_props"] = model.style.stageProps
            r["stage_mood"] = model.style.stageMood.id
            r["stage_prop_mask"] = Int(model.style.stagePropMask)
        }
        if !model.style.screenOnly {
            r["device_color"] = model.style.customFinish
                ? model.style.customFinishColor.hexString
                : DeviceColor.names.first { $0.1 == model.style.deviceSize.fitting(model.style.deviceColor) }?.0
            if model.style.hideNotch { r["hide_notch"] = true }
        }
        if model.style.deviceSize == .duo {
            r["duo_pose"] = DuoPose.names.first { $0.1 == model.style.duoPose }?.0 ?? "open"
            r["duo_fold_deg"] = Double(model.style.duoFoldDeg)
            r["duo_hinge_shade"] = model.style.duoHingeShade
            if let outer = model.outerVideo {
                r["outer_video"] = outer.path
                r["outer_video_offset"] = model.outerVideoOffset
            }
        }
        if model.screenChrome.isActive {
            let sc = model.screenChrome
            r["screen_chrome"] = [
                "status_bar": sc.statusBar.rawValue,
                "status_bar_time": sc.statusBarTime,
                "browser_frame": sc.browserFrame.rawValue,
                "browser_url": sc.browserURL,
                "menu_bar": sc.menuBar,
                "dock": sc.dock,
                "screen_padding": Double(sc.screenPadding),
                "menu_bar_app": sc.menuBarApp ?? "",
                "screen_backdrop": sc.screenBackdrop.rawValue,
                "screen_backdrop_image": sc.screenBackdropImage ?? "",
            ] as [String: Any]
        }
        if model.style.deviceSize.isLaptop && !model.style.flat && !model.style.screenOnly {
            r["lid_opens"] = model.style.lidIntro
            r["key_light"] = model.style.keyLightAuto ? "auto" : Double(model.style.keyLight)
        }
        if let pointer = model.touches.pointer { r["pointer_scale"] = Double(pointer.scale) }
        let st = model.style
        r["camera"] = ["orbit": Double(st.cameraYawDeg), "tilt": Double(st.cameraPitchDeg), "pan_x": Double(st.cameraPanX),
                       "pan_y": Double(st.cameraPanY), "distance": Double(st.cameraDistance), "focal": Double(st.cameraLens * 50)]
        r["lens_blur"] = Double(st.lensBlur)
        r["focus"] = Double(st.focusOffset)
        if st.bgEven { r["background_even"] = true }
        r["grain"] = Double(st.bgGrain)
        if st.bgGrain > 0 { r["grain_whole_frame"] = st.grainWholeFrame }
        let r3 = { (v: Float) in (Double(v) * 1000).rounded() / 1000 }
        r["bloom"] = r3(st.bloom)
        if st.bloom > 0 { r["bloom_threshold"] = r3(st.bloomThreshold); r["bloom_spread"] = r3(st.bloomSpread) }
        r["motion_blur"] = r3(st.motionBlur)
        r["vignette"] = Double(st.vignette)
        if Hands.holds(st), let skin = Hands.Skin(rawValue: st.hand) {
            r["hand"] = skin.title.lowercased()
            r["hand_left"] = st.handLeft
            r["hand_second"] = st.handPointer
            r["hand_taps"] = Hands.Taps(st).rawValue
            if Hands.canOnlyPoint(st) { r["hand_hold"] = st.handHold }
            if Hands.canBeInBoth(st) { r["hand_both"] = st.handBoth }
            if !model.hands.isEmpty { r["hand_times"] = model.hands.map { [r3(Float($0.start)), r3(Float($0.end))] } }
        } else if Hands.opensLid(st), let skin = Hands.Skin(rawValue: st.hand) {
            r["hand"] = skin.title.lowercased()
            r["hand_left"] = st.handLeft
            r["hand_trackpad"] = st.handPointer && !st.handTouchScreen
            if st.handTouchScreen { r["hand_touch_screen"] = true }
            if !model.typing.isEmpty {
                r["hand_types"] = model.typing.map { typed -> [String: Any] in
                    if let keys = typed.recorded { return ["recorded": keys.contains { $0.until != nil } ? "typing" : "shortcuts", "start": r3(Float(typed.start)), "end": r3(Float(typed.end))] }
                    return ["text": typed.text, "start": r3(Float(typed.start)), "end": r3(Float(typed.end)), "speed": r3(Float(typed.rate))]
                }
            }
        }
        if st.vignette > 0 { r["vignette_softness"] = Double(st.vignetteSoftness) }
        r["screen_sharpen"] = r3(st.screenSharpen)
        if abs(st.gradeExposure) > 0.001 || abs(st.gradeContrast - 1) > 0.001 || abs(st.gradeSaturation - 1) > 0.001 {
            r["color_grade"] = ["exposure": r3(st.gradeExposure), "contrast": r3(st.gradeContrast), "saturation": r3(st.gradeSaturation)]
        }
        if !st.lights.isEmpty { r["lights"] = st.lights.map(\.described); r["room_light"] = r3(st.roomLight) }
        if st.realShadows { r["real_shadows"] = true }
        var light: [String: Any] = ["brightness": Double(st.envIntensity), "contrast": Double(st.envContrast), "turn": Double(st.envYawDeg),
                                    "tilt": Double(st.envPitchDeg), "as_background": st.envBackground]
        if let picture = model.environmentImage { light["picture"] = picture.path } else {
            light["studio"] = Studio.names.first { $0.1 == st.studio }?.0
        }
        r["lighting"] = light
        return r
    }

    // MARK: Helpers

    func unlocked(_ model: AppModel, _ lane: TrackLane) throws {
        if model.isLocked(lane) {
            throw Refusal("LOCKED", "The \(lane.title) row is locked on the timeline; the user has to unlock it first.")
        }
    }

    func group(_ args: [String: Any]) -> String? {
        (args["undo_group"] as? String).flatMap { $0.isEmpty ? nil : String($0.prefix(40)) }
    }

    /// The items `args` names (`id`, or `ids`), which must all be among `existing`.
    func targets(_ args: [String: Any], in existing: [UUID]) throws -> [UUID] {
        let names = (args["ids"] as? [String]) ?? (args["id"] as? String).map { [$0] } ?? []
        guard !names.isEmpty else { throw Refusal("BAD_REQUEST", "Say which: id (or ids), from describe_project.") }
        return try names.map { name in
            guard let id = UUID(uuidString: name), existing.contains(id) else {
                throw Refusal("NOT_FOUND", "Nothing in the project has id \(name): describe_project lists them.")
            }
            return id
        }
    }

    /// A card style by its agent name: title, features, stat or end_card.
    static func cardStyle(_ name: String) -> CardStyle? {
        ["title": .title, "features": .features, "stat": .stat, "end_card": .endCard, "endCard": .endCard][name]
    }

    /// A number given, finite only ("nan" or "inf" in a string is no number).
    static func number(_ value: Any?) -> Double? {
        guard let v = (value as? NSNumber)?.doubleValue ?? (value as? String).flatMap(Double.init), v.isFinite else { return nil }
        return v
    }

    static func brandKit(_ k: BrandKit) -> [String: Any] {
        let hex = { (c: Rgb) in String(format: "#%02X%02X%02X", Int((c.r * 255).rounded()), Int((c.g * 255).rounded()), Int((c.b * 255).rounded())) }
        var d: [String: Any] = ["name": k.name, "color": hex(k.primary), "accent": hex(k.accentColor), "font": k.font,
                                "logo_in_corner": k.logoInCorner]
        if let logo = k.logo { d["logo"] = logo.path }
        return d
    }

    /// The app's icon cut from the recording, for the cards when there's no icon file: `spec` is
    /// [time (video seconds), x, y, w, h], the area 0...1 of the recorded screen (an app's own
    /// glyph, a website's logo). Its corners are rounded as an app icon's are. A PNG in the
    /// temporary folder; saving the project copies it into the project.
    func logoFromRecording(_ spec: Any, model: AppModel) async throws -> URL {
        let n = (spec as? [Any] ?? []).compactMap(Self.number)
        guard n.count == 5, n[3] > 0.005, n[4] > 0.005, n[1] >= -0.001, n[2] >= -0.001, n[1] + n[3] <= 1.001, n[2] + n[4] <= 1.001 else {
            throw Refusal("BAD_REQUEST", "logo_from_recording is [time, x, y, width, height]: video seconds, then the area 0...1 of the recorded screen.")
        }
        let time = model.preview.trimStart + max(0, n[0])
        guard let frame = await model.preview.videoFrames(at: [time], maxSize: 2400).first ?? nil else {
            throw Refusal("FAILED", "Bezelcut couldn't read the recording at \(n[0]) s.")
        }
        let w = CGFloat(frame.width), h = CGFloat(frame.height)
        let area = CGRect(x: n[1] * w, y: n[2] * h, width: n[3] * w, height: n[4] * h).integral
        guard let cut = frame.cropping(to: area), cut.width >= 8, cut.height >= 8 else {
            throw Refusal("BAD_REQUEST", "That area of the recording is too small for a logo.")
        }
        // Up to 512 px on its long side, its corners rounded (22% of the short side).
        let k = min(1, 512 / CGFloat(max(cut.width, cut.height)))
        let size = CGSize(width: (CGFloat(cut.width) * k).rounded(), height: (CGFloat(cut.height) * k).rounded())
        guard let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw Refusal("FAILED", "Bezelcut couldn't make the logo.")
        }
        let rect = CGRect(origin: .zero, size: size)
        let r = min(size.width, size.height) * 0.22
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil))
        ctx.clip()
        ctx.interpolationQuality = .high
        ctx.draw(cut, in: rect)
        guard let icon = ctx.makeImage() else { throw Refusal("FAILED", "Bezelcut couldn't make the logo.") }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Bezelcut Logos", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("logo-\(UUID().uuidString.prefix(8)).png")
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
            throw Refusal("FAILED", "Bezelcut couldn't save the logo.")
        }
        CGImageDestinationAddImage(dest, icon, nil)
        guard CGImageDestinationFinalize(dest) else { throw Refusal("FAILED", "Bezelcut couldn't save the logo.") }
        return url
    }

    static func rgb(_ hex: String) throws -> Rgb {
        guard let c = Rgb(hex: hex) else { throw Refusal("BAD_REQUEST", "A colour is #RRGGBB, not “\(hex)”.") }
        return c
    }
}

extension AgentBridge {
    /// The devices an agent can name, for Device 1 (set_style) and the others (edit_devices).
    static let deviceChoices: [String: (size: DeviceSize?, screenOnly: Bool)] = [
            "screen": (nil, true), "laptop": (.laptopOled, false), "macbook-pro-14": (.laptopOled, false), "macbook-pro-16": (.laptop16Oled, false),
            "macbook-pro-14-notch": (.laptop, false), "macbook-pro-16-notch": (.laptop16, false), "monitor": (.monitor, false), "studio-display": (.monitor, false),
            "monitor-xdr": (.monitorXdr, false), "studio-display-xdr": (.monitorXdr, false),
            "imac": (.imac, false), "imac-24": (.imac, false),
            "iphone-pro": (.pro, false), "iphone-pro-max": (.proMax, false), "iphone-17": (.iphone17, false), "iphone-air": (.air, false), "iphone-duo": (.duo, false), "duo": (.duo, false), "android": (.android, false),
            "pixel-10-pro": (.android, false), "pixel-10-pro-xl": (.pixelXl, false), "galaxy-s26-ultra": (.galaxy, false),
            "watch": (.watch, false), "watch-ultra": (.watchUltra, false), "watch-ultra-4": (.watchUltra4, false),
    ]

    /// The finish an agent named, if `size` comes in it; refused with its list otherwise.
    static func finish(_ name: String, on size: DeviceSize) throws -> DeviceColor {
        let finishes: [DeviceColor] = size.hasOwnFinishes ? size.colors : [.silver, .black, .glacier, .burgundy, .blue, .orange]
        guard let color = DeviceColor.names.first(where: { $0.0 == name })?.1, finishes.contains(color) else {
            let names = finishes.compactMap { c in DeviceColor.names.first { $0.1 == c }?.0 }
            throw Refusal("BAD_REQUEST", "This device comes in \(names.joined(separator: ", ")).")
        }
        return color
    }
}
