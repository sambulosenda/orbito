import AnimatorKit
import AppKit

/// Videos of an app with no one playing it: Orbito gets the app onto a simulator and readies
/// it, finds what to show by reading its screens (TakePlanner: its main button, its tabs),
/// records a clean take of that, and makes a finished video of the take for each destination.
extension AgentBridge {
    /// What a run found and made, step by step, for whoever asked.
    struct ZeroTouchLog {
        var log: [String] = []
        var files: [String] = []
        var notes: [String] = []
    }

    func makeForApp(_ args: [String: Any], agent: String, progress: ((String) -> Void)? = nil) async throws -> [String: Any] {
        guard recorder == nil else { throw Refusal("ALREADY_RECORDING", "Something is being recorded: stop or cancel it first.") }
        let device = try await simulator(args["source"] as? String)
        var run = ZeroTouchLog()
        /// What it did, for the reply. (`progress` tells the app, as it happens, in its words.)
        func say(_ line: String) { run.log.append(line); NSLog("Zero touch: %@", line) }

        // The app: built from its project, installed from its .app, or already there.
        let bundle: String
        if let path = args["project"] as? String, !path.isEmpty {
            let project = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Orbito/Builds")
            let key = project.deletingPathExtension().lastPathComponent
            do {
                let app = try await SimulatorApps.build(project, scheme: args["scheme"] as? String, for: device,
                                                        into: caches.appendingPathComponent(key), log: caches.appendingPathComponent(key + ".log"))
                bundle = try await SimulatorApps.install(app, on: device)
            } catch { throw Refusal("BUILD_FAILED", "\(error)") }
            say("built and installed \(bundle)")
        } else if let path = args["app_path"] as? String, !path.isEmpty {
            do { bundle = try await SimulatorApps.install(URL(fileURLWithPath: (path as NSString).expandingTildeInPath), on: device) } catch { throw Refusal("FAILED", "\(error)") }
            say("installed \(bundle)")
        } else if let id = args["bundle_id"] as? String, !id.isEmpty {
            bundle = id
        } else {
            throw Refusal("BAD_REQUEST", "Name the app: bundle_id (installed on the simulator), project (an Xcode project to build) or app_path (a built .app).")
        }
        let installed = (try? await SimulatorApps.installed(on: device)) ?? []
        guard let app = installed.first(where: { $0.bundleID == bundle }) else {
            throw Refusal("NOT_FOUND", "\(bundle) isn't installed on \(device.name).")
        }
        guard let hands = await hands(for: device) else {
            throw Refusal("FAILED", "\(device.name) can't be touched from here: this copy of Orbito was built without the iOS Simulator SDK.")
        }
        let screen: SimulatorScreen
        do { screen = try await hands.screen() } catch { throw Refusal("FAILED", "\(error)") }

        // Ready: Apple's status bar, every permission granted, where it is.
        var location: (Double, Double)?
        if let text = args["location"] as? String {
            let parts = text.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            if parts.count == 2 { location = (parts[0], parts[1]) }
        }
        // An app that uses where it is waits for a place: with none given, a city centre with
        // streets, shops and transit round it (Union Square, San Francisco). (Apple Park, the
        // Simulator's own, is a campus: a walking app found no route there.)
        if location == nil, SimulatorApps.usesLocation(app) {
            location = (37.7880, -122.4075)
            run.log.append("put \(device.name) in central San Francisco: \(app.name) uses its location (give location to choose)")
        }
        progress?("Getting \(app.name) ready on \(device.name)")
        await SimulatorApps.stage(device, for: bundle, location: location)
        defer { Task { await SimulatorApps.unstage(device) } }
        say("set the status bar to 9:41 and granted \(app.name) its permissions")

        // `fresh`: its data wiped once, before exploring, so it opens as on its first launch (its
        // free uses, onboarding). Asked for only: it signs the app out and loses what's in it.
        var wipe = args["fresh"] as? Bool ?? false
        func open() async throws -> SimulatorTree {
            do { try await SimulatorApps.launch(bundle, on: device, fresh: wipe) } catch { throw Refusal("FAILED", "\(error)") }
            if wipe {
                wipe = false
                say("started \(app.name) with its data wiped")
                // Wiping took its permissions too: granted again (which reopens it).
                await SimulatorApps.stage(device, for: bundle, location: location)
            }
            try await Task.sleep(for: .seconds(1.5))
            let first = try await read()
            // A phone's app drawn sideways: the Simulator's been turned (Orbito can't turn an
            // iPhone back), and every video would show the phone lying on its side.
            if !device.isDuo, device.name.localizedCaseInsensitiveContains("iphone"), TakePlanner.isSideways(first) {
                say("stopped: \(device.name) is turned on its side")
                throw Refusal("TURNED", "\(device.name) is turned on its side, so \(app.name) is drawn sideways. Turn it upright in Simulator (Device > Rotate Left or Right) and try again.")
            }
            return first
        }
        /// The screen now. A system alert over the app (a permission it asks for, though granted)
        /// is answered Allow first: it's not the app, and nothing in a take should be an alert.
        func read() async throws -> SimulatorTree {
            for _ in 0..<3 {
                let tree: SimulatorTree
                do { tree = try await hands.tree() } catch { throw Refusal("FAILED", "\(error)") }
                // The App Store's sign-in or purchase sheet: backed out of (Cancel), and the run
                // stops. Nothing here buys or signs in.
                if tree.app != bundle, TakePlanner.storeSheet(tree) {
                    if let cancel = tree.elements.first(where: { $0.isTappable && ["cancel", "not now", "close"].contains(($0.label ?? "").lowercased()) }) {
                        try? await tap(cancel, noted: false)
                    }
                    say("stopped: the App Store's sign-in or purchase sheet opened")
                    throw Refusal("PURCHASE_SHEET", "\(app.name) opened the App Store's sign-in or purchase sheet, so Orbito stopped (it never buys or signs in). Start it past its paywall, or record it yourself.")
                }
                guard tree.app != bundle, let allow = TakePlanner.allowButton(in: tree) else { return tree }
                say("answered “\(allow.label ?? "")” to an alert")
                try await tap(allow, noted: false)
                try await Task.sleep(for: .seconds(1))
            }
            do { return try await hands.tree() } catch { throw Refusal("FAILED", "\(error)") }
        }
        /// The screen once it has finished loading ("Finding loops…", its main button greyed out),
        /// for at most 8 s.
        func settled() async throws -> SimulatorTree {
            var now = try await read()
            var waited = 0.0
            while TakePlanner.isLoading(now), waited < 8 {
                try await Task.sleep(for: .seconds(0.6))
                waited += 0.6
                now = try await read()
            }
            return now
        }
        func tap(_ e: SimulatorTree.Element, noted: Bool) async throws {
            let c = e.center
            let made = SimulatorGesture.tap(x: Double(c.x), y: Double(c.y))
            let recording = noted ? recorder?.simulatorRecording : nil
            do { try await hands.perform(made, on: screen) { recording?.note(touch: made.path, inner: screen.inner) } } catch { throw Refusal("FAILED", "\(error)") }
        }
        func usable(_ tree: SimulatorTree) -> Bool {
            TakePlanner.wall(in: tree, app: bundle) == nil && !TakePlanner.sells(tree) && !TakePlanner.failed(tree)
        }

        // Exploring, not recorded: past its first run, then what each thing tried leads to.
        progress?("Finding what \(app.name) does")
        var home = try await open()
        for _ in 0..<6 {
            guard TakePlanner.wall(in: home, app: bundle) == nil, let onward = TakePlanner.onwardButton(in: home) else { break }
            try await tap(onward, noted: false)
            say("tapped “\(onward.label ?? "")” to get past the first run")
            try await Task.sleep(for: .seconds(1.2))
            home = try await read()
        }
        switch TakePlanner.wall(in: home, app: bundle) {
        case .signIn:
            throw Refusal("SIGN_IN", "\(app.name) asks to be signed into before it shows anything. Sign in on \(device.name) once (it stays signed in), then run this again.")
        case .notInFront:
            throw Refusal("FAILED", "\(app.name) didn't stay open on \(device.name) (it showed \(home.app)).")
        case nil: break
        }

        let ownHeadline = TakePlanner.headline(in: home)
        var steps: [TakePlanner.Step] = []
        /// Plays steps (not recorded), to get back to where they lead after a try that went
        /// nowhere useful; the screen they end on.
        func replay(_ played: [TakePlanner.Step]) async throws -> SimulatorTree {
            var now = try await open()
            for step in played {
                if case .tap(let label) = step, let found = TakePlanner.find(label, in: now) {
                    try await tap(found, noted: false)
                    try await Task.sleep(for: .seconds(1))
                    now = try await settled()
                }
            }
            return now
        }

        // A choice on the first screen, which shows the app answering (chips, a segmented control).
        var current = home
        if let choice = TakePlanner.choice(in: home), let label = choice.label {
            try await tap(choice, noted: false)
            try await Task.sleep(for: .seconds(1.2))
            let after = try await read()
            if usable(after) {
                steps.append(.tap(label: label))
                current = after
                say("will choose “\(label)”")
            } else {
                current = try await replay(steps)
            }
        }
        // Then its main button, and the main button of where that leads, three deep: each
        // where the app stays in front, sells nothing and shows a new screen.
        var tried: Set<String> = []
        var deep = 0
        for _ in 0..<7 where deep < 3 {
            guard let main = TakePlanner.mainButton(in: current, tried: tried), let label = main.label else { break }
            tried.insert(label)
            progress?("Trying “\(label)” in \(app.name)")
            try await tap(main, noted: false)
            try await Task.sleep(for: .seconds(1))
            let after = try await settled()
            if usable(after) && !TakePlanner.same(current, after) {
                steps.append(.tap(label: label))
                if after.below > 0 { steps.append(.scroll) }
                say("will show “\(label)”")
                deep += 1
                current = after
                // A choice on the new screen (another route, another plan): the app answering.
                if let choice = TakePlanner.choice(in: after), let picked = choice.label, !tried.contains(picked) {
                    tried.insert(picked)
                    try await tap(choice, noted: false)
                    try await Task.sleep(for: .seconds(1))
                    let chose = try await settled()
                    if usable(chose) {
                        steps.append(.tap(label: picked))
                        say("will choose “\(picked)”")
                        current = chose
                    } else {
                        current = try await replay(steps)
                    }
                }
            } else {
                let why = TakePlanner.wall(in: after, app: bundle).map { "\($0)" } ?? (TakePlanner.sells(after) ? "sells" : TakePlanner.failed(after) ? "an error or nothing found" : "same screen")
                say("left out “\(label)”: \(why) (\(after.app), \(after.elements.count) elements: \(after.elements.prefix(8).compactMap(\.label).joined(separator: " | ")))")
                current = try await replay(steps)
            }
        }
        // Its other tabs (three at most), each where it isn't a wall, then back to the first.
        home = try await open()
        let tabs = TakePlanner.tabBar(in: home)
        var shownTabs = 0
        for tab in tabs.dropFirst() where shownTabs < 3 {
            guard let label = tab.label, TakePlanner.isSafe(label), let now = TakePlanner.find(label, in: try await read()) else { continue }
            try await tap(now, noted: false)
            try await Task.sleep(for: .seconds(1.3))
            let after = try await read()
            guard usable(after) else { continue }
            steps.append(.tap(label: label))
            if after.below > 0 { steps.append(.scroll) }
            shownTabs += 1
        }
        if shownTabs > 0, let first = tabs.first?.label { steps.append(.tap(label: first)); say("will show \(shownTabs) of its tabs") }
        if steps.isEmpty, home.below > 0 { steps.append(.scroll) }
        guard !steps.isEmpty else {
            throw Refusal("NOTHING_TO_SHOW", "\(app.name)'s first screen has no button or tab that leads anywhere Orbito may go by itself (it never buys, signs in, deletes or saves). Play it with gesture and record instead.")
        }
        let headline = (args["headline"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? ownHeadline

        // The take: from the app's start, each step found again by its words, time to see each.
        progress?("Recording \(app.name)")
        // Started from the welcome window there's no project yet to record into.
        ProjectDocumentController.current.ensureWindow()
        _ = try await open()
        _ = try await record(["op": "start", "source": device.id, "name": app.name])
        try await Task.sleep(for: .seconds(1.2))
        for step in steps {
            switch step {
            case .tap(let label):
                var found = TakePlanner.find(label, in: try await read())
                if found == nil, let back = try await read().elements.first(where: { $0.isButton && $0.frame.minX < 0.2 && $0.frame.minY < 0.15 }) {
                    try await tap(back, noted: true)
                    try await Task.sleep(for: .seconds(1))
                    found = TakePlanner.find(label, in: try await read())
                }
                guard let found else { run.notes.append("“\(label)” wasn't on screen in the take, so it was left out."); continue }
                try await tap(found, noted: true)
                // Time to see it land, then what it shows once loaded.
                try await Task.sleep(for: .seconds(1))
                _ = try await settled()
                try await Task.sleep(for: .seconds(1.4))
            case .scroll:
                let made = SimulatorGesture.swipe(x1: 0.5, y1: 0.72, x2: 0.5, y2: 0.36, seconds: 0.7, flick: false)
                let recording = recorder?.simulatorRecording
                do { try await hands.perform(made, on: screen) { recording?.note(touch: made.path, inner: screen.inner) } } catch { throw Refusal("FAILED", "\(error)") }
                try await Task.sleep(for: .seconds(1.8))
            case .back:
                break
            }
        }
        // The last screen held, to end on it.
        try await Task.sleep(for: .seconds(3))
        let stopped = try await record(["op": "stop"])
        guard let path = stopped["recording"] as? String,
              let model = models.first(where: { $0.input?.standardizedFileURL == URL(fileURLWithPath: path).standardizedFileURL }) else {
            throw Refusal("FAILED", "The take didn't open.")
        }
        say("recorded a take of \(steps.count) steps")
        // A recording opens with its pauses shortened (the first pass). This take's pauses are
        // already the time each screen needs, and Make It for Me fits each video to its own
        // length: undone, or an App Store preview (15 s at least) can't be made from it.
        // (The taps are found first, then the pass runs; with first pass turned off, nothing comes.)
        var waited = 0
        while model.detectingTaps, waited < 300 { try await Task.sleep(for: .milliseconds(100)); waited += 1 }
        waited = 0
        while model.directedSummary == nil, waited < 30 { try await Task.sleep(for: .milliseconds(100)); waited += 1 }
        if model.directedSummary != nil {
            model.undoFirstPass()
            // What each tap did is read off the footage as edited; the shortened take had lost
            // the end of it (the last tap's new screen), so read again from the whole take, once
            // the undo has rebuilt it (before, edited times point into the old one's frames).
            waited = 0
            while model.restoring, waited < 100 { try await Task.sleep(for: .milliseconds(100)); waited += 1 }
            await model.findTapTargets()
            say("kept the take whole (undid the pauses shortened as it opened)")
        }

        // A video for each destination, each made from the whole take.
        let wanted = (args["destinations"] as? [String])?.compactMap(Destination.init(rawValue:)) ?? [.reels, .appStore, .website]
        var folder: URL?
        if let path = args["folder"] as? String, path.hasPrefix("/") { folder = URL(fileURLWithPath: path, isDirectory: true) }
        let start = model.snapshot
        var results: [[String: Any]] = []
        for (i, destination) in wanted.enumerated() {
            if i > 0 {
                model.restore(start)
                for _ in 0..<100 where model.restoring || model.detectingTaps { try await Task.sleep(for: .milliseconds(100)) }
            }
            let named = [Destination.reels: "reel", .appStore: "App Store preview", .website: "website video"][destination] ?? destination.title
            progress?("Making the \(named) (\(i + 1) of \(wanted.count))")
            var made = MadeVideo()
            _ = try await model.agentStep("Make It for Me", agent: agent) {
                made = try await model.makeVideo(for: destination, headline: headline, appName: app.name, music: nil, folder: folder)
            }
            run.files += made.files.map(\.path)
            results.append(["destination": destination.rawValue, "did": made.summary, "notes": made.notes, "exported": made.files.map(\.path),
                            "left_to_check": made.left.map { ["kind": $0.kind.rawValue, "start": $0.start, "end": $0.end, "message": $0.message] }])
        }
        return describe(model).merging([
            "app": ["bundle_id": bundle, "name": app.name],
            "headline": headline ?? NSNull(),
            "steps": steps.map { step -> String in
                switch step { case .tap(let l): return "tap “\(l)”"; case .scroll: return "scroll"; case .back: return "back" }
            },
            "log": run.log, "notes": run.notes, "videos": results, "exported": run.files,
        ]) { $1 }
    }
}
