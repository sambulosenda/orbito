import AnimatorKit
import Foundation

/// What agents change in a window's extra devices (edit_devices): add a device or a clip to one,
/// place, style and time them, cut a device's own recording, give any device a move, arrange them.
/// Times are seconds of the video from its in point, as the other tools' are.
extension AgentBridge {
    func editDevices(_ args: [String: Any], agent: String) async throws -> [String: Any] {
        let model = try window(args, change: true)
        let op = args["op"] as? String ?? "list"
        let t0 = model.preview.trimStart
        if op == "list" {
            var d = describe(model).merging(["devices": devices(model)]) { $1 }
            if let end = model.primaryVisibleEnd { d["device1_visible_until"] = end - t0 }
            return d
        }

        func track() throws -> DeviceTrack {
            guard let name = args["id"] as? String, let id = UUID(uuidString: name),
                  let t = model.extraTracks.first(where: { $0.id == id }) else {
                throw Refusal("NOT_FOUND", "Say which device clip: id, from edit_devices list (each device's clips).")
            }
            guard !model.isLocked(deviceTrack: t.id) else {
                throw Refusal("LOCKED", "\(model.trackTitle(t)) is locked. The user can unlock it beside its name on the timeline.")
            }
            return t
        }
        func time(_ key: String = "time") throws -> Double {
            guard let t = Self.number(args[key]) else { throw Refusal("BAD_REQUEST", "\(key) is needed (seconds of the video from its in point)") }
            return t0 + t
        }
        func files() throws -> [URL] {
            let paths = (args["paths"] as? [String]) ?? (args["path"] as? String).map { [$0] } ?? []
            guard !paths.isEmpty else { throw Refusal("BAD_REQUEST", "path (or paths) is needed: absolute paths of recordings or screenshots.") }
            return try paths.map {
                let url = URL(fileURLWithPath: $0)
                guard FileManager.default.fileExists(atPath: url.path) else { throw Refusal("NOT_FOUND", "No file at \($0).") }
                return url
            }
        }
        /// One undo step changing a device clip's own cuts at `at`.
        func cut(_ name: String, at: Double, _ change: (inout EditList, Double) -> Bool) async throws {
            let t = try track()
            guard at >= t.start, at <= t.start + t.duration else {
                throw Refusal("BAD_REQUEST", String(format: "%.2f s is outside that clip (it shows from %.2f to %.2f s).",
                                                    at - t0, t.start - t0, t.start + t.duration - t0))
            }
            switch model.editedDeviceTrack(t.id, at: at, name, change) {
            case .failure(let why): throw Refusal("BAD_REQUEST", why.message)
            case .success(let changed):
                _ = try await model.agentStep(name, agent: agent, group: group(args)) {
                    if let i = model.extraTracks.firstIndex(where: { $0.id == t.id }) { model.extraTracks[i] = changed }
                }
            }
        }

        var touched: UUID?
        switch op {
        case "add":
            let urls = try files()
            if let after = args["after"] as? String {
                guard let id = UUID(uuidString: after), model.extraTracks.contains(where: { $0.id == id }) else {
                    throw Refusal("NOT_FOUND", "after is a device clip's id from edit_devices list.")
                }
                guard !model.isLocked(deviceTrack: id) else { throw Refusal("LOCKED", "That device is locked.") }
                let made = try await model.makeClips(urls, after: id)
                guard !made.isEmpty else { throw Refusal("BAD_REQUEST", "A face cam plays one video: add clips to a device.") }
                touched = made.last?.id
                _ = try await model.agentStep(made.count == 1 ? "Add Clip" : "Add \(made.count) Clips", agent: agent, group: group(args)) {
                    model.insertClips(made)
                }
            } else {
                var made: [DeviceTrack] = []
                for url in urls { made.append(try await model.makeDeviceTrack(url, index: model.extraTracks.count + made.count)) }
                if let start = Self.number(args["start"]) { for i in made.indices { made[i].start = t0 + max(0, start) } }
                let layout = (args["layout"] as? String).flatMap(MultiDeviceLayout.init(rawValue:))
                touched = made.last?.id
                _ = try await model.agentStep(made.count == 1 ? "Add Device Track" : "Add \(made.count) Device Tracks", agent: agent, group: group(args)) {
                    let wasEmpty = model.deviceTracks.isEmpty
                    model.extraTracks.append(contentsOf: made)
                    if layout != nil || args["x"] == nil {
                        model.applyLayoutWithoutCheckpoint(layout ?? (wasEmpty ? .angledPair : model.activeLayout ?? .angledPair))
                    }
                    for id in made.map(\.id) { if let i = model.extraTracks.firstIndex(where: { $0.id == id }) { try self.place(&model.extraTracks[i], args, t0: t0) } }
                }
            }
        case "set" where args["id"] == nil && args.keys.contains("visible_until"):
            // Device 1 leaves the scene after a time (nil: stays to the end), so later scenes can
            // be other devices on their own.
            let until = Self.number(args["visible_until"]).map { t0 + max(0, $0) }
            _ = try await model.agentStep("Device 1 Leaves", agent: agent, group: group(args)) { model.primaryVisibleEnd = until }
        case "set":
            let t = try track()
            var changed = t
            try place(&changed, args, t0: t0)
            let lead = model.rowLeader(t.id)?.id
            touched = t.id
            _ = try await model.agentStep("Device Track Change", agent: agent, group: group(args)) {
                if let i = model.extraTracks.firstIndex(where: { $0.id == t.id }) { model.extraTracks[i] = changed }
                if let name = (args["name"] as? String)?.trimmingCharacters(in: .whitespaces),
                   let i = model.extraTracks.firstIndex(where: { $0.id == lead }) {
                    model.extraTracks[i].label = name.isEmpty ? nil : String(name.prefix(40))
                }
            }
        case "layout":
            guard let name = args["layout"] as? String, let layout = MultiDeviceLayout(rawValue: name) else {
                throw Refusal("BAD_REQUEST", "layout is " + MultiDeviceLayout.allCases.map(\.rawValue).joined(separator: ", "))
            }
            guard !model.deviceTracks.isEmpty else { throw Refusal("BAD_REQUEST", "There's only one device: add one first.") }
            _ = try await model.agentStep("Device Layout", agent: agent, group: group(args)) { model.applyLayoutWithoutCheckpoint(layout) }
        case "delete":
            let t = try track()
            let whole = args["whole_device"] as? Bool ?? false
            _ = try await model.agentStep(whole ? "Delete Device Track" : "Delete Clip", agent: agent, group: group(args)) {
                if whole { model.removeDeviceRow(t.id) } else { model.removeDeviceTrack(t.id) }
            }
        case "ripple_delete":
            let t = try track()
            _ = try await model.agentStep("Ripple Delete", agent: agent, group: group(args)) { model.rippleDeleteDeviceClip(t.id) }
        case "move_to_row":
            let t = try track()
            let target = args["row"] as? String ?? "new"
            if target == "new" {
                guard model.clipsInRow(of: t.id) > 1 else { throw Refusal("BAD_REQUEST", "That clip is alone on its device already.") }
                _ = try await model.agentStep("Move to New Track", agent: agent, group: group(args)) { model.moveDeviceClipToNewTrack(t.id) }
            } else {
                guard let other = UUID(uuidString: target), let row = model.extraTracks.first(where: { $0.id == other })?.row,
                      model.rowsToMoveTo(t.id).contains(where: { $0.id == row }) else {
                    throw Refusal("NOT_FOUND", "row is the id of a clip on another device (list), or \"new\".")
                }
                let before = model.extraTracks.first { $0.id == t.id }?.row
                _ = try await model.agentStep("Move to Track", agent: agent, group: group(args)) { model.moveDeviceClip(t.id, toRow: row) }
                guard model.extraTracks.first(where: { $0.id == t.id })?.row != before else {
                    throw Refusal("BAD_REQUEST", "A clip on that device plays at the same time: move this one in time first.")
                }
            }
        case "close_gaps":
            let t = try track()
            guard model.rowHasGaps(t.id) else { throw Refusal("BAD_REQUEST", "That device's clips already play back to back.") }
            _ = try await model.agentStep("Close Gaps", agent: agent, group: group(args)) { model.closeGapsInRow(t.id) }
        case "split_clip":
            let t = try track(), at = try time()
            _ = try await model.agentStep("Split Clip", agent: agent, group: group(args)) {
                guard model.splitDeviceClip(t.id, at: at) != nil else {
                    throw Refusal("BAD_REQUEST", "time is inside the clip, away from its ends.")
                }
            }
        case "reorder":
            let t = try track()
            let by = Int(Self.number(args["by"]) ?? 0)
            guard by != 0, model.canMoveDeviceTrack(t.id, by: by.signum()) else { throw Refusal("BAD_REQUEST", "by is -1 (up) or 1 (down), within the devices.") }
            _ = try await model.agentStep("Move Device Track", agent: agent, group: group(args)) {
                for _ in 0..<abs(by) where model.canMoveDeviceTrack(t.id, by: by.signum()) { model.moveDeviceTrack(t.id, by: by.signum()) }
            }
        case "split":
            try await cut("Split", at: try time()) { e, t in e.split(at: t) }
        case "delete_part":
            try await cut("Delete Clip", at: try time()) { e, t in
                guard e.segments.count > 1, let i = e.segmentIndex(at: t) else { return false }
                e.delete(segment: i)
                return true
            }
        case "speed":
            guard let rate = Self.number(args["rate"]), rate >= 0.1, rate <= 8 else { throw Refusal("BAD_REQUEST", "rate is 0.1 to 8 (1 is as recorded).") }
            try await cut("Speed Change", at: try time()) { e, t in
                guard let i = e.segmentIndex(at: t), !e.segments[i].freeze else { return false }
                e.setSpeed(rate, segment: i)
                return true
            }
        case "freeze":
            let seconds = min(max(Self.number(args["seconds"]) ?? 1, 0.1), 10)
            try await cut("Freeze Frame", at: try time()) { e, t in e.freeze(at: t, seconds: seconds); return true }
        case "move":
            // A device move: the device eases from how it is to this pose and back (or holds it).
            try unlocked(model, .device)
            var target: UUID?
            if args["id"] != nil {
                let t = try track()
                guard !t.isFaceCam else { throw Refusal("BAD_REQUEST", "A face cam doesn't turn: give a device's id.") }
                target = t.id
            }
            let content = max(0.1, model.preview.trimEnd - model.preview.trimStart)
            let start = min(max(0, Self.number(args["start"] ?? args["time"]) ?? 0), max(0, content - 0.5))
            var s = CameraShot.deviceMove(start: start, duration: min(max(0.5, Self.number(args["duration"]) ?? 2), max(0.5, content - start)))
            s.deviceTrack = target
            s.hold = args["hold"] as? Bool ?? true
            var end = CameraKeyframe(at: 1)
            end.easing = .smooth
            end.yaw = Float(Self.number(args["yaw"]) ?? 0)
            end.pitch = Float(Self.number(args["pitch"]) ?? 0)
            end.roll = Float(Self.number(args["roll"]) ?? 0)
            end.panX = Float(Self.number(args["pan_x"]) ?? 0)
            end.panY = Float(Self.number(args["pan_y"]) ?? 0)
            end.zoom = Float(min(max(Self.number(args["zoom"]) ?? 1, 0.3), 3))
            s.keys[1] = end
            let made = s
            _ = try await model.agentStep(target == nil ? "Add Device Move" : "Add \(model.deviceMoveTitle(made))", agent: agent, group: group(args)) {
                model.shots.append(made)
            }
            var r = describe(model)
            r["device_move"] = Self.move(made, model)
            return r
        default:
            throw Refusal("BAD_REQUEST", "op is add, set, layout, delete, reorder, split, delete_part, speed, freeze, move or list")
        }
        var r = describe(model).merging(["devices": devices(model)]) { $1 }
        if let touched { r["touched"] = touched.uuidString }
        return r
    }

