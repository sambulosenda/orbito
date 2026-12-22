import AnimatorKit
import AppKit
import SwiftUI

/// The app's display name from Info.plist ("Bezelcut", on the Mac App Store too).
enum AppInfo {
    static let supportEmail = "sambulosendas@gmail.com"

    static let name: String = {
        if let display = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String, !display.isEmpty {
            return display
        }
        if let bundle = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String, !bundle.isEmpty {
            return bundle
        }
        return "Bezelcut"
    }()

    static var versionSummary: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        return build.map { "\(short) (\($0))" } ?? short
    }

    static var hardwareModel: String {
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 1 else { return "Mac" }
        var bytes = [CChar](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &bytes, &size, nil, 0) == 0 else { return "Mac" }
        return String(cString: bytes)
    }

    /// Opens the default mail client with version, macOS and Mac model prefilled.
    static var feedbackMailURL: URL? {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = supportEmail
        let body = """
        What happened:


        ---
        \(name): \(versionSummary)
        macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)
        Mac: \(hardwareModel)
        """
        components.queryItems = [
            URLQueryItem(name: "subject", value: "\(name) \(versionSummary) feedback"),
            URLQueryItem(name: "body", value: body),
        ]
        return components.url
    }
}

@main
struct DemoAnimatorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        // A recording given on the command line is opened by the app delegate once the app is up.
        // Left to itself AppKit takes the argument as a document to open at launch.
        UserDefaults.standard.register(defaults: ["NSTreatUnknownArgumentsAsOpen": "NO"])
        // The screenshot harness starts from nothing: no windows brought back from an earlier run.
        if AppModel.harness { UserDefaults.standard.register(defaults: ["ApplePersistenceIgnoreState": "YES"]) }
        // The first document controller made is the shared one: ours, before anything asks.
        _ = ProjectDocumentController()
    }

    var body: some Scene {
        // Projects are documents in windows of their own (ProjectDocument); the menus act on the
        // one in front.
        Settings { SettingsView() }
            .commands { ProjectCommands() }
    }
}

/// Sends a document command (Save, Duplicate, Rename…) to the project in front.
@MainActor private func documentAction(_ name: String) {
    guard let document = ActiveProject.shared.model?.document else { return }
    document.perform(NSSelectorFromString(name), with: nil)
}

/// The menus. They act on the project whose window is in front (none: they're disabled).
/// Split across two `Commands` groups so `CommandsBuilder` stays within Xcode 26's 10-argument limit.
struct ProjectCommands: Commands {
    var body: some Commands {
        ProjectFileCommands()
        ProjectEditAndViewCommands()
    }
}

