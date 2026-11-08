import AnimatorKit
import AppKit
import SwiftUI

/// While a custom camera move is selected and the playhead is inside it, the canvas poses the
/// camera: drag to turn round the device, Option-drag to look across it, pinch to zoom. Edits the
/// keyframe at the playhead, adding one there if there isn't one.
struct CanvasCamera: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    @State private var start: CameraKeyframe?
    @State private var panning = false
    @State private var zoomStart: Float?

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
                .help("Drag to turn the camera, Option-drag to look across, pinch to zoom. Sets the keyframe at the playhead")
                .accessibilityElement()
                .accessibilityLabel("Camera")
                .accessibilityHint("Use the actions to pose the camera at the playhead")
                .accessibilityAction(named: "Turn Left") { nudge { $0.yaw -= 5 } }
                .accessibilityAction(named: "Turn Right") { nudge { $0.yaw += 5 } }
                .accessibilityAction(named: "Tilt Up") { nudge { $0.pitch += 5 } }
                .accessibilityAction(named: "Tilt Down") { nudge { $0.pitch -= 5 } }
                .accessibilityAction(named: "Zoom In") { nudge { $0.zoom *= 1.1 } }
                .accessibilityAction(named: "Zoom Out") { nudge { $0.zoom /= 1.1 } }
        }
        .overlay(alignment: .bottom) {
            Label(hint, systemImage: "video.fill")
                .font(.callout)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(.regularMaterial, in: Capsule())
                .padding(.bottom, 12)
                .allowsHitTesting(false)
        }
    }

    private var hint: String {
        guard let shot = selectedShot, let i = keyIndex(in: shot) else {
            return "Drag to pose the camera · ⌥-drag to look across · pinch to zoom"
        }
        let n = shot.keys.sorted { $0.at < $1.at }.firstIndex { $0.id == shot.keys[i].id }.map { $0 + 1 } ?? 1
        return "Keyframe \(n) · drag to turn · ⌥-drag to look across · pinch to zoom"
    }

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
        }
        guard let from = start else { return }
        change(&shot.keys[i], from)
        let k = shot.keys[i]
        shot.keys[i].yaw = min(max(k.yaw, -60), 60)
        shot.keys[i].pitch = min(max(k.pitch, -45), 45)
        shot.keys[i].zoom = min(max(k.zoom, 0.5), 4)
        shot.keys[i].panX = min(max(k.panX, -0.5), 0.5)
        shot.keys[i].panY = min(max(k.panY, -0.5), 0.5)
        model.shots[s] = shot
    }

    private func drag(_ t: CGSize, in size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let dx = Float(t.width / size.width), dy = Float(t.height / size.height)
        editKey { k, from in
            if panning {
                // The device follows the pointer: looking left moves it right.
                k.panX = from.panX - dx * Float(size.width / size.height) / k.zoom
                k.panY = from.panY - dy / k.zoom
            } else {
                // Like turning the device in your hand: drag right and it turns to the right.
                k.yaw = ((from.yaw - dx * Self.turnPerWidth) * 2).rounded() / 2
                k.pitch = ((from.pitch + dy * Self.tiltPerHeight) * 2).rounded() / 2
            }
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
