import AVFoundation
import Foundation

/// A running iOS Simulator whose screen can be recorded.
public struct SimulatorDevice: Identifiable, Equatable, Sendable {
    /// The Simulator's UDID.
    public let id: String
    public let name: String
    /// True for a foldable iPhone Duo simulator (dual inner + outer displays).
    public var isDuo: Bool { name.localizedCaseInsensitiveContains("duo") }
}

public enum SimulatorError: Error, CustomStringConvertible {
    case noTools
    case failed(String)

    public var description: String {
        switch self {
        case .noTools: return "Recording a Simulator needs Xcode's command line tools."
        case .failed(let why): return why
        }
    }
}

/// A recording of a Simulator's screen in progress, made with Xcode's `simctl io recordVideo`
/// (what the Simulator's own Record Screen uses). Stopping it finishes the file.
public final class SimulatorRecording: @unchecked Sendable {
    public let device: SimulatorDevice
    public let url: URL
    private var process: Ending
    private var outerFileURL: URL?
    private let startedAt: ContinuousClock.Instant
    private let foldLock = NSLock()
    private var folds: [DeviceFold] = []
    private var hasValidOuter = false
    /// A foldable's take, piece by piece: simctl records one screen at a time, so each time the
    /// phone is folded or unfolded the piece being recorded ends and one of the other screen starts.
    private var pieces: [Piece] = []
    /// The screen being recorded (simctl's `--display`), for a foldable.
    private var screenID: String?
    private var follower: Task<Void, Never>?
    /// A foldable's two screens, to record the one a pose is about to light.
    private var screens: (cover: String, inner: String)?
    /// Moves the simulator's hinge; nil when it can't be (then a pose is only marked).
    private var hinge: DuoHinge?
    /// The pose a button asked for, until the follower has folded the simulator to it.
    private var asked: DuoPose?
    /// The fold Bezelcut has asked the simulator for and not yet seen it make. Until it has (or
    /// has plainly not), the screen that's lit isn't followed, since the one about to light is
    /// already being recorded and the other is still on, and the next pose waits: a simulator
    /// just started can take seconds over a fold, and one folded again mid-fold gets stuck.
    private var awaited: Awaited?

    struct Awaited {
        var pose: DuoPose
        /// The one screen the fold leaves lit; nil for a pose that keeps the screen that's on.
        var inner: Bool?
        /// The screens lit as it was asked for, and when they were last seen to be other than
        /// that: the fold's under way once they change.
        var before: Set<Int>?
        var changed = false
        /// When to stop waiting if they haven't changed (the simulator was in the pose
        /// already), and when to stop waiting at all.
        var still: ContinuousClock.Instant
        var until: ContinuousClock.Instant
    }

    /// The screens lit at the follower's last look.
    private var lastLit: Set<Int>?

    /// The pose Bezelcut last saw the simulator make for it, while nothing's folded it since:
    /// asked for again, there's nothing to do.
    private var made: DuoPose?

    struct Piece: Sendable {
        var url: URL
        /// The inner screen (which simctl records with the picture on its side) or the cover.
        var inner: Bool
        /// Seconds into the take that its first frame was recorded.
        var start: Double
    }

    private init(device: SimulatorDevice, url: URL, process: Ending) {
        self.device = device
        self.url = url
        self.process = process
        self.startedAt = .now
    }

    private var elapsed: Double {
        let e = ContinuousClock.now - startedAt
        return Double(e.components.seconds) + Double(e.components.attoseconds) * 1e-18
    }

    public var isDuo: Bool { device.isDuo }

    /// A foldable's screen being recorded now: the inner one, or the cover (nil: it doesn't
    /// fold). It's the one a pose asked for is about to light, from before the hinge moves.
    public var showsInner: Bool? { foldLock.withLock { pieces.last?.inner } }

    /// A pose has been asked for and the simulator hasn't finished making it.
    public var isFolding: Bool { foldLock.withLock { asked != nil } || awaited != nil }

    /// The touches Bezelcut made on the screen while recording (an agent's taps and swipes), as
    /// (seconds into the take, 0-1 of the picture, began / moved / ended).
    private var touched: [(t: Double, x: Float, y: Float, phase: String)] = []

