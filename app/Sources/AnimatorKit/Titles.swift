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

/// How the lines of a title line up with each other.
public enum TitleAlign: String, CaseIterable, Sendable, Codable {
    case left, center, right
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
    public var align: TitleAlign = .center

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case id, text, font, weight, size, color, background, backgroundColor, stroke, strokeColor, shadow,
             x, y, depth, start, duration, animIn, animOut, align
    }

    /// Reads titles saved before a setting existed with its default.
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        let base = Title()
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? base.text
        font = try c.decodeIfPresent(String.self, forKey: .font) ?? base.font
        weight = try c.decodeIfPresent(TitleWeight.self, forKey: .weight) ?? base.weight
        size = try c.decodeIfPresent(Float.self, forKey: .size) ?? base.size
        color = try c.decodeIfPresent(Rgb.self, forKey: .color) ?? base.color
        background = try c.decodeIfPresent(TitleBackground.self, forKey: .background) ?? base.background
        backgroundColor = try c.decodeIfPresent(Rgb.self, forKey: .backgroundColor) ?? base.backgroundColor
        stroke = try c.decodeIfPresent(Bool.self, forKey: .stroke) ?? base.stroke
        strokeColor = try c.decodeIfPresent(Rgb.self, forKey: .strokeColor) ?? base.strokeColor
        shadow = try c.decodeIfPresent(Bool.self, forKey: .shadow) ?? base.shadow
        x = try c.decodeIfPresent(Float.self, forKey: .x) ?? base.x
        y = try c.decodeIfPresent(Float.self, forKey: .y) ?? base.y
        depth = try c.decodeIfPresent(LayerDepth.self, forKey: .depth) ?? base.depth
        start = try c.decodeIfPresent(Double.self, forKey: .start) ?? base.start
        duration = try c.decodeIfPresent(Double.self, forKey: .duration) ?? base.duration
        animIn = try c.decodeIfPresent(TextAnim.self, forKey: .animIn) ?? base.animIn
        animOut = try c.decodeIfPresent(TextAnim.self, forKey: .animOut) ?? base.animOut
        align = try c.decodeIfPresent(TitleAlign.self, forKey: .align) ?? base.align
    }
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
    public var layout: CardLayout = .logoTop
    /// How the name and tagline arrive.
    public var textAnim: TextAnim = .rise
    /// How the logo arrives.
    public var logoAnim: TextAnim = .pop

    public init() {}

    public static func == (a: CardSettings, b: CardSettings) -> Bool {
        a.intro == b.intro && a.outro == b.outro && a.name == b.name && a.tagline == b.tagline && a.logo == b.logo
            && a.duration == b.duration && a.colors?.top == b.colors?.top && a.colors?.bottom == b.colors?.bottom
            && a.layout == b.layout && a.textAnim == b.textAnim && a.logoAnim == b.logoAnim
    }

    private enum CodingKeys: String, CodingKey { case intro, outro, name, tagline, logo, duration, top, bottom, layout, textAnim, logoAnim }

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
        layout = try c.decodeIfPresent(CardLayout.self, forKey: .layout) ?? .logoTop
        textAnim = try c.decodeIfPresent(TextAnim.self, forKey: .textAnim) ?? .rise
        logoAnim = try c.decodeIfPresent(TextAnim.self, forKey: .logoAnim) ?? .pop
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
        try c.encode(layout, forKey: .layout)
        try c.encode(textAnim, forKey: .textAnim)
        try c.encode(logoAnim, forKey: .logoAnim)
    }

    /// How long the motion preset waits: it starts as the intro card leaves.
    public var motionDelay: Float { intro ? Float(max(0, duration - 0.5)) : 0 }
}

