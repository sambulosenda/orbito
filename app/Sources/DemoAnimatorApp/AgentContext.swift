import AnimatorKit
import AppKit

/// What an agent says it's doing between its calls: one line in the window's toolbar.
struct AgentProgress: Equatable {
    var agent: String
    var step: String
    var phase: String?
    var since: Date
}

/// The user's side of a live project, for agents: what they have selected and are looking at
/// (user_context), taking them to something (navigate), saying what the agent is doing
/// (progress), and what the user changed since the agent last looked.
extension AgentBridge {
    // MARK: What the user changed since

    /// Every answer about a window carries the steps the user made there since this agent's last
    /// call on it, so an agent never edits over a change it didn't see.
    func userChanges(in model: AppModel, agent: String) -> [String: Any]? {
        let key = Mark(model: ObjectIdentifier(model), agent: agent)
        guard let mark = marks[key] else { return nil }
        guard let steps = model.userSteps(since: mark) else {
            return ["user_changes_since_last_read": ["The project changed further back than its undo history reaches: read it again."]]
        }
        return steps.isEmpty ? nil : ["user_changes_since_last_read": steps]
    }

    func remember(_ model: AppModel, agent: String) {
        marks[Mark(model: ObjectIdentifier(model), agent: agent)] = model.agentMark()
    }

    // MARK: user_context

    func userContext(_ model: AppModel) -> [String: Any] {
        let t0 = model.preview.trimStart
        func secs(_ x: Double) -> Double { (x * 1000).rounded() / 1000 }
        var selected: [[String: Any]] = []
        if let i = model.selectedClip, let e = model.edits, e.segments.indices.contains(i) {
            let seg = e.segments[i], start = e.starts[i] - t0
            selected.append(["kind": seg.isGap ? "gap" : "clip", "id": seg.id.uuidString, "start": secs(start), "end": secs(start + seg.duration)])
        }
        for s in model.allSelected {
            var d: [String: Any]
            switch s {
            case .title(let id):
                guard let t = model.titles.first(where: { $0.id == id }) else { continue }
                d = ["kind": "title", "id": id.uuidString, "text": t.text, "start": secs(t.start), "end": secs(t.start + t.duration)]
            case .callout(let id):
                guard let c = model.callouts.first(where: { $0.id == id }) else { continue }
                d = ["kind": "callout", "id": id.uuidString, "start": secs(c.start), "end": secs(c.start + c.duration)]
            case .shot(let id):
                guard let m = model.shots.first(where: { $0.id == id }) else { continue }
                d = ["kind": "camera_move", "id": id.uuidString, "name": m.displayTitle, "start": secs(m.start), "end": secs(m.start + m.duration)]
            case .caption(let id):
                guard let c = model.captions.cues.first(where: { $0.id == id }) else { continue }
                d = ["kind": "caption", "id": id.uuidString, "text": c.text, "start": secs(c.start - t0), "end": secs(c.end - t0)]
            case .audio(let id):
                guard let c = model.audio.clips.first(where: { $0.id == id }) else { continue }
                d = ["kind": "audio", "id": id.uuidString, "start": secs(c.start), "end": secs(c.start + model.length(of: c))]
            case .censor(let id): d = ["kind": "blur", "id": id.uuidString]
            case .hand(let id): d = ["kind": "hand", "id": id.uuidString]
            case .typing(let id): d = ["kind": "typing", "id": id.uuidString]
            case .deviceTrack(let id): d = ["kind": "device", "id": id.uuidString]
            case .tap(let at): d = ["kind": "tap", "time": secs(at - t0)]
            case .music: d = ["kind": "music"]
            case .card(let kind): d = ["kind": "card", "card": "\(kind)"]
            case .rotation(let id): d = ["kind": "rotation", "id": id.uuidString]
            case .fold(let id): d = ["kind": "fold", "id": id.uuidString]
            case .cover: d = ["kind": "cover_screen"]
            }
            selected.append(d)
        }
        var busy: [String] = []
        if model.isExporting { busy.append("exporting") }
        if model.polishing { busy.append("polishing") }
        if model.canvasDragging { busy.append("dragging on the canvas") }
        if model.editingTitle != nil { busy.append("typing a title") }
        if let a = model.activity { busy.append(a.title.lowercased()) }
        if NSApp?.keyWindow?.firstResponder is NSTextView, model.editingTitle == nil { busy.append("typing") }
        var d: [String: Any] = [
            "playhead": secs(model.preview.time - t0),
            "playing": model.preview.isPlaying,
            "selected": selected,
            "mode": "\(model.mode)",
            // With nothing selected, the third tab shows the video's settings.
            "inspector": !model.showInspector ? "hidden"
                : model.inspectorTab == .item && selected.isEmpty ? "video" : Self.tabName(model.inspectorTab),
            "busy": busy,
            "front": ActiveProject.shared.model === model && (NSApp?.isActive ?? false),
        ]
        // The timeline shows in Edit only.
        if model.mode == .edit, let seen = model.timelineSeen { d["timeline_in_view"] = [secs(seen.start - t0), secs(seen.end - t0)] }
        d["note"] = busy.isEmpty ? "The user isn't busy: changes show at once."
            : "The user is busy (\(busy.joined(separator: ", "))): keep changes small, or wait."
        return d
    }

