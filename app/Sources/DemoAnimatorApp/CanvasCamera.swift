import AnimatorKit
import AppKit
import SwiftUI

/// While a custom camera move is selected and the playhead is inside it, the canvas poses the
/// camera: drag to turn round the device, Option-drag to look across it, pinch to zoom. Edits the
/// keyframe at the playhead, adding one there if there isn't one. A device move is posed the same
/// way, but it's the device that turns, moves (Option-drag), rolls (Shift-drag or a two-finger
/// twist) and scales, within its own limits, and the canvas draws the path its centre takes.
struct CanvasCamera: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    @State private var start: CameraKeyframe?
    @State private var panning = false
    @State private var rolling = false
    @State private var rollStart: Float?
    @State private var zoomStart: Float?
    /// Device moves: how much of the canvas height one unit of Move covers, measured when a drag starts.
    @State private var moveUnit: Float = 0.7
    @State private var gizmoHovering = false

    /// Degrees of turn for dragging across the whole canvas.
    private static let turnPerWidth: Float = 120
    private static let tiltPerHeight: Float = 90

    var body: some View {
        GeometryReader { geo in
            Color.clear
                .contentShape(Rectangle())
                .hoverCursor(.openHand)
                .gesture(DragGesture(minimumDistance: 2)
                    .onChanged { v in model.canvasDragging = true; drag(v.translation, in: geo.size) }
                    .onEnded { _ in start = nil; model.canvasDragging = false })
                .simultaneousGesture(MagnifyGesture()
                    .onChanged { v in magnify(Float(v.magnification)) }
                    .onEnded { _ in zoomStart = nil })
                .simultaneousGesture(RotateGesture()
                    .onChanged { v in twist(Float(v.rotation.degrees)) }
                    .onEnded { _ in rollStart = nil })
                .help(isDevice ? "Drag a ring to turn the device round that axis, an arrow to move it; or drag anywhere to turn it, Option-drag to move it, Shift-drag or twist to roll it, pinch to scale. Sets the keyframe at the playhead"
                               : "Drag to turn the camera, Option-drag to look across, pinch to zoom. Sets the keyframe at the playhead")
                .accessibilityElement()
                .accessibilityLabel(isDevice ? "Device" : "Camera")
                .accessibilityHint(isDevice ? "Use the actions to pose the device at the playhead" : "Use the actions to pose the camera at the playhead")
                .accessibilityAction(named: "Turn Left") { nudge { $0.yaw -= 5 } }
                .accessibilityAction(named: "Turn Right") { nudge { $0.yaw += 5 } }
                .accessibilityAction(named: "Tilt Up") { nudge { $0.pitch += 5 } }
                .accessibilityAction(named: "Tilt Down") { nudge { $0.pitch -= 5 } }
                .accessibilityAction(named: "Zoom In") { nudge { $0.zoom *= 1.1 } }
                .accessibilityAction(named: "Zoom Out") { nudge { $0.zoom /= 1.1 } }
            // A device move: the same rings and arrows as the resting device, setting the keyframe
            // at the playhead (one is made there if there isn't one).
            if let shot = selectedShot, shot.isDevice, !model.isLocked(.video) {
                let k = shot.poseKey(at: min(max(local(shot), 0), 1))
                DeviceGizmo(preview: preview, size: geo.size, track: shot.deviceTrack,
                            pose: GizmoPose(pitch: k.pitch, yaw: k.yaw, roll: k.roll), keyframing: true,
                            began: { model.canvasDragging = true },
                            changed: { p in editKey { key, _ in key.pitch = p.pitch; key.yaw = p.yaw; key.roll = p.roll } },
                            moved: { t in
                                let dx = Float(t.width / geo.size.width), dy = Float(t.height / geo.size.height)
                                let unit = moveUnit, aspect = Float(geo.size.width / geo.size.height)
                                editKey { key, from in
                                    key = Self.dragged(from, dx: dx, dy: dy, aspect: aspect, panning: true, device: true, unit: unit)
                                }
                            },
                            ended: { start = nil; model.canvasDragging = false },
                            hovering: $gizmoHovering)
            }
            // Over the posing layer, so a keyframe's dot takes the click; the rest lets drags through.
            if let shot = selectedShot, shot.movesMainDevice {
                DevicePath(preview: preview, shot: shot, size: geo.size)
            }
        }
        .overlay(alignment: .bottom) {
            CameraPoseHint(preview: preview, shot: selectedShot)
        }
    }

    private var isDevice: Bool { selectedShot?.isDevice ?? false }

    private var shotIndex: Int? { model.shots.firstIndex { $0.id == model.selectedShot } }
    private var selectedShot: CameraShot? { shotIndex.map { model.shots[$0] } }

    /// Where the playhead is through the move (0...1).
    private func local(_ shot: CameraShot) -> Double {
        (preview.time - preview.trimStart - shot.start) / max(shot.duration, 0.01)
    }

    /// One frame either side of a keyframe counts as on it.
    private func snap(_ shot: CameraShot) -> Double { (1.0 / 30) / max(shot.duration, 0.01) }

    private func keyIndex(in shot: CameraShot) -> Int? {
        let l = local(shot)
        return shot.keys.indices.first { abs(shot.keys[$0].at - l) <= snap(shot) }
    }

    /// The keyframe at the playhead, made if needed and selected in the inspector.
    private func editKey(_ change: (inout CameraKeyframe, CameraKeyframe) -> Void) {
        guard let s = shotIndex else { return }
        var shot = model.shots[s]
        let l = min(max(local(shot), 0), 1)
        // Only what the drag changes gets keyed here: the other values keep their own timing.
        let i = shot.touchKey(at: l, snap: snap(shot))
        if start == nil {
            model.preview.pause()
            start = shot.keys[i]
            panning = NSEvent.modifierFlags.contains(.option)
            rolling = shot.isDevice && !panning && NSEvent.modifierFlags.contains(.shift)
            model.selectedKeyframe = shot.keys[i].id
            if shot.isDevice {
                let m = model
                moveUnit = Self.moveUnit(scale: shot.keys[i].zoom) { m.devicePoint(for: shot, x: $0, y: $1) }
            }
        }
        guard let from = start else { return }
        change(&shot.keys[i], from)
        shot.keys[i] = Self.clamped(shot.keys[i], device: shot.isDevice)
        for c in CameraChannel.allCases where abs(shot.keys[i][keyPath: c.keyPath] - from[keyPath: c.keyPath]) > 1e-5 {
            shot.keys[i].keyed |= c.bit
        }
        shot.settle()
        model.shots[s] = shot
    }

    /// A keyframe kept within what its sliders allow: the camera's ranges, or the device's wider ones.
    static func clamped(_ key: CameraKeyframe, device: Bool) -> CameraKeyframe {
        var k = key
        func keep(_ v: Float, _ r: ClosedRange<Float>) -> Float { min(max(v, r.lowerBound), r.upperBound) }
        k.yaw = keep(k.yaw, device ? -180...180 : -360...360)
        k.pitch = keep(k.pitch, device ? -90...90 : -85...85)
        k.roll = keep(k.roll, device ? -180...180 : -30...30)
        k.zoom = keep(k.zoom, device ? 0.3...2.5 : 0.5...4)
        k.panX = keep(k.panX, device ? -1.5...1.5 : -0.5...0.5)
        k.panY = keep(k.panY, device ? -1...1 : -0.5...0.5)
        return k
    }

    /// `from` after a drag of (dx, dy), in canvas widths and heights. Either way the picture
    /// follows the hand: the camera goes the other way round the device, the device itself turns
    /// and moves with the pointer, so the two read the same keyframe fields with opposite signs.
    /// `unit` is the canvas height one unit of the device's Move covers.
    static func dragged(_ from: CameraKeyframe, dx: Float, dy: Float, aspect: Float, panning: Bool,
                        rolling: Bool = false, device: Bool, unit: Float) -> CameraKeyframe {
        var k = from
        if rolling {
            // Drag right and the device rolls clockwise.
            k.roll = ((from.roll + dx * turnPerWidth) * 2).rounded() / 2
        } else if panning {
            if device {
                k.panX = from.panX + dx * aspect / max(unit, 0.05)
                k.panY = from.panY + dy / max(unit, 0.05)
            } else {
                // The device follows the pointer: looking left moves it right.
                k.panX = from.panX - dx * aspect / from.zoom
                k.panY = from.panY - dy / from.zoom
            }
        } else {
            // Like turning the device in your hand: drag right and it turns to the right.
            let turn = dx * turnPerWidth
            k.yaw = ((device ? from.yaw + turn : from.yaw - turn) * 2).rounded() / 2
            k.pitch = ((from.pitch + dy * tiltPerHeight) * 2).rounded() / 2
        }
        return k
    }

    /// The canvas height one unit of a device move's Move covers: the device's height on screen
    /// at Scale 1 (Move is in device heights and doesn't grow with Scale).
    static func moveUnit(_ preview: PreviewController, scale: Float) -> Float {
        moveUnit(scale: scale) { preview.framePoint(x: $0, y: $1) }
    }

    static func moveUnit(scale: Float, point: (Float, Float) -> CGPoint?) -> Float {
        guard let top = point(0.5, 0), let bottom = point(0.5, 1) else { return 0.7 }
        let height = Float(abs(bottom.y - top.y))
        return height > 0.05 ? height / max(scale, 0.05) : 0.7
    }

    private func drag(_ t: CGSize, in size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let dx = Float(t.width / size.width), dy = Float(t.height / size.height)
        let device = isDevice, unit = moveUnit
        editKey { k, from in
            k = Self.dragged(from, dx: dx, dy: dy, aspect: Float(size.width / size.height), panning: panning,
                             rolling: rolling, device: device, unit: unit)
        }
    }

    private func magnify(_ m: Float) {
        guard let s = shotIndex else { return }
        if zoomStart == nil {
            let shot = model.shots[s]
            let i = keyIndex(in: shot)
            zoomStart = i.map { shot.keys[$0].zoom } ?? shot.keyframeZoom(at: min(max(local(shot), 0), 1))
        }
        guard let z0 = zoomStart else { return }
        editKey { k, _ in k.zoom = ((z0 * m) * 100).rounded() / 100 }
        start = nil
    }

    /// A two-finger twist rolls the device with the fingers (clockwise is positive, as Roll is).
    private func twist(_ degrees: Float) {
        guard isDevice, let s = shotIndex else { return }
        if rollStart == nil {
            let shot = model.shots[s]
            rollStart = shot.poseKey(at: min(max(local(shot), 0), 1)).roll
        }
        guard let r0 = rollStart else { return }
        editKey { k, _ in k.roll = ((r0 + degrees) * 2).rounded() / 2 }
        start = nil
    }

    private func nudge(_ change: @escaping (inout CameraKeyframe) -> Void) {
        editKey { k, _ in change(&k) }
        start = nil
    }
}

