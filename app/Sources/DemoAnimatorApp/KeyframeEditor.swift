import AnimatorKit
import SwiftUI

/// Inspector for a custom camera move: its keyframes, the selected keyframe's pose, the easing
/// into the next keyframe (with a curve editor), and whether the last framing holds.
struct KeyframeEditor: View {
    @Environment(AppModel.self) private var model
    @Binding var shot: CameraShot
    /// The keyframe being edited: the chosen one if it's in this move, else the first.
    private var selected: UUID? {
        shot.keys.contains { $0.id == model.selectedKeyframe } ? model.selectedKeyframe : shot.keys.first?.id
    }

    private var sortedIndices: [Int] { shot.keys.indices.sorted { shot.keys[$0].at < shot.keys[$1].at } }
    private var selectedIndex: Int? { shot.keys.firstIndex { $0.id == selected } }

    var body: some View {
        LabeledContent("Keyframes") {
            Button {
                addAtPlayhead()
            } label: {
                Label("Add at Playhead", systemImage: "plus")
            }
            .help("Adds a keyframe where the playhead is, starting from the pose the camera has there")
        }
        ForEach(Array(sortedIndices.enumerated()), id: \.offset) { n, i in
            KeyframeRow(number: n + 1, time: shot.start + shot.keys[i].at * shot.duration,
                        selected: shot.keys[i].id == selected,
                        canDelete: shot.keys.count > 2,
                        select: { select(shot.keys[i].id) },
                        delete: { delete(shot.keys[i].id) })
                .id(shot.keys[i].id)
        }
        if let i = selectedIndex {
            let key = $shot.keys[i]
            ValueSlider("Time", value: Binding(get: { Float(shot.keys[i].at * shot.duration) },
                                               set: { shot.keys[i].at = min(1, max(0, Double($0) / max(shot.duration, 0.01))); seekToSelected() }),
                        in: 0...Float(max(shot.duration, 0.1)), format: .seconds)
            if shot.isDevice {
                // The same keyframe fields, read as the device's own pose.
                ValueSlider("Turn", value: key.yaw, in: -180...180, format: .degrees)
                    .help("Turns the device; positive faces the screen to the right")
                ValueSlider("Tilt", value: key.pitch, in: -90...90, format: .degrees)
                ValueSlider("Roll", value: key.roll, in: -180...180, format: .degrees)
                ValueSlider("Scale", value: key.zoom, in: 0.3...2.5, format: .multiplier)
                ValueSlider("Move across", value: key.panX, in: -1.5...1.5, format: .percent)
                    .help("In device heights; positive moves right")
                ValueSlider("Move down", value: key.panY, in: -1...1, format: .percent)
                ValueSlider("Depth", value: Binding(get: { log(max(key.wrappedValue.lens, 1) / 50) },
                                                    set: { key.wrappedValue.lens = 50 * exp($0) }),
                            in: -2...1, format: .percent)
                    .help("Toward the camera (positive) or away, in device heights")
            } else {
                ValueSlider("Turn", value: key.yaw, in: -60...60, format: .degrees)
                ValueSlider("Tilt", value: key.pitch, in: -45...45, format: .degrees)
                ValueSlider("Roll", value: key.roll, in: -30...30, format: .degrees)
                ValueSlider("Zoom", value: key.zoom, in: 0.5...4, format: .multiplier)
                ValueSlider("Look across", value: key.panX, in: -0.5...0.5, format: .percent)
                ValueSlider("Look down", value: key.panY, in: -0.5...0.5, format: .percent)
                ValueSlider("Lens", value: key.lens, in: 18...200, format: .millimetres)
                    .help("Focal length. Longer lenses look flatter, shorter ones more dramatic; the device stays the same size")
                ValueSlider("Lens blur", value: key.blur, in: 0...1, format: .percent)
                    .help("Adds lens blur at this keyframe, on top of the style's: soften the background for a close-up")
                ValueSlider("Focus", value: key.focus, in: -1...1, format: .multiplier)
                    .help("Pulls focus nearer (left) or further (right) from where the camera looks")
            }
            if isLast(i) {
                Text(shot.isDevice
                     ? (shot.hold ? "The device stays in this pose until the next custom move."
                                  : "After this keyframe the device eases back to its resting pose.")
                     : (shot.hold ? "The camera stays on this framing until the next custom move."
                                  : "After this keyframe the camera eases back to its resting view."))
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                InspectorPicker("Easing to next", selection: easing(i)) {
                    ForEach(CameraEasing.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                if shot.keys[i].easing.bezier != nil || shot.keys[i].easing == .custom {
                    CurveEditor(curve: curve(i))
                        .frame(height: 150)
                        .padding(.vertical, 4)
                }
            }
        }
        Toggle("Hold Framing After the Move", isOn: $shot.hold)
            .help("Keep the last keyframe's framing until the next custom move, instead of easing back")
        ValueSlider("Blend", value: Binding(get: { Float(shot.blend) }, set: { shot.blend = Double($0) }),
                    in: 0...2, format: .seconds)
            .help("How long the camera takes to move from its resting view into the first keyframe, and back after the last. 0 cuts straight to it")
    }

    private func isLast(_ i: Int) -> Bool { sortedIndices.last == i }

    private func easing(_ i: Int) -> Binding<CameraEasing> {
        Binding(get: { shot.keys[i].easing }, set: { e in
            shot.keys[i].easing = e
            if let b = e.bezier { shot.keys[i].curve = b }
        })
    }

    /// Dragging a handle makes the curve custom.
    private func curve(_ i: Int) -> Binding<[Float]> {
        Binding(get: { shot.keys[i].easing.bezier ?? shot.keys[i].curve }, set: { c in
            shot.keys[i].curve = c
            shot.keys[i].easing = .custom
        })
    }

    private func select(_ id: UUID) {
        model.selectedKeyframe = id
        seekToSelected()
    }

    /// Shows the selected keyframe's pose on the canvas.
    private func seekToSelected() {
        guard let i = selectedIndex else { return }
        model.preview.pause()
        model.preview.seek(to: model.preview.trimStart + shot.start + shot.keys[i].at * shot.duration)
    }

    private func delete(_ id: UUID) {
        guard shot.keys.count > 2 else { return }
        shot.keys.removeAll { $0.id == id }
        if selected == id { model.selectedKeyframe = nil }
    }

    private func addAtPlayhead() {
        let local = (model.preview.time - model.preview.trimStart - shot.start) / max(shot.duration, 0.01)
        guard local >= 0, local <= 1 else { NSSound.beep(); return }
        let i = shot.keyframe(at: local, snap: 0)
        model.selectedKeyframe = shot.keys[i].id
    }
}

private struct KeyframeRow: View {
    let number: Int
    let time: Double
    let selected: Bool
    let canDelete: Bool
    let select: () -> Void
    let delete: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: selected ? "diamond.fill" : "diamond")
                .foregroundStyle(selected ? Color.accentColor : .secondary)
                .accessibilityHidden(true)
            Text("Keyframe \(number)")
            Spacer()
            Text(formatTime(time)).monospacedDigit().foregroundStyle(.secondary)
            Button(action: delete) { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .disabled(!canDelete)
                .help(canDelete ? "Delete this keyframe" : "A custom move needs at least two keyframes")
                .accessibilityLabel("Delete keyframe \(number)")
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: select)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(named: "Select", select)
    }
}

