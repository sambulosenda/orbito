import AnimatorKit
import AppKit
import OSLog
import SwiftUI

/// The document side of the app, logged so a flow can be followed as it happens:
/// `log stream --predicate 'subsystem == "com.sambulosenda.orbito" && category == "document"'`
let documentLog = Logger(subsystem: "com.sambulosenda.orbito", category: "document")

/// Runs `body` on the main thread and returns what it gives: AppKit calls a document's reading
/// and writing outside the main actor, though (as Bezelcut saves) on the main thread.
nonisolated func onMain<T: Sendable>(_ body: @MainActor () throws -> T) rethrows -> T {
    if Thread.isMainThread { return try MainActor.assumeIsolated(body) }
    return try DispatchQueue.main.sync { try MainActor.assumeIsolated(body) }
}

// MARK: - The project window in front

/// Which project the menus act on: the one whose window is in front.
@MainActor
@Observable
final class ActiveProject {
    static let shared = ActiveProject()
    /// The project whose window is main (kept while Settings or a panel is in front of it).
    private(set) var model: AppModel?
    /// The last project in front, for a new window to take its look from.
    @ObservationIgnored private(set) weak var last: AppModel?

    func becameMain(_ model: AppModel) {
        if self.model !== model { self.model = model }
        last = model
    }

    func closed(_ model: AppModel) {
        if self.model === model { self.model = nil }
        if last === model { last = nil }
    }
}

// MARK: - A project

/// One project: its file, its window, autosaving, Versions, Revert and the Edited mark are
/// AppKit's; what it edits is its `AppModel`. A project starts from a saved `.orbito` file, from
/// a recording or screenshot (untitled until saved), or empty (the window a launch opens).
@objc(OrbitoProjectDocument)
final class ProjectDocument: NSDocument {
    nonisolated static let typeName = "com.sambulosenda.orbito.project"

    let model = AppModel()
    /// A recording or screenshot this window was opened for, loaded once the window is up.
    var media: URL?
    /// What `read` found, shown once the window is up (a project read again by Revert is shown
    /// at once). Written by AppKit's reading, which isn't on the main actor.
    nonisolated(unsafe) private var readFile: ProjectFile?
    nonisolated(unsafe) private var readURL: URL?
    private var presented = false
    /// The save underway: where it goes (the file it ends up as, not the temporary file AppKit
    /// writes first) and why.
    private var saving: (url: URL, operation: NSDocument.SaveOperationType)?

    override init() {
        super.init()
        model.document = self
        // Undo is the project's own (AppModel's history), named for each step.
        hasUndoManager = false
    }

    override class var autosavesInPlace: Bool { !AppModel.harness }
    override class var readableTypes: [String] { [typeName] }
    override class var writableTypes: [String] { [typeName] }
    override class func isNativeType(_ type: String) -> Bool { type == typeName }

    override func fileNameExtension(forType typeName: String, saveOperation: NSDocument.SaveOperationType) -> String? { "orbito" }

    // MARK: Window

    override func makeWindowControllers() {
        addWindowController(ProjectWindowController(model: model))
        refreshWindow()
        // Once the window is up (shown by opening, or by macOS bringing back last time's
        // windows, which doesn't go through showWindows): showing the project can ask where a
        // recording is.
        DispatchQueue.main.async {
            guard !self.presented else { return }
            self.presented = true
            self.present()
        }
    }

    private func present() {
        if let file = readFile {
            readFile = nil
            // Read from somewhere other than its own file (a draft never saved, or changes
            // autosaved beside a file that couldn't be written): edited until it's saved.
            let unsaved = fileURL == nil || readURL != fileURL
            documentLog.info("present \(self.displayName ?? "", privacy: .public) unsaved=\(unsaved)")
            keepOutside = Set(file.keepOutside ?? [])
            // From another Mac: nothing from outside its package is copied in, by any save, until
            // its owner has seen which files the loaded project uses and said so (projectLoaded).
            if !AppModel.harness, let source = readURL ?? fileURL, inheritsReceived || ProjectPackage.isQuarantined(source) {
                receivedFrom = source
            }
            Task { @MainActor in
                if await !model.present(file, from: fileURL, savedIn: fileURL?.deletingLastPathComponent(), named: displayName, unsaved: unsaved, receivedFrom: receivedFrom) {
                    openFailed()
                }
            }
        } else if let media {
            self.media = nil
            model.loadMedia(media)
        }
    }

