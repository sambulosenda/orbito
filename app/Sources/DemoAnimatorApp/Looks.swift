import AnimatorKit
import SwiftUI

/// A named look: background plus device, shadow and light settings, applied together.
struct Look: Identifiable {
    let name: String
    let summary: String
    let background: BackgroundMode
    /// Colours for solid/gradient looks (sRGB); nil uses the recording's palette.
    let colors: (Rgb, Rgb)?
    let adjust: (inout Style) -> Void
    /// Set for a look you saved.
    var userID: UUID? = nil
    var backgroundImage: URL? = nil
    var id: String { userID?.uuidString ?? name }

    func style(from base: Style) -> Style {
        var s = base
        // Start every look from the same baseline so looks don't stack.
        let d = defaultStyle
        s.cornerRadius = d.cornerRadius
        s.deviceScale = base.deviceScale
        s.shadowSoftness = d.shadowSoftness
        s.shadowOpacity = d.shadowOpacity
        s.lightAngleDeg = d.lightAngleDeg
        s.reflection = d.reflection
        s.flat = d.flat
        s.shadowBelow = d.shadowBelow
        s.shadowDistance = d.shadowDistance
        s.shadowTinted = d.shadowTinted
        s.shadowTint = d.shadowTint
        s.stage = d.stage
        s.lights = d.lights
        s.roomLight = d.roomLight
        s.realShadows = d.realShadows
        adjust(&s)
        return s
    }

    static let all: [Look] = [
        Look(name: "Studio", summary: "Your recording's colours, a soft key light from the upper left.",
             background: .auto, colors: nil, adjust: { _ in }),
        Look(name: "Daylight", summary: "Bright, airy and calm: a pale background with a very soft shadow.",
             background: .solid, colors: (Rgb(r: 0.95, g: 0.95, b: 0.97), Rgb(r: 0.95, g: 0.95, b: 0.97)),
             adjust: { s in s.shadowSoftness = 0.95; s.shadowOpacity = 0.4; s.lightAngleDeg = -10 }),
        Look(name: "Dramatic", summary: "A low, hard light and a deep shadow.",
             background: .gradient, colors: (Rgb(r: 0.16, g: 0.16, b: 0.22), Rgb(r: 0.02, g: 0.02, b: 0.04)),
             adjust: { s in s.shadowSoftness = 0.2; s.shadowOpacity = 1; s.lightAngleDeg = -65 }),
        Look(name: "Floating", summary: "The device hovers over a wide, diffuse shadow.",
             background: .auto, colors: nil,
             adjust: { s in s.shadowSoftness = 1; s.shadowOpacity = 0.55; s.deviceScale = min(s.deviceScale, 0.7) }),
        Look(name: "Mirror", summary: "A dark stage with a glossy floor reflection.",
             background: .gradient, colors: (Rgb(r: 0.17, g: 0.17, b: 0.18), Rgb(r: 0, g: 0, b: 0)),
             adjust: { s in s.reflection = 0.7; s.shadowSoftness = 0.6; s.shadowOpacity = 0.8 }),
        Look(name: "Mockup", summary: "A flat, matte bezel, like a 2D mockup.",
             background: .solid, colors: (Rgb(r: 1, g: 1, b: 1), Rgb(r: 1, g: 1, b: 1)),
             adjust: { s in s.flat = true; s.shadowSoftness = 0.7; s.shadowOpacity = 0.35 }),
        // (Last, so the looks before it keep their places.) The light under the device is its
        // shadow, on the floor and in a pale tint: on black that reads as a glow.
        Look(name: "Stage", summary: "A plain dark studio, a soft light on the floor under the device.",
             background: .gradient, colors: (Rgb(r: 0.07, g: 0.07, b: 0.075), Rgb(r: 0.02, g: 0.02, b: 0.022)),
             adjust: { s in
                 s.shadowBelow = true; s.shadowTinted = true; s.shadowTint = Rgb(r: 0.9, g: 0.92, b: 1)
                 // A pale colour on the floor is drawn as a pool of light, not the device's
                 // footprint. Faint: any stronger and it's a lit floor.
                 s.shadowSoftness = 0.4; s.shadowOpacity = 0.09; s.shadowDistance = 0.65
             }),
    ]
}

extension AppModel {
    func apply(_ look: Look) {
        style = look.style(from: style)
        if let c = look.colors {
            color1 = color(c.0)
            color2 = color(c.1)
        }
        if look.background == .image, let image = look.backgroundImage { backgroundImage = image }
        backgroundMode = look.background
    }

    func isCurrent(_ look: Look) -> Bool {
        guard backgroundMode == look.background, look.style(from: style) == style else { return false }
        guard let c = look.colors else { return true }
        func near(_ a: Rgb, _ b: Rgb) -> Bool { abs(a.r - b.r) + abs(a.g - b.g) + abs(a.b - b.b) < 0.02 }
        return near(rgbColor(color1), c.0) && (look.background == .solid || near(rgbColor(color2), c.1))
    }
}
