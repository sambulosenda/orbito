import AVFoundation
import CoreGraphics
import Vision

/// What happens in a recording, for whoever directs a video of it (an agent, Make It for Me):
/// the screens it shows and what each is called, every tap and the control it's on (and the
/// screen it opens), scrolls, stretches where nothing moves, and the moments most worth a
/// close-up, ranked. All read on this Mac. Times are seconds of the recording.
public struct RecordingMap: Sendable {
    public struct Screen: Sendable {
        public var start: Double
        public var end: Double
        /// Its heading, read off it ("Settings", "Morning run"), when it has one.
        public var title: String?
        /// The most prominent words on it besides the title, in reading order (a few).
        public var words: [String]
    }

    public struct Tap: Sendable {
        public var start: Double
        public var end: Double
        public var isDrag: Bool
        /// Where the finger lands, 0...1 of the screen from its top left.
        public var x: Float
        public var y: Float
        /// The control under it: its words and area (0...1, top left), when it has words.
        public var control: String?
        public var area: CGRect?
        /// The title of the screen it opens, when one follows it.
        public var opens: String?
    }

    public struct Span: Sendable {
        public var start: Double
        public var end: Double
        /// A scroll's: the heading it comes to rest on, when there is one.
        public var reaches: String? = nil
    }

    public struct Moment: Sendable {
        public var time: Double
        public var why: String
        /// Higher is more worth showing (a tap that opens a screen beats a part of it changing).
        public var score: Int
        /// The part of the screen to frame, 0...1 (top left), when it's known.
        public var area: CGRect?
    }

    public var duration: Double
    public var screens: [Screen]
    public var taps: [Tap]
    public var scrolls: [Span]
    public var still: [Span]
    /// Best first, at most six.
    public var moments: [Moment]
}