    // MARK: Files from this Mac named by a project from another

    /// Files a save never copies into the package (see `ProjectFile.keepOutside`).
    private var keepOutside: Set<String> = []

    /// Where a project that came from another Mac or the internet was opened from, until its
    /// owner has answered about the files on this Mac it uses. Meanwhile no save copies in
    /// anything from outside its own package.
    private var receivedFrom: URL?
    /// A duplicate of such a project made before that answer: it asks as the original would.
    var inheritsReceived = false

    /// The files on this Mac, outside the package `package`, that the project as loaded uses
    /// (where it found them: by path, relative path, bookmark or Locate…), links resolved, so
    /// neither another package nor a Media folder that links elsewhere counts as inside. A save
    /// would copy these in, and they'd leave with the project if it's sent on.
    private func filesOutside(_ package: URL) -> [URL] {
        var seen = Set<String>()
        let used = (model.projectFile(savedIn: nil)?.filesInUse ?? []) + model.codeClipsPlayed.flatMap(\.picturesNamed)
        return used.map(\.standardizedFileURL).filter {
            seen.insert($0.path).inserted && !keepOutside.contains($0.path)
                && !ProjectPackage.isInside($0, package: package) && ProjectPackage.isEmbeddable($0)
        }
    }

    private func askAboutCopying(_ files: [URL]) {
        guard let window = windowControllers.first?.window else { return }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let listed = files.prefix(6).map { url -> String in
            let folder = url.deletingLastPathComponent().path
            return "• \(url.lastPathComponent) (in \(folder.hasPrefix(home) ? "~" + folder.dropFirst(home.count) : folder))"
        }
        let more = files.count > 6 ? "\n• and \(files.count - 6) more" : ""
        let alert = NSAlert()
        alert.messageText = "Copy files from this Mac into “\(displayName ?? "this project")”?"
        alert.informativeText = "This project came from another Mac or the internet, and uses files that are on this Mac:\n\n\(listed.joined(separator: "\n"))\(more)\n\nA project keeps copies of the files it uses, and they go with it when it's sent on. If you don't copy them, the project still uses them here, from where they are."
        alert.addButton(withTitle: "Don't Copy")
        alert.addButton(withTitle: "Copy Into Project")
        documentLog.info("asking about \(files.count) files from this Mac")
        alert.beginSheetModal(for: window) { response in
            // Kept out from the moment they were found (projectLoaded), so every package written
            // meanwhile, a duplicate's too, names them as not to be copied; only a yes lets them in.
            if response == .alertSecondButtonReturn {
                documentLog.info("copying \(files.count) files from this Mac into the project")
                self.keepOutside.subtract(files.map(\.path))
            }
            // The answer goes into the project with its next save (keepOutside). A project closed
            // without a change is left as it came, and asks again when next opened.
            self.receivedFrom = nil
        }
    }

    /// The untitled window takes the recording's name; a saved project its file's; a duplicate
    /// the name AppKit gives it ("… copy").
    override var displayName: String! {
        get {
            if let givenName { return givenName }
            if fileURL == nil, let input = model.input { return input.deletingPathExtension().lastPathComponent }
            return super.displayName
        }
        set {
            givenName = newValue
            super.displayName = newValue
        }
    }
    private var givenName: String?

    /// Saving as, renaming and moving change it: the project follows, and a name given to a
    /// duplicate gives way to the file's.
    nonisolated override var fileURL: URL? {
        didSet {
            let url = fileURL
            onMain {
                self.model.projectURL = url
                if url != nil { self.givenName = nil }
            }
        }
    }

