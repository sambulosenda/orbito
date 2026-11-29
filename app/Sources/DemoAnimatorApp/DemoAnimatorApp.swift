import AnimatorKit
import AppKit
import SwiftUI

/// The app's display name from Info.plist ("Orbito Studio" on the Mac App Store, "Orbito" elsewhere).
enum AppInfo {
    static let name: String = {
        if let display = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String, !display.isEmpty {
            return display
        }
        if let bundle = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String, !bundle.isEmpty {
            return bundle
        }
        #if APP_STORE
        return "Orbito Studio"
        #else
        return "Orbito"
        #endif
    }()
}

@main
struct DemoAnimatorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

    init() {
        // A recording given on the command line is opened by the window once it is up (see
        // ContentView). Left to itself AppKit takes the argument as a document to open at launch,
        // and then the app starts with no window at all.
        UserDefaults.standard.register(defaults: ["NSTreatUnknownArgumentsAsOpen": "NO"])
    }

    var body: some Scene {
        Window(AppInfo.name, id: "main") {
            ContentView()
                .environment(model)
                .frame(minWidth: 1100, minHeight: 680)
        }
        .defaultSize(width: 1440, height: 900)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About \(AppInfo.name)") {
                    NSApp.orderFrontStandardAboutPanel(options: [
                        .applicationName: AppInfo.name,
                        .credits: NSAttributedString(
                            string: "Turn screen recordings into polished device demos.",
                            attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor]),
                    ])
                }
                #if canImport(Sparkle)
                if let updater = Updater.controller?.updater { CheckForUpdatesButton(updater: updater) }
                #endif
            }
            CommandGroup(replacing: .saveItem) {
                Button("Save") { model.save() }
                    .keyboardShortcut("s")
                    .disabled(model.input == nil)
                Button("Save As…") { model.saveAs() }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
                    .disabled(model.input == nil)
                // Replacing the save items takes the system's Close with them: put it back.
                // Settings or a panel in front (Colours, Fonts) closes on its own; the project's
                // window closes by quitting, which asks about unsaved changes first (see CloseAsksFirst).
                Divider()
                Button("Close") {
                    if let key = NSApp.keyWindow, key !== CloseAsksFirst.projectWindow { key.performClose(nil) } else { NSApp.terminate(nil) }
                }
                .keyboardShortcut("w")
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
                .disabled(!model.canUndo && !FieldUndo.shared.canUndo)
                Button(model.redoTitle) {
                    if let text = NSApp.keyWindow?.firstResponder as? NSTextView, text.undoManager?.canRedo == true {
                        text.undoManager?.redo()
                    } else {
                        model.redo()
                    }
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!model.canRedo && !FieldUndo.shared.canRedo)
            }
            // Cut, copy, paste and select all act on the timeline unless you're typing in a field.
            CommandGroup(replacing: .pasteboard) {
                Button("Cut") { if typing() { send(#selector(NSText.cut(_:))) } else { model.cutTimelineSelection() } }
                    .keyboardShortcut("x")
                Button("Copy") { if typing() { send(#selector(NSText.copy(_:))) } else { model.copyTimelineSelection() } }
                    .keyboardShortcut("c")
                Button("Paste") { if typing() || !model.canPasteTimeline { send(#selector(NSText.paste(_:))) } else { model.pasteTimeline() } }
                    .keyboardShortcut("v")
                Button("Duplicate") { model.duplicateTimelineSelection() }
                    .keyboardShortcut("d")
                    .disabled(!model.hasTimelineSelection)
                Button("Delete") { if typing() { send(#selector(NSText.delete(_:))) } else { model.deleteAllSelected() } }
                Button("Select All") { if typing() { send(#selector(NSText.selectAll(_:))) } else { model.selectAllTimelineItems() } }
                    .keyboardShortcut("a")
            }
            CommandGroup(after: .pasteboard) {
                Divider()
                Button(model.styleTargetIsTitle ? "Copy Title Style" : "Copy Look") { model.copyStyle() }
                    .keyboardShortcut("c", modifiers: [.command, .option])
                    .disabled(model.input == nil)
                Button(model.styleTargetIsTitle ? "Paste Title Style" : "Paste Style or Look") { model.pasteStyle() }
                    .keyboardShortcut("v", modifiers: [.command, .option])
                    .disabled(model.input == nil)
                Button("Paste Style to All Titles") { model.pasteStyle(toAllTitles: true) }
                    .disabled(model.titles.isEmpty)
                Divider()
                Button("Copy Snapshot") { model.copySnapshot() }
                    .keyboardShortcut("c", modifiers: [.command, .shift])
                    .disabled(model.input == nil)
            }
            CommandGroup(replacing: .newItem) {
                Button("Open…") { model.chooseVideo() }
                    .keyboardShortcut("o")
                Menu("Open Recent") {
                    // Only what is still on disk, as in the empty window's list.
                    ForEach(model.recentFiles.filter { FileManager.default.fileExists(atPath: $0.path) }, id: \.self) { url in
                        Button(url.lastPathComponent) { model.open(url) }
                    }
                    if !model.recentFiles.isEmpty { Divider() }
                    Button("Clear Menu") { model.clearRecents() }
                        .disabled(model.recentFiles.isEmpty)
                }
            }
            // Only one group may follow New: a second one replaces the first.
            CommandGroup(after: .newItem) {
                #if !APP_STORE
                if !FileAccess.sandboxed {
                    if model.screenRecording != nil {
                        Button("Stop Recording and Open") { model.stopRecording() }
                            .keyboardShortcut("r", modifiers: [.command, .shift])
                    } else if model.recordingSources.count > 1 {
                        Menu("Record") {
                            RecordingSourceItems(sources: model.recordingSources)
                        }
                    } else {
                        Button(model.recordingSources.first.map { "Record \($0.kind)" } ?? "Record") {
                            if let source = model.recordingSources.first { model.record(source) }
                        }
                        .keyboardShortcut("r", modifiers: [.command, .shift])
                        .disabled(model.recordingSources.isEmpty || model.startingRecording)
                    }
                }
                Divider()
                #endif
                Button("Import Media…") { model.importMedia() }
                    .keyboardShortcut("i")
                    .disabled(model.input == nil)
                Button("Add Device Track…") { model.chooseDeviceTrack() }
                    .keyboardShortcut("d", modifiers: [.command, .shift])
                    .disabled(model.input == nil)
                Button("Add Clip…") { model.chooseClipsToAdd() }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
                    .disabled(model.input == nil)
                Button("Insert Clip at Playhead…") { model.chooseClipsToInsert() }
                    .keyboardShortcut("o", modifiers: [.command, .shift, .option])
                    .disabled(model.input == nil)
                Divider()
                Button("Export…") { model.switchMode(to: .share) }
                    .keyboardShortcut("e")
                    .disabled(model.input == nil)
            }
            // There's no help book; the action search is where to look something up, plus online docs.
            CommandGroup(replacing: .help) {
                Button("Search Actions…") { model.showCommands = true }
                Divider()
                Button("\(AppInfo.name) Support…") {
                    if let url = URL(string: "https://orbitostudio.app/support") { NSWorkspace.shared.open(url) }
                }
                Button("Privacy Policy…") {
                    if let url = URL(string: "https://orbitostudio.app/privacy") { NSWorkspace.shared.open(url) }
                }
            }
            // What the timeline's Overlays and Animations menus add, plus the two generated passes.
            CommandMenu("Insert") {
                Group {
                    OverlayItems(model: model)
                    Divider()
                    AnimationItems(model: model)
                    Divider()
                    Button("Polish Whole Video") { model.switchMode(to: .edit); model.polishWholeVideo() }
                        .disabled(!model.canPolish)
                    Button("Direct the Whole Video") { model.switchMode(to: .edit); model.directCamera() }
                    Button("Auto-Generate Captions") { model.generateCaptions() }
                        .disabled(model.transcribingCaptions)
                }
                .disabled(model.input == nil)
            }
            CommandMenu("Playback") {
                // Single keys (Space, I, O, J, K, L, arrows) are handled by AppModel's key
                // handler, so they never fire while typing in a text field.
                Button("Play/Pause  (Space)") { model.preview.togglePlay() }
                    .disabled(model.input == nil)
                Button("Back One Frame  (←)") { model.step(frames: -1) }
                    .disabled(model.input == nil)
                Button("Forward One Frame  (→)") { model.step(frames: 1) }
                    .disabled(model.input == nil)
                Divider()
                Button("Set In Point  (I)") { model.setTrim(start: model.preview.time) }
                    .disabled(model.input == nil)
                Button("Set Out Point  (O)") { model.setTrim(end: model.preview.time) }
                    .disabled(model.input == nil)
                Button("Clear Trim") { model.setTrim(start: 0, end: model.preview.duration) }
                    .disabled(model.input == nil)
                Divider()
                // ⌘B is Bold while a title is being typed, as its toolbar says; otherwise it splits.
                if model.editingTitle != nil {
                    Button("Bold") { model.toggleBoldOfEditedTitle() }
                        .keyboardShortcut("b")
                } else {
                    Button("Split at Playhead") { model.splitAtPlayhead() }
                        .keyboardShortcut("b")
                        .disabled(!model.canEdit)
                }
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
                Button("Search Actions…") { model.showCommands.toggle() }
                    .keyboardShortcut("k")
                Divider()
                ForEach(AppMode.allCases) { mode in
                    Button(mode.rawValue) { model.switchMode(to: mode) }
                        .keyboardShortcut(mode.shortcut, modifiers: [.command])
                        .disabled(model.input == nil)
                }
                Divider()
                Toggle("Show Social Safe Zones", isOn: $model.showSafeZones)
                    .keyboardShortcut("'", modifiers: [.command])
                Button(model.showInspector ? "Hide Inspector" : "Show Inspector") { model.showInspector.toggle() }
                    .keyboardShortcut("i", modifiers: [.command, .option])
                Divider()
                Button("Zoom In Timeline") { model.zoomTimeline(by: 1.5) }
                    .keyboardShortcut("=", modifiers: [.command])
                    .disabled(model.input == nil || model.timelineZoom >= 12)
                Button("Zoom Out Timeline") { model.zoomTimeline(by: 1 / 1.5) }
                    .keyboardShortcut("-", modifiers: [.command])
                    .disabled(model.input == nil || model.timelineZoom <= 1.01)
                Button("Fit Timeline") { model.timelineZoom = 1 }
                    .keyboardShortcut("0", modifiers: [.command])
                    .disabled(model.input == nil)
            }
        }
        Settings { SettingsView() }
    }
}

/// Settings (⌘,): what the app does on its own.
struct SettingsView: View {
    @AppStorage(AppModel.firstPassSetting) private var firstPass = true

    var body: some View {
        // Plain stacked views of a fixed width: nothing here scrolls or sizes itself to the window.
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Edit new recordings automatically", isOn: $firstPass)
            Text("When a recording opens, long pauses are shortened, zooms are added where things happen and the device leaves at the end. One Undo brings back the plain recording. Projects you saved open as you left them.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if Licence.offered {
                Divider().padding(.vertical, 8)
                LicenceSettings()
            }
            #if !APP_STORE
            Divider().padding(.vertical, 8)
            MCPSettings()
            #endif
        }
        .padding(20)
        .frame(width: 460, alignment: .leading)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Also covers launching the bare binary from SwiftPM (no bundle).
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        Licence.shared.recheckIfDue()
        #if canImport(Sparkle)
        Updater.start()
        #endif
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Quitting went through the question about unsaved changes, so there is nothing to bring
    /// back next time. (An app that crashes, or is killed, never gets here.)
    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { AppModel.shared?.clearRecovery() }
    }

    /// Projects and videos opened from Finder (or dropped on the Dock icon).
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        // Opened once this call has returned, not inside it. Opening can put up an alert (unsaved
        // changes, a project that can't be read), and one put up while the app is still being
        // handed the file that started it is taken down again within moments, unanswered: a
        // project that couldn't be opened left the empty window and no word of why.
        DispatchQueue.main.async {
            MainActor.assumeIsolated { AppModel.shared?.open(url) }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            guard let model = AppModel.shared else { return .terminateNow }
            if model.isExporting, ProcessInfo.processInfo.environment["DEMO_ANIMATOR_SHOTS"] == nil {
                let alert = NSAlert()
                alert.messageText = "An export is still running"
                alert.informativeText = "Quitting now stops it before the file is finished."
                alert.addButton(withTitle: "Keep Exporting")
                alert.addButton(withTitle: "Quit")
                guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
            }
            if model.isRecordingScreen, ProcessInfo.processInfo.environment["DEMO_ANIMATOR_SHOTS"] == nil {
                let alert = NSAlert()
                alert.messageText = "\(model.screenRecording?.deviceName ?? "A screen") is still being recorded"
                alert.informativeText = "Quitting stops the recording. What's been recorded so far is kept in the Orbito folder in Movies."
                alert.addButton(withTitle: "Keep Recording")
                alert.addButton(withTitle: "Stop and Quit")
                guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
            }
            // The export and the recording are only stopped once quitting is certain: Cancel
            // here keeps them running.
            guard model.confirmDiscardingEdits() else { return .terminateCancel }
            guard model.isExporting || model.isRecordingScreen else { return .terminateNow }
            // Quit once the export has stopped and removed its unfinished file, and the
            // recording has been finished into a file that plays.
            Task { @MainActor in
                await model.stopExportAndWait(atMost: 5)
                await model.finishRecordingAndWait(atMost: 5)
                NSApp.reply(toApplicationShouldTerminate: true)
            }
            return .terminateLater
        }
    }
}

/// True while a text field or text view has the keyboard, so edit commands go to it.
@MainActor private func typing() -> Bool { NSApp.keyWindow?.firstResponder is NSText }

/// Sends a standard edit action (cut, copy, paste…) to whatever has the keyboard.
@MainActor private func send(_ action: Selector) { NSApp.sendAction(action, to: nil, from: nil) }

/// Whether the text field being typed in has typing to undo or redo. Undo and Redo in the Edit
/// menu go to the field first, so they stay enabled for it when the project has nothing to undo:
/// a disabled item also takes ⌘Z away from the field.
@MainActor
@Observable
final class FieldUndo {
    static let shared = FieldUndo()
    private(set) var canUndo = false
    private(set) var canRedo = false

    private init() {
        let names: [Notification.Name] = [
            .NSUndoManagerDidCloseUndoGroup, .NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange,
            NSText.didBeginEditingNotification, NSText.didEndEditingNotification, NSWindow.didBecomeKeyNotification,
        ]
        for name in names {
            // Read once the change has landed: a field that has just finished editing still has
            // the keyboard while its notification is out.
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                Task { @MainActor in FieldUndo.shared.refresh() }
            }
        }
    }

    private func refresh() {
        let manager = (NSApp.keyWindow?.firstResponder as? NSTextView)?.undoManager
        let (undo, redo) = (manager?.canUndo == true, manager?.canRedo == true)
        if undo != canUndo { canUndo = undo }
        if redo != canRedo { canRedo = redo }
    }
}
