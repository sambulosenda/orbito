import AnimatorKit
import AppKit
import Foundation

/// Unsaved work, kept on disk for as long as it is unsaved, so that a crash, a forced quit or a
/// power cut doesn't take it. It is written a moment after each change, removed when the work
/// is saved or given up (Don't Save, or opening something else), and offered back the next
/// time the app starts if it is still there.
struct RecoveryFile: Codable {
    var project: ProjectFile
    /// The saved project these changes belong to (nil: a recording never saved as a project).
    var projectPath: String?
    /// What the window was called.
    var name: String
    var saved: Date
}

extension AppModel {
    /// DEMO_ANIMATOR_RECOVERY_FILE overrides it (tests). A copy under another bundle id (a test
    /// build) keeps a file of its own, so it never offers the main copy's work or overwrites it.
    static var recoveryURL: URL {
        if let path = ProcessInfo.processInfo.environment["DEMO_ANIMATOR_RECOVERY_FILE"] { return URL(fileURLWithPath: path) }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        let id = Bundle.main.bundleIdentifier ?? "com.sambulosenda.orbito"
        let name = id == "com.sambulosenda.orbito" ? "Unsaved Changes.json" : "Unsaved Changes (\(id)).json"
        return support.appendingPathComponent("Orbito/Recovery/" + name)
    }

    private static var keepsRecovery: Bool { ProcessInfo.processInfo.environment["DEMO_ANIMATOR_SHOTS"] == nil }

    /// Writes the recovery copy once changes have stopped for a moment.
    func scheduleRecoverySave() {
        guard Self.keepsRecovery else { return }
        recoveryTask?.cancel()
        recoveryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.saveRecovery()
        }
    }

    private func saveRecovery() {
        guard !recoveryUnanswered else { return }
        guard isEdited, let project = projectFile(savedIn: nil) else { clearRecovery(); return }
        let file = RecoveryFile(project: project, projectPath: projectURL?.path, name: fileName, saved: Date())
        guard let data = try? JSONEncoder().encode(file) else { return }
        let url = Self.recoveryURL
        // Off the main thread: the file is small, the disk may not be quick.
        Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }

    func clearRecovery() {
        recoveryTask?.cancel()
        recoveryTask = nil
        guard Self.keepsRecovery, !recoveryUnanswered else { return }
        try? FileManager.default.removeItem(at: Self.recoveryURL)
    }

    /// At launch: offers back unsaved work left by a run that didn't quit. True when it was
    /// brought back (so nothing else should be opened over it).
    func offerRecovery() -> Bool {
        let url = Self.recoveryURL
        guard Self.keepsRecovery, let data = try? Data(contentsOf: url) else { return false }
        guard let file = try? JSONDecoder().decode(RecoveryFile.self, from: data) else {
            clearRecovery()
            return false
        }
        let when = file.saved.formatted(date: Calendar.current.isDateInToday(file.saved) ? .omitted : .abbreviated, time: .shortened)
        let alert = NSAlert()
        alert.messageText = "Bring back your unsaved changes to “\(file.name)”?"
        alert.informativeText = "Orbito didn't quit normally last time. Your changes were kept as they were at \(when). Bringing them back doesn't save them: you can look first, then save or not."
        alert.addButton(withTitle: "Bring Back")
        alert.addButton(withTitle: "Discard")
        // Until there is an answer, nothing replaces or removes the copy on disk: not the
        // autosave of whatever is in the window while the question is up, either.
        recoveryUnanswered = true
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            recoveryUnanswered = false
        case .alertSecondButtonReturn:
            recoveryUnanswered = false
            clearRecovery()
            return false
        default:
            // Not answered: the question couldn't be put (it comes back at once when the app
            // starts behind a locked screen). Nobody chose to discard the work, so it stays
            // where it is and is offered again when the app is next in front.
            if recoveryObserver == nil {
                recoveryObserver = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        if let observer = self.recoveryObserver { NotificationCenter.default.removeObserver(observer) }
                        self.recoveryObserver = nil
                        _ = self.offerRecovery()
                    }
                }
            }
            return false
        }
        do {
            var project = file.project
            project.follow(FileAccess.regain(project.bookmarks))
            let footage = try footage(of: project, savedIn: nil)
            mode = .edit
            loadProject(project, footage: footage, from: file.projectPath.map { URL(fileURLWithPath: $0) }, recovered: true)
            return true
        } catch {
            // Without its recording there is nothing to show the changes on.
            clearRecovery()
            let failed = NSAlert()
            failed.messageText = "Couldn't bring back “\(file.name)”"
            failed.informativeText = (error as? ProjectError)?.description ?? "The recording it used can't be found."
            failed.runModal()
            return false
        }
    }
}
