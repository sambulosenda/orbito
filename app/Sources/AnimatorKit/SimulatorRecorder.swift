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
    public var outerURL: URL? { hasValidOuter ? outerFileURL : nil }
    public var recordedFolds: [DeviceFold] { foldLock.withLock { folds } }

    /// Records a timestamped fold pose transition during an active iPhone Duo take.
    public func triggerDuoPose(_ pose: DuoPose) {
        let at = elapsed
        foldLock.withLock {
            folds.append(DeviceFold(at: max(0, at), pose: pose, foldDeg: pose.defaultFoldDeg))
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
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let lit = await Self.duoScreen(device), lit.id != screenID, !Task.isCancelled else { continue }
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
                folds.append(DeviceFold(at: max(0, at - 0.35), pose: lit.inner ? .open : .closed))
            }
        }
    }

    /// The screen of a foldable that's lit now, as simctl's `--display` takes it, and whether
    /// it's the inner one. From Xcode's `devicectl device info displays`; nil if that can't say.
    static func duoScreen(_ device: SimulatorDevice) async -> (id: String, inner: Bool)? {
        await Task.detached(priority: .userInitiated) { () -> (id: String, inner: Bool)? in
            let json = FileManager.default.temporaryDirectory.appendingPathComponent("displays-\(UUID().uuidString).json")
            defer { try? FileManager.default.removeItem(at: json) }
            let p = Process()
            p.executableURL = xcrun
            p.arguments = ["devicectl", "device", "info", "displays", "--device", device.id, "--json-output", json.path]
            p.standardError = Pipe()
            p.standardOutput = Pipe()
            guard (try? p.run()) != nil else { return nil }
            p.waitUntilExit()
            guard let data = try? Data(contentsOf: json) else { return nil }
            return duoScreen(listedIn: data)
        }.value
    }

    /// Of the phone's own screens (not ones plugged in), the lit one; the inner is the larger.
    static func duoScreen(listedIn data: Data) -> (id: String, inner: Bool)? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let displays = (root["result"] as? [String: Any])?["displays"] as? [[String: Any]] else { return nil }
        let own = displays.compactMap { d -> (id: Int, area: Int, lit: Bool)? in
            guard let id = d["displayId"] as? Int, (d["type"] as? [String: Any])?["integrated"] != nil,
                  let size = d["nativeSize"] as? [Int], size.count == 2 else { return nil }
            let state = d["backlightState"] as? String
            return (id, size[0] * size[1], state.map { $0 != "off" } ?? (d["active"] as? Bool ?? false))
        }
        guard own.count >= 2, let largest = own.map(\.area).max(), let lit = own.first(where: \.lit) else { return nil }
        return (String(lit.id), lit.area == largest)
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
        for inner in [true, false] where kinds.contains(inner) {
            let to = inner ? url : outer
            try? FileManager.default.removeItem(at: to)
            try await Self.write(loaded.filter { $0.piece.inner == inner }.map { ($0.asset, $0.track, $0.piece.start, cuts[$0.piece.url]) }, lasting: total, onItsSide: inner, to: to)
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

    /// The time of the last picture in a recording's final second and a half that's still lit
    /// (at least half as bright as the screen was before then); nil if it never dims, or was dark.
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
        let step = CMTime(value: 1, timescale: 30), back = 45
        guard let before = await brightness(at: max(.zero, duration - CMTimeMultiply(step, multiplier: Int32(back)))), before > 0.03 else { return nil }
        for n in 0..<back {
            let time = max(.zero, duration - CMTimeMultiply(step, multiplier: Int32(n)))
            if let b = await brightness(at: time), b >= before * 0.5 { return n == 0 ? nil : time }
        }
        return nil
    }

    /// Abandons the recording and its file(s).
    public func cancel() {
        follower?.cancel()
        let follower = follower, url = url
        Task.detached { [self] in
            await follower?.value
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
