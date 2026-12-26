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
    /// `lines`: a box hugging each line on its own, the social-caption look.
    case none, pill, box, lines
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
    public var italic = false
    /// Extra space between letters, as a fraction of the font size (0: the font's own, a touch tight).
    public var tracking: Float = 0
    /// Line height as a multiple of the font's.
    public var lineHeight: Float = 0.95
    /// Fills the letters with a top-to-bottom gradient, from `color` to `color2`.
    public var gradient = false
    public var color2 = Rgb(r: 0.62, g: 0.72, b: 1)
    /// The outline's width, as a fraction of the font size.
    public var strokeWidth: Float = 0.14
    public var shadowColor = Rgb(r: 0, g: 0, b: 0)
    /// The shadow's darkness and blur, as multiples of the usual.
    public var shadowStrength: Float = 1
    public var shadowBlur: Float = 1
    /// How far the shadow falls beyond the usual, as fractions of the font size (y down).
    public var shadowX: Float = 0
    public var shadowY: Float = 0
    /// A clockwise turn about the title's centre, degrees.
    public var rotation: Float = 0
    /// A picture (a logo, a sticker, a screenshot) shown in place of the text. Its `size` is then
    /// the picture's height as a fraction of the frame's shorter side; the text settings are kept
    /// but not drawn.
    public var image: URL? = nil
    /// The text gradient's direction, degrees as in CSS: 180 runs top to bottom, 90 left to right.
    public var gradientAngle: Float = 180
    /// Shows the words in capitals (the text itself keeps its own case).
    public var uppercase = false
    /// The background's opacity, 0 (clear) to 1.
    public var backgroundOpacity: Float = 1
    /// A box's (or each line's) corner radius, as a fraction of the font size; a pill is always round.
    public var backgroundCorner: Float = 0.28
    /// A border drawn just inside the background, as a fraction of the font size (0: none).
    public var backgroundBorder: Float = 0
    public var backgroundBorderColor = Rgb(r: 1, g: 1, b: 1)
    /// Fills the background with a gradient from `backgroundColor` to `backgroundColor2`.
    public var backgroundGradient = false
    public var backgroundColor2 = Rgb(r: 0.42, g: 0.3, b: 0.95)
    /// The background gradient's direction, degrees as in CSS.
    public var backgroundGradientAngle: Float = 90

    public init() {}

    /// The words as drawn.
    public var shownText: String { uppercase ? text.uppercased() : text }

    /// A background with none of the newer options, drawn exactly as before they existed.
    public var plainBackground: Bool {
        (background == .pill || background == .box) && backgroundOpacity >= 1 && backgroundBorder == 0 && !backgroundGradient
    }

    /// A picture layer rather than words.
    public var isPicture: Bool { image != nil }

    /// A new picture layer showing `url`, its longer side 40% of the frame's shorter side.
    public static func picture(_ url: URL) -> Title {
        var t = Title()
        t.image = url
        t.text = ""
        t.y = 0.5
        let aspect = TitleRenderer.pictureAspect(url) ?? 1
        t.size = Float(0.4 / max(1, aspect))
        t.animIn = .fade
        return t
    }

    private enum CodingKeys: String, CodingKey {
        case id, text, font, weight, size, color, background, backgroundColor, stroke, strokeColor, shadow,
             x, y, depth, start, duration, animIn, animOut, align,
             italic, tracking, lineHeight, gradient, color2, strokeWidth, shadowColor, shadowStrength, shadowBlur,
             shadowX, shadowY, rotation, image, gradientAngle, uppercase, backgroundOpacity, backgroundCorner,
             backgroundBorder, backgroundBorderColor, backgroundGradient, backgroundColor2, backgroundGradientAngle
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
        italic = try c.decodeIfPresent(Bool.self, forKey: .italic) ?? base.italic
        gradient = try c.decodeIfPresent(Bool.self, forKey: .gradient) ?? base.gradient
        color2 = try c.decodeIfPresent(Rgb.self, forKey: .color2) ?? base.color2
        shadowColor = try c.decodeIfPresent(Rgb.self, forKey: .shadowColor) ?? base.shadowColor
        tracking = try c.decodeIfPresent(Float.self, forKey: .tracking) ?? base.tracking
        lineHeight = try c.decodeIfPresent(Float.self, forKey: .lineHeight) ?? base.lineHeight
        strokeWidth = try c.decodeIfPresent(Float.self, forKey: .strokeWidth) ?? base.strokeWidth
        shadowStrength = try c.decodeIfPresent(Float.self, forKey: .shadowStrength) ?? base.shadowStrength
        shadowBlur = try c.decodeIfPresent(Float.self, forKey: .shadowBlur) ?? base.shadowBlur
        shadowX = try c.decodeIfPresent(Float.self, forKey: .shadowX) ?? base.shadowX
        shadowY = try c.decodeIfPresent(Float.self, forKey: .shadowY) ?? base.shadowY
        rotation = try c.decodeIfPresent(Float.self, forKey: .rotation) ?? base.rotation
        image = try c.decodeIfPresent(URL.self, forKey: .image)
        gradientAngle = try c.decodeIfPresent(Float.self, forKey: .gradientAngle) ?? base.gradientAngle
        uppercase = try c.decodeIfPresent(Bool.self, forKey: .uppercase) ?? base.uppercase
        backgroundOpacity = try c.decodeIfPresent(Float.self, forKey: .backgroundOpacity) ?? base.backgroundOpacity
        backgroundCorner = try c.decodeIfPresent(Float.self, forKey: .backgroundCorner) ?? base.backgroundCorner
        backgroundBorder = try c.decodeIfPresent(Float.self, forKey: .backgroundBorder) ?? base.backgroundBorder
        backgroundBorderColor = try c.decodeIfPresent(Rgb.self, forKey: .backgroundBorderColor) ?? base.backgroundBorderColor
        backgroundGradient = try c.decodeIfPresent(Bool.self, forKey: .backgroundGradient) ?? base.backgroundGradient
        backgroundColor2 = try c.decodeIfPresent(Rgb.self, forKey: .backgroundColor2) ?? base.backgroundColor2
        backgroundGradientAngle = try c.decodeIfPresent(Float.self, forKey: .backgroundGradientAngle) ?? base.backgroundGradientAngle
        clampNumbers()
    }

    /// Keeps the numbers that size the title's picture to what the inspector can set (and puts
    /// back the default for one that isn't a number). A project file or a pasted style can come
    /// from anywhere; a bad value mustn't make the picture huge or crash the app.
    /// A picture's height, as a fraction of the frame's shorter side: from a small badge to
    /// one that fills a wide frame edge to edge.
    public static let pictureSizes: ClosedRange<Float> = 0.02...2

    public mutating func clampNumbers() {
        let base = Title()
        func bound(_ v: Float, _ range: ClosedRange<Float>, _ fallback: Float) -> Float {
            v.isFinite ? min(range.upperBound, max(range.lowerBound, v)) : fallback
        }
        size = bound(size, isPicture ? Self.pictureSizes : 0.005...1, base.size)
        tracking = bound(tracking, -0.1...0.5, base.tracking)
        lineHeight = bound(lineHeight, 0.6...1.8, base.lineHeight)
        strokeWidth = bound(strokeWidth, 0.02...0.3, base.strokeWidth)
        shadowStrength = bound(shadowStrength, 0...2.2, base.shadowStrength)
        shadowBlur = bound(shadowBlur, 0...3, base.shadowBlur)
        shadowX = bound(shadowX, -0.3...0.3, base.shadowX)
        shadowY = bound(shadowY, -0.3...0.3, base.shadowY)
        rotation = bound(rotation, -180...180, base.rotation)
        gradientAngle = bound(gradientAngle, -360...360, base.gradientAngle)
        backgroundOpacity = bound(backgroundOpacity, 0...1, base.backgroundOpacity)
        backgroundCorner = bound(backgroundCorner, 0...1, base.backgroundCorner)
        backgroundBorder = bound(backgroundBorder, 0...0.2, base.backgroundBorder)
        backgroundGradientAngle = bound(backgroundGradientAngle, -360...360, base.backgroundGradientAngle)
    }
}

/// The two cards: the intro before the video, the outro after it.
public enum CardKind: String, CaseIterable, Sendable, Codable {
    case intro, outro

    public var title: String { self == .intro ? "Intro Card" : "Outro Card" }
}

/// What a card shows.
public enum CardStyle: String, CaseIterable, Sendable, Codable {
    /// The app's name and a line under it, with its logo.
    case title
    /// A heading and up to four lines, each ticked in turn: what the app does.
    case features
    /// A big number counting up to its value, and what it counts ("10×", "faster exports").
    case stat
    /// The logo and name, a button-like pill with what to do next, and a web address.
    case endCard

