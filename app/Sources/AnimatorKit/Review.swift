import CoreGraphics
import Foundation

/// A check of a whole edit for what spoils a demo video and is hard to see one frame at a time:
/// stretches where nothing happens, an ending that cuts off, zooms that flash by, titles too brief
/// or too small to read, and words that the frame's edge or a social app's buttons cover. Polish
/// Whole Video fixes what it can with the plain fixes here and lists the rest.
///
/// Times are video seconds (0 = the start of the trimmed video), as titles and camera moves use.
/// The thresholds follow common practice for videos watched on phones: something new at least
/// every two seconds, about 15 characters a second of reading plus half a second, at least 44 px
/// of text in a 1080 px frame, and key text 7% of the frame's shorter side in from every edge.
public enum Review {
    /// The longest stretch with nothing new before it counts as dead air.
    public static let deadAirLimit = 2.0
    /// What a dead stretch is cut down to (the first pass keeps a second of each pause too).
    public static let deadAirKeep = 1.0
    /// What a dead stretch at the very start is cut down to.
    public static let leadKeep = 0.5
    /// The end of the video, left alone: time for the camera to pull back from a last zoom, a beat
    /// on the result, and the device leaving (as the first pass leaves it).
    public static let endingRoom = 2.6
    /// How long the last thing that happens should stay on screen before the video ends.
    public static let finalHold = 1.5
    /// How long a device takes to leave at the end, when it does.
    public static let exitLength = EditSegment.defaultTransitionDuration
    /// A zoom shorter than this flashes by.
    public static let briefZoom = 1.2
    /// The smallest title, as a fraction of the frame's shorter side (44 px in a 1080 px frame).
    public static let titleFloor: Float = 0.041
    /// The smallest captions (32 px in a 1080 px frame).
    public static let captionFloor: Float = 0.03
    /// How far key text stays from every edge, as a fraction of the frame's shorter side.
    public static let edgeMargin: CGFloat = 0.07
    /// The parts of a 9:16 video that Reels, TikTok and Shorts cover, as fractions of its height.
    public static let socialBands: (top: CGFloat, bottom: CGFloat) = (0.10, 0.20)
    /// The App Store's limits on a preview's length.
    public static let previewLengths = OutputAspect.appStorePreviewLengths
    /// Slack in position checks, so a title placed right on a line isn't reported.
    static let tolerance: CGFloat = 0.004
    /// How far a device's body reaches past its screen, as a share of the screen's width.
    static let bezel: CGFloat = 0.035

    /// How long a line of text takes to read.
    public static func readingTime(_ text: String) -> Double {
        let chars = text.filter { !$0.isNewline }.count
        return max(1.2, 0.5 + Double(chars) / 15)
    }
}

/// What the review looks at, gathered from the project.
public struct ReviewInput: Sendable {
    public var aspect: OutputAspect
    /// Other shapes the video is exported in as well: their titles are checked, not moved.
    public var otherAspects: [OutputAspect] = []
    /// Where the cards sit; `content` is the video's length.
    public var timing: CardTiming
    public var titles: [Title] = []
    /// Captions, timed from the edited video's start (see `trimStart`).
    public var captions = CaptionTrack()
    public var trimStart: Double = 0
    public var shots: [CameraShot] = []
    /// When taps begin.
    public var taps: [Double] = []
    /// Where the screen changes in a recording without taps.
    public var moments: [ClosedRange<Double>] = []
    /// Where the screen holds still and the recording is silent. nil: not known (a screenshot,
    /// or no scan yet), and dead air isn't checked.
    public var stills: [ClosedRange<Double>]?
    /// Voice-over and sound clips, which are something happening even over a still screen.
    public var sounds: [ClosedRange<Double>] = []
    /// The device has an entrance in its first second.
    public var entrance = true
    /// The device leaves at the end.
    public var exit = false
    /// The end of the video is its out point, so footage can be added there (a held last frame).
    public var endIsOpen = true
    /// Where the device sits in the frame (of `aspect`) while the camera holds still. Empty: not
    /// known, and titles aren't checked against the device.
    public var device: [DeviceSample] = []

    public init(aspect: OutputAspect, timing: CardTiming) {
        self.aspect = aspect
        self.timing = timing
    }

    public var content: Double { timing.content }
}

/// The device's screen in the frame at a moment: the box around its corners (0...1, y down).
public struct DeviceSample: Equatable, Sendable {
    /// Video seconds, as titles use.
    public var time: Double
    public var screen: CGRect

