import AnimatorBindings
import Foundation

/// The photoreal rooms behind the 3D desks. They're too big to come with the app (about 13 MB
/// each), so a room is downloaded the first time a desk needs it, and kept. Until it's here the
/// renderer draws its own simpler desk; an export waits for the room, or says it can't have it.
public enum Rooms {
    /// Where they're kept, a folder each (see `DeviceModels.stageFolder`).
    static var folder: URL { DeviceModels.stageFolder }

    /// Where they come from. `ORBITO_ROOMS_URL` overrides it (tests): what arrives must match
    /// the app's own list either way.
    static var source: URL {
        if let s = ProcessInfo.processInfo.environment["ORBITO_ROOMS_URL"], let url = URL(string: s) { return url }
        return URL(string: "https://bezelcut.com/rooms/\(version)")!
    }

    public static func isInstalled(_ room: String) -> Bool {
        FileManager.default.fileExists(atPath: folder.appendingPathComponent(room).appendingPathComponent("stage.bin").path)
    }

    /// Whether a desk drawn with `style` could need a room that isn't here.
    static func mayMiss(_ style: Style) -> Bool {
        style.stage != .none && style.stageRoom && !["phone", "desk"].allSatisfy { isInstalled("\(style.stage.id)-\($0)") }
    }

    public struct Unavailable: Error, CustomStringConvertible {
        public let why: String
        public var description: String {
            "This desk's room couldn't be downloaded (\(why)). Connect to the internet and try again, or turn off Photoreal Room in the Scene inspector's Desk Stage."
        }
    }

    /// Downloads a room unless it's here. Asked for twice at once, it's downloaded once; one
    /// that stops waiting (its task is cancelled) leaves the download to finish for next time.
    public static func fetch(_ room: String, progress: (@Sendable (Double) -> Void)? = nil) async throws {
        try await fetch(room, files: files[room] ?? [], progress: progress)
    }

    static func fetch(_ room: String, files: [PackFile], progress: (@Sendable (Double) -> Void)? = nil) async throws {
        if isInstalled(room) { return }
        guard !files.isEmpty else { throw Unavailable(why: "there's no room called “\(room)”") }
        let running = await downloads.join(room, files: files, progress: progress)
        let ended = Ended()
        Task { ended.set(await running.result) }
        while true {
            if let result = ended.get() { return try result.get() }
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    private final class Ended: @unchecked Sendable {
        private let lock = NSLock()
        private var result: Result<Void, Error>?
        func set(_ r: Result<Void, Error>) { lock.withLock { result = r } }
        func get() -> Result<Void, Error>? { lock.withLock { result } }
    }

    private static let downloads = Downloads()

    private actor Downloads {
        private var running: [String: Task<Void, Error>] = [:]
        private var listeners: [String: [@Sendable (Double) -> Void]] = [:]

        func join(_ room: String, files: [PackFile], progress: (@Sendable (Double) -> Void)?) -> Task<Void, Error> {
            if let progress { listeners[room, default: []].append(progress) }
            if let task = running[room] { return task }
            let task = Task {
                defer { running[room] = nil; listeners[room] = nil }
                do {
                    try await PackDownload.fetch(files, from: Rooms.source.appendingPathComponent(room), to: Rooms.folder.appendingPathComponent(room),
                                                 in: Rooms.folder, session: .shared) { done in Task { await self.tell(room, done) } }
                } catch {
                    throw Unavailable(why: "\(error)")
                }
            }
            running[room] = task
            return task
        }

        private func tell(_ room: String, _ done: Double) { listeners[room]?.forEach { $0(done) } }
    }
}