public extension TextAnim {
    /// Grouped for menus: the whole text at once, then letter by letter, word by word, line by line.
    static let groups: [(String, [(String, TextAnim)])] = [
        ("Whole Text", [("Fade", .fade), ("Rise", .rise), ("Descend", .descend), ("Pop", .pop), ("Slide", .slide),
                        ("Focus", .focus), ("Zoom", .zoom), ("Settle", .settle), ("Squeeze", .squeeze),
                        ("Drift", .drift), ("Swing", .swing), ("Streak", .streak), ("Reveal", .reveal),
                        ("Slide Right", .slideRight), ("Bounce", .bounce), ("Punch", .punch),
                        ("Orbit", .orbit), ("Swoop", .swoop)]),
        ("Emphasis", [("Pulse", .pulse), ("Wobble", .wobble)]),
        ("Letters", [("Typewriter", .typewriter), ("Cascade", .cascade), ("Dissolve", .dissolve), ("Ascend", .ascend),
                     ("Wave", .wave), ("Tracking", .tracking), ("Gather", .gather), ("Flip", .flip),
                     ("Tumble", .tumble), ("Twirl", .twirl), ("Shuffle", .shuffle), ("Scatter", .scatter),
                     ("Rain", .rain)]),
        ("Words", [("Words", .words), ("Pop Words", .popWords)]),
        ("Lines", [("Stack", .stack), ("Fade Lines", .fadeLines), ("Slide Lines", .slideLines),
                   ("Drop Lines", .dropLines), ("Weave", .weave)]),
    ]

    static let choices: [(String, TextAnim)] = [("None", .none)] + groups.flatMap(\.1)

    var title: String { Self.choices.first { $0.1 == self }?.0 ?? "None" }

    /// Moves letters, words or lines in turn (not the whole text at once).
    var isStaggered: Bool {
        switch self {
        case .typewriter, .cascade, .dissolve, .ascend, .wave, .tracking, .gather, .words, .popWords,
             .stack, .fadeLines, .slideLines, .dropLines, .weave, .flip, .tumble, .twirl, .shuffle, .scatter,
             .rain: return true
        default: return false
        }
    }

    /// The whole-text animation closest to a staggered one (for a title's background box).
    var wholeEquivalent: TextAnim {
        switch self {
        case .cascade, .typewriter, .fadeLines, .tracking, .gather, .flip, .shuffle, .scatter: return .fade
        case .tumble, .twirl: return .pop
        case .rain: return .descend
        case .dissolve: return .focus
        case .ascend, .wave, .words, .stack: return .rise
        case .popWords: return .pop
        case .slideLines, .weave: return .slide
        case .dropLines: return .descend
        default: return self
        }
    }
}

/// How an intro or outro card arranges its logo and text.
public enum CardLayout: String, CaseIterable, Sendable, Codable {
    case logoTop, logoLeft, logoRight, textOnly

    public var title: String {
        switch self {
        case .logoTop: return "Logo Above"
        case .logoLeft: return "Logo Left"
        case .logoRight: return "Logo Right"
        case .textOnly: return "Text Only"
        }
    }
}

