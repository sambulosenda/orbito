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

/// The toolbar's centre control. Share opens the export sheet and leaves you where you were.
struct ModeSwitcher: View {
    @Environment(AppModel.self) private var model
    /// What the control shows. Kept apart from `model.mode` because picking Share doesn't change
    /// the mode, so without this the control would stay highlighting Share.
    @State private var shown: AppMode = .style

    var body: some View {
        Picker("Mode", selection: Binding(
            get: { shown },
            set: { picked in
                shown = picked
                model.switchMode(to: picked)
                if picked == .share { DispatchQueue.main.async { shown = model.mode } }
            })) {
            ForEach(AppMode.allCases) { mode in
                Text(mode.rawValue).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 240)
        .disabled(model.input == nil)
        .help("Style the look, edit the timeline, then share (⌘1, ⌘2, ⌘3)")
        .onAppear { shown = model.mode }
        .onChange(of: model.mode) { _, m in shown = m }
    }
}

extension AppModel {
    func switchMode(to mode: AppMode) {
        guard input != nil else { return }
        if mode == .share {
            showExport = true
        } else {
            previewMotion(nil)
            previewLook(nil)
            self.mode = mode
        }
    }
}
