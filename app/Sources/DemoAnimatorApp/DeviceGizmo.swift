import AnimatorKit
import AppKit
import SwiftUI

/// The device's angles, in degrees: tilt about X, turn about Y, roll about Z.
struct GizmoPose: Equatable {
    var pitch: Float
    var yaw: Float
    var roll: Float

    static let pitchRange: ClosedRange<Float> = -90...90
    static let yawRange: ClosedRange<Float> = -180...180
    static let rollRange: ClosedRange<Float> = -180...180

    func clamped() -> GizmoPose {
        func keep(_ v: Float, _ r: ClosedRange<Float>) -> Float { min(max(v, r.lowerBound), r.upperBound) }
        return GizmoPose(pitch: keep(pitch, Self.pitchRange), yaw: keep(yaw, Self.yawRange), roll: keep(roll, Self.rollRange))
    }
}

/// What a press on the gizmo takes hold of.
enum GizmoHandle: Equatable {
    case tilt, turn, roll, free, moveX, moveY, move

    var isMove: Bool { self == .moveX || self == .moveY || self == .move }

    var name: String {
        switch self {
        case .tilt: "Tilt"
        case .turn: "Turn"
        case .roll: "Roll"
        case .free: "Turn freely"
        case .moveX: "Move across"
        case .moveY: "Move up or down"
        case .move: "Move"
        }
    }
}

/// The axis colours, shared with the inspector's X, Y and Z.
enum GizmoColor {
    static let x = Color(red: 0.95, green: 0.27, blue: 0.27)
    static let y = Color(red: 0.30, green: 0.80, blue: 0.36)
    static let z = Color(red: 0.16, green: 0.50, blue: 1.0)
    static let centre = Color(red: 0.55, green: 0.75, blue: 1.0)
}

/// Where the gizmo sits on the canvas: the device's centre, the way its own across axis points
/// on screen, and a radius from its width. Read from where the device is drawn right now, so the
/// rings follow it through camera moves and turns.
struct GizmoGeometry {
    let centre: CGPoint
    /// The device's across axis on screen (unit), and its down axis (a quarter turn clockwise).
    let across: CGVector
    let down: CGVector
    let radius: CGFloat

    @MainActor init?(preview: PreviewController, size: CGSize) {
        self.init(size: size) { preview.framePoint(x: $0, y: $1) }
    }

    /// `point`: where a point of the device's screen (0...1 each way) is, in 0...1 of the canvas.
    init?(size: CGSize, point: (Float, Float) -> CGPoint?) {
        guard let c = point(0.5, 0.5), let r = point(1, 0.5) else { return nil }
        let centre = CGPoint(x: c.x * size.width, y: c.y * size.height)
        let right = CGPoint(x: r.x * size.width, y: r.y * size.height)
        let dx = right.x - centre.x, dy = right.y - centre.y
        let half = hypot(dx, dy)
        guard half > 4 else { return nil }
        self.centre = centre
        across = CGVector(dx: dx / half, dy: dy / half)
        down = CGVector(dx: -across.dy, dy: across.dx)
        radius = min(max(half * 0.95, 46), 160)
    }

    /// The on-screen angle of the device's across axis.
    var angle: CGFloat { atan2(across.dy, across.dx) }

    /// A ring as an ellipse round the centre: `a` along the across axis, `b` along the down axis.
    func ellipse(a: CGFloat, b: CGFloat, samples: Int = 96) -> [CGPoint] {
        (0...samples).map { i in
            let t = CGFloat(i) / CGFloat(samples) * 2 * .pi
            let u = cos(t) * a, v = sin(t) * b
            return CGPoint(x: centre.x + across.dx * u + down.dx * v, y: centre.y + across.dy * u + down.dy * v)
        }
    }

    /// The three rings for `pose`: each the circle its axis turns round, as seen with the device's
    /// own turn and tilt (flattened, never to a line, so it can still be caught).
    func rings(for pose: GizmoPose) -> [(GizmoHandle, [CGPoint])] {
        let r = radius
        let flatTurn = max(0.22, abs(sin(CGFloat(pose.pitch) * .pi / 180)))
        let flatTilt = max(0.22, abs(sin(CGFloat(pose.yaw) * .pi / 180)))
        return [
            (.roll, ellipse(a: r, b: r)),
            (.turn, ellipse(a: r * 0.84, b: r * 0.84 * flatTurn)),
            (.tilt, ellipse(a: r * 0.84 * flatTilt, b: r * 0.84)),
        ]
    }

    var arrowLength: CGFloat { radius * 1.4 }
    var acrossTip: CGPoint { CGPoint(x: centre.x + across.dx * arrowLength, y: centre.y + across.dy * arrowLength) }
    var upTip: CGPoint { CGPoint(x: centre.x - down.dx * arrowLength, y: centre.y - down.dy * arrowLength) }

