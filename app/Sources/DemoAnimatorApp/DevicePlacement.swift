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

/// The Device section's placement and framing rows.
struct DevicePlacementControls: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let current = Placement.matching(model.style)
        placementRow("Placement", Placement.basics, current: current)
        placementRow("Framing", Placement.framings, current: current)
    }

    private func placementRow(_ label: String, _ items: [Placement], current: Placement?) -> some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 6) {
            Text(label).accessibilityHidden(true)
            HStack(spacing: 2) {
                ForEach(items) { p in
                    Button {
                        withAnimation(.snappy) { p.apply(to: &model.style, resting: AppModel.restingScale(for: model.aspect)) }
                    } label: {
                        Image(systemName: p.symbol)
                            .font(.system(size: 14))
                            .frame(maxWidth: .infinity, minHeight: 26)
                            .foregroundStyle(current == p ? Color.primary : .secondary)
                            .background(Capsule().fill(current == p ? Color.primary.opacity(0.14) : .clear))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(p.help)
                    .accessibilityLabel(p.title)
                    .accessibilityAddTraits(current == p ? [.isButton, .isSelected] : .isButton)
                }
            }
            .padding(2)
            .background(Capsule().fill(Color.primary.opacity(0.06)))
            .accessibilityElement(children: .contain)
            .accessibilityLabel(label)
        }
    }
}

/// The device's position and angle, one slider each.
struct DevicePoseSliders: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        ValueSlider("Across", value: $model.style.deviceX, in: -1...1, format: .percent)
        ValueSlider("Down", value: $model.style.deviceY, in: -1...1, format: .percent)
        ValueSlider("Turn", value: $model.style.deviceYawDeg, in: -40...40, format: .degrees)
        ValueSlider("Tilt", value: $model.style.devicePitchDeg, in: -30...30, format: .degrees)
        ValueSlider("Roll", value: $model.style.deviceRollDeg, in: -20...20, format: .degrees)
    }
}

