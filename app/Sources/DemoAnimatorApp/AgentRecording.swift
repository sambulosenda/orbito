import AnimatorKit
import AppKit

/// Agents record a Simulator and play the take themselves: `record` starts and stops a
/// recording as the Record menu does (and folds an iPhone Duo as its pose buttons do), and
/// `gesture` looks at the simulator's screen and taps and swipes on it, with no mouse and no
/// Simulator window. Each touch made while recording is noted where and when it landed, so the
/// take opens with its taps known, as a Mac window's does.
extension AgentBridge {
    func record(_ args: [String: Any]) async throws -> [String: Any] {
        let op = args["op"] as? String ?? ""
        switch op {
        case "sources":
            let sims = await SimulatorRecording.booted()
            return recordingStatus().merging([
                "sources": sims.map { ["source": "simulator:\($0.id)", "name": $0.name, "duo": $0.isDuo] as [String: Any] },
                "note": sims.isEmpty ? "No Simulator is running: start one in Xcode or the Simulator app (or `xcrun simctl boot <name>`)." : "start one by its source or name.",
            ]) { $1 }
        case "status":
            return recordingStatus()
        case "start":
            if let busy = recorder { throw Refusal("ALREADY_RECORDING", "\(busy.recordingDevice ?? "A screen") is being recorded: stop or cancel it first.") }
            let device = try await simulator(args["source"] as? String)
            guard let model = ActiveProject.shared.model ?? models.first else {
                throw Refusal("NO_WINDOW", "Bezelcut has no window open to record into: open one (File › New).")
            }
            // Its hands first, so the first touch of the take isn't late.
            _ = await hands(for: device)
            model.recordSimulator(device, named: (args["name"] as? String).flatMap { $0.isEmpty ? nil : $0 })
            for _ in 0..<200 where model.startingRecording { try await Task.sleep(for: .milliseconds(100)) }
            guard model.simulatorRecording != nil else {
                throw Refusal("FAILED", model.recordingStatus.isEmpty ? "\(device.name) didn't start recording." : model.recordingStatus)
            }
            return recordingStatus().merging(["note": "Play the take with gesture (look first), then record stop. The still time between touches is cut when it opens."]) { $1 }
        case "pose":
            guard let name = args["pose"] as? String, let pose = DuoPose.named(name) else {
                throw Refusal("BAD_REQUEST", "pose is \(DuoPose.names.map(\.0).joined(separator: ", ")).")
            }
            if let recording = recorder?.simulatorRecording {
                guard recording.isDuo else { throw Refusal("NOT_A_DUO", "\(recording.device.name) doesn't fold: only an iPhone Duo is posed.") }
                recording.triggerDuoPose(pose)
            } else {
                // Before the take: its starting pose.
                let device = try await simulator(args["source"] as? String)
                guard device.isDuo else { throw Refusal("NOT_A_DUO", "\(device.name) doesn't fold: only an iPhone Duo is posed.") }
                guard let hands = await hands(for: device), hands.pose(pose) else {
                    throw Refusal("FAILED", "\(device.name) couldn't be folded from here.")
                }
            }
            // The fold takes a moment (a simulator just started, seconds): back once it's made.
            try await Task.sleep(for: .milliseconds(900))
            var made = true
            if let recording = recorder?.simulatorRecording {
                for _ in 0..<120 where recording.isFolding { try await Task.sleep(for: .milliseconds(100)) }
                made = !recording.isFolding
            } else if let device = try? await simulator(args["source"] as? String), let lights = SimulatorRecording.lights(pose) {
                made = false
                for _ in 0..<40 {
                    let screens = await SimulatorHands.screens(of: device)
                    if screens.filter(\.lit).map(\.inner) == [lights] { made = true; break }
                    try await Task.sleep(for: .milliseconds(250))
                }
            }
            // The simulator can say a fold's made that it hasn't shown (one just started calls
            // both screens lit): the screen the pose lights is looked at, and waited on a while.
            if made, let lights = SimulatorRecording.lights(pose), let device = try? await simulator(recorder?.simulatorRecording?.device.id ?? args["source"] as? String),
               let hands = await hands(for: device) {
                made = false
                for _ in 0..<16 {
                    if let screen = try? await hands.screen(inner: lights), let png = try? await hands.look(at: screen, longest: 200),
                       SimulatorHands.showsSomething(png) { made = true; break }
                    try await Task.sleep(for: .milliseconds(500))
                }
            }
            return recordingStatus().merging(["pose": name, "made": made,
                                              "note": made ? "It's in the pose." : "The simulator hasn't shown the fold: gesture look shows whether it has now. If the screen stays black, the simulator is stuck: cancel the take and restart the simulator."]) { $1 }
        case "stop":
            guard let model = recorder, let recording = model.screenRecordingURL else { throw Refusal("NOT_RECORDING", "Nothing is being recorded.") }
            let clipsBefore = model.footage?.clips.count
            model.stopRecording()
            // Open once its file is finished (a foldable's pieces joined) and its first pass done,
            // or once it's on this project's timeline (a take with no touches, into a project).
            var opened: AppModel?
            for _ in 0..<900 {
                try await Task.sleep(for: .milliseconds(100))
                if let before = clipsBefore, let clips = model.footage?.clips, clips.count > before,
                   clips.contains(where: { $0.url.standardizedFileURL == recording.standardizedFileURL }) {
                    opened = model; break
                }
                if let found = models.first(where: { $0.input?.standardizedFileURL == recording.standardizedFileURL }) {
                    if found.preview.duration > 0, !found.detectingTaps { opened = found; break }
                } else if !model.recordingStatus.isEmpty {
                    throw Refusal("FAILED", model.recordingStatus)
                }
            }
            guard let opened else { throw Refusal("FAILED", "The recording didn't open in 90 s; it's at \(recording.path).") }
            return describe(opened).merging([
                "recording": recording.path,
                "taps": opened.touches.tracks.count,
                "folds": opened.foldMarkers.count,
                "note": opened === model && clipsBefore != nil
                    ? "It's on this project's timeline at the playhead: describe_project shows its clips."
                    : "It's open as this project: describe_project shows its clips (the still time already cut), taps and folds.",
            ]) { $1 }
        case "cancel":
            guard let model = recorder else { throw Refusal("NOT_RECORDING", "Nothing is being recorded.") }
            model.cancelRecording()
            return recordingStatus()
        default:
            throw Refusal("BAD_REQUEST", "op is sources, start, pose, stop, cancel or status.")
        }
    }

