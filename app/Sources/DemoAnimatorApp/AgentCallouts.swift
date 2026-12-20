import AnimatorKit
import CoreGraphics
import Foundation

/// Callouts agents add to a window's project (see AgentBridge): each one rings a control on the
/// device's screen and names it beside the device, pinned to it as the device and camera move.
/// Times are seconds of the video from its in point; areas fractions of the recorded screen.
extension AgentBridge {
    func editCallout(_ args: [String: Any], agent: String) async throws -> [String: Any] {
        let model = try window(args, change: true)
        let op = args["op"] as? String ?? "list"
        if op == "list" { return describe(model).merging(["callouts": model.callouts.map(Self.callout)]) { $1 } }
        try unlocked(model, .titles)
        let content = max(0.1, model.preview.trimEnd - model.preview.trimStart)
        var touched: [UUID] = []
        switch op {
        case "label_taps":
            let taps = await model.tapsWithControls()
            let made = CalloutRenderer.fromTaps(taps, length: content).map { c -> Callout in
                var c = c
                if let s = args["style"] as? String, let style = CalloutStyle(rawValue: s), c.style != .outline { c.style = style }
                return c
            }
            guard !made.isEmpty else {
                throw Refusal("NOTHING_TO_DO", model.touches.isEmpty ? "The recording has no taps (edit_recording op tap adds them)."
                    : "None of the taps landed on a control a callout can point at.")
            }
            touched = made.map(\.id)
            _ = try await model.agentStep("Label Every Tap", agent: agent, group: group(args)) { model.callouts = made }
        case "add":
            var c = Callout()
            c.start = min(max(0, Self.number(args["time"]) ?? 0), max(0, content - 0.3))
            c.duration = min(2.5, max(0.3, content - c.start))
            c.rect = try await area(args, model: model, at: c.start)
            if let text = args["text"] as? String { c.text = text }
            try apply(args, to: &c, content: content)
            let made = c
            touched = [made.id]
            _ = try await model.agentStep("Add Callout", agent: agent, group: group(args)) {
                model.callouts.append(made)
                model.callouts.sort { $0.start < $1.start }
            }
        case "set":
            let ids = try targets(args, in: model.callouts.map(\.id))
            var changed = model.callouts
            for i in changed.indices where ids.contains(changed[i].id) {
                if args["area"] != nil || args["words"] != nil || args["tap_time"] != nil {
                    changed[i].rect = try await area(args, model: model, at: changed[i].start)
                }
                if let text = args["text"] as? String { changed[i].text = text }
                try apply(args, to: &changed[i], content: content)
            }
            touched = ids
            _ = try await model.agentStep("Callout Change", agent: agent, group: group(args)) {
                model.callouts = changed.sorted { $0.start < $1.start }
            }
        case "delete":
            let ids = try targets(args, in: model.callouts.map(\.id))
            _ = try await model.agentStep(ids.count == 1 ? "Delete Callout" : "Delete \(ids.count) Callouts", agent: agent,
                                          group: group(args)) { model.callouts.removeAll { ids.contains($0.id) } }
        default:
            throw Refusal("BAD_REQUEST", "op is add, set, delete, list or label_taps")
        }
        var r = describe(model)
        r["callouts"] = model.callouts.filter { touched.contains($0.id) }.map(Self.callout)
        return r
    }

    /// The control a callout points at: `area` ([x, y, w, h] of the recorded screen), the
    /// `words` on screen at `time`, or what the tap nearest `tap_time` hit.
    private func area(_ args: [String: Any], model: AppModel, at time: Double) async throws -> CGRect {
        if let a = args["area"] as? [Any] {
            let v = a.compactMap(Self.number)
            guard v.count == 4, v.allSatisfy(\.isFinite), v[2] > 0, v[3] > 0 else {
                throw Refusal("BAD_REQUEST", "area is [x, y, width, height], fractions of the recorded screen from its top left.")
            }
            return CGRect(x: v[0], y: v[1], width: v[2], height: v[3])
        }
        if let words = args["words"] as? String {
            let at = Self.number(args["time"]) ?? time
            let frames = await model.preview.videoFrames(at: [model.preview.trimStart + at], maxSize: 1400)
            guard let frame = frames.first ?? nil else { throw Refusal("NOT_FOUND", "Couldn't read the screen at \(at) s.") }
            let found = await Task.detached(priority: .userInitiated) { TapTargets.find(words, in: frame) }.value
            guard let rect = found else {
                throw Refusal("NOT_FOUND", "“\(words)” isn't on the screen at \(at) s (analyze_recording lists what each screen says).")
            }
            return rect
        }
        if let tapTime = Self.number(args["tap_time"]) {
            let taps = await model.tapsWithControls()
            guard let tap = taps.min(by: { abs($0.time - tapTime) < abs($1.time - tapTime) }), abs(tap.time - tapTime) < 0.5 else {
                throw Refusal("NOT_FOUND", "No tap on a control near \(tapTime) s (describe_project lists the taps).")
            }
            return tap.target.rect
        }
        throw Refusal("BAD_REQUEST", "Say what it points at: area, words (on screen at time) or tap_time.")
    }

    /// The callout's settings named in `args`, onto `c`.
    private func apply(_ args: [String: Any], to c: inout Callout, content: Double) throws {
        if let start = Self.number(args["start"] ?? args["time"]) {
            c.start = min(max(0, start), max(0, content - 0.3))
            c.duration = min(c.duration, max(0.3, content - c.start))
        }
        if let d = Self.number(args["duration"]) { c.duration = d }
        if let end = Self.number(args["end"]) { c.duration = end - c.start }
        guard c.duration >= 0.3 else { throw Refusal("BAD_REQUEST", "A callout shows for at least 0.3 s.") }
        c.duration = min(c.duration, max(0.3, content - c.start))
        if let s = args["style"] as? String {
            guard let style = CalloutStyle(rawValue: s) else { throw Refusal("BAD_REQUEST", "style is label, outline or spotlight") }
            c.style = style
        }
        if let s = args["side"] as? String {
            guard let side = CalloutSide(rawValue: s) else { throw Refusal("BAD_REQUEST", "side is auto, left, right, above or below") }
            c.side = side
        }
        if let col = args["color"] as? String { c.color = try Self.rgb(col) }
        if c.style != .outline, c.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw Refusal("BAD_REQUEST", "A \(c.style.rawValue) callout needs text (or style outline).")
        }
        c.clamp()
    }

    static func callout(_ c: Callout) -> [String: Any] {
        let r = c.rect
        return ["id": c.id.uuidString, "text": c.text, "time": c.start, "duration": c.duration, "style": c.style.rawValue,
                "side": c.side.rawValue, "area": [r.minX, r.minY, r.width, r.height].map { (Double($0) * 1000).rounded() / 1000 },
                "color": String(format: "#%02X%02X%02X", Int((c.color.r * 255).rounded()), Int((c.color.g * 255).rounded()),
                                Int((c.color.b * 255).rounded()))]
    }
}