    public init(time: Double, screen: CGRect) {
        self.time = time
        self.screen = screen
    }
}

public struct ReviewIssue: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable, CaseIterable {
        case deadAir, shortEnding, briefZoom, previewLength
        case titleBrief, titleSmall, titleOffFrame, titleCovered, titleNearEdge, titleOnDevice, titlesOverlap, titleLowContrast
        case captionsSmall, captionsCovered, captionsNearEdge
    }

    public enum Target: Hashable, Sendable {
        case title(UUID), shot(UUID), captions
    }

    public var kind: Kind
    public var start: Double
    public var end: Double
    public var target: Target?
    /// The shape it's about: the project's own, or another one the video is exported in.
    public var aspect: OutputAspect
    public var message: String

    public var id: String {
        let t: String
        switch target {
        case .title(let id): t = id.uuidString
        case .shot(let id): t = id.uuidString
        case .captions: t = "captions"
        case nil: t = ""
        }
        return "\(kind.rawValue)|\(aspect.rawValue)|\(t)|\(Int((start * 100).rounded()))"
    }
}

// MARK: - The check

extension Review {
    /// Everything the review finds, in the order it happens in the video.
    public static func check(_ input: ReviewInput) -> [ReviewIssue] {
        var out: [ReviewIssue] = []
        let a = input.aspect
        for gap in deadStretches(input) {
            let len = gap.upperBound - gap.lowerBound
            out.append(ReviewIssue(kind: .deadAir, start: gap.lowerBound, end: gap.upperBound, aspect: a,
                                   message: "Nothing happens for \(seconds(len)) here."))
        }
        if let end = ending(input), end.shortfall > 0.05 {
            let hold = max(0, input.content - end.lastChange)
            out.append(ReviewIssue(kind: .shortEnding, start: end.lastChange, end: input.content, aspect: a,
                                   message: "The video ends \(seconds(hold)) after the last thing happens; it needs about \(seconds(hold + end.shortfall)) to land."))
        }
        for s in input.shots where !s.isDevice && s.kind != .keyframes && s.duration < briefZoom - 0.01 && s.start < input.content {
            out.append(ReviewIssue(kind: .briefZoom, start: s.start, end: s.start + s.duration, target: .shot(s.id), aspect: a,
                                   message: "This \(s.kind == .zoomToArea ? "zoom" : "camera move") lasts \(seconds(s.duration)), too short to follow."))
        }
        if a.isAppStore, !previewLengths.contains(input.timing.total) {
            out.append(ReviewIssue(kind: .previewLength, start: 0, end: input.content, aspect: a,
                                   message: "App Store previews must be 15 to 30 seconds long; this one is \(seconds(input.timing.total))."))
        }
        out += titleTiming(input.titles, content: input.content, aspect: a)
        out += titlePlacement(input.titles, aspect: a, content: input.content, canvas: a, device: input.device)
        out += captionIssues(input.captions, aspect: a, trimStart: input.trimStart, canvas: a)
        for other in Set(input.otherAspects).subtracting([a]).sorted(by: { $0.rawValue < $1.rawValue }) {
            out += titlePlacement(input.titles, aspect: other, content: input.content, canvas: a)
            out += captionIssues(input.captions, aspect: other, trimStart: input.trimStart, canvas: a).filter { $0.kind != .captionsSmall }
        }
        return out.sorted { ($0.start, $0.kind.rawValue) < ($1.start, $1.kind.rawValue) }
    }

    static func seconds(_ s: Double) -> String {
        s < 9.95 ? String(format: "%.1f s", s) : String(format: "%.0f s", s)
    }

    static func quoted(_ t: Title) -> String {
        let text = t.text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
        return "“" + (text.count > 28 ? text.prefix(27) + "…" : text) + "”"
    }
}

// MARK: - Dead air and the ending

