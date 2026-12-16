import CoreGraphics
import Foundation

/// How the picture moves: where the device's screen sits in the frame, sampled over time (the
/// camera, device moves and the blends between them, as the renderer draws them), read as moves
/// and holds. Speed is reported, not judged; what reads as a mistake (a move that starts or stops
/// dead, moves that overlap, one too small to mean anything, a pause too short to rest on) is
/// flagged. What agents read after adding motion, as an editor would scrub it.
public struct MotionReport: Sendable {
    public struct Move: Sendable {
        public var start: Double
        public var end: Double
        /// Fastest the screen's corners travel, in frame heights a second.
        public var peakSpeed: Double
        public var peakAt: Double
        /// How far it went in all, in frame heights (the corner that moved most).
        public var travel: Double
        /// The screen's size at the end over its size at the start (above 1: it came closer).
        public var sizeChange: Double
        public var easesIn: Bool
        public var easesOut: Bool
        /// It starts (ends) with the device outside the frame: that end isn't seen, so isn't judged.
        public var fromOffFrame = false
        public var toOffFrame = false
        /// The camera and device moves under way while it happens.
        public var shotIDs: [UUID]
    }

    public struct Issue: Sendable {
        public enum Kind: String, Sendable { case abruptStart = "abrupt_start", abruptStop = "abrupt_stop", overlap, hesitant, shortHold = "short_hold", jump }
        public var kind: Kind
        public var time: Double
        public var end: Double?
        public var message: String
        public var shotIDs: [UUID] = []
    }

    public var moves: [Move] = []
    /// Stretches where the picture holds still, between start and end of the range.
    public var holds: [(start: Double, end: Double)] = []
    public var issues: [Issue] = []
    /// Speed at each sample (frame heights a second), for `curves`.
    public var speeds: [(time: Double, speed: Double)] = []

    /// Below this the picture reads as still (frame heights a second).
    static let still = 0.03

