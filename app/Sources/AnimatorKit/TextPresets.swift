import AnimatorBindings
import Foundation

/// A title's look without its words, place or timing: what Copy Style carries, and what a text
/// preset is. Fields after `align` are optional so styles copied or saved before they existed
/// still read (a missing one means the default).
public struct TitleStyle: Codable, Equatable, Sendable {
    public var font: String
    public var weight: TitleWeight
    public var size: Float
    public var color: Rgb
    public var background: TitleBackground
    public var backgroundColor: Rgb
    public var stroke: Bool
    public var strokeColor: Rgb
    public var shadow: Bool
    public var depth: LayerDepth
    public var animIn: TextAnim
    public var animOut: TextAnim
    public var align: TitleAlign?
    public var italic: Bool?
    public var tracking: Float?
    public var lineHeight: Float?
    public var gradient: Bool?
    public var color2: Rgb?
    public var strokeWidth: Float?
    public var shadowColor: Rgb?
    public var shadowStrength: Float?
    public var shadowBlur: Float?
    public var shadowX: Float?
    public var shadowY: Float?
    public var gradientAngle: Float?
    public var uppercase: Bool?
    public var backgroundOpacity: Float?
    public var backgroundCorner: Float?
    public var backgroundBorder: Float?
    public var backgroundBorderColor: Rgb?
    public var backgroundGradient: Bool?
    public var backgroundColor2: Rgb?
    public var backgroundGradientAngle: Float?

    public init(_ t: Title) {
        font = t.font; weight = t.weight; size = t.size; color = t.color
        background = t.background; backgroundColor = t.backgroundColor
        stroke = t.stroke; strokeColor = t.strokeColor; shadow = t.shadow
        depth = t.depth; animIn = t.animIn; animOut = t.animOut; align = t.align
        italic = t.italic; tracking = t.tracking; lineHeight = t.lineHeight
        gradient = t.gradient; color2 = t.color2; strokeWidth = t.strokeWidth
        shadowColor = t.shadowColor; shadowStrength = t.shadowStrength; shadowBlur = t.shadowBlur
        shadowX = t.shadowX; shadowY = t.shadowY
        gradientAngle = t.gradientAngle; uppercase = t.uppercase
        backgroundOpacity = t.backgroundOpacity; backgroundCorner = t.backgroundCorner
        backgroundBorder = t.backgroundBorder; backgroundBorderColor = t.backgroundBorderColor
        backgroundGradient = t.backgroundGradient; backgroundColor2 = t.backgroundColor2
        backgroundGradientAngle = t.backgroundGradientAngle
    }

    /// Gives `t` this look. `keepLayer`: leave the title in front, behind or in the scene as it
    /// was (a preset is a look, not a place).
    public func apply(to t: inout Title, keepLayer: Bool = false) {
        t.font = font; t.weight = weight; t.size = size; t.color = color
        t.background = background; t.backgroundColor = backgroundColor
        t.stroke = stroke; t.strokeColor = strokeColor; t.shadow = shadow
        if !keepLayer { t.depth = depth }
        t.animIn = animIn; t.animOut = animOut
        if let align { t.align = align }
        let base = Title()
        t.italic = italic ?? base.italic
        t.tracking = tracking ?? base.tracking
        t.lineHeight = lineHeight ?? base.lineHeight
        t.gradient = gradient ?? base.gradient
        t.color2 = color2 ?? base.color2
        t.strokeWidth = strokeWidth ?? base.strokeWidth
        t.shadowColor = shadowColor ?? base.shadowColor
        t.shadowStrength = shadowStrength ?? base.shadowStrength
        t.shadowBlur = shadowBlur ?? base.shadowBlur
        t.shadowX = shadowX ?? base.shadowX
        t.shadowY = shadowY ?? base.shadowY
        t.gradientAngle = gradientAngle ?? base.gradientAngle
        t.uppercase = uppercase ?? base.uppercase
        t.backgroundOpacity = backgroundOpacity ?? base.backgroundOpacity
        t.backgroundCorner = backgroundCorner ?? base.backgroundCorner
        t.backgroundBorder = backgroundBorder ?? base.backgroundBorder
        t.backgroundBorderColor = backgroundBorderColor ?? base.backgroundBorderColor
        t.backgroundGradient = backgroundGradient ?? base.backgroundGradient
        t.backgroundColor2 = backgroundColor2 ?? base.backgroundColor2
        t.backgroundGradientAngle = backgroundGradientAngle ?? base.backgroundGradientAngle
        t.clampNumbers() // a pasted or saved style can hold anything
    }

    /// The look of `t` and this style are the same (layer aside).
    public func matches(_ t: Title) -> Bool {
        var a = t
        apply(to: &a, keepLayer: true)
        return TitleStyle(a) == TitleStyle(t)
    }
}

