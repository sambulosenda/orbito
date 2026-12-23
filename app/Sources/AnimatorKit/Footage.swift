import AVFoundation
import Foundation

/// One clip: a stretch of a recording file, from `sourceIn` for `duration` seconds (the whole file
/// unless it was split). The same file can appear in several clips.
public struct FootageClip: Equatable, Hashable, Sendable {
    public var url: URL
    public var duration: Double
    /// Seconds into the file where the clip starts.
    public var sourceIn: Double

    public init(url: URL, duration: Double, sourceIn: Double = 0) {
        self.url = url
        self.duration = duration
        self.sourceIn = sourceIn
    }
}

/// The project's recordings, played back to back on one device. Everything that works in
/// "recording seconds" (edits, taps, blurs, pauses) works on the joined result, so a project with
/// several clips behaves like one longer recording.
public struct Footage: Equatable, Hashable, Sendable {
    public var clips: [FootageClip]

    public init(_ clips: [FootageClip]) { self.clips = clips }

    /// A single file (a recording, or a screenshot) as footage.
    public static func single(_ url: URL, duration: Double = 0) -> Footage {
        Footage([FootageClip(url: url, duration: duration)])
    }

    public var first: URL? { clips.first?.url }
    public var duration: Double { clips.reduce(0) { $0 + $1.duration } }

    /// Where each clip starts, in recording seconds.
    public var starts: [Double] {
        var t = 0.0
        return clips.map { c in defer { t += c.duration }; return t }
    }

    /// One clip: the file itself. Several: video and sound joined back to back, in clip order.
    /// Clips must share a shape and rotation (`ClipCheck` makes sure of that before adding).
    public func asset() async throws -> AVAsset {
        // A single whole recording plays as itself; anything else is joined.
        guard clips.count > 1 || (clips.first?.sourceIn ?? 0) > 0.0005 || clips.first.map({ MediaInput.isImage($0.url) }) == true else {
            guard let url = first else { throw ExportError.reader("no recording") }
            return AVURLAsset(url: url)
        }
        let comp = AVMutableComposition()
        guard let video = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ExportError.reader("cannot join the clips")
        }
        // The recordings' rotation (portrait iPhone recordings are stored sideways); screenshots
        // are stored to match it.
        var turns: UInt32 = 0
        if let rec = clips.first(where: { !MediaInput.isImage($0.url) }),
           let t = try await AVURLAsset(url: rec.url).loadTracks(withMediaType: .video).first {
            video.preferredTransform = try await t.load(.preferredTransform)
            turns = try await VideoInfo.load(t).quarterTurns
        }
        var audio: AVMutableCompositionTrack?
        var at = CMTime.zero
        for clip in clips {
            let file = MediaInput.isImage(clip.url) ? try await StillClip.movie(for: clip.url, quarterTurns: turns) : clip.url
            let asset = AVURLAsset(url: file)
            guard let v = try await asset.loadTracks(withMediaType: .video).first else { throw ExportError.noVideoTrack }
            let fileLength = try await asset.load(.duration).seconds
            let length = clip.duration > 0 ? min(clip.duration, fileLength - clip.sourceIn) : fileLength - clip.sourceIn
            let duration = CMTime(seconds: max(0.01, length), preferredTimescale: 6000)
            let range = CMTimeRange(start: CMTime(seconds: clip.sourceIn, preferredTimescale: 6000), duration: duration)
            try video.insertTimeRange(range, of: v, at: at)
            if let a = try await asset.loadTracks(withMediaType: .audio).first {
                if audio == nil {
                    audio = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
                    // Silence for the clips before the first one with sound.
                    if at > .zero { audio?.insertEmptyTimeRange(CMTimeRange(start: .zero, duration: at)) }
                }
                try audio?.insertTimeRange(range, of: a, at: at)
            } else {
                audio?.insertEmptyTimeRange(CMTimeRange(start: at, duration: duration))
            }
            at = at + duration
        }
        return comp
    }
}

/// Whether a file can join the footage: same kind of video, same shape and rotation.
public enum ClipCheck {
    public struct Info: Sendable {
        public let duration: Double
        public let displayAspect: Float
        public let quarterTurns: UInt32
        public let deviceName: String
        /// A screenshot (held for `duration`).
        public let isStill: Bool
    }

    public enum Problem: Error, CustomStringConvertible {
        case notAVideo
        case differentShape(String, String)

        public var description: String {
            switch self {
            case .notAVideo:
                return "That file isn't a screen recording or a screenshot this app can read."
            case .differentShape(let have, let new):
                return "This recording is a different shape (\(new)) from the first clip (\(have)). Clips in one video need the same device and orientation for now."
            }
        }
    }

    public static func info(_ url: URL) async throws -> Info {
        if MediaInput.isImage(url) {
            guard let image = try? MediaInput.loadImage(url) else { throw Problem.notAVideo }
            let aspect = Float(image.width) / Float(image.height)
            return Info(duration: StillClip.defaultHold, displayAspect: aspect, quarterTurns: 0,
                        deviceName: describe(aspect), isStill: true)
        }
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw Problem.notAVideo }
        let v = try await VideoInfo.load(track)
        return Info(duration: v.duration, displayAspect: v.displayAspect, quarterTurns: v.quarterTurns,
                    deviceName: describe(v.displayAspect), isStill: false)
    }

    private static func describe(_ aspect: Float) -> String {
        let a = max(Double(aspect), 1 / Double(aspect))
        return "\(a < 1.7 ? "tablet" : "phone"), \(aspect < 1 ? "portrait" : "landscape")"
    }

    /// Throws `Problem.differentShape` unless `new` matches `existing` closely enough to share a
    /// device. Screenshots are turned to match, so only recordings need the same rotation.
    public static func check(_ new: Info, against existing: Info) throws {
        let same = abs(new.displayAspect - existing.displayAspect) / existing.displayAspect < 0.02
            && (new.isStill || existing.isStill || new.quarterTurns == existing.quarterTurns)
        if !same { throw Problem.differentShape(existing.deviceName, new.deviceName) }
    }
}

