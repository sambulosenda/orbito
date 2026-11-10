import AnimatorKit
import AppKit

extension AppModel {
    /// Turns the motion preset into a device move of keyframes you can edit, and sets Still in
    /// its place, so the video looks the same until you change a keyframe. One undo step. The
    /// keyframes don't follow later Speed or Bounciness changes.
    func editMotionAsKeyframes() {
        guard motion != .static else { NSSound.beep(); return }
        previewMotion(nil)
        guard let shot = preview.bakeMotion(length: min(outputLength, 60)) else { NSSound.beep(); return }
        checkpoint()
        shots.append(shot)
        motion = .static
        switchMode(to: .edit)
        selectedShot = shot.id
    }
}
