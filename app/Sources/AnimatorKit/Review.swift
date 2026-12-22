import CoreGraphics
import Foundation

/// A check of a whole edit for what spoils a demo video and is hard to see one frame at a time:
/// stretches where nothing happens, an ending that cuts off, zooms that flash by, titles too brief
/// or too small to read, words that the frame's edge, a social app's buttons or the device cover,
/// cuts through a touch, a device against the frame's edge or turned away from its title, and
/// more than two typefaces. Polish Whole Video fixes what it can with the plain fixes here and
/// lists the rest.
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
    /// When where the device sits is checked (seconds of a video `content` long): every quarter
    /// second but its entrance, the first second (when it has one), and its exit (when it leaves).
    public static func deviceTimes(content: Double, entrance: Bool, exit: Bool) -> [Double] {
        let from = entrance ? 1.0 : 0, to = exit ? content - exitLength : content
        guard to > from else { return [] }
        return Array(stride(from: from, through: to, by: sampleStep))
    }
    /// How far apart `deviceTimes` are.
    public static let sampleStep = 0.25
    /// How long a run of samples (first to last) lasts: each stands for its own quarter second, so
    /// a title hidden for 0.6 s that two samples catch counts as half a second, not a quarter.
    public static func lasts(_ run: ClosedRange<Double>) -> Double { run.upperBound - run.lowerBound + sampleStep }
    /// A headline hidden by the device this long is missed: the review lists it and the director
    /// pulls back the shot that does it.
    public static let hiddenTitleSeconds = 0.5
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
    /// Callouts, timed as titles are; `screen` is the part of the recording on the device's
    /// screen (after a crop) and `screenAspect` its shape there, for where their labels land.
    public var callouts: [Callout] = []
    public var screen = CGRect(x: 0, y: 0, width: 1, height: 1)
    public var screenAspect: CGFloat = 0.46
    /// Captions, timed from the edited video's start (see `trimStart`).
    public var captions = CaptionTrack()
    public var trimStart: Double = 0
    public var shots: [CameraShot] = []
    /// When taps begin.
    public var taps: [Double] = []
    /// Each touch from the finger going down to it lifting, in recording seconds (not video
    /// seconds), with `edits`: how the recording is cut.
    public var gestures: [ClosedRange<Double>] = []
    public var edits: EditList?
    /// Where the screen changes in a recording without taps.
    public var moments: [ClosedRange<Double>] = []
    /// Where the screen holds still and the recording is silent. nil: not known (a screenshot,
    /// or no scan yet), and dead air isn't checked.
    public var stills: [ClosedRange<Double>]?
    /// Voice-over and sound clips, which are something happening even over a still screen.
    public var sounds: [ClosedRange<Double>] = []
    /// A foldable opening or shutting (video seconds): the screen recorded shows nothing of it,
    /// but the device is turning, and the screen it lights needs a beat.
    public var folds: [ClosedRange<Double>] = []
    /// The device has an entrance in its first second.
    public var entrance = true
    /// The device leaves at the end.
    public var exit = false
    /// The outro plays over the app, the device holding its last screen under the words: the
    /// card's time is the ending's hold.
    public var outroOverApp = false
    /// The end of the video is its out point, so footage can be added there (a held last frame).
    public var endIsOpen = true
    /// Where the device sits through the video, in each shape it's known for. A shape without
    /// it: titles there aren't checked against the device.
    public var device: [OutputAspect: [DeviceSample]] = [:]
    /// The video is exported in its own shape (`aspect`), so where things sit in it matters.
    /// Off when it goes out only in `otherAspects` (Share mode's destinations).
    public var canvasExported = true

    public init(aspect: OutputAspect, timing: CardTiming) {
        self.aspect = aspect
        self.timing = timing
    }

    public var content: Double { timing.content }
}

/// Where the device is in the frame at a moment: its screen's corners and its body's (the
/// outline round the screen), going round, as 0...1 of the frame (y down).
public struct DeviceSample: Equatable, Sendable {
    /// Video seconds, as titles use.
    public var time: Double
    public let screen: [CGPoint]
    public let body: [CGPoint]
    /// The box round `body`, to rule out quickly what's nowhere near it.
    let bodyBox: CGRect

    public init(time: Double, screen: [CGPoint], body: [CGPoint]) {
        self.time = time
        self.screen = screen
        self.body = body
        let xs = body.map(\.x), ys = body.map(\.y)
        bodyBox = CGRect(x: xs.min() ?? 0, y: ys.min() ?? 0, width: (xs.max() ?? 0) - (xs.min() ?? 0), height: (ys.max() ?? 0) - (ys.min() ?? 0))
    }

    /// A device held straight on, its screen and body these boxes.
    public init(time: Double, screen: CGRect, body: CGRect) {
        func corners(_ r: CGRect) -> [CGPoint] {
            [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)]
        }
        self.init(time: time, screen: corners(screen), body: corners(body))
    }
}