/// A cubic-bezier easing curve (like CSS cubic-bezier) with two draggable handles.
struct CurveEditor: View {
    @Binding var curve: [Float]
    @State private var dragging: Int?

    var body: some View {
        GeometryReader { geo in
            let inset: CGFloat = 12
            let box = CGRect(x: inset, y: inset, width: geo.size.width - 2 * inset, height: geo.size.height - 2 * inset)
            // y = 1 at the top; the box leaves room for overshoot either side.
            let point = { (x: Float, y: Float) -> CGPoint in
                CGPoint(x: box.minX + CGFloat(x) * box.width, y: box.maxY - CGFloat(y) * box.height)
            }
            let c = curve.count == 4 ? curve : [0.42, 0, 0.58, 1]
            let p0 = point(0, 0), p3 = point(1, 1), p1 = point(c[0], c[1]), p2 = point(c[2], c[3])
            ZStack {
                RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.04))
                Path { p in p.move(to: p0); p.addLine(to: p3) }
                    .stroke(Color.secondary.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                Path { p in p.move(to: p0); p.addLine(to: p1); p.move(to: p3); p.addLine(to: p2) }
                    .stroke(Color.secondary, lineWidth: 1)
                Path { p in p.move(to: p0); p.addCurve(to: p3, control1: p1, control2: p2) }
                    .stroke(Color.accentColor, lineWidth: 2.5)
                ForEach(0..<2, id: \.self) { h in
                    Circle()
                        .fill(dragging == h ? Color.accentColor : Color.white)
                        .overlay { Circle().strokeBorder(Color.accentColor, lineWidth: 2) }
                        .frame(width: 12, height: 12)
                        .position(h == 0 ? p1 : p2)
                        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("curve"))
                            .onChanged { v in
                                dragging = h
                                let x = Float((v.location.x - box.minX) / box.width).clamped(0, 1)
                                let y = Float((box.maxY - v.location.y) / box.height).clamped(-0.5, 1.5)
                                var n = c
                                n[h * 2] = (x * 100).rounded() / 100
                                n[h * 2 + 1] = (y * 100).rounded() / 100
                                curve = n
                            }
                            .onEnded { _ in dragging = nil })
                }
            }
            .coordinateSpace(.named("curve"))
        }
        .help("Drag the handles to shape how the camera speeds up and slows down between keyframes")
        .accessibilityElement()
        .accessibilityLabel("Easing curve")
        .accessibilityValue(String(format: "cubic bezier %.2f, %.2f, %.2f, %.2f", curve[safe: 0], curve[safe: 1], curve[safe: 2], curve[safe: 3]))
    }
}

private extension Float {
    func clamped(_ lo: Float, _ hi: Float) -> Float { Swift.min(Swift.max(self, lo), hi) }
}

private extension Array where Element == Float {
    subscript(safe i: Int) -> Float { indices.contains(i) ? self[i] : 0 }
}