extension Review {
    /// Where something is happening: the screen moving, a tap, a title arriving or being read,
    /// speech, a camera move arriving, the entrance and the ending. Merged and in order.
    static func busy(_ input: ReviewInput) -> [ClosedRange<Double>] {
        let end = input.content
        var spans: [ClosedRange<Double>] = []
        func add(_ a: Double, _ b: Double) {
            let lo = max(0, a), hi = min(end, b)
            if hi > lo { spans.append(lo...hi) }
        }
        // The screen moves wherever it isn't still.
        var cursor = 0.0
        for s in (input.stills ?? []).sorted(by: { $0.lowerBound < $1.lowerBound }) {
            add(cursor, s.lowerBound)
            cursor = max(cursor, s.upperBound)
        }
        add(cursor, end)
        for t in input.taps { add(t - 0.3, t + 1.0) }
        for m in input.moments { add(m.lowerBound - 0.2, m.upperBound + 0.6) }
        for s in input.sounds { add(s.lowerBound, s.upperBound) }
        for t in input.titles where !t.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            add(t.start, t.start + min(t.duration, readingTime(t.text) + 0.3))
            add(t.start + t.duration - 0.4, t.start + t.duration)
        }
        if input.captions.enabled {
            for c in input.captions.cues { add(c.start - input.trimStart, c.end - input.trimStart) }
        }
        for s in input.shots {
            switch s.kind {
            case .keyframes:
                for k in s.keys { let t = s.start + k.at * s.duration; add(t - 0.4, t + 0.4) }
            case .zoomToArea:
                add(s.start, s.start + 1.0)
                add(s.start + s.duration - 0.8, s.start + s.duration)
            default:
                // Orbits, pushes and sweeps are moves in their own right.
                add(s.start, s.start + s.duration)
            }
        }
        if input.entrance { add(0, 1.2) }
        add(end - endingRoom, end)
        spans.sort { $0.lowerBound < $1.lowerBound }
        var merged: [ClosedRange<Double>] = []
        for s in spans {
            if let last = merged.last, s.lowerBound <= last.upperBound {
                merged[merged.count - 1] = last.lowerBound...max(last.upperBound, s.upperBound)
            } else {
                merged.append(s)
            }
        }
        return merged
    }

    /// Stretches longer than `deadAirLimit` where nothing happens. Only where the screen is still
    /// (see `busy`), so all of each can be cut.
    public static func deadStretches(_ input: ReviewInput) -> [ClosedRange<Double>] {
        guard input.stills != nil, input.content > endingRoom + deadAirLimit else { return [] }
        var gaps: [ClosedRange<Double>] = []
        var cursor = 0.0
        for b in busy(input) {
            if b.lowerBound - cursor > deadAirLimit + 0.05 { gaps.append(cursor...b.lowerBound) }
            cursor = max(cursor, b.upperBound)
        }
        if input.content - cursor > deadAirLimit + 0.05 { gaps.append(cursor...input.content) }
        return gaps
    }

    /// What to remove (video seconds) so no dead stretch is longer than a beat: each is cut
    /// down to `deadAirKeep` (`leadKeep` at the start), half of it left on either side so the
    /// cut lands on a still screen. At most `budget` seconds in all, longest stretches first.
    public static func deadAirCuts(_ input: ReviewInput, budget: Double = .infinity) -> [ClosedRange<Double>] {
        var cuts: [ClosedRange<Double>] = []
        for g in deadStretches(input) {
            let keep = g.lowerBound < 0.05 ? leadKeep : deadAirKeep
            let a = g.lowerBound + keep / 2, b = g.upperBound - keep / 2
            if b - a > 0.1 { cuts.append(a...b) }
        }
        var left = budget
        var taken: [ClosedRange<Double>] = []
        for c in cuts.sorted(by: { $0.upperBound - $0.lowerBound > $1.upperBound - $1.lowerBound }) {
            guard left > 0.1 else { break }
            let len = min(c.upperBound - c.lowerBound, left)
            let mid = (c.lowerBound + c.upperBound) / 2
            taken.append((mid - len / 2)...(mid + len / 2))
            left -= len
        }
        return taken.sorted { $0.lowerBound < $1.lowerBound }
    }

    /// The last thing that happens, and how much longer the video needs to run for it to land
    /// (plus the device's exit). nil when nothing is known to happen.
    public static func ending(_ input: ReviewInput) -> (lastChange: Double, shortfall: Double)? {
        let end = input.content
        guard end > 3 else { return nil }
        var last: [Double] = input.taps.map { $0 + 0.6 } + input.moments.map(\.upperBound)
        if let stills = input.stills {
            // The screen moves until the still it ends on (if it ends on one).
            let final = stills.first { $0.upperBound >= end - 0.05 && $0.lowerBound < end }
            last.append(final?.lowerBound ?? end)
        }
        guard let change = last.max() else { return nil }
        let need = finalHold + (input.exit ? exitLength : 0)
        return (change, max(0, need - (end - change)))
    }
}