public struct ReviewIssue: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable, CaseIterable {
        case deadAir, shortEnding, briefZoom, previewLength, cutMidGesture, deviceAtEdge, deviceTurnedAway, tooManyFonts
        case titleBrief, titleSmall, titleOffFrame, titleCovered, titleNearEdge, titleOnDevice, titlesOverlap, titleLowContrast
        case captionsSmall, captionsCovered, captionsNearEdge
        case calloutBrief, calloutAfterTap, calloutOverTitle, calloutOnDevice
        case closeUpEmpty
    }

    public enum Target: Hashable, Sendable {
        case title(UUID), shot(UUID), captions, callout(UUID)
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
        case .callout(let id): t = id.uuidString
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
        if input.canvasExported, a.isAppStore, !previewLengths.contains(input.timing.total) {
            out.append(ReviewIssue(kind: .previewLength, start: 0, end: input.content, aspect: a,
                                   message: "App Store previews must be 15 to 30 seconds long; this one is \(seconds(input.timing.total))."))
        }
        for cut in gestureCuts(input) {
            let what = cut.gesture.upperBound - cut.gesture.lowerBound < 0.3 ? "tap" : "gesture"
            out.append(ReviewIssue(kind: .cutMidGesture, start: cut.at, end: cut.at, aspect: a,
                                   message: "This cut comes while a finger is on the screen, so the \(what) is cut short."))
        }
        let families = typefaces(input)
        if families.count > 2 {
            out.append(ReviewIssue(kind: .tooManyFonts, start: 0, end: input.content, aspect: a,
                                   message: "The words on screen use \(families.count) typefaces (\(families.joined(separator: ", "))); two at most read as one design."))
        }
        out += titleTiming(input.titles, content: input.content, aspect: a)
        out += calloutTiming(input.callouts, taps: input.taps, content: input.content, aspect: a)
        // Captions too small are too small in every shape: said for the first shape checked.
        var sizeChecked = false
        if input.canvasExported {
            out += titlePlacement(input.titles, aspect: a, content: input.content, canvas: a, device: input.device[a] ?? [])
            out += calloutsOverTitles(input, aspect: a)
            out += captionIssues(input.captions, aspect: a, trimStart: input.trimStart, canvas: a)
            out += edgeIssues(input.device[a] ?? [], aspect: a, canvas: a, busy: [])
            sizeChecked = true
        }
        for other in Set(input.otherAspects).subtracting([a]).sorted(by: { $0.rawValue < $1.rawValue }) {
            out += titlePlacement(input.titles, aspect: other, content: input.content, canvas: a, device: input.device[other] ?? [])
            out += calloutsOverTitles(input, aspect: other)
            out += captionIssues(input.captions, aspect: other, trimStart: input.trimStart, canvas: a)
                .filter { $0.kind != .captionsSmall || !sizeChecked }
            out += edgeIssues(input.device[other] ?? [], aspect: other, canvas: a, busy: [])
            sizeChecked = true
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
        // A finger held down (a long press, a slow drag) is something happening, still screen or not.
        for g in input.gestures {
            guard let a = input.edits.map({ $0.editedTime(ofSource: g.lowerBound) }) ?? g.lowerBound,
                  let b = input.edits.map({ $0.editedTime(ofSource: g.upperBound) }) ?? g.upperBound else { continue }
            add(a - input.trimStart - 0.3, b - input.trimStart + 0.6)
        }
        for m in input.moments { add(m.lowerBound - 0.2, m.upperBound + 0.6) }
        for s in input.sounds { add(s.lowerBound, s.upperBound) }
        for f in input.folds { add(f.lowerBound - 0.4, f.upperBound + 1.0) }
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
            // The screen moves until the still it ends on (if it ends on one): stills that touch
            // count as one (a pause, then the last frame held after it).
            var from = end
            for still in stills.sorted(by: { $0.upperBound > $1.upperBound }) where still.upperBound >= from - 0.1 && still.lowerBound < from {
                from = still.lowerBound
            }
            last.append(from)
        }
        guard let change = last.max() else { return nil }
        let need = finalHold + (input.exit ? exitLength : 0)
        let card = input.outroOverApp ? max(0, input.timing.outro - CardTiming.outroOverlap) : 0
        return (change, max(0, need - (end - change) - card))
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
        if a.isAppStore { return "the App Store preview shape" }
        if a.isAppStoreScreenshot { return "the App Store screenshot shape" }
        return a == .custom ? "the custom canvas shape" : a.rawValue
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
            if turnedAway(t, aspect: aspect, content: content, device: device) != nil {
                found.append((.deviceTurnedAway, "The device is turned away from \(name), beside it."))
            }
            for f in found {
                out.append(ReviewIssue(kind: f.kind, start: t.start, end: t.start + t.duration, target: .title(t.id), aspect: aspect,
                                       message: lead + f.message))
            }
        }
        return out
    }

    /// The device's edge runs through the title (or, with the title behind the device, the device
    /// covers some of it) for at least half the time it's on screen: a moment as the device or
    /// the camera moves past isn't counted. Not a title wholly over the screen, which is a
    /// choice (checked for contrast instead), nor one in front on a pill or outlined, which reads
    /// over anything, nor a picture: a logo or a sticker often sits on the device's edge on purpose.
    static func onDevice(_ t: Title, aspect: OutputAspect, content: Double, device: [DeviceSample]) -> Bool {
        guard checksDevice(t), !device.isEmpty else { return false }
        return onDevice(bounds(t, aspect: aspect), behind: t.depth == .back,
                        shown: device.filter { $0.time >= t.start && $0.time <= min(t.start + t.duration, content) })
    }

    static func checksDevice(_ t: Title) -> Bool {
        placed(t) && !t.isPicture && (t.depth == .back || !carriesItsOwnContrast(t))
    }

    /// `onDevice` for a title's box `b`, with the moments it's on screen. A title behind the
    /// device also counts when the device hides most of it for half a second or more at a time
    /// (the camera pushing in on the device while a headline sits behind it), however long the
    /// rest: as long as the director lets a beat cover a title before it pulls that beat back.
    static func onDevice(_ b: CGRect, behind: Bool, shown: [DeviceSample]) -> Bool {
        let (most, hiddenFor) = deviceOver(b, behind: behind, shown: shown)
        return most || hiddenFor >= hiddenTitleSeconds
    }

    /// A title behind the device that only a close-up hides (the device clear of it the rest of
    /// the time): the camera, not where it stands, is what hides it.
    static func hiddenByCloseUp(_ t: Title, aspect: OutputAspect, content: Double, device: [DeviceSample]) -> Bool {
        guard t.depth == .back, checksDevice(t), !device.isEmpty else { return false }
        let (most, hiddenFor) = deviceOver(bounds(t, aspect: aspect), behind: true,
                                           shown: device.filter { $0.time >= t.start && $0.time <= min(t.start + t.duration, content) })
        return !most && hiddenFor >= hiddenTitleSeconds
    }

    /// Whether the device is on title box `b` for half the moments it's on screen or more, and the
    /// longest it hides most of a title behind it at a time (seconds).
    private static func deviceOver(_ b: CGRect, behind: Bool, shown: [DeviceSample]) -> (most: Bool, hiddenFor: Double) {
        let whole = b.width * b.height
        guard !shown.isEmpty, whole > 0 else { return (false, 0) }
        var hits = 0
        var hidden: ClosedRange<Double>?
        var longest = 0.0
        for s in shown.sorted(by: { $0.time < $1.time }) {
            let on = s.bodyBox.intersects(b) ? area(clipped(s.body, to: b)) : 0
            // More than a sliver of it on the device, and (in front) not all over the screen.
            if on > 0.05 * whole, behind || area(clipped(s.screen, to: b)) < 0.95 * whole { hits += 1 }
            if behind, on > 0.5 * whole {
                hidden = hidden.map { $0.lowerBound...s.time } ?? s.time...s.time
                longest = max(longest, lasts(hidden!))
            } else {
                hidden = nil
            }
        }
        return (hits * 2 >= shown.count, longest)
    }

    /// Whether the device at `s` covers title `t` (or runs across it): what the director checks
    /// a close framing against.
    public static func blocks(_ s: DeviceSample, _ t: Title, aspect: OutputAspect) -> Bool {
        guard checksDevice(t), s.time >= t.start, s.time <= t.start + t.duration else { return false }
        let b = bounds(t, aspect: aspect)
        let whole = b.width * b.height
        guard whole > 0, s.bodyBox.intersects(b) else { return false }
        let on = area(clipped(s.body, to: b))
        if t.depth == .back { return on > 0.05 * whole }
        return on > 0.05 * whole && area(clipped(s.screen, to: b)) < 0.95 * whole
    }

    /// The titles `onDevice`, by id.
    public static func titlesOnDevice(_ titles: [Title], aspect: OutputAspect, content: Double, device: [DeviceSample]) -> Set<UUID> {
        Set(titles.filter { $0.start < content && onDevice($0, aspect: aspect, content: content, device: device) }.map(\.id))
    }

    /// The part of polygon `p` (corners in order) inside `r`.
    static func clipped(_ p: [CGPoint], to r: CGRect) -> [CGPoint] {
        let edges: [(CGPoint) -> CGFloat] = [{ $0.x - r.minX }, { r.maxX - $0.x }, { $0.y - r.minY }, { r.maxY - $0.y }]
        var out = p
        for inside in edges {
            guard var s = out.last else { break }
            let input = out
            out = []
            for e in input {
                let (ds, de) = (inside(s), inside(e))
                let cross = { CGPoint(x: s.x + (e.x - s.x) * ds / (ds - de), y: s.y + (e.y - s.y) * ds / (ds - de)) }
                if de >= 0 {
                    if ds < 0 { out.append(cross()) }
                    out.append(e)
                } else if ds >= 0 {
                    out.append(cross())
                }
                s = e
            }
        }
        return out
    }

    /// A polygon's area (its corners in order, either way round).
    static func area(_ p: [CGPoint]) -> CGFloat {
        guard p.count > 2 else { return 0 }
        var sum: CGFloat = 0
        for (a, b) in zip(p, p.dropFirst() + [p[0]]) { sum += a.x * b.y - b.x * a.y }
        return abs(sum) / 2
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
        /// Titles moved off the device.
        public var cleared = 0
        /// Which ones.
        public var clearedTitles: Set<UUID> = []
        /// Titles that now leave as the next one in their place arrives.
        public var retimed = 0
        public var changed: Int { lengthened + enlarged + moved + cleared + retimed }
    }

    /// Makes titles readable without touching their words: raises small ones to the smallest
    /// size that reads, moves them in from the edges (and out of the parts of 9:16 the apps
    /// cover) and off the device (`device`, where it sits), lets one leave as the next in its
    /// place arrives, and keeps each on screen long enough to read where there's room.
    public static func fixTitles(_ titles: [Title], aspect: OutputAspect, content: Double, device: [DeviceSample] = []) -> TitleFixes {
        var fix = TitleFixes(titles: titles)
        var ts = titles
        var moved = Set<UUID>(), cleared = Set<UUID>(), enlarged = Set<UUID>(), lengthened = Set<UUID>(), retimed = Set<UUID>()
        for i in ts.indices where !ts[i].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if ts[i].size < titleFloor - 0.0005 {
                ts[i].size = titleFloor
                enlarged.insert(ts[i].id)
            }
            guard placed(ts[i]) else { continue }
            let others = ts.enumerated().filter { $0.offset != i }.map(\.element)
            let done = place(&ts[i], aspect: aspect, content: content, device: device, others: others)
            if done.moved { moved.insert(ts[i].id) }
            if done.cleared { cleared.insert(ts[i].id) }
        }
        // Two in the same place at once: the first leaves as the second arrives, if it has had
        // its reading time by then; otherwise the second waits for it, or else goes to the
        // nearest spot clear of the rest (and of the device).
        var separated = Set<UUID>()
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
                    } else if placed(ts[j]), placed(ts[i]) {
                        let others = ts.enumerated().filter { $0.offset != j }.map(\.element)
                        if let spot = clearSpot(ts[j], near: ts[j], aspect: aspect, content: content, device: device, others: others) {
                            ts[j] = spot
                            separated.insert(ts[j].id)
                        }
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
        // Off the device again, now that each is on screen for as long as it will be: one given
        // more time to be read can run into the time the device is under it.
        for i in ts.indices where onDevice(ts[i], aspect: aspect, content: content, device: device) {
            let others = ts.enumerated().filter { $0.offset != i }.map(\.element)
            if let spot = clearSpot(ts[i], near: ts[i], aspect: aspect, content: content, device: device, others: others) {
                ts[i] = spot
                cleared.insert(ts[i].id)
            }
        }
        fix.titles = ts
        fix.moved = moved.subtracting(cleared).count
        fix.cleared = cleared.count
        fix.clearedTitles = cleared
        fix.enlarged = enlarged.count
        fix.lengthened = lengthened.count
        fix.retimed = retimed.subtracting(lengthened).union(separated).count
        return fix
    }

    /// Moves (and if it can't fit, shrinks, down to `titleFloor`) a title into the safe area,
    /// then off the device (`device`, see `onDevice`) to the nearest spot clear of it and of the
    /// `others` on screen with it (see `clearSpot`). Where there's no such spot it's never moved
    /// onto the device: it stays as it was, for the review to list.
    static func place(_ t: inout Title, aspect: OutputAspect, content: Double = .infinity, device: [DeviceSample] = [],
                      others: [Title] = []) -> (moved: Bool, cleared: Bool) {
        let safe = safeArea(aspect), tol = tolerance
        let before = t
        var b = bounds(t, aspect: aspect)
        let fits = b.minX >= safe.minX - tol && b.maxX <= safe.maxX + tol && b.minY >= safe.minY - tol && b.maxY <= safe.maxY + tol
        if !fits {
            // A margin past the line, so it reads as placed rather than pushed against it.
            let area = safe.insetBy(dx: 0, dy: 0.008)
            // Too wide: on two lines first, at its size, before anything smaller. A headline (three
            // words or more) that has to move in from a side goes on two lines too, so it moves
            // less and keeps to its side, rather than sliding across what's beside it.
            if let two = wrapped(t) {
                let tb = bounds(two, aspect: aspect)
                let sideways = b.minX < area.minX - tol || b.maxX > area.maxX + tol
                if tb.width < b.width && (b.width > area.width || sideways && t.text.split(separator: " ").count >= 3) {
                    t = two
                    b = tb
                }
            }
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
        }
        guard onDevice(t, aspect: aspect, content: content, device: device) else { return (!fits, false) }
        // Behind the device and hidden only while the camera's in close: the close-up is what's
        // wrong, not where the title stands. It stays, for the review to list: brought in front it
        // would cover the very part of the app the close-up is there to show, and moved away it
        // would only go to a corner the close-up crops anyway. (The director pulls back where it
        // would hide a title, so its own close-ups never leave one hidden.)
        if hiddenByCloseUp(t, aspect: aspect, content: content, device: device) {
            return (!fits, false)
        }
        if let spot = clearSpot(t, near: before, aspect: aspect, content: content, device: device, others: others) {
            t = spot
            // Off the device only if it was on it: one moved in from the edge (out from under a
            // social app's band, say) that would have landed on it was moved clear of the edges.
            let was = onDevice(before, aspect: aspect, content: content, device: device)
            return (!was, was)
        }
        if !onDevice(before, aspect: aspect, content: content, device: device) {
            t = before
            return (false, false)
        }
        return (!fits, false)
    }

    /// The nearest spot to where `near` is for `t`: in the safe area, off the device and clear of
    /// the `others` on screen with it, at its size or, if that's what it takes, as little smaller
    /// as will do (never below `titleFloor`, the smallest that reads). nil where there's none.
    static func clearSpot(_ t: Title, near: Title, aspect: OutputAspect, content: Double, device: [DeviceSample],
                          others: [Title]) -> Title? {
        // (Without the device known, just clear of the others.)
        let shown = device.filter { $0.time >= t.start && $0.time <= min(t.start + t.duration, content) }
        let area = safeArea(aspect).insetBy(dx: 0, dy: 0.008), f = frame(aspect)
        let together = others.filter { o in
            placed(o) && min(o.start + o.duration, t.start + t.duration) - max(o.start, t.start) > 0.25
        }.map { bounds($0, aspect: aspect).insetBy(dx: 0.005, dy: 0.005) }
        // Its own size first, then a tenth smaller at a time, down to the smallest that reads.
        let smaller = stride(from: Float(0.9), to: 0, by: -0.1).map { near.size * $0 }.filter { $0 < t.size && $0 > titleFloor }
        let sizes = [t.size] + smaller + (t.size > titleFloor ? [titleFloor] : [])
        // At each size, as it is, as it was (one line, if it was put on two to fit), and on two.
        var shapes: [Title] = []
        for candidate in [t, near, wrapped(t), wrapped(near)].compactMap({ $0 }) where !shapes.contains(where: { $0.text == candidate.text }) {
            var c = t
            c.text = candidate.text
            shapes.append(c)
        }
        // At each size, the shape whose clear spot is nearest: a headline that can stay beside the
        // device on two lines does, rather than moving across the frame on one.
        for size in sizes {
            var best: (title: Title, d: CGFloat)?
            for shape in shapes {
                var c = shape
                c.size = size
                let b = bounds(c, aspect: aspect)
                guard b.width <= area.width, b.height <= area.height else { continue }
                // Every centre that keeps it in the area, nearest first.
                let step: CGFloat = 0.01
                var spots: [(x: CGFloat, y: CGFloat, d: CGFloat)] = []
                for x in stride(from: area.minX + b.width / 2, through: area.maxX - b.width / 2, by: step) {
                    for y in stride(from: area.minY + b.height / 2, through: area.maxY - b.height / 2, by: step) {
                        let dx = (x - CGFloat(near.x)) * f.width, dy = (y - CGFloat(near.y)) * f.height
                        spots.append((x, y, dx * dx + dy * dy))
                    }
                }
                spots.sort { $0.d < $1.d }
                for s in spots where best.map({ s.d < $0.d }) ?? true {
                    let moved = b.offsetBy(dx: s.x - CGFloat(c.x), dy: s.y - CGFloat(c.y))
                    // Off the device altogether (as one behind it would need to be), not moved onto
                    // the app it's showing.
                    guard !together.contains(where: { $0.intersects(moved) }),
                          !onDevice(moved, behind: true, shown: shown) else { continue }
                    c.x = Float(s.x)
                    c.y = Float(s.y)
                    best = (c, s.d)
                    break
                }
            }
            if let best { return best.title }
        }
        return nil
    }

    /// The title on two lines, broken at the space nearest its middle, so a headline too wide for
    /// the frame keeps its size; the words stay as they are. nil for a picture, one word, or a
    /// title already on more than one line.
    public static func wrapped(_ t: Title) -> Title? {
        guard !t.isPicture, !t.text.contains("\n") else { return nil }
        let chars = Array(t.text)
        let spaces = chars.indices.filter { chars[$0] == " " }
        guard let middle = spaces.min(by: { abs($0 - chars.count / 2) < abs($1 - chars.count / 2) }) else { return nil }
        var w = t
        var broken = chars
        broken[middle] = "\n"
        w.text = String(broken)
        return w
    }
}