/// Moves everything kept in recording seconds (edits, taps, blurs) when clips are rearranged:
/// reordered, removed, inserted or replaced. `sources[i]` is the old clip new clip `i` came from,
/// or nil for a clip that's new. A replaced clip keeps its old clip's timings where they still fit.
public struct FootageRemap {
    private let oldStarts: [Double]
    private let oldLengths: [Double]
    private let newStarts: [Double]
    private let newLengths: [Double]
    /// Old clip index -> new clip index (nil: removed).
    private let target: [Int?]
    private let fresh: [Int]

    public init(old: Footage, new: Footage, sources: [Int?]) {
        oldStarts = old.starts
        oldLengths = old.clips.map(\.duration)
        newStarts = new.starts
        newLengths = new.clips.map(\.duration)
        var t = [Int?](repeating: nil, count: old.clips.count)
        for (i, s) in sources.enumerated() { if let s, t.indices.contains(s) { t[s] = i } }
        target = t
        fresh = sources.indices.filter { sources[$0] == nil }
    }

    private func oldClip(at time: Double) -> Int? {
        for j in oldStarts.indices where time < oldStarts[j] + oldLengths[j] - 1e-9 && time >= oldStarts[j] - 1e-9 { return j }
        if let last = oldStarts.indices.last, abs(time - (oldStarts[last] + oldLengths[last])) < 1e-6 { return last }
        return nil
    }

    /// Where an old recording time ends up, or nil if its clip was removed (or it's past the end
    /// of a shorter replacement).
    public func map(_ time: Double) -> Double? {
        guard let j = oldClip(at: time), let i = target[j] else { return nil }
        let local = time - oldStarts[j]
        guard local <= newLengths[i] + 1e-6 else { return nil }
        return newStarts[i] + local
    }

    public func edits(_ e: EditList) -> EditList {
        var pieces: [EditSegment] = []
        for s in e.segments {
            if s.freeze {
                if let p = map(s.sourceStart) {
                    var n = s
                    n.sourceStart = p
                    n.sourceEnd = p
                    pieces.append(n)
                }
                continue
            }
            var first = true
            for j in oldStarts.indices {
                let a = max(s.sourceStart, oldStarts[j]), b = min(s.sourceEnd, oldStarts[j] + oldLengths[j])
                guard b - a > 1e-6, let i = target[j] else { continue }
                let la = a - oldStarts[j], lb = min(b - oldStarts[j], newLengths[i])
                guard lb - la > 0.01 else { continue }
                var n = s
                if !first { n.id = UUID(); n.transition = nil; n.transitionDuration = nil }
                first = false
                n.sourceStart = newStarts[i] + la
                n.sourceEnd = newStarts[i] + lb
                pieces.append(n)
            }
        }
        for i in fresh {
            pieces.append(EditSegment(sourceStart: newStarts[i], sourceEnd: newStarts[i] + newLengths[i]))
        }
        // Back into recording order (a freeze goes before the footage that starts where it holds).
        let ordered = pieces.enumerated().sorted { x, y in
            let (a, b) = (x.element, y.element)
            if abs(a.sourceStart - b.sourceStart) > 1e-6 { return a.sourceStart < b.sourceStart }
            if a.freeze != b.freeze { return a.freeze }
            return x.offset < y.offset
        }.map(\.element)
        var out = e
        out.segments = ordered.isEmpty ? [EditSegment(sourceStart: 0, sourceEnd: newLengths.first ?? 0.1)] : ordered
        return out
    }

    public func touches(_ set: TouchSet) -> TouchSet {
        var out = set
        out.tracks = set.tracks.compactMap { track in
            let pts = track.points.compactMap { p in map(Double(p.t)).map { TouchPoint(t: Float($0), x: p.x, y: p.y) } }
            return pts.isEmpty ? nil : TouchTrack(points: pts)
        }
        out.pointer = set.pointer?.remapped { map($0) }
        return out
    }

    public func hands(_ list: [HandClip]) -> [HandClip] {
        list.compactMap { c in
            guard let a = map(c.start) else { return nil }
            var n = c
            n.start = a
            n.end = max(a + 0.05, map(max(c.start, c.end - 1e-4)) ?? a + (c.end - c.start))
            return n
        }
    }

    public func typing(_ list: [TypedText]) -> [TypedText] {
        list.compactMap { typed in
            var n = typed
            if let keys = typed.recorded {
                n.recorded = keys.compactMap { k in map(k.t).map { t in Keystroke(t: t, keys: k.keys, until: k.until.map { t + ($0 - k.t) }) } }.sorted { $0.t < $1.t }
                guard let first = n.recorded?.first else { return nil }
                n.start = first.t
            } else {
                guard let start = map(typed.start) else { return nil }
                n.start = start
            }
            return n
        }
    }

    public func censors(_ list: [Censor]) -> [Censor] {
        list.compactMap { c in
            if c.wholeVideo { return c }
            guard let a = map(c.start) else { return nil }
            var n = c
            n.start = a
            n.end = max(a + 0.05, map(max(c.start, c.end - 1e-4)) ?? a + (c.end - c.start))
            return n
        }
    }
}
