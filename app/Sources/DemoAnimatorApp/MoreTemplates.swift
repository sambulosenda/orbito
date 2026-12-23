import AnimatorKit
import Foundation

/// The templates made round lights, shadows, hands and a camera of their own.
extension Template {
    static let all = first + lit + directed

    private static func rgb(_ hex: String) -> Rgb { Rgb(hex: hex) ?? Rgb(r: 0, g: 0, b: 0) }

    /// A look lit by hand: `room` is how much of the studio's own light is left.
    private static func lit(_ top: String, _ bottom: String, _ setup: LightSetup, room: Float,
                            _ more: @escaping (inout Style) -> Void = { _ in }) -> Look {
        Look(name: setup.title, summary: setup.help, background: .gradient, colors: (rgb(top), rgb(bottom)), adjust: { s in
            (s.lights, s.roomLight, s.realShadows) = (setup.lights, room, true)
            more(&s)
        })
    }

    private static let lit: [Template] = [
        Template(name: "Blinds", summary: "Afternoon sun through a window blind, falling across the device and the warm wall behind it.",
                 look: "Blinds", motion: .float, wide: .center, headline: false, exit: nil, grain: 0.1,
                 own: lit("#E9D8C0", "#C9AE8C", .blinds, room: 0.55)),
        Template(name: "Palm Shade", summary: "Sun through palm leaves that stir a little, on a coral wall.",
                 look: "Palm", motion: .float, wide: .center, headline: false, exit: nil, grain: 0.08,
                 own: lit("#F4B79C", "#E08E79", .palm, room: 0.6)),
        Template(name: "Morning", summary: "The device on the right in a window's morning light, with a headline on a deep green wall.",
                 look: "Window", motion: .tiltPop, wide: .right, headline: true, exit: nil, grain: 0.08,
                 own: lit("#3E5A4B", "#22362D", .window, room: 0.6)),
        Template(name: "Poolside", summary: "Light off moving water over a clear blue.",
                 look: "Water", motion: .float, wide: .center, headline: false, exit: nil,
                 own: lit("#7CCBDD", "#3E97B8", .water, room: 0.6)),
        Template(name: "Golden Hour", summary: "A low, warm sun from the side, and long shadows on terracotta.",
                 look: "Sunset", motion: .tiltSlide, wide: .center, headline: false, exit: nil, grain: 0.12,
                 own: lit("#A9745C", "#5E3A38", .sunset, room: 0.5) { s in
                     for i in s.lights.indices { s.lights[i].intensity = 0.95 }
                 }),
        Template(name: "Neon", summary: "The device in the dark between a pink lamp and a blue one.",
                 look: "Neon", motion: .float, wide: .center, headline: false, exit: nil, grain: 0.2, bloom: 0.2,
                 own: lit("#1B1626", "#0A0910", .neon, room: 0.3)),
        Template(name: "Clay", summary: "The device in white clay under a tree's shade, on a soft lilac: nothing to look at but the screen.",
                 look: "Branches", motion: .tiltPop, wide: .center, headline: false, exit: nil,
                 own: lit("#CFC6EE", "#A99BD8", .branches, room: 0.65) { s in
                     (s.clay, s.clayColor) = (true, rgb("#C9C5C0"))
                     // (a laptop's deck faces the light: any brighter and its keys are gone)
                     for i in s.lights.indices { s.lights[i].intensity = 0.55 }
                 }),
        Template(name: "In Hand", summary: "A hand holds the phone and plays its taps; a laptop's works its trackpad. On a plain, bright ground.",
                 look: "Hand", motion: .static, wide: .center, headline: false, exit: nil, wideScale: 0.8,
                 own: Look(name: "Hand", summary: "", background: .gradient, colors: (rgb("#E9EAEE"), rgb("#CFD2DA")), adjust: { s in
                     s.shadowSoftness = 0.9
                     s.shadowOpacity = 0.45
                     // Whoever's hand is there already stays.
                     if s.hand == 0 { s.hand = Hands.Skin.medium.rawValue }
                     s.handPointer = true
                 })),
    ]

