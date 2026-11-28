import AnimatorBindings
import AnimatorKit
import Foundation

// Scene › Camera › Add Keyframe. The Camera controls show the camera as it is at the playhead:
// the keyframes' camera there, plus the Scene tab's own adjustment on top (style.camera*). Add
// Keyframe keeps that camera as a keyframe at the playhead and clears the adjustment, since its
// values are in the keyframe now. Pressed at another moment, the camera moves between the two.

/// The keyframed camera at a moment: what the Camera controls add to.
struct KeyedCamera: Equatable {
    var yaw: Float = 0
    var pitch: Float = 0
    /// 1 = resting distance; 2 = twice as close.
    var zoom: Float = 1
    var panX: Float = 0
    var panY: Float = 0
    /// Focal length, mm (50 = resting).
    var lens: Float = 50

    static let rest = KeyedCamera()
}

extension CameraKeyframe {
    /// The same camera (time and easing aside).
    func samePose(as o: CameraKeyframe) -> Bool {
        abs(yaw - o.yaw) < 0.01 && abs(pitch - o.pitch) < 0.01 && abs(roll - o.roll) < 0.01
            && abs(zoom - o.zoom) < 0.001 && abs(panX - o.panX) < 0.001 && abs(panY - o.panY) < 0.001
            && abs(lens - o.lens) < 0.01 && abs(focus - o.focus) < 0.001 && abs(blur - o.blur) < 0.001
    }
}

extension CameraShot {
    /// A move Add Keyframe made from the video's start: its first keyframe only copies the next
    /// one, so the camera stays put until the first keyframe you added. It isn't counted, and it
    /// follows that keyframe when that one changes.
    var hasLeadIn: Bool {
        start < 0.001 && keys.count >= 2 && keys[0].at < 0.001 && keys[1].at > 0.001 && keys[0].samePose(as: keys[1])
    }

    /// The keyframes you added (the lead-in not counted).
    var addedKeyCount: Int { keys.count - (hasLeadIn ? 1 : 0) }
}

extension AppModel {
    /// The custom camera move a keyframe at `t` goes into: one that covers `t`, else a held one
    /// that ended before it (it's extended), else none (a new one is made).
    func sceneCameraMoveIndex(at t: Double) -> Int? {
        let custom = shots.indices.filter { !shots[$0].isDevice && shots[$0].kind == .keyframes && !shots[$0].keys.isEmpty }
        if let i = custom.first(where: { t >= shots[$0].start - 0.02 && t <= shots[$0].start + shots[$0].duration + 0.02 }) {
            return i
        }
        return custom
            .filter { shots[$0].hold && shots[$0].start + shots[$0].duration < t }
            .max { shots[$0].start < shots[$1].start }
    }

    /// The keyframed camera move the Scene tab's camera is recorded in at the playhead, if any.
    var sceneCameraMove: CameraShot? {
        sceneCameraMoveIndex(at: max(0, preview.time - preview.trimStart)).map { shots[$0] }
    }

    /// The keyframes' camera at the playhead. Read only while paused: during playback the Camera
    /// controls would otherwise redraw every frame (and nothing is edited while it plays).
    var keyedCameraAtPlayhead: KeyedCamera {
        guard !preview.isPlaying else { return .rest }
        let t = max(0, preview.time - preview.trimStart)
        guard let i = sceneCameraMoveIndex(at: t) else { return .rest }
        let v = sampleCameraMove(mv: shots[i].move, t: t)
        guard v.count >= 6 else { return .rest }
        return KeyedCamera(yaw: v[0], pitch: v[1], zoom: v[2], panX: v[3], panY: v[4], lens: v[5])
    }

    /// Opens the move on the timeline with the keyframe at the playhead chosen in its inspector, so
    /// the list, its values and the canvas all speak of the same one. Off a keyframe: the nearest
    /// one, with the playhead taken to it (as clicking it in the list does).
    func editSceneCameraKeyframes() {
        let t = max(0, preview.time - preview.trimStart)
        guard let i = sceneCameraMoveIndex(at: t) else { return }
        let s = shots[i]
        switchMode(to: .edit)
        select(.shot(s.id))
        let times = s.keys.map { s.start + $0.at * s.duration }
        // The later of two at the same time: the lead-in is a copy of the keyframe after it.
        guard let k = times.indices.min(by: { (abs(times[$0] - t), -$0) < (abs(times[$1] - t), -$1) }) else { return }
        selectedKeyframe = s.keys[k].id
        if abs(times[k] - t) > 1.0 / 30 {
            preview.pause()
            preview.seek(to: preview.trimStart + times[k])
        }
    }

