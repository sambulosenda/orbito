import AnimatorKit
import AppKit
import SwiftUI

/// Ready-made compositions for the resting device. Left and Right turn the screen a little
/// toward the free side, where a headline goes; Low leaves room for one above.
enum Placement: String, CaseIterable, Identifiable {
    case center, left, right, low
    // Framings: the device large and partly out of frame, composed around it.
    case peekUp, peekDown, corner, towerLeft, towerRight, split
    var id: String { rawValue }

    static let basics: [Placement] = [.center, .left, .right, .low]
    static let framings: [Placement] = [.peekUp, .peekDown, .corner, .towerLeft, .towerRight, .split]

    var title: String {
        switch self {
        case .center: return "Centre"
        case .left: return "Left"
        case .right: return "Right"
        case .low: return "Low"
        case .peekUp: return "Peek Up"
        case .peekDown: return "Peek Down"
        case .corner: return "Corner"
        case .towerLeft: return "Tower Left"
        case .towerRight: return "Tower Right"
        case .split: return "Split"
        }
    }

    var symbol: String {
        switch self {
        case .center: return "rectangle.center.inset.filled"
        case .left: return "rectangle.lefthalf.inset.filled"
        case .right: return "rectangle.righthalf.inset.filled"
        case .low: return "rectangle.bottomhalf.inset.filled"
        case .peekUp: return "arrow.up.to.line.compact"
        case .peekDown: return "arrow.down.to.line.compact"
        case .corner: return "arrow.down.right.square"
        case .towerLeft: return "rectangle.portrait.lefthalf.inset.filled"
        case .towerRight: return "rectangle.portrait.righthalf.inset.filled"
        case .split: return "rectangle.split.2x1"
        }
    }

    var help: String {
        switch self {
        case .center: return "Device in the middle"
        case .left: return "Device on the left third, turned toward a headline on the right"
        case .right: return "Device on the right third, turned toward a headline on the left"
        case .low: return "Device lower, tipped back a little, with room for a headline above"
        case .peekUp: return "A large device rising from the bottom edge: the top of the screen, room above for a headline"
        case .peekDown: return "A large device hanging from the top edge: the bottom of the screen, room below"
        case .corner: return "A large device tipped into the lower-right corner"
        case .towerLeft: return "A tall device on the left, turned toward text on the right"
        case .towerRight: return "A tall device on the right, turned toward text on the left"
        case .split: return "The device square-on in the left half, the right half free for text"
        }
    }

    /// The device's size for this framing (nil: keep the current size).
    var scale: Float? {
        switch self {
        case .center, .left, .right, .low: return nil
        case .peekUp, .peekDown: return 1.45
        case .corner: return 1.25
        case .towerLeft, .towerRight: return 1.05
        case .split: return 0.8
        }
    }

    /// (x, y, yaw, pitch, roll)
    var pose: (Float, Float, Float, Float, Float) {
        switch self {
        case .center: return (0, 0, 0, 0, 0)
        case .left: return (-0.2, 0, 14, 0, 0)
        case .right: return (0.2, 0, -14, 0, 0)
        case .low: return (0, 0.1, 0, 10, 0)
        case .peekUp: return (0, 0.48, -8, 12, 0)
        case .peekDown: return (0, -0.48, -8, -10, 0)
        case .corner: return (0.3, 0.3, -18, 8, -12)
        case .towerLeft: return (-0.25, 0, 22, 2, 0)
        case .towerRight: return (0.25, 0, -22, 2, 0)
        case .split: return (-0.25, 0, 0, 0, 0)
        }
    }

    /// `resting` is the size that fits the frame at the output's shape.
    func apply(to s: inout Style, resting: Float = defaultStyle.deviceScale) {
        (s.deviceX, s.deviceY, s.deviceYawDeg, s.devicePitchDeg, s.deviceRollDeg) = pose
        if let scale {
            s.deviceScale = scale
        } else if s.deviceScale > 0.95 {
            // Back from a framing: a size that fits the frame again.
            s.deviceScale = resting
        }
    }

    static func matching(_ s: Style) -> Placement? {
        allCases.first { p in
            let (x, y, yaw, pitch, roll) = p.pose
            return abs(s.deviceX - x) < 0.005 && abs(s.deviceY - y) < 0.005 && abs(s.deviceYawDeg - yaw) < 0.5
                && abs(s.devicePitchDeg - pitch) < 0.5 && abs(s.deviceRollDeg - roll) < 0.5
                && (p.scale.map { abs(s.deviceScale - $0) < 0.01 } ?? (s.deviceScale <= 0.95))
        }
    }
}

/// The Device section's placement row and fine-tuning sliders.
struct DevicePlacementControls: View {
    @Environment(AppModel.self) private var model
    @State private var showAdjust = false

    var body: some View {
        @Bindable var model = model
        let current = Placement.matching(model.style)
        placementRow("Placement", Placement.basics, current: current)
        placementRow("Framing", Placement.framings, current: current)
        DisclosureGroup("Position & Angle", isExpanded: $showAdjust) {
            ValueSlider("Across", value: $model.style.deviceX, in: -1...1, format: .percent)
            ValueSlider("Down", value: $model.style.deviceY, in: -1...1, format: .percent)
            ValueSlider("Turn", value: $model.style.deviceYawDeg, in: -40...40, format: .degrees)
            ValueSlider("Tilt", value: $model.style.devicePitchDeg, in: -30...30, format: .degrees)
            ValueSlider("Roll", value: $model.style.deviceRollDeg, in: -20...20, format: .degrees)
        }
        .help("Or drag the device on the canvas")
    }

