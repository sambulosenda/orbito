import AnimatorBindings
import AppKit

/// The mark an export carries when the app hasn't been paid for: the orbit ring from the icon,
/// then "Made with Orbito", in a small dark pill, in front of everything, for the whole of the
/// video. It is drawn by the export only (`ExportOptions.watermark`); the preview never shows it.
public enum Watermark {
    public static let text = "Made with Orbito"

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

    /// The mark's parts in pixels: the pill, the ring's box at its left, and the words after it.
    /// The words are measured and padded as a pill title's are (`TitleRenderer`), so the mark is
    /// the old one with the ring added in front.
    private static func layout(frame: CGSize) -> (pill: CGSize, ring: CGRect, text: CGRect, attrs: [NSAttributedString.Key: Any], px: CGFloat) {
        let t = title(frame: frame)
        let px = CGFloat(t.size) * max(1, min(frame.width, frame.height))
        let attrs: [NSAttributedString.Key: Any] = [.font: TitleRenderer.font(t.font, size: px, weight: t.weight, italic: t.italic),
                                                    .foregroundColor: NSColor.white, .kern: px * -0.01]
        let words = NSAttributedString(string: t.text, attributes: attrs)
            .boundingRect(with: CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude),
                          options: [.usesLineFragmentOrigin, .usesFontLeading])
        let textW = ceil(words.width), textH = ceil(words.height)
        let padX = px * 0.55, padY = px * 0.28
        // The ring sits a little closer to the pill's round end than the words do to the other.
        let ringW = px * 1.15, ringH = px * 0.95, lead = px * 0.42, gap = px * 0.32
        let pill = CGSize(width: lead + ringW + gap + textW + padX, height: textH + 2 * padY)
        let ring = CGRect(x: lead, y: (pill.height - ringH) / 2, width: ringW, height: ringH)
        let text = CGRect(x: lead + ringW + gap, y: padY, width: textW, height: textH)
        return (pill, ring, text, attrs, px)
    }

    /// The mark drawn at its final pixel size: pill, ring, words, with a pixel of room round it.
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
            drawRing(ctx, in: l.ring)
            NSAttributedString(string: text, attributes: l.attrs).draw(with: l.text, options: [.usesLineFragmentOrigin, .usesFontLeading])
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
        return ok ? (data, w, h) : nil
    }

    /// The small mark: the icon's ring, tilted, with its dot riding on it in a gap of the pill's
    /// black. Drawn in a 100-unit square (the ring spans about 85 by 70 of it) fitted to `box`.
    private static func drawRing(_ ctx: CGContext, in box: CGRect) {
        let u = min(box.width / 85, box.height / 70)
        ctx.saveGState()
        ctx.translateBy(x: box.midX, y: box.midY)
        ctx.rotate(by: -20 * .pi / 180)
        ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.setLineWidth(12 * u)
        ctx.strokeEllipse(in: CGRect(x: -38 * u, y: -27 * u, width: 76 * u, height: 54 * u))
        let dot = CGPoint(x: 29.1 * u, y: -17.4 * u)
        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: dot.x - 15 * u, y: dot.y - 15 * u, width: 30 * u, height: 30 * u))
        ctx.setFillColor(CGColor(red: 1, green: 0.69, blue: 0.18, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: dot.x - 10 * u, y: dot.y - 10 * u, width: 20 * u, height: 20 * u))
        ctx.restoreGState()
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
