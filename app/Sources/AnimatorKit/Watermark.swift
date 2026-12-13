import AnimatorBindings
import AppKit

/// The mark an export carries when the app hasn't been paid for: the icon's split frame,
/// then "Made with Bezelcut", in a small dark pill, in front of everything, for the whole of the
/// video. It is drawn by the export only (`ExportOptions.watermark`); the preview never shows it.
public enum Watermark {
    public static let text = "Made with Bezelcut"

    /// The title the mark is drawn as, sized for a frame of `frame` pixels. Small, but never
    /// so small that a GIF's few hundred pixels make it unreadable.
    static func title(frame: CGSize) -> Title {
        let short = max(1, min(frame.width, frame.height))
        var t = Title()
        t.text = text
        t.weight = .semibold
        t.size = Float(max(0.026, 13 / short))
        t.color = Rgb(r: 1, g: 1, b: 1)
        t.background = .pill
        t.backgroundColor = Rgb(r: 0, g: 0, b: 0)
        t.shadow = false
        t.stroke = false
        return t
    }

    /// Where the mark's centre goes, 0..1 of the frame. In the bottom right corner, except in
    /// a tall frame: the apps that play those full screen draw captions over the bottom fifth
    /// and buttons down the right, so there it sits at the left edge, just above the captions.
    /// `social` false is for a tall frame no such app plays (an App Store preview): the corner.
    static func centre(frame: CGSize, social: Bool = true) -> (x: Float, y: Float) {
        let pill = layout(frame: frame).pill
        let box = CGSize(width: pill.width / frame.width, height: pill.height / frame.height)
        let margin = 0.028 * min(frame.width, frame.height)
        if social, frame.height > frame.width * 1.5 {
            return (Float(margin / frame.width + box.width / 2), Float(1 - 0.2 - margin / frame.height - box.height / 2))
        }
        return (Float(1 - margin / frame.width - box.width / 2), Float(1 - margin / frame.height - box.height / 2))
    }