    /// `samples` at a steady step (a gap where the device isn't drawn is allowed); `aspect` the
    /// frame's width over its height; `shots` the moves on the timeline, in the same seconds.
    public static func analyze(_ samples: [DeviceSample], aspect: Double, shots: [CameraShot], step: Double) -> MotionReport {
        var report = MotionReport()
        guard samples.count >= 3, step > 0 else { return report }

        // How far the screen moved from one sample to the next: its corner that moved most, with
        // x in frame heights so a move across counts as one down does.
        func distance(_ a: DeviceSample, _ b: DeviceSample) -> Double {
            zip(a.screen, b.screen).map { p, q in
                hypot(Double(q.x - p.x) * aspect, Double(q.y - p.y))
            }.max() ?? 0
        }
        func size(_ s: DeviceSample) -> Double {
            // The quad's area (shoelace), its square root a length.
            let q = s.screen
            var a = 0.0
            for i in q.indices {
                let p = q[i], n = q[(i + 1) % q.count]
                a += Double(p.x * n.y - n.x * p.y) * aspect
            }
            return abs(a / 2).squareRoot()
        }

        // Whether any of the device is in the frame.
        func inFrame(_ s: DeviceSample) -> Bool {
            let xs = s.body.map(\.x), ys = s.body.map(\.y)
            guard let x0 = xs.min(), let x1 = xs.max(), let y0 = ys.min(), let y1 = ys.max() else { return false }
            return x1 > 0.01 && x0 < 0.99 && y1 > 0.01 && y0 < 0.99
        }

        // Speed between each pair of neighbouring samples, at their midpoint; a jump (a cut) is
        // noted and left out of the moves.
        var speeds: [(time: Double, speed: Double, from: Int)] = []
        for i in 1..<samples.count {
            let a = samples[i - 1], b = samples[i]
            let dt = b.time - a.time
            guard dt > step * 0.5, dt < step * 1.5 else { continue }
            let d = distance(a, b)
            let v = d / dt
            if d > 0.08 {
                let before = i >= 2 ? distance(samples[i - 2], a) : 0
                let after = i + 1 < samples.count ? distance(b, samples[i + 1]) : 0
                if d > 4 * max(before, after, 0.005) {
                    report.issues.append(Issue(kind: .jump, time: a.time, end: nil,
                        message: "The picture jumps at \(fmt(a.time)) s (a cut, or a move with no time to happen): if it isn't a cut, give the move time."))
                    continue
                }
            }
            speeds.append((a.time + dt / 2, v, i - 1))
        }
        report.speeds = speeds.map { ($0.time, $0.speed) }

        // Runs of movement, joining pauses shorter than two samples.
        var runs: [ClosedRange<Int>] = []
        var first: Int?
        var last = -10
        for (k, s) in speeds.enumerated() where s.speed > still {
            if let f = first, k - last > 2 || speeds[k].time - speeds[last].time > step * 3 {
                runs.append(f...last)
                first = k
            } else if first == nil {
                first = k
            }
            last = k
        }
        if let f = first { runs.append(f...last) }

        let cameraShots = shots.filter { $0.duration > 0 }
        for run in runs {
            let part = Array(speeds[run])
            guard let peak = part.max(by: { $0.speed < $1.speed }) else { continue }
            let start = part.first!.time - step / 2, end = part.last!.time + step / 2
            let a = samples[part.first!.from], b = samples[min(samples.count - 1, part.last!.from + 1)]
            let travel = part.reduce(0) { $0 + $1.speed * step }
            // A drift this small (a move settling) is part of the hold round it.
            guard travel >= 0.03 else { continue }
            // Eased: in its first (last) 0.12 s the move is still well under its peak.
            let edge = max(1, Int((0.12 / step).rounded()))
            let head = part.prefix(edge).map(\.speed).max() ?? 0
            let tail = part.suffix(edge).map(\.speed).max() ?? 0
            let long = end - start >= 0.3
            // At full speed straight away: most of its peak, and fast enough to see, within its
            // first (last) eighth of a second.
            let easesIn = !long || head < max(peak.speed * 0.6, 0.25)
            let easesOut = !long || tail < max(peak.speed * 0.6, 0.25)
            let ids = cameraShots.filter { $0.start < end && $0.start + $0.duration > start }.map(\.id)
            var move = Move(start: start, end: end, peakSpeed: peak.speed, peakAt: peak.time, travel: travel,
                            sizeChange: size(a) > 0 ? size(b) / size(a) : 1, easesIn: easesIn, easesOut: easesOut, shotIDs: ids)
            move.fromOffFrame = !inFrame(a)
            move.toOffFrame = !inFrame(b)
            report.moves.append(move)
            do {
                if !easesIn, !move.fromOffFrame {
                    report.issues.append(Issue(kind: .abruptStart, time: start, end: nil,
                        message: "The move at \(fmt(start)) s starts at full speed: ease it in.", shotIDs: ids))
                }
                if !easesOut, !move.toOffFrame {
                    report.issues.append(Issue(kind: .abruptStop, time: end, end: nil,
                        message: "The move ending at \(fmt(end)) s stops dead: ease it out.", shotIDs: ids))
                }
            }
        }

        // A camera or device move that hardly changes the picture over its whole span (however
        // slowly it goes): it reads as a hesitation, not a move.
        for shot in cameraShots where shot.duration > 0.4 {
            let inside = samples.filter { $0.time >= shot.start && $0.time <= shot.start + shot.duration }
            guard let first = inside.first, inside.count >= 3 else { continue }
            let most = inside.map { distance(first, $0) }.max() ?? 0
            let grew = inside.map { size(first) > 0 ? size($0) / size(first) : 1 }
            let sizeChange = max((grew.max() ?? 1) - 1, 1 - (grew.min() ?? 1))
            if most < 0.04, sizeChange < 0.06 {
                report.issues.append(Issue(kind: .hesitant, time: shot.start, end: shot.start + shot.duration,
                    message: "The \(shot.displayTitle.lowercased()) at \(fmt(shot.start))–\(fmt(shot.start + shot.duration)) s barely changes the picture: make it bolder, or drop it.",
                    shotIDs: [shot.id]))
            }
        }

        // Holds: before, between and after the moves.
        let lo = samples.first!.time, hi = samples.last!.time
        var cursor = lo
        for m in report.moves {
            if m.start - cursor > 0.01 { report.holds.append((cursor, m.start)) }
            cursor = max(cursor, m.end)
        }
        if hi - cursor > 0.01 { report.holds.append((cursor, hi)) }
        // Only a rest between two moves: the range's own ends aren't rests.
        for h in report.holds where h.start > lo + step && h.end < hi - step {
            let length = h.end - h.start
            if length < 0.3, length > 0 {
                report.issues.append(Issue(kind: .shortHold, time: h.start, end: h.end,
                    message: "The picture rests only \(fmt(length)) s at \(fmt(h.start)) s between moves: join them into one, or hold longer."))
            }
        }

        // Moves of the same thing that overlap (beyond each one's own blend).
        let sorted = cameraShots.sorted { $0.start < $1.start }
        for (i, a) in sorted.enumerated() {
            for b in sorted[(i + 1)...] where b.start < a.start + a.duration && a.target == b.target && a.deviceTrack == b.deviceTrack {
                let overlap = a.start + a.duration - b.start
                guard overlap > 0.05 else { continue }
                report.issues.append(Issue(kind: .overlap, time: b.start, end: min(a.start + a.duration, b.start + b.duration),
                    message: "Two \(a.isDevice ? "device" : "camera") moves overlap for \(fmt(overlap)) s from \(fmt(b.start)) s: they fight; end one before the next starts.",
                    shotIDs: [a.id, b.id]))
            }
        }
        report.issues.sort { $0.time < $1.time }
        return report
    }

    static func fmt(_ x: Double) -> String { String(format: "%.2f", x) }
}