    private func placementRow(_ label: String, _ items: [Placement], current: Placement?) -> some View {
        @Bindable var model = model
        return LabeledContent(label) {
            HStack(spacing: 4) {
                ForEach(items) { p in
                    Button {
                        withAnimation(.snappy) { p.apply(to: &model.style, resting: AppModel.restingScale(for: model.aspect)) }
                    } label: {
                        Image(systemName: p.symbol)
                            .font(.system(size: 14))
                            .frame(width: 30, height: 22)
                            .foregroundStyle(current == p ? Color.accentColor : .secondary)
                            .background(current == p ? Color.accentColor.opacity(0.15) : .clear,
                                        in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(p.help)
                    .accessibilityLabel(p.title)
                    .accessibilityAddTraits(current == p ? [.isButton, .isSelected] : .isButton)
                }
            }
        }
    }
}

/// Drag the device on the canvas to move it. Snaps its centre to the frame's centre lines and
/// thirds. Sits under titles and areas, so those win where they overlap.
struct CanvasDevice: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    @State private var drag: (startX: Float, startY: Float, snapX: Float?, snapY: Float?)?
    @State private var hovering = false

    private static let snaps: [Float] = [0, -1.0 / 6, 1.0 / 6]

    var body: some View {
        GeometryReader { geo in
            if let pts = outline(in: geo.size) {
                let shape = Path { p in p.addLines(pts); p.closeSubpath() }
                ZStack(alignment: .topLeading) {
                    shape
                        .stroke(Color.white.opacity(hovering || drag != nil ? 0.55 : 0), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        .contentShape(shape)
                        .onHover(inside: shape) { inside in
                            hovering = inside
                            if inside { NSCursor.openHand.push() } else { NSCursor.pop() }
                        }
                        .gesture(DragGesture(minimumDistance: 3)
                            .onChanged { v in model.canvasDragging = true; move(by: v.translation, in: geo.size) }
                            .onEnded { _ in drag = nil; model.canvasDragging = false })
                        .help("Drag to place the device")
                        .accessibilityElement()
                        .accessibilityLabel("Device")
                        .accessibilityAction(named: "Move Left") { nudge(dx: -0.02, dy: 0) }
                        .accessibilityAction(named: "Move Right") { nudge(dx: 0.02, dy: 0) }
                        .accessibilityAction(named: "Move Up") { nudge(dx: 0, dy: -0.02) }
                        .accessibilityAction(named: "Move Down") { nudge(dx: 0, dy: 0.02) }
                    if let d = drag {
                        if let x = d.snapX {
                            Rectangle().fill(Color.accentColor).frame(width: 1, height: geo.size.height)
                                .offset(x: (CGFloat(x) + 0.5) * geo.size.width)
                                .allowsHitTesting(false)
                        }
                        if let y = d.snapY {
                            Rectangle().fill(Color.accentColor).frame(width: geo.size.width, height: 1)
                                .offset(y: (CGFloat(y) + 0.5) * geo.size.height)
                                .allowsHitTesting(false)
                        }
                    }
                }
            }
        }
    }

    /// The device screen's outline on the canvas, where it is right now.
    private func outline(in size: CGSize) -> [CGPoint]? {
        let corners: [(Float, Float)] = [(0, 0), (1, 0), (1, 1), (0, 1)]
        let pts = corners.compactMap { preview.framePoint(x: $0.0, y: $0.1) }
        guard pts.count == 4 else { return nil }
        return pts.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
    }

    private func move(by t: CGSize, in size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        if drag == nil {
            model.preview.pause()
            drag = (model.style.deviceX, model.style.deviceY, nil, nil)
        }
        guard var d = drag else { return }
        var x = d.startX + Float(t.width / size.width)
        var y = d.startY + Float(t.height / size.height)
        let tx = Float(6 / size.width), ty = Float(6 / size.height)
        let sx = Self.snaps.min { abs($0 - x) < abs($1 - x) }.flatMap { abs($0 - x) < tx ? $0 : nil }
        let sy = Self.snaps.min { abs($0 - y) < abs($1 - y) }.flatMap { abs($0 - y) < ty ? $0 : nil }
        if (sx != nil && sx != d.snapX) || (sy != nil && sy != d.snapY) {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        if let sx { x = sx }
        if let sy { y = sy }
        d.snapX = sx
        d.snapY = sy
        drag = d
        model.style.deviceX = min(max(x, -0.5), 0.5)
        model.style.deviceY = min(max(y, -0.5), 0.5)
    }

    private func nudge(dx: Float, dy: Float) {
        model.style.deviceX = min(max(model.style.deviceX + dx, -0.5), 0.5)
        model.style.deviceY = min(max(model.style.deviceY + dy, -0.5), 0.5)
    }
}

/// Hover that follows a shape. A plain `onHover` on a shape, or on a view that has been given a
/// `position`, covers the whole of the space the view was offered (here the canvas), so the
/// pointer anywhere on the canvas counted as being over the device or a title.
struct ShapeHover: ViewModifier {
    let shape: Path
    let action: (Bool) -> Void
    @State private var inside = false

    func body(content: Content) -> some View {
        content
            .onContinuousHover(coordinateSpace: .local) { phase in
                let now: Bool
                if case .active(let point) = phase { now = shape.contains(point) } else { now = false }
                if now != inside { inside = now; action(now) }
            }
            .onDisappear { if inside { inside = false; action(false) } }
    }
}

extension View {
    func onHover(inside shape: Path, perform action: @escaping (Bool) -> Void) -> some View {
        modifier(ShapeHover(shape: shape, action: action))
    }
}
