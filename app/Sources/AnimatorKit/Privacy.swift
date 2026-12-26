import AVFoundation
import AnimatorBindings
import Foundation
import Vision

/// A blurred-out rectangle. Times are recording seconds (like touches); positions are 0..1 of the
/// displayed video, y down.
public struct Censor: Identifiable, Equatable, Sendable, Codable {
    public var id = UUID()
    public var rect: [Float]
    public var start: Double
    public var end: Double
    /// "Email", "Phone", "Key", or "Area" for one drawn by hand.
    public var label: String
    public var wholeVideo = false

    public init(rect: [Float], start: Double, end: Double, label: String, wholeVideo: Bool = false) {
        self.rect = rect
        self.start = start
        self.end = end
        self.label = label
        self.wholeVideo = wholeVideo
    }

    public var region: CensorRegion {
        CensorRegion(x: rect[0], y: rect[1], w: rect[2], h: rect[3],
                     start: wholeVideo ? -1e9 : start, end: wholeVideo ? 1e9 : end)
    }
}

/// Edges trimmed off the recording before it goes on the screen (fractions of each side).
public struct CropSettings: Equatable, Sendable, Codable {
    public var top: Float = 0
    public var bottom: Float = 0
    public var left: Float = 0
    public var right: Float = 0
    /// Quarter turns clockwise, on top of the file's own rotation: for footage recorded
    /// sideways. Edges and every position on the recording are of it as turned.
    public var turns: UInt32 = 0

    public init() {}

    enum CodingKeys: String, CodingKey { case top, bottom, left, right, turns }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        top = try c.decodeIfPresent(Float.self, forKey: .top) ?? 0
        bottom = try c.decodeIfPresent(Float.self, forKey: .bottom) ?? 0
        left = try c.decodeIfPresent(Float.self, forKey: .left) ?? 0
        right = try c.decodeIfPresent(Float.self, forKey: .right) ?? 0
        turns = (try c.decodeIfPresent(UInt32.self, forKey: .turns) ?? 0) % 4
    }

    public func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: CodingKeys.self)
        try c.encode(top, forKey: .top)
        try c.encode(bottom, forKey: .bottom)
        try c.encode(left, forKey: .left)
        try c.encode(right, forKey: .right)
        if turns != 0 { try c.encode(turns, forKey: .turns) }
    }

    public var isNone: Bool { top == 0 && bottom == 0 && left == 0 && right == 0 }

    /// x, y, width, height of what stays.
    public var rect: [Float] {
        let w = max(0.05, 1 - left - right), h = max(0.05, 1 - top - bottom)
        return [min(left, 1 - w), min(top, 1 - h), w, h]
    }

    /// Point `p` (0..1, y down) of a picture, in that picture turned `turns` quarter turns clockwise.
    public static func turn(_ p: CGPoint, by turns: UInt32) -> CGPoint {
        var q = p
        for _ in 0..<(turns % 4) { q = CGPoint(x: 1 - q.y, y: q.x) }
        return q
    }

    /// Rect `r` ([x, y, w, h], 0..1) turned with its picture.
    public static func turn(_ r: [Float], by turns: UInt32) -> [Float] {
        guard turns % 4 != 0, r.count == 4 else { return r }
        let a = turn(CGPoint(x: CGFloat(r[0]), y: CGFloat(r[1])), by: turns)
        let b = turn(CGPoint(x: CGFloat(r[0] + r[2]), y: CGFloat(r[1] + r[3])), by: turns)
        return [Float(min(a.x, b.x)), Float(min(a.y, b.y)), Float(abs(b.x - a.x)), Float(abs(b.y - a.y))]
    }

    /// A picture turned `turns` quarter turns clockwise.
    public static func turn(_ image: CGImage, by turns: UInt32) -> CGImage {
        StillClip.rotated(image, counterclockwise: (4 - turns % 4) % 4)
    }

    /// Touches turned with their picture.
    public static func turn(_ set: TouchSet, by turns: UInt32) -> TouchSet {
        guard turns % 4 != 0 else { return set }
        var out = set
        out.tracks = set.tracks.map { tr in
            TouchTrack(points: tr.points.map { p in
                let q = turn(CGPoint(x: CGFloat(p.x), y: CGFloat(p.y)), by: turns)
                return TouchPoint(t: p.t, x: Float(q.x), y: Float(q.y))
            })
        }
        return out
    }

    /// iPhone status bar (Dynamic Island models) as a share of the screen height.
    public static let statusBar: Float = 0.06
    public static let homeIndicator: Float = 0.03
}

extension RenderSettings {
    /// Applies a crop: the screen takes the cropped part's shape.
    mutating func apply(crop: CropSettings, displayAspect: Float) {
        let r = crop.rect
        cropX = r[0]; cropY = r[1]; cropW = r[2]; cropH = r[3]
        screenAspect = displayAspect * r[2] / r[3]
    }

