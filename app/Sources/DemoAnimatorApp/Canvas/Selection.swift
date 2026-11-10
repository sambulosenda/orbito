import AnimatorKit
import AppKit
import SwiftUI

/// The one thing selected on the canvas or timeline. Picking something replaces what was
/// selected before, so the floating toolbar always edits exactly one item.
enum Selection: Equatable {
    case title(UUID)
    case shot(UUID)
    case censor(UUID)
    /// A tap, by when it starts on the edited timeline.
    case tap(Double)
    case music
    /// An audio clip on the timeline.
    case audio(UUID)

    var isTitle: Bool { if case .title = self { true } else { false } }
}

extension AppModel {
    func select(_ s: Selection?) { selection = s }

    // The older per-kind properties, kept as views onto `selection` so existing code keeps working.
    // Setting one to nil only clears the selection if that kind is what's selected.

    var selectedTitle: UUID? {
        get { if case .title(let id) = selection { id } else { nil } }
        set {
            if let newValue { selection = .title(newValue) } else if case .title = selection { selection = nil }
        }
    }

    var selectedShot: UUID? {
        get { if case .shot(let id) = selection { id } else { nil } }
        set {
            if let newValue { selection = .shot(newValue) } else if case .shot = selection { selection = nil }
        }
    }

    var selectedCensor: UUID? {
        get { if case .censor(let id) = selection { id } else { nil } }
        set {
            if let newValue { selection = .censor(newValue) } else if case .censor = selection { selection = nil }
        }
    }

    /// Index in `touches` of the tap that starts at `editedTime` on the edited timeline.
    func tapIndex(atEdited time: Double) -> Int? {
        touches.tracks.firstIndex { track in
            guard let t = editedTime(ofSource: track.begin) else { return false }
            return abs(t - time) < 0.02
        }
    }

    /// The inspector tab that shows the selection in full.
    var selectionTab: InspectorTab? {
        switch selection {
        case .title: return .text
        case .shot: return .camera
        case .censor: return .blur
        case .tap: return .taps
        case .music, .audio: return .audio
        case nil: return nil
        }
    }

    /// Opens the inspector on the selection's tab (the toolbar's ⋯).
    func showSelectionInInspector() {
        if let tab = selectionTab { inspectorTab = tab }
        showInspector = true
    }

    /// ⌫ on the canvas: deletes the selected item (undoable).
    func deleteSelection() {
        switch selection {
        case .title(let id): removeTitle(id)
        case .shot(let id): removeShot(id)
        case .censor(let id): removeCensor(id)
        case .tap(let t): if let i = tapIndex(atEdited: t) { removeTap(at: i) }
        case .music: checkpoint(); audio.music = nil
        case .audio(let id): removeAudio(id)
        case nil: return
        }
        selection = nil
    }

    /// Adds a Zoom to Area move framing the tap at `time` (edited timeline), about 2 s around it.
    func zoomToTap(atEdited time: Double) {
        checkpoint()
        guard let id = addTapZoom(atEdited: time) else { return }
        selection = .shot(id)
        // Play the new zoom once, from just before it, so you see what you added.
        if !preview.reduceMotion {
            preview.seek(to: max(preview.trimStart, time - 1.2))
            preview.play()
        }
    }

    /// The move itself, without an undo step (Accept All adds several as one).
    @discardableResult
    func addTapZoom(atEdited time: Double) -> UUID? {
        var shot = CameraShot(kind: .zoomToArea, start: max(0, time - 0.6 - preview.trimStart))
        if let i = tapIndex(atEdited: time), let p = touches.tracks[i].points.first {
            let w: Float = 0.5, h: Float = 0.3
            shot.duration = 2.2
            shot.rect = [min(max(p.x - w / 2, 0), 1 - w), min(max(p.y - h / 2, 0), 1 - h), w, h]
        } else if let a = activities.first(where: { editedTime(ofSource: $0.start).map { abs($0 - time) < 0.02 } ?? false }) {
            // Where the screen changes: stay for the change and a beat to read what it left.
            shot.duration = min(max(a.end - a.start + 1.6, 2.4), 3.6)
            shot.rect = a.rect
        } else {
            return nil
        }
        shots.append(shot)
        return shot.id
    }
}
