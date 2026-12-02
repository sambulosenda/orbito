import AVFoundation
import AnimatorBindings
import Foundation

/// One stretch of the edited video: a range of the recording at some speed, or a held frame.
public struct EditSegment: Equatable, Sendable, Identifiable, Codable {
    public var id = UUID()
    /// Recording seconds. A freeze holds the frame at `sourceStart`.
    public var sourceStart: Double
    public var sourceEnd: Double
    public var speed: Double = 1
    public var freeze = false
    /// Length of a freeze, in output seconds.
    public var hold: Double = 0
    /// How the device leaves the previous segment and arrives in this one (nil: a plain cut).
    public var transition: TransitionKind?
    /// Whole length of that transition, centred on the cut (nil: `defaultTransitionDuration`).
    public var transitionDuration: Double?

    public static let defaultTransitionDuration = 0.8

    public var duration: Double { freeze ? hold : (sourceEnd - sourceStart) / speed }

    public init(sourceStart: Double, sourceEnd: Double, speed: Double = 1, freeze: Bool = false, hold: Double = 0) {
        self.sourceStart = sourceStart
        self.sourceEnd = sourceEnd
        self.speed = speed
        self.freeze = freeze
        self.hold = hold
    }
}

/// The recording as edited: segments in recording order (so recording time only moves forward),
/// played back to back. Times called "edited" are on the resulting timeline.
public struct EditList: Equatable, Sendable, Codable {
    public var segments: [EditSegment]
    /// How the device leaves at the end of the video (nil: it stays). How it arrives at the start
    /// is the first segment's `transition`.
    public var exit: TransitionKind?

    public init(duration: Double) {
        segments = [EditSegment(sourceStart: 0, sourceEnd: duration)]
    }

    public var duration: Double { segments.reduce(0) { $0 + $1.duration } }

    /// Untouched: one segment covering the recording at normal speed.
    public func isIdentity(sourceDuration: Double) -> Bool {
        exit == nil && segments.first?.transition == nil && segments.count == 1 && !segments[0].freeze && segments[0].speed == 1
            && segments[0].sourceStart <= 0.001 && abs(segments[0].sourceEnd - sourceDuration) < 0.01
    }

    /// Start of each segment on the edited timeline.
    public var starts: [Double] {
        var t = 0.0
        return segments.map { s in defer { t += s.duration }; return t }
    }

    public func segmentIndex(at t: Double) -> Int? {
        var start = 0.0
        for (i, s) in segments.enumerated() {
            // A cut is where the lengths before it add up to, which rounding can put a hair past
            // a time that is on it (the playhead after a split): that time is the next clip's.
            if t < start + s.duration - 1e-6 || i == segments.count - 1 { return t >= start - 1e-6 ? i : nil }
            start += s.duration
        }
        return nil
    }

    /// Recording time shown at edited time `t`.
    public func sourceTime(at t: Double) -> Double {
        guard let i = segmentIndex(at: t) else { return segments.first?.sourceStart ?? 0 }
        let s = segments[i]
        if s.freeze { return s.sourceStart }
        return min(s.sourceEnd, s.sourceStart + (t - starts[i]) * s.speed)
    }

    /// Edited time where recording time `source` plays, or nil if it was cut (or only frozen).
    public func editedTime(ofSource source: Double) -> Double? {
        for (s, start) in zip(segments, starts) where !s.freeze {
            if source >= s.sourceStart - 1e-6 && source < s.sourceEnd {
                return start + (source - s.sourceStart) / s.speed
            }
        }
        return nil
    }

    /// Every edited time `source` plays at (a recording moment can play more than once).
    public func editedTimes(ofSource source: Double) -> [Double] {
        zip(segments, starts).compactMap { s, start in
            guard !s.freeze, source >= s.sourceStart - 1e-6, source < s.sourceEnd else { return nil }
            return start + (source - s.sourceStart) / s.speed
        }
    }

    /// The first play of recording moment `source` from edited time `after` on, else its first
    /// play: footage used twice (the opening again at the end) is found where a later shot uses it.
    public func editedTime(ofSource source: Double, from after: Double) -> Double? {
        let all = editedTimes(ofSource: source)
        return all.first { $0 >= after - 1e-6 } ?? all.first
    }

