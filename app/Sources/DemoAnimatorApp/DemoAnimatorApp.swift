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
            CommandGroup(replacing: .newItem) {
                Button("Open Video…") { model.chooseVideo() }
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