    public var name: String {
        switch self {
        case .title: return "Title"
        case .features: return "Feature List"
        case .stat: return "Stat"
        case .endCard: return "End Card"
        }
    }
}

/// What's behind a card: its own colours, or the scene's background (moving, when it moves),
/// the device kept out of the frame while the card is up.
public enum CardBackground: String, CaseIterable, Sendable, Codable {
    /// The cards' own gradient; the scene's background with the device out of the frame; or (the
    /// outro) the app itself: the device stays, eased low, the card's words above it.
    case colours, scene, product

    public var name: String {
        switch self {
        case .colours: return "Colours"
        case .scene: return "Scene"
        case .product: return "The App"
        }
    }
}

/// Intro and outro cards: a full-frame background with an optional logo, a name and a line under
/// it. The intro plays before the video and the outro after it, so neither hides any of the
/// recording (see `CardTiming`).
public struct CardSettings: Equatable, @unchecked Sendable, Codable {
    public var intro = false
    public var outro = false
    /// Empty until the user types it, so a forgotten placeholder never ends up in an export.
    public var name = ""
    public var tagline = ""
    /// The outro's own name; empty: the intro's.
    public var outroName = ""
    /// The outro's line under the name: what to do next ("Download on the App Store").
    public var outroTagline = ""
    public var logo: URL? = nil
    /// The intro's length.
    public var duration: Double = 2.5
    /// The outro's length, from when it starts to arrive to the end of the video.
    public var outroDuration: Double = 3
    /// nil: the background palette.
    public var colors: (top: Rgb, bottom: Rgb)? = nil
    public var layout: CardLayout = .logoTop
    /// How the name and tagline arrive.
    public var textAnim: TextAnim = .rise
    /// How the logo arrives.
    public var logoAnim: TextAnim = .pop
    /// What each card shows (see `CardStyle`).
    public var introStyle: CardStyle = .title
    public var outroStyle: CardStyle = .title
    /// What's behind the cards.
    public var background: CardBackground = .colours
    /// A feature list's lines (four at most are shown).
    public var features: [String] = []
    /// A stat card's number, as it reads ("10×", "2,500+", "99.9%"), and what it counts.
    public var statValue = ""
    public var statLabel = ""
    /// An end card's web address, under its call to action.
    public var url = ""
    /// An end card's line over its button, on the outro (the video's headline, say): the name,
    /// this line, then what to do next on the button.
    public var outroLine = ""
    /// The family their words are set in (as a title's `font`).
    public var font = "SF Pro"
    /// Their words' size, times the usual.
    public var textScale: Float = 1
    public static let textScales: ClosedRange<Float> = 0.7...1.6

    public init() {}

    /// A card's words' size from its usual `base`: times `textScale`, and larger in a tall frame,
    /// where a size measured on the frame's narrow side reads small.
    func textSize(_ base: Float, _ frame: CGSize) -> Float {
        base * min(max(textScale, Self.textScales.lowerBound), Self.textScales.upperBound) * (frame.height > frame.width * 1.2 ? 1.2 : 1)
    }

    /// A title for a card's words, in the cards' font.
    func words() -> Title {
        var t = Title()
        t.font = font
        return t
    }

    public func style(_ kind: CardKind) -> CardStyle { kind == .intro ? introStyle : outroStyle }

    /// A feature list's lines, blank ones left out, four at most.
    public var featureLines: [String] {
        Array(features.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.prefix(4))
    }

    /// Lengths the cards can have (seconds).
    public static let lengths: ClosedRange<Double> = 1.5...6

    public static func == (a: CardSettings, b: CardSettings) -> Bool {
        a.intro == b.intro && a.outro == b.outro && a.name == b.name && a.tagline == b.tagline
            && a.outroName == b.outroName && a.outroTagline == b.outroTagline && a.logo == b.logo
            && a.duration == b.duration && a.outroDuration == b.outroDuration
            && a.colors?.top == b.colors?.top && a.colors?.bottom == b.colors?.bottom
            && a.layout == b.layout && a.textAnim == b.textAnim && a.logoAnim == b.logoAnim
            && a.introStyle == b.introStyle && a.outroStyle == b.outroStyle && a.background == b.background
            && a.features == b.features && a.statValue == b.statValue && a.statLabel == b.statLabel && a.url == b.url
            && a.outroLine == b.outroLine
            && a.font == b.font && a.textScale == b.textScale
    }

