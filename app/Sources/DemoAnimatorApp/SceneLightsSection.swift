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
                if model.style.lights.indices.contains(index) { LightControls(light: $model.style.lights[index]) }
            }
        }
        .help("Up to five lights round the device, each with its own shadow, and patterns to shine through")
    }

    private var index: Int { min(chosen, max(0, model.style.lights.count - 1)) }

    private var lightPicker: some View {
        HStack(spacing: 8) {
            ForEach(model.style.lights.indices, id: \.self) { i in
                SwatchChip(color: model.style.lights[i].color.swiftUI, name: "Light \(i + 1)", size: 22, selected: i == index) { chosen = i }
                    .opacity(model.style.lights[i].on ? 1 : 0.35)
            }
            Spacer(minLength: 0)
            Button {
                var new = SceneLight.plain
                // Across from the last one, so that it is seen to be there.
                new.yawDeg = Style.wrappedYaw((model.style.lights.last?.yawDeg ?? 40) + 100)
                model.style.lights.append(new)
                chosen = model.style.lights.count - 1
            } label: { Image(systemName: "plus") }
                .disabled(model.style.lights.count >= SceneLight.most)
                .help(model.style.lights.count >= SceneLight.most ? "Five lights at most" : "Add a light")
                .accessibilityLabel("Add a light")
            Button {
                let i = index
                model.style.lights.remove(at: i)
                chosen = max(0, i - 1)
                if model.style.lights.isEmpty { model.style.roomLight = 1 }
            } label: { Image(systemName: "trash") }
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
            RotationBall(title: "Where the light is", yaw: $light.yawDeg, pitch: $light.pitchDeg,
                         yawRange: -180...180, pitchRange: -89...89)
                .frame(width: 84)
                .help("Drag to move the light round the device")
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
