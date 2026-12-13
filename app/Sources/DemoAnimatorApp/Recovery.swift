import AnimatorKit
import AppKit
import Foundation

/// Unsaved work that Bezelcut 1.0 kept on disk after each change, offered back at the next launch
/// if the app hadn't quit normally. Projects are documents now, autosaved and brought back by
/// macOS itself, so nothing writes this file any more: what's here offers back, once, a copy a
/// 1.0 run left behind. (Remove after the release that follows 1.0.)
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
    /// build) had a file of its own.
    static var recoveryURL: URL {
        if let path = ProcessInfo.processInfo.environment["DEMO_ANIMATOR_RECOVERY_FILE"] { return URL(fileURLWithPath: path) }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        let id = Bundle.main.bundleIdentifier ?? "com.sambulosenda.orbito"
        let name = id == "com.sambulosenda.orbito" ? "Unsaved Changes.json" : "Unsaved Changes (\(id)).json"
        return support.appendingPathComponent("Orbito/Recovery/" + name)
    }

    /// Whether 1.0 left unsaved work behind.
    static var hasLegacyRecovery: Bool { !harness && FileManager.default.fileExists(atPath: recoveryURL.path) }

    func clearRecovery() {
        guard !Self.harness, !recoveryUnanswered else { return }
        try? FileManager.default.removeItem(at: Self.recoveryURL)
    }

    /// At launch, in an empty window: offers back unsaved work left by a 1.0 run that didn't
    /// quit. True when it was brought back.
    @discardableResult
    func offerRecovery() -> Bool {
        let url = Self.recoveryURL
        guard !Self.harness, let data = try? Data(contentsOf: url) else { return false }
        guard let file = try? JSONDecoder().decode(RecoveryFile.self, from: data) else {
            clearRecovery()
            return false
        }
        let when = file.saved.formatted(date: Calendar.current.isDateInToday(file.saved) ? .omitted : .abbreviated, time: .shortened)
        let alert = NSAlert()
        alert.messageText = "Bring back your unsaved changes to “\(file.name)”?"
        alert.informativeText = "Bezelcut didn't quit normally last time. Your changes were kept as they were at \(when). Bringing them back doesn't save them: you can look first, then save or not."
        alert.addButton(withTitle: "Bring Back")
        alert.addButton(withTitle: "Discard")
        // Until there is an answer, nothing removes the copy on disk.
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
                        self.recoveryUnanswered = false
                        if self.input == nil { self.offerRecovery() }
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
            // Brought back into an untitled window: saving it makes a project, wherever it's put.
            loadProject(project, footage: footage, from: nil, recovered: true)
            clearRecovery()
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
