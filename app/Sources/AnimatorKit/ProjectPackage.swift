import Darwin
import Foundation

/// An `.orbito` project is a package: a folder Finder shows as one file, holding the project's
/// JSON and a copy of every recording, picture and sound it uses, so it can be moved, copied or
/// sent as one thing.
///
///     Name.orbito/
///         Project.json
///         Media/
///             Recording.mov
///             Logo.png
///
/// The JSON still names each file where it was when it was added; `packaged` maps those names
/// to the copies in Media. Projects saved by 1.0 are the JSON alone, in a plain file, naming
/// their media wherever it is: they open as before and become packages when next saved.
public enum ProjectPackage {
    public static let jsonName = "Project.json"
    public static let mediaFolder = "Media"

    /// Whether `url` is a package (a folder), not a 1.0 project file.
    public static func isPackage(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
    }

    /// Where a project's JSON is: inside a package, or the file itself.
    public static func jsonURL(for project: URL) -> URL {
        isPackage(project) ? project.appendingPathComponent(jsonName) : project
    }

    /// The copies in the package at `project` of the files a project's JSON names, by the
    /// path it names them by (only those that are there).
    public static func packagedURLs(_ packaged: [String: String]?, in project: URL) -> [String: URL] {
        var found: [String: URL] = [:]
        for (path, relative) in packaged ?? [:] {
            let url = project.appendingPathComponent(relative).standardizedFileURL
            // Nothing outside the package, whatever the file says.
            guard url.path.hasPrefix(project.standardizedFileURL.path + "/"),
                  FileManager.default.fileExists(atPath: url.path) else { continue }
            found[path] = url
        }
        return found
    }

    /// Whether `url` is a file inside some project's package (its Media folder).
    public static func isInsidePackage(_ url: URL) -> Bool {
        let parts = url.standardizedFileURL.pathComponents
        return zip(parts, parts.dropFirst()).contains { $0.lowercased().hasSuffix(".orbito") && $1 == mediaFolder }
    }

    /// A file to put in a package's Media folder under `name`.
    public struct Copy: Sendable {
        public var from: URL
        public var name: String
        public init(from: URL, name: String) {
            self.from = from
            self.name = name
        }
    }

    /// Writes a package at `url`: the JSON and the copies. On the same disk a copy is a clone,
    /// which takes no space until one of the two is changed.
    public static func write(json: Data, copies: [Copy], to url: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        try json.write(to: url.appendingPathComponent(jsonName))
        guard !copies.isEmpty else { return }
        let media = url.appendingPathComponent(mediaFolder, isDirectory: true)
        try fm.createDirectory(at: media, withIntermediateDirectories: true)
        for copy in copies {
            let to = media.appendingPathComponent(copy.name)
            try? fm.removeItem(at: to)
            // COPYFILE_CLONE clones where it can and copies where it can't (another disk).
            if copyfile(copy.from.path, to.path, nil, copyfile_flags_t(COPYFILE_CLONE)) != 0 {
                try fm.copyItem(at: copy.from, to: to)
            }
        }
    }

    /// `name`, or "name 2.ext", "name 3.ext"… if a file of that name is already in `used`.
    public static func uniqueName(_ name: String, used: inout Set<String>) -> String {
        var candidate = name
        let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        var n = 2
        while used.contains(candidate.lowercased()) {
            candidate = ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)"
            n += 1
        }
        used.insert(candidate.lowercased())
        return candidate
    }
}
