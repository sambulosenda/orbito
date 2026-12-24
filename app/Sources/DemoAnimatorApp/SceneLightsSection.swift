import AnimatorKit
import SwiftUI

/// Lights set up round the device: a ready-made setup, then each light on its own.
struct SceneLightsSection: View {
    @Environment(AppModel.self) private var model
    @State private var chosen = 0

    var body: some View {
        @Bindable var model = model
        InspectorSection("Lights", id: "scene.lights", isOn: Binding(
            get: { model.style.lights.contains { $0.on } },
            set: { on in
                if !on {
                    model.style.lights = []
                    model.style.roomLight = 1
                } else if model.style.lights.isEmpty {
                    LightSetup.blinds.put(on: &model.style)
                } else {
                    for i in model.style.lights.indices { model.style.lights[i].on = true }
                }
            })) {
            InspectorTiles(title: "Setup", selection: Binding<LightSetup?>(
                get: { LightSetup(of: model.style) },
                set: { s in
                    guard let s else { return }
                    chosen = 0
                    s.put(on: &model.style)
                }), items: LightSetup.allCases.map { s in
                    TileItem(LightSetup?.some(s), s.title, help: s.help) { LightSetupArt(setup: s) }
                }, columns: 3, height: 52, fills: true, onHover: { hovered in
                    guard let hovered, let s = hovered else { model.previewStyle(nil); return }
                    var look = model.style
                    s.put(on: &look)
                    model.previewStyle(look, name: s.title)
                })
            ValueSlider("Room light", value: $model.style.roomLight, in: 0...1, format: .percent, default: 1)
                .help("How much of the scene's own light stays on beside these")
            if !model.style.lights.isEmpty {
                lightPicker
                LightControls(light: light(index))
            }
        }
        .help("Up to five lights round the device, each with its own shadow, and patterns to shine through")
    }

    /// One of the lights, to change. (Never by its place alone: a view that goes as the list gets
    /// shorter is still asked for its values once more.)
    private func light(_ i: Int) -> Binding<SceneLight> {
        Binding(get: { model.style.lights.indices.contains(i) ? model.style.lights[i] : .plain },
                set: { new in if model.style.lights.indices.contains(i) { model.style.lights[i] = new } })
    }

    private var index: Int { min(chosen, max(0, model.style.lights.count - 1)) }

    private var lightPicker: some View {
        HStack(spacing: 8) {
            ForEach(Array(model.style.lights.enumerated()), id: \.offset) { i, light in
                SwatchChip(color: light.color.swiftUI, name: "Light \(i + 1)", size: 22, selected: i == index) { chosen = i }
                    .opacity(light.on ? 1 : 0.35)
            }
            Spacer(minLength: 0)
            Button {
                var new = SceneLight.plain
                new.yawDeg = SceneLight.across(from: model.style.lights)
                model.style.lights.append(new)
                chosen = model.style.lights.count - 1
            } label: { Image(systemName: "plus").frame(width: 24, height: 24).contentShape(Rectangle()) }
                .disabled(model.style.lights.count >= SceneLight.most)
                .help(model.style.lights.count >= SceneLight.most ? "Five lights at most" : "Add a light")
                .accessibilityLabel("Add a light")
            Button {
                let i = index
                guard model.style.lights.indices.contains(i) else { return }
                model.style.lights.remove(at: i)
                chosen = max(0, i - 1)
                if model.style.lights.isEmpty { model.style.roomLight = 1 }
            } label: { Image(systemName: "trash").frame(width: 24, height: 24).contentShape(Rectangle()) }
                .help("Remove this light")
                .accessibilityLabel("Remove this light")
        }
        .buttonStyle(.borderless)
    }
}

private struct LightControls: View {
    @Environment(AppModel.self) private var model
    @Binding var light: SceneLight

