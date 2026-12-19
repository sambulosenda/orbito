import SwiftUI

/// The three steps of making a demo, in the order people do them.
enum AppMode: String, CaseIterable, Identifiable {
    case style = "Style", edit = "Edit", share = "Share"
    var id: String { rawValue }
    // Keep the stored value compatible with existing projects and preferences.
    var title: String { self == .share ? "Export" : rawValue }

    var guidance: String {
        switch self {
        case .style: return "Choose a template, then adjust the look. Edit only if you need to; export whenever you’re ready."
        case .edit: return "Adjust timing, titles and audio on the timeline. When you’re ready, choose Export."
        case .share: return "Preview your finished video, choose destinations and save the files to your Mac."
        }
    }

    var shortcut: KeyEquivalent {
        switch self {
        case .style: return "1"
        case .edit: return "2"
        case .share: return "3"
        }
    }
}

/// The toolbar's centre control: switches between Style and Edit (Export lives on its own primary button).
struct ModeSwitcher: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        Picker("Mode", selection: Binding<AppMode?>(
            get: { model.mode == .share ? nil : model.mode },
            set: { if let next = $0 { model.switchMode(to: next) } })) {
            ForEach([AppMode.style, .edit]) { mode in
                Text(mode.title).tag(Optional(mode)).help(mode.guidance)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize() // natural width: a forced width left the segments off-centre in the capsule
        .disabled(model.input == nil)
        .help("Style the look or edit the timeline (⌘1, ⌘2; ⌘E to export)")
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
        self.mode = mode
    }
}
