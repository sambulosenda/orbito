import AppKit
import CoreGraphics
import Foundation

/// How a callout points at its control.
public enum CalloutStyle: String, CaseIterable, Sendable, Codable {
    /// An outline round the control, and a label beside the device on a line from it.
    case label
    /// The outline alone.
    case outline
    /// The outline and the label, with the rest of the screen dimmed.
    case spotlight

    public var name: String {
        switch self {
        case .label: return "Label"
        case .outline: return "Outline"
        case .spotlight: return "Spotlight"
        }
    }
}

/// Which side of the device a callout's label sits on.
public enum CalloutSide: String, CaseIterable, Sendable, Codable {
    /// The side the control is nearer (above or below on a wide screen).
    case auto, left, right, above, below

    public var name: String { rawValue.capitalized }
}

/// Points at a control in the recording: an outline round it, drawn on the device's screen, and a
/// label beside the device on a line from it. Both are pinned to the control, so they stay on it
/// as the device and the camera move; a close-up that would push the label out of the frame
/// slides it back in.
public struct Callout: Identifiable, Equatable, Sendable, Codable {
    public var id = UUID()
    public var text = "Tap here"
    /// The control: 0...1 of the recorded screen from its top left.
    public var rect = CGRect(x: 0.3, y: 0.45, width: 0.4, height: 0.06)
    /// Output seconds (0 = the start of the trimmed video), as titles are.
    public var start: Double = 0.5
    public var duration: Double = 2.5
    public var style: CalloutStyle = .label
    public var side: CalloutSide = .auto
    /// The outline, the line and its dot.
    public var color = Callout.defaultColor

    /// A blue that reads on light and dark screens and on most backgrounds.
    public static let defaultColor = Rgb(r: 0.04, g: 0.52, b: 1.0)

    public init() {}

    public init(text: String, rect: CGRect, start: Double, duration: Double, style: CalloutStyle = .label) {
        self.text = text
        self.rect = rect
        self.start = start
        self.duration = duration
        self.style = style
    }

    public var end: Double { start + duration }

    /// Whether it has a label to show.
    public var hasLabel: Bool {
        style != .outline && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private enum CodingKeys: String, CodingKey { case id, text, rect, start, duration, style, side, color }

    /// Reads callouts saved before a setting existed with its default, and keeps the control on
    /// the screen and the times sane (a project file can come from anywhere).
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        let base = Callout()
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? base.text
        rect = try c.decodeIfPresent(CGRect.self, forKey: .rect) ?? base.rect
        start = try c.decodeIfPresent(Double.self, forKey: .start) ?? base.start
        duration = try c.decodeIfPresent(Double.self, forKey: .duration) ?? base.duration
        style = try c.decodeIfPresent(CalloutStyle.self, forKey: .style) ?? base.style
        side = try c.decodeIfPresent(CalloutSide.self, forKey: .side) ?? base.side
        color = try c.decodeIfPresent(Rgb.self, forKey: .color) ?? base.color
        clamp()
    }

    /// Keeps the control on the screen (and at least a sliver), and the times finite.
    public mutating func clamp() {
        let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
        var r = rect.standardized
        if !(r.minX.isFinite && r.minY.isFinite && r.width.isFinite && r.height.isFinite) { r = Callout().rect }
        r = r.intersection(unit)
        if r.isNull || r.width < 0.005 || r.height < 0.005 {
            let mid = CGPoint(x: min(1, max(0, rect.midX.isFinite ? rect.midX : 0.5)), y: min(1, max(0, rect.midY.isFinite ? rect.midY : 0.5)))
            r = CGRect(x: mid.x - 0.05, y: mid.y - 0.02, width: 0.1, height: 0.04).intersection(unit)
        }
        rect = r
        if !start.isFinite { start = 0 }
        start = max(0, start)
        if !duration.isFinite { duration = 2.5 }
        duration = min(60, max(0.3, duration))
    }

    /// The side its label goes on: `side`, or for auto the side of the screen the control is
    /// nearer (above or below on a wide screen, where there's rarely room beside it).
    public func resolvedSide(screenAspect: CGFloat) -> CalloutSide {
        guard side == .auto else { return side }
        if screenAspect > 1.2 { return rect.midY < 0.5 ? .above : .below }
        return rect.midX < 0.5 ? .left : .right
    }