    /// The handle at `p`, if any: arrows first, then the centre dot, the nearest ring, and inside
    /// the roll ring a free turn.
    func handle(at p: CGPoint, pose: GizmoPose) -> GizmoHandle? {
        func dist(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
        func toSegment(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
            let vx = b.x - a.x, vy = b.y - a.y
            let t = max(0, min(1, ((p.x - a.x) * vx + (p.y - a.y) * vy) / max(vx * vx + vy * vy, 0.001)))
            return dist(p, CGPoint(x: a.x + vx * t, y: a.y + vy * t))
        }
        let shaftStart = radius * 1.02
        let acrossFrom = CGPoint(x: centre.x + across.dx * shaftStart, y: centre.y + across.dy * shaftStart)
        let upFrom = CGPoint(x: centre.x - down.dx * shaftStart, y: centre.y - down.dy * shaftStart)
        if toSegment(acrossFrom, acrossTip) < 10 { return .moveX }
        if toSegment(upFrom, upTip) < 10 { return .moveY }
        if dist(p, centre) < 11 { return .move }
        var best: (GizmoHandle, CGFloat)?
        for (h, pts) in rings(for: pose) {
            let d = pts.map { dist($0, p) }.min() ?? .infinity
            if d < 8, d < (best?.1 ?? .infinity) { best = (h, d) }
        }
        if let best { return best.0 }
        if dist(p, centre) < radius { return .free }
        return nil
    }

    /// The area the gizmo takes clicks in: its ring and its two arrows.
    var hitShape: Path {
        var p = Path(ellipseIn: CGRect(x: centre.x - radius - 9, y: centre.y - radius - 9, width: 2 * (radius + 9), height: 2 * (radius + 9)))
        for tip in [acrossTip, upTip] {
            p.addEllipse(in: CGRect(x: tip.x - 12, y: tip.y - 12, width: 24, height: 24))
            let mid = CGPoint(x: (tip.x + centre.x) / 2, y: (tip.y + centre.y) / 2)
            let len = hypot(tip.x - centre.x, tip.y - centre.y)
            let ang = atan2(tip.y - centre.y, tip.x - centre.x)
            p.addPath(Path(CGRect(x: -len / 2, y: -10, width: len, height: 20))
                .applying(CGAffineTransform(rotationAngle: ang))
                .applying(CGAffineTransform(translationX: mid.x, y: mid.y)))
        }
        return p
    }

    /// The pose after dragging `handle` by `t` (points) from `start`, the pointer having gone
    /// from `from` to `to`. A radius of drag is a radian of turn, about a degree a point at the
    /// usual size; the device follows the hand: drag right and it turns right, drag down and
    /// its top comes towards you.
    func pose(dragging handle: GizmoHandle, from start: GizmoPose, by t: CGSize, pointer from: CGPoint, to: CGPoint,
              snap: Bool) -> GizmoPose {
        let along = t.width * across.dx + t.height * across.dy
        let downwards = t.width * down.dx + t.height * down.dy
        let perRadius = Float(180 / Double.pi) / Float(radius)
        var p = start
        switch handle {
        case .turn: p.yaw = start.yaw + Float(along) * perRadius
        case .tilt: p.pitch = start.pitch - Float(downwards) * perRadius
        case .free:
            p.yaw = start.yaw + Float(along) * perRadius
            p.pitch = start.pitch - Float(downwards) * perRadius
        case .roll:
            let a0 = atan2(from.y - centre.y, from.x - centre.x), a1 = atan2(to.y - centre.y, to.x - centre.x)
            var d = a1 - a0
            while d > .pi { d -= 2 * .pi }
            while d < -.pi { d += 2 * .pi }
            p.roll = start.roll + Float(d * 180 / .pi)
        case .moveX, .moveY, .move: break
        }
        func round(_ v: Float) -> Float { snap ? (v / 15).rounded() * 15 : (v * 2).rounded() / 2 }
        if handle != .roll { p.yaw = round(p.yaw); p.pitch = round(p.pitch) } else { p.roll = round(p.roll) }
        return p.clamped()
    }

    /// For the arrows: the drag kept to the arrow's own line.
    func constrained(_ t: CGSize, to handle: GizmoHandle) -> CGSize {
        let axis: CGVector
        switch handle {
        case .moveX: axis = across
        case .moveY: axis = down
        default: return t
        }
        let s = t.width * axis.dx + t.height * axis.dy
        return CGSize(width: axis.dx * s, height: axis.dy * s)
    }
}

/// Rings, arrows and a centre dot on the device, as in Matte and 3D apps: drag a ring to turn the
/// device round that one axis, inside the rings to turn it freely, an arrow to move it along it,
/// the dot to move it anywhere. Shift snaps angles to 15°; double-click a ring to straighten that
/// axis. Whoever shows it says what the pose and moves change: the device's resting pose, or the
/// keyframe at the playhead of a device move.
struct DeviceGizmo: View {
    let preview: PreviewController
    let size: CGSize
    /// Which device it's on: the main one, or an extra device track.
    var track: UUID? = nil
    let pose: GizmoPose
    /// A keyframe is being set (a device move): marked, so it's clear the change is timed.
    var keyframing = false
    let began: () -> Void
    let changed: (GizmoPose) -> Void
    /// A move by this much (points on the canvas) since the drag began.
    let moved: (CGSize) -> Void
    let ended: () -> Void
    @Binding var hovering: Bool

