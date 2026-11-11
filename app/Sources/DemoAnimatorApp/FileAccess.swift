import Foundation

/// The App Store's copy of the app runs in the sandbox. There it can read and write only what
/// its user has handed it (through the open and save panels, a drop, or a file opened from
/// Finder), and only until it quits. A bookmark is how it gets back to such a file in a later
/// run: one is kept beside every path that is remembered (the recent files, and the files a
/// project uses). The copy downloaded directly is not sandboxed; there a path is enough, and
/// nothing here does anything.
enum FileAccess {
    /// True in the sandboxed copy. (The system sets this for every sandboxed process.)
    static let sandboxed = ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil

    /// A bookmark that gets back to `url` in a later run, for a file there is access to now.
    static func bookmark(for url: URL) -> Data? {
        guard sandboxed else { return nil }
        return try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    /// Bookmarks for several files, by path, to save beside those paths. Nil when there are none.
    static func bookmarks(for urls: [URL]) -> [String: Data]? {
        guard sandboxed else { return nil }
        var table: [String: Data] = [:]
        for url in urls where table[url.path] == nil { table[url.path] = bookmark(for: url) }
        return table.isEmpty ? nil : table
    }

    /// Gets access back to the file a bookmark was made for (until the app quits), and says
    /// where that file is now: it may have been moved or renamed since.
    @discardableResult
    static func regain(_ bookmark: Data) -> URL? {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark, options: .withSecurityScope, relativeTo: nil,
                                 bookmarkDataIsStale: &stale) else { return nil }
        _ = url.startAccessingSecurityScopedResource()
        return url
    }

    /// Gets access back to every file in a saved table. Returns, for the files that are no
    /// longer where their path says, where they are now.
    @discardableResult
    static func regain(_ table: [String: Data]?) -> [String: URL] {
        var moved: [String: URL] = [:]
        for (path, bookmark) in table ?? [:] {
            if let url = regain(bookmark), url.standardizedFileURL.path != URL(fileURLWithPath: path).standardizedFileURL.path {
                moved[path] = url
            }
        }
        return moved
    }
}