    /// Words a control's text reads as on a label: trimmed, without the chevrons and dots that
    /// trail list rows, and short enough to read at a glance. nil when nothing's left.
    public static func label(from words: String?) -> String? {
        guard var s = words?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        while let last = s.last, ">›»…·•|".contains(last) || last == "." { s.removeLast(); s = s.trimmingCharacters(in: .whitespaces) }
        guard !s.isEmpty else { return nil }
        if s.count > 28 {
            let cut = s.prefix(28)
            s = (cut.lastIndex(of: " ").map { String(cut[..<$0]) } ?? String(cut)) + "…"
        }
        return s
    }
}

public enum CalloutRenderer {
    /// Room round the control and the outline's width, in screen heights.
    static let pad: Float = 0.008
    static let lineWidth: Float = 0.006
    /// How far beyond the screen's edge the label starts, in screen heights.
    static let reach: CGFloat = 0.2

    /// The part of the screen a callout outlines: its control, brought in from the screen's edges
    /// so the outline (drawn just outside it) stays on the screen. A list row reads as the
    /// screen's whole width; ringed at that width, its outline would run off the glass.
    static func outlined(_ c: Callout, screen: CGRect, screenAspect: CGFloat) -> CGRect {
        let room = CGFloat(pad + lineWidth) * 1.2
        let ix = room * screen.width / max(0.05, screenAspect), iy = room * screen.height
        let inner = screen.insetBy(dx: ix, dy: iy)
        let r = c.rect.intersection(inner)
        guard !r.isNull, r.width > 0.002, r.height > 0.002 else { return c.rect }
        return r
    }