    /// File > Duplicate: "… copy" until it's saved. (Left to AppKit's name, a copy, being
    /// untitled, would take the recording's name once loaded: the same as the original's.)
    override func duplicate() throws -> NSDocument {
        let name = displayName
        let copy = try super.duplicate()
        if let name { copy.displayName = "\(name) copy" }
        // A copy of a project from another Mac whose question isn't answered yet asks it too.
        if receivedFrom != nil { (copy as? ProjectDocument)?.inheritsReceived = true }
        return copy
    }

    /// What's open couldn't be shown (a recording that can't be read or found): its window closes,
    /// unless it was the empty window something was dropped into, which stays as it was.
    func openFailed() {
        guard fileURL != nil || wasOpenedForFile else { return }
        documentLog.info("open failed, closing \(self.displayName ?? "", privacy: .public)")
        close()
        ProjectDocumentController.current.ensureWindow()
    }

    /// Made for a file (a project, recording or screenshot), not the empty window of a launch.
    var wasOpenedForFile = false

    private var closed = false

    override func close() {
        // AppKit can close a document twice (its window, then the document itself).
        if !closed {
            closed = true
            documentLog.info("close \(self.displayName ?? "", privacy: .public)")
            model.tearDown()
            ActiveProject.shared.closed(model)
        }
        super.close()
    }

    // MARK: Changes

    /// Undo history moved (a step, an undo or a redo): AppKit autosaves, and the window's Edited
    /// mark follows the project.
    func modelChanged() {
        updateChangeCount(.changeDone)
        refreshWindow()
    }

    /// A project or recording finished loading. What's on screen is what's in the file, unless
    /// it came from a draft or a recording was found by hand.
    func projectLoaded() {
        updateChangeCount(model.isEdited ? .changeDone : .changeCleared)
        refreshWindow()
        if let received = receivedFrom {
            let files = filesOutside(received)
            if files.isEmpty {
                receivedFrom = nil
            } else {
                keepOutside.formUnion(files.map(\.path))
                askAboutCopying(files)
            }
        }
    }

    private func refreshWindow() {
        documentLog.debug("\(self.displayName ?? "", privacy: .public) edited=\(self.isDocumentEdited) file=\(self.fileURL?.path ?? "none", privacy: .public)")
        for controller in windowControllers {
            controller.synchronizeWindowTitleWithDocumentName()
            controller.setDocumentEdited(isDocumentEdited)
            // An empty window isn't brought back next time (a launch opens one anyway).
            controller.window?.isRestorable = model.input != nil || fileURL != nil
        }
    }

    /// The project's own idea of changes since it was saved (or opened), which knows an undo back
    /// to the saved state. (The harness quits without being asked about anything.)
    override var isDocumentEdited: Bool { AppModel.harness ? false : model.isEdited }

    // MARK: Reading and writing

    nonisolated override func read(from url: URL, ofType typeName: String) throws {
        documentLog.info("read \(url.path, privacy: .public)")
        readFile = try ProjectFile.read(from: url)
        readURL = url
        // Revert (and Versions' Restore) read into a project already on screen.
        if onMain({ self.presented }) {
            Task { @MainActor in self.present() }
        }
    }

    /// Writes the project as a package at `url` (AppKit's temporary place for it while saving,
    /// swapped in for the old one once it's whole).
    nonisolated override func write(to url: URL, ofType typeName: String) throws {
        let contents = try onMain { try self.packageContents() }
        documentLog.info("write \(contents.json.count) bytes and \(contents.copies.count) files to \(url.path, privacy: .public)")
        try ProjectPackage.write(json: contents.json, copies: contents.copies, to: url)
    }

    /// Each file the project uses, to where the last save put its copy in the package.
    private var lastPackaged: [String: String] = [:]