    /// Where the edited time `t` of this list plays in `new`, the same footage after an edit:
    /// the same place in the same clip (or the clip split from it), else the same recording
    /// moment where it plays nearest to where it was. Footage that's gone goes to where the next
    /// surviving clip now starts.
    public func moved(_ t: Double, to new: EditList) -> Double {
        guard let i = segmentIndex(at: t) else { return t }
        let oldStarts = starts, newStarts = new.starts
        let seg = segments[i]
        let src = sourceTime(at: t)
        func shows(_ n: EditSegment) -> Bool { !n.freeze && src >= n.sourceStart - 1e-6 && src <= n.sourceEnd + 1e-6 }
        if let j = new.segments.firstIndex(where: { $0.id == seg.id }) {
            let n = new.segments[j]
            if seg.freeze || n.freeze { return newStarts[j] + min(t - oldStarts[i], n.duration) }
            if shows(n) { return newStarts[j] + (src - n.sourceStart) / n.speed }
        }
        // A piece split off the clip since (a new clip within its footage) that shows the moment,
        // its very end too: the end of a video whose last clip got a freeze stays at the end.
        let known = Set(segments.map(\.id))
        if !seg.freeze, let j = new.segments.indices.filter({ j in
            let n = new.segments[j]
            return !known.contains(n.id) && n.sourceStart >= seg.sourceStart - 1e-6 && n.sourceEnd <= seg.sourceEnd + 1e-6 && shows(n)
        }).min(by: { abs(newStarts[$0] - t) < abs(newStarts[$1] - t) }) {
            return newStarts[j] + (src - new.segments[j].sourceStart) / new.segments[j].speed
        }
        // (A moment the recording plays twice, its first seconds again at the end say, stays at
        // the play it was at: the nearest, not the first.)
        if let e = new.editedTimes(ofSource: src).min(by: { abs($0 - t) < abs($1 - t) }) { return e }
        for k in (i + 1)..<segments.count {
            if let j = new.segments.firstIndex(where: { $0.id == segments[k].id }) { return newStarts[j] }
        }
        return new.duration
    }

    // MARK: Edits (all at edited times)

    /// Splits the segment under `t` in two. Returns false at an existing cut or inside a freeze.
    @discardableResult
    public mutating func split(at t: Double) -> Bool {
        guard let i = segmentIndex(at: t), !segments[i].freeze else { return false }
        let local = t - starts[i]
        guard local > 0.05, segments[i].duration - local > 0.05 else { return false }
        let src = sourceTime(at: t)
        var a = segments[i], b = segments[i]
        a.sourceEnd = src
        b.id = UUID()
        b.sourceStart = src
        b.transition = nil // a new cut starts plain
        b.transitionDuration = nil
        segments.replaceSubrange(i...i, with: [a, b])
        return true
    }

    /// Removes the edited range [from, to): splits at both ends and deletes what's between.
    public mutating func cut(from: Double, to: Double) {
        guard to - from > 0.05 else { return }
        split(at: to)
        split(at: from)
        let starts = self.starts
        segments = zip(segments, starts).filter { s, start in
            let mid = start + s.duration / 2
            return !(mid > from && mid < to)
        }.map(\.0)
        if segments.isEmpty { segments = [EditSegment(sourceStart: 0, sourceEnd: 0.1)] }
    }

    public mutating func delete(segment i: Int) {
        guard segments.indices.contains(i), segments.count > 1 else { return }
        segments.remove(at: i)
    }

    /// Moves a clip's start and/or end (recording seconds). A clip can grow only into recording
    /// time no other clip uses, never past the recording, and stays at least 0.1 s long. For a
    /// freeze, `end` is ignored; use `setHold`. Returns false if nothing could change.
    @discardableResult
    public mutating func trim(segment i: Int, sourceStart: Double? = nil, sourceEnd: Double? = nil, recordingLength: Double) -> Bool {
        guard segments.indices.contains(i), !segments[i].freeze else { return false }
        let seg = segments[i]
        let others = segments.indices.filter { $0 != i && !segments[$0].freeze }.map { segments[$0] }
        let floor = others.filter { $0.sourceEnd <= seg.sourceStart + 1e-6 }.map(\.sourceEnd).max() ?? 0
        let ceiling = others.filter { $0.sourceStart >= seg.sourceEnd - 1e-6 }.map(\.sourceStart).min() ?? recordingLength
        var a = sourceStart ?? seg.sourceStart, b = sourceEnd ?? seg.sourceEnd
        a = min(max(a, floor), b - 0.1)
        b = max(min(b, ceiling), a + 0.1)
        guard abs(a - seg.sourceStart) > 1e-4 || abs(b - seg.sourceEnd) > 1e-4 else { return false }
        segments[i].sourceStart = a
        segments[i].sourceEnd = b
        return true
    }

    /// Shows clip `i` `seconds` of recording later (earlier when negative), in the same place and
    /// for the same time: a slip. As far as recording time no other clip shows allows, never past
    /// the recording's ends. False if nothing could change.
    @discardableResult
    public mutating func slip(segment i: Int, by seconds: Double, recordingLength: Double) -> Bool {
        guard segments.indices.contains(i), !segments[i].freeze else { return false }
        return furthest(seconds, recordingLength: recordingLength) { e, d in
            e.segments[i].sourceStart += d
            e.segments[i].sourceEnd += d
        }
    }

