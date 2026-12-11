import AVFoundation
import Foundation

/// A stretch of the recording where nothing on screen changes (recording seconds).
public struct Pause: Equatable, Sendable {
    public var start: Double
    public var end: Double
    public var duration: Double { end - start }

    public init(start: Double, end: Double) {
        self.start = start
        self.end = end
    }
}

public enum IdleDetection {
    /// Finds stretches of at least `minPause` seconds where the screen doesn't change and the
    /// recording is silent. Frames are decoded tiny (about 96 px wide, grey) at up to 15 fps; a
    /// frame counts as changed when more than a sliver of its pixels move (so a ticking clock
    /// doesn't count, but a recorded touch dot does). `breaks` (recording seconds, e.g. tap
    /// times) split a pause, and so does sound.
    public static func find(_ footage: Footage, minPause: Double = 0.8, breaks: [Double] = [],
                            progress: (@Sendable (Double) -> Void)? = nil) async throws -> [Pause] {
        let asset = try await footage.asset()
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw ExportError.noVideoTrack }
        let natural = try await track.load(.naturalSize)
        let duration = try await asset.load(.duration).seconds
        let scale = min(1, 96 / max(natural.width, natural.height) * 2)
        let sw = max(8, Int((natural.width * scale / 2).rounded()) * 2)
        let sh = max(8, Int((natural.height * scale / 2).rounded()) * 2)
        let work = Task.detached(priority: .userInitiated) { () -> [Pause] in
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
            // (time, changed since the previous sampled frame)
            var samples: [(t: Double, moving: Bool)] = []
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
                    var changed = 0
                    for i in 0..<current.count where abs(Int(current[i]) - Int(prev[i])) > 10 { changed += 1 }
                    samples.append((t, Double(changed) / Double(current.count) > 0.004))
                } else {
                    samples.append((t, true))
                }
                previous = current
                progress?(min(1, t / max(duration, 0.01)))
            }

            // Still runs: from the last moving frame to the next one.
            var pauses: [Pause] = []
            var stillFrom: Double?
            // A frame shows until the next: a recording with none for a while (a Simulator's,
            // which writes one only when the screen changes) was still since its last.
            var seen: Double?
            for s in samples {
                let gap = seen.flatMap { s.t - $0 > 0.5 ? $0 : nil }
                if s.moving {
                    if let from = stillFrom ?? gap { pauses.append(Pause(start: from, end: s.t)) }
                    stillFrom = nil
                } else if stillFrom == nil {
                    stillFrom = gap ?? s.t
                }
                seen = s.t
            }
            // (And one whose last frame came well before its end was still from there.)
            if stillFrom == nil, let seen, duration - seen > 0.5 { stillFrom = seen }
            if let from = stillFrom { pauses.append(Pause(start: from, end: max(from, duration))) }

            // A tap can land before the screen reacts: split pauses around taps.
            let pad = 0.25
            var split: [Pause] = []
            for p in pauses {
                var pieces = [p]
                for b in breaks where b > p.start && b < p.end {
                    pieces = pieces.flatMap { q -> [Pause] in
                        guard b > q.start && b < q.end else { return [q] }
                        return [Pause(start: q.start, end: b - pad), Pause(start: b + pad, end: q.end)]
                    }
                }
                split += pieces
            }
            // Someone talking over a still screen is not a pause: cutting there chops their words.
            if let audio = try await asset.loadTracks(withMediaType: .audio).first {
                let loud = try await AudioMixBuilder.loudness(audio, start: 0, seconds: duration)
                split = removing(sound: loud, window: 0.1, from: split)
            }
            return split.filter { $0.duration >= minPause }
        }
        return try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
    }

    /// The pauses without the stretches where the recording has sound. `loud` says, for each
    /// `window` seconds from the start, whether it has sound; each sounding stretch is widened by
    /// a quarter second either side, for the soft start and end of words the level misses.
    static func removing(sound loud: [Bool], window: Double, from pauses: [Pause]) -> [Pause] {
        let pad = 0.25
        var sounds: [Pause] = []
        for (i, on) in loud.enumerated() where on {
            let s = Pause(start: Double(i) * window - pad, end: Double(i + 1) * window + pad)
            if let last = sounds.last, s.start <= last.end { sounds[sounds.count - 1].end = s.end } else { sounds.append(s) }
        }
        return sounds.reduce(pauses) { ps, s in
            ps.flatMap { p -> [Pause] in
                guard s.end > p.start && s.start < p.end else { return [p] }
                var rest: [Pause] = []
                if s.start > p.start { rest.append(Pause(start: p.start, end: s.start)) }
                if s.end < p.end { rest.append(Pause(start: s.end, end: p.end)) }
                return rest
            }
        }
    }

    /// `cuts` without the stretches in `kept`: what's left of each either side of them.
    public static func cuts(_ cuts: [Pause], keeping kept: [Pause]) -> [Pause] {
        kept.reduce(cuts) { cuts, k in
            cuts.flatMap { c -> [Pause] in
                guard k.end > c.start && k.start < c.end else { return [c] }
                var rest: [Pause] = []
                if k.start > c.start { rest.append(Pause(start: c.start, end: k.start)) }
                if k.end < c.end { rest.append(Pause(start: k.end, end: c.end)) }
                return rest
            }
        }.filter { $0.duration > 0.1 }
    }

    /// What to cut from each pause so it lasts `keep` seconds: a beat after the last change
    /// (to read the result) and a lead-in before the next. A pause at the start keeps its end and
    /// at least 1.5 s, so the device's entrance plays before the first action; one at the end
    /// keeps at least a second to land on.
    public static func cuts(for pauses: [Pause], keep: Double, sourceDuration: Double) -> [Pause] {
        pauses.compactMap { p in
            // The first sampled frame has nothing to compare with, so the opening pause starts there.
            let atStart = p.start <= 0.2
            let atEnd = p.end >= sourceDuration - 0.05
            let hold = atStart ? max(keep, 1.5) : atEnd ? max(keep, 1.0) : keep
            guard p.duration > hold + 0.1 else { return nil }
            if atStart { return Pause(start: p.start, end: p.end - hold) }
            if atEnd { return Pause(start: p.start + hold, end: p.end) }
            let after = hold * 0.6
            return Pause(start: p.start + after, end: p.end - (hold - after))
        }
    }
}