// MARK: - Cuts, the device's place and turn, typefaces

extension Review {
    /// A cut that comes while a finger is on the screen: the footage on one side of it or the
    /// other shows only part of a touch. `boundary`: the clips it's between (k and k + 1);
    /// `endCut`, the touch carries on past the end of clip k's footage; `startCut`, it began
    /// before clip k + 1's.
    struct GestureCut {
        var at: Double
        var boundary: Int
        var gesture: ClosedRange<Double>
        var endCut: Bool
        var startCut: Bool
    }

    /// How many cuts run through a touch (see `gestureCuts`).
    public static func touchesCut(_ input: ReviewInput) -> Int { gestureCuts(input).count }

    /// Every cut a touch runs through, one per cut (the first touch it clips), in video seconds.
    static func gestureCuts(_ input: ReviewInput) -> [GestureCut] {
        guard let e = input.edits, e.segments.count > 1, !input.gestures.isEmpty else { return [] }
        let starts = e.starts, margin = 0.04
        var out: [GestureCut] = []
        for k in 0..<(e.segments.count - 1) {
            let (a, b) = (e.segments[k], e.segments[k + 1])
            // A cut is where the footage jumps; a split that carries on, or a held frame, isn't.
            guard !a.freeze, !b.freeze, abs(b.sourceStart - a.sourceEnd) > 0.02 else { continue }
            let at = starts[k + 1] - input.trimStart
            guard at > 0.05, at < input.content - 0.05 else { continue }
            for g in input.gestures {
                let endCut = g.lowerBound < a.sourceEnd - margin && g.upperBound > a.sourceEnd + margin
                let startCut = g.lowerBound < b.sourceStart - margin && g.upperBound > b.sourceStart + margin
                if endCut || startCut {
                    out.append(GestureCut(at: at, boundary: k, gesture: g, endCut: endCut, startCut: startCut))
                    break
                }
            }
        }
        return out
    }

