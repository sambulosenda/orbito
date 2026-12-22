import AVFoundation
import AnimatorBindings
import CoreVideo
import Foundation

/// Where a recording's touches came from.
public enum TouchSource: String, Sendable, Codable {
    case none, detected, imported, manual
}

/// The touches drawn as ripples (and zoomed towards). Times are seconds of the input video;
/// positions are 0..1 of the displayed video, x right, y down.
public struct TouchSet: Equatable, @unchecked Sendable, Codable {
    public var tracks: [TouchTrack] = []
    /// Radius of indicators recorded into the video, in screen heights (0 if none).
    public var indicatorRadius: Float = 0
    public var source: TouchSource = .none
    /// A Mac recording's pointer, when it was recorded without the system's drawn in.
    public var pointer: PointerPath? = nil

    public init(tracks: [TouchTrack] = [], indicatorRadius: Float = 0, source: TouchSource = .none) {
        self.tracks = tracks
        self.indicatorRadius = indicatorRadius
        self.source = source
    }

    public var isEmpty: Bool { tracks.isEmpty }

    /// No taps, and the pointer `pointer`, if there is one.
    public static func pointerOnly(_ pointer: PointerPath?) -> TouchSet {
        var set = TouchSet()
        set.pointer = pointer
        return set
    }

    public static func tap(at t: Double, x: Float, y: Float) -> TouchTrack {
        TouchTrack(points: [TouchPoint(t: Float(t), x: x, y: y), TouchPoint(t: Float(t + 0.1), x: x, y: y)])
    }
}

/// The pointer of a Mac window recording: its path, recorded as it went (the recording itself
/// leaves the system's pointer out), for Bezelcut to draw its own along, smoothed, larger, and
/// fading away when it's still.
public struct PointerPath: Equatable, @unchecked Sendable, Codable {
    /// Its tip, about 60 times a second while it moves: seconds of the recording, and 0..1 of the
    /// window from its top left (beyond, when it's outside).
    public var path: TouchTrack
    /// The system pointer's height, in heights of the window.
    public var height: Float
    /// How big it's drawn: 1 the system's own size; 0 not drawn.
    public var scale: Float
    /// What was scrolled: at each time, how far the fingers had gone by then, right and down, in
    /// the window's widths and heights (for a hand on a laptop's trackpad). None in recordings
    /// made before it was kept.
    public var scroll: TouchTrack?

    public init(path: TouchTrack, height: Float, scale: Float = PointerPath.defaultScale, scroll: TouchTrack? = nil) {
        self.path = path
        self.height = height
        self.scale = scale
        self.scroll = scroll
    }

    /// Half as big again as the system's: a pointer reads at the size of a video.
    public static let defaultScale: Float = 1.5

    /// Its height as drawn, in screen heights (0: not drawn).
    public var drawnHeight: Float { path.points.isEmpty ? 0 : height * max(0, scale) }

    /// Where its tip is at `t` (the path's seconds): the last point at or before it, nil before it starts.
    public func position(at t: Double) -> CGPoint? {
        guard let p = path.points.last(where: { Double($0.t) <= t }) else { return nil }
        return CGPoint(x: CGFloat(p.x), y: CGFloat(p.y))
    }

    /// The same pointer along a path with its times changed by `map` (nil: that moment is gone).
    public func remapped(_ map: (Double) -> Double?) -> PointerPath? {
        let pts = path.points.compactMap { p in map(Double(p.t)).map { TouchPoint(t: Float($0), x: p.x, y: p.y) } }
            .sorted { $0.t < $1.t } // (clips can play in another order than they were recorded)
        return pts.isEmpty ? nil : PointerPath(path: TouchTrack(points: pts), height: height, scale: scale,
                                               scroll: Self.scrolled(scroll.map { [$0] } ?? [], map))
    }

    /// Scrolls one after the other, their times changed by `map`: what was scrolled in a moment
    /// that's gone doesn't count towards the rest.
    public static func scrolled(_ scrolls: [TouchTrack], _ map: (Double) -> Double? = { $0 }) -> TouchTrack? {
        var steps: [(t: Double, x: Float, y: Float)] = []
        for s in scrolls {
            var last: TouchPoint?
            for p in s.points {
                if let t = map(Double(p.t)) {
                    steps.append((t, last.map { p.x - $0.x } ?? 0, last.map { p.y - $0.y } ?? 0))
                    last = p
                } else {
                    last = nil
                }
            }
        }
        guard !steps.isEmpty else { return nil }
        var (x, y): (Float, Float) = (0, 0)
        return TouchTrack(points: steps.sorted { $0.t < $1.t }.map { s in
            (x, y) = (x + s.x, y + s.y)
            return TouchPoint(t: Float(s.t), x: x, y: y)
        })
    }
}

public extension TouchTrack {
    var begin: Double { Double(points.first?.t ?? 0) }
    var end: Double { Double(points.last?.t ?? 0) }
    /// A drag moves more than 3% of the screen; anything else is a tap.
    var isDrag: Bool {
        guard let a = points.first else { return false }
        return points.contains { hypot($0.x - a.x, $0.y - a.y) > 0.03 }
    }
}

public enum TouchError: Error, CustomStringConvertible {
    case badLog(String)
    public var description: String {
        switch self {
        case .badLog(let m): return "tap log: \(m)"
        }
    }
}

