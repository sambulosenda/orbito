import CoreGraphics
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

public enum TapTargets {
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
        let wide = CGFloat(image.width) / CGFloat(max(1, image.height))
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
        let band = near.rect.insetBy(dx: 0, dy: -near.rect.height * 0.6)
        let row = lines.filter { $0.rect.midY >= band.minY && $0.rect.midY <= band.maxY }.sorted { $0.rect.minX < $1.rect.minX }
        var rect = row.reduce(near.rect) { $0.union($1.rect) }.union(CGRect(origin: point, size: .zero))
        // Tapped away from its words: the whole row, edge to edge.
        if distance(near.rect) >= 0.05 { rect = CGRect(x: 0.03, y: rect.minY, width: 0.94, height: rect.height) }
        rect = rect.insetBy(dx: -0.04 / wide, dy: -max(0.012, near.rect.height * 0.8))
        rect = rect.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        guard !rect.isNull, rect.width > 0, rect.height > 0 else { return nil }
        return (rect, row.map(\.text).joined(separator: " "))
    }
}