    /// A screenshot taller than a phone screen: the device shows a phone-shaped window at its
    /// top, which scrolls to the bottom over the clip (pausing a moment at each end). Call after
    /// the style is set. Leaves recordings and ordinary screenshots alone.
    mutating func applyScroll(isStill: Bool, displayAspect: Float, length: Double) {
        style.scrollTravel = 0
        let window: Float = 0.46 // a modern phone screen's width / height
        guard style.scrollScreen, isStill, length > 2 else { return }
        let shown = displayAspect / window // share of the picture's height the window shows
        guard shown < 0.9 else { return }
        cropX = 0; cropW = 1; cropY = 0; cropH = shown
        screenAspect = window
        style.scrollTravel = 1 - shown
        let pause = Float(min(1.0, length * 0.15))
        style.scrollStart = pause
        style.scrollDuration = max(0.8, Float(length) - 2 * pause)
    }
}

public extension EditList {
    /// Edited-timeline spans showing recording time [start, end).
    func editedSpans(sourceStart: Double, sourceEnd: Double) -> [(Double, Double)] {
        var out: [(Double, Double)] = []
        for (s, at) in zip(segments, starts) where !s.isGap { // nothing shows in a gap
            if s.freeze {
                if s.sourceStart >= sourceStart && s.sourceStart < sourceEnd { out.append((at, at + s.duration)) }
                continue
            }
            let a = max(sourceStart, s.sourceStart), b = min(sourceEnd, s.sourceEnd)
            if b > a { out.append((at + (a - s.sourceStart) / s.speed, at + (b - s.sourceStart) / s.speed)) }
        }
        return out
    }
}

/// Censors as renderer regions on the edited timeline (split where edits cut through them).
public func censorRegions(_ censors: [Censor], edits: EditList?) -> [CensorRegion] {
    censors.flatMap { c -> [CensorRegion] in
        guard let edits, !c.wholeVideo else { return [c.region] }
        return edits.editedSpans(sourceStart: c.start, sourceEnd: c.end).map { span in
            CensorRegion(x: c.rect[0], y: c.rect[1], w: c.rect[2], h: c.rect[3], start: span.0, end: span.1)
        }
    }
}

public extension Array where Element == CensorRegion {
    /// The regions for a recording that stands still on its frame at `last` after that time (under
    /// an outro over the app, or in a scene that runs on): one that covers the frame stays with it.
    func held(to last: Double) -> [CensorRegion] {
        // The frame shown began a little earlier, so a region that ends just before counts too.
        let slack = 0.05
        return map { r in
            var r = r
            if r.end >= last - slack, r.start <= last { r.end = 1e9 }
            return r
        }
    }
}

public enum PrivacyScan {
    struct Pattern {
        let label: String
        let regex: NSRegularExpression
        let check: (String) -> Bool
        /// For numbers written in groups: when the whole match fails the check, the groups at
        /// its ends are left off in turn, since the match takes in whatever looks alike beside
        /// the number (a currency after an account number, a security code after a card).
        var trims: Trim = .nothing
        enum Trim { case nothing, end, bothEnds }
    }