// MARK: - Titles

extension Review {
    /// A frame of the shape, at 1080p (titles are sized from the shorter side, so this is exact).
    static func frame(_ aspect: OutputAspect) -> CGSize {
        let s = aspect.size(.hd1080)
        return CGSize(width: s.width, height: s.height)
    }

    /// Where a title's box lands in the frame (fractions, y down), turned with the title.
    public static func bounds(_ t: Title, aspect: OutputAspect) -> CGRect {
        let f = frame(aspect)
        let box = TitleRenderer.box(t, frame: f)
        var w = box.width * f.width, h = box.height * f.height
        if abs(t.rotation) > 0.5 {
            let r = CGFloat(t.rotation) * .pi / 180
            (w, h) = (abs(w * cos(r)) + abs(h * sin(r)), abs(w * sin(r)) + abs(h * cos(r)))
        }
        let fw = w / f.width, fh = h / f.height
        return CGRect(x: CGFloat(t.x) - fw / 2, y: CGFloat(t.y) - fh / 2, width: fw, height: fh)
    }

    /// The part of the frame key text should stay in: in from the edges, and clear of the
    /// parts a 9:16 video loses to the apps that play it full screen.
    public static func safeArea(_ aspect: OutputAspect) -> CGRect {
        let f = frame(aspect), m = edgeMargin * min(f.width, f.height)
        var top = m / f.height, bottom = 1 - m / f.height
        if aspect == .portrait {
            top = max(top, socialBands.top)
            bottom = min(bottom, 1 - socialBands.bottom)
        }
        return CGRect(x: m / f.width, y: top, width: 1 - 2 * m / f.width, height: bottom - top)
    }

    /// Titles that are checked for where they sit: ones in the 3D scene move with the camera, so
    /// their place in the frame isn't known from their position.
    static func placed(_ t: Title) -> Bool {
        t.depth != .scene && !t.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// A shape's name for messages about a shape other than the canvas's.
    static func shapeName(_ a: OutputAspect) -> String {
        a.isAppStore ? "the App Store shape" : a.rawValue
    }

    /// `canvas`: the shape on the canvas. Issues in any other shape say which. `device`: where the
    /// device sits in this shape's frame, when known.
    static func titlePlacement(_ titles: [Title], aspect: OutputAspect, content: Double, canvas: OutputAspect? = nil,
                               device: [DeviceSample] = []) -> [ReviewIssue] {
        let safe = safeArea(aspect), tol = tolerance
        let lead = canvas.map { $0 == aspect ? "" : "Exported in \(shapeName(aspect)): " } ?? ""
        var out: [ReviewIssue] = []
        for t in titles where placed(t) && t.start < content {
            let b = bounds(t, aspect: aspect)
            let name = quoted(t)
            var found: [(kind: ReviewIssue.Kind, message: String)] = []
            if b.minX < -tol || b.maxX > 1 + tol || b.minY < -tol || b.maxY > 1 + tol {
                found.append((.titleOffFrame, "\(name) runs off the frame."))
            } else if aspect == .portrait, b.minY < socialBands.top - tol || b.maxY > 1 - socialBands.bottom + tol {
                found.append((.titleCovered, b.minY < socialBands.top - tol
                    ? "Reels, TikTok and Shorts draw their own interface over the top of a 9:16 video; part of \(name) is under it."
                    : "Reels, TikTok and Shorts put captions and buttons over the bottom of a 9:16 video; part of \(name) is under them."))
            } else if b.minX < safe.minX - tol || b.maxX > safe.maxX + tol || b.minY < safe.minY - tol || b.maxY > safe.maxY + tol {
                found.append((.titleNearEdge, "\(name) is close to the edge of the frame, where phones round the corners and crop."))
            }
            if onDevice(t, aspect: aspect, content: content, device: device) {
                found.append((.titleOnDevice, t.depth == .back
                    ? "The device hides part of \(name), which is behind it."
                    : "\(name) sits across the edge of the device."))
            }
            for f in found {
                out.append(ReviewIssue(kind: f.kind, start: t.start, end: t.start + t.duration, target: .title(t.id), aspect: aspect,
                                       message: lead + f.message))
            }
        }
        return out
    }

    /// The device's edge runs through the title (or, with the title behind the device, the device
    /// covers some of it) for at least half the time it's on screen while the camera holds still.
    /// Not a title wholly over the screen, which is a choice (checked for contrast instead), nor a
    /// picture: a logo or a sticker often sits on the device's edge on purpose.
    static func onDevice(_ t: Title, aspect: OutputAspect, content: Double, device: [DeviceSample]) -> Bool {
        guard !device.isEmpty, placed(t), !t.isPicture else { return false }
        let end = min(t.start + t.duration, content)
        let shown = device.filter { $0.time >= t.start && $0.time <= end }
        guard !shown.isEmpty else { return false }
        let b = bounds(t, aspect: aspect), f = frame(aspect), tol = tolerance
        let hits = shown.filter { s in
            let dx = s.screen.width * bezel, dy = dx * f.width / f.height
            let over = s.screen.insetBy(dx: -dx, dy: -dy).intersection(b)
            guard !over.isNull, over.width > 0.005, over.height > 0.005 else { return false }
            return t.depth == .back || !s.screen.insetBy(dx: -tol, dy: -tol).contains(b)
        }.count
        return hits * 2 >= shown.count
    }

    static func titleTiming(_ titles: [Title], content: Double, aspect: OutputAspect) -> [ReviewIssue] {
        var out: [ReviewIssue] = []
        let shown = titles.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.start < content }
        for t in shown {
            let need = readingTime(t.text)
            let visible = min(t.duration, content - t.start)
            if visible < need - 0.05 {
                out.append(ReviewIssue(kind: .titleBrief, start: t.start, end: t.start + t.duration, target: .title(t.id), aspect: aspect,
                                       message: "\(quoted(t)) is on screen for \(seconds(visible)); reading it takes about \(seconds(need))."))
            }
            if t.size < titleFloor - 0.0005 {
                out.append(ReviewIssue(kind: .titleSmall, start: t.start, end: t.start + t.duration, target: .title(t.id), aspect: aspect,
                                       message: "\(quoted(t)) is too small to read on a phone."))
            }
        }
        let sorted = shown.sorted { $0.start < $1.start }
        for (i, a) in sorted.enumerated() {
            for b in sorted[(i + 1)...] where overlapping(a, b, aspect: aspect) {
                out.append(ReviewIssue(kind: .titlesOverlap, start: b.start, end: min(a.start + a.duration, b.start + b.duration),
                                       target: .title(b.id), aspect: aspect,
                                       message: "\(quoted(a)) and \(quoted(b)) are on screen at the same time, in the same place."))
            }
        }
        return out
    }