    private enum CodingKeys: String, CodingKey {
        case intro, outro, name, tagline, outroName, outroTagline, logo, duration, outroDuration, top, bottom, layout, textAnim, logoAnim
        case introStyle, outroStyle, background, features, statValue, statLabel, url, outroLine, font, textScale
    }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        intro = try c.decode(Bool.self, forKey: .intro)
        outro = try c.decode(Bool.self, forKey: .outro)
        name = try c.decode(String.self, forKey: .name)
        tagline = try c.decode(String.self, forKey: .tagline)
        outroName = try c.decodeIfPresent(String.self, forKey: .outroName) ?? ""
        logo = try c.decodeIfPresent(URL.self, forKey: .logo)
        duration = try c.decode(Double.self, forKey: .duration)
        // Before the outro had its own words, it showed the intro's tagline, for as long as the intro.
        outroTagline = try c.decodeIfPresent(String.self, forKey: .outroTagline) ?? tagline
        outroDuration = try c.decodeIfPresent(Double.self, forKey: .outroDuration) ?? duration
        if let top = try c.decodeIfPresent(Rgb.self, forKey: .top), let bottom = try c.decodeIfPresent(Rgb.self, forKey: .bottom) {
            colors = (top, bottom)
        }
        layout = try c.decodeIfPresent(CardLayout.self, forKey: .layout) ?? .logoTop
        textAnim = try c.decodeIfPresent(TextAnim.self, forKey: .textAnim) ?? .rise
        logoAnim = try c.decodeIfPresent(TextAnim.self, forKey: .logoAnim) ?? .pop
        introStyle = try c.decodeIfPresent(CardStyle.self, forKey: .introStyle) ?? .title
        outroStyle = try c.decodeIfPresent(CardStyle.self, forKey: .outroStyle) ?? .title
        background = try c.decodeIfPresent(CardBackground.self, forKey: .background) ?? .colours
        features = try c.decodeIfPresent([String].self, forKey: .features) ?? []
        statValue = try c.decodeIfPresent(String.self, forKey: .statValue) ?? ""
        statLabel = try c.decodeIfPresent(String.self, forKey: .statLabel) ?? ""
        url = try c.decodeIfPresent(String.self, forKey: .url) ?? ""
        outroLine = try c.decodeIfPresent(String.self, forKey: .outroLine) ?? ""
        font = try c.decodeIfPresent(String.self, forKey: .font) ?? "SF Pro"
        textScale = try c.decodeIfPresent(Float.self, forKey: .textScale) ?? 1
    }

    public func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: CodingKeys.self)
        try c.encode(intro, forKey: .intro)
        try c.encode(outro, forKey: .outro)
        try c.encode(name, forKey: .name)
        try c.encode(tagline, forKey: .tagline)
        try c.encode(outroName, forKey: .outroName)
        try c.encode(outroTagline, forKey: .outroTagline)
        try c.encodeIfPresent(logo, forKey: .logo)
        try c.encode(duration, forKey: .duration)
        try c.encode(outroDuration, forKey: .outroDuration)
        try c.encodeIfPresent(colors?.top, forKey: .top)
        try c.encodeIfPresent(colors?.bottom, forKey: .bottom)
        try c.encode(layout, forKey: .layout)
        try c.encode(textAnim, forKey: .textAnim)
        try c.encode(logoAnim, forKey: .logoAnim)
        if introStyle != .title { try c.encode(introStyle, forKey: .introStyle) }
        if outroStyle != .title { try c.encode(outroStyle, forKey: .outroStyle) }
        if background != .colours { try c.encode(background, forKey: .background) }
        if !features.isEmpty { try c.encode(features, forKey: .features) }
        if !statValue.isEmpty { try c.encode(statValue, forKey: .statValue) }
        if !statLabel.isEmpty { try c.encode(statLabel, forKey: .statLabel) }
        if !url.isEmpty { try c.encode(url, forKey: .url) }
        if !outroLine.isEmpty { try c.encode(outroLine, forKey: .outroLine) }
        if font != "SF Pro" { try c.encode(font, forKey: .font) }
        if textScale != 1 { try c.encode(textScale, forKey: .textScale) }
    }

    private static func blank(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// The name the outro shows.
    public var outroHeadline: String { Self.blank(outroName) ? name : outroName }

    /// The words a card shows: its name and the line under it.
    public func words(_ kind: CardKind) -> (name: String, line: String) {
        kind == .intro ? (name, tagline) : (outroHeadline, outroTagline)
    }

    /// Switched on and with something to show. A card with no name and no logo would be a blank
    /// background, so it isn't played, exported or shown on the timeline until it has one.
    public func shows(_ kind: CardKind) -> Bool {
        guard kind == .intro ? intro : outro else { return false }
        let w = words(kind)
        switch style(kind) {
        case .title: return logo != nil && layout != .textOnly || !Self.blank(w.name) || !Self.blank(w.line)
        case .features: return !featureLines.isEmpty
        case .stat: return !Self.blank(statValue)
        case .endCard: return logo != nil || !Self.blank(w.name) || !Self.blank(w.line)
        }
    }

    /// Whether `kind` shows the scene's own background (and keeps the device out of it).
    /// The card hides the device while it's up: on the scene's background, and an intro "over the
    /// app" too (the device makes its entrance as the video starts).
    public func onScene(_ kind: CardKind) -> Bool {
        (background == .scene || background == .product && kind == .intro) && shows(kind)
    }

    /// The outro over the app: as it arrives the device eases low and a little nearer and holds
    /// there on the recording's last frame, under the card's words. A device move from the outro's
    /// start to the end, in video seconds; nil for any other ending.
    /// `deviceSide`: where the device rests across the frame (`Style.deviceX`); beside it in a
    /// wide frame the words take the free side and the device stays where it is.
    /// `device`: where its body stands at the outro's end without the drop, and how far a device
    /// height's drop moves it (0..1 of `frame`, from `productStanding`): it drops at least far enough that its top clears the card's words
    /// (a wide window drops a little and its top stays up under the line and button).
    /// `onDesk`: the device stands on a desk, which it can't drop through, and which the phones'
    /// stands stay on. There it's the camera that rises, by as much: the desk goes low with all
    /// that's on it.
    public func productEnding(timing: CardTiming, tall: Bool, deviceSide: Float = 0, onDesk: Bool = false,
                              device: (top: Float, height: Float)? = nil, frame: CGSize? = nil) -> CameraShot? {
        guard background == .product, shows(.outro), timing.outro > 0 else { return nil }
        guard tall || abs(deviceSide) < 0.05 else { return nil }
        var s = CameraShot(kind: .keyframes, start: timing.outroStart - timing.lead, duration: max(0.5, timing.total - timing.outroStart))
        s.target = onDesk ? .camera : .device
        let rest = CameraKeyframe(at: 0)
        var low = CameraKeyframe(at: min(1, 0.9 / s.duration))
        // An end card's line, at its size in a tall frame, reaches further down, and further
        // on two lines: the device makes room for it.
        low.panY = tall ? Self.productDrop.tall + endLineDrop : Self.productDrop.wide
        // (A camera going in would grow the picture about its own middle, up under the words.)
        low.zoom = onDesk ? 1 : 1.08
        if let device, device.height > 0.01, let frame,
           let bottom = TitleRenderer.card(self, .outro, colors: (Rgb(r: 0, g: 0, b: 0), Rgb(r: 0, g: 0, b: 0)), frame: frame,
                                  start: timing.outroStart, end: timing.total, entering: true, deviceSide: deviceSide)
               .map({ $0.y + $0.size / 2 }).max() {
            // Its top, dropped by panY device heights and grown about its middle, under the words
            // with a gap; never so far that the device is mostly gone.
            let need = (bottom + Self.productGap - device.top) / device.height + (low.zoom - 1) / 2
            low.panY = max(low.panY, min(Self.productMostDrop, need))
        }
        if onDesk { low.panY = -low.panY }
        var held = low
        held.at = 1
        s.keys = [rest, low, held]
        return s
    }

    /// How far the device drops under an outro over the app, in device heights.
    public static let productDrop: (tall: Float, wide: Float) = (0.34, 0.3)
    /// The gap between an end card's words and the device's top under them (0..1 of the frame),
    /// and the furthest the device drops for it (device heights).
    static let productGap: Float = 0.04, productMostDrop: Float = 0.75

    /// Where the device stands under the outro, for `productEnding`'s `device`: its top as it'd be
    /// without a drop, and how far a device height's drop moves it (0..1 of the frame). Measured
    /// with the ending itself at two drops (`top`: the device's top in the frame at the end with
    /// that ending on), as a laptop's body reaches past the lid a drop is counted in.
    public func productStanding(timing: CardTiming, tall: Bool, deviceSide: Float = 0, onDesk: Bool = false,
                                top: (CameraShot) -> Float?) -> (top: Float, height: Float)? {
        guard let shot = productEnding(timing: timing, tall: tall, deviceSide: deviceSide, onDesk: onDesk) else { return nil }
        func at(_ drop: Float) -> Float? {
            var s = shot
            for i in s.keys.indices where i > 0 { s.keys[i].panY = onDesk ? -drop : drop }
            return top(s)
        }
        guard let none = at(0), let half = at(0.5), half - none > 0.005 else { return nil }
        let height = (half - none) / 0.5
        // productEnding counts its zoom as growing the device about its middle: measured with it on.
        return (none + height * (shot.keys[1].zoom - 1) / 2, height)
    }

    /// The top and height of the device's body (0..1 of the frame) from one time of the engine's
    /// `deviceOutlines` (16 numbers: the screen's corners, then the body's); nil while hidden.
    public static func bodyExtent(_ n: [Float]) -> (top: Float, height: Float)? {
        guard n.count >= 16 else { return nil }
        let ys = (0..<4).map { n[8 + $0 * 2 + 1] }
        guard ys.allSatisfy(\.isFinite), let top = ys.min(), let bottom = ys.max(), bottom - top > 0.01 else { return nil }
        return (top, bottom - top)
    }

    /// An end card's line (`outroLine`, on the outro), at its size in `frame`. In a tall frame
    /// it's what the video says last, and reads from a phone held at arm's length: a third
    /// larger there, on two lines when one won't hold it at that size (rather than made small
    /// to fit the frame's narrow side).
    func endLine(_ kind: CardKind, frame: CGSize) -> Title {
        var line = words()
        line.text = kind == .outro ? outroLine.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        line.weight = .semibold
        line.shadow = false
        let tall = frame.height > frame.width * 1.2
        line.size = textSize(tall ? 0.066 : 0.05, frame)
        if tall, !line.text.isEmpty, TitleRenderer.box(line, frame: frame, maxWidth: .greatestFiniteMagnitude).width > 0.85,
           let two = Review.wrapped(line) {
            line = two
        }
        return line
    }

    /// How much further the device drops under an end card with a line, in a tall frame (see
    /// `endLine`), in device heights.
    var endLineDrop: Float {
        guard style(.outro) == .endCard else { return 0 }
        let line = endLine(.outro, frame: CGSize(width: 1080, height: 1920)).text
        return line.isEmpty ? 0 : line.contains("\n") ? 0.11 : 0.03
    }

    public func isOn(_ kind: CardKind) -> Bool { kind == .intro ? intro : outro }
    public func length(_ kind: CardKind) -> Double { kind == .intro ? duration : outroDuration }

    public func timing(content: Double) -> CardTiming {
        CardTiming(content: content, intro: shows(.intro) ? duration : 0, outro: shows(.outro) ? outroDuration : 0)
    }

    /// How long the motion preset waits: it starts as the intro card leaves.
    public var motionDelay: Float { Float(timing(content: 1).lead) }
}

/// Where the cards sit in the output, in output seconds. The intro plays first and the video
/// starts as it leaves, so its exit dissolves into the video's first moment; the outro arrives
/// over the video's last moment and then holds. Nothing of the recording is covered for longer
/// than those dissolves.
public struct CardTiming: Equatable, Sendable {
    /// How much of the intro's exit plays over the start of the video.
    public static let introOverlap = 0.5
    /// How much of the outro's entrance plays over the end of the video.
    public static let outroOverlap = 0.6

    /// The video's length (the trim).
    public let content: Double
    /// The intro's length; 0 without one.
    public let intro: Double
    /// The outro's length; 0 without one.
    public let outro: Double

    public init(content: Double, intro: Double = 0, outro: Double = 0) {
        self.content = max(0, content)
        self.intro = max(0, intro)
        self.outro = max(0, outro)
    }