    /// Checked in order; a later match can't overlap an earlier one on the same line (so a key's
    /// digits aren't also reported as a phone number).
    static let patterns: [Pattern] = {
        func re(_ p: String, _ options: NSRegularExpression.Options = [.caseInsensitive]) -> NSRegularExpression {
            try! NSRegularExpression(pattern: p, options: options)
        }
        return [
            // Known key shapes. OCR often reads "_" as a space, so allow either.
            Pattern(label: "Key", regex: re(#"\b(?:sk|pk|rk)[ _](?:live|test)[ _][A-Za-z0-9 ]{8,}|\bAKIA[0-9A-Z]{16}\b|\bgh[pousr][ _][A-Za-z0-9]{20,}|\bxox[baprs]-[A-Za-z0-9\-]{10,}"#),
                    check: { _ in true }),
            // Generated-looking tokens: 16+ characters mixing upper case, lower case and digits.
            Pattern(label: "Key", regex: re(#"\b[A-Za-z0-9_\-]{16,}\b"#, []), check: { s in
                s.contains(where: \.isUppercase) && s.contains(where: \.isLowercase) && s.contains(where: \.isNumber)
            }),
            Pattern(label: "Email", regex: re(#"[A-Z0-9._%+\-]+@[A-Z0-9.\-]+\.[A-Z]{2,}"#), check: { _ in true }),
            // Bank account numbers (IBAN): two letters, two check digits, then groups of four.
            // Before cards and phones, which would otherwise take its digits.
            Pattern(label: "IBAN", regex: re(#"\b[A-Z]{2}\d{2}(?: ?[A-Z0-9]{4}){2,7}(?: ?[A-Z0-9]{1,3})?\b"#, []), check: isIBAN, trims: .end),
            // Card numbers: 13 to 19 digits, alone or in groups, that pass the cards' own check
            // digit (which most other long numbers don't).
            Pattern(label: "Card", regex: re(#"\b\d(?:[ \-]?\d){12,18}\b"#), check: isCardNumber, trims: .bothEnds),
            Pattern(label: "Phone", regex: re(#"\+?\(?\d[\d\s().\-]{6,}\d"#), check: { s in
                let digits = s.filter(\.isNumber).count
                return digits >= 8 && digits <= 15
            }),
        ]
    }()

    /// The Luhn check every payment card number passes.
    static func isCardNumber(_ s: String) -> Bool {
        let digits = s.compactMap(\.wholeNumberValue)
        guard (13...19).contains(digits.count) else { return false }
        var sum = 0
        for (i, d) in digits.reversed().enumerated() {
            let doubled = d * 2
            sum += i % 2 == 1 ? (doubled > 9 ? doubled - 9 : doubled) : d
        }
        return sum % 10 == 0
    }

    /// The IBAN check: with the first four characters moved to the end and letters read as
    /// numbers (A = 10 … Z = 35), the whole is 1 more than a multiple of 97.
    static func isIBAN(_ s: String) -> Bool {
        let chars = Array(s.filter { !$0.isWhitespace })
        guard (15...34).contains(chars.count) else { return false }
        var remainder = 0
        for c in chars[4...] + chars[..<4] {
            guard let ascii = c.asciiValue else { return false }
            switch ascii {
            case 48...57: remainder = (remainder * 10 + Int(ascii) - 48) % 97
            case 65...90: remainder = (remainder * 100 + Int(ascii) - 55) % 97
            default: return false
            }
        }
        return remainder == 1
    }

    /// The private-looking stretches of one line of text: what each is ("Key", "Email", "IBAN",
    /// "Card", "Phone") and where. Names, addresses and passwords are not looked for.
    public static func privateText(in text: String) -> [(label: String, range: Range<String.Index>)] {
        let ns = text as NSString
        var taken: [NSRange] = []
        var out: [(label: String, range: Range<String.Index>)] = []
        for p in patterns {
            for m in p.regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                if taken.contains(where: { NSIntersectionRange($0, m.range).length > 0 }) { continue }
                guard let found = candidates(m.range, in: ns, trims: p.trims).first(where: { p.check(ns.substring(with: $0)) }),
                      let r = Range(found, in: text) else { continue }
                taken.append(found)
                out.append((p.label, r))
            }
        }
        return out
    }

    /// A match and, where the pattern allows, the same match with groups left off its ends:
    /// longest first, and the end before the start.
    static func candidates(_ range: NSRange, in text: NSString, trims: Pattern.Trim) -> [NSRange] {
        guard trims != .nothing else { return [range] }
        // The groups: runs of characters between spaces and hyphens.
        var groups: [NSRange] = []
        var start: Int?
        for i in range.location..<NSMaxRange(range) {
            let c = text.character(at: i)
            let separator = c == 0x20 || c == 0x2D
            if separator, let s = start { groups.append(NSRange(location: s, length: i - s)); start = nil }
            if !separator, start == nil { start = i }
        }
        if let s = start { groups.append(NSRange(location: s, length: NSMaxRange(range) - s)) }
        guard groups.count > 1 else { return [range] }
        var out: [NSRange] = []
        for dropped in 0..<groups.count {
            for fromStart in 0...(trims == .bothEnds ? dropped : 0) {
                let first = groups[fromStart], last = groups[groups.count - 1 - (dropped - fromStart)]
                out.append(NSRange(location: first.location, length: NSMaxRange(last) - first.location))
            }
        }
        return out
    }

    /// Recognized lines: text plus a function giving a substring's box (Vision coordinates,
    /// origin bottom-left).
    typealias Line = (text: String, box: (Range<String.Index>) -> CGRect?)

    /// Set once the accurate recognizer fails on this Mac (it needs to compile a model, which
    /// can fail when the disk is nearly full); the fast one is used from then on.
    nonisolated(unsafe) static var accurateUnavailable = false

    static func lines(in image: CGImage) async throws -> [Line] {
        if !accurateUnavailable {
            do {
                return try await recognize(image, accurate: true)
            } catch {
                accurateUnavailable = true
                FileHandle.standardError.write("note: accurate text recognition unavailable (\(error)); using fast\n".data(using: .utf8)!)
            }
        }
        return try await recognize(image, accurate: false)
    }

    static func recognize(_ image: CGImage, accurate: Bool) async throws -> [Line] {
        if accurate, #available(macOS 15.0, *) {
            var request = RecognizeTextRequest()
            request.recognitionLevel = accurate ? .accurate : .fast
            request.usesLanguageCorrection = false
            let observations = try await request.perform(on: image)
            return observations.compactMap { obs -> Line? in
                guard let cand = obs.topCandidates(1).first else { return nil }
                return (cand.string, { r in cand.boundingBox(for: r)?.boundingBox.cgRect })
            }
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = accurate ? .accurate : .fast
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { obs -> Line? in
            guard let cand = obs.topCandidates(1).first else { return nil }
            return (cand.string, { r in (try? cand.boundingBox(for: r))?.boundingBox })
        }
    }

    /// Labels and rectangles (display coordinates) of private-looking text in one picture.
    static func find(in image: CGImage) async throws -> [(String, [Float])] {
        var out: [(String, [Float])] = []
        for line in try await lines(in: image) {
            for (label, range) in privateText(in: line.text) {
                guard let box = line.box(range) else { continue }
                // Origin is bottom-left; pad so the blur covers the whole line height.
                let padY = box.height * 0.35, padX = box.height * 0.3
                out.append((label, [Float(box.minX - padX), Float(1 - box.maxY - padY),
                                    Float(box.width + 2 * padX), Float(box.height + 2 * padY)]))
            }
        }
        return out
    }

    /// Scans a recording (about 3 frames a second) or a screenshot for emails, phone numbers,
    /// card and bank account numbers and API-key-like strings (see `privateText`). Regions in
    /// neighbouring frames that line up are merged.
    public static func scan(_ url: URL, progress: (@Sendable (Double) -> Void)? = nil) async throws -> [Censor] {
        try await scan(Footage.single(url), progress: progress)
    }

    /// Scans all clips as one recording (times are recording seconds of the joined clips).
    public static func scan(_ footage: Footage, progress: (@Sendable (Double) -> Void)? = nil) async throws -> [Censor] {
        if footage.clips.count == 1, let url = footage.first, MediaInput.isImage(url) {
            let image = try MediaInput.loadImage(url)
            return try await find(in: image).map { Censor(rect: $0.1, start: 0, end: 0, label: $0.0, wholeVideo: true) }
        }
        let asset = try await footage.asset()
        let duration = try await asset.load(.duration).seconds
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 1800, height: 1800)
        gen.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 30)
        gen.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 30)
        let step = 1.0 / 3
        var found: [Censor] = []
        var t = 0.0
        while t < duration {
            try Task.checkCancellation()
            if let image = try? await gen.image(at: CMTime(seconds: t, preferredTimescale: 600)).image {
                for (label, rect) in try await find(in: image) {
                    // The same text in the previous sample: extend it if it stayed put; if it moved
                    // (scrolling), stretch the previous region over both positions so nothing
                    // shows between samples, and carry on from here.
                    let prev = found.lastIndex { c in
                        c.label == label && abs(c.end - t) < step * 1.5
                            && min(c.rect[0] + c.rect[2], rect[0] + rect[2]) > max(c.rect[0], rect[0])
                            && abs(c.rect[1] - rect[1]) < 0.15
                    }
                    if let i = prev, iou(found[i].rect, rect) > 0.6 {
                        found[i].end = t + step
                        found[i].rect = union(found[i].rect, rect)
                    } else {
                        if let i = prev {
                            // The previous region ends where it was last seen; a bridge covering
                            // both positions fills the gap until this sample.
                            let lastSeen = found[i].end - step
                            found[i].end = lastSeen + 0.01
                            found.append(Censor(rect: union(found[i].rect, rect), start: lastSeen, end: t + 0.01, label: label))
                        }
                        found.append(Censor(rect: rect, start: max(0, t - (prev == nil ? step * 0.5 : 0)), end: t + step, label: label))
                    }
                }
            }
            progress?(min(1, t / duration))
            t += step
        }
        return found
    }

    static func iou(_ a: [Float], _ b: [Float]) -> Float {
        let x0 = max(a[0], b[0]), y0 = max(a[1], b[1])
        let x1 = min(a[0] + a[2], b[0] + b[2]), y1 = min(a[1] + a[3], b[1] + b[3])
        let inter = max(0, x1 - x0) * max(0, y1 - y0)
        let uni = a[2] * a[3] + b[2] * b[3] - inter
        return uni > 0 ? inter / uni : 0
    }

    static func union(_ a: [Float], _ b: [Float]) -> [Float] {
        let x0 = min(a[0], b[0]), y0 = min(a[1], b[1])
        return [x0, y0, max(a[0] + a[2], b[0] + b[2]) - x0, max(a[1] + a[3], b[1] + b[3]) - y0]
    }
}