private struct ProjectFileCommands: Commands {
    var body: some Commands {
        let model = ActiveProject.shared.model
        // A recording or project is open in the window in front.
        let open = model?.input != nil
        let saved = model?.projectURL != nil

        CommandGroup(replacing: .appInfo) {
            Button("About \(AppInfo.name)") {
                let plain: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor]
                let credits = NSMutableAttributedString(string: "Turn screen recordings into polished device demos.", attributes: plain)
                // The hand's licence asks for its credit wherever the hands ship.
                if Hands.isAvailable {
                    credits.append(NSAttributedString(string: "\n\n", attributes: plain))
                    for part in Hands.credit {
                        var attributes = plain
                        if let link = part.link, let url = URL(string: link) { attributes[.link] = url }
                        credits.append(NSAttributedString(string: part.text, attributes: attributes))
                    }
                }
                NSApp.orderFrontStandardAboutPanel(options: [.applicationName: AppInfo.name, .credits: credits])
            }
            #if canImport(Sparkle)
            if let updater = Updater.controller?.updater { CheckForUpdatesButton(updater: updater) }
            #endif
        }
        CommandGroup(replacing: .newItem) {
            Button("New") { NSDocumentController.shared.newDocument(nil) }
                .keyboardShortcut("n")
            Button("Open…") {
                if let url = AppModel.chooseFile() { ProjectDocumentController.current.openFile(url) }
            }
            .keyboardShortcut("o")
            Menu("Open Recent") {
                // Only what is still on disk, as in the empty window's list.
                let recents = AppWide.shared.recentFiles.filter { FileManager.default.fileExists(atPath: $0.path) }
                ForEach(recents, id: \.self) { url in
                    Button(url.lastPathComponent) { ProjectDocumentController.current.openFile(url) }
                }
                if !recents.isEmpty { Divider() }
                Button("Clear Menu") { AppWide.shared.clearRecents() }
                    .disabled(AppWide.shared.recentFiles.isEmpty)
            }
        }
        // Only one group may follow New: a second one replaces the first.
        CommandGroup(after: .newItem) {
            #if !APP_STORE
            if !FileAccess.sandboxed, let model {
                if model.screenRecording != nil {
                    Button("Stop Recording and Open") { model.stopRecording() }
                        .keyboardShortcut("r", modifiers: [.command, .shift])
                } else {
                    // A window or the screen: point at it. Simulators and iPhones from their own menu.
                    Button("Record Window or Screen…") { model.pickWindowToRecord() }
                        .keyboardShortcut("r", modifiers: [.command, .shift])
                        .disabled(model.startingRecording)
                    Button("Record Again") { model.recordAgain() }
                        .keyboardShortcut("r", modifiers: [.command, .option])
                        .disabled(model.startingRecording)
                    if model.recordingSources.contains(where: \.isDevice) {
                        Menu("Record Simulator or iPhone") {
                            RecordingSourceItems(sources: model.recordingSources, devicesOnly: true)
                                .environment(model)
                        }
                    }
                }
            }
            Divider()
            #endif
            Button("Import Media…") { model?.importMedia() }
                .keyboardShortcut("i")
                .disabled(!open)
            Button("Add Device Track…") { model?.chooseDeviceTrack() }
                .keyboardShortcut("d", modifiers: [.command, .shift])
                .disabled(!open)
            Button("Add Clip…") { model?.chooseClipsToAdd() }
                .keyboardShortcut("o", modifiers: [.command, .shift])
                .disabled(!open)
            Button("Insert Clip at Playhead…") { model?.chooseClipsToInsert() }
                .keyboardShortcut("o", modifiers: [.command, .shift, .option])
                .disabled(!open)
            Menu("Add Audio") {
                Button("Music…") { model?.addAudio(lane: .music) }
                Button("Voice-over…") { model?.addAudio(lane: .voice) }
                Button("Sound…") { model?.addAudio(lane: .effects) }
            }
            .disabled(!open)
        }
        // The document's own commands, as in every Mac app that keeps documents: changes are
        // saved as you go (autosave), Save marks a version, and Revert To goes back to one.
        CommandGroup(before: .windowList) {
            Button("Welcome to \(AppInfo.name)") { WelcomeWindow.shared.show() }
                .keyboardShortcut("1", modifiers: [.command, .shift])
            Divider()
        }
        CommandGroup(replacing: .saveItem) {
            // Settings or a panel in front (Colours, Fonts) closes on its own; a project's window
            // asks about a running export, then the document about unsaved work.
            Button("Close") { (NSApp.keyWindow ?? NSApp.mainWindow ?? model?.window)?.performClose(nil) }
                .keyboardShortcut("w")
            Button(saved ? "Save" : "Save…") { documentAction("saveDocument:") }
                .keyboardShortcut("s")
                .disabled(!open)
            Button("Duplicate") { documentAction("duplicateDocument:") }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(!open)
            Button("Save As…") { documentAction("saveDocumentAs:") }
                .keyboardShortcut("s", modifiers: [.command, .shift, .option])
                .disabled(!open)
            Button("Rename…") { documentAction("renameDocument:") }
                .disabled(!open)
            Button("Move To…") { documentAction("moveDocument:") }
                .disabled(!open)
            Menu("Revert To") {
                Button("Last Saved") { documentAction("revertDocumentToSaved:") }
                Button("Browse All Versions…") { documentAction("browseDocumentVersions:") }
            }
            .disabled(!saved)
        }
        CommandGroup(after: .saveItem) {
            Divider()
            Button("Export…") { model?.switchMode(to: .share) }
                .keyboardShortcut("e")
                .disabled(!open)
        }
    }
}

private struct ProjectEditAndViewCommands: Commands {
    @AppStorage("showDeviceHandles") private var deviceHandles = false

