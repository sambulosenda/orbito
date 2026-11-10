import AVFoundation
import Foundation

/// A moment in the recording where the screen changes, and the part of it worth a closer look.
/// Times are recording seconds; `rect` is x, y, width, height in the displayed video (0...1, y down).
public struct Activity: Equatable, Sendable {
    public enum Kind: Sendable {
        /// A small part of the screen changes (a switch, a field, a button lighting up before
        /// the screen it leads to): the area is that part.
        case spot
        /// Most of the screen is replaced in one go (a new screen, a sheet): the area is its upper half.
        case screen
        /// Most of the screen keeps moving (scrolling): the area is the middle of the screen.
        case scroll
    }

    public var start: Double
    public var end: Double
    public var rect: [Float]
    public var kind: Kind

    public init(start: Double, end: Double, rect: [Float], kind: Kind) {
        self.start = start
        self.end = end
        self.rect = rect
        self.kind = kind
    }
}

/// Finds where the screen changes, for recordings without touch indicators (the Simulator's):
/// the moments a camera move should go to.
public enum ActivityDetection {
    /// How one sampled frame differs from the one before: how much of the picture changed and
    /// the box round the changed part (0...1, in the stored frame).
    struct Change {
        var t: Double
        var fraction: Double
        var x0: Float = 0, y0: Float = 0, x1: Float = 0, y1: Float = 0
    }