    /// Moves the cut between clips `k` and `k + 1` by `seconds` (edited time; later when positive):
    /// the one clip gets longer by as much as the other gets shorter, so nothing after the cut
    /// moves. Each stays at least 0.1 s, and grows only into recording time no other clip shows.
    /// False if nothing could change.
    @discardableResult
    public mutating func roll(cut k: Int, by seconds: Double, recordingLength: Double) -> Bool {
        guard segments.indices.contains(k), segments.indices.contains(k + 1),
              !segments[k].freeze, !segments[k + 1].freeze else { return false }
        let (a, b) = (segments[k].speed, segments[k + 1].speed)
        return furthest(seconds, recordingLength: recordingLength) { e, d in
            e.segments[k].sourceEnd += d * a
            e.segments[k + 1].sourceStart += d * b
        }
    }

    /// Makes `change` by as much of `wanted` as leaves the clips it changes sound: each at least
    /// 0.1 s, within the recording, showing no recording time another clip shows (the others are
    /// as they were, however short). False if none of it does.
    private mutating func furthest(_ wanted: Double, recordingLength: Double, _ change: (inout EditList, Double) -> Void) -> Bool {
        let original = segments
        func changed(_ d: Double) -> EditList? {
            var e = self
            change(&e, d)
            let moved = e.segments.indices.filter {
                !e.segments[$0].freeze && (e.segments[$0].sourceStart != original[$0].sourceStart || e.segments[$0].sourceEnd != original[$0].sourceEnd)
            }
            for i in moved {
                let s = e.segments[i]
                guard s.sourceEnd - s.sourceStart >= 0.1 - 1e-9, s.sourceStart >= -1e-9, s.sourceEnd <= recordingLength + 1e-9 else { return nil }
                for j in e.segments.indices where j != i && !e.segments[j].freeze {
                    let o = e.segments[j]
                    if s.sourceStart < o.sourceEnd - 1e-6 && o.sourceStart < s.sourceEnd - 1e-6 { return nil }
                }
            }
            return e
        }
        if let e = changed(wanted) {
            guard abs(wanted) > 1e-4 else { return false }
            self = e
            return true
        }
        // The furthest that's sound: everything that limits it does so in a straight line.
        var (lo, hi) = (0.0, wanted)
        for _ in 0..<40 {
            let mid = (lo + hi) / 2
            if changed(mid) != nil { lo = mid } else { hi = mid }
        }
        guard abs(lo) > 1e-4, let e = changed(lo) else { return false }
        self = e
        return true
    }

    /// How long a freeze holds (output seconds).
    public mutating func setHold(_ seconds: Double, segment i: Int) {
        guard segments.indices.contains(i), segments[i].freeze else { return }
        segments[i].hold = max(0.1, seconds)
    }

    /// Moves clip `from` so it plays before the clip now at `to` (`to == segments.count`: last).
    /// The first position's transition is the video's entrance, so it stays at the first position
    /// whichever clip is there; other clips keep how they arrive.
    public mutating func move(segment from: Int, to: Int) {
        guard segments.indices.contains(from), to >= 0, to <= segments.count, to != from, to != from + 1 else { return }
        let entrance = segments[0].transition, entranceLength = segments[0].transitionDuration
        var seg = segments.remove(at: from)
        if from == 0 { seg.transition = nil; seg.transitionDuration = nil }
        segments.insert(seg, at: to > from ? to - 1 : to)
        if from == 0 || to == 0 {
            segments[0].transition = entrance
            segments[0].transitionDuration = entranceLength
        }
    }

    public mutating func setSpeed(_ speed: Double, segment i: Int) {
        guard segments.indices.contains(i), !segments[i].freeze else { return }
        segments[i].speed = min(max(speed, 0.1), 8)
    }

    /// Holds the frame at `t` for `seconds`, then carries on.
    public mutating func freeze(at t: Double, seconds: Double) {
        let src = sourceTime(at: t)
        split(at: t)
        // Right where the playhead was: before the clip that starts there (clips can be reordered,
        // so recording order doesn't say where that is).
        let insertAt = starts.firstIndex { abs($0 - t) < 1e-6 }
            ?? segmentIndex(at: t).map { $0 + 1 } ?? segments.count
        segments.insert(EditSegment(sourceStart: src, sourceEnd: src, freeze: true, hold: max(0.1, seconds)), at: insertAt)
    }

