import CoreGraphics
import Foundation

// MARK: - Callouts

extension Review {
    /// When a callout's label is up: from when it has popped in to its end.
    static func labelShown(_ c: Callout) -> ClosedRange<Double> { (c.start + 0.3)...max(c.start + 0.3, c.end) }

    /// A labelled callout up too briefly to read; one left up well past a tap during it (the
    /// screen usually changes on a tap, and its outline would ring whatever slid under it).
    static func calloutTiming(_ callouts: [Callout], taps: [Double], content: Double, aspect: OutputAspect) -> [ReviewIssue] {
        var out: [ReviewIssue] = []
        for c in callouts where c.start < content {
            let shown = labelShown(c)
            if c.hasLabel, shown.upperBound - shown.lowerBound < readingTime(c.text) - 0.05 {
                out.append(ReviewIssue(kind: .calloutBrief, start: c.start, end: c.end, target: .callout(c.id), aspect: aspect,
                                       message: "The callout “\(c.text)” is up for \(seconds(shown.upperBound - shown.lowerBound)), too short to read."))
            }
            if let tap = tapLeftBehind(c, taps: taps) {
                out.append(ReviewIssue(kind: .calloutAfterTap, start: tap, end: c.end, target: .callout(c.id), aspect: aspect,
                                       message: "The callout \(c.hasLabel ? "“\(c.text)” " : "")stays \(seconds(c.end - tap)) after its tap; the screen usually changes on a tap, so it would ring what comes next."))
            }
        }
        return out
    }

    /// A tap well inside a callout that it stays up long after.
    static func tapLeftBehind(_ c: Callout, taps: [Double]) -> Double? {
        taps.sorted().first { $0 > c.start + 0.3 && $0 < c.end - 0.8 }
    }

    /// Where `c`'s label is at device sample `s` in a frame of `aspect`.
    static func labelRect(_ c: Callout, at s: DeviceSample, aspect: OutputAspect, input: ReviewInput) -> CGRect? {
        CalloutRenderer.labelRect(c, frame: frame(aspect), screenCorners: s.screen, screen: input.screen, screenAspect: input.screenAspect)
    }

    /// Whether `c`'s label covers a title shown with it in `aspect` (a fifth of the smaller of
    /// the two, at any moment both are up); the first such title.
    static func titleUnder(_ c: Callout, titles: [Title], aspect: OutputAspect, device: [DeviceSample], input: ReviewInput) -> Title? {
        guard c.hasLabel else { return nil }
        let shown = labelShown(c)
        for t in titles {
            let both = max(shown.lowerBound, t.start)...max(max(shown.lowerBound, t.start), min(shown.upperBound, t.start + t.duration))
            guard both.upperBound - both.lowerBound > 0.05 else { continue }
            let box = bounds(t, aspect: aspect)
            for s in device where both.contains(s.time) {
                guard let label = labelRect(c, at: s, aspect: aspect, input: input) else { continue }
                let hit = label.intersection(box)
                guard !hit.isNull else { continue }
                if hit.width * hit.height > 0.2 * min(label.width * label.height, box.width * box.height) { return t }
            }
        }
        return nil
    }

    /// Whether `c`'s label lies over the device for half the time it's up or more: no room
    /// beside it on that side, so it was slid onto the screen (over the app, often over what it
    /// points at). A third of the label on the device counts.
    static func labelOnDevice(_ c: Callout, aspect: OutputAspect, device: [DeviceSample], input: ReviewInput) -> Bool {
        guard c.hasLabel else { return false }
        let shown = labelShown(c)
        let during = device.filter { shown.contains($0.time) }
        guard !during.isEmpty else { return false }
        let on = during.filter { s in
            guard let label = labelRect(c, at: s, aspect: aspect, input: input), s.bodyBox.intersects(label) else { return false }
            return area(clipped(s.body, to: label)) > 0.33 * label.width * label.height
        }
        return on.count * 2 >= during.count
    }

    static func calloutsOverTitles(_ input: ReviewInput, aspect: OutputAspect) -> [ReviewIssue] {
        guard let device = input.device[aspect], !device.isEmpty else { return [] }
        return input.callouts.compactMap { c in
            if let t = titleUnder(c, titles: input.titles, aspect: aspect, device: device, input: input) {
                return ReviewIssue(kind: .calloutOverTitle, start: max(c.start, t.start), end: min(c.end, t.start + t.duration),
                                   target: .callout(c.id), aspect: aspect,
                                   message: "The callout “\(c.text)” covers the title \(quoted(t)) in \(shapeName(aspect)).")
            }
            if labelOnDevice(c, aspect: aspect, device: device, input: input) {
                return ReviewIssue(kind: .calloutOnDevice, start: c.start, end: c.end, target: .callout(c.id), aspect: aspect,
                                   message: "The callout “\(c.text)” has no room beside the device in \(shapeName(aspect)), so its label sits over the screen.")
            }
            return nil
        }
    }

    public struct CalloutFixes: Equatable, Sendable {
        public var callouts: [Callout]
        /// Ended just after their tap.
        public var ended = 0
        /// Started earlier so they can be read.
        public var lengthened = 0
        /// Labels moved to another side, off a title or the device.
        public var moved = 0
        public var changed: Int { ended + lengthened + moved }
    }

    /// The callouts with what the review finds wrong with them put right: each ended just after
    /// a tap it would outlive, started earlier (never before the last one ends) if too short to
    /// read, and its label moved to the first side where it covers no title and has room beside
    /// the device (left where it is when no side does).
    public static func fixCallouts(_ input: ReviewInput) -> CalloutFixes {
        var fix = CalloutFixes(callouts: input.callouts.sorted { $0.start < $1.start })
        for i in fix.callouts.indices {
            var c = fix.callouts[i]
            if let tap = tapLeftBehind(c, taps: input.taps) {
                c.duration = max(0.8, tap + 0.3 - c.start)
                fix.ended += 1
            }
            let shown = labelShown(c)
            if c.hasLabel, shown.upperBound - shown.lowerBound < readingTime(c.text) - 0.05 {
                let earliest = i > 0 ? fix.callouts[i - 1].end + 0.05 : 0
                let start = max(earliest, c.end - readingTime(c.text) - 0.35)
                if start < c.start - 0.05 {
                    c.duration = c.end - start
                    c.start = start
                    fix.lengthened += 1
                }
            }
            fix.callouts[i] = c
        }
        let a = input.aspect
        if let device = input.device[a], !device.isEmpty {
            func clear(_ c: Callout) -> Bool {
                titleUnder(c, titles: input.titles, aspect: a, device: device, input: input) == nil
                    && !labelOnDevice(c, aspect: a, device: device, input: input)
            }
            for i in fix.callouts.indices {
                let c = fix.callouts[i]
                guard !clear(c) else { continue }
                let now = c.resolvedSide(screenAspect: input.screenAspect)
                let opposite: CalloutSide = [.left: .right, .right: .left, .above: .below, .below: .above][now] ?? .right
                for side in [opposite, .above, .below, .left, .right] where side != now {
                    var moved = c
                    moved.side = side
                    if clear(moved) {
                        fix.callouts[i] = moved
                        fix.moved += 1
                        break
                    }
                }
            }
        }
        return fix
    }
}
