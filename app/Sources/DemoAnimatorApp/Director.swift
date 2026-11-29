import AnimatorKit
import AppKit

/// The director: one flowing camera move across the whole video, built from where the taps are.
/// The camera arrives at each tapped spot just before the tap, drifts toward the next, and
/// settles back at the end. Without taps it goes to where the screen changes (a recording from
/// the Simulator), and without those it tours the top, middle and bottom of the screen.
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
            for a in activities.sorted(by: { $0.start < $1.start }) where a.rect.count == 4 {
                guard let t = editedTime(ofSource: a.start), t >= t0 + 0.6, t <= t1 - 0.8 else { continue }
                if let last = out.last, t - last.t < spacing { continue }
                out.append((t, a.rect[0] + a.rect[2] / 2, a.rect[1] + a.rect[3] / 2))
            }
        }
        if out.isEmpty {
            // A tour: top, middle, bottom of the screen, spread over the video.
            let len = t1 - t0
            guard len > 3 else { return [] }
            out = [(t0 + len * 0.25, 0.5, 0.22), (t0 + len * 0.5, 0.5, 0.5), (t0 + len * 0.75, 0.5, 0.78)]
        }
        return out
    }

    /// How close the director goes: about twice as close in a wide frame, where the phone is a
    /// narrow part of the picture, but in a tall one only until the screen spans the frame's
    /// width. Any closer there and the picture is all screen, with no phone or backdrop around it,
    /// and white titles disappear into it.
    private func directorZoom() -> Float {
        // The screen's width as a part of the frame's, from its height (which a turn of the
        // device barely changes, where its width shrinks).
        let mid = max(0.5, (preview.trimEnd - preview.trimStart) / 2)
        let size = aspect.size(.hd1080)
        let frameTall = CGFloat(size.height) / CGFloat(size.width)
        let screenWide = preview.videoSize.height > 0 ? preview.videoSize.width / preview.videoSize.height : 0.46
        var height: CGFloat = 0.8 // about where the phone usually rests
        if let a = preview.framePoint(at: mid, x: 0.5, y: 0), let b = preview.framePoint(at: mid, x: 0.5, y: 1) {
            height = abs(b.y - a.y)
        }
        let width = height * frameTall * screenWide
        return Float(min(2.1, max(1.25, 0.92 / max(width, 0.05))))
    }

    /// Replaces the camera moves (not device moves) with one directed move. One undo step.
    func directCamera() {
        guard !refuseLocked(.camera) else { return }
        checkpoint()
        if !applyDirector() { NSSound.beep() }
    }

    /// The directed move, in place of the camera moves, without an undo step of its own (Polish
    /// Whole Video makes it part of its own). False if there's nothing to direct.
    @discardableResult
    func applyDirector() -> Bool {
        let beats = directorBeats(spacing: 1.4)
        guard !beats.isEmpty else { return false }
        // Measured without the moves it replaces.
        shots.removeAll { !$0.isDevice }
        let close = directorZoom()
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
            k.zoom = close
            // Alternate sides so each shot is a new angle, never the same framing nudged.
            k.yaw = i % 2 == 0 ? 12 : -12
            k.pitch = 5
            k.blur = 0.35
            keys.append(k)
            // Drift a little while the tap plays, then move on.
            var hold = key(min(end - 0.4, b.t - t0 + 0.6))
            hold.panX = k.panX
            hold.panY = k.panY
            hold.zoom = close * 1.05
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
        shots.append(shot)
        selectedShot = shot.id
        return true
    }
}