    /// Removes stretches of recording time (pauses, say) wherever they're still in the edit,
    /// keeping each segment's speed. Freezes stay. Each removal leaves a cut in the timeline.
    public mutating func removeSource(_ ranges: [Pause]) {
        let sorted = ranges.sorted { $0.start < $1.start }
        var out: [EditSegment] = []
        for s in segments {
            if s.freeze { out.append(s); continue }
            var pieces = [(s.sourceStart, s.sourceEnd)]
            for r in sorted {
                pieces = pieces.flatMap { a, b -> [(Double, Double)] in
                    guard r.end > a, r.start < b else { return [(a, b)] }
                    var kept: [(Double, Double)] = []
                    if r.start > a { kept.append((a, r.start)) }
                    if r.end < b { kept.append((r.end, b)) }
                    return kept
                }
            }
            for (i, (a, b)) in pieces.enumerated() where b - a > 0.02 {
                var n = s
                if i > 0 { n.id = UUID(); n.transition = nil; n.transitionDuration = nil }
                n.sourceStart = a
                n.sourceEnd = b
                out.append(n)
            }
        }
        if !out.isEmpty { segments = out }
    }

    /// Video and sound of the recording laid out as edited. Freezes hold one frame (and are silent).
    public func composition(of asset: AVAsset) async throws -> AVMutableComposition {
        let comp = AVMutableComposition()
        guard let video = try await asset.loadTracks(withMediaType: .video).first else { throw ExportError.noVideoTrack }
        let audio = try await asset.loadTracks(withMediaType: .audio).first
        let (transform, fps, range) = try await video.load(.preferredTransform, .nominalFrameRate, .timeRange)
        let frame = 1.0 / Double(fps > 1 ? fps : 30)
        // The last moment a frame can be held from: one frame before the video track ends.
        let lastHold = max(range.start.seconds, range.end.seconds - frame)
        guard let cv = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ExportError.reader("cannot build the edited video")
        }
        cv.preferredTransform = transform
        let ca = audio == nil ? nil : comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
        func time(_ s: Double) -> CMTime { CMTime(seconds: s, preferredTimescale: 6000) }
        var at = 0.0
        for s in segments {
            let out = s.duration
            guard out > 0.001 else { continue }
            if s.freeze {
                // Its one frame from inside the recording: a freeze on the very end (the playhead
                // at the last moment) would otherwise reach past the track, an empty stretch that
                // plays as no picture at all.
                let src = CMTimeRange(start: time(min(s.sourceStart, lastHold)), duration: time(frame))
                try cv.insertTimeRange(src, of: video, at: time(at))
                cv.scaleTimeRange(CMTimeRange(start: time(at), duration: time(frame)), toDuration: time(out))
                ca?.insertEmptyTimeRange(CMTimeRange(start: time(at), duration: time(out)))
            } else {
                let src = CMTimeRange(start: time(s.sourceStart), end: time(s.sourceEnd))
                try cv.insertTimeRange(src, of: video, at: time(at))
                if let ca, let audio { try ca.insertTimeRange(src, of: audio, at: time(at)) }
                if s.speed != 1 {
                    let inserted = CMTimeRange(start: time(at), duration: src.duration)
                    cv.scaleTimeRange(inserted, toDuration: time(out))
                    ca?.scaleTimeRange(inserted, toDuration: time(out))
                }
            }
            at += out
        }
        return comp
    }

    /// Transitions at the cuts, in output seconds from `trimStart`, plus the device's entrance at
    /// the start of the output and its exit at the end (`trimEnd`). An entrance or exit is the
    /// arriving or leaving half of a transition, so it takes twice the usual length. `lead` is
    /// where the video starts in the output (after an intro card); every time moves by it.
    public func deviceTransitions(from trimStart: Double, to trimEnd: Double, lead: Double = 0) -> [Transition] {
        var out = zip(segments, starts).dropFirst().compactMap { s, start -> Transition? in
            guard let kind = s.transition else { return nil }
            return Transition(at: lead + start - trimStart, kind: kind, duration: s.transitionDuration ?? EditSegment.defaultTransitionDuration)
        }
        if let first = segments.first, let kind = first.transition {
            out.append(Transition(at: lead, kind: kind, duration: 2 * (first.transitionDuration ?? EditSegment.defaultTransitionDuration)))
        }
        if let kind = exit {
            out.append(Transition(at: lead + trimEnd - trimStart, kind: kind, duration: 2 * EditSegment.defaultTransitionDuration))
        }
        return out
    }

    /// Touches moved onto the edited timeline; those in cut stretches are dropped.
    public func remap(_ set: TouchSet) -> TouchSet {
        var out = set
        out.tracks = set.tracks.compactMap { tr in
            let pts = tr.points.compactMap { p -> TouchPoint? in
                editedTime(ofSource: Double(p.t)).map { TouchPoint(t: Float($0), x: p.x, y: p.y) }
            }
            return pts.isEmpty ? nil : TouchTrack(points: pts)
        }
        out.pointer = set.pointer?.remapped { editedTime(ofSource: $0) }
        return out
    }
}
