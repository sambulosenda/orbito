import CryptoKit
import Foundation

/// The scene a project plays in, by name: "desk/front_push" is the desk scene's front shot.
/// Saved with the project; `SceneLibrary` finds the pack on this Mac.
public struct SceneChoice: Codable, Equatable, Sendable {
    /// The scene and the shot, "scene/shot".
    public var id: String
    /// Screen brightness (see `SceneOptions.brightness`).
    public var brightness: Float = 0.9
    /// The screen the main recording goes on; nil picks by its shape.
    public var mainScreen: String? = nil

    public init(id: String, brightness: Float = 0.9, mainScreen: String? = nil) {
        self.id = id
        self.brightness = brightness
        self.mainScreen = mainScreen
    }

    /// "Desk · Front Push": the scene and the shot, as a person reads them.
    public var title: String {
        guard let (scene, shot) = SceneLibrary.parts(id) else { return id }
        return "\(SceneLibrary.title(scene)) · \(SceneLibrary.title(shot))"
    }

    /// As the renderer takes it. The pack may not be on this Mac yet: drawing then says so.
    public var options: SceneOptions {
        SceneOptions(pack: SceneLibrary.folder(for: id), brightness: brightness, mainScreen: mainScreen)
    }
}

/// The pre-rendered scenes on this Mac, and the ones that can be downloaded.
///
/// A shot is a folder `<scene>/<shot>/` holding a pack (see `ScenePack`). They are looked for in
/// the app's own resources, then in Application Support, where downloads go.
public enum SceneLibrary {
    public struct Shot: Identifiable, Sendable, Equatable {
        /// "desk/front_push".
        public let id: String
        /// "Front Push".
        public let title: String
        /// "Desk".
        public let sceneTitle: String
        /// Where its pack is, or goes once downloaded.
        public let folder: URL
        public let installed: Bool
        public let portrait: Bool
        public let seconds: Double
        /// Its screens' names ("display", "phone").
        public let screens: [String]
        /// A small picture of it: a file once installed, else on the web.
        public let poster: URL
        /// What a download fetches (nil: not in the catalogue).
        public let download: Download?

        public struct Download: Sendable, Equatable {
            public let base: URL
            public let files: [File]
            public var bytes: Int { files.reduce(0) { $0 + $1.bytes } }
        }

        public struct File: Sendable, Equatable, Decodable {
            public let name: String
            public let bytes: Int
            public let sha256: String
        }
    }

    /// Where downloads go. `ORBITO_SCENES_FOLDER` overrides it (tests, the QA copy).
    public static var installFolder: URL {
        if let path = ProcessInfo.processInfo.environment["ORBITO_SCENES_FOLDER"], !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("Orbito/Scenes", isDirectory: true)
    }

    /// The list of scenes to download. `ORBITO_SCENES_URL` overrides it (tests).
    public static var catalogueURL: URL {
        if let s = ProcessInfo.processInfo.environment["ORBITO_SCENES_URL"], let url = URL(string: s) { return url }
        return URL(string: "https://orbitostudio.app/scenes/index.json")!
    }

    /// Every folder scenes are read from, the first that has a shot winning.
    static var roots: [URL] {
        [installFolder, Bundle.main.resourceURL?.appendingPathComponent("Scenes", isDirectory: true)].compactMap { $0 }
    }

    /// A scene or shot name: lower-case letters, digits and underscores, so a name from a
    /// catalogue can never be a path out of the scenes folder.
    static func isName(_ s: String) -> Bool {
        !s.isEmpty && s.count <= 64 && s.allSatisfy { ($0.isASCII && ($0.isLowercase || $0.isNumber)) || $0 == "_" }
    }

    static func parts(_ id: String) -> (scene: String, shot: String)? {
        let p = id.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard p.count == 2, isName(p[0]), isName(p[1]) else { return nil }
        return (p[0], p[1])
    }

    /// Where the shot's pack is, or where a download would put it.
    public static func folder(for id: String) -> URL {
        guard let (scene, shot) = parts(id) else { return installFolder.appendingPathComponent("unknown", isDirectory: true) }
        let found = roots.map { $0.appendingPathComponent(scene).appendingPathComponent(shot, isDirectory: true) }
            .first { FileManager.default.fileExists(atPath: $0.appendingPathComponent("shot.json").path) }
        return found ?? installFolder.appendingPathComponent(scene).appendingPathComponent(shot, isDirectory: true)
    }

    public static func isInstalled(_ id: String) -> Bool {
        FileManager.default.fileExists(atPath: folder(for: id).appendingPathComponent("shot.json").path)
    }

