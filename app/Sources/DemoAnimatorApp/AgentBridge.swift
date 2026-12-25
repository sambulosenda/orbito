import AnimatorKit
import AppKit

/// Lets agents (the agent server, bezelcut-mcp) work on the projects open in Bezelcut's windows, as
/// Matte lets its agents: they read a window's project as it stands, and each change they make
/// is one undo step in that window, named for them ("Claude: Add Title"), which their own Undo
/// takes back and which never takes back the user's. They reach the app over AgentLink.
///
/// Settings › AI & MCP Server turns it off. The App Store's copy has no agent server and doesn't
/// listen; nor does the screenshot harness.
@MainActor
final class AgentBridge {
    static let shared = AgentBridge()
    static let enabledKey = "agentsWorkOnOpenProjects"
    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }

    private var server: AgentLink.Server?
    /// The hands on each simulator an agent has touched, by its UDID (see AgentRecording).
    var hands: [String: SimulatorHands] = [:]
    /// Where each agent last saw each window's project (see AgentContext).
    var marks: [Mark: AppModel.Snapshot] = [:]

    /// Listens while agents may work on open projects, and stops when they may not.
    func update() {
        let wanted = Self.enabled && !FileAccess.sandboxed && !AppModel.harness
        if wanted, server == nil {
            let url = AgentLink.socketURL(bundleID: Bundle.main.bundleIdentifier ?? AgentLink.mainBundleID)
            let server = AgentLink.Server(url: url) { line, reply in
                Task { @MainActor in reply(await AgentBridge.shared.answer(line)) }
            }
            do {
                try server.start()
                self.server = server
                documentLog.info("agents can reach this copy at \(url.path, privacy: .public)")
            } catch {
                documentLog.error("agents can't reach this copy: \(String(describing: error), privacy: .public)")
            }
        } else if !wanted, let server {
            server.stop()
            self.server = nil
        }
    }

    func stop() {
        server?.stop()
        server = nil
    }

    // MARK: Requests

    struct Refusal: Error {
        var code: String
        var message: String
        init(_ code: String, _ message: String) {
            self.code = code
            self.message = message
        }
    }

    func answer(_ line: Data) async -> Data {
        var reply: [String: Any]
        do {
            guard let request = try JSONSerialization.jsonObject(with: line) as? [String: Any],
                  let op = request["op"] as? String else { throw Refusal("BAD_REQUEST", "not a request") }
            let args = request["args"] as? [String: Any] ?? [:]
            let agent = (request["agent"] as? String).flatMap { $0.isEmpty ? nil : String($0.prefix(40)) } ?? "Agent"
            // A call on a named window reports what the user changed there since this agent's
            // last call on it, and is where it last saw it from then on.
            let model = args["project"] is String ? try? window(args) : nil
            let changes = model.flatMap { userChanges(in: $0, agent: agent) }
            var result = try await perform(op, args: args, agent: agent)
            if let changes { result.merge(changes) { $1 } }
            if let model { remember(model, agent: agent) }
            reply = ["ok": true, "result": result]
        } catch let refusal as Refusal {
            reply = ["ok": false, "code": refusal.code, "error": refusal.message]
        } catch let error as AppModel.AgentStepError {
            switch error {
            case .userEditedSince(let step):
                reply = ["ok": false, "code": "USER_EDITED_SINCE", "error": "The newest step (\(step)) is the user's own; it's left alone."]
            case .nothingToUndo: reply = ["ok": false, "code": "NOTHING_TO_UNDO", "error": "There's nothing to undo."]
            case .nothingToRedo: reply = ["ok": false, "code": "NOTHING_TO_REDO", "error": "There's nothing to redo."]
            }
        } catch {
            reply = ["ok": false, "code": "FAILED", "error": "\(error)"]
        }
        return (try? JSONSerialization.data(withJSONObject: Self.json(reply))) ?? Data(#"{"ok":false,"code":"FAILED","error":"unencodable"}"#.utf8)
    }

    private func perform(_ op: String, args: [String: Any], agent: String) async throws -> [String: Any] {
        switch op {
        case "status":
            return status()
        case "open":
            return try await open(args)
        case "project":
            let model = try window(args)
            guard let file = model.projectFile(savedIn: model.document?.fileURL?.deletingLastPathComponent()) else {
                throw Refusal("NO_VIDEO", "This window has no recording or screenshot open yet.")
            }
            // What was tapped (the control under each tap, read off the screen), in video seconds.
            let t0 = model.preview.trimStart
            let tapped: [[String: Any]] = model.tapTargets.compactMap { target in
                guard let at = model.editedTime(ofSource: target.sourceTime) else { return nil }
                var d: [String: Any] = ["time": at - t0, "area": [target.rect.minX, target.rect.minY, target.rect.width, target.rect.height].map(Double.init)]
                if let words = target.text { d["text"] = words }
                return d
            }
            var more: [String: Any] = ["json": String(decoding: try file.encoded(), as: UTF8.self), "tapped": tapped]
            // The music's shape (tempo, bars, how loud each is, drops), where it has a beat.
            if let music = model.musicShape { more["music"] = music }
            return describe(model).merging(more) { $1 }
        case "review":
            // The app's own review, the one Polish fixes against: what an agent hears and what
            // Polish does always agree.
            let model = try window(args)
            guard model.input != nil else { throw Refusal("NO_VIDEO", "This window has no recording open yet.") }
            let others = (args["export_shapes"] as? [String] ?? []).compactMap(OutputAspect.init(rawValue:)).filter { $0 != model.aspect }
            let issues = await model.fullReview(exportShapes: others.isEmpty ? nil : [model.aspect] + others)
            return describe(model).merging([
                "issues": issues.map { i -> [String: Any] in
                    var d: [String: Any] = ["kind": i.kind.rawValue, "start": i.start, "end": i.end, "aspect": i.aspect.rawValue, "message": i.message]
                    switch i.target {
                    case .title(let id): d["titleId"] = id.uuidString
                    case .shot(let id): d["cameraMoveId"] = id.uuidString
                    case .captions: d["captions"] = true
                    case .callout(let id): d["calloutId"] = id.uuidString
                    case nil: break
                    }
                    return d
                },
                "total": model.preview.cardTiming.total,
            ]) { $1 }
        case "user_context":
            let model = try window(args)
            return describe(model).merging(userContext(model)) { $1 }
        case "navigate":
            let model = try window(args)
            try navigate(model, args)
            return describe(model).merging(userContext(model)) { $1 }
        case "progress":
            let model = try window(args)
            try progress(model, args, agent: agent)
            return describe(model)
        case "record":
            return try await record(args)
        case "gesture":
            return try await gesture(args)
        case "make_for_app":
            return try await makeForApp(args, agent: agent)
        case "code_clip":
            let before = Dictionary(uniqueKeysWithValues: models.map { (ObjectIdentifier($0), $0.revision) })
            var result = try await codeClip(args, agent: agent)
            if ["create", "update", "edit"].contains(args["op"] as? String ?? "") {
                result["changed"] = models.contains { m in before[ObjectIdentifier(m)].map { m.revision != $0 } ?? true }
            }
            return result
        case "undo", "redo":
            let model = try window(args, change: true)
            let count = min(max((args["steps"] as? NSNumber)?.intValue ?? 1, 1), 20)
            var done: [String] = []
            for _ in 0..<count {
                do {
                    done.append(op == "undo" ? try model.agentUndo() : try model.agentRedo())
                } catch where !done.isEmpty {
                    break
                }
            }
            return describe(model).merging(["done": done]) { $1 }
        default:
            let before = Dictionary(uniqueKeysWithValues: models.map { (ObjectIdentifier($0), $0.revision) })
            if var result = try await edit(op, args: args, agent: agent) {
                // Whether it made a step: a change to what's already so makes none. Each window
                // against itself: one closing meanwhile (a blank one as a project opens) mustn't
                // cancel out the step made in another, as a sum of them all did.
                if op != "save", args["op"] as? String != "list" {
                    result["changed"] = models.contains { m in before[ObjectIdentifier(m)].map { m.revision != $0 } ?? false }
                }
                return result
            }
            throw Refusal("UNKNOWN_OP", "Bezelcut doesn't know “\(op)”. Update Bezelcut, or the agent server, so both are the same version.")
        }
    }

    // MARK: Windows

    /// Optional override used by unit tests to inject `AppModel` instances without opening NSWindows.
    var testModels: [AppModel]?
    var models: [AppModel] { testModels ?? ProjectDocumentController.current.projects.map(\.model) }

    /// The window `args["project"]` names: "live" (the one window with a video in it) or
    /// "live:<id>". With `change`, `expected_revision` (when given) must still be its revision.
    func window(_ args: [String: Any], change: Bool = false) throws -> AppModel {
        let name = (args["project"] as? String) ?? "live"
        let model: AppModel
        if name == "live" {
            let open = models.filter { $0.input != nil }
            guard !open.isEmpty else { throw Refusal("NO_PROJECT", "No window in Bezelcut has a recording open. Open one (open_project, or File › Open).") }
            guard open.count == 1 else {
                throw Refusal("AMBIGUOUS_PROJECT", "\(open.count) windows have recordings open: name one, as \(open.map { "live:\($0.agentID) (\(title($0)))" }.joined(separator: ", ")).")
            }
            model = open[0]
        } else if name.hasPrefix("live:"), let found = models.first(where: { $0.agentID == name.dropFirst(5).lowercased() }) {
            model = found
        } else {
            throw Refusal("NO_SUCH_PROJECT", "No open window is “\(name)”. bezelcut_status lists them.")
        }
        if change, let expected = (args["expected_revision"] as? NSNumber)?.intValue, expected != model.revision {
            throw Refusal("STALE_STATE", "The project has changed since revision \(expected) (it's at \(model.revision) now): look again before changing it.")
        }
        return model
    }

    private func title(_ model: AppModel) -> String {
        model.document?.displayName ?? model.fileName
    }

    /// A window as an agent sees it.
    func describe(_ model: AppModel) -> [String: Any] {
        var d: [String: Any] = [
            "project": "live:\(model.agentID)",
            "name": title(model),
            "revision": model.revision,
            "has_video": model.input != nil,
            "front": ActiveProject.shared.model === model,
            "edited": model.document?.isDocumentEdited ?? false,
        ]
        if let url = model.document?.fileURL { d["path"] = url.path }
        if model.input != nil {
            d["aspect"] = model.aspect.rawValue
            if model.aspect == .custom {
                d["custom_size"] = [model.customSize.width, model.customSize.height]
            }
            if let outer = model.outerVideo {
                d["outer_video"] = outer.path
                d["outer_video_offset"] = model.outerVideoOffset
            }
            if let a = model.recordingAccent {
                d["accent"] = String(format: "#%02X%02X%02X", Int((a.r * 255).rounded()), Int((a.g * 255).rounded()), Int((a.b * 255).rounded()))
            }
            d["length"] = (model.outputLength * 1000).rounded() / 1000
            // With cards, the file runs longer than the video the times here count along.
            let whole = model.preview.cardTiming.total
            if whole > model.outputLength + 0.01 { d["length_with_cards"] = (whole * 1000).rounded() / 1000 }
            d["undo"] = model.canUndo ? model.undoTitle : nil
        }
        return d
    }

    private func status() -> [String: Any] {
        let info = Bundle.main.infoDictionary ?? [:]
        let windows = models.map(describe)
        let open = models.filter { $0.input != nil }
        let kit = AppWide.shared.presets.brand ?? BrandKit()
        return [
            "app": ["name": "Bezelcut", "version": info["CFBundleShortVersionString"] ?? "", "build": info["CFBundleVersion"] ?? ""],
            "windows": windows,
            // The user's brand kit (set_style apply_brand puts a video in it); null: none set up.
            "brand_kit": kit.isEmpty ? NSNull() : Self.brandKit(kit),
            "note": open.count == 1 ? "project \"live\" is \(title(open[0]))"
                : open.isEmpty ? "No window has a recording open: open_project opens one."
                : "Several windows are open: name one as its project (\"live:<id>\").",
        ]
    }

    /// Opens a project, recording or screenshot in a window of its own (or finds the window it's
    /// already in), and waits until it's ready to work on.
    func open(_ args: [String: Any]) async throws -> [String: Any] {
        guard let path = args["path"] as? String, !path.isEmpty else { throw Refusal("BAD_REQUEST", "path is needed") }
        let url = URL(fileURLWithPath: path).standardizedFileURL
        guard FileManager.default.fileExists(atPath: url.path) else { throw Refusal("NOT_FOUND", "Nothing is at \(path).") }
        let controller = ProjectDocumentController.current
        // Already open: as a project, or as a recording in a window not yet saved.
        if let already = controller.projects.first(where: {
            $0.fileURL?.standardizedFileURL == url || ($0.fileURL == nil && $0.model.input?.standardizedFileURL == url)
        }) {
            return describe(already.model)
        }
        let document: NSDocument? = await withCheckedContinuation { done in
            controller.openDocument(withContentsOf: url, display: true) { document, _, _ in done.resume(returning: document) }
        }
        guard let model = (document as? ProjectDocument)?.model else { throw Refusal("FAILED", "Bezelcut couldn't open \(url.lastPathComponent).") }
        // Ready once the recording is loaded and its first pass (taps, pauses) is done; a saved
        // project, once it's all on screen (a change made sooner was dropped as its history began:
        // a template set straight after opening came back "changed: false" and half applied).
        for _ in 0..<300 where model.input == nil || model.preview.duration == 0 || model.detectingTaps || model.isLoadingProject {
            try await Task.sleep(for: .milliseconds(100))
        }
        guard model.input != nil else { throw Refusal("FAILED", "\(url.lastPathComponent) didn't open in 30 s.") }
        return describe(model)
    }

    /// What JSONSerialization takes: Doubles that aren't numbers become null.
    private static func json(_ value: Any) -> Any {
        switch value {
        case let d as [String: Any]: return d.compactMapValues { json($0) }
        case let a as [Any]: return a.map(json)
        case let x as Double: return x.isFinite ? x : NSNull()
        case let x as Float: return x.isFinite ? Double(x) : NSNull()
        default: return value
        }
    }
}