public enum RecordingAnalysis {
    /// Maps `footage`. `touches`: its taps when they're known already (a Mac window's recorded
    /// clicks, a project's); otherwise touch indicators recorded into the video are looked for.
    public static func map(_ footage: Footage, touches known: TouchSet? = nil) async throws -> RecordingMap {
        let media = try await MediaInput.load(footage)
        let duration = media.duration
        async let activitiesScan = ActivityDetection.find(footage)
        async let pausesScan = IdleDetection.find(footage, breaks: [])
        let touches: TouchSet
        if let known { touches = known } else { touches = try await TouchDetection.detect(footage) }
        let activities = try await activitiesScan
        let pauses = try await pausesScan

        // The screens: from one whole-screen change to the next (a change within 0.6 s of the one
        // before is the same transition, still going).
        var cuts: [Double] = []
        for a in activities.filter({ $0.kind == .screen }).sorted(by: { $0.start < $1.start }) {
            if let last = cuts.last, a.start - last < 0.6 { cuts[cuts.count - 1] = a.start } else { cuts.append(a.start) }
        }
        cuts = cuts.filter { $0 > 0.3 && $0 < duration - 0.3 }
        let bounds = [0] + cuts + [duration]
        var spans: [Span] = []
        for i in 0..<(bounds.count - 1) where bounds[i + 1] - bounds[i] > 0.05 {
            spans.append(Span(start: bounds[i], end: bounds[i + 1]))
        }
        if spans.isEmpty { spans = [Span(start: 0, end: duration)] }

        // A frame of each screen once it has settled, of each tap just before it lands, and of
        // where each scroll comes to rest.
        let tracks = touches.tracks.sorted { $0.begin < $1.begin }
        let scrollSpans = activities.filter { $0.kind == .scroll }.map { Span(start: $0.start, end: $0.end) }
        let screenTimes = spans.map { min($0.start + 0.7, ($0.start + $0.end) / 2) }
        let tapTimes = tracks.map { max(0, $0.begin - 0.05) }
        let restTimes = scrollSpans.map { min($0.end + 0.2, duration) }
        let frames = await Self.frames(media, at: screenTimes + tapTimes + restTimes)
        let screenFrames = Array(frames[0..<screenTimes.count])
        let tapFrames = Array(frames[screenTimes.count..<(screenTimes.count + tapTimes.count)])
        let restFrames = Array(frames.suffix(restTimes.count))
        let scrolls = zip(scrollSpans, restFrames).map { span, frame in
            Span(start: span.start, end: span.end, reaches: frame.flatMap { prominent($0) })
        }

        let screens: [RecordingMap.Screen] = zip(spans, screenFrames).map { span, frame in
            let (title, words) = frame.map(heading) ?? (nil, [])
            return RecordingMap.Screen(start: span.start, end: span.end, title: title, words: words)
        }
        let taps: [RecordingMap.Tap] = zip(tracks, tapFrames).map { track, frame in
            let p = track.points.first.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) } ?? CGPoint(x: 0.5, y: 0.5)
            let hit = track.isDrag ? nil : frame.flatMap { TapTargets.locate(in: $0, at: p) }
            let opened = screens.first { $0.start > track.begin && $0.start <= track.end + 1.5 }
            let from = screens.last { $0.start <= track.begin }
            // Named by its title, unless it has none, or the same one as the screen it came from.
            let opens = opened.map { o in o.title.flatMap { $0 == from?.title ? nil : $0 } ?? "a new screen" }
            return RecordingMap.Tap(start: track.begin, end: track.end, isDrag: track.isDrag, x: Float(p.x), y: Float(p.y),
                                    control: hit?.text, area: hit?.rect, opens: opens)
        }

        // Ranked: a tap that opens a screen, then one on a named control, then a screen that comes
        // up by itself, then a part of the screen changing.
        var moments: [RecordingMap.Moment] = taps.map { tap in
            let on = tap.control.map { "“\($0)”" }
            let why: String
            if tap.isDrag {
                why = "A swipe" + (tap.opens.map { ", bringing up \(quoted($0))" } ?? "")
            } else {
                why = "A tap on " + (on ?? "the screen") + (tap.opens.map { ", opening \(quoted($0))" } ?? "")
            }
            let score = 2 + (tap.opens != nil ? 2 : 0) + (tap.control != nil ? 1 : 0) - (tap.isDrag ? 1 : 0)
            return RecordingMap.Moment(time: tap.start, why: why, score: score, area: tap.area)
        }
        for s in screens.dropFirst() where !taps.contains(where: { s.start > $0.start && s.start <= $0.end + 1.5 }) {
            moments.append(RecordingMap.Moment(time: s.start, why: s.title.map { "\(quoted($0)) comes up" } ?? "A new screen comes up",
                                               score: 2, area: nil))
        }
        for a in activities where a.kind == .spot && a.rect.count == 4
            && !taps.contains(where: { abs($0.start - a.start) < 1.0 }) {
            let r = CGRect(x: CGFloat(a.rect[0]), y: CGFloat(a.rect[1]), width: CGFloat(a.rect[2]), height: CGFloat(a.rect[3]))
            moments.append(RecordingMap.Moment(time: a.start, why: "Part of the screen changes", score: 1, area: r))
        }
        for s in scrolls where !taps.contains(where: { abs($0.start - s.start) < 0.5 }) {
            moments.append(RecordingMap.Moment(time: s.start, why: s.reaches.map { "A scroll to “\($0)”" } ?? "A scroll", score: 1, area: nil))
        }
        moments.sort { ($0.score, -$0.time) > ($1.score, -$1.time) }

        return RecordingMap(
            duration: duration, screens: screens, taps: taps,
            scrolls: scrolls,
            still: pauses.map { Span(start: $0.start, end: $0.end) },
            moments: Array(moments.prefix(6)))
    }

    typealias Span = RecordingMap.Span

    private static func quoted(_ s: String) -> String { s == "a new screen" ? s : "“\(s)”" }

    /// Frames of the recording at `times` (seconds), about 1100 px on their long side.
    public static func frames(_ media: MediaInput, at times: [Double]) async -> [CGImage?] {
        switch media.kind {
        case .still(let image):
            return times.map { _ in image }
        case .video(let asset, _):
            let gen = AVAssetImageGenerator(asset: asset)
            gen.appliesPreferredTrackTransform = true
            gen.maximumSize = CGSize(width: 1100, height: 1100)
            gen.requestedTimeToleranceBefore = CMTime(seconds: 0.03, preferredTimescale: 600)
            gen.requestedTimeToleranceAfter = CMTime(seconds: 0.03, preferredTimescale: 600)
            let end = max(0, media.duration - 0.05)
            func key(_ t: CMTime) -> Int { Int((t.seconds * 1000).rounded()) }
            let requests = times.map { CMTime(seconds: min(max(0, $0), end), preferredTimescale: 600) }
            var byTime: [Int: CGImage] = [:]
            for await result in gen.images(for: requests) {
                if let img = try? result.image { byTime[key(result.requestedTime)] = img }
            }
            return requests.map { byTime[key($0)] }
        }
    }

    /// Top-left normalised bounds of an observation, using the quad's edge height so slight
    /// rotation on a wide line doesn't inflate its measured font size.
    private static func lineRect(_ o: VNRecognizedTextObservation, aspect: CGFloat) -> CGRect {
        let b = o.boundingBox
        let left = hypot((o.topLeft.x - o.bottomLeft.x) * aspect, o.topLeft.y - o.bottomLeft.y)
        let right = hypot((o.topRight.x - o.bottomRight.x) * aspect, o.topRight.y - o.bottomRight.y)
        let edge = 0.5 * (left + right)
        let h = edge > 0 ? min(b.height, edge) : b.height
        let midY = 1 - (b.minY + b.maxY) / 2
        return CGRect(x: b.minX, y: midY - h / 2, width: b.width, height: h)
    }

    /// A screen's heading (the largest words in its top third, past the status bar and not a
    /// clock) and its other most prominent words, in reading order.
    static func heading(_ image: CGImage) -> (title: String?, words: [String]) {
        let aspect = CGFloat(image.width) / CGFloat(max(1, image.height))
        let lines: [(rect: CGRect, text: String)] = ScreenText.read(image).compactMap { o in
            guard let s = o.topCandidates(1).first?.string.trimmingCharacters(in: .whitespaces),
                  s.count >= 2, s.rangeOfCharacter(from: .letters) != nil else { return nil }
            return (lineRect(o, aspect: aspect), s)
        }
        let tall = image.height > image.width
        // Words, not a figure ("23.5 km") or a clock.
        let candidates = lines.filter { line in
            line.rect.minY < 0.35 && (!tall || line.rect.minY > 0.045) && wordy(line.text)
        }
        let top = candidates.max { (size($0), -$0.rect.minY) < (size($1), -$1.rect.minY) }
        let block = top.map { joined($0, in: lines) }
        let title = block.map { (rect: $0.rect, text: $0.text) }
        let used = Set(block?.parts ?? [])
        let others = lines.filter { !used.contains($0.text) && (!tall || $0.rect.minY > 0.045) }
            .sorted { size($0) > size($1) }
            .prefix(6)
            .sorted { ($0.rect.minY, $0.rect.minX) < ($1.rect.minY, $1.rect.minX) }
        return (title?.text, others.map(\.text))
    }

    /// True when `upper` stopped far too early to have wrapped onto `lower` — e.g. a short title
    /// ("General") above a full-width paragraph line ("Manage your overall setup and").
    private static func paragraphBreak(upper: (rect: CGRect, text: String), lower: (rect: CGRect, text: String)) -> Bool {
        let words = lower.text.split(whereSeparator: \.isWhitespace)
        guard words.count >= 3, !lower.text.isEmpty else { return false }
        let firstWord = lower.rect.width * CGFloat(words[0].count + 1) / CGFloat(lower.text.count)
        return upper.rect.width + firstWord < lower.rect.width * 0.75
    }

    /// `line` with the lines of the same heading around it (as big, stacked close under or over
    /// it, side by side with it): "A launch film from ten" + "seconds of recording."
    static func joined(_ line: (rect: CGRect, text: String), in lines: [(rect: CGRect, text: String)])
        -> (rect: CGRect, text: String, parts: [String]) {
        var block = [line]
        var box = line.rect
        var grew = true
        while grew {
            grew = false
            for l in lines where !block.contains(where: { $0.text == l.text && $0.rect == l.rect }) {
                let h = line.rect.height
                let s = size(l)
                // Same size as the heading, or continuing a neighbouring line that already joined
                // (so a paragraph under a title grows past three lines and is rejected as a whole).
                let alike = abs(s - size(line)) < 0.15 * size(line)
                    || block.dropFirst().contains { m in abs(s - size(m)) < 0.15 * size(m) }
                // (Lines read tight to their letters: a heading's next line starts up to about a
                // line's height below.)
                let near = l.rect.minY < box.maxY + 0.9 * h && l.rect.maxY > box.minY - 0.9 * h
                let over = l.rect.minX < box.maxX && l.rect.maxX > box.minX
                let breaks: Bool
                if l.rect.midY > box.maxY, let lowest = block.max(by: { $0.rect.maxY < $1.rect.maxY }) {
                    breaks = paragraphBreak(upper: lowest, lower: l)
                } else if l.rect.midY < box.minY, let highest = block.min(by: { $0.rect.minY < $1.rect.minY }) {
                    breaks = paragraphBreak(upper: l, lower: highest)
                } else {
                    breaks = false
                }
                if alike, near, over, !breaks {
                    block.append(l)
                    box = box.union(l.rect)
                    grew = true
                }
            }
        }
        // A heading is one to three lines: more, and it has run into the text under it.
        guard block.count <= 3 else { return (line.rect, line.text, [line.text]) }
        let ordered = block.sorted { ($0.rect.minY, $0.rect.minX) < ($1.rect.minY, $1.rect.minX) }
        return (box, ordered.map(\.text).joined(separator: " "), ordered.map(\.text))
    }

    /// How big a line's letters are: its box's height, less what letters hanging below the line
    /// (g, p, y) add to it, so "General" and "preferences for" set the same size measure the same.
    static func size(_ line: (rect: CGRect, text: String)) -> CGFloat {
        line.rect.height / (line.text.contains(where: { "gjpqy,;".contains($0) }) ? 1.28 : 1)
    }

    /// Mostly letters: a heading rather than a figure, a time or a symbol.
    static func wordy(_ s: String) -> Bool {
        let chars = s.filter { !$0.isWhitespace }
        return chars.filter(\.isLetter).count * 2 > chars.count
    }

    /// The largest words anywhere on a frame (where a scroll comes to rest: the section it reaches).
    static func prominent(_ image: CGImage) -> String? {
        let tall = image.height > image.width
        let aspect = CGFloat(image.width) / CGFloat(max(1, image.height))
        let lines = ScreenText.read(image).compactMap { o -> (rect: CGRect, text: String)? in
            guard let s = o.topCandidates(1).first?.string.trimmingCharacters(in: .whitespaces), s.count >= 3, wordy(s),
                  !tall || 1 - o.boundingBox.maxY > 0.045 else { return nil }
            return (lineRect(o, aspect: aspect), s)
        }
        // The largest (the topmost of those as large: a list's first row).
        guard let top = lines.max(by: { (size($0), -$0.rect.minY) < (size($1), -$1.rect.minY) }) else { return nil }
        return joined(top, in: lines).text
    }
}
