import AnimatorKit
import AppKit

/// The director: one flowing camera move across the whole video, built from where the taps are.
/// The camera arrives at each tapped spot just before the tap, drifts toward the next, and
/// settles back at the end. Without taps it tours the top, middle and bottom of the screen.
extension AppModel {
    /// Spots to visit: (edited time, x, y in the displayed video, 0..1), at most one per
    /// `spacing` seconds.
    private func directorBeats(spacing: Double) -> [(t: Double, x: Float, y: Float)] {
        let t0 = preview.trimStart, t1 = preview.trimEnd
        var out: [(t: Double, x: Float, y: Float)] = []
        for track in editedTouches.tracks.sorted(by: { $0.begin < $1.begin }) {
            guard let p = track.points.first else { continue }
            let t = Double(p.t)
            guard t >= t0 + 0.6, t <= t1 - 0.8 else { continue }
            if let last = out.last, t - last.t < spacing { continue }
            out.append((t, p.x, p.y))
        }
        if out.isEmpty {
            // A tour: top, middle, bottom of the screen, spread over the video.
            let len = t1 - t0
            guard len > 3 else { return [] }
            out = [(t0 + len * 0.25, 0.5, 0.22), (t0 + len * 0.5, 0.5, 0.5), (t0 + len * 0.75, 0.5, 0.78)]
        }
        return out
    }

    /// Replaces the camera moves (not device moves) with one directed move. One undo step.
    func directCamera() {
        guard !refuseLocked(.camera) else { return }
        let beats = directorBeats(spacing: 1.4)
        guard !beats.isEmpty else { NSSound.beep(); return }
        checkpoint()
        let t0 = preview.trimStart
        let start = 0.0, end = max(1, preview.trimEnd - t0)
        let aspect = preview.videoSize.height > 0 ? Float(preview.videoSize.width / preview.videoSize.height) : 0.46
        // The screen is about 94% of the device's height; pan is in device heights.
        let screenH: Float = 0.94
        func key(_ t: Double) -> CameraKeyframe {
            var k = CameraKeyframe(at: (t - start) / (end - start))
            k.easing = .smooth
            return k
        }
        var keys = [key(start)]
        for (i, b) in beats.enumerated() {
            let arrive = max(start + 0.3, b.t - t0 - 0.35)
            var k = key(arrive)
            k.panX = (b.x - 0.5) * screenH * aspect
            k.panY = (b.y - 0.5) * screenH
            k.zoom = 2.1
            // Alternate sides so each shot is a new angle, never the same framing nudged.
            k.yaw = i % 2 == 0 ? 12 : -12
            k.pitch = 5
            k.blur = 0.35
            keys.append(k)
            // Drift a little while the tap plays, then move on.
            var hold = key(min(end - 0.4, b.t - t0 + 0.6))
            hold.panX = k.panX
            hold.panY = k.panY
            hold.zoom = 2.2
            hold.yaw = k.yaw * 0.7
            hold.pitch = 5
            hold.blur = 0.35
            if hold.at > k.at + 0.01 { keys.append(hold) }
        }
        var last = key(end)
        last.easing = .smooth
        keys.append(last)
        // Keep keys in order and apart (beats can crowd the end).
        keys.sort { $0.at < $1.at }
        var spaced: [CameraKeyframe] = []
        for k in keys where spaced.last.map({ k.at - $0.at > 0.01 }) ?? true { spaced.append(k) }

        var shot = CameraShot(kind: .keyframes, start: start, duration: end - start)
        shot.keys = spaced
        shot.blend = 0.6
        shots.removeAll { !$0.isDevice }
        shots.append(shot)
        selectedShot = shot.id
    }
}