    /// Where the video starts.
    public var lead: Double { intro > 0 ? max(0, intro - Self.introOverlap) : 0 }
    /// How much of the outro plays over the video.
    var outroIn: Double { outro > 0 ? min(Self.outroOverlap, content / 2, outro) : 0 }
    /// How long the output runs on after the video ends.
    public var tail: Double { outro > 0 ? outro - outroIn : 0 }
    /// The whole output.
    public var total: Double { lead + content + tail }
    /// Where the video ends.
    public var contentEnd: Double { lead + content }
    /// Where the outro starts to arrive.
    public var outroStart: Double { contentEnd - outroIn }
    public var hasCards: Bool { intro > 0 || outro > 0 }

    /// When the main device is in the frame (output seconds): a card on the scene's own background
    /// keeps it out while it's up, from the first frame until the video starts as the intro
    /// leaves, and once the video has ended under the outro. `end` is when it leaves anyway (a
    /// device track taking over), nil for never.
    public static func deviceShown(cards: CardSettings, timing: CardTiming, end: Double?) -> (start: Double?, end: Double?) {
        let start = cards.onScene(.intro) ? timing.lead : nil
        let cardEnd = cards.onScene(.outro) ? timing.contentEnd : nil
        return (start, [end, cardEnd].compactMap { $0 }.min())
    }

    /// How long the devices of a scene on a desk stay after the video, each on its last frame: as
    /// long as an outro over the app holds the main one. Gone, a phone would leave its stand behind.
    public func deskHold(cards: CardSettings, onDesk: Bool) -> Double {
        onDesk && cards.background == .product && cards.shows(.outro) ? tail : 0
    }

    /// A moment where the card stands complete: the intro just before it starts to leave, the
    /// outro's last frame.
    public func holdTime(_ kind: CardKind) -> Double {
        kind == .intro ? max(0, min(lead - 0.05, 1.6)) : max(outroStart, total - 1.0 / 60)
    }
}

public extension Array where Element == OverlayLayer {
    /// Layers timed from the video's start (captions), moved to where the video plays in the
    /// output and kept inside it, so none shows over a card.
    func placed(in timing: CardTiming) -> [OverlayLayer] {
        guard timing.hasCards else { return self }
        return compactMap { layer in
            var l = layer
            l.start += timing.lead
            l.end = Swift.min(l.end + timing.lead, timing.contentEnd)
            return l.end > l.start ? l : nil
        }
    }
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
    /// `frame` is the output size in pixels. Titles are timed from the video's start, which the
    /// intro card moves `timing.lead` seconds into the output; the cards come last, so they
    /// cover the titles under them.
    public static func layers(titles: [Title], cards: CardSettings, frame: CGSize, timing: CardTiming,
                              palette: (Rgb, Rgb)?) -> [OverlayLayer] {
        titleLayers(titles, frame: frame, lead: timing.lead) + cardLayers(cards, frame: frame, timing: timing, palette: palette)
    }

    /// Titles alone, `lead` seconds into the output (where the video starts).
    public static func titleLayers(_ titles: [Title], frame: CGSize, lead: Double) -> [OverlayLayer] {
        var out: [OverlayLayer] = []
        for t in titles {
            if t.isPicture {
                out += pictureLayers(t, frame: frame, start: lead + t.start, end: lead + t.start + t.duration)
                continue
            }
            guard !t.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            out += textLayers(t, frame: frame, x: t.x, y: t.y, start: lead + t.start, end: lead + t.start + t.duration,
                              animIn: t.animIn, animOut: t.animOut, durIn: 0.6, durOut: 0.45, depth: t.depth)
        }
        return out
    }

    /// The cards alone, at the times `timing` gives them.
    /// `desk`: the desk the scene is on, which hides the background: a card over it has its words on
    /// the desk's wall.
    public static func cardLayers(_ cards: CardSettings, frame: CGSize, timing: CardTiming, palette: (Rgb, Rgb)?,
                                  deviceSide: Float = 0, desk: Stage = .none) -> [OverlayLayer] {
        var out: [OverlayLayer] = []
        let wall = cards.background == .colours ? nil : desk.wall.map { ($0, $0) }
        let colors = wall ?? cards.colors ?? palette ?? (Rgb(r: 0.36, g: 0.42, b: 0.98), Rgb(r: 0.09, g: 0.07, b: 0.25))
        if timing.intro > 0 {
            out += card(cards, .intro, colors: colors, frame: frame, start: 0, end: timing.intro, entering: false)
        }
        if timing.outro > 0 {
            out += card(cards, .outro, colors: colors, frame: frame, start: timing.outroStart, end: timing.total, entering: true,
                        deviceSide: deviceSide)
        }
        return out
    }

    /// An intro is on screen from the first frame and leaves; an outro arrives and stays.
    /// The logo and text are arranged by `c.layout`: logo above the text, beside it (text
    /// aligned to the logo), or text alone.
    static func card(_ c: CardSettings, _ kind: CardKind, colors: (Rgb, Rgb), frame: CGSize, start: Double, end: Double,
                     entering: Bool, deviceSide: Float = 0) -> [OverlayLayer] {
        var layers = cardLayout(c, kind, colors: colors, frame: frame, start: start, end: end, entering: entering)
        guard c.background == .product, kind == .outro, !layers.isEmpty else { return layers }
        let tall = frame.height > frame.width * 1.2
        let half = { (l: OverlayLayer) -> Float in l.size * Float(l.width) / Float(max(1, l.height)) * Float(frame.height / frame.width) / 2 }
        var dx: Float = 0, dy: Float
        if !tall, abs(deviceSide) >= 0.05 {
            // Beside the device in a wide frame: the words take the free side, 8% in from the
            // frame's edge, in its middle; the device stays where it is. Wider than that side
            // (about a third of the frame with the device moved aside by 0.15), they're made
            // smaller, so a button doesn't run into the device.
            var left = layers.map { $0.x - half($0) }.min() ?? 0.5, right = layers.map { $0.x + half($0) }.max() ?? 0.5
            let room = 0.32 + max(0, abs(deviceSide) - 0.15)
            if right - left > room {
                let k = room / (right - left)
                let cx = (left + right) / 2, cy = Float(0.5)
                layers = layers.map { l in
                    var l = l
                    (l.x, l.y, l.size) = (cx + (l.x - cx) * k, cy + (l.y - cy) * k, l.size * k)
                    return l
                }
                (left, right) = (cx - (cx - left) * k, cx + (right - cx) * k)
            }
            let top = layers.map { $0.y - $0.size / 2 }.min() ?? 0.5, bottom = layers.map { $0.y + $0.size / 2 }.max() ?? 0.5
            dx = deviceSide > 0 ? 0.08 - left : 0.92 - right
            dy = 0.5 - (top + bottom) / 2
        } else {
            // Over the app: the words go to the top of the frame (below a tall frame's top band,
            // where Reels and TikTok draw), the device easing low under them (`productEnding`).
            let top = layers.map { $0.y - $0.size / 2 }.min() ?? 0.5
            dy = (tall ? Float(Review.socialBands.top) + 0.03 : 0.08) - top
        }
        return layers.map { l in
            var l = l
            (l.x, l.y) = (l.x + dx, l.y + dy)
            return l
        }
    }