    /// The outline (and spotlight) each callout draws on the screen. `lead` is where the video
    /// starts in the output (after an intro card); `screen` and `screenAspect` as for `layers`.
    public static func highlights(_ callouts: [Callout], lead: Double,
                                  screen: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1),
                                  screenAspect: CGFloat = 0.46) -> [ScreenHighlight] {
        callouts.map { c in
            let r = outlined(c, screen: screen, screenAspect: screenAspect)
            return ScreenHighlight(x: Float(r.minX), y: Float(r.minY), w: Float(r.width), h: Float(r.height),
                                   start: lead + c.start, end: lead + c.end,
                                   r: c.color.r, g: c.color.g, b: c.color.b,
                                   width: lineWidth, pad: pad,
                                   radius: min(Float(r.height) * 0.5, 0.022),
                                   dim: c.style == .spotlight ? 0.55 : 0)
        }
    }

    /// The labels, their lines and the dots the lines start from, pinned to the screen. `screen`
    /// is the part of the recording on the screen (0...1, after a crop) and `screenAspect` its
    /// shape on the device (width / height); `firstIndex` is where these layers start in the list
    /// the renderer gets (a line names its label by its index there).
    public static func layers(_ callouts: [Callout], frame: CGSize, lead: Double,
                              screen: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1),
                              screenAspect: CGFloat, firstIndex: Int) -> [OverlayLayer] {
        var out: [OverlayLayer] = []
        let short = min(frame.width, frame.height)
        for c in callouts where c.hasLabel {
            guard let label = labelPicture(c.text, shortSide: short, frame: frame) else { continue }
            let start = lead + c.start, end = lead + c.end
            let place = placement(c, label: CGSize(width: label.width, height: label.height), frame: frame,
                                  screen: screen, screenAspect: screenAspect)
            let (from, pin) = (place.from, place.pin)
            let size = Float(place.size.height)
            let (ox, oy) = (Float(place.offset.x), Float(place.offset.y))
            let labelIndex = firstIndex + out.count
            out.append(OverlayLayer(rgba: label.data, width: UInt32(label.width), height: UInt32(label.height),
                                    x: ox, y: oy, size: size, start: start + 0.3, end: end,
                                    animIn: .pop, animOut: .fade, durIn: 0.45, durOut: 0.3, depth: .front,
                                    pieces: [], rotationDeg: 0, anchor: [Float(pin.x), Float(pin.y)],
                                    keepInFrame: true, lineTo: nil))
            // The line, drawn on from the control to the label.
            let ink = solid(c.color, width: 8, height: 2)
            out.append(OverlayLayer(rgba: ink, width: 8, height: 2, x: 0, y: 0, size: 0.0042,
                                    start: start + 0.12, end: end, animIn: .reveal, animOut: .fade,
                                    durIn: 0.35, durOut: 0.3, depth: .front, pieces: [], rotationDeg: 0,
                                    anchor: [Float(from.x), Float(from.y)], keepInFrame: false,
                                    lineTo: UInt32(labelIndex)))
            // And the dot it starts from, on the outline.
            if let dot = dotPicture(c.color, side: 48) {
                out.append(OverlayLayer(rgba: dot, width: 48, height: 48, x: 0, y: 0, size: 0.014,
                                        start: start + 0.1, end: end, animIn: .pop, animOut: .fade,
                                        durIn: 0.3, durOut: 0.3, depth: .front, pieces: [], rotationDeg: 0,
                                        anchor: [Float(from.x), Float(from.y)], keepInFrame: false, lineTo: nil))
            }
        }
        return out
    }

    /// Where a callout's parts go: `from`, where its line leaves the control (the edge facing the
    /// label), and `pin`, where its label is pinned (beside the screen, level with the control),
    /// both in the recording's coordinates (0...1 of it, beyond them off the screen); the label's
    /// centre's offset from its pin and its size, as fractions of the frame (so its near edge is
    /// at the pin). `label` is the label picture's size in pixels.
    static func placement(_ c: Callout, label: CGSize, frame: CGSize, screen: CGRect, screenAspect: CGFloat)
        -> (from: CGPoint, pin: CGPoint, offset: CGPoint, size: CGSize) {
        let side = c.resolvedSide(screenAspect: screenAspect)
        // Screen heights across, in the recording's x (its width is `screenAspect` heights).
        let perHeight = screen.width / max(0.05, screenAspect)
        let padX = CGFloat(pad) * perHeight, padY = CGFloat(pad) * screen.height
        let r = outlined(c, screen: screen, screenAspect: screenAspect)
        let from: CGPoint, pin: CGPoint
        switch side {
        case .left, .auto:
            from = CGPoint(x: r.minX - padX, y: r.midY)
            pin = CGPoint(x: screen.minX - reach * perHeight, y: r.midY)
        case .right:
            from = CGPoint(x: r.maxX + padX, y: r.midY)
            pin = CGPoint(x: screen.maxX + reach * perHeight, y: r.midY)
        case .above:
            from = CGPoint(x: r.midX, y: r.minY - padY)
            pin = CGPoint(x: r.midX, y: screen.minY - reach * screen.height)
        case .below:
            from = CGPoint(x: r.midX, y: r.maxY + padY)
            pin = CGPoint(x: r.midX, y: screen.maxY + reach * screen.height)
        }
        let size = CGSize(width: label.width / frame.width, height: label.height / frame.height)
        let offset: CGPoint = switch side {
        case .left, .auto: CGPoint(x: -size.width / 2, y: 0)
        case .right: CGPoint(x: size.width / 2, y: 0)
        case .above: CGPoint(x: 0, y: -size.height / 2)
        case .below: CGPoint(x: 0, y: size.height / 2)
        }
        return (from, pin, offset, size)
    }

    /// Where a callout's label is in a frame of `frame` size when the screen's corners are
    /// `screenCorners` (0...1 of the frame, going round from the top left): its pin carried with
    /// the screen, its near edge there, slid inside the frame as the renderer slides it. nil for
    /// a callout without a label.
    public static func labelRect(_ c: Callout, frame: CGSize, screenCorners q: [CGPoint],
                                 screen: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1),
                                 screenAspect: CGFloat) -> CGRect? {
        guard c.hasLabel, q.count == 4,
              let pic = labelPicture(c.text, shortSide: min(frame.width, frame.height), frame: frame) else { return nil }
        let place = placement(c, label: CGSize(width: pic.width, height: pic.height), frame: frame, screen: screen, screenAspect: screenAspect)
        // The pin in the screen's own 0...1 (beyond it, off the screen), carried by the corners.
        let u = (place.pin.x - screen.minX) / max(1e-3, screen.width), v = (place.pin.y - screen.minY) / max(1e-3, screen.height)
        let top = CGPoint(x: q[0].x + (q[1].x - q[0].x) * u, y: q[0].y + (q[1].y - q[0].y) * u)
        let bottom = CGPoint(x: q[3].x + (q[2].x - q[3].x) * u, y: q[3].y + (q[2].y - q[3].y) * u)
        let at = CGPoint(x: top.x + (bottom.x - top.x) * v, y: top.y + (bottom.y - top.y) * v)
        var centre = CGPoint(x: at.x + place.offset.x, y: at.y + place.offset.y)
        // As the renderer keeps it in the frame: 3% of its height from each edge.
        let aspect = frame.width / max(1, frame.height)
        let (mx, my) = (0.03 / aspect + place.size.width / 2, 0.03 + place.size.height / 2)
        centre.x = mx <= 1 - mx ? min(max(centre.x, mx), 1 - mx) : 0.5
        centre.y = my <= 1 - my ? min(max(centre.y, my), 1 - my) : 0.5
        return CGRect(x: centre.x - place.size.width / 2, y: centre.y - place.size.height / 2,
                      width: place.size.width, height: place.size.height)
    }

    /// The label: white words on a dark pill, sized as a supporting line is (readable on a phone).
    static func labelPicture(_ text: String, shortSide: CGFloat, frame: CGSize) -> (data: Data, width: Int, height: Int)? {
        var t = Title()
        t.text = text
        t.font = "SF Pro"
        t.weight = .semibold
        t.size = 0.036
        t.color = Rgb(r: 1, g: 1, b: 1)
        t.background = .pill
        t.backgroundColor = Rgb(r: 0.09, g: 0.09, b: 0.11)
        t.shadow = true
        t.lineHeight = 1.05
        return TitleRenderer.picture(t, shortSide: shortSide, maxWidth: frame.width * 0.32)
    }

    /// A solid block of `color`, premultiplied RGBA.
    static func solid(_ color: Rgb, width: Int, height: Int) -> Data {
        let px: [UInt8] = [color.r, color.g, color.b].map { UInt8(max(0, min(1, $0)) * 255) } + [255]
        return Data(Array(repeating: px, count: width * height).joined())
    }

    /// A filled circle of `color` with a thin white ring, premultiplied RGBA, `side` pixels.
    static func dotPicture(_ color: Rgb, side: Int) -> Data? {
        var data = Data(count: side * side * 4)
        let ok = data.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            let s = CGFloat(side)
            ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            ctx.fillEllipse(in: CGRect(x: 1, y: 1, width: s - 2, height: s - 2))
            ctx.setFillColor(CGColor(srgbRed: CGFloat(color.r), green: CGFloat(color.g), blue: CGFloat(color.b), alpha: 1))
            ctx.fillEllipse(in: CGRect(x: s * 0.18, y: s * 0.18, width: s * 0.64, height: s * 0.64))
            return true
        }
        return ok ? data : nil
    }

    /// At most `count` of `callouts`, spread over the video: the labelled ones first (a control's
    /// name says more than a ring round an icon), the first and last of them always, the rest
    /// evenly between. In the order they happen.
    public static func key(_ callouts: [Callout], count: Int) -> [Callout] {
        guard count > 0 else { return [] }
        let sorted = callouts.sorted { $0.start < $1.start }
        let labelled = sorted.filter(\.hasLabel)
        let pool = labelled.count >= min(count, sorted.count) ? labelled : sorted
        guard pool.count > count else { return pool }
        guard count > 1 else { return [pool[pool.count / 2]] }
        let picks = Set((0..<count).map { Int((Double($0) * Double(pool.count - 1) / Double(count - 1)).rounded()) })
        return picks.sorted().map { pool[$0] }
    }

    /// A callout for each tap on a control, in the order they happen: labelled with the
    /// control's words (an icon without words gets the outline alone). It leads up to the tap,
    /// as a presenter points before pressing, and leaves just after it, when the screen usually
    /// changes (a callout left up would ring whatever slid under it). A tap with too little time
    /// since the one before to be pointed at is left out. `taps` are the taps' times (output
    /// seconds, as titles are) with what they hit; `length` is the video's.
    public static func fromTaps(_ taps: [(time: Double, target: TapTarget)], length: Double) -> [Callout] {
        var out: [Callout] = []
        var free = 0.0
        for (time, target) in taps.sorted(by: { $0.time < $1.time }) {
            let words = Callout.label(from: target.text)
            // Long enough before the tap to read, from when the last one left.
            let lead = words.map { max(1.8, min(2.6, Review.readingTime($0) + 0.6)) } ?? 1.2
            let start = max(free, time - lead)
            let end = min(length, time + 0.3)
            defer { free = max(free, time + 0.35) }
            guard end - start >= 0.9 else { continue }
            // (And its words read: a tap too soon after the video starts, or after the last,
            // for that is left without rather than flashed.)
            if let words, end - start - 0.3 < Review.readingTime(words) - 0.05 { continue }
            var c = Callout(text: words ?? "", rect: target.rect, start: start, duration: end - start,
                            style: words == nil ? .outline : .label)
            c.clamp()
            out.append(c)
        }
        return out
    }
}