    /// Places, styles and times a device clip from an agent's arguments.
    private func place(_ t: inout DeviceTrack, _ args: [String: Any], t0: Double) throws {
        func f(_ k: String) -> Float? { Self.number(args[k]).map(Float.init) }
        if let v = f("x") { t.posX = min(max(v, -3), 3) }
        if let v = f("y") { t.posY = min(max(v, -3), 3) }
        if let v = f("z") { t.posZ = min(max(v, -4), 2) }
        if let v = f("scale") { t.scale = min(max(v, 0.1), 4) }
        if let v = f("yaw") { t.yawDeg = v }
        if let v = f("pitch") { t.pitchDeg = v }
        if let v = f("roll") { t.rollDeg = v }
        if let v = args["linked"] as? Bool { t.linked = v }
        if let v = args["hidden"] as? Bool { t.hidden = v }
        if let start = Self.number(args["start"]) { t.start = t0 + max(0, start) }
        if let d = Self.number(args["duration"]) {
            guard d >= 0.25 else { throw Refusal("BAD_REQUEST", "duration is at least 0.25 s.") }
            t.duration = d
        }
        // Which device it is, and its finish (as set_style's are for Device 1).
        if let name = args["device"] as? String {
            guard let size = Self.deviceChoices[name]?.size else {
                throw Refusal("BAD_REQUEST", "device is laptop (the OLED MacBook Pro 14), macbook-pro-14, macbook-pro-16, macbook-pro-14-notch, macbook-pro-16-notch, imac-24, studio-display, studio-display-xdr, iphone-pro, iphone-pro-max, iphone-duo, pixel-10-pro, pixel-10-pro-xl, galaxy-s26-ultra, watch, watch-ultra or watch-ultra-4 (style screen shows the recording alone).")
            }
            guard !t.isFaceCam else { throw Refusal("BAD_REQUEST", "A face cam has no device round it.") }
            t.deviceSize = size
            t.deviceColor = size.fitting(t.deviceColor)
            t.deviceModel = ""
        }
        if let name = args["device_color"] as? String {
            if name.hasPrefix("#") {
                t.clay = false
                t.customFinish = true
                t.customFinishColor = try Self.rgb(name)
            } else {
                t.clay = false
                t.customFinish = nil
                t.deviceColor = try Self.finish(name, on: t.deviceSize)
            }
        }
        if let hide = args["hide_notch"] as? Bool {
            t.hideNotch = hide ? true : nil
        }
        if let style = args["style"] as? String {
            switch style {
            case "realistic": t.flat = false; t.screenOnly = false
            case "flat": t.flat = true; t.screenOnly = false
            case "screen": t.screenOnly = true
            default: throw Refusal("BAD_REQUEST", "style is realistic, flat or screen (the recording alone, no device).")
            }
        }
    }

