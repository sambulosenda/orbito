import Foundation

/// A brand kit: an app's name, logo, colours and font, saved once for every project and applied
/// to a video in one step: its titles, cards, captions, callouts, taps, a face cam's ring and the
/// background. Applying sets ordinary settings; nothing stays linked to the kit.
public struct BrandKit: Equatable, Sendable, Codable {
    public var name = ""
    public var logo: URL? = nil
    /// The background and the cards: this, falling to a deep shade of it.
    public var primary = Rgb(r: 0.36, g: 0.42, b: 0.98)
    /// What points things out (callouts, taps, highlighted caption words, a face cam's ring);
    /// nil: the primary.
    public var accent: Rgb? = nil
    /// The family words are set in (as a title's `font`).
    public var font = "SF Pro"
    /// The logo small in a corner for the whole video.
    public var logoInCorner = false

    public init() {}

    public var accentColor: Rgb { accent ?? primary }

    /// Nothing set yet.
    public var isEmpty: Bool { self == BrandKit() }

    /// The background's two colours: the primary at the top, a deep shade of it below (as the
    /// built-in gradients fall), so white words read on it.
    public var gradient: (top: Rgb, bottom: Rgb) {
        let p = primary
        return (p, Rgb(r: p.r * 0.24, g: p.g * 0.22, b: p.b * 0.28))
    }

    /// The words of the logo in the corner, by which applying again finds it.
    public static let cornerLogoText = "Brand logo"

    /// The logo in the corner: top right, small, for the whole video, over everything.
    func cornerLogo(_ logo: URL, length: Double) -> Title {
        var t = Title()
        t.text = Self.cornerLogoText
        t.image = logo
        t.size = 0.07
        (t.x, t.y) = (0.93, 0.09)
        t.depth = .front
        (t.start, t.duration) = (0, max(0.5, length))
        (t.animIn, t.animOut) = (.fade, .fade)
        t.shadow = false
        return t
    }
}

/// What a brand kit changes in a project.
public struct BrandedSettings: Equatable {
    public var titles: [Title]
    public var cards: CardSettings
    public var callouts: [Callout]
    public var captions: CaptionStyle
    public var style: Style
    public var extraTracks: [DeviceTrack]
    public var background: BackgroundMode
    public var gradient: (top: Rgb, bottom: Rgb)

    public init(titles: [Title], cards: CardSettings, callouts: [Callout], captions: CaptionStyle, style: Style,
                extraTracks: [DeviceTrack], background: BackgroundMode, gradient: (top: Rgb, bottom: Rgb)) {
        (self.titles, self.cards, self.callouts, self.captions, self.style) = (titles, cards, callouts, captions, style)
        (self.extraTracks, self.background, self.gradient) = (extraTracks, background, gradient)
    }

    public static func == (a: BrandedSettings, b: BrandedSettings) -> Bool {
        a.titles == b.titles && a.cards == b.cards && a.callouts == b.callouts && a.captions == b.captions
            && a.style == b.style && a.extraTracks == b.extraTracks && a.background == b.background
            && a.gradient.top == b.gradient.top && a.gradient.bottom == b.gradient.bottom
    }
}

extension BrandKit {
    /// `s` in this brand, for a video `length` seconds long:
    /// - words (titles, cards, captions) in its font; a gradient title falls to the accent;
    /// - the cards on its colours, with its logo, and its name where they have none;
    /// - callouts, taps, highlighted caption words, a face cam's ring and the device's glow in the accent;
    /// - the background its gradient, unless it's a picture or a video someone chose;
    /// - its logo in the corner, if it wants one (replacing one an earlier apply put there).
    /// With the `frame` (pixels), a title lined up on its left or right keeps that edge where it
    /// was as the font's width changes, so a headline beside the device doesn't grow into it.
    public func apply(to s: BrandedSettings, length: Double, frame: CGSize? = nil) -> BrandedSettings {
        var s = s
        let accent = accentColor
        s.titles = s.titles.filter { !($0.isPicture && $0.text == Self.cornerLogoText) }.map { old in
            guard !old.isPicture else { return old }
            var t = old
            t.font = font
            if t.gradient { t.color2 = accent }
            if let frame, t.align != .center, t.font != old.font {
                let grow = Float(TitleRenderer.box(t, frame: frame).width - TitleRenderer.box(old, frame: frame).width) / 2
                t.x += t.align == .left ? grow : -grow
            }
            return t
        }
        if logoInCorner, let logo { s.titles.append(cornerLogo(logo, length: length)) }

        s.cards.font = font
        s.cards.colors = gradient
        if let logo { s.cards.logo = logo }
        if s.cards.name.trimmingCharacters(in: .whitespaces).isEmpty { s.cards.name = name }

        s.captions.font = font
        s.captions.highlightColor = accent
        for i in s.callouts.indices { s.callouts[i].color = accent }
        s.style.rippleColor = accent
        s.style.rippleAutoColor = false
        s.style.glowColor = accent
        for i in s.extraTracks.indices where s.extraTracks[i].isFaceCam { s.extraTracks[i].face?.ring = accent }

        if s.background != .image && s.background != .video {
            s.background = .gradient
            s.gradient = gradient
        }
        return s
    }
}