    /// The handle held, the pose and the gizmo's place when it was taken: the drag is measured
    /// against where the device was then, not where it's turned to since (which would chase itself).
    @State private var held: (handle: GizmoHandle, start: GizmoPose, from: CGPoint, geometry: GizmoGeometry)?
    @State private var hovered: GizmoHandle?

    var body: some View {
        if let g = GizmoGeometry(size: size, point: { x, y in
            if let track { return preview.extraFramePoint(trackID: track, x: x, y: y) }
            return preview.framePoint(x: x, y: y)
        }) {
            let active = held?.handle ?? hovered
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in draw(g, active: active, in: &ctx) }
                    .allowsHitTesting(false)
                Color.clear
                    .contentShape(g.hitShape)
                    .onContinuousHover(coordinateSpace: .local) { phase in
                        switch phase {
                        case .active(let p):
                            hovering = true
                            let h = g.handle(at: p, pose: pose)
                            if h != hovered { hovered = h; cursor(for: h) }
                        case .ended:
                            hovering = false
                            hovered = nil
                            NSCursor.arrow.set()
                        }
                    }
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .local)
                        .onChanged { v in drag(v, g) }
                        .onEnded { _ in
                            if held != nil { ended() }
                            held = nil
                        })
                    .simultaneousGesture(SpatialTapGesture(count: 2, coordinateSpace: .local).onEnded { v in straighten(at: v.location, g) })
                    .help(hovered.map { help(for: $0) } ?? "")
                    .accessibilityElement()
                    .accessibilityLabel("Device handles")
                    .accessibilityAction(named: "Turn Left") { nudge { $0.yaw -= 5 } }
                    .accessibilityAction(named: "Turn Right") { nudge { $0.yaw += 5 } }
                    .accessibilityAction(named: "Tilt Up") { nudge { $0.pitch += 5 } }
                    .accessibilityAction(named: "Tilt Down") { nudge { $0.pitch -= 5 } }
                    .accessibilityAction(named: "Roll Left") { nudge { $0.roll -= 5 } }
                    .accessibilityAction(named: "Roll Right") { nudge { $0.roll += 5 } }
                if let held, !held.handle.isMove {
                    readout(held.handle)
                        .position(x: g.centre.x, y: max(16, g.centre.y - g.radius - 24))
                        .allowsHitTesting(false)
                }
            }
        }
    }

    private func drag(_ v: DragGesture.Value, _ g: GizmoGeometry) {
        if held == nil {
            guard let h = g.handle(at: v.startLocation, pose: pose) else { return }
            held = (h, pose, v.startLocation, g)
            began()
        }
        guard let held else { return }
        let g = held.geometry
        if held.handle.isMove {
            moved(g.constrained(v.translation, to: held.handle))
        } else {
            let snap = NSEvent.modifierFlags.contains(.shift)
            let next = g.pose(dragging: held.handle, from: held.start, by: v.translation, pointer: held.from, to: v.location, snap: snap)
            if next != pose { changed(next) }
        }
    }

    private func straighten(at p: CGPoint, _ g: GizmoGeometry) {
        guard let h = g.handle(at: p, pose: pose), !h.isMove else { return }
        var next = pose
        switch h {
        case .tilt: next.pitch = 0
        case .turn: next.yaw = 0
        case .roll: next.roll = 0
        case .free: next.pitch = 0; next.yaw = 0
        default: break
        }
        guard next != pose else { return }
        began()
        changed(next)
        ended()
    }

    private func nudge(_ change: (inout GizmoPose) -> Void) {
        var next = pose
        change(&next)
        began()
        changed(next.clamped())
        ended()
    }

    private func cursor(for h: GizmoHandle?) {
        switch h {
        case nil: NSCursor.arrow.set()
        case .moveX: NSCursor.resizeLeftRight.set()
        case .moveY: NSCursor.resizeUpDown.set()
        case .move: NSCursor.openHand.set()
        default: NSCursor.pointingHand.set()
        }
    }

    private func help(for h: GizmoHandle) -> String {
        switch h {
        case .tilt, .turn, .roll: "Drag to \(h.name.lowercased()) the device · Shift snaps to 15° · double-click to straighten"
        case .free: "Drag to turn the device freely · Shift snaps to 15° · double-click to face it forward"
        case .moveX, .moveY: "Drag to move the device along the arrow"
        case .move: "Drag to move the device"
        }
    }

    private func readout(_ h: GizmoHandle) -> some View {
        func deg(_ v: Float) -> String { v == v.rounded() ? "\(Int(v))°" : String(format: "%.1f°", v) }
        let text: String = switch h {
        case .tilt: "Tilt \(deg(pose.pitch))"
        case .turn: "Turn \(deg(pose.yaw))"
        case .roll: "Roll \(deg(pose.roll))"
        default: "Turn \(deg(pose.yaw)) · Tilt \(deg(pose.pitch))"
        }
        return HStack(spacing: 5) {
            if keyframing { Image(systemName: "diamond.fill").font(.system(size: 8)).foregroundStyle(Color.accentColor) }
            Text(text).font(.system(size: 11.5, weight: .semibold)).monospacedDigit()
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .floatingGlass(in: Capsule())
    }

    private func draw(_ g: GizmoGeometry, active: GizmoHandle?, in ctx: inout GraphicsContext) {
        let dim = active != nil
        func strength(_ h: GizmoHandle) -> Double { active == nil ? 0.95 : (active == h ? 1 : 0.35) }
        func width(_ h: GizmoHandle) -> CGFloat { active == h ? 4 : 2.5 }
        let shadow = GraphicsContext.Shading.color(.black.opacity(0.35))

        // A faint disc for the free turn, stronger when it's the one held.
        let disc = Path(ellipseIn: CGRect(x: g.centre.x - g.radius, y: g.centre.y - g.radius, width: 2 * g.radius, height: 2 * g.radius))
        ctx.fill(disc, with: .color(.white.opacity(active == .free ? 0.16 : (dim ? 0.03 : 0.06))))

        let colours: [GizmoHandle: Color] = [.tilt: GizmoColor.x, .turn: GizmoColor.y, .roll: GizmoColor.z]
        for (h, pts) in g.rings(for: pose) {
            var path = Path()
            path.addLines(pts)
            ctx.stroke(path, with: shadow, lineWidth: width(h) + 1.5)
            ctx.stroke(path, with: .color(colours[h]!.opacity(strength(h))), lineWidth: width(h))
        }

        func arrow(to tip: CGPoint, colour: Color, handle: GizmoHandle) {
            let start = CGPoint(x: g.centre.x + (tip.x - g.centre.x) * 0.1, y: g.centre.y + (tip.y - g.centre.y) * 0.1)
            let ang = atan2(tip.y - g.centre.y, tip.x - g.centre.x)
            let head: CGFloat = active == handle ? 15 : 12
            let base = CGPoint(x: tip.x - cos(ang) * head, y: tip.y - sin(ang) * head)
            var shaft = Path()
            shaft.move(to: start)
            shaft.addLine(to: base)
            var cone = Path()
            cone.move(to: tip)
            cone.addLine(to: CGPoint(x: base.x + cos(ang + .pi / 2) * head * 0.5, y: base.y + sin(ang + .pi / 2) * head * 0.5))
            cone.addLine(to: CGPoint(x: base.x + cos(ang - .pi / 2) * head * 0.5, y: base.y + sin(ang - .pi / 2) * head * 0.5))
            cone.closeSubpath()
            let s = active == nil || active == handle || active == .move ? 1.0 : 0.35
            ctx.stroke(shaft, with: shadow, lineWidth: (active == handle ? 4 : 3) + 1.5)
            ctx.stroke(shaft, with: .color(colour.opacity(s)), lineWidth: active == handle ? 4 : 3)
            ctx.fill(cone, with: .color(colour.opacity(s)))
        }
        arrow(to: g.acrossTip, colour: GizmoColor.x, handle: .moveX)
        arrow(to: g.upTip, colour: GizmoColor.y, handle: .moveY)

        let dotR: CGFloat = active == .move ? 9 : 7
        let dot = Path(ellipseIn: CGRect(x: g.centre.x - dotR, y: g.centre.y - dotR, width: 2 * dotR, height: 2 * dotR))
        ctx.fill(dot, with: .color(GizmoColor.centre))
        ctx.stroke(dot, with: .color(.white.opacity(0.9)), lineWidth: 1.5)
    }
}