    /// Frames are decoded tiny (about 96 px on the long side, grey) at up to 15 fps, as for pauses.
    public static func find(_ footage: Footage, progress: (@Sendable (Double) -> Void)? = nil) async throws -> [Activity] {
        let asset = try await footage.asset()
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw ExportError.noVideoTrack }
        let info = try await VideoInfo.load(track)
        let natural = try await track.load(.naturalSize)
        let turns = info.quarterTurns
        let scale = min(1, 96 / max(natural.width, natural.height) * 2)
        let sw = max(8, Int((natural.width * scale / 2).rounded()) * 2)
        let sh = max(8, Int((natural.height * scale / 2).rounded()) * 2)
        let work = Task.detached(priority: .userInitiated) { () -> [Activity] in
            let reader = try AVAssetReader(asset: asset)
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: sw,
                kCVPixelBufferHeightKey as String: sh,
            ])
            output.alwaysCopiesSampleData = false
            reader.add(output)
            guard reader.startReading() else { throw ExportError.reader(reader.error?.localizedDescription ?? "start failed") }

            var previous: [UInt8]?
            var current = [UInt8](repeating: 0, count: sw * sh)
            var lastT = -1.0
            var changes: [Change] = []
            while let sample = output.copyNextSampleBuffer() {
                if Task.isCancelled { reader.cancelReading(); throw CancellationError() }
                let t = CMSampleBufferGetPresentationTimeStamp(sample).seconds
                guard t - lastT >= 1.0 / 15 - 1e-4, let pb = CMSampleBufferGetImageBuffer(sample) else { continue }
                lastT = t
                CVPixelBufferLockBaseAddress(pb, .readOnly)
                if let base = CVPixelBufferGetBaseAddress(pb) {
                    let stride = CVPixelBufferGetBytesPerRow(pb)
                    let w = min(CVPixelBufferGetWidth(pb), sw), h = min(CVPixelBufferGetHeight(pb), sh)
                    for y in 0..<h {
                        let row = base.advanced(by: y * stride).assumingMemoryBound(to: UInt8.self)
                        for x in 0..<w {
                            let p = row + x * 4
                            // BGRA -> approximate luma
                            current[y * sw + x] = UInt8((Int(p[2]) * 77 + Int(p[1]) * 150 + Int(p[0]) * 29) >> 8)
                        }
                    }
                }
                CVPixelBufferUnlockBaseAddress(pb, .readOnly)
                if let prev = previous {
                    var count = 0, x0 = sw, x1 = -1, y0 = sh, y1 = -1
                    for y in 0..<sh {
                        for x in 0..<sw where abs(Int(current[y * sw + x]) - Int(prev[y * sw + x])) > 10 {
                            count += 1
                            x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
                        }
                    }
                    var change = Change(t: t, fraction: Double(count) / Double(sw * sh))
                    if count > 0 {
                        change.x0 = Float(x0) / Float(sw); change.x1 = Float(x1 + 1) / Float(sw)
                        change.y0 = Float(y0) / Float(sh); change.y1 = Float(y1 + 1) / Float(sh)
                    }
                    changes.append(change)
                }
                previous = current
                progress?(min(1, t / max(info.duration, 0.01)))
            }
            return activities(from: changes).map { a in
                var a = a
                a.rect = displayed(a.rect, turns: Int(turns))
                return a
            }
        }
        return try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
    }

    /// Groups the changes into bursts (runs of changing frames) and says what each one is.
    static func activities(from changes: [Change]) -> [Activity] {
        // A frame counts as changing when more than a sliver of it does (as for pauses).
        let moving = changes.filter { $0.fraction > 0.004 }
        var bursts: [[Change]] = []
        for c in moving {
            if let last = bursts.last?.last, c.t - last.t <= 0.21 {
                bursts[bursts.count - 1].append(c)
            } else {
                bursts.append([c])
            }
        }
        var out: [Activity] = []
        for burst in bursts {
            guard let first = burst.first, let last = burst.last else { continue }
            let peak = burst.map(\.fraction).max() ?? 0
            let (x0, x1) = (burst.map(\.x0).min() ?? 0, burst.map(\.x1).max() ?? 0)
            let (y0, y1) = (burst.map(\.y0).min() ?? 0, burst.map(\.y1).max() ?? 0)
            // The clock ticking in the status bar, or the home bar pulsing: not something to show.
            if y1 <= 0.07 || y0 >= 0.95 { continue }
            // A lone flicker.
            if burst.count == 1, peak < 0.02 { continue }
            let length = last.t - first.t
            // What lit up first, before the rest of the screen moved: a row or a button, about
            // a row tall. (A new screen sliding in from the edge is tall and thin, and isn't one.)
            let early = burst.filter { $0.t - first.t <= 0.2 && $0.fraction < 0.05 }
            var lit: [Float]?
            if let e = early.first, e.t == first.t, e.y1 - e.y0 <= 0.2, e.x1 - e.x0 >= 0.06, e.y0 > 0.04 {
                lit = [e.x0, e.y0, e.x1 - e.x0, e.y1 - e.y0]
            }
            if peak < 0.12, (x1 - x0) * (y1 - y0) < 0.3 {
                out.append(Activity(start: first.t, end: last.t, rect: closeUp(of: [x0, y0, x1 - x0, y1 - y0]), kind: .spot))
            } else if let lit {
                out.append(Activity(start: first.t, end: last.t, rect: closeUp(of: lit), kind: .spot))
            } else if length >= 0.8 {
                out.append(Activity(start: first.t, end: last.t, rect: [0, 0.22, 1, 0.5], kind: .scroll))
            } else {
                out.append(Activity(start: first.t, end: last.t, rect: [0, 0.04, 1, 0.5], kind: .screen))
            }
        }
        return out
    }

    /// The area to frame round a small changed part: at least half the screen's width and 30% of
    /// its height (what a zoom to a tap frames), grown to hold the part, and kept on the screen.
    static func closeUp(of box: [Float]) -> [Float] {
        let w = min(max(box[2] + 0.1, 0.5), 1), h = min(max(box[3] + 0.1, 0.3), 0.6)
        let cx = box[0] + box[2] / 2, cy = box[1] + box[3] / 2
        return [min(max(cx - w / 2, 0), 1 - w), min(max(cy - h / 2, 0), 1 - h), w, h]
    }

    /// A stored-frame rect in the displayed video (the inverse of the renderer's rotation, as for taps).
    static func displayed(_ r: [Float], turns: Int) -> [Float] {
        switch turns {
        case 1: return [1 - r[1] - r[3], r[0], r[3], r[2]]
        case 2: return [1 - r[0] - r[2], 1 - r[1] - r[3], r[2], r[3]]
        case 3: return [r[1], 1 - r[0] - r[2], r[3], r[2]]
        default: return r
        }
    }
}