    private static let directed: [Template] = [
        Template(name: "Keynote", summary: "Out of the dark: a slow push in on the device under a key, a fill and a rim light.",
                 look: "Three-Point", motion: .static, wide: .center, headline: false, exit: nil, wideScale: 0.8, grain: 0.1, bloom: 0.12,
                 own: lit("#16171B", "#060608", .threePoint, room: 0.35), moves: { length, _ in
                     [shot(0, 1, of: length, [key(0, yaw: -16, pitch: 4, zoom: 0.74, lens: 60), key(0.86, zoom: 1.06, lens: 60, .easeOut), key(1, zoom: 1.06, lens: 60)])]
                 }, still: (-12, 3, 1.1)),
        Template(name: "Orbit", summary: "The camera goes round the device in one long, even arc, from one side to the other.",
                 look: "Studio", motion: .static, wide: .center, headline: false, exit: nil, wideScale: 0.76,
                 moves: { length, computer in
                     // (a laptop from the side is all edge)
                     let far: Float = computer ? 30 : 42
                     return [shot(0, 1, of: length, [key(0, yaw: -far, pitch: 9, lens: 42), key(0.5, pitch: 3, zoom: 1.08, lens: 42, .linear),
                                                     key(1, yaw: far * 0.55, pitch: 7, lens: 42, .easeOut)])]
                 }, still: (-28, 8, 1.05)),
        Template(name: "Close-Up", summary: "A long lens near the glass: slow drifts over the screen with the rest out of focus, then the whole device.",
                 look: "Dramatic", motion: .static, wide: .center, headline: false, exit: nil, wideScale: 0.8, grain: 0.12, lensBlur: 0.12,
                 moves: { length, computer in
                     // Across a wide screen, down a tall one; a laptop's screen is its upper half.
                     let (x, y): (Float, Float) = computer ? (0.16, 0.1) : (0.04, 0.22)
                     let up: Float = computer ? -0.14 : 0
                     let end = shot(0.62, 1, of: length, [key(0, yaw: 12, pitch: 4, zoom: 1.12), key(0.8, zoom: 1, .easeOut), key(1)])
                     guard length >= 4 else {
                         return [shot(0, 0.62, of: length, [key(0, yaw: 20, zoom: 1.9, x: -x, y: up - y, lens: 80, blur: 0.2), key(1, yaw: 14, zoom: 1.8, x: x, y: up, lens: 80, blur: 0.2, .linear)]), end]
                     }
                     return [
                         shot(0, 0.32, of: length, [key(0, yaw: 24, zoom: 2, x: -x, y: up - y, lens: 85, blur: 0.22), key(1, yaw: 17, zoom: 1.9, x: 0, y: up - y * 0.6, lens: 85, blur: 0.22, .linear)]),
                         shot(0.32, 0.62, of: length, [key(0, yaw: -20, pitch: 5, zoom: 1.9, x: x, y: up + y, lens: 80, blur: 0.2), key(1, yaw: -13, pitch: 3, zoom: 1.75, x: 0, y: up + y * 0.4, lens: 80, blur: 0.2, .linear)]),
                         end,
                     ]
                 }, still: (20, 3, 0.72)),
        Template(name: "Quick Cuts", summary: "Hard cuts between angles, one every second or so, landing square on the device. Made for music.",
                 look: "Studio", motion: .static, wide: .center, headline: false, exit: nil, wideScale: 0.8,
                 background: .sweep, moves: { length, computer in
                     let up: Float = computer ? -0.1 : 0
                     let angles: [(from: CameraKeyframe, to: CameraKeyframe)] = [
                         (key(0, yaw: -30, pitch: 6, zoom: 1.1, lens: 40), key(1, yaw: -22, pitch: 5, zoom: 1.16, lens: 40, .linear)),
                         (key(0, yaw: 16, zoom: 1.65, y: up - 0.12, lens: 70), key(1, yaw: 11, zoom: 1.75, y: up - 0.1, lens: 70, .linear)),
                         (key(0, yaw: 28, pitch: 14, zoom: 0.92), key(1, yaw: 20, pitch: 12, zoom: 0.97, .linear)),
                         (key(0, yaw: -14, zoom: 1.6, y: up + 0.1, lens: 70), key(1, yaw: -9, zoom: 1.7, y: up + 0.08, lens: 70, .linear)),
                         (key(0, yaw: -20, pitch: 16, zoom: 0.95, lens: 35), key(1, yaw: -12, pitch: 13, zoom: 1, lens: 35, .linear)),
                     ]
                     // The last angle, square on, gets the time of two.
                     let cuts = max(1, min(14, Int((length / 1.1).rounded()) - 2))
                     let each = 1 / Double(cuts + 2)
                     return (0..<cuts).map { i in
                         let a = angles[i % angles.count]
                         return shot(Double(i) * each, Double(i + 1) * each, of: length, [a.from, a.to])
                     } + [shot(Double(cuts) * each, 1, of: length, [key(0, zoom: 1.12), key(0.5, zoom: 1, .easeOut), key(1)])]
                 }, still: (24, 11, 1.02)),
        Template(name: "Night Reel", summary: "A 9:16 video in the dark, a pink lamp and a blue one on the device, with a big headline over it.",
                 look: "Neon", motion: .riseUp, wide: .center, headline: true, exit: nil, aspect: .portrait, grain: 0.2, bloom: 0.2,
                 own: lit("#1B1626", "#0A0910", .neon, room: 0.3)),
    ]

    private static func key(_ at: Double, yaw: Float = 0, pitch: Float = 0, zoom: Float = 1, x: Float = 0, y: Float = 0,
                            lens: Float = 50, blur: Float = 0, _ easing: CameraEasing = .easeInOut) -> CameraKeyframe {
        var k = CameraKeyframe(at: at)
        (k.yaw, k.pitch, k.zoom, k.panX, k.panY) = (yaw, pitch, zoom, x, y)
        (k.lens, k.blur, k.easing) = (lens, blur, easing)
        return k
    }

    /// A shot over part of the video (`from`...`to`, 0 to 1), cut to and from.
    private static func shot(_ from: Double, _ to: Double, of length: Double, _ keys: [CameraKeyframe]) -> CameraShot {
        var s = CameraShot(kind: .keyframes, start: length * from, duration: length * (to - from))
        (s.hold, s.blend) = (true, 0)
        s.keys = keys.map { var k = $0; k.id = UUID(); return k }
        return s
    }
}

extension AppModel {
    /// The style with what the last template put on the device (a hand, clay) taken off again, so
    /// that the next one starts from the user's own. What they have changed since stays.
    var styleBeforeTemplate: Style {
        guard let last = lastTemplate else { return style }
        var s = style
        if (s.hand, s.handPointer) == (last.after.hand, last.after.handPointer) {
            (s.hand, s.handPointer) = (last.before.hand, last.before.handPointer)
        }
        if s.clay == last.after.clay, s.clayColor == last.after.clayColor { (s.clay, s.clayColor) = (last.before.clay, last.before.clayColor) }
        return s
    }
}