/// Draws titles and cards into pictures for the renderer.
public enum TitleRenderer {
    /// `frame` is the output size in pixels; `length` the output length in seconds (for the outro).
    public static func layers(titles: [Title], cards: CardSettings, frame: CGSize, length: Double,
                              palette: (Rgb, Rgb)?) -> [OverlayLayer] {
        var out: [OverlayLayer] = []
        for t in titles where !t.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            out += textLayers(t, frame: frame, x: t.x, y: t.y, start: t.start, end: t.start + t.duration,
                              animIn: t.animIn, animOut: t.animOut, durIn: 0.6, durOut: 0.45, depth: t.depth)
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
    /// The logo and text are arranged by `c.layout`: logo above the text, beside it (text
    /// aligned to the logo), or text alone.
    static func card(_ c: CardSettings, colors: (Rgb, Rgb), frame: CGSize, start: Double, end: Double,
                     entering: Bool) -> [OverlayLayer] {
        var out: [OverlayLayer] = []
        let fadeIn: (TextAnim, Double) = entering ? (.fade, 0.6) : (.none, 0)
        let leave: (TextAnim, Double) = entering ? (.none, 0) : (.fade, 0.5)
        let aspect = frame.width / frame.height
        let short = min(frame.width, frame.height)
        // Background: a vertical gradient picture stretched to the frame.
        let bgH = 128, bgW = max(1, Int((CGFloat(bgH) * aspect).rounded()))
        if let bg = gradientPicture(width: bgW, height: bgH, top: colors.0, bottom: colors.1) {
            out.append(OverlayLayer(rgba: bg, width: UInt32(bgW), height: UInt32(bgH), x: 0.5, y: 0.5, size: 1.0,
                                    start: start, end: end, animIn: fadeIn.0, animOut: leave.0,
                                    durIn: fadeIn.1, durOut: leave.1, depth: .front, pieces: []))
        }
        let dark = luminance(colors.0) * 0.5 + luminance(colors.1) * 0.5 < 0.55
        let ink = dark ? Rgb(r: 1, g: 1, b: 1) : Rgb(r: 0.07, g: 0.07, b: 0.09)
        let hasTag = !c.tagline.trimmingCharacters(in: .whitespaces).isEmpty
        let lead = entering ? 0.25 : 0.1
        let beside = c.layout == .logoLeft || c.layout == .logoRight
        let logoSide = Int(frame.height * (beside ? 0.15 : 0.17))
        let logo = c.layout == .textOnly ? nil : c.logo.flatMap { logoPicture($0, side: logoSide) }

        var name = Title()
        name.text = c.name
        name.size = beside ? 0.075 : 0.085
        name.color = ink
        name.shadow = false
        var tag = Title()
        tag.text = c.tagline
        tag.size = beside ? 0.038 : 0.042
        tag.weight = .medium
        tag.color = ink
        tag.shadow = false
        let maxText = frame.width * (beside ? 0.55 : 0.85)
        let nameBox = c.name.isEmpty ? CGSize.zero : box(name, frame: frame, maxWidth: maxText)
        let tagBox = hasTag ? box(tag, frame: frame, maxWidth: maxText) : .zero

        // Text block: name over tagline. Centres in frame fractions.
        let gap: CGFloat = 0.012
        let textH = nameBox.height + (hasTag ? gap + tagBox.height : 0)
        var nameC = CGPoint(x: 0.5, y: 0.5), tagC = CGPoint(x: 0.5, y: 0.5), logoC = CGPoint(x: 0.5, y: 0.5)
        if let logo, beside {
            // Logo and text side by side, centred together; text lines up with the logo's side.
            let logoW = CGFloat(logo.width) / frame.width
            let textW = max(nameBox.width, tagBox.width)
            let spacing: CGFloat = 0.025
            let total = logoW + spacing + textW
            let left = 0.5 - total / 2
            let textTop = 0.5 - textH / 2
            if c.layout == .logoLeft {
                logoC = CGPoint(x: left + logoW / 2, y: 0.5)
                let textLeft = left + logoW + spacing
                nameC = CGPoint(x: textLeft + nameBox.width / 2, y: textTop + nameBox.height / 2)
                tagC = CGPoint(x: textLeft + tagBox.width / 2, y: textTop + nameBox.height + gap + tagBox.height / 2)
            } else {
                let textRight = left + textW
                logoC = CGPoint(x: textRight + spacing + logoW / 2, y: 0.5)
                nameC = CGPoint(x: textRight - nameBox.width / 2, y: textTop + nameBox.height / 2)
                tagC = CGPoint(x: textRight - tagBox.width / 2, y: textTop + nameBox.height + gap + tagBox.height / 2)
            }
        } else {
            // Logo above (or none): one centred column.
            let logoH = logo.map { CGFloat($0.height) / frame.height } ?? 0
            let total = logoH + (logo != nil ? 0.01 : 0) + textH
            var y = 0.5 - total / 2
            if logo != nil {
                logoC = CGPoint(x: 0.5, y: y + logoH / 2)
                y += logoH + 0.01
            }
            nameC = CGPoint(x: 0.5, y: y + nameBox.height / 2)
            tagC = CGPoint(x: 0.5, y: y + nameBox.height + gap + tagBox.height / 2)
        }

        if let logo {
            out.append(OverlayLayer(rgba: logo.data, width: UInt32(logo.width), height: UInt32(logo.height),
                                    x: Float(logoC.x), y: Float(logoC.y), size: Float(CGFloat(logo.height) / frame.height),
                                    start: start + lead, end: end, animIn: c.logoAnim.wholeEquivalent, animOut: leave.0,
                                    durIn: c.logoAnim == .pop ? 0.5 : 0.75, durOut: leave.1, depth: .front, pieces: []))
        }
        let textLead = start + lead + (logo != nil ? 0.2 : 0)
        if !c.name.isEmpty {
            out += textLayers(name, frame: frame, x: Float(nameC.x), y: Float(nameC.y), start: textLead, end: end,
                              animIn: c.textAnim, animOut: leave.0, durIn: 0.6, durOut: leave.1, depth: .front,
                              maxWidth: maxText)
        }
        if hasTag {
            // Slightly see-through, like secondary text.
            out += textLayers(tag, frame: frame, x: Float(tagC.x), y: Float(tagC.y), start: textLead + 0.15, end: end,
                              animIn: c.textAnim, animOut: leave.0, durIn: 0.6, durOut: leave.1, depth: .front,
                              maxWidth: maxText, opacity: 0.8)
        }
        return out
    }

    /// A title as layers: its text cut into letters (so staggered animations can move them) and,
    /// when it has one, its background box as a layer of its own that moves as a whole.
    static func textLayers(_ t: Title, frame: CGSize, x: Float, y: Float, start: Double, end: Double,
                           animIn: TextAnim, animOut: TextAnim, durIn: Double, durOut: Double,
                           depth: LayerDepth, maxWidth: CGFloat? = nil, opacity: Double = 1) -> [OverlayLayer] {
        let short = min(frame.width, frame.height)
        let width = maxWidth ?? frame.width * 0.9
        var out: [OverlayLayer] = []
        let staggered = animIn.isStaggered || animOut.isStaggered
        let splitBox = staggered && t.background != .none
        if splitBox, let box = picture(t, shortSide: short, maxWidth: width, drawText: false) {
            out.append(OverlayLayer(rgba: box.data, width: UInt32(box.width), height: UInt32(box.height),
                                    x: x, y: y, size: Float(CGFloat(box.height) / frame.height),
                                    start: start, end: end, animIn: animIn.wholeEquivalent, animOut: animOut.wholeEquivalent,
                                    durIn: durIn, durOut: durOut, depth: depth, pieces: []))
        }
        guard let pic = picture(t, shortSide: short, maxWidth: width, drawBox: !splitBox) else { return out }
        let data = opacity < 1 ? Data(pic.data.map { UInt8(Double($0) * opacity) }) : pic.data
        out.append(OverlayLayer(rgba: data, width: UInt32(pic.width), height: UInt32(pic.height),
                                x: x, y: y, size: Float(CGFloat(pic.height) / frame.height),
                                start: start, end: end, animIn: animIn, animOut: animOut,
                                durIn: durIn, durOut: durOut, depth: depth,
                                pieces: staggered ? pieces(t, shortSide: short, maxWidth: width, picture: (pic.width, pic.height)) : []))
        return out
    }

    /// Cuts a title's picture into letters, tiling it without overlaps: each letter's piece runs
    /// to halfway between it and its neighbours, and each line's to halfway between lines, so
    /// shadows and strokes go with the nearest letter and nothing is drawn twice.
    static func pieces(_ t: Title, shortSide: CGFloat, maxWidth: CGFloat, picture size: (Int, Int)) -> [OverlayPiece] {
        let m = metrics(t, shortSide: shortSide, maxWidth: maxWidth)
        let storage = NSTextStorage(attributedString: NSAttributedString(string: t.text, attributes: m.attrs))
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: m.textW, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        manager.ensureLayout(for: container)
        let origin = CGPoint(x: m.margin + m.padX, y: m.margin + m.padY)
        let (w, h) = (CGFloat(size.0), CGFloat(size.1))

        // Lines, top to bottom.
        var lines: [(rect: CGRect, glyphs: NSRange)] = []
        manager.enumerateLineFragments(forGlyphRange: manager.glyphRange(for: container)) { rect, _, _, glyphs, _ in
            lines.append((rect, glyphs))
        }
        struct Letter { var rect: CGRect; var letter: UInt32; var word: UInt32; var line: Int }
        var letters: [Letter] = []
        var letterIndex: UInt32 = 0, wordIndex: UInt32 = 0, inWord = false
        let text = t.text as NSString
        text.enumerateSubstrings(in: NSRange(location: 0, length: text.length), options: .byComposedCharacterSequences) { sub, range, _, _ in
            guard let sub else { return }
            if sub.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if inWord { wordIndex += 1 }
                inWord = false
                return
            }
            inWord = true
            let glyphs = manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            guard glyphs.length > 0 else { return }
            let r = manager.boundingRect(forGlyphRange: glyphs, in: container)
            let line = lines.firstIndex { NSLocationInRange(glyphs.location, $0.glyphs) } ?? 0
            letters.append(Letter(rect: r.offsetBy(dx: origin.x, dy: origin.y), letter: letterIndex, word: wordIndex, line: line))
            letterIndex += 1
        }
        guard !letters.isEmpty else { return [] }
        // Words restart per line too, so a word never spans lines.
        var out: [OverlayPiece] = []
        let usedLines = Array(Set(letters.map(\.line))).sorted()
        for (li, line) in usedLines.enumerated() {
            let top: CGFloat = li == 0 ? 0 : origin.y + lines[line].rect.minY
            let bottom: CGFloat = li == usedLines.count - 1 ? h : origin.y + lines[usedLines[li + 1]].rect.minY
            let row = letters.filter { $0.line == line }.sorted { $0.rect.midX < $1.rect.midX }
            for (k, l) in row.enumerated() {
                let left: CGFloat = k == 0 ? 0 : (row[k - 1].rect.maxX + l.rect.minX) / 2
                let right: CGFloat = k == row.count - 1 ? w : (l.rect.maxX + row[k + 1].rect.minX) / 2
                guard right > left, bottom > top else { continue }
                out.append(OverlayPiece(x: Float(left / w), y: Float(top / h), w: Float((right - left) / w), h: Float((bottom - top) / h),
                                        letter: l.letter, word: l.word, line: UInt32(li)))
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
        para.alignment = t.align == .left ? .left : t.align == .right ? .right : .center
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
    public static func box(_ t: Title, frame: CGSize, maxWidth: CGFloat? = nil) -> CGSize {
        guard frame.width > 0, frame.height > 0 else { return .zero }
        let m = metrics(t, shortSide: min(frame.width, frame.height), maxWidth: maxWidth ?? frame.width * 0.9)
        return CGSize(width: (m.textW + 2 * m.padX) / frame.width, height: (m.textH + 2 * m.padY) / frame.height)
    }

    /// A title drawn at its final pixel size, trimmed to its box (plus room for shadow).
    static func picture(_ t: Title, shortSide: CGFloat, maxWidth: CGFloat, drawBox: Bool = true,
                        drawText: Bool = true) -> (data: Data, width: Int, height: Int)? {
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
            if t.background != .none && drawBox {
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
            if !drawText {
                NSGraphicsContext.restoreGraphicsState()
                return true
            }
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