    /// On screen together for more than a moment, with their boxes crossing.
    static func overlapping(_ a: Title, _ b: Title, aspect: OutputAspect) -> Bool {
        let together = min(a.start + a.duration, b.start + b.duration) - max(a.start, b.start)
        guard together > 0.25 else { return false }
        if a.depth == .scene || b.depth == .scene { return false }
        return bounds(a, aspect: aspect).insetBy(dx: 0.005, dy: 0.005).intersects(bounds(b, aspect: aspect).insetBy(dx: 0.005, dy: 0.005))
    }

    public struct TitleFixes: Equatable, Sendable {
        public var titles: [Title]
        public var lengthened = 0
        public var enlarged = 0
        public var moved = 0
        /// Titles that now leave as the next one in their place arrives.
        public var retimed = 0
        public var changed: Int { lengthened + enlarged + moved + retimed }
    }

    /// Makes titles readable without touching their words: raises small ones to the smallest
    /// size that reads, moves them in from the edges (and out of the parts of 9:16 the apps
    /// cover), lets one leave as the next in its place arrives, and keeps each on screen long
    /// enough to read where there's room. `device`: where the device sits, which no title is moved onto.
    public static func fixTitles(_ titles: [Title], aspect: OutputAspect, content: Double, device: [DeviceSample] = []) -> TitleFixes {
        var fix = TitleFixes(titles: titles)
        var ts = titles
        var moved = Set<UUID>(), enlarged = Set<UUID>(), lengthened = Set<UUID>(), retimed = Set<UUID>()
        for i in ts.indices where !ts[i].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if ts[i].size < titleFloor - 0.0005 {
                ts[i].size = titleFloor
                enlarged.insert(ts[i].id)
            }
            if placed(ts[i]), place(&ts[i], aspect: aspect, content: content, device: device) { moved.insert(ts[i].id) }
        }
        // Two in the same place at once: the first leaves as the second arrives, if it has had
        // its reading time by then; otherwise the second waits for it.
        let order = ts.indices.filter { !ts[$0].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && ts[$0].start < content }
            .sorted { ts[$0].start < ts[$1].start }
        for (n, i) in order.enumerated() {
            for j in order[(n + 1)...] where overlapping(ts[i], ts[j], aspect: aspect) {
                if ts[j].start - ts[i].start >= readingTime(ts[i].text) - 0.05 {
                    ts[i].duration = ts[j].start - ts[i].start
                    retimed.insert(ts[i].id)
                } else {
                    let start = ts[i].start + ts[i].duration
                    let duration = min(ts[j].duration, content - start)
                    if duration >= readingTime(ts[j].text) - 0.05, !order.contains(where: { k in
                        k != i && k != j && ts[k].start < start + duration && ts[k].start + ts[k].duration > start
                            && bounds(ts[k], aspect: aspect).intersects(bounds(ts[j], aspect: aspect))
                    }) {
                        ts[j].start = start
                        ts[j].duration = duration
                        retimed.insert(ts[j].id)
                    }
                }
            }
        }
        // Long enough to read: later first, then earlier, never into another title in its place.
        for i in order {
            let need = readingTime(ts[i].text)
            guard min(ts[i].duration, content - ts[i].start) < need - 0.05 else { continue }
            let box = placed(ts[i]) ? bounds(ts[i], aspect: aspect) : nil
            func sharesPlace(_ k: Int) -> Bool {
                guard k != i, !ts[k].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
                guard let box, placed(ts[k]) else { return ts[k].depth == .scene && ts[i].depth == .scene }
                return box.intersects(bounds(ts[k], aspect: aspect))
            }
            let next = ts.indices.filter { sharesPlace($0) && ts[$0].start >= ts[i].start + 0.01 }.map { ts[$0].start }.min() ?? content
            let prev = ts.indices.filter { sharesPlace($0) && ts[$0].start < ts[i].start }.map { ts[$0].start + ts[$0].duration }.max() ?? 0
            let end = min(min(next, content), ts[i].start + need)
            let start = max(max(prev, 0), min(ts[i].start, end - need))
            if end - start > ts[i].duration + 0.05 || start < ts[i].start - 0.01 {
                ts[i].start = start
                ts[i].duration = end - start
                lengthened.insert(ts[i].id)
            }
        }
        fix.titles = ts
        fix.moved = moved.count
        fix.enlarged = enlarged.count
        fix.lengthened = lengthened.count
        fix.retimed = retimed.subtracting(lengthened).count
        return fix
    }

    /// Moves (and if it can't fit, shrinks, down to `titleFloor`) a title into the safe area.
    /// True if it changed. Not onto the device (see `onDevice`): a title that would land there
    /// stays as it was, for the review to list.
    static func place(_ t: inout Title, aspect: OutputAspect, content: Double = .infinity, device: [DeviceSample] = []) -> Bool {
        let safe = safeArea(aspect), tol = tolerance
        var b = bounds(t, aspect: aspect)
        let fits = { (b: CGRect) in
            b.minX >= safe.minX - tol && b.maxX <= safe.maxX + tol && b.minY >= safe.minY - tol && b.maxY <= safe.maxY + tol
        }
        guard !fits(b) else { return false }
        let before = t
        // A margin past the line, so it reads as placed rather than pushed against it.
        let area = safe.insetBy(dx: 0, dy: 0.008)
        for _ in 0..<4 where (b.width > area.width || b.height > area.height) && t.size > titleFloor {
            let scale = min(area.width / b.width, area.height / b.height) * 0.98
            t.size = max(titleFloor, t.size * Float(scale))
            b = bounds(t, aspect: aspect)
        }
        var x = CGFloat(t.x), y = CGFloat(t.y)
        if b.width >= area.width { x = area.midX } else {
            x = min(max(x, area.minX + b.width / 2), area.maxX - b.width / 2)
        }
        if b.height >= area.height { y = area.midY } else {
            y = min(max(y, area.minY + b.height / 2), area.maxY - b.height / 2)
        }
        t.x = Float(x)
        t.y = Float(y)
        if onDevice(t, aspect: aspect, content: content, device: device),
           !onDevice(before, aspect: aspect, content: content, device: device) {
            t = before
            return false
        }
        return true
    }
}