    /// Puts back what cuts take out of touches: the clip before a cut runs on until the finger
    /// lifts, and the clip after it starts as the finger goes down, each with a beat to spare,
    /// as far as footage no other clip shows allows. nil when there's nothing to put back.
    public static func fixGestureCuts(_ input: ReviewInput, recordingLength: Double) -> (edits: EditList, fixed: Int)? {
        guard var e = input.edits else { return nil }
        let cuts = gestureCuts(input)
        guard !cuts.isEmpty else { return nil }
        var fixed = 0
        for cut in cuts {
            let (a, b) = (e.segments[cut.boundary], e.segments[cut.boundary + 1])
            let through = input.gestures.filter { $0.lowerBound < a.sourceEnd && $0.upperBound > a.sourceEnd }
            let into = input.gestures.filter { $0.lowerBound < b.sourceStart && $0.upperBound > b.sourceStart }
            var changed = false
            if let lift = through.map(\.upperBound).max() {
                changed = e.trim(segment: cut.boundary, sourceEnd: lift + 0.25, recordingLength: recordingLength) || changed
            }
            if let down = into.map(\.lowerBound).min() {
                changed = e.trim(segment: cut.boundary + 1, sourceStart: max(0, down - 0.25), recordingLength: recordingLength) || changed
            }
            if changed { fixed += 1 }
        }
        return fixed > 0 ? (e, fixed) : nil
    }