/// Drag any device on the canvas to move it (Option-drag to turn/tilt). Snaps centres to the
/// frame's centre lines and thirds. Sits under titles and areas, so those win where they overlap.
struct CanvasDevice: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    @State private var drag: (startX: Float, startY: Float, startYaw: Float, startPitch: Float, rotating: Bool, snapX: Float?, snapY: Float?)?
    @State private var hovering = false
    /// The gizmo: the pointer over its handles, one held, and a moment's grace after the pointer
    /// leaves so it doesn't flicker between the device and its rings.
    @State private var gizmoHovering = false
    @State private var gizmoHeld = false
    @State private var gizmoChanged = false
    @State private var lingering = false
    @State private var linger: Task<Void, Never>?
    /// View › Show Device Handles: the gizmo stays up without hovering.
    @AppStorage("showDeviceHandles") private var pinned = false

    private static let snaps: [Float] = [0, -1.0 / 6, 1.0 / 6]

    private var gizmoVisible: Bool {
        !model.isLocked(.video) && (pinned || hovering || gizmoHovering || gizmoHeld || lingering || drag != nil)
    }

    private var pose: GizmoPose {
        GizmoPose(pitch: model.style.devicePitchDeg, yaw: model.style.deviceYawDeg, roll: model.style.deviceRollDeg)
    }

    var body: some View {
        GeometryReader { geo in
            // Where the device is drawn follows the style (the camera, its turn), which the
            // renderer has by now: redraw the outline with it.
            let _ = model.style
            ZStack(alignment: .topLeading) {
                // The empty canvas round the device: drag it to fly the camera round.
                CanvasOrbit(size: geo.size)
                if let pts = outline(in: geo.size) {
                    let shape = Path { p in p.addLines(pts); p.closeSubpath() }
                    let primarySelected = model.hasMultipleDevices && model.selectedDeviceTrack == nil && model.selection == nil
                    shape
                        .stroke(
                            primarySelected ? Color.accentColor.opacity(hovering || drag != nil ? 0.9 : 0.45)
                                            : Color.white.opacity(hovering || drag != nil ? 0.55 : 0),
                            style: StrokeStyle(lineWidth: primarySelected ? 1.5 : 1, dash: [4, 3])
                        )
                        .contentShape(shape)
                        .onHover(inside: shape) { inside in
                            hovering = inside
                            holdGizmo()
                            if inside { NSCursor.openHand.push() } else { NSCursor.pop() }
                        }
                        .onTapGesture {
                            if model.hasMultipleDevices {
                                model.select(nil)
                                model.inspectorTab = .item
                            }
                        }
                        .gesture(DragGesture(minimumDistance: 3)
                            .onChanged { v in model.canvasDragging = true; movePrimary(by: v.translation, in: geo.size) }
                            .onEnded { _ in drag = nil; model.canvasDragging = false })
                        .help(model.hasMultipleDevices ? "Drag to place Device 1 · use the rings to turn it" : "Drag to place the device · use the rings to turn it")
                        .accessibilityElement()
                        .accessibilityLabel(model.hasMultipleDevices ? "Device 1" : "Device")
                        .accessibilityAction(named: "Move Left") { nudge(dx: -0.02, dy: 0) }
                        .accessibilityAction(named: "Move Right") { nudge(dx: 0.02, dy: 0) }
                        .accessibilityAction(named: "Move Up") { nudge(dx: 0, dy: -0.02) }
                        .accessibilityAction(named: "Move Down") { nudge(dx: 0, dy: 0.02) }
                        .allowsHitTesting(!model.isLocked(.video)) // locked: stays where it is
                    if let d = drag, !d.rotating {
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
                if gizmoVisible {
                    DeviceGizmo(preview: preview, size: geo.size, pose: pose,
                                began: { model.preview.pause(); model.canvasDragging = true; gizmoHeld = true; gizmoChanged = false },
                                changed: { p in
                                    if !gizmoChanged { model.checkpoint(); gizmoChanged = true }
                                    model.style.devicePitchDeg = p.pitch
                                    model.style.deviceYawDeg = p.yaw
                                    model.style.deviceRollDeg = p.roll
                                },
                                moved: { t in movePrimary(by: t, in: geo.size, turning: false) },
                                ended: { drag = nil; gizmoHeld = false; model.canvasDragging = false },
                                hovering: $gizmoHovering)
                        .transition(.opacity)
                        .onChange(of: gizmoHovering) { holdGizmo() }
                }
                // Extra 3D device handles (click to select, drag to position, Option-drag to turn).
                ForEach(Array(model.extraTracks.enumerated()), id: \.element.id) { idx, track in
                    if track.hidden {
                        EmptyView()
                    } else if let face = track.face {
                        CanvasFaceCam(track: track, face: face, size: geo.size)
                    } else {
                        CanvasExtraDevice(index: idx, track: track, preview: preview, size: geo.size)
                    }
                }
            }
        }
    }

    /// The primary device screen's outline on the canvas, where it is right now.
    private func outline(in size: CGSize) -> [CGPoint]? {
        let corners: [(Float, Float)] = [(0, 0), (1, 0), (1, 1), (0, 1)]
        let pts = corners.compactMap { preview.framePoint(x: $0.0, y: $0.1) }
        guard pts.count == 4 else { return nil }
        return pts.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
    }

    /// After the pointer leaves the device or its handles, the handles stay a moment.
    private func holdGizmo() {
        linger?.cancel()
        lingering = true
        linger = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            if !Task.isCancelled { lingering = false }
        }
    }

    private func movePrimary(by t: CGSize, in size: CGSize, turning: Bool? = nil) {
        guard size.width > 0, size.height > 0 else { return }
        if drag == nil {
            model.preview.pause()
            model.checkpoint()
            let rotating = turning ?? NSEvent.modifierFlags.contains(.option)
            if model.hasMultipleDevices {
                drag = (model.primaryPlacement.posX, model.primaryPlacement.posY, model.style.deviceYawDeg, model.style.devicePitchDeg, rotating, nil, nil)
            } else {
                drag = (model.style.deviceX, model.style.deviceY, model.style.deviceYawDeg, model.style.devicePitchDeg, rotating, nil, nil)
            }
        }
        guard var d = drag else { return }
        if d.rotating {
            model.style.deviceYawDeg = min(max(d.startYaw + Float(t.width / size.width) * 120, GizmoPose.yawRange.lowerBound), GizmoPose.yawRange.upperBound)
            model.style.devicePitchDeg = min(max(d.startPitch - Float(t.height / size.height) * 90, GizmoPose.pitchRange.lowerBound), GizmoPose.pitchRange.upperBound)
            return
        }
        if model.hasMultipleDevices {
            let worldScale: Float = 1.6
            var x = d.startX + Float(t.width / size.width) * worldScale
            var y = d.startY + Float(t.height / size.height) * worldScale
            let snapDist: Float = 0.03
            let sx: Float? = abs(x) < snapDist ? 0 : nil
            let sy: Float? = abs(y) < snapDist ? 0 : nil
            if (sx != nil && sx != d.snapX) || (sy != nil && sy != d.snapY) {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
            if let sx { x = sx }
            if let sy { y = sy }
            d.snapX = sx; d.snapY = sy
            drag = d
            model.primaryPlacement.posX = min(max(x, -1.4), 1.4)
            model.primaryPlacement.posY = min(max(y, -1.0), 1.0)
            return
        }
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
        if model.hasMultipleDevices {
            model.primaryPlacement.posX = min(max(model.primaryPlacement.posX + dx * 2, -1.4), 1.4)
            model.primaryPlacement.posY = min(max(model.primaryPlacement.posY + dy * 2, -1.0), 1.0)
        } else {
            model.style.deviceX = min(max(model.style.deviceX + dx, -0.5), 0.5)
            model.style.deviceY = min(max(model.style.deviceY + dy, -0.5), 0.5)
        }
    }
}

/// Interactive canvas handle for an additional 3D device track.
/// A face cam on the canvas: click to select it, drag it to another corner.
private struct CanvasFaceCam: View {
    @Environment(AppModel.self) private var model
    let track: DeviceTrack
    let face: FaceCam
    let size: CGSize

    @State private var hovering = false
    @State private var offset: CGSize = .zero

    private var selected: Bool { model.selectedDeviceTrack == track.id }

    var body: some View {
        let c = face.centre(aspect: Float(size.width / max(1, size.height)))
        let d = CGFloat(face.size) * size.height
        let centre = CGPoint(x: CGFloat(c.x) * size.width + offset.width, y: CGFloat(c.y) * size.height + offset.height)
        let shape = face.rounded ? AnyShape(RoundedRectangle(cornerRadius: d * 0.16, style: .continuous)) : AnyShape(Circle())
        shape
            .stroke(selected ? Color.accentColor : Color.white.opacity(hovering || offset != .zero ? 0.6 : 0),
                    style: StrokeStyle(lineWidth: selected ? 2 : 1, dash: selected ? [] : [4, 3]))
            .contentShape(shape)
            .frame(width: d, height: d)
            .position(centre)
            .onHover { inside in
                hovering = inside
                if inside { NSCursor.openHand.push() } else { NSCursor.pop() }
            }
            .onTapGesture { model.select(.deviceTrack(track.id)) }
            .gesture(DragGesture(minimumDistance: 3)
                .onChanged { v in
                    model.canvasDragging = true
                    offset = v.translation
                }
                .onEnded { _ in
                    // The corner nearest where it was let go.
                    let right = centre.x > size.width / 2, bottom = centre.y > size.height / 2
                    let corner: FaceCam.Corner = bottom ? (right ? .bottomRight : .bottomLeft) : (right ? .topRight : .topLeft)
                    offset = .zero
                    model.canvasDragging = false
                    if corner != face.corner, let i = model.extraTracks.firstIndex(where: { $0.id == track.id }) {
                        model.checkpoint()
                        model.extraTracks[i].face?.corner = corner
                    }
                    model.select(.deviceTrack(track.id))
                })
            .help("Drag the face cam to another corner")
            .allowsHitTesting(!model.isLocked(deviceTrack: track.id))
    }
}

private struct CanvasExtraDevice: View {
    @Environment(AppModel.self) private var model
    let index: Int
    let track: DeviceTrack
    let preview: PreviewController
    let size: CGSize

    @State private var hovering = false
    @State private var drag: (x: Float, y: Float, yaw: Float, pitch: Float, rotating: Bool)?

    private var selected: Bool { model.selectedDeviceTrack == track.id }

    var body: some View {
        // As CanvasDevice: the outline follows the camera and the style.
        let _ = model.style
        if let pts = outline() {
            let shape = Path { p in p.addLines(pts); p.closeSubpath() }
            let topMid = CGPoint(x: (pts[0].x + pts[1].x) / 2, y: min(pts[0].y, pts[1].y) - 14)
            ZStack(alignment: .topLeading) {
                shape
                    .stroke(
                        selected ? Color.accentColor : Color.white.opacity(hovering || drag != nil ? 0.6 : 0),
                        style: StrokeStyle(lineWidth: selected ? 2 : 1, dash: selected ? [] : [4, 3])
                    )
                    .contentShape(shape)
                    .onHover(inside: shape) { inside in
                        hovering = inside
                        if inside { NSCursor.openHand.push() } else { NSCursor.pop() }
                    }
                    .onTapGesture {
                        model.select(.deviceTrack(track.id))
                    }
                    .gesture(DragGesture(minimumDistance: 3)
                        .onChanged { v in
                            model.canvasDragging = true
                            move(by: v.translation)
                        }
                        .onEnded { _ in
                            drag = nil
                            model.canvasDragging = false
                        })
                    .help("Drag to move \(track.name) · Option-drag to turn")
                    .accessibilityElement()
                    .accessibilityLabel("Device \(index + 2)")
                    .accessibilityAddTraits(.isButton)
                    .allowsHitTesting(!model.isLocked(deviceTrack: track.id)) // locked: stays where it is

                if hovering || selected || drag != nil {
                    HStack(spacing: 4) {
                        if track.linked { Image(systemName: "link").font(.system(size: 9, weight: .bold)) }
                        Text("Device \(index + 2) · \(track.name)").lineLimit(1)
                    }
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(selected ? Color.accentColor : Color.black.opacity(0.72)))
                    .position(x: min(max(60, topMid.x), max(60, size.width - 60)), y: max(14, topMid.y))
                    .allowsHitTesting(false)
                }
            }
        }
    }

    private func outline() -> [CGPoint]? {
        let corners: [(Float, Float)] = [(0, 0), (1, 0), (1, 1), (0, 1)]
        let pts = corners.compactMap { preview.extraFramePoint(trackID: track.id, x: $0.0, y: $0.1) }
        guard pts.count == 4 else { return nil }
        return pts.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
    }

    private func move(by t: CGSize) {
        guard size.width > 0, size.height > 0,
              let i = model.extraTracks.firstIndex(where: { $0.id == track.id }) else { return }
        if drag == nil {
            model.preview.pause()
            model.checkpoint()
            model.select(.deviceTrack(track.id))
            let rotating = NSEvent.modifierFlags.contains(.option)
            let tr = model.extraTracks[i]
            drag = (tr.posX, tr.posY, tr.yawDeg, tr.pitchDeg, rotating)
        }
        guard let d = drag else { return }
        if d.rotating {
            model.extraTracks[i].yawDeg = min(max(d.yaw + Float(t.width / size.width) * 120, -60), 60)
            model.extraTracks[i].pitchDeg = min(max(d.pitch - Float(t.height / size.height) * 90, -40), 40)
        } else {
            let worldScale: Float = 1.6
            var x = d.x + Float(t.width / size.width) * worldScale
            var y = d.y + Float(t.height / size.height) * worldScale
            if abs(y - model.primaryPlacement.posY) < 0.03 { y = model.primaryPlacement.posY }
            if abs(x) < 0.03 { x = 0 }
            model.extraTracks[i].posX = min(max(x, -1.4), 1.4)
            model.extraTracks[i].posY = min(max(y, -1.0), 1.0)
        }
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

/// The canvas round the device: drag to orbit the camera all the way round (Camera's orbit and
/// tilt), Option-drag to pan it, pinch to go closer or further.
struct CanvasOrbit: View {
    @Environment(AppModel.self) private var model
    let size: CGSize
    @State private var from: (yaw: Float, pitch: Float, panX: Float, panY: Float, distance: Float, panning: Bool)?

    private static let turnPerWidth: Float = 180
    private static let tiltPerHeight: Float = 90

    var body: some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 3)
                .onChanged { v in
                    let f = begin()
                    let dx = Float(v.translation.width / max(size.width, 1))
                    let dy = Float(v.translation.height / max(size.height, 1))
                    if f.panning {
                        // The device follows the pointer.
                        let aspect = Float(size.width / max(size.height, 1))
                        model.style.cameraPanX = min(max(f.panX - dx * aspect, -1), 1)
                        model.style.cameraPanY = min(max(f.panY - dy, -1), 1)
                    } else {
                        // Like turning the scene in your hand: drag right and it turns right.
                        model.style.cameraYawDeg = Style.wrappedYaw(f.yaw - dx * Self.turnPerWidth)
                        model.style.cameraPitchDeg = min(max(f.pitch + dy * Self.tiltPerHeight, -85), 85)
                    }
                }
                .onEnded { _ in end() })
            .simultaneousGesture(MagnifyGesture()
                .onChanged { v in
                    let f = begin()
                    model.style.cameraDistance = min(max(f.distance / Float(max(v.magnification, 0.05)), 0.3), 3)
                }
                .onEnded { _ in end() })
            .help("Drag to fly the camera round · Option-drag to pan · pinch to go closer")
            .allowsHitTesting(!model.isLocked(.video))
    }

    private func begin() -> (yaw: Float, pitch: Float, panX: Float, panY: Float, distance: Float, panning: Bool) {
        if let from { return from }
        model.preview.pause()
        model.checkpoint()
        model.canvasDragging = true
        let s = model.style
        let f = (s.cameraYawDeg, s.cameraPitchDeg, s.cameraPanX, s.cameraPanY, s.cameraDistance, NSEvent.modifierFlags.contains(.option))
        from = f
        return f
    }

    private func end() {
        from = nil
        model.canvasDragging = false
    }
}