/// A named title look: one of Bezelcut's or one you saved.
public struct TextPreset: Codable, Equatable, Identifiable, Sendable {
    public enum Group: String, Codable, CaseIterable, Sendable {
        case titles, labels, captions, yours

        public var name: String {
            switch self {
            case .titles: return "Titles"
            case .labels: return "Labels & Badges"
            case .captions: return "Captions"
            case .yours: return "Yours"
            }
        }
    }

    /// Built-in presets use a fixed id from their name, so agents and projects can name them.
    public var id: String
    public var name: String
    public var group: Group
    /// One line on what it's for.
    public var summary: String
    public var style: TitleStyle

    public init(id: String? = nil, name: String, group: Group, summary: String = "", style: TitleStyle) {
        self.id = id ?? Self.slug(name)
        self.name = name
        self.group = group
        self.summary = summary
        self.style = style
    }

    public static func slug(_ name: String) -> String {
        name.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined()
            .split(separator: "-").joined(separator: "-")
    }

    /// The text a thumbnail shows.
    public var sample: String {
        switch group {
        case .titles: return id == "stat" ? "10×" : id == "kicker" ? "New" : "Ship it"
        case .labels: return id == "lower-third" ? "Sam Lee" : "New"
        case .captions: return "Say it\nlike this"
        case .yours: return "Ship it"
        }
    }
}

