import AnimatorKit
import AppKit
import SwiftUI

/// The one thing selected on the canvas or timeline. Picking something replaces what was
/// selected before, so the floating toolbar always edits exactly one item.
enum Selection: Equatable {
    case title(UUID)
    case shot(UUID)
    case censor(UUID)
    /// A time a hand is in the picture for.
    case hand(UUID)
    /// Something the hands type.
    case typing(UUID)
    /// A tap, by when it starts on the edited timeline.
    case tap(Double)
    case music
    /// An audio clip on the timeline.
    case audio(UUID)
    /// An additional 3D device track.
    case deviceTrack(UUID)
    /// A mid-clip rotation marker on the primary device.
    case rotation(UUID)
    /// A foldable iPhone Duo pose/fold keyframe on the timeline.
    case fold(UUID)
    /// A foldable's cover screen recording, on its row under the video.
    case cover
    /// A caption cue on the timeline.
    case caption(UUID)
    /// The intro or outro card.
    case card(CardKind)
    /// A callout pointing at a control on the screen.
    case callout(UUID)

    var isTitle: Bool { if case .title = self { true } else { false } }
}

extension AppModel {
    func select(_ s: Selection?) {
        selection = s
        if s == nil { selectedClip = nil }
    }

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

    var selectedDeviceTrack: UUID? {
        get { if case .deviceTrack(let id) = selection { id } else { nil } }
        set {
            if let newValue { selection = .deviceTrack(newValue) } else if case .deviceTrack = selection { selection = nil }
        }
    }

    var selectedRotation: UUID? {
        get { if case .rotation(let id) = selection { id } else { nil } }
        set {
            if let newValue { selection = .rotation(newValue) } else if case .rotation = selection { selection = nil }
        }
    }

    var selectedFold: UUID? {
        get { if case .fold(let id) = selection { id } else { nil } }
        set {
            if let newValue { selection = .fold(newValue) } else if case .fold = selection { selection = nil }
        }
    }

    /// Index in `touches` of the tap that starts at `editedTime` on the edited timeline.
    func tapIndex(atEdited time: Double) -> Int? {
        touches.tracks.firstIndex { track in
            guard let t = editedTime(ofSource: track.begin) else { return false }
            return abs(t - time) < 0.02
        }
    }

    /// Opens the inspector on the selection's tab (the toolbar's ⋯).
    func showSelectionInInspector() {
        inspectorTab = .item
        showInspector = true
    }

    /// Selects the clip under the playhead, whose tab holds crop, privacy, the recording's
    /// sound and taps.
    func inspectClip() {
        switchMode(to: .edit)
        // A locked video's clips aren't to be changed, so they aren't selected (see `selection`).
        selectedClip = isLocked(.video) ? nil : edits?.segmentIndex(at: preview.time) ?? 0
        showInspector = true
    }

    /// ⌫ on the canvas: deletes the selected item (undoable).
    func deleteSelection() {
        switch selection {
        case .title(let id): removeTitle(id)
        case .shot(let id): removeShot(id)
        case .censor(let id): removeCensor(id)
        case .hand(let id): removeHand(id)
        case .typing(let id): removeTyping(id)
        case .tap(let t): if let i = tapIndex(atEdited: t) { removeTap(at: i) }
        case .music: checkpoint(); audio.music = nil
        case .audio(let id): removeAudio(id)
        case .deviceTrack(let id): removeDeviceTrack(id)
        case .rotation(let id): removeRotationMarker(id)
        case .fold(let id): removeFoldMarker(id)
        case .cover: clearOuterVideo()
        case .caption(let id): removeCaptionCue(id)
        case .card(let kind): setCard(kind, on: false)
        case .callout(let id): deleteCallout(id)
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

    /// Label for the inspector's delete button, reflecting multi-select (e.g. a scanned blur run).
    func deleteLabel(singular: String, plural: String) -> String {
        guard let main = selection, !alsoSelected.isEmpty else { return "Delete \(singular)" }
        let all = [main] + alsoSelected
        let sameKind = all.allSatisfy { item in
            switch (main, item) {
            case (.title, .title), (.shot, .shot), (.censor, .censor),
                 (.tap, .tap), (.audio, .audio), (.music, .music),
                 (.deviceTrack, .deviceTrack), (.rotation, .rotation), (.caption, .caption): true
            default: false
            }
        }
        return sameKind ? "Delete \(all.count) \(plural)" : "Delete \(all.count) Items"
    }

    /// Stops blurring every detected region of one kind (undoable, clears stale selection).
    func removeCensors(labeled label: String) {
        let removed = Set(censors.filter { $0.label == label }.map(\.id))
        guard !removed.isEmpty else { return }
        checkpoint()
        censors.removeAll { removed.contains($0.id) }
        if case .censor(let id) = selection, removed.contains(id) { selection = nil }
        alsoSelected.removeAll {
            if case .censor(let id) = $0 { return removed.contains(id) }
            return false
        }
    }
}

/// Esc deselects (including a selected video clip) and ⌫ deletes selected timeline items,
/// but never while typing, in a sheet, or in a popover.
struct SelectionKeys: ViewModifier {
    @Environment(AppModel.self) private var model
    @State private var monitor: Any?

    func body(content: Content) -> some View {
        content
            .onAppear {
                guard monitor == nil else { return }
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { handle($0) }
            }
            .onDisappear {
                if let monitor { NSEvent.removeMonitor(monitor) }
                monitor = nil
            }
    }

    private func handle(_ e: NSEvent) -> NSEvent? {
        guard model.mode == .edit, model.selection != nil || model.selectedClip != nil,
              // Only in this project's window: every open window has one of these.
              let w = e.window, w === (model.window ?? w), w.isMainWindow, w.isKeyWindow, w.attachedSheet == nil,
              !(w.firstResponder is NSText),
              e.modifierFlags.intersection([.command, .option, .control]).isEmpty,
              !model.drawingZoom, !model.drawingCensor, !model.addingTaps else { return e }
        switch e.keyCode {
        case 53:
            model.select(nil)
            return nil // Esc
        case 51, 117:
            // ⌫, ⌦: what's selected; else the clip picked in the timeline.
            if case .deviceTrack(let id)? = model.selection, model.alsoSelected.isEmpty,
               e.modifierFlags.contains(.shift) {
                model.rippleDeleteDeviceClip(id) // ⇧⌫: the row closes up
            } else if model.selection != nil {
                model.deleteAllSelected()
            } else if model.selectedClip != nil {
                // ⌫ leaves a gap; ⇧⌫ closes up (a ripple delete).
                if e.modifierFlags.contains(.shift) { model.deleteClipAtPlayhead() } else { model.deleteClipLeavingGap() }
            } else {
                return e
            }
            return nil
        default:
            return e
        }
    }
}
