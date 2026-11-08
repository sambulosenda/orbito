import AnimatorKit
import AppKit
import SwiftUI

@main
struct DemoAnimatorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("Demo Animator", id: "main") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 1100, minHeight: 680)
        }
        .defaultSize(width: 1440, height: 900)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Demo Animator") {
                    NSApp.orderFrontStandardAboutPanel(options: [
                        .applicationName: "Demo Animator",
                        .credits: NSAttributedString(
                            string: "Turn screen recordings into polished device demos.",
                            attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor]),
                    ])
                }
            }
            CommandGroup(replacing: .undoRedo) {
                Button(model.undoTitle) {
                    // Text fields keep their own typing undo.
                    if let text = NSApp.keyWindow?.firstResponder as? NSTextView, text.undoManager?.canUndo == true {
                        text.undoManager?.undo()
                    } else {
                        model.undo()
                    }
                }
                .keyboardShortcut("z")
                .disabled(!model.canUndo)
                Button(model.redoTitle) {
                    if let text = NSApp.keyWindow?.firstResponder as? NSTextView, text.undoManager?.canRedo == true {
                        text.undoManager?.redo()
                    } else {
                        model.redo()
                    }
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!model.canRedo)
            }
            CommandGroup(replacing: .newItem) {
                Button("Open…") { model.chooseVideo() }
                    .keyboardShortcut("o")
            }
            CommandGroup(after: .newItem) {
                Divider()
                Button("Export…") { model.showExport = true }
                    .keyboardShortcut("e")
                    .disabled(model.input == nil)
            }
            CommandMenu("Playback") {
                Button("Play/Pause") { model.preview.togglePlay() }
                    .keyboardShortcut(.space, modifiers: [])
                    .disabled(model.input == nil)
                Divider()
                Button("Set In Point") { model.preview.setTrim(start: model.preview.time) }
                    .keyboardShortcut("i", modifiers: [])
                    .disabled(model.input == nil)
                Button("Set Out Point") { model.preview.setTrim(end: model.preview.time) }
                    .keyboardShortcut("o", modifiers: [])
                    .disabled(model.input == nil)
                Button("Clear Trim") { model.preview.setTrim(start: 0, end: model.preview.duration) }
                    .disabled(model.input == nil)
                Divider()
                Button("Split at Playhead") { model.splitAtPlayhead() }
                    .keyboardShortcut("b")
                    .disabled(!model.canEdit)
                Button("Delete Clip at Playhead") { model.deleteClipAtPlayhead() }
                    .keyboardShortcut(.delete, modifiers: [.command])
                    .disabled(!model.canDeleteClip)
                Button("Cut Out In–Out Range") { model.cutTrimmedRange() }
                    .keyboardShortcut("x", modifiers: [.command, .shift])
                    .disabled(!model.canEdit)
                Button("Freeze Frame at Playhead") { model.freezeAtPlayhead(seconds: 2) }
                    .keyboardShortcut("f", modifiers: [.command, .shift])
                    .disabled(!model.canEdit)
                Button("Reset Edits") { model.resetEdits() }
                    .disabled(!model.hasEdits)
            }
            CommandGroup(after: .sidebar) {
                Button(model.showInspector ? "Hide Inspector" : "Show Inspector") { model.showInspector.toggle() }
                    .keyboardShortcut("i", modifiers: [.command, .option])
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Also covers launching the bare binary from SwiftPM (no bundle).
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
