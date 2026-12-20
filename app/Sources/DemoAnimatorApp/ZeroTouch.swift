import AnimatorKit
import AppKit

/// Videos of an app with no one playing it: Bezelcut gets the app onto a simulator and readies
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
            throw Refusal("FAILED", "\(device.name) can't be touched from here: this copy of Bezelcut was built without the iOS Simulator SDK.")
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
        /// The app's data as it was once past its first run. Put back at every opening after,
        /// so each starts from the same place: what's found exploring is what the take records.
        var kept: SimulatorApps.KeptData?
        // However the run ends (a wall, an error), the app gets its data back.
        defer {
            if let held = kept {
                Task {
                    await SimulatorApps.restore(held, of: bundle, on: device)
                    SimulatorApps.discard(held)
                }
            }
        }
        func open() async throws -> SimulatorTree {
            if let kept { await SimulatorApps.restore(kept, of: bundle, on: device) }
            do { try await SimulatorApps.launch(bundle, on: device, fresh: wipe) } catch { throw Refusal("FAILED", "\(error)") }
            if wipe {
                wipe = false
                say("started \(app.name) with its data wiped")
                // Wiping took its permissions too: granted again (which reopens it).
                await SimulatorApps.stage(device, for: bundle, location: location)
            }
            try await Task.sleep(for: .seconds(1.5))
            var first = try await read()
            // A slow start (a big app, a busy Mac): what was open before is still in front.
            // Waited for, rather than taken for the app not staying open.
            var waited = 0.0
            while first.app != bundle, waited < 8 {
                try await Task.sleep(for: .seconds(0.5))
                waited += 0.5
                first = try await read()
            }
            // Not there after all that: it quit as it opened (an app's own crash at launch,
            // seen once in a run). Opened once more before it's called a wall.
            if first.app != bundle {
                say("\(app.name) didn't come to the front; opening it once more")
                try? await SimulatorApps.launch(bundle, on: device)
                waited = 0
                repeat {
                    try await Task.sleep(for: .seconds(0.5))
                    waited += 0.5
                    first = try await read()
                } while first.app != bundle && waited < 8
            }
            // Then until its first screen has stopped filling in (two looks alike, 5 s at
            // most): a tap made while it loads is lost, and a screen half there looks, to
            // whatever compares it with the next, like one a tap changed.
            waited = 0
            while waited < 5 {
                try await Task.sleep(for: .seconds(0.6))
                waited += 0.6
                let next = try await read()
                let steady = next.elements.compactMap(\.label) == first.elements.compactMap(\.label)
                first = next
                if steady { break }
            }
            // A phone's app drawn sideways: the Simulator's been turned (Bezelcut can't turn an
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
                    throw Refusal("PURCHASE_SHEET", "\(app.name) opened the App Store's sign-in or purchase sheet, so Bezelcut stopped (it never buys or signs in). Start it past its paywall, or record it yourself.")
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
        /// What the take's taps were on, as the app itself describes them.
        var tapped: [KnownControl] = []
        func tap(_ e: SimulatorTree.Element, noted: Bool) async throws {
            let c = e.center
            if noted { tapped.append(KnownControl(point: c, rect: e.frame, label: e.label)) }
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
        // From here on the app is played to see where things lead, which changes it. Its data
        // is kept as it is now, and put back whenever it's opened again and when the run ends.
        if args["keep_changes"] as? Bool != true {
            kept = await SimulatorApps.keepData(of: bundle, on: device)
            if kept != nil {
                say("kept \(app.name)'s data as it is, to put back before the take and after it")
                // The copy was made with the app open: opened again from it, so this first
                // screen is the one every later opening shows.
                home = try await open()
            } else {
                run.notes.append("\(app.name)'s data couldn't be kept aside (none found, or over 400 MB), so what exploring changed in the app is in the take.")
            }
        }
        // (Not `defer`: by then the take is stopped, and the app is closed to put its data back.)
        func leaveAsFound() async {
            guard let held = kept else { return }
            kept = nil
            await SimulatorApps.restore(held, of: bundle, on: device)
            SimulatorApps.discard(held)
        }
        var steps: [TakePlanner.Step] = []
        func stroke(_ made: SimulatorGesture, noted: Bool) async throws {
            let recording = noted ? recorder?.simulatorRecording : nil
            do { try await hands.perform(made, on: screen) { recording?.note(touch: made.path, inner: screen.inner) } } catch { throw Refusal("FAILED", "\(error)") }
        }
        /// The screen's own way back: a button in its top left corner.
        func backButton(_ tree: SimulatorTree) -> SimulatorTree.Element? {
            tree.elements.first { $0.isButton && $0.frame.minX < 0.2 && $0.frame.minY < 0.15 }
        }
        /// What a step names, on the screen now or within 4 s: a screen just opened may not
        /// have drawn it yet, and a step skipped for that plays the rest from the wrong place.
        func locate(_ label: String, _ nth: Int) async throws -> SimulatorTree.Element? {
            for _ in 0..<8 {
                if let found = TakePlanner.find(label, nth: nth, in: try await read()) { return found }
                try await Task.sleep(for: .seconds(0.5))
            }
            return nil
        }
        /// Why the last tap by place wasn't made, when it was refused (see `play`).
        var spotRefused: String?
        /// Makes one step of a take on the screen as it is, what it names found again by its
        /// words; false when that isn't there. `noted` in the take, so the touch is part of it.
        func play(_ step: TakePlanner.Step, noted: Bool) async throws -> Bool {
            switch step {
            case .tap(let label, let nth):
                var found = try await locate(label, nth)
                // In the take, not there: it may be on the screen before this one.
                if found == nil, noted, let back = backButton(try await read()) {
                    try await tap(back, noted: true)
                    try await Task.sleep(for: .seconds(1))
                    found = TakePlanner.find(label, nth: nth, in: try await read())
                }
                guard let found else { return false }
                try await tap(found, noted: noted)
            case .tapAt(let x, let y, _):
                // What's at the spot is read off a picture taken now, every time it's tapped
                // (exploring, going back over the take, the take): what Claude said was there
                // isn't what the tap is allowed by. No picture, no tap.
                spotRefused = nil
                let seen = try? await hands.look(at: screen, longest: 1100)
                // A wordless spot is tapped only on a screen drawn without names (read now too:
                // unread, it isn't taken for one).
                let drawn = (try? await read()).map(TakeBrain.needsPicture) ?? false
                let no = await Task.detached(priority: .userInitiated) { seen.map { TakeBrain.spotRefusal(x: x, y: y, picture: $0, drawn: drawn) } ?? "the screen couldn't be pictured to check that spot." }.value
                if let no {
                    spotRefused = no
                    say("refused to \(TakeBrain.words(for: step)): \(no)")
                    return false
                }
                try await stroke(SimulatorGesture.tap(x: x, y: y), noted: noted)
            case .type(let label, let nth, let text, let submit):
                guard let field = try await locate(label, nth) else { return false }
                try await tap(field, noted: noted)
                try await Task.sleep(for: .seconds(0.7))
                // In the take, at the pace of someone typing; exploring, as fast as it goes.
                do {
                    try await hands.type(text, apart: noted ? 0.09 : 0.03)
                    if submit {
                        try await Task.sleep(for: .seconds(noted ? 0.4 : 0.1))
                        try await hands.press("return")
                    }
                } catch { throw Refusal("FAILED", "\(error)") }
            case .scroll:
                try await stroke(SimulatorGesture.swipe(x1: 0.5, y1: 0.72, x2: 0.5, y2: 0.36, seconds: 0.7, flick: false), noted: noted)
            case .back:
                if let back = backButton(try await read()) {
                    try await tap(back, noted: noted)
                } else {
                    try await stroke(SimulatorGesture.swipe(x1: 0.01, y1: 0.5, x2: 0.7, y2: 0.5, seconds: 0.35, flick: false), noted: noted)
                }
            }
            return true
        }
        /// Whether a tap left the screen as it was: the same things on it, the same ones chosen.
        func unchanged(_ a: SimulatorTree, _ b: SimulatorTree) -> Bool {
            TakePlanner.same(a, b) && a.elements.filter(\.isSelected) == b.elements.filter(\.isSelected)
        }
        /// The screens the take shows as Claude found them: at its start, then the one each step
        /// kept led to (so one more than `steps`; empty when the rules chose).
        var shown: [SimulatorTree] = []
        /// Whether a tap just made was lost: the screen it led to when it was found is known,
        /// this isn't it, and what was tapped is still there to tap. (An app just opened may
        /// not take touches yet though its screen looks ready.)
        func lost(_ step: TakePlanner.Step, at index: Int, of all: [TakePlanner.Step], now: SimulatorTree) -> Bool {
            guard case .tap(let label, let nth) = step, shown.count == steps.count + 1, all.count <= steps.count,
                  zip(all, steps).allSatisfy({ $0 == $1 }), index + 1 < shown.count else { return false }
            return !TakePlanner.same(now, shown[index + 1]) && TakePlanner.find(label, nth: nth, in: now) != nil
        }
        /// Plays steps (not recorded), to get back to where they lead after a try that went
        /// nowhere useful; the screen they end on. (`whole`: every step, as the take will play
        /// them; else its taps only, which is what the rules below found them by.)
        func replay(_ played: [TakePlanner.Step], whole: Bool = false) async throws -> SimulatorTree {
            var now = try await open()
            for (index, step) in played.enumerated() {
                if case .tap = step {} else if case .tapAt = step {} else if !whole { continue }
                let before = now
                if try await play(step, noted: false) {
                    try await Task.sleep(for: .seconds(1))
                    now = try await settled()
                    // Not where this tap led when it was found, and its button still there:
                    // the tap was lost. Made again, twice at most.
                    var again = 0
                    while again < 2, lost(step, at: index, of: played, now: now) {
                        again += 1
                        say("to \(TakeBrain.words(for: step)) didn't take when going back over the take: tapping again")
                        try await Task.sleep(for: .seconds(1))
                        guard try await play(step, noted: false) else { break }
                        try await Task.sleep(for: .seconds(1.2))
                        now = try await settled()
                    }
                    // A tap that seems to have done nothing, where the same tap led on before: an
                    // app just opened is slow to change screens (looked at again), or wasn't
                    // taking touches yet (tapped once more).
                    if again == 0, case .tap = step, unchanged(before, now) {
                        try await Task.sleep(for: .seconds(1.5))
                        now = try await settled()
                        if unchanged(before, now), try await play(step, noted: false) {
                            try await Task.sleep(for: .seconds(1.5))
                            now = try await settled()
                        }
                    }
                } else {
                    let there = ((try? await read()) ?? now).elements.compactMap(\.label).prefix(14).joined(separator: " | ")
                    say("couldn't \(TakeBrain.words(for: step)) again when going back over the take; on screen: \(there)")
                }
            }
            return now
        }

        // What to show, chosen by Claude (TakeBrain) when Claude Code is here: it reads each
        // screen and asks for one move at a time; Bezelcut makes the move, refuses what it never
        // does by itself, and keeps the moves that led somewhere a video can show.
        var current = home
        var saidHeadline: String?
        let brief = args["show"] as? String
        if (args["explorer"] as? String) != "rules", let brain = TakeBrainSession() {
            progress?("Working out what \(app.name) is for")
            var last: String?
            var unread = 0
            shown = [home]
            var looked = false
            for _ in 0..<TakeBrain.asks {
                let left = TakeBrain.longest - steps.count
                // A screen drawn mostly without names is shown as well as told (always, with `look`).
                var picture: Data?
                if args["look"] as? Bool == true || TakeBrain.needsPicture(current) {
                    picture = try? await hands.look(at: screen, longest: 768)
                    if picture != nil, !looked { looked = true; say("showed Claude pictures of screens the app draws without names") }
                }
                let question = TakeBrain.question(app: app.name, brief: brief, steps: steps, last: last, screen: current, left: left, pictured: picture != nil)
                guard let reply = await brain.ask(question, picture: picture), let (move, why) = TakeBrain.parse(reply) else {
                    unread += 1
                    if unread == 2 { say("Claude gave no move twice: \(steps.isEmpty ? "the rules choose instead" : "the take stops here")"); break }
                    last = "that wasn't a move. Answer with one line of JSON."
                    continue
                }
                if case .done(let headline) = move {
                    saidHeadline = TakeBrain.headline(headline)
                    say("Claude: done\(saidHeadline.map { ", headline “\($0)”" } ?? "") (\(why))")
                    break
                }
                if move == .undo {
                    guard let taken = steps.popLast() else { last = "there's nothing in the take to undo."; continue }
                    say("took out \(TakeBrain.words(for: taken)) (Claude: \(why))")
                    shown.removeLast()
                    current = try await replay(steps, whole: true)
                    last = "undone: to \(TakeBrain.words(for: taken)) is out of the take, and the app is back where it was before it."
                    continue
                }
                guard left > 0 else { break }
                if let no = TakeBrain.refusal(of: move, on: current) {
                    last = "refused: \(no) It isn't in the take."
                    say("refused Claude's move: \(no)")
                    continue
                }
                guard let step = TakeBrain.step(for: move, on: current) else { continue }
                progress?("Trying to \(TakeBrain.words(for: step)) in \(app.name)")
                guard try await play(step, noted: false) else {
                    if case .tapAt = step, let no = spotRefused {
                        last = "refused: \(no) It isn't in the take."
                    } else {
                        last = "that wasn't found on the screen. It isn't in the take."
                    }
                    continue
                }
                try await Task.sleep(for: .seconds(1))
                var after = try await settled()
                // Nothing yet: a slow screen gets a second look before the tap is called useless.
                if case .tap = step, unchanged(current, after) {
                    try await Task.sleep(for: .seconds(1.5))
                    after = try await settled()
                }
                let wall = TakePlanner.wall(in: after, app: bundle)
                if wall != nil || TakePlanner.paywall(after) || TakePlanner.failed(after) {
                    let led = wall == .signIn ? "a sign-in" : wall == .notInFront ? "out of the app" : TakePlanner.paywall(after) ? "a paywall" : "an error or an empty result"
                    last = "to \(TakeBrain.words(for: step)) led to \(led), which the video can't show. It isn't in the take, and the app is back where it was before it."
                    say("left out Claude's \(TakeBrain.words(for: step)): \(led)")
                    current = try await replay(steps, whole: true)
                } else if case .tap = step, unchanged(current, after) {
                    last = "to \(TakeBrain.words(for: step)) changed nothing on the screen. It isn't in the take."
                    current = after
                } else if case .tapAt = step, let before = picture, let now = try? await hands.look(at: screen, longest: 768), !TakeBrain.differ(before, now) {
                    // A tap by place is judged by the picture: the screen's words don't tell.
                    last = "to \(TakeBrain.words(for: step)) changed nothing in the picture: nothing there takes a tap. It isn't in the take."
                    say("left out Claude's \(TakeBrain.words(for: step)): the picture didn't change")
                    current = after
                } else {
                    steps.append(step)
                    current = after
                    last = "done, and it's in the take."
                    // Back where the take has been: said, so its story doesn't end where it began.
                    // (Screens without names all read alike: nothing can be said of those.)
                    if !TakeBrain.needsPicture(after), let before = shown.firstIndex(where: { TakePlanner.same($0, after) }) {
                        last! += " But this is the screen the take already showed \(before == 0 ? "at its start" : "after move \(before)"): a viewer has seen it, so go somewhere new from here or undo."
                    }
                    shown.append(after)
                    say("will \(TakeBrain.words(for: step)) (Claude: \(why))")
                }
            }
            if steps.isEmpty {
                saidHeadline = nil
                current = try await replay([])
            } else if saidHeadline == nil {
                // Done said without one (or the moves ran out first): asked for, once. The
                // app's own first heading, which is used otherwise, is often just a label.
                let ask = "The take is finished: " + steps.enumerated().map { "\($0 + 1). \(TakeBrain.words(for: $1))" }.joined(separator: "; ")
                    + ". Answer done with the headline for its video."
                if let reply = await brain.ask(ask), case .done(let headline)? = TakeBrain.parse(reply)?.move {
                    saidHeadline = TakeBrain.headline(headline)
                    if let saidHeadline { say("Claude's headline: “\(saidHeadline)”") }
                }
            }
        }
        let byClaude = !steps.isEmpty

        if !byClaude {
            // A choice on the first screen, which shows the app answering (chips, a segmented control).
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
        }
        guard !steps.isEmpty else {
            throw Refusal("NOTHING_TO_SHOW", "\(app.name)'s first screen has no button or tab that leads anywhere Bezelcut may go by itself (it never buys, signs in, deletes or saves). Play it with gesture and record instead.")
        }
        let headline = (args["headline"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? saidHeadline ?? ownHeadline

        // The take: from the app's start, each step found again by its words, time to see each.
        progress?("Recording \(app.name)")
        // Started from the welcome window there's no project yet to record into.
        ProjectDocumentController.current.ensureWindow()
        _ = try await open()
        _ = try await record(["op": "start", "source": device.id, "name": app.name])
        try await Task.sleep(for: .seconds(1.2))
        for (index, step) in steps.enumerated() {
            guard try await play(step, noted: true) else {
                run.notes.append("To \(TakeBrain.words(for: step)) wasn't possible in the take (it wasn't on screen), so it was left out.")
                continue
            }
            switch step {
            case .tap, .tapAt, .type:
                // Time to see it land, then what it shows once loaded.
                try await Task.sleep(for: .seconds(1))
                let now = try await settled()
                // A tap the app didn't take (see `lost`): made once more, or every step after
                // it would play on the wrong screen.
                if lost(step, at: index, of: steps, now: now) {
                    say("to \(TakeBrain.words(for: step)) didn't take in the take: tapping again")
                    if try await play(step, noted: true) {
                        try await Task.sleep(for: .seconds(1))
                        _ = try await settled()
                    }
                }
                try await Task.sleep(for: .seconds(1.4))
            case .scroll:
                try await Task.sleep(for: .seconds(1.8))
            case .back:
                try await Task.sleep(for: .seconds(1.3))
            }
        }
        // The last screen held, to end on it.
        try await Task.sleep(for: .seconds(3))
        let stopped: [String: Any]
        do { stopped = try await record(["op": "stop"]) } catch var refusal as Refusal {
            // (What it played, and what the recorder said if it ended by itself.)
            let said = models.map(\.recordingStatus).filter { !$0.isEmpty }
            refusal.message += " [take: \(steps.count) steps; \(run.log.suffix(8).joined(separator: "; "))]" + (said.isEmpty ? "" : " [recorder: \(said.joined(separator: "; "))]")
            throw refusal
        }
        if kept != nil {
            await leaveAsFound()
            say("put \(app.name)'s data back as it was")
        }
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
        // The taps were Bezelcut's own: each is on the control it read off the app, named as the
        // app names it, rather than what the picture seems to show there.
        model.knownControls = tapped
        await model.findTapTargets()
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
            "steps": steps.map(TakeBrain.words(for:)),
            "chosen_by": byClaude ? "claude" : "rules",
            "log": run.log, "notes": run.notes, "videos": results, "exported": run.files,
        ]) { $1 }
    }
}