    /// Notes a touch Bezelcut is making now: the finger's path as the take shows it (seconds
    /// after it comes down, 0-1 of the picture from its top left). A foldable's take shows its
    /// inner screen, so a touch on its cover isn't noted.
    public func note(touch path: [(after: Double, x: Double, y: Double)], inner: Bool) {
        guard !path.isEmpty, !device.isDuo || inner else { return }
        let at = elapsed
        let points = path.enumerated().map { i, p in
            (t: max(0, at + p.after), x: Float(min(max(p.x, 0), 1)), y: Float(min(max(p.y, 0), 1)),
             phase: i == 0 ? "began" : i == path.count - 1 ? "ended" : "moved")
        }
        foldLock.withLock { touched.append(contentsOf: points) }
    }

    /// Those touches, standing in for looking for them in the video; nil when there were none.
    public var recordedTouches: TouchSet? {
        let points = foldLock.withLock { touched }
        return points.isEmpty ? nil : MacWindowRecording.touches(points)
    }
    public var outerURL: URL? { hasValidOuter ? outerFileURL : nil }
    public var recordedFolds: [DeviceFold] { foldLock.withLock { folds } }

    /// Folds the simulator to `pose` and marks the fold in the take. (Where the simulator can't
    /// be folded from here, only marks it: fold the simulator by hand as you choose the pose.)
    public func triggerDuoPose(_ pose: DuoPose) {
        let at = elapsed
        foldLock.withLock {
            if hinge != nil, follower != nil {
                asked = pose
            } else {
                folds.append(DeviceFold(at: max(0, at), pose: pose, foldDeg: pose.defaultFoldDeg))
            }
        }
    }

    private static let xcrun = URL(fileURLWithPath: "/usr/bin/xcrun")

    /// The Simulators that are running now.
    public static func booted() async -> [SimulatorDevice] {
        await Task.detached(priority: .userInitiated) { () -> [SimulatorDevice] in
            let p = Process()
            p.executableURL = xcrun
            p.arguments = ["simctl", "list", "devices", "booted", "-j"]
            let out = Pipe()
            p.standardOutput = out
            p.standardError = Pipe()
            guard (try? p.run()) != nil else { return [] }
            let data = out.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let runtimes = json["devices"] as? [String: [[String: Any]]] else { return [] }
            return runtimes.values.joined().compactMap { d in
                guard d["state"] as? String == "Booted", let id = d["udid"] as? String, let name = d["name"] as? String else { return nil }
                return SimulatorDevice(id: id, name: name)
            }
            .sorted { $0.name < $1.name }
        }.value
    }

    /// Starts recording `device` to `url` (a .mov or .mp4), and returns once frames are being written.
    public static func start(_ device: SimulatorDevice, to url: URL) async throws -> SimulatorRecording {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        // A foldable has two screens, and simctl won't choose between them: name the one that's
        // lit (the cover screen while it's closed, the inner one once it's unfolded).
        guard device.isDuo, let screen = await duoScreen(device) else {
            return SimulatorRecording(device: device, url: url, process: try await launch(device, screen: nil, to: url))
        }
        let first = piece(0, of: url)
        let recording = SimulatorRecording(device: device, url: url, process: try await launch(device, screen: screen.id, to: first))
        recording.pieces = [Piece(url: first, inner: screen.inner, start: 0)]
        recording.screenID = screen.id
        recording.screens = await duoScreens(device)
        recording.hinge = DuoHinge(device)
        recording.follower = Task.detached { [recording] in await recording.followTheFold() }
        return recording
    }

    /// Where the `n`th piece of a foldable's take is kept until they're joined.
    private static func piece(_ n: Int, of url: URL) -> URL {
        url.deletingLastPathComponent().appendingPathComponent("\(url.deletingPathExtension().lastPathComponent)-piece\(n + 1).mov")
    }