    /// When the camera is moving or close in (its moves, with the blends into and out of them):
    /// framing the camera chooses, not the device's place.
    public static func cameraBusy(_ shots: [CameraShot], content: Double) -> [ClosedRange<Double>] {
        shots.filter { !$0.isDevice }.map { s in
            (s.start - s.blend - 0.3)...((s.kind == .keyframes && s.hold) ? content : s.start + s.duration + (s.blendOut ?? s.blend) + 0.3)
        }
    }

    /// The device just runs off one of the frame's edges, or touches it: a sliver of it cut off,
    /// which reads as a mistake. Not a side cropped well past the edge (a tenth of the device or
    /// more), which a close-up or a layout does on purpose; each side is judged on its own, so a
    /// close-up cropped at the bottom that grazes the sides still counts.
    public static func grazes(_ s: DeviceSample) -> Bool {
        let b = s.bodyBox
        guard b.width > 0, b.height > 0 else { return false }
        let margin: CGFloat = 0.004
        // How far past each edge the device reaches (fractions of the frame): grazing, within a
        // tenth of its size that way, a device as big as most of the frame at most. Past that a
        // close-up's crop is plainly on purpose: a laptop's size takes in its base, and a tenth of
        // a laptop three frames tall had its lid grazing a third of a frame past the edge.
        let past = [-b.minX, b.maxX - 1, -b.minY, b.maxY - 1]
        let size = [b.width, b.width, b.height, b.height]
        return zip(past, size).contains { over, extent in
            over < 0.1 * min(extent, 0.8) && over > -margin
        }
    }

