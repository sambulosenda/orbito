import CoreGraphics
import CoreText
import Foundation
import os
import Vision

/// What was tapped: the control under the finger (its words, and the box round them and the
/// row they're on), found by reading the screen at that moment, on this Mac. The director frames
/// it, as a camera operator would frame the button rather than the fingertip, and agents are told
/// what was tapped.
public struct TapTarget: Sendable, Equatable, Codable {
    /// When the tap begins, in seconds of the recording.
    public var sourceTime: Double
    /// Where the finger lands, 0...1 of the recorded screen from its top left.
    public var point: CGPoint
    /// The control, 0...1 of the recorded screen from its top left.
    public var rect: CGRect
    /// Its words ("General", "Save"), when it has any.
    public var text: String?

    public init(sourceTime: Double, point: CGPoint, rect: CGRect, text: String?) {
        self.sourceTime = sourceTime
        self.point = point
        self.rect = rect
        self.text = text
    }
}

/// A control known for certain to be what a tap was on: Bezelcut made the tap itself (zero touch)
/// and read the control off the app, so its place and name needn't be guessed from the picture.
public struct KnownControl: Sendable, Equatable {
    /// Where the finger landed, 0...1 of the screen from its top left.
    public var point: CGPoint
    /// The control there, in the same measure.
    public var rect: CGRect
    /// What the app calls it.
    public var label: String?

    public init(point: CGPoint, rect: CGRect, label: String?) {
        self.point = point
        self.rect = rect
        self.label = label
    }
}

public enum TapTargets {
    /// The known control a tap at `point` was on (the nearest tapped within a hundredth of the
    /// screen); nil when the tap isn't one of them.
    public static func known(at point: CGPoint, among controls: [KnownControl]) -> KnownControl? {
        let near = controls.filter { abs($0.point.x - point.x) < 0.01 && abs($0.point.y - point.y) < 0.01 }
        return near.min { hypot($0.point.x - point.x, $0.point.y - point.y) < hypot($1.point.x - point.x, $1.point.y - point.y) }
    }