    /// Runs `simctl io recordVideo` of one screen, returning once its first frame is in.
    private static func launch(_ device: SimulatorDevice, screen: String?, to url: URL) async throws -> Ending {
        let p = Process()
        p.executableURL = xcrun
        // H.264: it opens everywhere, and App Store previews need it.
        p.arguments = ["simctl", "io", device.id, "recordVideo"] + (screen.map { ["--display=\($0)"] } ?? []) + ["--codec=h264", "--force", url.path]
        let err = Pipe()
        p.standardError = err
        p.standardOutput = Pipe()
        // simctl says "Recording started" on its error stream once the first frame is in.
        let said = Said()
        err.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil } else { said.add(String(decoding: data, as: UTF8.self)) }
        }
        // (Told when it ends, not asked: started off the main thread, a process waited for with
        // `waitUntilExit` is never seen to end.)
        p.terminationHandler = { _ in said.add(Said.ended) }
        do { try p.run() } catch { throw SimulatorError.noTools }
        let ending = Ending(process: p, said: said)
        let deadline = Date().addingTimeInterval(10)
        while !said.text.contains("Recording started") {
            if ending.ended {
                let why = said.text.trimmingCharacters(in: .whitespacesAndNewlines)
                throw SimulatorError.failed(why.isEmpty ? "The Simulator couldn't be recorded." : why)
            }
            if Date() > deadline {
                p.terminate()
                throw SimulatorError.failed("The Simulator didn't start recording. Is it still open?")
            }
            do { try await Task.sleep(for: .milliseconds(50)) } catch {
                // Stopped while starting: finished as any recording is, so no temporary file is left.
                p.interrupt()
                throw error
            }
        }
        return ending
    }

    /// A running `simctl io recordVideo`, and what it has said (its end included).
    private struct Ending: @unchecked Sendable {
        let process: Process
        let said: Said
        var ended: Bool { said.text.contains(Said.ended) }
    }

    /// Ends a recording as ⌃C does in Terminal (simctl then finishes the movie and exits) and
    /// waits for that.
    private static func finish(_ recording: Ending) async {
        guard !recording.ended else { return }
        recording.process.interrupt()
        while !recording.ended { try? await Task.sleep(for: .milliseconds(20)) }
    }

    /// Watches which of a foldable's screens is lit, and when it changes ends the piece being
    /// recorded and starts one of the other screen, noting the fold where it happened.
    private func followTheFold() async {
        var looks = 0
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(50))
            if awaited == nil, let pose = foldLock.withLock({ () -> DuoPose? in defer { asked = nil }; return asked }) {
                await fold(to: pose)
                continue
            }
            // A look at the screens four times a second.
            looks += 1
            guard looks % 5 == 0, !Task.isCancelled, let listed = await Self.displays(device), !Task.isCancelled,
                  let lit = Self.duoScreen(listedIn: listed) else { continue }
            // A fold Bezelcut asked for: nothing's read into the screens until it's been made, or
            // enough time has gone that it won't be.
            lastLit = Self.litScreens(listedIn: listed)
            var folded = true
            if var awaited {
                let now = ContinuousClock.now
                let done = awaited.inner.map { Self.onlyLit(listedIn: listed) == $0 } ?? (now >= awaited.still)
                if !awaited.changed, lastLit != awaited.before { awaited.changed = true }
                guard done || now >= awaited.until || (!awaited.changed && now >= awaited.still) else {
                    self.awaited = awaited
                    continue
                }
                self.awaited = nil
                made = done ? awaited.pose : nil
                // If the screen lit isn't the one that was recorded for it, that's put right
                // without marking another fold.
                folded = false
            }
            guard lit.id != screenID, foldLock.withLock({ asked == nil }) else { continue }
            // A fold made by hand, unless the last one marked already has this screen lit (a
            // slow simulator finishing a fold Bezelcut gave up waiting on).
            if folded {
                made = nil
                if let last = foldLock.withLock({ folds.last }), Self.lights(last.pose) == lit.inner { folded = false }
            }
            let at = elapsed
            await Self.finish(process)
            let next = Self.piece(pieces.count, of: url)
            // (If it can't start, the screen stays "changed" and the next look tries again.)
            guard let started = try? await Self.launch(device, screen: lit.id, to: next) else {
                try? FileManager.default.removeItem(at: next)
                continue
            }
            let begun = elapsed
            foldLock.withLock {
                process = started
                screenID = lit.id
                pieces.append(Piece(url: next, inner: lit.inner, start: begun))
                // The fold was under way a moment before the other screen lit.
                if folded { folds.append(DeviceFold(at: max(0, at - 0.35), pose: lit.inner ? .open : .closed)) }
            }
        }
    }

    /// Folds the simulator to a pose a button asked for. The screen the pose lights is recorded
    /// from before the hinge moves (a screen that's off still records: its last picture), so
    /// nothing it shows is missed, and the screen being left has stopped before the simulator
    /// shades it.
    private func fold(to pose: DuoPose) async {
        guard let hinge, pose != made else { return }
        // Shut it lights the cover and opened past halfway the inner screen; in between (the
        // tent) it keeps the one that's lit.
        let degrees = pose.defaultFoldDeg
        let lights = Self.lights(pose)
        let inner = lights ?? (screenID == screens?.inner)
        let before = lastLit
        if let screens, case let screen = inner ? screens.inner : screens.cover, screen != screenID {
            await Self.finish(process)
            let next = Self.piece(pieces.count, of: url)
            if let started = try? await Self.launch(device, screen: screen, to: next) {
                let begun = elapsed
                foldLock.withLock {
                    process = started
                    screenID = screen
                    pieces.append(Piece(url: next, inner: inner, start: begun))
                }
            } else {
                // The follower starts it once the screen's lit, as when the fold is made by hand.
                try? FileManager.default.removeItem(at: next)
            }
        }
        let at = elapsed
        // Turned with the pose, so the app lays itself out upright for it and that's recorded.
        let turned = hinge.turn(pose.isTurned)
        let moved = hinge.move(to: Double(degrees))
        foldLock.withLock { folds.append(DeviceFold(at: max(0, at), pose: pose, turned: turned && pose.isTurned ? true : nil)) }
        // (If it wasn't moved, the screens are looked at again at once.)
        if moved {
            // Its one screen alone was lit already: the simulator was in the pose.
            if let lights, let screens, let before, before == Set([lights ? screens.inner : screens.cover].compactMap { Int($0) }) {
                made = pose
                return
            }
            // Shut or opened it ends with one screen lit; a pose in between changes neither, so
            // there's nothing to see and it's given a moment.
            awaited = Awaited(pose: pose, inner: lights, before: before,
                              still: .now + .seconds(lights == nil ? 1.5 : 5), until: .now + .seconds(12))
        }
    }

    /// A foldable's screens as simctl's `--display` takes them; nil if it hasn't both.
    static func duoScreens(_ device: SimulatorDevice) async -> (cover: String, inner: String)? {
        guard let data = await displays(device) else { return nil }
        return duoScreens(listedIn: data)
    }

    /// The screen of a foldable that's lit now, as simctl's `--display` takes it, and whether
    /// it's the inner one. From Xcode's `devicectl device info displays`; nil if that can't say.
    static func duoScreen(_ device: SimulatorDevice) async -> (id: String, inner: Bool)? {
        guard let data = await displays(device) else { return nil }
        return duoScreen(listedIn: data)
    }

    /// What Xcode's `devicectl device info displays` says of a simulator's screens, as JSON.
    static func displays(_ device: SimulatorDevice) async -> Data? {
        await Task.detached(priority: .userInitiated) { () -> Data? in
            let json = FileManager.default.temporaryDirectory.appendingPathComponent("displays-\(UUID().uuidString).json")
            defer { try? FileManager.default.removeItem(at: json) }
            let p = Process()
            p.executableURL = xcrun
            p.arguments = ["devicectl", "device", "info", "displays", "--device", device.id, "--json-output", json.path]
            p.standardError = Pipe()
            p.standardOutput = Pipe()
            guard (try? p.run()) != nil else { return nil }
            p.waitUntilExit()
            return try? Data(contentsOf: json)
        }.value
    }

    /// The phone's own screens (not ones plugged in): each one's ID, its area, and whether it's lit.
    private static func ownScreens(listedIn data: Data) -> [(id: Int, area: Int, lit: Bool)] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let displays = (root["result"] as? [String: Any])?["displays"] as? [[String: Any]] else { return [] }
        return displays.compactMap { d -> (id: Int, area: Int, lit: Bool)? in
            guard let id = d["displayId"] as? Int, (d["type"] as? [String: Any])?["integrated"] != nil,
                  let size = d["nativeSize"] as? [Int], size.count == 2 else { return nil }
            let state = d["backlightState"] as? String
            return (id, size[0] * size[1], state.map { $0 != "off" } ?? (d["active"] as? Bool ?? false))
        }
    }

    /// Of the phone's own screens, the lit one; the inner is the larger.
    static func duoScreen(listedIn data: Data) -> (id: String, inner: Bool)? {
        let own = ownScreens(listedIn: data)
        guard own.count >= 2, let largest = own.map(\.area).max(), let lit = own.first(where: \.lit) else { return nil }
        return (String(lit.id), lit.area == largest)
    }

    /// The screen a pose leaves lit (true: the inner one), or nil for one in between, which
    /// keeps whichever is on.
    public static func lights(_ pose: DuoPose) -> Bool? {
        pose.defaultFoldDeg >= 90 ? true : pose.defaultFoldDeg <= 0 ? false : nil
    }

    /// The IDs of the phone's own screens that are lit.
    static func litScreens(listedIn data: Data) -> Set<Int> {
        Set(ownScreens(listedIn: data).filter(\.lit).map(\.id))
    }

    /// Whether the inner screen is the only one of the phone's own that's lit (false: the cover
    /// is); nil while both are, as they are part-way through a fold, or neither.
    static func onlyLit(listedIn data: Data) -> Bool? {
        let own = ownScreens(listedIn: data)
        guard own.count >= 2, let largest = own.map(\.area).max() else { return nil }
        let lit = own.filter(\.lit)
        return lit.count == 1 ? lit[0].area == largest : nil
    }

    /// The phone's own two screens: the cover (the smaller) and the inner.
    static func duoScreens(listedIn data: Data) -> (cover: String, inner: String)? {
        let own = ownScreens(listedIn: data).sorted { $0.area < $1.area }
        guard own.count >= 2, let cover = own.first, let inner = own.last, cover.area < inner.area else { return nil }
        return (String(cover.id), String(inner.id))
    }

    /// Marks a foldable's inner recording to be shown turned a quarter clockwise. Unfolded, the
    /// phone's screen is wider than tall, but simctl records it as the panel is wired: upright,
    /// with the picture on its side (its top along the left edge). Only the file's header changes.
    static func turnUpright(_ url: URL) async {
        let movie = AVMutableMovie(url: url)
        guard let track = try? await movie.loadTracks(withMediaType: .video).first,
              let size = try? await track.load(.naturalSize), size.height > size.width else { return }
        track.preferredTransform = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: size.height, ty: 0)
        try? movie.writeHeader(to: url, fileType: url.pathExtension.lowercased() == "mp4" ? .mp4 : .mov, options: .addMovieHeaderToDestination)
    }

    /// Stops recording and returns the finished file (plus the paired outer screen file for iPhone Duo).
    public func stop() async throws -> URL {
        follower?.cancel()
        await follower?.value
        hinge?.end()
        await Self.finish(process)
        if !pieces.isEmpty { try await joinPieces() }
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        guard size > 0 else { throw SimulatorError.failed("Nothing was recorded. Was the Simulator closed?") }
        return url
    }

    /// Makes a foldable's pieces the take: the inner screen's at `url`, the right way up, and the
    /// cover screen's beside it ("…-outer"), each as long as the whole take, holding its last
    /// picture while the other screen was the one lit. A take of one screen is just that piece.
    private func joinPieces() async throws {
        defer { for piece in pieces { try? FileManager.default.removeItem(at: piece.url) } }
        var loaded: [(piece: Piece, asset: AVAsset, track: AVAssetTrack, duration: CMTime)] = []
        for piece in pieces {
            let asset = AVURLAsset(url: piece.url)
            guard let track = try? await asset.loadTracks(withMediaType: .video).first,
                  let range = try? await track.load(.timeRange), range.duration.seconds > 0.05 else { continue }
            loaded.append((piece, asset, track, range.duration))
        }
        guard let first = loaded.first else { return }
        try? FileManager.default.removeItem(at: url)
        let kinds = Set(loaded.map(\.piece.inner))
        if loaded.count == 1 {
            try FileManager.default.moveItem(at: first.piece.url, to: url)
            if first.piece.inner { await Self.turnUpright(url) }
            return
        }
        let total = loaded.map { $0.piece.start + $0.duration.seconds }.max() ?? 0
        let outer = url.deletingLastPathComponent().appendingPathComponent("\(url.deletingPathExtension().lastPathComponent)-outer.mov")
        // A screen goes dark as the phone is folded away from it, and the end of its piece catches
        // that: each piece that another follows ends on its last lit picture instead, which then
        // shows while the phone folds.
        var cuts: [URL: CMTime] = [:]
        for part in loaded.dropLast() { cuts[part.piece.url] = await Self.lastLit(part.asset, lasting: part.duration) }
        // When each piece's screen first shows something; nil for one that was off throughout.
        var lit: [Double?] = []
        for part in loaded { lit.append(await Self.firstLit(part.asset, lasting: part.duration)) }
        // A screen is recorded from before it shows anything, and a slow simulator lights the
        // inner one seconds after it's asked to open, and the cover seconds after it's shut: the
        // fold is marked where its screen lit, so the video's phone doesn't open, or shut, onto
        // a screen that's still off. (Only where the screen showing changes: a second piece of
        // the same screen is no fold.)
        var showing: Bool?
        for (n, part) in loaded.enumerated() {
            guard let dark = lit[n] else { continue }
            if let showing, showing != part.piece.inner {
                foldLock.withLock { folds = Self.folds(folds, lighting: part.piece.inner, litAt: part.piece.start + dark) }
            }
            showing = part.piece.inner
        }
        // A piece whose screen was off throughout is left out, so the screen's last picture
        // holds instead of going black: a simulator that takes longer over a fold than Bezelcut
        // waits is recorded on the screen that's still on, and that piece can begin just as
        // the screen goes off. (Unless the screen never showed anything at all.)
        let shown = loaded.indices.filter { n in
            lit[n] != nil || !loaded.indices.contains { loaded[$0].piece.inner == loaded[n].piece.inner && lit[$0] != nil }
        }.map { loaded[$0] }
        for inner in [true, false] where kinds.contains(inner) {
            let to = inner ? url : outer
            try? FileManager.default.removeItem(at: to)
            try await Self.write(shown.filter { $0.piece.inner == inner }.map { ($0.asset, $0.track, $0.piece.start, cuts[$0.piece.url]) }, lasting: total, onItsSide: inner, to: to)
        }
        if kinds == [false] {
            // Never unfolded: the cover screen's is the take.
            try FileManager.default.moveItem(at: outer, to: url)
        } else if kinds.contains(false) {
            outerFileURL = outer
            hasValidOuter = true
            // Began closed: a fold at the very start is the pose the take opens in.
            if !first.piece.inner { foldLock.withLock { folds.insert(DeviceFold(at: 0, pose: .closed), at: 0) } }
        }
    }

    /// Writes one screen's pieces as a movie `total` seconds long, each at the time it was
    /// recorded. The frames are copied as they are, not encoded again; a movie's frame shows
    /// until the next, so each piece's last picture holds until the next piece (or the end), and
    /// the first piece's first picture is also put at the start, to show until the piece begins.
    private static func write(_ pieces: [(asset: AVAsset, track: AVAssetTrack, start: Double, cut: CMTime?)], lasting total: Double, onItsSide: Bool, to url: URL) async throws {
        guard let first = pieces.first, let format = try await first.track.load(.formatDescriptions).first else { return }
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: format)
        input.expectsMediaDataInRealTime = false
        if onItsSide {
            // Shown turned a quarter clockwise: see `turnUpright`.
            let size = try await first.track.load(.naturalSize)
            input.transform = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: size.height, ty: 0)
        }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? SimulatorError.failed("The recording couldn't be put together.") }
        writer.startSession(atSourceTime: .zero)
        let whole = CMTime(seconds: total, preferredTimescale: 600)
        var end = CMTime.zero
        // `sample` moved by `offset`, and (the last before a gap) made to show until `until`.
        func moved(_ sample: CMSampleBuffer, by offset: CMTime, until: CMTime? = nil) throws -> CMSampleBuffer {
            let timing = try sample.sampleTimingInfos().map { t -> CMSampleTimingInfo in
                var t = t
                t.presentationTimeStamp = t.presentationTimeStamp + offset
                if t.decodeTimeStamp.isValid { t.decodeTimeStamp = t.decodeTimeStamp + offset }
                if let until, until - t.presentationTimeStamp > t.duration { t.duration = until - t.presentationTimeStamp }
                return t
            }
            return try CMSampleBuffer(copying: sample, withNewTiming: timing)
        }
        func add(_ sample: CMSampleBuffer) async throws {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            guard input.append(sample) else { throw writer.error ?? SimulatorError.failed("The recording couldn't be put together.") }
            end = max(end, sample.presentationTimeStamp + (sample.duration.isValid ? sample.duration : .zero))
        }
        for (n, piece) in pieces.enumerated() {
            let reader = try AVAssetReader(asset: piece.asset)
            let output = AVAssetReaderTrackOutput(track: piece.track, outputSettings: nil)
            reader.add(output)
            guard reader.startReading() else { continue }
            // (Never before the piece before it ends, whatever the clock said.)
            let offset = max(CMTime(seconds: piece.start, preferredTimescale: 600), end)
            // Its last picture shows until the next piece, or the end.
            let until = n + 1 < pieces.count ? CMTime(seconds: pieces[n + 1].start, preferredTimescale: 600) : whole
            var last: CMSampleBuffer?
            while let sample = output.copyNextSampleBuffer() {
                guard sample.numSamples > 0 else { continue }
                if let cut = piece.cut, sample.presentationTimeStamp > cut { continue }
                if let last { try await add(moved(last, by: offset)) } else if n == 0, offset.seconds > 0.05 {
                    try await add(moved(sample, by: .zero, until: offset))
                }
                last = sample
            }
            if let last { try await add(moved(last, by: offset, until: until)) }
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: max(end, whole))
        await writer.finishWriting()
        if let error = writer.error { throw error }
    }

    /// The time of the last picture in a recording's final two seconds that's as bright as the
    /// screen was: as a foldable opens, the simulator shades and blurs its cover for a second
    /// and then turns it off, and neither belongs in the video. Nil if it ends as it was.
    static func lastLit(_ asset: AVAsset, lasting duration: CMTime) async -> CMTime? {
        let pictures = AVAssetImageGenerator(asset: asset)
        pictures.maximumSize = CGSize(width: 48, height: 48)
        pictures.requestedTimeToleranceBefore = .zero
        pictures.requestedTimeToleranceAfter = .zero
        func brightness(at time: CMTime) async -> Double? {
            guard let image = try? await pictures.image(at: time).image else { return nil }
            var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
            guard let context = CGContext(data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            var sum = 0
            for i in stride(from: 0, to: pixels.count, by: 4) { sum += Int(pixels[i]) + Int(pixels[i + 1]) + Int(pixels[i + 2]) }
            return Double(sum) / Double(pixels.count / 4 * 3 * 255)
        }
        // Going back from the end, a frame at a time.
        let step = CMTime(value: 1, timescale: 30)
        var times: [CMTime] = [], levels: [Double] = []
        for n in 0...60 {
            let time = duration - CMTimeMultiply(step, multiplier: Int32(n))
            guard time >= .zero, let level = await brightness(at: time) else { continue }
            times.append(time)
            levels.append(level)
        }
        guard let cut = lastLit(levels), cut > 0 else { return nil }
        return times[cut]
    }

    /// How long into a recording its screen was still off (black all over), in seconds: 0 when
    /// it's lit from the start, nil when it never lights. (A recording that can't be read at
    /// all is taken as lit: nothing says its screen was off.)
    static func firstLit(_ asset: AVAsset, lasting duration: CMTime) async -> Double? {
        let pictures = AVAssetImageGenerator(asset: asset)
        pictures.maximumSize = CGSize(width: 96, height: 96)
        pictures.requestedTimeToleranceBefore = .zero
        pictures.requestedTimeToleranceAfter = .zero
        // (A look every twentieth of a second for the first 15, then every quarter.)
        var time = 0.0, read = false
        while time < duration.seconds {
            defer { time += time < 15 ? 0.05 : 0.25 }
            guard let image = try? await pictures.image(at: CMTime(seconds: time, preferredTimescale: 600)).image else { continue }
            read = true
            var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
            guard let context = CGContext(data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { continue }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            // Its brightest point: an app that's dark still has something lit on it.
            var peak: UInt8 = 0
            for i in stride(from: 0, to: pixels.count, by: 4) { peak = max(peak, pixels[i], pixels[i + 1], pixels[i + 2]) }
            if peak > 20 { return time }
        }
        return read ? nil : 0
    }

    /// `folds` with the one that lit a screen (the inner one, or the cover) moved to where that
    /// screen lit (`lit`, seconds into the take): it begins a moment before, as a fold made by
    /// hand is marked. Never earlier than it was asked for. It's the last fold before then
    /// that lights a screen, if that's the screen it lights: however long before, since a slow
    /// simulator can take many seconds over a fold.
    static func folds(_ folds: [DeviceFold], lighting inner: Bool, litAt lit: Double) -> [DeviceFold] {
        guard let i = folds.lastIndex(where: { $0.at <= lit && lights($0.pose) != nil }), lights(folds[i].pose) == inner else { return folds }
        var folds = folds
        folds[i].at = max(folds[i].at, lit - 0.35)
        return folds
    }

    /// Of a screen's brightness going back in time from a recording's end, a frame apart: the
    /// last frame before the screen was shaded or turned off. 0 when it ends as bright as it
    /// was, nil when it was dark throughout. The shading starts faintly, so from the first frame
    /// within an eighth of the brightest it goes on back to where the brightness was steady,
    /// and three frames more.
    static func lastLit(_ levels: [Double]) -> Int? {
        guard let brightest = levels.max(), brightest > 0.03 else { return nil }
        guard let lit = levels.firstIndex(where: { $0 >= brightest * 0.87 }), lit > 0 else { return levels.isEmpty ? nil : 0 }
        var steady = lit
        while steady + 1 < levels.count, abs(levels[steady] - levels[steady + 1]) > 0.004 { steady += 1 }
        // Still changing all the way back: the app's own picture was moving, so the first lit frame.
        guard steady + 1 < levels.count else { return lit }
        // And a tenth of a second more: the simulator blurs the cover a frame or two before it
        // shades it, which brightness doesn't show.
        return min(steady + 3, levels.count - 1)
    }

    /// Abandons the recording and its file(s).
    public func cancel() {
        follower?.cancel()
        let follower = follower, url = url
        Task.detached { [self] in
            await follower?.value
            hinge?.end()
            // Interrupted as stopping is, then deleted: terminated, simctl leaves its temporary
            // "….mov.sb-…" file behind.
            await Self.finish(process)
            for piece in pieces { try? FileManager.default.removeItem(at: piece.url) }
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// What a process has written so far, read from another thread.
    private final class Said: @unchecked Sendable {
        private let lock = NSLock()
        private var value = ""
        /// Added when the process ends.
        static let ended = "\u{4}ended"
        var text: String { lock.withLock { value } }
        func add(_ s: String) { lock.withLock { value += s } }
    }
}

/// Moves a foldable simulator's hinge while it's recorded, with duo-pose (app/Tools/duo-pose):
/// a small program run inside the simulator that posts what the simulator's own hinge slider
/// does. It's started once and told each angle, so a fold begins as its button is pressed.
final class DuoHinge: @unchecked Sendable {
    private let process = Process()
    private let input = Pipe()

    /// duo-pose: beside the app's other resources, or where ORBITO_DUO_POSE says (a build run
    /// outside the app's bundle).
    static var tool: URL? {
        if let path = ProcessInfo.processInfo.environment["ORBITO_DUO_POSE"], FileManager.default.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        guard let url = Bundle.main.url(forResource: "duo-pose", withExtension: nil), FileManager.default.isExecutableFile(atPath: url.path) else { return nil }
        return url
    }

    /// Nil when there's no duo-pose or it can't be started.
    init?(_ device: SimulatorDevice) {
        guard let tool = Self.tool else { return nil }
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        process.arguments = ["simctl", "spawn", device.id, tool.path, "serve"]
        process.standardInput = input
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        guard (try? process.run()) != nil else { return nil }
    }

    /// Moves the hinge to `degrees` (0 closed, 180 open flat); false if it couldn't be asked.
    @discardableResult
    func move(to degrees: Double) -> Bool {
        guard process.isRunning else { return false }
        return (try? input.fileHandleForWriting.write(contentsOf: Data("hinge \(Int(degrees.rounded()))\n".utf8))) != nil
    }

    /// Turns the simulator a quarter for a pose whose hinge lies across, or back upright; false
    /// if it couldn't be asked.
    @discardableResult
    func turn(_ across: Bool) -> Bool {
        guard process.isRunning else { return false }
        return (try? input.fileHandleForWriting.write(contentsOf: Data("orient \(across ? Self.across : "portrait")\n".utf8))) != nil
    }

    /// The way the simulator is turned for those poses: the one the engine turns the phone.
    static let across = "landscape-left"

    /// Lets duo-pose finish: it leaves when its input closes.
    func end() {
        try? input.fileHandleForWriting.close()
    }
}
