import AnimatorKit
import AppKit
import Foundation

/// What every project window shares: the saved looks and motions, the recent files, and the
/// timeline items copied with ⌘C. Each window's model reads and changes these here, so a look
/// saved in one window is in the others' trays, and items copied in one paste into another.
@MainActor
@Observable
final class AppWide {
    static let shared = AppWide()

    /// Looks and motions you saved, for every project.
    var presets = PresetLibrary.load()
    /// Whole scenes you saved, for every project.
    var templates = TemplateStore.load()
    /// Recordings and projects opened lately, newest first (File > Open Recent and the empty window).
    private(set) var recentFiles: [URL] = []
    /// Timeline items copied with ⌘C or ⌘X, for ⌘V.
    var timelineClipboard: [TimelineItem] = []
    /// The last name prompt's checkbox answer.
    @ObservationIgnored var lastNameCheckbox = false

    private static let recentFilesKey = "recentFiles"
    private static let recentBookmarksKey = "recentBookmarks"

    private init() {
        recentFiles = (UserDefaults.standard.stringArray(forKey: Self.recentFilesKey) ?? []).map { URL(fileURLWithPath: $0) }
        // In the sandbox the recent files can only be seen, and opened, through their bookmarks.
        FileAccess.regain(UserDefaults.standard.dictionary(forKey: Self.recentBookmarksKey) as? [String: Data])
    }

    func noteRecent(_ url: URL) {
        NSDocumentController.shared.noteNewRecentDocumentURL(url)
        recentFiles = ([url] + recentFiles.filter { $0.standardizedFileURL != url.standardizedFileURL }).prefix(10).map { $0 }
        // Kept here too: the system's list holds only projects, and not the recordings.
        UserDefaults.standard.set(recentFiles.map(\.path), forKey: Self.recentFilesKey)
        saveRecentBookmarks(adding: url)
    }

    func clearRecents() {
        NSDocumentController.shared.clearRecentDocuments(nil)
        recentFiles = []
        UserDefaults.standard.removeObject(forKey: Self.recentFilesKey)
        UserDefaults.standard.removeObject(forKey: Self.recentBookmarksKey)
    }

    /// Takes a file that can't be opened any more out of the recents.
    func forgetRecent(_ url: URL) {
        recentFiles.removeAll { $0.standardizedFileURL == url.standardizedFileURL }
        UserDefaults.standard.set(recentFiles.map(\.path), forKey: Self.recentFilesKey)
        saveRecentBookmarks()
    }

    /// The way back to each recent file in a later run of the sandboxed copy (see FileAccess).
    private func saveRecentBookmarks(adding url: URL? = nil) {
        guard FileAccess.sandboxed else { return }
        var table = UserDefaults.standard.dictionary(forKey: Self.recentBookmarksKey) as? [String: Data] ?? [:]
        if let url, let bookmark = FileAccess.bookmark(for: url) { table[url.path] = bookmark }
        let kept = Set(recentFiles.map(\.path))
        UserDefaults.standard.set(table.filter { kept.contains($0.key) }, forKey: Self.recentBookmarksKey)
    }
}