private extension CameraShot {
    /// The pose a new keyframe at `local` would start from.
    func poseKey(at local: Double) -> CameraKeyframe {
        framing(at: local)
    }

    /// The zoom a new keyframe at `local` would start from.
    func keyframeZoom(at local: Double) -> Float { poseKey(at: local).zoom }
}

/// A device move's path on the canvas: where the device's centre travels through the move, with
/// a dot at each keyframe (the selected one in the accent colour). Click a dot to go to that
/// keyframe. Hidden when the device only turns on the spot.
private struct DevicePath: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    let shot: CameraShot
    let size: CGSize

    var body: some View {
        let line = (0...48).compactMap { point(at: Double($0) / 48) }
        let (xs, ys) = (line.map(\.x), line.map(\.y))
        ZStack {
            if line.count > 2, let x0 = xs.min(), let x1 = xs.max(), let y0 = ys.min(), let y1 = ys.max(),
               max(x1 - x0, y1 - y0) > 12 {
                // White dots on a dark casing, so the path reads over a white screen and a dark backdrop alike.
                let path = Path { $0.addLines(line) }
                path.stroke(.black.opacity(0.55), style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round, dash: [0.1, 7]))
                    .allowsHitTesting(false)
                path.stroke(.white, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round, dash: [0.1, 7]))
                    .allowsHitTesting(false)
                ForEach(Array(shot.keys.sorted { $0.at < $1.at }.enumerated()), id: \.element.id) { n, key in
                    if let p = point(at: key.at) {
                        let selected = key.id == model.selectedKeyframe
                        Circle()
                            .fill(selected ? Color.accentColor : .white)
                            .overlay(Circle().strokeBorder(.black.opacity(0.6), lineWidth: 1.5))
                            .frame(width: selected ? 14 : 11, height: selected ? 14 : 11)
                            .frame(width: 24, height: 24) // a comfortable target round the dot
                            .contentShape(Circle())
                            .onTapGesture { go(to: key) }
                            .position(p)
                            .help("Keyframe \(n + 1): click to go to it")
                            .accessibilityElement()
                            .accessibilityLabel("Keyframe \(n + 1)")
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction { go(to: key) }
                    }
                }
            }
        }
        .frame(width: size.width, height: size.height)
    }

    /// Selects the keyframe and shows its pose.
    private func go(to key: CameraKeyframe) {
        model.selectedKeyframe = key.id
        preview.pause()
        preview.seek(to: preview.trimStart + shot.start + key.at * shot.duration)
    }

    /// The device's centre in the canvas at `local` (0...1 through the move).
    private func point(at local: Double) -> CGPoint? {
        guard let f = preview.framePoint(at: shot.start + local * shot.duration, x: 0.5, y: 0.5) else { return nil }
        return CGPoint(x: f.x * size.width, y: f.y * size.height)
    }
}

