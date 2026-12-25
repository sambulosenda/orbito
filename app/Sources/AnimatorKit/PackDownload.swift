import CryptoKit
import Foundation

/// One file of a pack (a scene's shot, a desk's room) as its list gives it.
public struct PackFile: Sendable, Equatable, Decodable {
    public let name: String
    public let bytes: Int
    public let sha256: String
}

/// Downloads a folder of files, each checked against its hash: the folder appears only once it
/// is whole, and a download that fails leaves nothing behind.
enum PackDownload {
    struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ why: String) { description = why }
    }

    /// A plain name, nothing that climbs out of its folder.
    static func isFileName(_ s: String) -> Bool {
        !s.isEmpty && s.count <= 64 && !s.hasPrefix(".") && s.allSatisfy { ($0.isASCII && ($0.isLetter || $0.isNumber)) || $0 == "_" || $0 == "." }
    }

    private static func isWhole(_ file: PackFile, at url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return false }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == file.sha256.lowercased()
    }

    /// Whether `folder` has every one of `files`, undamaged.
    static func holds(_ files: [PackFile], in folder: URL) -> Bool {
        files.allSatisfy { isWhole($0, at: folder.appendingPathComponent($0.name)) }
    }

    /// Puts `files`, found in `base`, in the folder `destination` (in `root`, where they're
    /// gathered first). `check` looks at the whole pack before it's put there.
    static func fetch(_ files: [PackFile], from base: URL, to destination: URL, in root: URL, session: URLSession,
                      progress: (@Sendable (Double) -> Void)?, check: (URL) throws -> Void = { _ in }) async throws {
        let fm = FileManager.default
        let staging = root.appendingPathComponent(".incoming-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        } catch {
            throw Failure(error.localizedDescription)
        }
        defer { try? fm.removeItem(at: staging) }
        let total = max(1, files.reduce(0) { $0 + $1.bytes })
        var done = 0
        progress?(0)
        for file in files {
            guard isFileName(file.name) else { throw Failure("its list names a file that isn't a pack's (\(file.name))") }
            let tmp: URL, response: URLResponse
            do {
                (tmp, response) = try await session.download(from: base.appendingPathComponent(file.name))
            } catch {
                throw Failure(error.localizedDescription)
            }
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                throw Failure("\(file.name) answered \(http.statusCode)")
            }
            guard isWhole(file, at: tmp) else {
                throw Failure("\(file.name) arrived damaged; try again")
            }
            do {
                try fm.moveItem(at: tmp, to: staging.appendingPathComponent(file.name))
            } catch {
                throw Failure(error.localizedDescription)
            }
            done += file.bytes
            progress?(min(1, Double(done) / Double(total)))
        }
        do {
            try check(staging)
            try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: destination.path) {
                // Another process got it here first, and may be reading it: it's the same pack.
                if holds(files, in: destination) { return }
                try fm.removeItem(at: destination)
            }
            try fm.moveItem(at: staging, to: destination)
        } catch {
            throw Failure("\(error)")
        }
    }
}
