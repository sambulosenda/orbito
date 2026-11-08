import AnimatorBindings
import AppKit
import CoreGraphics
import Foundation
import ImageIO

public enum TitleWeight: String, CaseIterable, Sendable, Codable {
    case regular, medium, semibold, bold, heavy

    var nsWeight: NSFont.Weight {
        switch self {
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        case .heavy: return .heavy
        }
    }
}

public enum TitleBackground: String, CaseIterable, Sendable, Codable {
    case none, pill, box
}

/// A line (or a few) of text on the video.
public struct Title: Identifiable, Equatable, @unchecked Sendable, Codable {
    public var id = UUID()
    public var text = "Your headline"
    /// "SF Pro", "SF Pro Rounded", "New York", "SF Mono", or an installed family name.
    public var font = "SF Pro"
    public var weight: TitleWeight = .bold
    /// Font size as a fraction of the frame's shorter side (so a title looks the same in 16:9 and 9:16).
    public var size: Float = 0.075
    public var color = Rgb(r: 1, g: 1, b: 1)
    public var background: TitleBackground = .none
    public var backgroundColor = Rgb(r: 0.08, g: 0.08, b: 0.1)
    public var stroke = false
    public var strokeColor = Rgb(r: 0, g: 0, b: 0)
    public var shadow = true
    /// Centre, 0..1 of the frame.
    public var x: Float = 0.5
    public var y: Float = 0.13
    public var depth: LayerDepth = .front
    /// Output seconds (0 = the start of the trimmed video).
    public var start: Double = 0.5
    public var duration: Double = 3
    public var animIn: TextAnim = .rise
    public var animOut: TextAnim = .fade

    public init() {}
}

/// Intro and outro cards: a full-frame background with an optional logo, a name and a tagline.
public struct CardSettings: Equatable, @unchecked Sendable, Codable {
    public var intro = false
    public var outro = false
    /// Empty until the user types it, so a forgotten placeholder never ends up in an export.
    public var name = ""
    public var tagline = ""
    public var logo: URL? = nil
    public var duration: Double = 2.5
    /// nil: the background palette.
    public var colors: (top: Rgb, bottom: Rgb)? = nil

    public init() {}

    public static func == (a: CardSettings, b: CardSettings) -> Bool {
        a.intro == b.intro && a.outro == b.outro && a.name == b.name && a.tagline == b.tagline && a.logo == b.logo
            && a.duration == b.duration && a.colors?.top == b.colors?.top && a.colors?.bottom == b.colors?.bottom
    }

    private enum CodingKeys: String, CodingKey { case intro, outro, name, tagline, logo, duration, top, bottom }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        intro = try c.decode(Bool.self, forKey: .intro)
        outro = try c.decode(Bool.self, forKey: .outro)
        name = try c.decode(String.self, forKey: .name)
        tagline = try c.decode(String.self, forKey: .tagline)
        logo = try c.decodeIfPresent(URL.self, forKey: .logo)
        duration = try c.decode(Double.self, forKey: .duration)
        if let top = try c.decodeIfPresent(Rgb.self, forKey: .top), let bottom = try c.decodeIfPresent(Rgb.self, forKey: .bottom) {
            colors = (top, bottom)
        }
    }

    public func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: CodingKeys.self)
        try c.encode(intro, forKey: .intro)
        try c.encode(outro, forKey: .outro)
        try c.encode(name, forKey: .name)
        try c.encode(tagline, forKey: .tagline)
        try c.encodeIfPresent(logo, forKey: .logo)
        try c.encode(duration, forKey: .duration)
        try c.encodeIfPresent(colors?.top, forKey: .top)
        try c.encodeIfPresent(colors?.bottom, forKey: .bottom)
    }

    /// How long the motion preset waits: it starts as the intro card leaves.
    public var motionDelay: Float { intro ? Float(max(0, duration - 0.5)) : 0 }
}

public extension TextAnim {
    static let choices: [(String, TextAnim)] = [
        ("None", .none), ("Fade", .fade), ("Rise", .rise), ("Pop", .pop),
        ("Slide", .slide), ("Focus", .focus), ("Reveal", .reveal),
    ]
}