    /// Keeps the camera as it is at the playhead as a keyframe (see above). One undo step.
    func addCameraKeyframe() {
        guard !refuseLocked(.camera) else { return }
        let t = max(0, preview.time - preview.trimStart)
        let st = style
        // The Scene tab's adjustment, put on top of a keyframe's own values.
        func withScene(_ k: inout CameraKeyframe) {
            k.yaw += st.cameraYawDeg
            k.pitch += st.cameraPitchDeg
            k.panX += st.cameraPanX
            k.panY += st.cameraPanY
            k.zoom /= max(0.2, st.cameraDistance)
            k.lens *= max(0.3, st.cameraLens)
        }
        checkpoint()
        if let i = sceneCameraMoveIndex(at: t) {
            var s = shots[i]
            let leadIn = s.hasLeadIn
            var timed = s.keys.map { (key: $0, time: s.start + $0.at * s.duration) }
            // What the move shows at the playhead: its keyframe there, or one between its neighbours.
            var probe = s
            let span = max(s.duration, 1e-6)
            let j = probe.keyframe(at: (t - s.start) / span, snap: 0.05 / span)
            var key = probe.keys[j]
            // Exactly what the picture (and the Camera controls) show at the playhead: between
            // keyframes the camera eases along a curve, which a straight blend of the neighbours
            // would miss, and a playhead a frame off a keyframe isn't quite on its value.
            let v = sampleCameraMove(mv: s.move, t: t)
            if v.count >= 6 {
                key.yaw = v[0]
                key.pitch = v[1]
                key.zoom = v[2]
                key.panX = v[3]
                key.panY = v[4]
                key.lens = v[5]
            }
            withScene(&key)
            var changed: Int
            if let existing = timed.firstIndex(where: { abs($0.time - t) < 0.05 }) {
                key.id = timed[existing].key.id
                key.easing = timed[existing].key.easing
                key.curve = timed[existing].key.curve
                timed[existing].key = key
                changed = existing
            } else {
                key.id = UUID()
                timed.append((key, t))
                changed = timed.count - 1
            }
            let changedID = timed[changed].key.id
            timed.sort { $0.time < $1.time }
            changed = timed.firstIndex { $0.key.id == changedID } ?? changed
            // The lead-in keeps the camera still until the first keyframe you added: it follows
            // that keyframe, unless it's the one you just set (a keyframe at the very start).
            if leadIn, changed != 0, timed.count >= 2 {
                var lead = timed[1].key
                lead.id = timed[0].key.id
                timed[0].key = lead
            }
            let start = min(s.start, t), end = max(s.start + s.duration, t)
            s.start = start
            s.duration = max(0.1, end - start)
            s.keys = timed.map { k, time in
                var k = k
                k.at = (time - start) / s.duration
                return k
            }
            shots[i] = s
        } else {
            // From the video's start: the same camera up to the playhead (a lead-in), held after it.
            var first = CameraKeyframe(at: 0)
            first.easing = .smooth
            withScene(&first)
            var s = CameraShot(kind: .keyframes, start: 0, duration: max(0.1, t))
            if t < 0.05 {
                s.keys = [first]
            } else {
                var here = first
                here.id = UUID()
                here.at = 1
                s.keys = [first, here]
            }
            s.hold = true
            shots.append(s)
        }
        // Its values are in the keyframe now.
        style.cameraYawDeg = 0
        style.cameraPitchDeg = 0
        style.cameraPanX = 0
        style.cameraPanY = 0
        style.cameraDistance = 1
        style.cameraLens = 1
        notify("Camera keyframe at \(formatTime(t + preview.introLead)). Move the playhead, set the camera and add another to animate it.")
    }
}