    var body: some Commands {
        let model = ActiveProject.shared.model
        let open = model?.input != nil

        CommandGroup(replacing: .undoRedo) {
            Button(model?.undoTitle ?? "Undo") {
                // Text fields keep their own typing undo.
                if let text = NSApp.keyWindow?.firstResponder as? NSTextView, text.undoManager?.canUndo == true {
                    text.undoManager?.undo()
                } else {
                    model?.undo()
                }
            }
            .keyboardShortcut("z")
            .disabled(!(model?.canUndo ?? false) && !FieldUndo.shared.canUndo)
            Button(model?.redoTitle ?? "Redo") {
                if let text = NSApp.keyWindow?.firstResponder as? NSTextView, text.undoManager?.canRedo == true {
                    text.undoManager?.redo()
                } else {
                    model?.redo()
                }
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
            .disabled(!(model?.canRedo ?? false) && !FieldUndo.shared.canRedo)
        }
        // Cut, copy, paste and select all act on the timeline unless you're typing in a field.
        CommandGroup(replacing: .pasteboard) {
            Button("Cut") { if typing() || model == nil { send(#selector(NSText.cut(_:))) } else { model?.cutTimelineSelection() } }
                .keyboardShortcut("x")
            Button("Copy") { if typing() || model == nil { send(#selector(NSText.copy(_:))) } else { model?.copyTimelineSelection() } }
                .keyboardShortcut("c")
            Button("Paste") { if typing() || !(model?.canPasteTimeline ?? false) { send(#selector(NSText.paste(_:))) } else { model?.pasteTimeline() } }
                .keyboardShortcut("v")
            Button("Duplicate") { model?.duplicateTimelineSelection() }
                .keyboardShortcut("d")
                .disabled(!(model?.hasTimelineSelection ?? false))
            Button("Delete") { if typing() || model == nil { send(#selector(NSText.delete(_:))) } else { model?.deleteAllSelected() } }
            Button("Select All") { if typing() || model == nil { send(#selector(NSText.selectAll(_:))) } else { model?.selectAllTimelineItems() } }
                .keyboardShortcut("a")
        }
        CommandGroup(after: .pasteboard) {
            Divider()
            Button(model?.styleTargetIsTitle == true ? "Copy Title Style" : "Copy Look") { model?.copyStyle() }
                .keyboardShortcut("c", modifiers: [.command, .option])
                .disabled(!open)
            Button(model?.styleTargetIsTitle == true ? "Paste Title Style" : "Paste Style or Look") { model?.pasteStyle() }
                .keyboardShortcut("v", modifiers: [.command, .option])
                .disabled(!open)
            Button("Paste Style to All Titles") { model?.pasteStyle(toAllTitles: true) }
                .disabled(model?.titles.isEmpty ?? true)
            Divider()
            Button("Copy Snapshot") { model?.copySnapshot() }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(!open)
        }
        // There's no help book; the action search is where to look something up, plus online docs.
        CommandGroup(replacing: .help) {
            Button("Search Actions…") { model?.showCommands = true }
                .disabled(model == nil)
            Divider()
            Button("\(AppInfo.name) Support…") {
                if let url = URL(string: "https://bezelcut.com/support") { NSWorkspace.shared.open(url) }
            }
            Button("Report a Problem…") {
                if let url = AppInfo.feedbackMailURL { NSWorkspace.shared.open(url) }
            }
            Button("Privacy Policy…") {
                if let url = URL(string: "https://bezelcut.com/privacy") { NSWorkspace.shared.open(url) }
            }
        }
        // What the timeline's Overlays and Animations menus add, plus the two generated passes.
        CommandMenu("Insert") {
            if let model {
                Group {
                    OverlayItems(model: model)
                    Divider()
                    AnimationItems(model: model)
                    Divider()
                    Button("Auto-Create & Export…") { model.showMakeVideo = true }
                        .keyboardShortcut("m", modifiers: [.command, .shift])
                        .disabled(!model.canPolish)
                    Button("Refine Current Video") { model.switchMode(to: .edit); model.polishWholeVideo() }
                        .disabled(!model.canPolish)
                        .help("Adjust camera moves, remove pauses and improve title readability without exporting. Undo restores your edit.")
                    Button("Direct the Whole Video") { model.switchMode(to: .edit); model.directCamera() }
                    Button("Snap to the Beat") { model.switchMode(to: .edit); model.snapToBeat() }
                        .disabled(model.beatClip == nil)
                    Button("Auto-Generate Captions") { model.generateCaptions() }
                        .disabled(model.transcribingCaptions)
                }
                .disabled(model.input == nil)
            } else {
                Button("Refine Current Video") {}.disabled(true)
            }
        }
        CommandMenu("Playback") {
            // Single keys (Space, I, O, J, K, L, arrows) are handled by AppModel's key
            // handler, so they never fire while typing in a text field.
            Button("Play/Pause  (Space)") { model?.preview.togglePlay() }
                .disabled(!open)
            Button("Back One Frame  (←)") { model?.step(frames: -1) }
                .disabled(!open)
            Button("Forward One Frame  (→)") { model?.step(frames: 1) }
                .disabled(!open)
            Divider()
            Button("Set In Point  (I)") { if let model { model.setTrim(start: model.preview.time) } }
                .disabled(!open)
            Button("Set Out Point  (O)") { if let model { model.setTrim(end: model.preview.time) } }
                .disabled(!open)
            Button("Clear Trim") { if let model { model.setTrim(start: 0, end: model.preview.duration) } }
                .disabled(!open)
            Divider()
            // ⌘B is Bold while a title is being typed, as its toolbar says; otherwise it splits.
            if model?.editingTitle != nil {
                Button("Bold") { model?.toggleBoldOfEditedTitle() }
                    .keyboardShortcut("b")
            } else {
                Button("Split at Playhead") { model?.splitAtPlayhead() }
                    .keyboardShortcut("b")
                    .disabled(!(model?.canEdit ?? false))
            }
            Button("Trim Start to Playhead") { model?.trimClipToPlayhead(start: true) }
                .keyboardShortcut("[", modifiers: [.option])
                .disabled(!(model?.canEdit ?? false))
            Button("Trim End to Playhead") { model?.trimClipToPlayhead(start: false) }
                .keyboardShortcut("]", modifiers: [.option])
                .disabled(!(model?.canEdit ?? false))
            Button("Nudge Left One Frame  (,)") { model?.nudgeSelection(frames: -1) }
                .disabled(model?.input == nil)
            Button("Nudge Right One Frame  (.)") { model?.nudgeSelection(frames: 1) }
                .disabled(model?.input == nil)
            Button("Previous Cut  (↑)") { model?.jumpToEditPoint(next: false) }
                .disabled(model?.input == nil)
            Button("Next Cut  (↓)") { model?.jumpToEditPoint(next: true) }
                .disabled(model?.input == nil)
            Button("Previous Tap  (⇧↑)") { model?.jumpToTap(next: false) }
                .disabled(model?.tapTimes.isEmpty ?? true)
            Button("Next Tap  (⇧↓)") { model?.jumpToTap(next: true) }
                .disabled(model?.tapTimes.isEmpty ?? true)
            Button("Split All Tracks at Playhead") { model?.splitAllTracks() }
                .keyboardShortcut("b", modifiers: [.command, .shift])
                .disabled(model?.input == nil)
            Button("Ripple Delete Clip at Playhead") { model?.deleteClipAtPlayhead() }
                .keyboardShortcut(.delete, modifiers: [.command])
                .disabled(!(model?.canDeleteClip ?? false))
            Button("Delete Clip, Leaving a Gap  (⌫)") { model?.deleteClipLeavingGap() }
                .disabled(!(model?.canDeleteClip ?? false))
            Button("Close Gaps in Track") { model?.closeGaps() }
                .disabled(!(model?.hasGaps ?? false))
            Button("Cut Out In–Out Range") { model?.cutTrimmedRange() }
                .keyboardShortcut("x", modifiers: [.command, .shift])
                .disabled(!(model?.canEdit ?? false))
            Button("Freeze Frame at Playhead") { model?.freezeAtPlayhead(seconds: 2) }
                .keyboardShortcut("f", modifiers: [.command, .shift])
                .disabled(!(model?.canEdit ?? false))
            Button("Reset Edits") { model?.resetEdits() }
                .disabled(!(model?.hasEdits ?? false))
        }
        CommandGroup(after: .sidebar) {
            Button("Search Actions…") { model?.showCommands.toggle() }
                .keyboardShortcut("k")
                .disabled(model == nil)
            Button("Give a Note…") { model?.openNote() }
                .keyboardShortcut("k", modifiers: [.command, .shift])
                .disabled(model?.input == nil)
            Divider()
            ForEach(AppMode.allCases) { mode in
                Button(mode.title) { model?.switchMode(to: mode) }
                    .keyboardShortcut(mode.shortcut, modifiers: [.command])
                    .disabled(!open)
            }
            Divider()
            Toggle("Show Social Safe Zones", isOn: Binding(
                get: { model?.showSafeZones ?? false },
                set: { model?.showSafeZones = $0 }))
                .keyboardShortcut("'", modifiers: [.command])
                .disabled(model == nil)
            Toggle("Show Device Handles", isOn: $deviceHandles)
                .help("Keep the rings and arrows on the device, not only while the pointer is over it")
            Button(model?.showInspector == true ? "Hide Inspector" : "Show Inspector") { model?.showInspector.toggle() }
                .keyboardShortcut("i", modifiers: [.command, .option])
                .disabled(model == nil)
            Divider()
            Button("Zoom In Timeline") { model?.zoomTimeline(by: 1.5) }
                .keyboardShortcut("=", modifiers: [.command])
                .disabled(!open || (model?.timelineZoom ?? 1) >= 12)
            Button("Zoom Out Timeline") { model?.zoomTimeline(by: 1 / 1.5) }
                .keyboardShortcut("-", modifiers: [.command])
                .disabled(!open || (model?.timelineZoom ?? 1) <= 1.01)
            Button("Fit Timeline") { model?.timelineZoom = 1 }
                .keyboardShortcut("0", modifiers: [.command])
                .disabled(!open)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// What a launch opens is decided once (see `startUp`).
    private var startedUp = false
    /// Finder or the Dock handed over files to open as the app started.
    private var openedFiles = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Also covers launching the bare binary from SwiftPM (no bundle).
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        Licence.shared.recheckIfDue()
        #if canImport(Sparkle)
        Updater.start()
        #endif
        // Agents (bezelcut-mcp) can work on the open projects, unless Settings says not.
        MainActor.assumeIsolated { AgentBridge.shared.update() }
        // AppKit asks for an empty window (below) once it knows none were brought back and no
        // file was opened. In case that question never reaches here, decide a moment later.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            MainActor.assumeIsolated { self.startUp() }
        }
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { true }

    func applicationOpenUntitledFile(_ sender: NSApplication) -> Bool {
        MainActor.assumeIsolated { startUp() }
        return true
    }

    /// A launch opens the file named on the command line, or else an empty window (offering
    /// unsaved work a 1.0 run left behind), unless macOS brought back the windows of last time
    /// or Finder opened files.
    @MainActor private func startUp() {
        guard !startedUp else { return }
        startedUp = true
        let controller = ProjectDocumentController.current
        if !AppModel.harness, let path = ContentView.launchPath(CommandLine.arguments.dropFirst()) {
            documentLog.info("launch opens \(path, privacy: .public)")
            controller.openFile(URL(fileURLWithPath: path))
            return
        }
        guard !openedFiles else { return }
        // The welcome window, as Xcode opens with; the screenshot harness and unsaved work left
        // from a 1.0 run want a project window.
        if AppModel.harness || AppModel.hasLegacyRecovery { controller.ensureWindow() } else { WelcomeWindow.shared.show() }
        if AppModel.hasLegacyRecovery, let empty = controller.emptyFrontProject() {
            // Once the window has finished coming up: an alert put up while it does is taken
            // down again within moments, unanswered.
            DispatchQueue.main.async { empty.model.offerRecovery() }
        }
    }

    /// Projects stay open in their windows; closing the last one leaves the app running, as
    /// other Mac apps that keep documents do.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { AgentBridge.shared.stop() }
    }

    /// Clicking the Dock icon with no window open opens an empty one.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        MainActor.assumeIsolated {
            let controller = ProjectDocumentController.current
            guard !flag, controller.projects.isEmpty else { return true }
            WelcomeWindow.shared.show()
            return false
        }
    }

    /// Projects and videos opened from Finder (or dropped on the Dock icon).
    func application(_ application: NSApplication, open urls: [URL]) {
        openedFiles = true
        // Opened once this call has returned, not inside it. Opening can put up an alert (a
        // project that can't be read), and one put up while the app is still being handed the
        // file that started it is taken down again within moments, unanswered.
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                for url in urls { ProjectDocumentController.current.openFile(url) }
            }
        }
    }

    /// A running export or screen recording, in any window, is stopped only once quitting is
    /// certain. (Unsaved projects are the documents' to ask about.)
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            guard !AppModel.harness else { return .terminateNow }
            let models = ProjectDocumentController.current.projects.map(\.model)
            if models.contains(where: \.isExporting) {
                let alert = NSAlert()
                alert.messageText = "An export is still running"
                alert.informativeText = "Quitting now stops it before the file is finished."
                alert.addButton(withTitle: "Keep Exporting")
                alert.addButton(withTitle: "Quit")
                guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
            }
            if let recording = models.first(where: \.isRecordingScreen) {
                let alert = NSAlert()
                alert.messageText = "\(recording.screenRecording?.deviceName ?? "A screen") is still being recorded"
                alert.informativeText = "Quitting stops the recording. What's been recorded so far is kept in the Orbito folder in Movies."
                alert.addButton(withTitle: "Keep Recording")
                alert.addButton(withTitle: "Stop and Quit")
                guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
            }
            let busy = models.filter { $0.isExporting || $0.isRecordingScreen }
            guard !busy.isEmpty else { return .terminateNow }
            // Quit once each export has stopped and removed its unfinished file, and each
            // recording has been finished into a file that plays.
            Task { @MainActor in
                for model in busy {
                    await model.stopExportAndWait(atMost: 5)
                    await model.finishRecordingAndWait(atMost: 5)
                }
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