// MARK: - Captions

extension Review {
    /// The tallest caption's top and bottom in the frame (fractions), at the track's position.
    static func captionExtent(_ track: CaptionTrack, aspect: OutputAspect, position: CaptionPosition? = nil) -> (top: CGFloat, bottom: CGFloat)? {
        guard track.enabled, !track.cues.isEmpty else { return nil }
        var probe = track
        if let position { probe.style.position = position }
        probe.style.highlightWords = false
        // The longest cues wrap the most.
        probe.cues = Array(track.cues.sorted { $0.text.count > $1.text.count }.prefix(2))
        let layers = CaptionRenderer.layers(track: probe, frame: frame(aspect), trimStart: 0, palette: nil)
        guard let h = layers.map({ CGFloat($0.size) }).max(), let y = layers.first.map({ CGFloat($0.y) }) else { return nil }
        // The picture has room for the shadow around the pill; about a tenth of it each side.
        let box = h * 0.8
        return (y - box / 2, y + box / 2)
    }

    static func captionIssues(_ track: CaptionTrack, aspect: OutputAspect, trimStart: Double, canvas: OutputAspect? = nil) -> [ReviewIssue] {
        guard track.enabled, let first = track.cues.min(by: { $0.start < $1.start }) else { return [] }
        let lead = canvas.map { $0 == aspect ? "" : "Exported in \(shapeName(aspect)): " } ?? ""
        var out: [ReviewIssue] = []
        let at = max(0, first.start - trimStart), end = (track.cues.map(\.end).max() ?? first.end) - trimStart
        if track.style.size < captionFloor - 0.0005 {
            out.append(ReviewIssue(kind: .captionsSmall, start: at, end: end, target: .captions, aspect: aspect,
                                   message: "The captions are too small to read on a phone."))
        }
        if let e = captionExtent(track, aspect: aspect) {
            let safe = safeArea(aspect), tol = tolerance
            if aspect == .portrait, e.top < socialBands.top - tol || e.bottom > 1 - socialBands.bottom + tol {
                out.append(ReviewIssue(kind: .captionsCovered, start: at, end: end, target: .captions, aspect: aspect,
                                       message: lead + "Reels, TikTok and Shorts cover the \(e.top < socialBands.top ? "top" : "bottom") of a 9:16 video, where the captions are."))
            } else if e.top < safe.minY - tol || e.bottom > safe.maxY + tol {
                out.append(ReviewIssue(kind: .captionsNearEdge, start: at, end: end, target: .captions, aspect: aspect,
                                       message: lead + "The captions are close to the edge of the frame."))
            }
        }
        return out
    }