public enum TouchImport {
    /// Reads a JSON tap log: an array of `{"t": seconds, "x": .., "y": .., "phase": "began|moved|ended"}`
    /// (phase optional: points without one are separate taps). x and y are 0..1 of the video, or
    /// pixels when any value is above 1 (then `videoSize` converts them).
    public static func load(_ url: URL, videoSize: CGSize) throws -> TouchSet {
        let data = try Data(contentsOf: url)
        guard let raw = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw TouchError.badLog("expected an array of {t, x, y, phase} objects")
        }
        func num(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
        var entries: [(t: Double, x: Double, y: Double, phase: String?)] = []
        for (i, e) in raw.enumerated() {
            guard let t = num(e["t"]), let x = num(e["x"]), let y = num(e["y"]) else {
                throw TouchError.badLog("entry \(i + 1) needs numeric t, x and y")
            }
            entries.append((t, x, y, (e["phase"] as? String)?.lowercased()))
        }
        entries.sort { $0.t < $1.t }
        let pixels = entries.contains { $0.x > 1 || $0.y > 1 }
        let (w, h) = (max(Double(videoSize.width), 1), max(Double(videoSize.height), 1))
        func point(_ e: (t: Double, x: Double, y: Double, phase: String?)) -> TouchPoint {
            TouchPoint(t: Float(e.t), x: Float(pixels ? e.x / w : e.x), y: Float(pixels ? e.y / h : e.y))
        }
        var tracks: [TouchTrack] = []
        var open: [TouchPoint] = []
        for e in entries {
            switch e.phase {
            case "began", "down", "start":
                if !open.isEmpty { tracks.append(TouchTrack(points: open)) }
                open = [point(e)]
            case "moved", "move":
                if open.isEmpty { open = [point(e)] } else { open.append(point(e)) }
            case "ended", "up", "end", "cancelled":
                open.append(point(e))
                tracks.append(TouchTrack(points: open))
                open = []
            default:
                let p = point(e)
                tracks.append(TouchSet.tap(at: Double(p.t), x: p.x, y: p.y))
            }
        }
        if !open.isEmpty { tracks.append(TouchTrack(points: open)) }
        return TouchSet(tracks: tracks.map { $0.points.count == 1 ? TouchSet.tap(at: $0.begin, x: $0.points[0].x, y: $0.points[0].y) : $0 },
                        indicatorRadius: 0, source: .imported)
    }
}

public enum TouchDetection {
    /// Scans a video for recorded touch indicators. Frames are decoded small (about 240 px wide)
    /// at up to 30 fps. Returns tracks in display coordinates.
    public static func detect(_ url: URL, progress: (@Sendable (Double) -> Void)? = nil) async throws -> TouchSet {
        try await detect(Footage.single(url), progress: progress)
    }

    /// Scans all clips as one recording (tap times are recording seconds of the joined clips).
    public static func detect(_ footage: Footage, progress: (@Sendable (Double) -> Void)? = nil) async throws -> TouchSet {
        let asset = try await footage.asset()
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw ExportError.noVideoTrack }
        let info = try await VideoInfo.load(track)
        let natural = try await track.load(.naturalSize)
        let turns = info.quarterTurns
        let displayWidth = turns % 2 == 1 ? natural.height : natural.width
        let scale = min(1, 240 / displayWidth)
        let sw = max(16, Int((natural.width * scale / 2).rounded()) * 2)
        let sh = max(16, Int((natural.height * scale / 2).rounded()) * 2)
        let work = Task.detached(priority: .userInitiated) {
            let reader = try AVAssetReader(asset: asset)
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: sw,
                kCVPixelBufferHeightKey as String: sh,
            ])
            output.alwaysCopiesSampleData = false
            reader.add(output)
            guard reader.startReading() else { throw ExportError.reader(reader.error?.localizedDescription ?? "start failed") }
            let detector = TouchDetector(width: UInt32(sw), height: UInt32(sh))
            var lastT = -1.0
            var row = [UInt8](repeating: 0, count: sw * sh * 4)
            while let sample = output.copyNextSampleBuffer() {
                if Task.isCancelled { reader.cancelReading(); throw CancellationError() }
                let t = CMSampleBufferGetPresentationTimeStamp(sample).seconds
                guard t - lastT >= 1.0 / 30 - 1e-4, let pb = CMSampleBufferGetImageBuffer(sample) else { continue }
                lastT = t
                CVPixelBufferLockBaseAddress(pb, .readOnly)
                if let base = CVPixelBufferGetBaseAddress(pb) {
                    let stride = CVPixelBufferGetBytesPerRow(pb)
                    let w = min(CVPixelBufferGetWidth(pb), sw), h = min(CVPixelBufferGetHeight(pb), sh)
                    row.withUnsafeMutableBytes { dst in
                        for y in 0..<h {
                            memcpy(dst.baseAddress! + y * sw * 4, base + y * stride, w * 4)
                        }
                    }
                }
                CVPixelBufferUnlockBaseAddress(pb, .readOnly)
                detector.pushFrame(t: Float(t), pixels: Data(row))
                progress?(min(1, t / max(info.duration, 0.01)))
            }
            let found = detector.finish()
            // Stored-frame coordinates -> displayed coordinates (inverse of the renderer's rotation).
            func display(_ p: TouchPoint) -> TouchPoint {
                switch turns {
                case 1: return TouchPoint(t: p.t, x: 1 - p.y, y: p.x)
                case 2: return TouchPoint(t: p.t, x: 1 - p.x, y: 1 - p.y)
                case 3: return TouchPoint(t: p.t, x: p.y, y: 1 - p.x)
                default: return p
                }
            }
            let radius = turns % 2 == 1 ? found.radius * Float(sh) / Float(sw) : found.radius
            return TouchSet(tracks: found.tracks.map { TouchTrack(points: $0.points.map(display)) },
                            indicatorRadius: radius, source: found.tracks.isEmpty ? .none : .detected)
        }
        return try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
    }
}