    private static func tabName(_ tab: InspectorTab) -> String {
        switch tab {
        case .canvas: return "canvas"
        case .scene: return "scene"
        case .item: return "selected item"
        case .notes: return "notes"
        }
    }

    // MARK: navigate

    /// Moves the playhead, selects things and brings them into view. Changes nothing in the
    /// project and is no undo step.
    func navigate(_ model: AppModel, _ args: [String: Any]) throws {
        let t0 = model.preview.trimStart
        var reveal: Double?
        if let ids = args["ids"] as? [String], !ids.isEmpty {
            var picks: [Selection] = []
            var clip: Int?
            for name in ids {
                guard let id = UUID(uuidString: name) else { throw Refusal("NOT_FOUND", "“\(name)” isn't an id: describe_project lists them.") }
                if let i = model.edits?.segments.firstIndex(where: { $0.id == id }), let e = model.edits {
                    clip = i
                    reveal = reveal ?? e.starts[i]
                } else if let t = model.titles.first(where: { $0.id == id }) {
                    picks.append(.title(id)); reveal = reveal ?? t.start + t0
                } else if let c = model.callouts.first(where: { $0.id == id }) {
                    picks.append(.callout(id)); reveal = reveal ?? c.start + t0
                } else if let m = model.shots.first(where: { $0.id == id }) {
                    picks.append(.shot(id)); reveal = reveal ?? m.start + t0
                } else if let c = model.captions.cues.first(where: { $0.id == id }) {
                    picks.append(.caption(id)); reveal = reveal ?? c.start
                } else if let c = model.audio.clips.first(where: { $0.id == id }) {
                    picks.append(.audio(id)); reveal = reveal ?? c.start + t0
                } else if model.censors.contains(where: { $0.id == id }) {
                    picks.append(.censor(id))
                } else if model.deviceTracks.contains(where: { $0.id == id }) {
                    picks.append(.deviceTrack(id))
                } else {
                    throw Refusal("NOT_FOUND", "Nothing in this project has the id \(name): describe_project lists them.")
                }
            }
            if model.mode == .style { model.mode = .edit }
            if let first = picks.first {
                model.select(first)
                model.extendingSelection = true
                model.alsoSelected = Array(picks.dropFirst())
                model.extendingSelection = false
            } else if let clip {
                model.select(nil)
                model.selectedClip = clip
            }
        }
        if let t = Self.number(args["time"]) {
            let at = min(max(t0 + t, 0), model.preview.duration)
            if model.preview.isPlaying { model.preview.pause() }
            model.preview.seek(to: at)
            reveal = at
        } else if let reveal, !(model.preview.isPlaying) {
            // Selecting something puts the playhead on it, as clicking it would show it.
            if reveal < (model.timelineSeen?.start ?? 0) + t0 || reveal > (model.timelineSeen?.end ?? .infinity) + t0 {
                model.preview.seek(to: min(max(reveal, 0), model.preview.duration))
            }
        }
        model.revealTime = reveal
    }

    // MARK: progress

    /// One line in the window about what the agent is doing; `done` clears it.
    func progress(_ model: AppModel, _ args: [String: Any], agent: String) throws {
        if (args["done"] as? Bool) == true {
            model.agentProgress = nil
            return
        }
        guard let step = (args["step"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !step.isEmpty else {
            throw Refusal("BAD_REQUEST", "step is needed: what you're doing now, one short line.")
        }
        let phase = (args["phase"] as? String).flatMap { ["plan", "edit", "review", "export"].contains($0) ? $0 : nil }
        let shown = AgentProgress(agent: agent, step: String(step.prefix(120)), phase: phase, since: .now)
        model.agentProgress = shown
        // Gone by itself if the agent stops without saying so.
        Task { @MainActor [weak model] in
            try? await Task.sleep(for: .seconds(180))
            if model?.agentProgress == shown { model?.agentProgress = nil }
        }
    }

    struct Mark: Hashable {
        var model: ObjectIdentifier
        var agent: String
    }
}