    /// Captions that read: at least `captionFloor`, and at a position in the safe area (the
    /// nearest that is, starting from the chosen one). Their words and timing stay.
    public static func fixCaptions(_ track: CaptionTrack, aspect: OutputAspect) -> (track: CaptionTrack, enlarged: Bool, moved: Bool) {
        var t = track
        guard t.enabled, !t.cues.isEmpty else { return (t, false, false) }
        let enlarged = t.style.size < captionFloor - 0.0005
        if enlarged { t.style.size = captionFloor }
        let placed = placeCaptions(t, aspect: aspect)
        return (placed.track, enlarged, placed.moved)
    }

    /// Captions at the nearest position (starting from the chosen one) that's in the safe area.
    public static func placeCaptions(_ track: CaptionTrack, aspect: OutputAspect) -> (track: CaptionTrack, moved: Bool) {
        var t = track
        guard t.enabled, !t.cues.isEmpty else { return (t, false) }
        let safe = safeArea(aspect), tol = tolerance
        func clear(_ p: CaptionPosition) -> Bool {
            guard let e = captionExtent(t, aspect: aspect, position: p) else { return true }
            return e.top >= safe.minY - tol && e.bottom <= safe.maxY + tol
        }
        var moved = false
        if !clear(t.style.position) {
            let order: [CaptionPosition] = t.style.position == .top ? [.top, .middle, .lowerThird] : [.lowerThird, .middle, .top]
            if let p = order.first(where: { $0 != t.style.position && clear($0) }) {
                t.style.position = p
                moved = true
            }
        }
        return (t, moved)
    }

    public struct ShapeFit: Equatable, Sendable {
        public var titles: [Title]
        public var captions: CaptionTrack
        public var movedTitles = 0
        public var movedCaptions = false
        public var changed: Bool { movedTitles > 0 || movedCaptions }
    }