    /// The package's contents. Recordings are also noted relative to the folder the package is
    /// saved in (not the temporary one AppKit writes it to first). An autosaved draft copies in
    /// only what's already in a package, and names the rest where they are.
    private func packageContents() throws -> AppModel.PackageContents {
        let dir: URL?
        if let saving {
            dir = saving.operation == .autosaveElsewhereOperation ? nil : saving.url.deletingLastPathComponent()
        } else {
            dir = fileURL?.deletingLastPathComponent()
        }
        let draft = saving?.operation == .autosaveElsewhereOperation
        let current = [fileURL, autosavedContentsFileURL].compactMap { $0 }.first(where: ProjectPackage.isPackage)
        let contents = try model.packageContents(savedIn: dir, embedOthers: !draft && receivedFrom == nil, current: current,
                                                 lastPackaged: lastPackaged, keepOutside: keepOutside)
        lastPackaged.merge(contents.packaged) { $1 }
        return contents
    }

    override func save(to url: URL, ofType typeName: String, for saveOperation: NSDocument.SaveOperationType,
                       completionHandler: @escaping (Error?) -> Void) {
        documentLog.info("save (\(saveOperation.rawValue)) to \(url.path, privacy: .public)")
        saving = (url, saveOperation)
        super.save(to: url, ofType: typeName, for: saveOperation) { error in
            MainActor.assumeIsolated {
                self.saving = nil
                if let error {
                    documentLog.error("save failed: \(error.localizedDescription, privacy: .public)")
                } else if saveOperation == .saveOperation || saveOperation == .saveAsOperation {
                    // Saved by asking (not autosaved): what's on screen is now the saved state.
                    self.model.didSave(to: url)
                    self.updateChangeCount(.changeCleared)
                    self.refreshWindow()
                }
            }
            completionHandler(error)
        }
    }

    override func prepareSavePanel(_ savePanel: NSSavePanel) -> Bool {
        // A new project goes beside its recording (or in Movies/Orbito when sandboxed).
        if fileURL == nil { savePanel.directoryURL = model.workingFolder }
        return true
    }
}

// MARK: - Its window

/// The window a project is edited in: the SwiftUI editor in an AppKit window, whose title, file
/// icon, Edited mark and tabs are the document's. SwiftUI builds the toolbar.
@MainActor
final class ProjectWindowController: NSWindowController, NSWindowDelegate {
    let model: AppModel

    init(model: AppModel) {
        self.model = model
        let host = NSHostingController(rootView: ContentView().environment(model).environment(ZeroTouchRun.shared))
        // The toolbar (and the subtitle) come from ContentView; the title is the document's.
        host.sceneBridgingOptions = [.toolbars]
        host.sizingOptions = [.minSize]
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1440, height: 900),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.contentViewController = host
        window.setContentSize(NSSize(width: 1440, height: 900))
        window.contentMinSize = NSSize(width: 1100, height: 680)
        window.toolbarStyle = .unified
        // Windows of projects join as tabs (Window > Merge All Windows, or always with the
        // system's "Prefer tabs" setting).
        window.tabbingIdentifier = "OrbitoProject"
        window.center()
        super.init(window: window)
        window.delegate = self
        shouldCascadeWindows = true
        windowFrameAutosaveName = "OrbitoProject"
        model.window = window
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    func windowDidBecomeMain(_ notification: Notification) {
        ActiveProject.shared.becameMain(model)
    }

    func windowDidResignMain(_ notification: Notification) {
        // The colour panel was changing a colour in this project; it mustn't go on doing so
        // from another window.
        ColorPanelLink.shared.detach()
    }

    /// A running export or recording is stopped only once that's certain.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard !AppModel.harness, model.isExporting || model.isRecordingScreen else { return true }
        let alert = NSAlert()
        if model.isExporting {
            alert.messageText = "An export is still running"
            alert.informativeText = "Closing the window stops it before the file is finished."
            alert.addButton(withTitle: "Keep Exporting")
        } else {
            alert.messageText = "\(model.screenRecording?.deviceName ?? "A screen") is still being recorded"
            alert.informativeText = "Closing the window stops the recording. What's been recorded so far is kept in the Orbito folder in Movies."
            alert.addButton(withTitle: "Keep Recording")
        }
        alert.addButton(withTitle: "Stop and Close")
        alert.beginSheetModal(for: sender) { response in
            guard response == .alertSecondButtonReturn else { return }
            Task { @MainActor in
                await self.model.stopExportAndWait(atMost: 5)
                await self.model.finishRecordingAndWait(atMost: 5)
                sender.performClose(nil)
            }
        }
        return false
    }
}

