import SwiftUI

/// The three steps of making a demo, in the order people do them.
enum AppMode: String, CaseIterable, Identifiable {
    case style = "Style", edit = "Edit", share = "Share"
    var id: String { rawValue }

    var shortcut: KeyEquivalent {
        switch self {
        case .style: return "1"
        case .edit: return "2"
        case .share: return "3"
        }
    }
}

/// The toolbar's centre control.
struct ModeSwitcher: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        Picker("Mode", selection: Binding(
            get: { model.mode },
            set: { model.switchMode(to: $0) })) {
            ForEach(AppMode.allCases) { mode in
                Text(mode.rawValue).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize() // natural width: a forced width left the segments off-centre in the capsule
        .disabled(model.input == nil)
        .help("Style the look, edit the timeline, then share (⌘1, ⌘2, ⌘3)")
    }
}

extension AppModel {
    func switchMode(to mode: AppMode) {
        guard input != nil else { return }
        previewMotion(nil)
        previewLook(nil)
        if self.mode == .share && mode != .share { previewDestination(nil) }
        if mode != .edit {
            drawingZoom = false
            drawingCensor = false
            addingTaps = false
            if let s = selection, !s.isTitle { selection = nil }
            // Style has no timeline to show a picked clip in.
            selectedClip = nil
        }
        // Share shows the video as it will be exported: a selected title's outline is not part of it.
        if mode == .share { selection = nil; editingTitle = nil }
        // Before its preview takes a destination's shape: what the review checks titles against.
        if mode == .share && self.mode != .share { shareDevice = (aspect, deviceSamples()) }
        self.mode = mode
    }
}