    func gesture(_ args: [String: Any]) async throws -> [String: Any] {
        let op = args["op"] as? String ?? ""
        let recording = recorder?.simulatorRecording
        let device: SimulatorDevice
        if let recording { device = recording.device } else { device = try await simulator(args["source"] as? String) }
        guard let hands = await hands(for: device) else {
            throw Refusal("FAILED", "\(device.name) can't be touched from here: this copy of Bezelcut was built without the iOS Simulator SDK.")
        }
        // The screen named, else the one a foldable's take is showing (a pose just asked for
        // may not have lit it yet), else the one that's lit.
        let inner: Bool? = (args["screen"] as? String).map { $0 == "inner" } ?? recording?.showsInner
        let screen: SimulatorScreen
        do { screen = try await hands.screen(inner: inner) } catch { throw Refusal("FAILED", "\(error)") }
        var result: [String: Any] = ["source": "simulator:\(device.id)", "name": device.name, "recording": recording != nil]
        if device.isDuo { result["screen"] = screen.inner ? "inner" : "outer" }
        func number(_ key: String) throws -> Double {
            guard let n = (args[key] as? NSNumber)?.doubleValue, (0...1).contains(n) else {
                throw Refusal("BAD_REQUEST", "\(key) is needed: 0 to 1 of the screen's picture (gesture look), from its top left.")
            }
            return n
        }
        // Keys go to whatever has the keyboard, not to a screen.
        if op == "type" || op == "key" {
            do {
                if op == "type" {
                    guard let text = args["text"] as? String, !text.isEmpty else { throw Refusal("BAD_REQUEST", "text is needed: what to type.") }
                    if let odd = SimulatorHands.untypeable(in: text) {
                        throw Refusal("BAD_REQUEST", "“\(odd)” can't be typed: only what a US keyboard has (letters, digits, punctuation, a line break). Nothing was typed.")
                    }
                    try await hands.type(text, apart: min(max((args["seconds"] as? NSNumber)?.doubleValue ?? 0.06, 0.01), 1))
                } else {
                    guard let key = args["key"] as? String, SimulatorHands.keys.contains(key) else {
                        throw Refusal("BAD_REQUEST", "key is \(SimulatorHands.keys.joined(separator: ", ")).")
                    }
                    try await hands.press(key)
                }
            } catch let refusal as Refusal { throw refusal } catch { throw Refusal("FAILED", "\(error)") }
            try await Task.sleep(for: .milliseconds(350))
            var result: [String: Any] = ["source": "simulator:\(device.id)", "name": device.name, "recording": recording != nil, "performed": op]
            result["note"] = "Keys go to the field that has the keyboard: tap it first. Look to see what was typed."
            return result
        }
        let made: SimulatorGesture
        switch op {
        case "look", "read":
            do {
                if op == "look" { result["png"] = try await hands.look(at: screen).base64EncodedString() }
                // What's on it by name, when it can be read (a foldable's inner screen isn't).
                if !(device.isDuo && screen.inner), let tree = try? await hands.tree() {
                    result["app"] = tree.app
                    result["elements"] = Self.listed(tree)
                } else if op == "read" {
                    throw Refusal("FAILED", "What \(device.name) shows couldn't be read: look at it instead.")
                }
                result["note"] = "x and y are 0-1 of the screen, from its top left; tap an element at its center."
                return result
            } catch let refusal as Refusal { throw refusal } catch { throw Refusal("FAILED", "\(error)") }
        case "tap":
            made = .tap(x: try number("x"), y: try number("y"))
        case "long-press":
            made = .hold(x: try number("x"), y: try number("y"), seconds: min(max((args["seconds"] as? NSNumber)?.doubleValue ?? 0.8, 0.3), 10))
        case "swipe":
            let flick = args["flick"] as? Bool ?? false
            let seconds = min(max((args["seconds"] as? NSNumber)?.doubleValue ?? (flick ? 0.22 : 0.45), 0.08), 10)
            made = .swipe(x1: try number("from_x"), y1: try number("from_y"), x2: try number("to_x"), y2: try number("to_y"), seconds: seconds, flick: flick)
        default:
            throw Refusal("BAD_REQUEST", "op is look, read, tap, long-press, swipe, type or key.")
        }
        do {
            try await hands.perform(made, on: screen) { recording?.note(touch: made.path, inner: screen.inner) }
        } catch { throw Refusal("FAILED", "\(error)") }
        // The app answers the touch over the next moments: looked at too soon it's mid-animation.
        try await Task.sleep(for: .milliseconds(350))
        result["performed"] = op
        result["note"] = "Look again before the next touch: the app may still be moving."
        return result
    }