    var body: some View {
        Toggle("On", isOn: $light.on)
        InspectorColorRow("Colour", spoken: "Light colour", selection: Binding(
            get: { model.color(light.color) }, set: { light.color = model.rgbColor($0) }))
        HStack(alignment: .center, spacing: 14) {
            VStack(spacing: 12) {
                ValueSlider("Brightness", value: $light.intensity, in: 0...6, format: .multiplier, default: 1)
                ValueSlider("Size", value: $light.size, in: 0...3, format: .multiplier, default: 0.35)
                    .help("A small lamp's shadows are crisp, a big one's soft")
                ValueSlider("Shadow", value: $light.shadow, in: 0...1, format: .percent, default: 0.85)
            }
            LightPad(yaw: $light.yawDeg, pitch: $light.pitchDeg, color: light.color.swiftUI)
                .frame(width: 84)
        }
        InspectorPair {
            ValueSlider("Distance", value: $light.distance, in: 1.5...12, format: .multiplier, default: 5)
            ValueSlider("Beam", value: $light.spreadDeg, in: 10...130, format: .degrees, default: 60)
        }
        InspectorPair {
            ValueSlider("Aim across", value: $light.aimX, in: -2...2, format: .multiplier, default: 0)
            ValueSlider("Aim up", value: $light.aimY, in: -2...2, format: .multiplier, default: 0)
        }
        ValueSlider("Beam edge", value: $light.edge, in: 0...1, format: .percent, default: 0.5)
        InspectorRow("Pattern") {
            Picker("Pattern", selection: $light.pattern) {
                ForEach(LightPattern.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
        }
        .help("What the light shines through")
        if light.pattern != .none {
            InspectorPair {
                ValueSlider("Pattern size", value: $light.patternSize, in: 0.3...3, format: .multiplier, default: 1)
                ValueSlider("Turn", value: $light.patternAngleDeg, in: -180...180, format: .degrees, default: 0)
            }
            InspectorPair {
                ValueSlider("Blur", value: $light.patternSoft, in: 0...1, format: .percent, default: 0.3)
                ValueSlider("Stir", value: $light.patternSpeed, in: 0...3, format: .multiplier, default: 0)
                    .help("How fast it moves: leaves in a breeze, water")
            }
        }
    }
}

/// Where a light is, seen from the camera: in the middle it shines from the front, on the inner
/// ring from the side, above or below, and outside that from behind. The dot is under the pointer.
struct LightPad: View {
    @Binding var yaw: Float
    @Binding var pitch: Float
    let color: Color
    @State private var from: CGPoint?

    /// How far round from the front the pad's edge is, in degrees.
    nonisolated static let reach = 165.0

    var body: some View {
        GeometryReader { g in
            let r = min(g.size.width, g.size.height) / 2 - 1
            let c = CGPoint(x: g.size.width / 2, y: g.size.height / 2)
            let at = Self.point(yaw: yaw, pitch: pitch)
            let behind = hypot(at.x, at.y) > 90 / Self.reach
            ZStack {
                Circle().fill(Color.primary.opacity(0.1))
                Circle().strokeBorder(Color.primary.opacity(0.18), lineWidth: 1)
                Circle().fill(color.opacity(0.22)).frame(width: 2 * r * 90 / Self.reach)
                Circle().strokeBorder(Color.primary.opacity(0.3), lineWidth: 1).frame(width: 2 * r * 90 / Self.reach)
                RoundedRectangle(cornerRadius: 2).strokeBorder(Color.primary.opacity(0.45), lineWidth: 1).frame(width: 8, height: 14)
                Circle()
                    .fill(behind ? Color.accentColor.opacity(0.45) : Color.accentColor)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.85), lineWidth: 1.5))
                    .frame(width: 12, height: 12)
                    .position(x: c.x + r * at.x, y: c.y - r * at.y)
            }
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    let start = from ?? at
                    if from == nil { from = start }
                    let to = NSEvent.modifierFlags.contains(.option)
                        ? CGPoint(x: start.x + v.translation.width / r * 0.1, y: start.y - v.translation.height / r * 0.1)
                        : CGPoint(x: (v.location.x - c.x) / r, y: (c.y - v.location.y) / r)
                    (yaw, pitch) = Self.angles(at: to)
                }
                .onEnded { _ in from = nil })
        }
        .aspectRatio(1, contentMode: .fit)
        .help("Where the light is, seen from the camera: in the middle it is in front, on the ring beside, outside the ring behind · Option for fine steps")
        .accessibilityElement()
        .accessibilityLabel("Where the light is")
        .accessibilityValue("Turned \(Int(yaw.rounded())) degrees, raised \(Int(pitch.rounded())) degrees")
    }

    /// The light's place on the pad (-1...1, up is up).
    nonisolated static func point(yaw: Float, pitch: Float) -> CGPoint {
        let y = Double(yaw) * .pi / 180, p = Double(pitch) * .pi / 180
        let (dx, dy, dz) = (sin(y) * cos(p), sin(p), cos(y) * cos(p))
        let round = acos(max(-1, min(1, dz))) * 180 / .pi, flat = hypot(dx, dy)
        guard flat > 1e-6 else { return CGPoint(x: dz > 0 ? 0 : 1, y: 0) }
        let out = min(1, round / reach)
        return CGPoint(x: dx / flat * out, y: dy / flat * out)
    }

    nonisolated static func angles(at p: CGPoint) -> (yaw: Float, pitch: Float) {
        let out = hypot(p.x, p.y)
        guard out > 1e-6 else { return (0, 0) }
        let round = min(1, out) * reach * .pi / 180
        let (dx, dy, dz) = (p.x / out * sin(round), p.y / out * sin(round), cos(round))
        return (Float(atan2(dx, dz) * 180 / .pi), max(-89, min(89, Float(asin(max(-1, min(1, dy))) * 180 / .pi))))
    }
}