    static func cardLayout(_ c: CardSettings, _ kind: CardKind, colors: (Rgb, Rgb), frame: CGSize, start: Double, end: Double,
                           entering: Bool) -> [OverlayLayer] {
        var out: [OverlayLayer] = []
        let words = c.words(kind)
        let fadeIn: (TextAnim, Double) = entering ? (.fade, CardTiming.outroOverlap) : (.none, 0)
        let leave: (TextAnim, Double) = entering ? (.none, 0) : (.fade, CardTiming.introOverlap)
        let aspect = frame.width / frame.height
        // Background: a vertical gradient picture stretched to the frame (on the scene's own
        // background, none: the scene shows through).
        let bgH = 128, bgW = max(1, Int((CGFloat(bgH) * aspect).rounded()))
        if c.background == .colours, let bg = gradientPicture(width: bgW, height: bgH, top: colors.0, bottom: colors.1) {
            out.append(OverlayLayer(rgba: bg, width: UInt32(bgW), height: UInt32(bgH), x: 0.5, y: 0.5, size: 1.0,
                                    start: start, end: end, animIn: fadeIn.0, animOut: leave.0,
                                    durIn: fadeIn.1, durOut: leave.1, depth: .front, pieces: [], rotationDeg: 0))
        }
        let dark = luminance(colors.0) * 0.5 + luminance(colors.1) * 0.5 < 0.55
        let ink = dark ? Rgb(r: 1, g: 1, b: 1) : Rgb(r: 0.07, g: 0.07, b: 0.09)
        let lead = entering ? 0.25 : 0.1
        switch c.style(kind) {
        case .title: break
        case .features:
            return out + featureContent(c, kind, ink: ink, frame: frame, start: start + lead, end: end, leave: leave)
        case .stat:
            return out + statContent(c, ink: ink, frame: frame, start: start + lead, end: end, leave: leave)
        case .endCard:
            return out + endContent(c, kind, ink: ink, dark: dark, frame: frame, start: start + lead, end: end, leave: leave)
        }
        let hasTag = !words.line.trimmingCharacters(in: .whitespaces).isEmpty
        let hasName = !words.name.trimmingCharacters(in: .whitespaces).isEmpty
        // An outro over the app is a lockup: the logo the height of the name, beside it on one
        // row, the line under them (a tall stack would reach down onto the device).
        let lockup = kind == .outro && c.background == .product && c.layout != .textOnly && c.logo != nil && hasName
        let beside = !lockup && (c.layout == .logoLeft || c.layout == .logoRight)
        let logoSide = Int(frame.height * (beside ? 0.15 : 0.17))
        var logo = c.layout == .textOnly ? nil : c.logo.flatMap { logoPicture($0, side: logoSide) }

        var name = c.words()
        name.text = words.name
        name.size = c.textSize(beside ? 0.075 : 0.085, frame)
        name.color = ink
        name.shadow = false
        var tag = c.words()
        tag.text = words.line
        tag.size = c.textSize(beside ? 0.038 : 0.042, frame)
        tag.weight = .medium
        tag.color = ink
        tag.shadow = false
        let maxText = frame.width * (beside ? 0.55 : 0.85)
        let nameBox = !hasName ? CGSize.zero : box(name, frame: frame, maxWidth: maxText)
        let tagBox = hasTag ? box(tag, frame: frame, maxWidth: maxText) : .zero

        // Text block: name over tagline. Centres in frame fractions.
        let gap: CGFloat = 0.012
        let textH = nameBox.height + (hasTag ? gap + tagBox.height : 0)
        var nameC = CGPoint(x: 0.5, y: 0.5), tagC = CGPoint(x: 0.5, y: 0.5), logoC = CGPoint(x: 0.5, y: 0.5)
        if lockup { logo = c.logo.flatMap { logoPicture($0, side: max(8, Int(nameBox.height * frame.height * 1.05))) } }
        if lockup, let logo {
            let logoW = CGFloat(logo.width) / frame.width, logoH = CGFloat(logo.height) / frame.height
            let spacing: CGFloat = 0.018 * frame.height / frame.width
            let rowW = logoW + spacing + nameBox.width, rowH = max(logoH, nameBox.height)
            let left = 0.5 - rowW / 2
            let rowY = 0.5 - (rowH + (hasTag ? gap + tagBox.height : 0)) / 2 + rowH / 2
            logoC = CGPoint(x: left + logoW / 2, y: rowY)
            nameC = CGPoint(x: left + logoW + spacing + nameBox.width / 2, y: rowY)
            tagC = CGPoint(x: 0.5, y: rowY + rowH / 2 + gap + tagBox.height / 2)
        } else if let logo, beside {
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
                                    durIn: c.logoAnim == .pop ? 0.5 : 0.75, durOut: leave.1, depth: .front, pieces: [], rotationDeg: 0))
        }
        let textLead = start + lead + (logo != nil ? 0.2 : 0)
        if hasName {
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

    /// A feature list: the card's name as a heading, then its lines, each with a tick, arriving
    /// in turn, in one column centred in the frame.
    static func featureContent(_ c: CardSettings, _ kind: CardKind, ink: Rgb, frame: CGSize, start: Double, end: Double,
                               leave: (TextAnim, Double)) -> [OverlayLayer] {
        var out: [OverlayLayer] = []
        let lines = c.featureLines
        let heading = c.words(kind).name.trimmingCharacters(in: .whitespacesAndNewlines)
        var head = c.words()
        head.text = heading
        head.size = c.textSize(0.09, frame)
        head.color = ink
        head.shadow = false
        var item = c.words()
        item.size = c.textSize(0.052, frame)
        item.weight = .semibold
        item.color = ink
        item.shadow = false
        item.align = .left
        let maxText = frame.width * 0.7
        let headBox = heading.isEmpty ? .zero : box(head, frame: frame, maxWidth: maxText)
        let boxes = lines.map { line -> CGSize in
            var t = item
            t.text = line
            return box(t, frame: frame, maxWidth: maxText)
        }
        let rowH = (boxes.map(\.height).max() ?? 0) * 1.55
        let tickH = (boxes.map(\.height).max() ?? 0) * 0.78
        let tickW = tickH * frame.height / frame.width
        let gapX: CGFloat = 0.014
        let blockW = tickW + gapX + (boxes.map(\.width).max() ?? 0)
        let total = headBox.height + (heading.isEmpty ? 0 : 0.045) + rowH * CGFloat(lines.count)
        var y = 0.5 - total / 2
        if !heading.isEmpty {
            out += textLayers(head, frame: frame, x: 0.5, y: Float(y + headBox.height / 2), start: start, end: end,
                              animIn: c.textAnim, animOut: leave.0, durIn: 0.6, durOut: leave.1, depth: .front, maxWidth: maxText)
            y += headBox.height + 0.045
        }
        let left = 0.5 - blockW / 2
        let tick = tickPicture(side: max(8, Int(tickH * frame.height)))
        for (i, line) in lines.enumerated() {
            let at = start + (heading.isEmpty ? 0.1 : 0.45) + Double(i) * 0.32
            let rowY = y + rowH * CGFloat(i) + rowH / 2
            if let tick {
                out.append(OverlayLayer(rgba: tick.data, width: UInt32(tick.side), height: UInt32(tick.side),
                                        x: Float(left + tickW / 2), y: Float(rowY), size: Float(tickH),
                                        start: at, end: end, animIn: .pop, animOut: leave.0, durIn: 0.45, durOut: leave.1,
                                        depth: .front, pieces: [], rotationDeg: 0))
            }
            var t = item
            t.text = line
            out += textLayers(t, frame: frame, x: Float(left + tickW + gapX + boxes[i].width / 2), y: Float(rowY),
                              start: at + 0.08, end: end, animIn: .rise, animOut: leave.0, durIn: 0.5, durOut: leave.1,
                              depth: .front, maxWidth: maxText)
        }
        return out
    }

    /// A tick in a green disc, `side` pixels, premultiplied RGBA.
    static func tickPicture(side: Int) -> (data: Data, side: Int)? {
        var data = Data(count: side * side * 4)
        let ok = data.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            let s = CGFloat(side)
            ctx.setFillColor(CGColor(srgbRed: 0.2, green: 0.78, blue: 0.35, alpha: 1))
            ctx.fillEllipse(in: CGRect(x: 0, y: 0, width: s, height: s))
            ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            ctx.setLineWidth(s * 0.11)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            // y up in the context.
            ctx.move(to: CGPoint(x: s * 0.28, y: s * 0.52))
            ctx.addLine(to: CGPoint(x: s * 0.44, y: s * 0.36))
            ctx.addLine(to: CGPoint(x: s * 0.73, y: s * 0.66))
            ctx.strokePath()
            return true
        }
        return ok ? (data, side) : nil
    }

    /// A stat: its number counting up to its value (eased, so it slows as it lands), and what it
    /// counts under it; the logo above when there is one.
    static func statContent(_ c: CardSettings, ink: Rgb, frame: CGSize, start: Double, end: Double,
                            leave: (TextAnim, Double)) -> [OverlayLayer] {
        var out: [OverlayLayer] = []
        var number = c.words()
        number.size = c.textSize(0.17, frame)
        number.weight = .heavy
        number.color = ink
        number.shadow = false
        var label = c.words()
        label.text = c.statLabel
        label.size = c.textSize(0.045, frame)
        label.weight = .medium
        label.color = ink
        label.shadow = false
        let maxText = frame.width * 0.85
        number.text = c.statValue
        let numBox = box(number, frame: frame, maxWidth: maxText)
        let hasLabel = !c.statLabel.trimmingCharacters(in: .whitespaces).isEmpty
        let labelBox = hasLabel ? box(label, frame: frame, maxWidth: maxText) : .zero
        let total = numBox.height + (hasLabel ? 0.01 + labelBox.height : 0)
        let numY = 0.5 - total / 2 + numBox.height / 2
        // Counting up: a picture for each step, each up until the next, the last held.
        let steps = StatCount(c.statValue).frames(count: 14)
        let count = 1.0
        for (k, text) in steps.enumerated() {
            var t = number
            t.text = text
            let last = k == steps.count - 1
            let from = start + count * (1 - pow(1 - Double(k) / Double(steps.count), 1.0 / 3))
            let to = last ? end : start + count * (1 - pow(1 - Double(k + 1) / Double(steps.count), 1.0 / 3))
            guard to > from else { continue }
            out += textLayers(t, frame: frame, x: 0.5, y: Float(numY), start: from, end: to,
                              animIn: k == 0 ? .fade : .none, animOut: last ? leave.0 : .none,
                              durIn: k == 0 ? 0.15 : 0, durOut: last ? leave.1 : 0, depth: .front, maxWidth: maxText)
        }
        if hasLabel {
            out += textLayers(label, frame: frame, x: 0.5, y: Float(numY + numBox.height / 2 + 0.01 + labelBox.height / 2),
                              start: start + 0.5, end: end, animIn: c.textAnim, animOut: leave.0, durIn: 0.6, durOut: leave.1,
                              depth: .front, maxWidth: maxText, opacity: 0.85)
        }
        return out
    }

    /// An end card: the logo, the name, on the outro a line (`outroLine`), what to do next on a
    /// button-like pill, and a web address under it, arriving in turn. Over the app the logo is
    /// the name's height, beside it (a tall stack would reach down onto the device).
    static func endContent(_ c: CardSettings, _ kind: CardKind, ink: Rgb, dark: Bool, frame: CGSize, start: Double, end: Double,
                           leave: (TextAnim, Double)) -> [OverlayLayer] {
        var out: [OverlayLayer] = []
        let words = c.words(kind)
        var name = c.words()
        name.text = words.name
        name.size = c.textSize(0.1, frame)
        name.color = ink
        name.shadow = false
        var line = c.endLine(kind, frame: frame)
        line.color = ink
        var pill = c.words()
        pill.text = words.line.trimmingCharacters(in: .whitespaces).isEmpty ? "Download on the App Store" : words.line
        pill.size = c.textSize(0.046, frame)
        pill.weight = .semibold
        // The button inverts the card: dark on a light card, light on a dark one.
        pill.color = dark ? Rgb(r: 0.07, g: 0.07, b: 0.09) : Rgb(r: 1, g: 1, b: 1)
        pill.background = .pill
        pill.backgroundColor = dark ? Rgb(r: 1, g: 1, b: 1) : Rgb(r: 0.07, g: 0.07, b: 0.09)
        pill.shadow = false
        var url = c.words()
        url.text = c.url
        url.size = c.textSize(0.036, frame)
        url.weight = .medium
        url.color = ink
        url.shadow = false
        let maxText = frame.width * 0.85
        // The line and the button on one line each, smaller if need be (a button in two lines
        // reads as a box of text, and a tall frame's stack grows down onto the device).
        for i in [0, 1] {
            let w = box(i == 0 ? line : pill, frame: frame, maxWidth: .greatestFiniteMagnitude).width
            if w > 0.85 { if i == 0 { line.size *= Float(0.85 / w) } else { pill.size *= Float(0.85 / w) } }
        }
        let hasName = !words.name.trimmingCharacters(in: .whitespaces).isEmpty
        let hasLine = !line.text.isEmpty
        let hasURL = !c.url.trimmingCharacters(in: .whitespaces).isEmpty
        var nameBox = hasName ? box(name, frame: frame, maxWidth: maxText) : .zero
        let lockup = kind == .outro && c.background == .product && hasName && c.logo != nil
        if lockup {
            // The logo beside the name, the two within the line's width on one line: a long name
            // at a larger text size ran off both edges of a tall frame. Smaller until they fit.
            let spacing: CGFloat = 0.018 * frame.height / frame.width
            for _ in 0..<4 {
                let one = box(name, frame: frame, maxWidth: .greatestFiniteMagnitude)
                let total = one.height * frame.height * 1.05 / frame.width + spacing + one.width
                guard total > 0.85 else { break }
                name.size *= Float(0.85 / total)
                nameBox = box(name, frame: frame, maxWidth: maxText)
            }
        }
        let logo = c.logo.flatMap { logoPicture($0, side: lockup ? max(8, Int(nameBox.height * frame.height * 1.05)) : Int(frame.height * 0.18)) }
        let logoW = logo.map { CGFloat($0.width) / frame.width } ?? 0
        let logoH = logo.map { CGFloat($0.height) / frame.height } ?? 0
        let lineBox = hasLine ? box(line, frame: frame, maxWidth: maxText) : .zero
        let pillBox = box(pill, frame: frame, maxWidth: maxText)
        let urlBox = hasURL ? box(url, frame: frame, maxWidth: maxText) : .zero
        let nameRow = lockup ? max(logoH, nameBox.height) : nameBox.height
        let parts: [CGFloat] = [lockup ? 0 : logoH, nameRow, lineBox.height, pillBox.height, urlBox.height]
        let gaps: CGFloat = 0.022 * CGFloat(parts.filter { $0 > 0 }.count - 1)
        var y = 0.5 - (parts.reduce(0, +) + gaps) / 2
        var at = start
        func addLogo(x: CGFloat, y: CGFloat) {
            guard let logo else { return }
            out.append(OverlayLayer(rgba: logo.data, width: UInt32(logo.width), height: UInt32(logo.height),
                                    x: Float(x), y: Float(y), size: Float(logoH), start: at, end: end,
                                    animIn: c.logoAnim.wholeEquivalent, animOut: leave.0, durIn: 0.5, durOut: leave.1,
                                    depth: .front, pieces: [], rotationDeg: 0))
            at += 0.2
        }
        if !lockup, logo != nil {
            addLogo(x: 0.5, y: y + logoH / 2)
            y += logoH + 0.022
        }
        if hasName {
            var nameX: CGFloat = 0.5
            if lockup {
                let spacing: CGFloat = 0.018 * frame.height / frame.width
                let left = 0.5 - (logoW + spacing + nameBox.width) / 2
                addLogo(x: left + logoW / 2, y: y + nameRow / 2)
                nameX = left + logoW + spacing + nameBox.width / 2
            }
            out += textLayers(name, frame: frame, x: Float(nameX), y: Float(y + nameRow / 2), start: at, end: end,
                              animIn: c.textAnim, animOut: leave.0, durIn: 0.6, durOut: leave.1, depth: .front, maxWidth: maxText)
            y += nameRow + 0.022
            at += 0.25
        }
        if hasLine {
            out += textLayers(line, frame: frame, x: 0.5, y: Float(y + lineBox.height / 2), start: at, end: end,
                              animIn: c.textAnim, animOut: leave.0, durIn: 0.6, durOut: leave.1, depth: .front, maxWidth: maxText)
            y += lineBox.height + 0.022
            at += 0.2
        }
        out += textLayers(pill, frame: frame, x: 0.5, y: Float(y + pillBox.height / 2), start: at, end: end,
                          animIn: .pop, animOut: leave.0, durIn: 0.5, durOut: leave.1, depth: .front, maxWidth: maxText)
        y += pillBox.height + 0.022
        if hasURL {
            out += textLayers(url, frame: frame, x: 0.5, y: Float(y + urlBox.height / 2), start: at + 0.2, end: end,
                              animIn: .fade, animOut: leave.0, durIn: 0.5, durOut: leave.1, depth: .front,
                              maxWidth: maxText, opacity: 0.7)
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
                                    durIn: durIn, durOut: durOut, depth: depth, pieces: [], rotationDeg: t.rotation))
        }
        guard let pic = picture(t, shortSide: short, maxWidth: width, drawBox: !splitBox) else { return out }
        let data = opacity < 1 ? Data(pic.data.map { UInt8(Double($0) * opacity) }) : pic.data
        out.append(OverlayLayer(rgba: data, width: UInt32(pic.width), height: UInt32(pic.height),
                                x: x, y: y, size: Float(CGFloat(pic.height) / frame.height),
                                start: start, end: end, animIn: animIn, animOut: animOut,
                                durIn: durIn, durOut: durOut, depth: depth,
                                pieces: staggered ? pieces(t, shortSide: short, maxWidth: width, picture: (pic.width, pic.height)) : [],
                                rotationDeg: t.rotation))
        return out
    }

    /// Cuts a title's picture into letters, tiling it without overlaps: each letter's piece runs
    /// to halfway between it and its neighbours, and each line's to halfway between lines, so
    /// shadows and strokes go with the nearest letter and nothing is drawn twice.
    static func pieces(_ t: Title, shortSide: CGFloat, maxWidth: CGFloat, picture size: (Int, Int)) -> [OverlayPiece] {
        let m = metrics(t, shortSide: shortSide, maxWidth: maxWidth)
        let storage = NSTextStorage(attributedString: NSAttributedString(string: t.shownText, attributes: m.attrs))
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
        let text = t.shownText as NSString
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

    public static func font(_ family: String, size: CGFloat, weight: TitleWeight, italic: Bool) -> NSFont {
        let upright = font(family, size: size, weight: weight)
        guard italic else { return upright }
        let slanted = NSFontManager.shared.convert(upright, toHaveTrait: .italicFontMask)
        if slanted.fontDescriptor.symbolicTraits.contains(.italic) { return slanted }
        let d = upright.fontDescriptor.withSymbolicTraits(upright.fontDescriptor.symbolicTraits.union(.italic))
        return NSFont(descriptor: d, size: size) ?? upright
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
        para.lineHeightMultiple = CGFloat(t.lineHeight)
        let attrs: [NSAttributedString.Key: Any] = [.font: font(t.font, size: px, weight: t.weight, italic: t.italic),
                                                    .foregroundColor: nsColor(t.color), .paragraphStyle: para,
                                                    .kern: px * (-0.01 + CGFloat(t.tracking))]
        let bounds = NSAttributedString(string: t.shownText, attributes: attrs)
            .boundingRect(with: CGSize(width: maxWidth, height: .greatestFiniteMagnitude),
                          options: [.usesLineFragmentOrigin, .usesFontLeading])
        let padX: CGFloat = t.background == .none ? px * 0.08 : t.background == .lines ? px * lineBoxPad.x : px * 0.55
        let padY: CGFloat = t.background == .none ? px * 0.08 : t.background == .lines ? px * lineBoxPad.y : px * 0.28
        // Room around the box for what spills out of it: the shadow, and a wide outline.
        let shadowRoom = t.shadow ? px * (0.3 * CGFloat(max(1, t.shadowBlur)) + CGFloat(max(abs(t.shadowX), abs(t.shadowY)))) : 2
        let strokeRoom = t.stroke ? px * CGFloat(t.strokeWidth) * 0.5 : 0
        return (px, attrs, ceil(bounds.width), ceil(bounds.height), padX, padY, shadowRoom + strokeRoom)
    }

    /// The title's visible box (text plus background, without shadow room) as fractions of the frame.
    /// Same layout as the rendered title, whose centre is (`t.x`, `t.y`).
    public static func box(_ t: Title, frame: CGSize, maxWidth: CGFloat? = nil) -> CGSize {
        guard frame.width > 0, frame.height > 0 else { return .zero }
        if t.isPicture {
            let short = min(frame.width, frame.height)
            let h = CGFloat(t.size) * short
            // A picture that can't be read still has a box, so it can be found and replaced.
            let w = h * CGFloat(t.image.flatMap(pictureAspect) ?? 1)
            return CGSize(width: w / frame.width, height: h / frame.height)
        }
        let m = metrics(t, shortSide: min(frame.width, frame.height), maxWidth: maxWidth ?? frame.width * 0.9)
        return CGSize(width: (m.textW + 2 * m.padX) / frame.width, height: (m.textH + 2 * m.padY) / frame.height)
    }

    /// A title drawn at its final pixel size, trimmed to its box (plus room for shadow).
    static func picture(_ t: Title, shortSide: CGFloat, maxWidth: CGFloat, drawBox: Bool = true,
                        drawText: Bool = true) -> (data: Data, width: Int, height: Int)? {
        let m = metrics(t, shortSide: shortSide, maxWidth: maxWidth)
        let px = m.px, textW = m.textW, textH = m.textH, padX = m.padX, padY = m.padY, margin = m.margin
        var attrs = m.attrs
        // Checked before converting: Int() of an infinite or enormous size traps. Nothing on
        // screen needs more than a few frames' worth of picture.
        let width = textW + 2 * (padX + margin), height = textH + 2 * (padY + margin)
        let largest = min(16384, max(256, shortSide * 6))
        guard width.isFinite, height.isFinite, width >= 1, height >= 1, width < largest, height < largest else { return nil }
        let w = Int(width), h = Int(height)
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
            let textRect = CGRect(x: margin + padX, y: margin + padY, width: textW, height: textH)
            if t.background != .none && drawBox {
                if t.plainBackground {
                    // The original drawing, kept as it was so titles made before the newer options look the same.
                    let radius = t.background == .pill ? box.height / 2 : px * CGFloat(t.backgroundCorner)
                    let path = NSBezierPath(roundedRect: box, xRadius: min(radius, box.height / 2), yRadius: min(radius, box.height / 2))
                    if t.shadow { shadow(t, px: px, alpha: 0.3, blur: 0.25, drop: 0.06).set() }
                    nsColor(t.backgroundColor).setFill()
                    path.fill()
                    NSShadow().set()
                } else {
                    drawBackground(t, ctx: ctx, path: backgroundPath(t, box: box, textRect: textRect, px: px, attrs: attrs), px: px)
                }
            } else if t.shadow {
                attrs[.shadow] = shadow(t, px: px, alpha: 0.45, blur: 0.12, drop: 0.03)
            }
            if !drawText {
                NSGraphicsContext.restoreGraphicsState()
                return true
            }
            if t.stroke {
                var strokeAttrs = attrs
                strokeAttrs[.strokeColor] = nsColor(t.strokeColor)
                strokeAttrs[.strokeWidth] = Double(t.strokeWidth) * 100 // percent of the font size, positive: stroke only
                NSAttributedString(string: t.shownText, attributes: strokeAttrs)
                    .draw(with: textRect, options: [.usesLineFragmentOrigin, .usesFontLeading])
                attrs[.shadow] = nil
            }
            if t.gradient {
                // The letters as a mask for the gradient, the shadow cast by the result.
                let cast = attrs[.shadow] as? NSShadow
                attrs[.shadow] = nil
                ctx.saveGState()
                cast?.set()
                ctx.beginTransparencyLayer(auxiliaryInfo: nil)
                NSAttributedString(string: t.shownText, attributes: attrs)
                    .draw(with: textRect, options: [.usesLineFragmentOrigin, .usesFontLeading])
                ctx.setBlendMode(.sourceIn)
                if let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                      colors: [nsColor(t.color).cgColor, nsColor(t.color2).cgColor] as CFArray,
                                      locations: [0, 1]) {
                    let (from, to) = gradientEnds(textRect, angle: t.gradientAngle)
                    ctx.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                }
                ctx.endTransparencyLayer()
                ctx.restoreGState()
            } else {
                NSAttributedString(string: t.shownText, attributes: attrs)
                    .draw(with: textRect, options: [.usesLineFragmentOrigin, .usesFontLeading])
            }
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
        return ok ? (data, w, h) : nil
    }

    /// A title drawn on its own (transparent around it), as for a frame whose shorter side is
    /// `shortSide` pixels: for preset thumbnails.
    public static func image(_ t: Title, shortSide: CGFloat = 540, maxWidth: CGFloat = 480) -> CGImage? {
        guard let pic = picture(t, shortSide: shortSide, maxWidth: maxWidth),
              let provider = CGDataProvider(data: pic.data as CFData) else { return nil }
        return CGImage(width: pic.width, height: pic.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: pic.width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// Where a linear gradient across `rect` starts and ends, for a CSS-style angle (180: top to
    /// bottom, 90: left to right) in a y-down context, reaching the rect's corners.
    static func gradientEnds(_ rect: CGRect, angle: Float) -> (CGPoint, CGPoint) {
        if angle == 180 { return (CGPoint(x: 0, y: rect.minY), CGPoint(x: 0, y: rect.maxY)) } // as drawn before angles
        let a = CGFloat(angle) * .pi / 180
        let dir = CGPoint(x: sin(a), y: -cos(a))
        let half = abs(rect.width / 2 * dir.x) + abs(rect.height / 2 * dir.y)
        return (CGPoint(x: rect.midX - dir.x * half, y: rect.midY - dir.y * half),
                CGPoint(x: rect.midX + dir.x * half, y: rect.midY + dir.y * half))
    }

    /// The background's outline: one rounded box or pill round the text, or (`lines`) a box
    /// hugging each line, merged where they touch.
    static func backgroundPath(_ t: Title, box: CGRect, textRect: CGRect, px: CGFloat,
                               attrs: [NSAttributedString.Key: Any]) -> CGPath {
        func rounded(_ r: CGRect, _ radius: CGFloat) -> CGPath {
            let c = min(radius, r.height / 2, r.width / 2)
            return CGPath(roundedRect: r, cornerWidth: c, cornerHeight: c, transform: nil)
        }
        guard t.background == .lines else {
            return rounded(box, t.background == .pill ? box.height / 2 : px * CGFloat(t.backgroundCorner))
        }
        let rects = lineRects(NSAttributedString(string: t.shownText, attributes: attrs), width: textRect.width)
        guard !rects.isEmpty else { return rounded(box, px * CGFloat(t.backgroundCorner)) }
        let padX = px * lineBoxPad.x, padY = px * lineBoxPad.y
        var path: CGPath?
        for r in rects {
            let one = rounded(r.offsetBy(dx: textRect.minX, dy: textRect.minY).insetBy(dx: -padX, dy: -padY),
                              px * CGFloat(t.backgroundCorner))
            path = path.map { $0.union(one) } ?? one
        }
        return path ?? rounded(box, px * CGFloat(t.backgroundCorner))
    }

    /// The room a `lines` background leaves round each line, as fractions of the font size.
    static let lineBoxPad = CGPoint(x: 0.32, y: 0.1)

    /// Each line's inked extent (trailing spaces left out), y down from the top of the text.
    static func lineRects(_ s: NSAttributedString, width: CGFloat) -> [CGRect] {
        let storage = NSTextStorage(attributedString: s)
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        manager.ensureLayout(for: container)
        let text = s.string as NSString
        var out: [CGRect] = []
        manager.enumerateLineFragments(forGlyphRange: manager.glyphRange(for: container)) { frag, _, _, glyphs, _ in
            var chars = manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
            while chars.length > 0, let u = UnicodeScalar(text.character(at: chars.location + chars.length - 1)),
                  CharacterSet.whitespacesAndNewlines.contains(u) {
                chars.length -= 1
            }
            guard chars.length > 0 else { return }
            let ink = manager.boundingRect(forGlyphRange: manager.glyphRange(forCharacterRange: chars, actualCharacterRange: nil),
                                           in: container)
            out.append(CGRect(x: ink.minX, y: frag.minY, width: ink.width, height: frag.height))
        }
        return out
    }

    /// Fills (solid or gradient, at the background's opacity) and borders the background,
    /// casting the title's shadow from the whole of it.
    static func drawBackground(_ t: Title, ctx: CGContext, path: CGPath, px: CGFloat) {
        let alpha = CGFloat(t.backgroundOpacity)
        ctx.saveGState()
        if t.shadow {
            let sh = shadow(t, px: px, alpha: 0.3, blur: 0.25, drop: 0.06)
            // Shadow offsets are in the bitmap's own space (y up), as NSShadow's are.
            ctx.setShadow(offset: sh.shadowOffset, blur: sh.shadowBlurRadius, color: (sh.shadowColor ?? .black).cgColor)
        }
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        let bounds = path.boundingBoxOfPath
        if alpha > 0 {
            if t.backgroundGradient,
               let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                  colors: [nsColor(t.backgroundColor, alpha: alpha).cgColor,
                                           nsColor(t.backgroundColor2, alpha: alpha).cgColor] as CFArray,
                                  locations: [0, 1]) {
                let (from, to) = gradientEnds(bounds, angle: t.backgroundGradientAngle)
                ctx.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            } else {
                ctx.setFillColor(nsColor(t.backgroundColor, alpha: alpha).cgColor)
                ctx.fill(bounds)
            }
        }
        if t.backgroundBorder > 0 {
            // Twice the width, clipped to the inside: the border sits just inside the edge.
            ctx.addPath(path)
            ctx.setLineWidth(2 * px * CGFloat(t.backgroundBorder))
            ctx.setStrokeColor(nsColor(t.backgroundBorderColor).cgColor)
            ctx.strokePath()
        }
        ctx.restoreGState()
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }

    /// The title's shadow: the usual one for text or for a box (`alpha`, `blur` and `drop` as
    /// fractions of the font size), changed by the title's own shadow settings.
    static func shadow(_ t: Title, px: CGFloat, alpha: CGFloat, blur: CGFloat, drop: CGFloat) -> NSShadow {
        let sh = NSShadow()
        sh.shadowColor = nsColor(t.shadowColor, alpha: min(1, alpha * CGFloat(t.shadowStrength)))
        sh.shadowBlurRadius = px * blur * CGFloat(t.shadowBlur)
        sh.shadowOffset = NSSize(width: px * CGFloat(t.shadowX), height: -px * (drop + CGFloat(t.shadowY)))
        return sh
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

    /// The logo, `side` pixels tall. A square picture with no see-through corners is an app icon
    /// as exported: it gets the icon's rounded corners and a soft shadow. Anything else (a
    /// wordmark, an icon already cut to shape) is drawn as it is, keeping its proportions, and
    /// a wide one is shrunk to fit.
    static func logoPicture(_ url: URL, side: Int) -> (data: Data, width: Int, height: Int)? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil), side > 8, img.width > 0, img.height > 0 else { return nil }
        let aspect = CGFloat(img.width) / CGFloat(img.height)
        let icon = abs(aspect - 1) < 0.08 && !hasClearCorners(img)
        let margin = side / 6
        var drawW = CGFloat(side), drawH = CGFloat(side)
        if !icon {
            // At most 3.5 times as wide as it is tall (a long wordmark gets shorter instead).
            drawW = min(CGFloat(side) * aspect, CGFloat(side) * 3.5)
            drawH = drawW / aspect
        }
        let w = Int(drawW.rounded()) + 2 * margin, h = Int(drawH.rounded()) + 2 * margin
        var data = Data(count: w * h * 4)
        let ok = data.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            let rect = CGRect(x: CGFloat(margin), y: CGFloat(margin), width: drawW, height: drawH)
            ctx.interpolationQuality = .high
            guard icon else {
                ctx.draw(img, in: rect)
                return true
            }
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
            ctx.draw(img, in: rect)
            return true
        }
        return ok ? (data, w, h) : nil
    }

    /// Whether any corner of the picture is see-through (a shape cut out of a square).
    static func hasClearCorners(_ img: CGImage) -> Bool {
        switch img.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return false
        default: break
        }
        let n = 16
        var px = [UInt8](repeating: 0, count: n * n * 4)
        let drawn = px.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: n, height: n))
            return true
        }
        guard drawn else { return false }
        return [(0, 0), (n - 1, 0), (0, n - 1), (n - 1, n - 1)].contains { x, y in px[(y * n + x) * 4 + 3] < 200 }
    }
}