    /// A tree's elements as agents read them: role, words, and where (0-1, rounded).
    static func listed(_ tree: SimulatorTree) -> [[String: Any]] {
        func r(_ v: CGFloat) -> Double { (Double(v) * 1000).rounded() / 1000 }
        return tree.elements.map { e in
            var one: [String: Any] = ["role": e.role, "center": [r(e.center.x), r(e.center.y)],
                                      "frame": [r(e.frame.minX), r(e.frame.minY), r(e.frame.width), r(e.frame.height)]]
            if let label = e.label { one["label"] = label }
            if let value = e.value { one["value"] = value }
            if let id = e.id { one["id"] = id }
            if e.isSelected { one["selected"] = true }
            if e.isDisabled { one["disabled"] = true }
            return one
        }
    }

    // MARK: -

    /// The window recording a screen, if one is.
    var recorder: AppModel? { models.first { $0.isRecordingScreen } }

    private func recordingStatus() -> [String: Any] {
        guard let model = recorder else { return ["recording": false] }
        var d: [String: Any] = ["recording": true, "name": model.recordingDevice ?? ""]
        if let started = model.recordingStarted { d["seconds"] = (Date().timeIntervalSince(started) * 10).rounded() / 10 }
        if let recording = model.simulatorRecording {
            d["source"] = "simulator:\(recording.device.id)"
            d["duo"] = recording.isDuo
        }
        return d
    }

    /// The running simulator `named` (its source, UDID or name); the only one when none is named.
    func simulator(_ named: String?) async throws -> SimulatorDevice {
        let sims = await SimulatorRecording.booted()
        guard !sims.isEmpty else { throw Refusal("NO_SIMULATOR", "No Simulator is running: start one in Xcode or the Simulator app.") }
        guard let named, !named.isEmpty else {
            guard sims.count == 1 else {
                throw Refusal("AMBIGUOUS_SOURCE", "\(sims.count) Simulators are running: name one as source (\(sims.map(\.name).joined(separator: ", "))).")
            }
            return sims[0]
        }
        let id = named.hasPrefix("simulator:") ? String(named.dropFirst(10)) : named
        guard let found = sims.first(where: { $0.id.caseInsensitiveCompare(id) == .orderedSame })
            ?? sims.first(where: { $0.name.caseInsensitiveCompare(named) == .orderedSame }) else {
            throw Refusal("NO_SUCH_SOURCE", "No running Simulator is “\(named)”. Running: \(sims.map(\.name).joined(separator: ", ")).")
        }
        return found
    }

    /// The hands on `device`, started the first time they're wanted.
    func hands(for device: SimulatorDevice) async -> SimulatorHands? {
        if let have = hands[device.id], have.isRunning { return have }
        let made = await SimulatorHands(device)
        hands[device.id] = made
        return made
    }
}