    /// What a new shape needs: titles and captions moved into the part of its frame that shows
    /// (titles that can't fit shrunk, down to the smallest that reads). Nothing else changes:
    /// not their words, timing or size otherwise. No title is moved onto the device (`device`).
    public static func fitToShape(titles: [Title], captions: CaptionTrack, aspect: OutputAspect,
                                  device: [DeviceSample] = []) -> ShapeFit {
        var fit = ShapeFit(titles: titles, captions: captions)
        for i in fit.titles.indices where placed(fit.titles[i]) {
            if place(&fit.titles[i], aspect: aspect, device: device) { fit.movedTitles += 1 }
        }
        let c = placeCaptions(captions, aspect: aspect)
        fit.captions = c.track
        fit.movedCaptions = c.moved
        return fit
    }
}

// MARK: - Contrast

extension Review {
    /// Relative luminance (WCAG) of a colour.
    public static func luminance(_ c: Rgb) -> Double {
        func lin(_ v: Float) -> Double {
            let x = Double(min(max(v, 0), 1))
            return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b)
    }

    /// WCAG contrast ratio of two luminances (1 to 21).
    public static func contrast(_ a: Double, _ b: Double) -> Double {
        (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// The luminance a title's letters are drawn in.
    public static func textLuminance(_ t: Title) -> Double {
        t.gradient ? (luminance(t.color) + luminance(t.color2)) / 2 : luminance(t.color)
    }

    /// Titles whose letters can stand on anything: a pill or box behind them, or an outline.
    /// The others are checked against what's behind them.
    public static func carriesItsOwnContrast(_ t: Title) -> Bool { t.background != .none || t.stroke }

    /// Too little contrast to read: more than about a third of the points sampled across a title's
    /// letters land on something close to their colour (`behind`: the luminance under those of
    /// the `samples` points that land on the screen; the rest are on the backdrop around it).
    public static func hardToRead(text: Double, behind: [Double], samples: Int) -> Bool {
        guard samples > 0 else { return false }
        let poor = behind.filter { contrast(text, $0) < 2.5 }.count
        return Double(poor) / Double(samples) > 0.3
    }

    /// The title on a pill of its own, dark behind light letters and light behind dark ones, so it
    /// reads over anything.
    public static func backed(_ t: Title) -> Title {
        var b = t
        b.background = .pill
        b.backgroundColor = textLuminance(t) > 0.35 ? Rgb(r: 0.08, g: 0.08, b: 0.1) : Rgb(r: 0.97, g: 0.97, b: 0.98)
        return b
    }

    public static func lowContrastIssue(_ t: Title, aspect: OutputAspect) -> ReviewIssue {
        ReviewIssue(kind: .titleLowContrast, start: t.start, end: t.start + t.duration, target: .title(t.id), aspect: aspect,
                    message: "\(quoted(t)) is hard to read over the app's screen behind it.")
    }
}

// MARK: - Camera moves

extension Review {
    /// Zooms and moves that flash by, lengthened to `briefZoom` where the next move and the end
    /// leave room. Returns the moves and how many changed.
    public static func fixZooms(_ shots: [CameraShot], content: Double) -> (shots: [CameraShot], lengthened: Int) {
        var out = shots, n = 0
        for i in out.indices where !out[i].isDevice && out[i].kind != .keyframes && out[i].duration < briefZoom - 0.01 {
            let next = out.indices.filter { $0 != i && !out[$0].isDevice && out[$0].start > out[i].start + 0.01 }
                .map { out[$0].start }.min() ?? content
            let d = min(briefZoom, min(next, content) - out[i].start)
            if d > out[i].duration + 0.05 {
                out[i].duration = d
                n += 1
            }
        }
        return (out, n)
    }
}

// MARK: - From video seconds to recording seconds

extension EditList {
    /// The recording time playing in edited range `from...to`, as stretches to remove with
    /// `removeSource`. Freezes have none.
    public func sourceRanges(editedFrom from: Double, to: Double) -> [Pause] {
        var out: [Pause] = []
        for (s, at) in zip(segments, starts) where !s.freeze {
            let a = max(from, at), b = min(to, at + s.duration)
            guard b - a > 0.01 else { continue }
            out.append(Pause(start: s.sourceStart + (a - at) * s.speed, end: s.sourceStart + (b - at) * s.speed))
        }
        return out
    }
}