/// A stat's number, as typed ("10×", "2,500+", "$1.2M", "99.9%"): what's before and after it,
/// the number and how it's written (decimals, thousands separators), so it can count up to it.
public struct StatCount: Equatable, Sendable {
    public let prefix: String
    public let value: Double?
    public let decimals: Int
    public let grouped: Bool
    public let suffix: String

    public init(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // The first run of digits (with separators and a point) is the number.
        guard let first = t.firstIndex(where: \.isNumber) else {
            (prefix, value, decimals, grouped, suffix) = (t, nil, 0, false, "")
            return
        }
        var end = first
        while end < t.endIndex, t[end].isNumber || t[end] == "," || t[end] == "." { end = t.index(after: end) }
        var digits = String(t[first..<end])
        while let last = digits.last, last == "," || last == "." { digits.removeLast(); end = t.index(before: end) }
        prefix = String(t[..<first])
        suffix = String(t[end...])
        grouped = digits.contains(",")
        let plain = digits.replacingOccurrences(of: ",", with: "")
        decimals = plain.split(separator: ".", omittingEmptySubsequences: false).dropFirst().first?.count ?? 0
        value = Double(plain)
    }

    /// The number at `fraction` of the way up, written as the value is.
    public func text(at fraction: Double) -> String {
        guard let value else { return prefix }
        let n = value * min(1, max(0, fraction))
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.usesGroupingSeparator = grouped
        f.groupingSeparator = ","
        f.decimalSeparator = "."
        f.minimumFractionDigits = decimals
        f.maximumFractionDigits = decimals
        return prefix + (f.string(from: NSNumber(value: n)) ?? String(n)) + suffix
    }

    /// `count` steps from zero up to the value, the last the value as typed (no number: just it).
    public func frames(count: Int) -> [String] {
        guard value != nil, count > 1 else { return [prefix + suffix].filter { !$0.isEmpty } }
        let out = (0..<count).map { text(at: Double($0) / Double(count - 1)) }
        // Neighbours that read the same (a small number counting) are one step.
        return out.reduce(into: [String]()) { if $0.last != $1 { $0.append($1) } }
    }
}

extension Stage {
    /// The colour of the wall behind a desk, about, in any light; nil without a desk.
    var wall: Rgb? {
        switch self {
        case .none: nil
        case .oak: Rgb(r: 0.82, g: 0.8, b: 0.78)
        case .concrete: Rgb(r: 0.65, g: 0.64, b: 0.63)
        case .loft: Rgb(r: 0.62, g: 0.48, b: 0.36)
        case .walnut: Rgb(r: 0.27, g: 0.15, b: 0.07)
        case .obsidian: Rgb(r: 0.11, g: 0.09, b: 0.07)
        case .midnight: Rgb(r: 0.22, g: 0.15, b: 0.09)
        }
    }
}