    /// "front_push" as a title: "Front Push". A vertical shot's "v_" isn't part of its name.
    static func title(_ name: String) -> String {
        let name = name.hasPrefix("v_") ? String(name.dropFirst(2)) : name
        return name.split(separator: "_").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    /// The shots on this Mac, by scene then name, landscape ones first.
    public static func installed() -> [Shot] {
        let fm = FileManager.default
        var seen = Set<String>(), shots: [Shot] = []
        for root in roots {
            for scene in (try? fm.contentsOfDirectory(atPath: root.path))?.sorted() ?? [] where isName(scene) {
                let sceneFolder = root.appendingPathComponent(scene, isDirectory: true)
                for shot in (try? fm.contentsOfDirectory(atPath: sceneFolder.path))?.sorted() ?? [] where isName(shot) {
                    let id = "\(scene)/\(shot)"
                    guard !seen.contains(id), let pack = try? ScenePack.load(sceneFolder.appendingPathComponent(shot, isDirectory: true)) else { continue }
                    seen.insert(id)
                    shots.append(Shot(id: id, title: title(shot), sceneTitle: title(scene), folder: pack.folder, installed: true,
                                      portrait: pack.isPortrait, seconds: pack.duration, screens: pack.screens.map(\.id),
                                      poster: pack.poster, download: nil))
                }
            }
        }
        return ordered(shots)
    }

    private static func ordered(_ shots: [Shot]) -> [Shot] {
        shots.sorted { a, b in
            let (sa, sb) = (parts(a.id)?.scene ?? "", parts(b.id)?.scene ?? "")
            if sa != sb { return sa < sb }
            if a.portrait != b.portrait { return !a.portrait }
            return a.id < b.id
        }
    }

    private struct Catalogue: Decodable {
        struct Entry: Decodable {
            let id: String
            let portrait: Bool
            let seconds: Double
            let screens: [String]
            let files: [Shot.File]
        }
        let version: Int
        let shots: [Entry]
    }

    /// Every shot there is: the ones on this Mac and the ones the catalogue offers. Off line,
    /// or with no catalogue yet, it is the installed ones.
    public static func all(session: URLSession = .shared) async -> [Shot] {
        let here = installed()
        let url = catalogueURL
        guard let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse).map({ $0.statusCode == 200 }) ?? true,
              let list = try? JSONDecoder().decode(Catalogue.self, from: data), list.version == 1 else { return here }
        let base = url.deletingLastPathComponent()
        var shots = here
        for e in list.shots {
            guard let (scene, shot) = parts(e.id), !here.contains(where: { $0.id == e.id }),
                  e.files.allSatisfy({ isFileName($0.name) }), e.files.contains(where: { $0.name == "shot.json" }) else { continue }
            let from = base.appendingPathComponent(scene).appendingPathComponent(shot, isDirectory: true)
            shots.append(Shot(id: e.id, title: title(shot), sceneTitle: title(scene), folder: folder(for: e.id), installed: false,
                              portrait: e.portrait, seconds: e.seconds, screens: e.screens,
                              poster: from.appendingPathComponent("poster.jpg"), download: .init(base: from, files: e.files)))
        }
        return ordered(shots)
    }

    /// A pack's file: a plain name, nothing that climbs out of its folder.
    static func isFileName(_ s: String) -> Bool {
        !s.isEmpty && s.count <= 64 && !s.hasPrefix(".") && s.allSatisfy { ($0.isASCII && ($0.isLetter || $0.isNumber)) || $0 == "_" || $0 == "." }
    }

    public enum DownloadError: Error, CustomStringConvertible {
        case notOffered(String)
        case failed(String)

        public var description: String {
            switch self {
            case .notOffered(let id): return "The scene “\(id)” isn't on this Mac, and isn't offered for download."
            case .failed(let why): return "The scene didn't download: \(why)"
            }
        }
    }

    /// Downloads a shot's pack into `installFolder`. Each file is checked against the
    /// catalogue's hash, and the pack appears only once it is whole.
    public static func download(_ shot: Shot, session: URLSession = .shared, progress: (@Sendable (Double) -> Void)? = nil) async throws {
        guard let download = shot.download, let (scene, name) = parts(shot.id) else { throw DownloadError.notOffered(shot.id) }
        let fm = FileManager.default
        let staging = installFolder.appendingPathComponent(".incoming-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        } catch {
            throw DownloadError.failed(error.localizedDescription)
        }
        defer { try? fm.removeItem(at: staging) }
        let total = max(1, download.bytes)
        var done = 0
        progress?(0)
        for file in download.files {
            guard isFileName(file.name) else { throw DownloadError.failed("its list names a file that isn't a pack's (\(file.name))") }
            let tmp: URL, response: URLResponse
            do {
                (tmp, response) = try await session.download(from: download.base.appendingPathComponent(file.name))
            } catch {
                throw DownloadError.failed(error.localizedDescription)
            }
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                throw DownloadError.failed("\(file.name) answered \(http.statusCode)")
            }
            guard let data = try? Data(contentsOf: tmp, options: .mappedIfSafe),
                  SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == file.sha256.lowercased() else {
                throw DownloadError.failed("\(file.name) arrived damaged; try again")
            }
            do {
                try fm.moveItem(at: tmp, to: staging.appendingPathComponent(file.name))
            } catch {
                throw DownloadError.failed(error.localizedDescription)
            }
            done += file.bytes
            progress?(min(1, Double(done) / Double(total)))
        }
        do {
            _ = try ScenePack.load(staging)
            let dest = installFolder.appendingPathComponent(scene).appendingPathComponent(name, isDirectory: true)
            try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
            try fm.moveItem(at: staging, to: dest)
        } catch {
            throw DownloadError.failed("\(error)")
        }
    }
}