public extension TextPreset {
    /// Bezelcut's own presets. The first five are the originals (their names stay, so older
    /// titles still show them); the rest are full looks, animation included.
    static let builtIn: [TextPreset] = {
        func make(_ name: String, _ group: Group, _ summary: String, _ edit: (inout Title) -> Void) -> TextPreset {
            var t = Title()
            edit(&t)
            t.clampNumbers()
            return TextPreset(name: name, group: group, summary: summary, style: TitleStyle(t))
        }
        func hex(_ s: String) -> Rgb { Rgb(hex: s) ?? Rgb(r: 1, g: 1, b: 1) }
        return [
            // The originals.
            make("Headline", .titles, "Bold white words over anything") { $0.weight = .bold; $0.size = 0.075 },
            make("Big Statement", .titles, "One huge line") { $0.weight = .heavy; $0.size = 0.12 },
            make("Subtitle", .titles, "A quiet line under a headline") { $0.weight = .regular; $0.size = 0.045 },
            make("Caption", .captions, "Small words on a dark pill") {
                $0.weight = .semibold; $0.size = 0.035; $0.background = .pill; $0.shadow = false
            },
            make("Label", .labels, "A small dark box") {
                $0.weight = .bold; $0.size = 0.04; $0.background = .box; $0.shadow = false
            },

            // Titles.
            make("Sunset Gradient", .titles, "Warm gradient letters that sharpen in") {
                $0.weight = .heavy; $0.size = 0.085; $0.tracking = -0.02; $0.lineHeight = 0.92
                $0.gradient = true; $0.color = hex("#FFC86B"); $0.color2 = hex("#FF4F8B"); $0.gradientAngle = 135
                $0.shadowStrength = 0.6; $0.animIn = .focus; $0.animOut = .fade
            },
            make("Aurora", .titles, "Cool gradient, revealed left to right") {
                $0.weight = .heavy; $0.size = 0.08; $0.tracking = -0.02; $0.lineHeight = 0.92
                $0.gradient = true; $0.color = hex("#7CF7FF"); $0.color2 = hex("#A78BFF"); $0.gradientAngle = 90
                $0.shadowStrength = 0.6; $0.animIn = .reveal; $0.animOut = .fade
            },
            make("Ink", .titles, "Near-black headline for light backgrounds") {
                $0.weight = .bold; $0.size = 0.075; $0.tracking = -0.02; $0.color = hex("#111114")
                $0.shadow = false; $0.animIn = .rise; $0.animOut = .fade
            },
            make("Editorial", .titles, "Serif lines that stack in") {
                $0.font = "New York"; $0.weight = .regular; $0.size = 0.07; $0.lineHeight = 1.0
                $0.shadowStrength = 0.5; $0.animIn = .stack; $0.animOut = .fade
            },
            make("Stat", .titles, "A number that punches in") {
                $0.weight = .heavy; $0.size = 0.16; $0.tracking = -0.04; $0.lineHeight = 0.9
                $0.animIn = .punch; $0.animOut = .fade
            },
            make("Kicker", .titles, "Small spaced capitals above a headline") {
                $0.weight = .bold; $0.size = 0.03; $0.uppercase = true; $0.tracking = 0.2
                $0.color = hex("#B4C0FF"); $0.shadowStrength = 0.5; $0.animIn = .tracking; $0.animOut = .fade
            },
            make("Neon", .titles, "A glowing outline") {
                $0.font = "SF Pro Rounded"; $0.weight = .heavy; $0.size = 0.075; $0.color = hex("#C9FFF4")
                $0.stroke = true; $0.strokeColor = hex("#00D1B2"); $0.strokeWidth = 0.05
                $0.shadowColor = hex("#00FFD0"); $0.shadowStrength = 2.2; $0.shadowBlur = 3
                $0.animIn = .focus; $0.animOut = .fade
            },

            // Labels and badges.
            make("Smoke Pill", .labels, "See-through dark pill with a fine edge") {
                $0.weight = .semibold; $0.size = 0.042; $0.background = .pill
                $0.backgroundColor = hex("#0E0E12"); $0.backgroundOpacity = 0.55
                $0.backgroundBorder = 0.025; $0.backgroundBorderColor = hex("#5A5A66")
                $0.shadowStrength = 0.7; $0.animIn = .pop; $0.animOut = .fade
            },
            make("Gradient Pill", .labels, "A bright pill that pops in") {
                $0.weight = .bold; $0.size = 0.04; $0.background = .pill
                $0.backgroundGradient = true; $0.backgroundColor = hex("#6C5CFF"); $0.backgroundColor2 = hex("#FF5CA8")
                $0.backgroundGradientAngle = 90; $0.shadowStrength = 0.8; $0.animIn = .pop; $0.animOut = .fade
            },
            make("Outline Badge", .labels, "Just an outline round the words") {
                $0.weight = .semibold; $0.size = 0.036; $0.background = .pill; $0.backgroundOpacity = 0
                $0.backgroundBorder = 0.06; $0.backgroundBorderColor = hex("#FFFFFF")
                $0.shadow = false; $0.animIn = .pop; $0.animOut = .fade
            },
            make("Mono Tag", .labels, "Typed-in capitals in a dark tag") {
                $0.font = "SF Mono"; $0.weight = .semibold; $0.size = 0.03; $0.uppercase = true; $0.tracking = 0.08
                $0.color = hex("#E8E8EE"); $0.background = .box; $0.backgroundColor = hex("#0B0B0E")
                $0.backgroundCorner = 0.2; $0.backgroundBorder = 0.04; $0.backgroundBorderColor = hex("#34343C")
                $0.shadow = false; $0.animIn = .typewriter; $0.animOut = .fade
            },
            make("Sticker", .labels, "A white sticker that bounces on") {
                $0.font = "SF Pro Rounded"; $0.weight = .heavy; $0.size = 0.05; $0.color = hex("#111114")
                $0.background = .box; $0.backgroundColor = hex("#FFFFFF"); $0.backgroundCorner = 0.4
                $0.backgroundBorder = 0.05; $0.backgroundBorderColor = hex("#111114")
                $0.shadowStrength = 0.8; $0.animIn = .bounce; $0.animOut = .fade
            },
            make("Lower Third", .labels, "Left-aligned name strip that slides in") {
                $0.weight = .semibold; $0.size = 0.034; $0.align = .left; $0.background = .box
                $0.backgroundColor = hex("#101014"); $0.backgroundOpacity = 0.78; $0.backgroundCorner = 0.18
                $0.shadow = false; $0.animIn = .slide; $0.animOut = .fade
            },

            // Captions.
            make("Social Caption", .captions, "A white box hugging each line") {
                $0.weight = .semibold; $0.size = 0.045; $0.lineHeight = 1.15; $0.color = hex("#111114")
                $0.background = .lines; $0.backgroundColor = hex("#FFFFFF"); $0.backgroundCorner = 0.3
                $0.shadow = false; $0.animIn = .pop; $0.animOut = .fade
            },
            make("Highlighter", .captions, "Dark words on a yellow marker") {
                $0.weight = .heavy; $0.size = 0.05; $0.lineHeight = 1.1; $0.color = hex("#111114")
                $0.background = .lines; $0.backgroundColor = hex("#FFE24D"); $0.backgroundCorner = 0.12
                $0.shadow = false; $0.animIn = .reveal; $0.animOut = .fade
            },
            make("Bold Caption", .captions, "Big yellow words with a dark edge") {
                $0.weight = .heavy; $0.size = 0.058; $0.color = hex("#FFE24D")
                $0.stroke = true; $0.strokeColor = hex("#000000"); $0.strokeWidth = 0.07
                $0.animIn = .popWords; $0.animOut = .fade
            },
        ]
    }()

    /// A built-in preset by id or name (any case).
    static func named(_ key: String) -> TextPreset? {
        let k = key.lowercased()
        return builtIn.first { $0.id == k || $0.name.lowercased() == k || $0.id == slug(key) }
    }
}