// MARK: - Opening

/// Opens projects as documents, and recordings and screenshots as new untitled projects.
final class ProjectDocumentController: NSDocumentController {
    static var current: ProjectDocumentController {
        // Made in the App's init, before anything else asks for the shared controller.
        NSDocumentController.shared as! ProjectDocumentController
    }

    var projects: [ProjectDocument] { documents.compactMap { $0 as? ProjectDocument } }

    // Projects are the only kind of document, also in a build without Info.plist (the
    // screenshot harness runs the bare binary).
    override func documentClass(forType typeName: String) -> AnyClass? { ProjectDocument.self }
    override var defaultType: String? { ProjectDocument.typeName }
    override var documentClassNames: [String] { [NSStringFromClass(ProjectDocument.self)] }
    override func typeForContents(of url: URL) throws -> String {
        AppModel.isProject(url) ? ProjectDocument.typeName : try super.typeForContents(of: url)
    }

    /// A new project starts with the look, motion and format of the one in front.
    override func makeUntitledDocument(ofType typeName: String) throws -> NSDocument {
        let document = try super.makeUntitledDocument(ofType: typeName)
        if let project = document as? ProjectDocument, let last = ActiveProject.shared.last {
            project.model.takeLook(from: last)
        }
        return document
    }

    /// Finder, the Dock, Open Recent and the command line all come through here.
    override func openDocument(withContentsOf url: URL, display displayDocument: Bool,
                               completionHandler: @escaping (NSDocument?, Bool, Error?) -> Void) {
        guard AppModel.isProject(url) else {
            completionHandler(openMedia(url), false, nil)
            return
        }
        documentLog.info("open project \(url.path, privacy: .public)")
        let empty = emptyFrontProject()
        super.openDocument(withContentsOf: url, display: displayDocument) { document, alreadyOpen, error in
            (document as? ProjectDocument)?.wasOpenedForFile = true
            // The empty window of a launch makes way for the project, as TextEdit's does.
            if error == nil, !alreadyOpen, let empty, empty !== document { empty.close() }
            completionHandler(document, alreadyOpen, error)
        }
    }

    /// Opens a project, recording or screenshot the way File > Open does, saying why if it can't.
    func openFile(_ url: URL) {
        openDocument(withContentsOf: url, display: true) { _, _, error in
            if let error, (error as NSError).code != NSUserCancelledError {
                self.presentError(error)
            }
        }
    }

    /// A recording or screenshot fills the empty window in front, or else opens as a new
    /// untitled project of its own.
    @discardableResult
    func openMedia(_ url: URL) -> ProjectDocument? {
        documentLog.info("open media \(url.path, privacy: .public)")
        if let empty = emptyFrontProject() {
            empty.model.loadMedia(url)
            empty.showWindows()
            return empty
        }
        guard let project = try? makeUntitledDocument(ofType: ProjectDocument.typeName) as? ProjectDocument else { return nil }
        project.media = url
        project.wasOpenedForFile = true
        addDocument(project)
        project.makeWindowControllers()
        project.showWindows()
        return project
    }

    /// The project in front when nothing is open in it yet (the window a launch opens).
    func emptyFrontProject() -> ProjectDocument? {
        let front = (currentDocument as? ProjectDocument) ?? (projects.count == 1 ? projects.first : nil)
        guard let front, front.fileURL == nil, front.media == nil, front.model.input == nil else { return nil }
        return front
    }

    /// There is always a window to drop a recording on while the app is in front.
    func ensureWindow() {
        guard projects.isEmpty else { return }
        documentLog.info("no project windows: opening an empty one")
        do {
            _ = try openUntitledDocumentAndDisplay(true)
        } catch {
            documentLog.error("couldn't open an empty window: \(error.localizedDescription, privacy: .public)")
        }
    }
}