/// Draws titles and cards into pictures for the renderer.
public enum TitleRenderer {
    /// `frame` is the output size in pixels; `length` the output length in seconds (for the outro).
    public static func layers(titles: [Title], cards: CardSettings, frame: CGSize, length: Double,
                              palette: (Rgb, Rgb)?) -> [OverlayLayer] {
        var out: [OverlayLayer] = []
        for t in titles where !t.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let pic = picture(t, shortSide: min(frame.width, frame.height), maxWidth: frame.width * 0.9) else { continue }
            out.append(OverlayLayer(rgba: pic.data, width: UInt32(pic.width), height: UInt32(pic.height),
                                    x: t.x, y: t.y, size: Float(CGFloat(pic.height) / frame.height),
                                    start: t.start, end: t.start + t.duration, animIn: t.animIn, animOut: t.animOut,
                                    durIn: 0.6, durOut: 0.45, depth: t.depth))
        }
        let colors = cards.colors ?? palette ?? (Rgb(r: 0.36, g: 0.42, b: 0.98), Rgb(r: 0.09, g: 0.07, b: 0.25))
        if cards.intro {
            out += card(cards, colors: colors, frame: frame, start: 0, end: cards.duration, entering: false)
        }
        if cards.outro {
            out += card(cards, colors: colors, frame: frame, start: max(0, length - cards.duration), end: length, entering: true)
        }
        return out
    }

    /// An intro is on screen from the first frame and leaves; an outro arrives and stays.
    static func card(_ c: CardSettings, colors: (Rgb, Rgb), frame: CGSize, start: Double, end: Double,
                     entering: Bool) -> [OverlayLayer] {
        var out: [OverlayLayer] = []
        let fadeIn: (TextAnim, Double) = entering ? (.fade, 0.6) : (.none, 0)
        let leave: (TextAnim, Double) = entering ? (.none, 0) : (.fade, 0.5)
        let aspect = frame.width / frame.height
        // Background: a vertical gradient picture stretched to the frame.
        let bgH = 128, bgW = max(1, Int((CGFloat(bgH) * aspect).rounded()))
        if let bg = gradientPicture(width: bgW, height: bgH, top: colors.0, bottom: colors.1) {
            out.append(OverlayLayer(rgba: bg, width: UInt32(bgW), height: UInt32(bgH), x: 0.5, y: 0.5, size: 1.0,
                                    start: start, end: end, animIn: fadeIn.0, animOut: leave.0,
                                    durIn: fadeIn.1, durOut: leave.1, depth: .front))
        }
        let dark = luminance(colors.0) * 0.5 + luminance(colors.1) * 0.5 < 0.55
        let ink = dark ? Rgb(r: 1, g: 1, b: 1) : Rgb(r: 0.07, g: 0.07, b: 0.09)
        let hasLogo = c.logo != nil
        let hasTag = !c.tagline.trimmingCharacters(in: .whitespaces).isEmpty
        var nameY: Float = hasLogo ? 0.58 : 0.47
        if !hasTag { nameY += 0.03 }
        let lead = entering ? 0.25 : 0.1
        if let url = c.logo, let logo = logoPicture(url, side: Int(frame.height * 0.17)) {
            out.append(OverlayLayer(rgba: logo.data, width: UInt32(logo.width), height: UInt32(logo.height),
                                    x: 0.5, y: 0.4, size: Float(CGFloat(logo.height) / frame.height),
                                    start: start + lead, end: end, animIn: .pop, animOut: leave.0,
                                    durIn: 0.5, durOut: leave.1, depth: .front))
        }
        var name = Title()
        name.text = c.name
        name.size = 0.085
        name.color = ink
        name.shadow = false
        if !c.name.isEmpty, let pic = picture(name, shortSide: min(frame.width, frame.height), maxWidth: frame.width * 0.85) {
            out.append(OverlayLayer(rgba: pic.data, width: UInt32(pic.width), height: UInt32(pic.height),
                                    x: 0.5, y: nameY, size: Float(CGFloat(pic.height) / frame.height),
                                    start: start + lead + 0.2, end: end, animIn: .rise, animOut: leave.0,
                                    durIn: 0.6, durOut: leave.1, depth: .front))
        }
        if hasTag {
            var tag = Title()
            tag.text = c.tagline
            tag.size = 0.042
            tag.weight = .medium
            tag.color = Rgb(r: ink.r, g: ink.g, b: ink.b)
            tag.shadow = false
            if let pic = picture(tag, shortSide: min(frame.width, frame.height), maxWidth: frame.width * 0.8) {
                // Slightly see-through, like secondary text.
                let faded = Data(pic.data.map { UInt8(Double($0) * 0.8) })
                out.append(OverlayLayer(rgba: faded, width: UInt32(pic.width), height: UInt32(pic.height),
                                        x: 0.5, y: nameY + 0.075, size: Float(CGFloat(pic.height) / frame.height),
                                        start: start + lead + 0.35, end: end, animIn: .rise, animOut: leave.0,
                                        durIn: 0.6, durOut: leave.1, depth: .front))
            }
        }
        return out
    }

    static func luminance(_ c: Rgb) -> Float { 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b }

    static func nsColor(_ c: Rgb, alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(c.r), green: CGFloat(c.g), blue: CGFloat(c.b), alpha: alpha)
    }

    public static func font(_ family: String, size: CGFloat, weight: TitleWeight) -> NSFont {
        let system = NSFont.systemFont(ofSize: size, weight: weight.nsWeight)
        func design(_ d: NSFontDescriptor.SystemDesign) -> NSFont {
            NSFont(descriptor: system.fontDescriptor.withDesign(d) ?? system.fontDescriptor, size: size) ?? system
        }
        switch family {
        case "SF Pro", "System": return system
        case "SF Pro Rounded": return design(.rounded)
        case "New York": return design(.serif)
        case "SF Mono": return design(.monospaced)
        default:
            let traits: NSFontTraitMask = weight == .bold || weight == .heavy || weight == .semibold ? .boldFontMask : []
            let w = [TitleWeight.regular: 5, .medium: 6, .semibold: 8, .bold: 9, .heavy: 11][weight] ?? 5
            return NSFontManager.shared.font(withFamily: family, traits: traits, weight: w, size: size) ?? system
        }
    }

    public static let fontChoices = ["SF Pro", "SF Pro Rounded", "New York", "SF Mono", "Helvetica Neue",
                                     "Avenir Next", "Futura", "Gill Sans", "Georgia", "Didot"]

    /// Text attributes and box geometry shared by `picture` (drawing) and `box` (hit testing).
    private static func metrics(_ t: Title, shortSide: CGFloat, maxWidth: CGFloat)
        -> (px: CGFloat, attrs: [NSAttributedString.Key: Any], textW: CGFloat, textH: CGFloat,
            padX: CGFloat, padY: CGFloat, margin: CGFloat) {
        let px = CGFloat(t.size) * shortSide
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        para.lineHeightMultiple = 0.95
        let attrs: [NSAttributedString.Key: Any] = [.font: font(t.font, size: px, weight: t.weight),
                                                    .foregroundColor: nsColor(t.color), .paragraphStyle: para,
                                                    .kern: px * -0.01]
        let bounds = NSAttributedString(string: t.text, attributes: attrs)
            .boundingRect(with: CGSize(width: maxWidth, height: .greatestFiniteMagnitude),
                          options: [.usesLineFragmentOrigin, .usesFontLeading])
        let padX: CGFloat = t.background == .none ? px * 0.08 : px * 0.55
        let padY: CGFloat = t.background == .none ? px * 0.08 : px * 0.28
        return (px, attrs, ceil(bounds.width), ceil(bounds.height), padX, padY, t.shadow ? px * 0.3 : 2)
    }

    /// The title's visible box (text plus background, without shadow room) as fractions of the frame.
    /// Same layout as the rendered title, whose centre is (`t.x`, `t.y`).
    public static func box(_ t: Title, frame: CGSize) -> CGSize {
        guard frame.width > 0, frame.height > 0 else { return .zero }
        let m = metrics(t, shortSide: min(frame.width, frame.height), maxWidth: frame.width * 0.9)
        return CGSize(width: (m.textW + 2 * m.padX) / frame.width, height: (m.textH + 2 * m.padY) / frame.height)
    }

    /// A title drawn at its final pixel size, trimmed to its box (plus room for shadow).
    static func picture(_ t: Title, shortSide: CGFloat, maxWidth: CGFloat) -> (data: Data, width: Int, height: Int)? {
        let m = metrics(t, shortSide: shortSide, maxWidth: maxWidth)
        let px = m.px, textW = m.textW, textH = m.textH, padX = m.padX, padY = m.padY, margin = m.margin
        var attrs = m.attrs
        let w = Int(textW + 2 * (padX + margin)), h = Int(textH + 2 * (padY + margin))
        guard w > 0, h > 0, w < 16384, h < 16384 else { return nil }
        var data = Data(count: w * h * 4)
        let ok = data.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            let gc = NSGraphicsContext(cgContext: ctx, flipped: true)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = gc
            ctx.translateBy(x: 0, y: CGFloat(h))
            ctx.scaleBy(x: 1, y: -1)
            let box = CGRect(x: margin, y: margin, width: textW + 2 * padX, height: textH + 2 * padY)
            if t.background != .none {
                let radius = t.background == .pill ? box.height / 2 : px * 0.28
                let path = NSBezierPath(roundedRect: box, xRadius: min(radius, box.height / 2), yRadius: min(radius, box.height / 2))
                if t.shadow {
                    let sh = NSShadow()
                    sh.shadowColor = NSColor.black.withAlphaComponent(0.3)
                    sh.shadowBlurRadius = px * 0.25
                    sh.shadowOffset = NSSize(width: 0, height: -px * 0.06)
                    sh.set()
                }
                nsColor(t.backgroundColor).setFill()
                path.fill()
                NSShadow().set()
            } else if t.shadow {
                let sh = NSShadow()
                sh.shadowColor = NSColor.black.withAlphaComponent(0.45)
                sh.shadowBlurRadius = px * 0.12
                sh.shadowOffset = NSSize(width: 0, height: -px * 0.03)
                attrs[.shadow] = sh
            }
            let textRect = CGRect(x: margin + padX, y: margin + padY, width: textW, height: textH)
            if t.stroke {
                var strokeAttrs = attrs
                strokeAttrs[.strokeColor] = nsColor(t.strokeColor)
                strokeAttrs[.strokeWidth] = 14.0 // percent of the font size, positive: stroke only
                NSAttributedString(string: t.text, attributes: strokeAttrs)
                    .draw(with: textRect, options: [.usesLineFragmentOrigin, .usesFontLeading])
                attrs[.shadow] = nil
            }
            NSAttributedString(string: t.text, attributes: attrs)
                .draw(with: textRect, options: [.usesLineFragmentOrigin, .usesFontLeading])
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
        return ok ? (data, w, h) : nil
    }

    static func gradientPicture(width: Int, height: Int, top: Rgb, bottom: Rgb) -> Data? {
        var data = Data(count: width * height * 4)
        for y in 0..<height {
            let s = Float(y) / Float(max(1, height - 1))
            // Blend in linear light so the middle doesn't go muddy.
            func lin(_ c: Float) -> Float { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            func enc(_ c: Float) -> UInt8 { UInt8(max(0, min(255, (c <= 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1 / 2.4) - 0.055) * 255))) }
            let r = enc(lin(top.r) * (1 - s) + lin(bottom.r) * s)
            let g = enc(lin(top.g) * (1 - s) + lin(bottom.g) * s)
            let b = enc(lin(top.b) * (1 - s) + lin(bottom.b) * s)
            for x in 0..<width {
                let i = (y * width + x) * 4
                data[i] = r; data[i + 1] = g; data[i + 2] = b; data[i + 3] = 255
            }
        }
        return data
    }

    /// The logo as a rounded square (like an app icon) with a soft shadow.
    static func logoPicture(_ url: URL, side: Int) -> (data: Data, width: Int, height: Int)? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil), side > 8 else { return nil }
        let margin = side / 6
        let w = side + 2 * margin
        var data = Data(count: w * w * 4)
        let ok = data.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: w, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            let rect = CGRect(x: margin, y: margin, width: side, height: side)
            let path = CGPath(roundedRect: rect, cornerWidth: CGFloat(side) * 0.225, cornerHeight: CGFloat(side) * 0.225, transform: nil)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -CGFloat(side) * 0.04), blur: CGFloat(side) * 0.12,
                          color: CGColor(gray: 0, alpha: 0.35))
            ctx.addPath(path)
            ctx.setFillColor(CGColor(gray: 1, alpha: 1))
            ctx.fillPath()
            ctx.restoreGState()
            ctx.addPath(path)
            ctx.clip()
            ctx.interpolationQuality = .high
            ctx.draw(img, in: rect)
            return true
        }
        return ok ? (data, w, w) : nil
    }
}