    /// The extra devices, top to bottom, each with its clips.
    func devices(_ model: AppModel) -> [[String: Any]] {
        let t0 = model.preview.trimStart
        return model.deviceRows.map { clips in
            let lead = model.rowLeader(clips[0].id) ?? clips[0]
            var d: [String: Any] = [
                "device": model.trackTitle(lead),
                "kind": lead.isFaceCam ? "face_cam" : "device",
                "x": Double(lead.posX), "y": Double(lead.posY), "z": Double(lead.posZ), "scale": Double(lead.scale),
                "yaw": Double(lead.yawDeg), "pitch": Double(lead.pitchDeg), "roll": Double(lead.rollDeg),
                "linked": lead.linked, "hidden": lead.hidden, "locked": model.isLocked(deviceTrack: lead.id),
                "style": lead.screenOnly == true ? "screen" : lead.flat ? "flat" : "realistic",
            ]
            if !lead.isFaceCam, lead.screenOnly != true {
                // (Several names can mean one device: the longest is the full one.)
                d["model"] = Self.deviceChoices.filter { $0.value.size == lead.deviceSize }.map(\.key).max { $0.count < $1.count }
                d["device_color"] = lead.customFinish == true
                    ? (lead.customFinishColor ?? defaultStyle.customFinishColor).hexString
                    : DeviceColor.names.first { $0.1 == lead.deviceSize.fitting(lead.deviceColor) }?.0
                if lead.hideNotch == true { d["hide_notch"] = true }
            }
            d["clips"] = clips.map { c -> [String: Any] in
                var clip: [String: Any] = ["id": c.id.uuidString, "file": c.url.path,
                                           "start": c.start - t0, "end": c.start + c.duration - t0]
                if let e = c.edits {
                    // The parts that show: within the clip's span.
                    let (lo, hi) = (c.start - t0, c.start + c.duration - t0)
                    clip["parts"] = zip(e.starts, e.segments).compactMap { s, seg -> [String: Any]? in
                        let a = max(lo, c.start - c.sourceIn + s - t0), b = min(hi, c.start - c.sourceIn + s + seg.duration - t0)
                        guard b - a > 0.01 else { return nil }
                        var p: [String: Any] = ["start": a, "end": b]
                        if seg.freeze { p["freeze"] = true } else {
                            p["source"] = [seg.sourceStart, seg.sourceEnd]
                            if seg.speed != 1 { p["speed"] = seg.speed }
                        }
                        return p
                    }
                }
                return clip
            }
            let moves = model.shots.filter { s in clips.contains { s.moves(track: $0.id) } }
            if !moves.isEmpty { d["moves"] = moves.map { Self.move($0, model) } }
            return d
        }
    }
}
