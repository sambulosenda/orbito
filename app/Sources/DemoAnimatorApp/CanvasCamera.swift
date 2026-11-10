import AnimatorKit
import AppKit
import SwiftUI

/// While a custom camera move is selected and the playhead is inside it, the canvas poses the
/// camera: drag to turn round the device, Option-drag to look across it, pinch to zoom. Edits the
/// keyframe at the playhead, adding one there if there isn't one. A device move is posed the same
/// way, but it's the device that turns, moves (Option-drag) and scales, within its own limits.
struct CanvasCamera: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    @State private var start: CameraKeyframe?
    @State private var panning = false
    @State private var zoomStart: Float?
    /// Device moves: how much of the canvas height one unit of Move covers, measured when a drag starts.
    @State private var moveUnit: Float = 0.7

    /// Degrees of turn for dragging across the whole canvas.
    private static let turnPerWidth: Float = 120
    private static let tiltPerHeight: Float = 90

    var body: some View {
        GeometryReader { geo in
            Color.clear
                .contentShape(Rectangle())
                .onHover { inside in
                    if inside { NSCursor.openHand.push() } else { NSCursor.pop() }
                }
                .gesture(DragGesture(minimumDistance: 2)
                    .onChanged { v in drag(v.translation, in: geo.size) }
                    .onEnded { _ in start = nil })
                .simultaneousGesture(MagnifyGesture()
                    .onChanged { v in magnify(Float(v.magnification)) }
                    .onEnded { _ in zoomStart = nil })
                .help(isDevice ? "Drag to turn the device, Option-drag to move it, pinch to scale. Sets the keyframe at the playhead"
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
        }
        .overlay(alignment: .bottom) {
            Label(hint, systemImage: isDevice ? "iphone.gen3" : "video.fill")
                .font(.callout)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .floatingGlass(in: Capsule())
                .padding(.bottom, 64) // above the selection's toolbar, which sits along the bottom edge
                .allowsHitTesting(false)
        }
    }

    private var hint: String {
        let (move, zoom) = isDevice ? ("⌥-drag to move", "pinch to scale") : ("⌥-drag to look across", "pinch to zoom")
        guard let shot = selectedShot, let i = keyIndex(in: shot) else {
            return "Drag to pose the \(isDevice ? "device" : "camera") · \(move) · \(zoom)"
        }
        let n = shot.keys.sorted { $0.at < $1.at }.firstIndex { $0.id == shot.keys[i].id }.map { $0 + 1 } ?? 1
        return "Keyframe \(n) · drag to turn · \(move) · \(zoom)"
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
        let i = shot.keyframe(at: l, snap: snap(shot))
        if start == nil {
            model.preview.pause()
            start = shot.keys[i]
            panning = NSEvent.modifierFlags.contains(.option)
            model.selectedKeyframe = shot.keys[i].id
            if shot.isDevice { moveUnit = Self.moveUnit(preview, scale: shot.keys[i].zoom) }
        }
        guard let from = start else { return }
        change(&shot.keys[i], from)
        shot.keys[i] = Self.clamped(shot.keys[i], device: shot.isDevice)
        model.shots[s] = shot
    }

    /// A keyframe kept within what its sliders allow: the camera's ranges, or the device's wider ones.
    static func clamped(_ key: CameraKeyframe, device: Bool) -> CameraKeyframe {
        var k = key
        func keep(_ v: Float, _ r: ClosedRange<Float>) -> Float { min(max(v, r.lowerBound), r.upperBound) }
        k.yaw = keep(k.yaw, device ? -180...180 : -60...60)
        k.pitch = keep(k.pitch, device ? -90...90 : -45...45)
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
                        device: Bool, unit: Float) -> CameraKeyframe {
        var k = from
        if panning {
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
        guard let top = preview.framePoint(x: 0.5, y: 0), let bottom = preview.framePoint(x: 0.5, y: 1) else { return 0.7 }
        let height = Float(abs(bottom.y - top.y))
        return height > 0.05 ? height / max(scale, 0.05) : 0.7
    }

    private func drag(_ t: CGSize, in size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let dx = Float(t.width / size.width), dy = Float(t.height / size.height)
        let device = isDevice, unit = moveUnit
        editKey { k, from in
            k = Self.dragged(from, dx: dx, dy: dy, aspect: Float(size.width / size.height), panning: panning,
                             device: device, unit: unit)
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

    private func nudge(_ change: @escaping (inout CameraKeyframe) -> Void) {
        editKey { k, _ in change(&k) }
        start = nil
    }
}

private extension CameraShot {
    /// The zoom a new keyframe at `local` would start from.
    func keyframeZoom(at local: Double) -> Float {
        var copy = self
        return copy.keys[copy.keyframe(at: local, snap: 0)].zoom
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