    /// The mark's parts in pixels: the pill, the frame's box at its left, and the words after it.
    /// The words are measured and padded as a pill title's are (`TitleRenderer`).
    private static func layout(frame: CGSize) -> (pill: CGSize, mark: CGRect, text: CGRect, attrs: [NSAttributedString.Key: Any], px: CGFloat) {
        let t = title(frame: frame)
        let px = CGFloat(t.size) * max(1, min(frame.width, frame.height))
        let attrs: [NSAttributedString.Key: Any] = [.font: TitleRenderer.font(t.font, size: px, weight: t.weight, italic: t.italic),
                                                    .foregroundColor: NSColor.white, .kern: px * -0.01]
        let words = NSAttributedString(string: t.text, attributes: attrs)
            .boundingRect(with: CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude),
                          options: [.usesLineFragmentOrigin, .usesFontLeading])
        let textW = ceil(words.width), textH = ceil(words.height)
        let padX = px * 0.55, padY = px * 0.28
        // The frame sits a little closer to the pill's round end than the words do to the other.
        let markW = px * 1.15, markH = px * 0.95, lead = px * 0.42, gap = px * 0.32
        let pill = CGSize(width: lead + markW + gap + textW + padX, height: textH + 2 * padY)
        let mark = CGRect(x: lead, y: (pill.height - markH) / 2, width: markW, height: markH)
        let text = CGRect(x: lead + markW + gap, y: padY, width: textW, height: textH)
        return (pill, mark, text, attrs, px)
    }

    /// The mark drawn at its final pixel size: pill, frame, words, with a pixel of room round it.
    static func picture(frame: CGSize) -> (data: Data, width: Int, height: Int)? {
        let l = layout(frame: frame)
        let room: CGFloat = 2
        let width = l.pill.width + 2 * room, height = l.pill.height + 2 * room
        guard width.isFinite, height.isFinite, width >= 1, height >= 1, width < 16384, height < 16384 else { return nil }
        let w = Int(ceil(width)), h = Int(ceil(height))
        var data = Data(count: w * h * 4)
        let ok = data.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            // Top-left origin, y down, as the words are laid out.
            ctx.translateBy(x: room, y: CGFloat(h) - room)
            ctx.scaleBy(x: 1, y: -1)
            let pill = CGRect(origin: .zero, size: l.pill)
            ctx.addPath(CGPath(roundedRect: pill, cornerWidth: pill.height / 2, cornerHeight: pill.height / 2, transform: nil))
            ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            ctx.fillPath()
            drawMark(ctx, in: l.mark)
            NSAttributedString(string: text, attributes: l.attrs).draw(with: l.text, options: [.usesLineFragmentOrigin, .usesFontLeading])
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
        return ok ? (data, w, h) : nil
    }

    /// The small mark: the icon's frame, tilted and cut in two by a slanted gap, the halves slid
    /// apart along it. Drawn in white in a 98 by 82 unit box fitted to `box`; the bars are heavier
    /// than the icon's, so they hold at a dozen pixels.
    private static func drawMark(_ ctx: CGContext, in box: CGRect) {
        let u = min(box.width / 98, box.height / 82)
        let w = 84 * u, h = 60 * u, bar = 11 * u, gap = 9 * u, slide = 5 * u
        let slash = 60.5 * Double.pi / 180
        let along = CGVector(dx: cos(slash), dy: -sin(slash)), across = CGVector(dx: sin(slash), dy: cos(slash))
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        for side in [-1.0, 1.0] {
            ctx.saveGState()
            ctx.translateBy(x: box.midX, y: box.midY)
            // This half's side of the cut.
            let o = CGPoint(x: across.dx * gap / 2 * side, y: across.dy * gap / 2 * side), far = 4 * w
            ctx.move(to: CGPoint(x: o.x + along.dx * far, y: o.y + along.dy * far))
            ctx.addLine(to: CGPoint(x: o.x - along.dx * far, y: o.y - along.dy * far))
            ctx.addLine(to: CGPoint(x: o.x - along.dx * far + across.dx * far * side, y: o.y - along.dy * far + across.dy * far * side))
            ctx.addLine(to: CGPoint(x: o.x + along.dx * far + across.dx * far * side, y: o.y + along.dy * far + across.dy * far * side))
            ctx.closePath(); ctx.clip()
            ctx.translateBy(x: along.dx * slide * -side, y: along.dy * slide * -side)
            ctx.rotate(by: -9.5 * .pi / 180)
            let outer = CGRect(x: -w / 2, y: -h / 2, width: w, height: h)
            ctx.addPath(CGPath(roundedRect: outer, cornerWidth: 15 * u, cornerHeight: 15 * u, transform: nil))
            ctx.addPath(CGPath(roundedRect: outer.insetBy(dx: bar, dy: bar), cornerWidth: 5 * u, cornerHeight: 5 * u, transform: nil))
            ctx.fillPath(using: .evenOdd)
            ctx.restoreGState()
        }
    }

    /// The mark as layers for the renderer, to go after (in front of) every other layer.
    /// `length` is the output's length in seconds; `social` as in `centre`.
    public static func layers(frame: CGSize, length: Double, social: Bool = true) -> [OverlayLayer] {
        guard frame.width > 0, frame.height > 0, let pic = picture(frame: frame) else { return [] }
        let (x, y) = centre(frame: frame, social: social)
        // A little see-through, as before.
        let data = Data(pic.data.map { UInt8(Double($0) * 0.78) })
        // Past the end: a layer is gone at its last moment, and the last frame needs it too.
        return [OverlayLayer(rgba: data, width: UInt32(pic.width), height: UInt32(pic.height),
                             x: x, y: y, size: Float(CGFloat(pic.height) / frame.height),
                             start: 0, end: length + 10, animIn: .none, animOut: .none,
                             durIn: 0, durOut: 0, depth: .front, pieces: [], rotationDeg: 0)]
    }
}