/// Isolates playhead-dependent keyframe hint text so 60 fps playback doesn't invalidate CanvasCamera's gesture layer.
private struct CameraPoseHint: View {
    let preview: PreviewController
    let shot: CameraShot?

    private var isDevice: Bool { shot?.isDevice ?? false }

    private var text: String {
        let (move, zoom) = isDevice ? ("rings turn it · arrows move it", "pinch to scale") : ("⌥-drag to look across", "pinch to zoom")
        guard let shot else {
            return "Drag to pose the \(isDevice ? "device" : "camera") · \(move) · \(zoom)"
        }
        let local = (preview.time - preview.trimStart - shot.start) / max(shot.duration, 0.01)
        let snap = (1.0 / 30) / max(shot.duration, 0.01)
        guard let i = shot.keys.indices.first(where: { abs(shot.keys[$0].at - local) <= snap }) else {
            return "Drag to pose the \(isDevice ? "device" : "camera") · \(move) · \(zoom)"
        }
        let n = shot.keys.sorted { $0.at < $1.at }.firstIndex { $0.id == shot.keys[i].id }.map { $0 + 1 } ?? 1
        return "Keyframe \(n) · drag to turn · \(move) · \(zoom)"
    }

    var body: some View {
        Label(text, systemImage: isDevice ? "iphone.gen3" : "video.fill")
            .font(.callout)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .floatingGlass(in: Capsule())
            .padding(.bottom, 64) // above the selection's toolbar, which sits along the bottom edge
            .allowsHitTesting(false)
    }
}

extension AppModel {
    /// The canvas poses the camera while a custom move is selected and the playhead is inside it.
    var posingCamera: Bool {
        guard let shot = shots.first(where: { $0.id == selectedShot }), shot.kind == .keyframes else { return false }
        let local = preview.time - preview.trimStart - shot.start
        return local >= -0.001 && local <= shot.duration + 0.001
    }
}