    /// Stretches, about a second or more, where the device grazes the frame's edge (`grazes`),
    /// outside `busy`. Not a moment as it moves past.
    public static func deviceAtEdge(_ device: [DeviceSample], except busy: [ClosedRange<Double>] = []) -> [ClosedRange<Double>] {
        let device = device.filter { s in !busy.contains { $0.contains(s.time) } }
        var out: [ClosedRange<Double>] = []
        var run: ClosedRange<Double>?
        func close() {
            if let r = run, r.upperBound - r.lowerBound >= 0.75 { out.append(r) }
            run = nil
        }
        for s in device.sorted(by: { $0.time < $1.time }) {
            if grazes(s) {
                if let r = run, s.time - r.upperBound <= 0.3 { run = r.lowerBound...s.time } else { close(); run = s.time...s.time }
            } else {
                close()
            }
        }
        close()
        return out
    }

    static func edgeIssues(_ device: [DeviceSample], aspect: OutputAspect, canvas: OutputAspect, busy: [ClosedRange<Double>]) -> [ReviewIssue] {
        let lead = canvas == aspect ? "" : "Exported in \(shapeName(aspect)): "
        return deviceAtEdge(device, except: busy).map {
            ReviewIssue(kind: .deviceAtEdge, start: $0.lowerBound, end: $0.upperBound, aspect: aspect,
                        message: lead + "The device just runs off the edge of the frame here, which reads as a mistake: give it room, or crop it well past the edge.")
        }
    }