    /// A name short enough for a callout from what an app calls a control: its first clause
    /// ("Ask about Scripture, Bring your questions to the Word" is "Ask about Scripture"), when
    /// that's a few words. Nil for a sentence, a row of content or an identifier (addButton).
    public static func calloutName(_ label: String?) -> String? {
        guard let label else { return nil }
        let clause = label.split(whereSeparator: { ",:;\n".contains($0) }).first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
        let words = clause.split(separator: " ")
        guard !clause.isEmpty, clause.count <= 26, words.count <= 4, clause.contains(where: \.isLetter) else { return nil }
        // One word with a capital inside it, or an underscore, is a programmer's name for it.
        if words.count == 1, clause.contains("_") || clause.dropFirst().contains(where: \.isUppercase) && clause.contains(where: \.isLowercase) { return nil }
        return clause
    }
    /// Where `words` are on `image` (the line that has them, case, accents and punctuation aside;
    /// the biggest such line, or lines together where they wrap), padded as a tapped control is:
    /// what a storyboard frames when it names words on screen rather than a tap. nil when they
    /// aren't there.
    public static func find(_ words: String, in image: CGImage) -> CGRect? {
        let wanted = comparable(words)
        guard !wanted.isEmpty else { return nil }
        let lines: [(rect: CGRect, text: String)] = ScreenText.read(image).compactMap { o in
            guard let s = o.topCandidates(1).first?.string else { return nil }
            let b = o.boundingBox
            return (CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height), comparable(s))
        }
        var hits = lines.filter { $0.text.contains(wanted) }.map(\.rect)
        if hits.isEmpty {
            // Words that wrap (a heading set on two or three lines): a line read on with the ones
            // under it, each just below the last and across from it.
            for first in lines {
                var text = first.text, box = first.rect, last = first.rect
                for _ in 0..<2 {
                    guard let next = lines.filter({ n in
                        n.rect.minY > last.midY && n.rect.minY - last.maxY < max(n.rect.height, last.height) * 1.2
                            && n.rect.minX < last.maxX && n.rect.maxX > last.minX
                    }).min(by: { $0.rect.minY < $1.rect.minY }) else { break }
                    text += " " + next.text
                    box = box.union(next.rect)
                    last = next.rect
                    if text.contains(wanted) { hits.append(box); break }
                }
            }
        }
        guard let line = hits.max(by: { $0.height < $1.height }) else { return nil }
        let wide = CGFloat(image.width) / CGFloat(max(1, image.height))
        let padded = line.insetBy(dx: -0.04 / wide, dy: -max(0.012, min(line.height * 0.8, 0.04)))
        let r = padded.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        return r.isNull || r.isEmpty ? nil : r
    }

    /// Words as they're compared: case, accents and punctuation aside, single spaces.
    static func comparable(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? String($0) : " " }.joined()
            .split(separator: " ").joined(separator: " ")
    }

    /// The control at `point` (0...1, top left) in `image`, from the words on screen: the line of
    /// text nearest the finger, with the rest of its row (a value or a second label beside it)
    /// and the finger itself, a little padded. nil when no words are near (an icon, a photo).
    public static func locate(in image: CGImage, at point: CGPoint) -> (rect: CGRect, text: String?)? {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .fast
        request.usesLanguageCorrection = false
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil else { return nil }
        // Vision's boxes have their origin at the bottom left.
        let lines: [(rect: CGRect, text: String)] = (request.results ?? []).compactMap { o in
            guard let words = o.topCandidates(1).first?.string, !words.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            let b = o.boundingBox
            return (CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height), words)
        }
        return control(at: point, among: lines, wide: CGFloat(image.width) / CGFloat(max(1, image.height)))
    }

    /// The control at `point` among the lines of words read off a screen `wide` times as wide
    /// as it's tall (boxes 0...1 from its top left). One of a row of choices (a segmented
    /// picker's "20 40 60 90") is that choice alone; a row of a list is the whole row, named by
    /// its title (the "Anning Street" of "Anning Street 40 min 3.2 km new").
    static func control(at point: CGPoint, among lines: [(rect: CGRect, text: String)], wide: CGFloat) -> (rect: CGRect, text: String?)? {
        // How far a box is from the finger, in screen heights.
        func distance(_ r: CGRect) -> CGFloat {
            let dx = max(r.minX - point.x, 0, point.x - r.maxX) * wide
            let dy = max(r.minY - point.y, 0, point.y - r.maxY)
            return hypot(dx, dy)
        }
        // The words under or nearest the finger; else, in a list, the label level with it across the
        // row (a row is tapped anywhere along it, often far from its words).
        let level = lines.filter { abs($0.rect.midY - point.y) < max(0.02, $0.rect.height) }
        guard let near = lines.filter({ distance($0.rect) < 0.05 }).min(by: { distance($0.rect) < distance($1.rect) })
                ?? level.min(by: { distance($0.rect) < distance($1.rect) }) else { return nil }
        // Its row: every line whose middle is level with it.
        // (A row with a title and a detail under it is both: the lines stacked close on the one
        // nearest, starting where it starts.)
        var stack = near.rect
        for _ in 0..<2 {
            for line in lines where abs(line.rect.minX - near.rect.minX) < 0.03 && line.rect.maxX > near.rect.minX {
                let gap = max(line.rect.minY - stack.maxY, stack.minY - line.rect.maxY)
                if gap < max(line.rect.height, near.rect.height) * 0.8 { stack = stack.union(line.rect) }
            }
        }
        let band = stack.insetBy(dx: 0, dy: -near.rect.height * 0.6)
        let row = lines.filter { $0.rect.midY >= band.minY && $0.rect.midY <= band.maxY }.sorted { $0.rect.minX < $1.rect.minX }
        // A row of choices: three or more words of a size, evenly apart. The one tapped, with
        // the room round it that's its own (half way to its neighbours).
        if row.count >= 3, distance(near.rect) < 0.05, let i = row.firstIndex(where: { $0.rect == near.rect }) {
            let widths = row.map(\.rect.width), heights = row.map(\.rect.height)
            let steps = zip(row.dropFirst(), row).map { $0.rect.midX - $1.rect.midX }
            if widths.max()! <= widths.min()! * 1.8, heights.max()! <= heights.min()! * 1.4, steps.max()! <= steps.min()! * 1.25 {
                let half = steps.min()! / 2
                let left = i > 0 ? near.rect.midX - half : max(0, near.rect.midX - half)
                let right = min(1, near.rect.midX + half)
                let tall = max(0.012, near.rect.height * 0.8)
                let rect = CGRect(x: left, y: near.rect.minY - tall, width: right - left, height: near.rect.height + tall * 2)
                    .insetBy(dx: half * 0.08, dy: 0).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                return (rect, near.text)
            }
        }
        var rect = row.reduce(near.rect) { $0.union($1.rect) }.union(CGRect(origin: point, size: .zero))
        // Tapped away from its words: the whole row, edge to edge.
        if distance(near.rect) >= 0.05 { rect = CGRect(x: 0.03, y: rect.minY, width: 0.94, height: rect.height) }
        rect = rect.insetBy(dx: -0.04 / wide, dy: -max(0.012, near.rect.height * 0.8))
        rect = rect.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        guard !rect.isNull, rect.width > 0, rect.height > 0 else { return nil }
        // A row with a lot on it (a title, a detail, a value, a badge) is named by its title:
        // where reading it starts, the top of what's at its left.
        let all = row.map(\.text).joined(separator: " ")
        if row.count > 2 || all.count > 28, let left = row.map(\.rect.minX).min(),
           let title = row.filter({ $0.rect.minX <= left + 0.03 }).min(by: { $0.rect.minY < $1.rect.minY }) {
            return (rect, title.text)
        }
        return (rect, all)
    }
}