/// A setup drawn small: its light on a wall.
private struct LightSetupArt: View {
    let setup: LightSetup

    var body: some View {
        Canvas { c, size in
            let all = CGRect(origin: .zero, size: size)
            let dark = setup == .neon || setup == .spotlight
            c.fill(Path(all), with: .color(dark ? Color(white: 0.09) : Color(red: 0.55, green: 0.51, blue: 0.47)))
            for l in setup.lights {
                let at = CGPoint(x: size.width * (0.5 + CGFloat(l.yawDeg) / 170), y: size.height * (0.55 - CGFloat(l.pitchDeg) / 130))
                c.fill(Path(all), with: .radialGradient(Gradient(colors: [l.color.swiftUI.opacity(0.95), l.color.swiftUI.opacity(0)]),
                                                        center: at, startRadius: 0, endRadius: size.width * (dark ? 0.6 : 1.05)))
            }
            c.blendMode = .multiply
            let shade = GraphicsContext.Shading.color(Color(red: 0.42, green: 0.4, blue: 0.42).opacity(0.8))
            let w = size.width, h = size.height
            switch setup {
            case .blinds:
                for i in -2..<8 {
                    var p = Path()
                    let y = CGFloat(i) * h / 5
                    p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: w, y: y + h * 0.45))
                    c.stroke(p, with: shade, lineWidth: h * 0.08)
                }
            case .window:
                for x in [0.32, 0.66] { c.fill(Path(CGRect(x: w * x, y: 0, width: w * 0.045, height: h)), with: shade) }
                c.fill(Path(CGRect(x: 0, y: h * 0.48, width: w, height: h * 0.08)), with: shade)
            case .palm, .branches:
                for i in 0..<9 {
                    let k = CGFloat(i)
                    var leaf = Path(ellipseIn: CGRect(x: 0, y: -h * 0.06, width: w * (setup == .palm ? 0.5 : 0.17), height: h * (setup == .palm ? 0.1 : 0.17)))
                    let turn = setup == .palm ? -1.6 + k * 0.24 : k * 1.3
                    let from = setup == .palm ? CGPoint(x: w * 0.12, y: h) : CGPoint(x: w * (0.08 + 0.1 * k), y: h * (0.25 + 0.5 * abs(sin(k * 1.9))))
                    leaf = leaf.applying(CGAffineTransform(translationX: from.x, y: from.y).rotated(by: turn))
                    c.fill(leaf, with: shade)
                }
            case .water:
                c.blendMode = .plusLighter
                for i in 0..<6 {
                    var p = Path()
                    let y = h * (0.05 + 0.18 * CGFloat(i))
                    p.move(to: CGPoint(x: 0, y: y))
                    for s in 1...12 {
                        let x = CGFloat(s) / 12
                        p.addLine(to: CGPoint(x: w * x, y: y + h * 0.09 * sin(x * 13 + CGFloat(i) * 1.8)))
                    }
                    c.stroke(p, with: .color(.white.opacity(0.35)), lineWidth: 1.2)
                }
            default: break
            }
        }
        .accessibilityHidden(true)
    }
}