    /// The device turned away from title `t` beside it (level with it, to one side), its screen
    /// facing the other way, for at least half the time the title is on screen. The side the
    /// title is on (-1 left, 1 right), or nil.
    static func turnedAway(_ t: Title, aspect: OutputAspect, content: Double, device: [DeviceSample]) -> Int? {
        guard placed(t), !t.isPicture, !device.isEmpty else { return nil }
        let shown = device.filter { $0.time >= t.start && $0.time <= min(t.start + t.duration, content) }
        guard !shown.isEmpty else { return nil }
        let b = bounds(t, aspect: aspect), f = frame(aspect)
        var away = 0, side = 0
        for s in shown {
            let d = s.bodyBox
            guard min(b.maxY, d.maxY) - max(b.minY, d.minY) > 0.5 * b.height else { continue }
            let at = b.maxX <= d.minX + 0.01 ? -1 : b.minX >= d.maxX - 0.01 ? 1 : 0
            guard at != 0, let faces = facing(s, frame: f), faces == -at else { continue }
            away += 1
            side = at
        }
        return away * 2 >= shown.count ? side : nil
    }

    /// The side of each title the device is turned away from (see `turnedAway`), by id.
    public static func turnedAwayTitles(_ titles: [Title], aspect: OutputAspect, content: Double, device: [DeviceSample]) -> [UUID: Int] {
        var out: [UUID: Int] = [:]
        for t in titles where t.start < content {
            if let side = turnedAway(t, aspect: aspect, content: content, device: device) { out[t.id] = side }
        }
        return out
    }

    /// Which way the device's screen faces: -1 to the left, 1 to the right, 0 about straight on.
    /// Its nearer upright side looks taller; turned by about 10° or more, it shows.
    static func facing(_ s: DeviceSample, frame f: CGSize) -> Int? {
        let p = s.screen.map { CGPoint(x: $0.x * f.width, y: $0.y * f.height) }
        guard p.count == 4 else { return nil }
        // Its upright sides, whichever way round the device is held.
        let first = [(p[0], p[3]), (p[1], p[2])], second = [(p[0], p[1]), (p[3], p[2])]
        func upright(_ e: [(CGPoint, CGPoint)]) -> CGFloat { e.map { abs($0.1.y - $0.0.y) - abs($0.1.x - $0.0.x) }.reduce(0, +) }
        let sides = upright(first) >= upright(second) ? first : second
        let length = sides.map { hypot($0.1.x - $0.0.x, $0.1.y - $0.0.y) }
        let middle = sides.map { ($0.0.x + $0.1.x) / 2 }
        let (left, right) = middle[0] <= middle[1] ? (length[0], length[1]) : (length[1], length[0])
        if right < left * 0.97 { return 1 }
        if left < right * 0.97 { return -1 }
        return 0
    }