/// The words on a picture, read on this Mac: accurately (what a headline is written from), and
/// where that reads nothing or fails, quickly instead. macOS's accurate reading can fail for a
/// while (an e5rt error from the Neural Engine, after most of a minute, every time; seen on
/// macOS 27.3 beta, in any program): once it has, a process reads quickly from then on.
public enum ScreenText {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var allowedNow = true
    nonisolated(unsafe) private static var failedHere = false
    /// Whether accurate reading may be tried now (the host's say: not while a warm-up is still
    /// finding out whether it works, nor once it found it doesn't).
    public static var allowed: Bool {
        get { lock.withLock { allowedNow } }
        set { lock.withLock { allowedNow = newValue } }
    }
    /// Whether text is read accurately: allowed, and it hasn't failed in this process.
    static var accurate: Bool {
        lock.withLock { allowedNow && !failedHere }
    }

    /// Reads a word accurately, once: true when that worked. Run in a process of its own, it
    /// loads accurate reading for the next, or finds it failing without costing this one.
    @discardableResult
    public static func warmUp() -> Bool {
        // A word to read: on a blank picture the recognizer may never be loaded.
        guard let ctx = CGContext(data: nil, width: 320, height: 80, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 320, height: 80))
        ctx.setFillColor(gray: 0, alpha: 1)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "Orbito", attributes: [
            kCTFontAttributeName as NSAttributedString.Key: CTFontCreateWithName("Helvetica" as CFString, 40, nil),
        ]))
        ctx.textPosition = CGPoint(x: 20, y: 24)
        CTLineDraw(line, ctx)
        guard let image = ctx.makeImage() else { return false }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        do {
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
            return !(request.results ?? []).isEmpty
        } catch {
            return false
        }
    }

    static func read(_ image: CGImage) -> [VNRecognizedTextObservation] {
        for level in accurate ? [VNRequestTextRecognitionLevel.accurate, .fast] : [.fast] {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = level
            request.usesLanguageCorrection = level == .accurate
            do {
                try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
                if let found = request.results, !found.isEmpty { return found }
            } catch {
                textLog.error("reading text (\(level == .accurate ? "accurate" : "fast", privacy: .public)) failed: \(error.localizedDescription, privacy: .public)")
                if level == .accurate { lock.withLock { failedHere = true } }
            }
        }
        return []
    }
}

private let textLog = Logger(subsystem: "com.sambulosenda.orbito", category: "text")
