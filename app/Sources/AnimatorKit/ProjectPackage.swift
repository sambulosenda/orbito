import Darwin
import Foundation
import UniformTypeIdentifiers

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
        let root = project.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        for (path, relative) in packaged ?? [:] {
            let url = project.appendingPathComponent(relative).standardizedFileURL
            // Nothing outside the package, whatever the file says: not by "..", and not by a
            // link in Media to a file elsewhere on this Mac (which saving would copy in, and a
            // package sent back would carry off).
            guard url.resolvingSymlinksInPath().path.hasPrefix(root), isPlainFile(url) else { continue }
            found[path] = url
        }
        return found
    }

    /// A file itself, not a link to one or a folder.
    static func isPlainFile(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]) else { return false }
        return values.isRegularFile == true && values.isSymbolicLink != true
    }

    /// Whether a package may take a copy of `url`: a recording, sound or picture, and a file
    /// itself rather than a link. A project's JSON can name any path on the Mac it's opened on,
    /// and what a package copies in leaves with it when it's sent on.
    public static func isEmbeddable(_ url: URL) -> Bool {
        guard isPlainFile(url), let type = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType else { return false }
        return type.conforms(to: .audiovisualContent) || type.conforms(to: .image)
    }

    /// Whether `url` came from another Mac or the internet (AirDrop, Mail, Messages, a browser
    /// mark what they bring in), as Gatekeeper tells.
    public static func isQuarantined(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.quarantinePropertiesKey]))?.quarantineProperties != nil
    }

    /// Whether `url` is inside the package at `package`, judged where both really are (links
    /// resolved): a Media folder that is a link to a folder elsewhere isn't inside.
    public static func isInside(_ url: URL, package: URL) -> Bool {
        let root = package.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        return url.resolvingSymlinksInPath().standardizedFileURL.path.hasPrefix(root)
    }

    /// Whether `url` names a file inside some project's package (its Media folder), going by the
    /// path alone. For display and checks in tests; to decide what a project may copy in, ask
    /// `isInside(_:package:)` of the project's own package.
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
        for copy in copies where isEmbeddable(copy.from) {
            let to = media.appendingPathComponent(copy.name)
            try? fm.removeItem(at: to)
            try copyPlainFile(from: copy.from, to: to)
        }
    }

    /// Copies the file at `from` (a clone on the same disk), working from the file it opened, so
    /// that it can't be swapped for a link between being checked and being copied.
    static func copyPlainFile(from: URL, to: URL) throws {
        func failure(_ what: String) -> NSError {
            NSError(domain: NSPOSIXErrorDomain, code: Int(errno),
                    userInfo: [NSLocalizedDescriptionKey: "Couldn't \(what) “\(from.lastPathComponent)” into the project."])
        }
        let source = open(from.path, O_RDONLY | O_NOFOLLOW)
        guard source >= 0 else { throw failure("read") }
        defer { close(source) }
        var info = stat()
        guard fstat(source, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else { throw failure("read") }
        // A clone takes no space until one of the two changes; it fails across disks.
        if fclonefileat(source, AT_FDCWD, to.path, 0) == 0 { return }
        let target = open(to.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o644)
        guard target >= 0 else { throw failure("copy") }
        defer { close(target) }
        guard fcopyfile(source, target, nil, copyfile_flags_t(COPYFILE_DATA)) == 0 else {
            try? FileManager.default.removeItem(at: to)
            throw failure("copy")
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