    /// The typefaces the words on screen use (titles, and captions when there are any), the
    /// most used first.
    static func typefaces(_ input: ReviewInput) -> [String] {
        var uses: [String: Int] = [:], order: [String] = []
        func use(_ f: String) {
            if uses[f] == nil { order.append(f) }
            uses[f, default: 0] += 1
        }
        for t in input.titles.sorted(by: { $0.start < $1.start }) where !t.isPicture && !t.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            use(t.font)
        }
        if input.captions.enabled, !input.captions.cues.isEmpty { use(input.captions.style.font) }
        return order.enumerated().sorted { (uses[$0.element]!, -$0.offset) > (uses[$1.element]!, -$1.offset) }.map(\.element)
    }

    /// Two typefaces at most: the captions' (they're the most read) and the titles' most used;
    /// titles in any other are set in the titles' most used. Nil when there's nothing to change.
    public static func fixTypefaces(_ titles: [Title], captions: CaptionTrack) -> (titles: [Title], changed: Int)? {
        var input = ReviewInput(aspect: .landscape, timing: CardTiming(content: 1))
        input.titles = titles
        input.captions = captions
        let all = typefaces(input)
        guard all.count > 2 else { return nil }
        var titleInput = input
        titleInput.captions = CaptionTrack()
        guard let main = typefaces(titleInput).first else { return nil }
        var keep: Set<String> = [main]
        if captions.enabled, !captions.cues.isEmpty { keep.insert(captions.style.font) }
        for f in all where keep.count < 2 { keep.insert(f) }
        var out = titles, changed = 0
        for i in out.indices where !out[i].isPicture && !keep.contains(out[i].font) {
            out[i].font = main
            changed += 1
        }
        return changed > 0 ? (out, changed) : nil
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
    /// not their words, timing or size otherwise. Titles on the device (`device`) move off it.
    public static func fitToShape(titles: [Title], captions: CaptionTrack, aspect: OutputAspect,
                                  device: [DeviceSample] = []) -> ShapeFit {
        var fit = ShapeFit(titles: titles, captions: captions)
        for i in fit.titles.indices where placed(fit.titles[i]) {
            let others = fit.titles.enumerated().filter { $0.offset != i }.map(\.element)
            let done = place(&fit.titles[i], aspect: aspect, device: device, others: others)
            if done.moved || done.cleared { fit.movedTitles += 1 }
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

    /// When each title is looked at for contrast: just after it arrives, in its middle and just
    /// before it leaves (`t`, video seconds). Only titles in front of the device whose letters
    /// stand on what's behind them: ones behind it are hidden by it, and a pill or an outline
    /// reads over anything.
    public static func contrastProbes(_ titles: [Title], content: Double) -> [(title: Title, t: Double)] {
        var probes: [(title: Title, t: Double)] = []
        for title in titles where title.depth == .front && !carriesItsOwnContrast(title) && title.start < content
            && !title.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let end = min(title.start + title.duration, content)
            for t in [title.start + 0.5, (title.start + end) / 2, end - 0.3] { probes.append((title, min(max(t, title.start), end))) }
        }
        return probes
    }

    /// The titles hard to read over the app's screen behind them (white words over a white app,
    /// say): points across each title's letters, at each of its `probes`, followed onto the
    /// device's screen (`screenPoint`: the point of the screen, 0...1, under a frame position at
    /// a video time; nil off it) and read from what the recording shows then (`frames`, one per
    /// probe). The app and the agent server both check this way.
    public static func lowContrastTitles(_ probes: [(title: Title, t: Double)], frames: [CGImage?], aspect: OutputAspect,
                                         screenPoint: (Double, Float, Float) -> CGPoint?) -> [UUID] {
        var flagged: [UUID] = []
        let cols = 9, rows = 3
        for (probe, frame) in zip(probes, frames) where !flagged.contains(probe.title.id) {
            guard let frame, let pixels = LumaGrid(frame) else { continue }
            let box = bounds(probe.title, aspect: aspect)
            // The letters: the box without its padding.
            let letters = box.insetBy(dx: box.width * 0.08, dy: box.height * 0.18)
            var behind: [Double] = []
            for i in 0..<cols {
                for j in 0..<rows {
                    let x = letters.minX + letters.width * (CGFloat(i) + 0.5) / CGFloat(cols)
                    let y = letters.minY + letters.height * (CGFloat(j) + 0.5) / CGFloat(rows)
                    guard let p = screenPoint(probe.t, Float(x), Float(y)), (0...1).contains(p.x), (0...1).contains(p.y) else { continue }
                    behind.append(pixels.luminance(x: Float(p.x), y: Float(p.y)))
                }
            }
            if hardToRead(text: textLuminance(probe.title), behind: behind, samples: cols * rows) { flagged.append(probe.title.id) }
        }
        return flagged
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

/// A picture's luminance, for reading what's behind a title.
struct LumaGrid {
    let width: Int
    let height: Int
    private let rgba: [UInt8]

    init?(_ image: CGImage) {
        let w = image.width, h = image.height
        guard w > 0, h > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = data.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        width = w
        height = h
        rgba = data
    }

    /// At (x, y) in 0...1 of the picture (y down), averaged with the pixels around it.
    func luminance(x: Float, y: Float) -> Double {
        let cx = min(width - 1, max(0, Int(x * Float(width)))), cy = min(height - 1, max(0, Int(y * Float(height))))
        var sum = 0.0, n = 0
        for py in max(0, cy - 1)...min(height - 1, cy + 1) {
            for px in max(0, cx - 1)...min(width - 1, cx + 1) {
                let i = (py * width + px) * 4
                sum += Review.luminance(Rgb(r: Float(rgba[i]) / 255, g: Float(rgba[i + 1]) / 255, b: Float(rgba[i + 2]) / 255))
                n += 1
            }
        }
        return n > 0 ? sum / Double(n) : 0
    }

    /// At (x, y), as the eye sees it (gamma-encoded luma, 0...1): even steps in dark and light
    /// alike, for finding edges.
    func brightness(x: Float, y: Float) -> Double {
        let cx = min(width - 1, max(0, Int(x * Float(width)))), cy = min(height - 1, max(0, Int(y * Float(height))))
        var sum = 0.0, n = 0
        for py in max(0, cy - 1)...min(height - 1, cy + 1) {
            for px in max(0, cx - 1)...min(width - 1, cx + 1) {
                let i = (py * width + px) * 4
                sum += (0.299 * Double(rgba[i]) + 0.587 * Double(rgba[i + 1]) + 0.114 * Double(rgba[i + 2])) / 255
                n += 1
            }
        }
        return n > 0 ? sum / Double(n) : 0
    }
}
