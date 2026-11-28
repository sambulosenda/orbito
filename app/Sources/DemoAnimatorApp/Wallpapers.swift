import AppKit
import ImageIO

/// The wallpapers that come with the app (made by scripts/make-wallpapers.py, in
/// Contents/Resources/Wallpapers). A picked one is copied to Application Support first, so a
/// saved project points at a file that stays put when the app is moved or updated.
@MainActor
enum Wallpapers {
    static let names = ["Aurora", "Bloom", "Lagoon", "Dusk", "Midnight", "Graphite",
                        "Ruby", "Forest", "Citrus", "Sand", "Sky", "Pastel"]

    private static var thumbs: [String: CGImage] = [:]

    private static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Orbito/Wallpapers", isDirectory: true)
    }

    static func bundled(_ name: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "Wallpapers")
    }

    static var available: [String] { names.filter { bundled($0) != nil } }

    /// The wallpaper's lasting copy (made now if it isn't there yet).
    static func installed(_ name: String) -> URL? {
        let dest = folder.appendingPathComponent("\(name).jpg")
        if FileManager.default.fileExists(atPath: dest.path) { return dest }
        guard let source = bundled(name) else { return nil }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: source, to: dest)
            return dest
        } catch {
            return source
        }
    }

    /// Which wallpaper an image background is, if it is one.
    static func name(of url: URL?) -> String? {
        guard let url, url.pathExtension == "jpg" else { return nil }
        let name = url.deletingPathExtension().lastPathComponent
        let fromUs = url.path.hasPrefix(folder.path) || url.path.hasPrefix(Bundle.main.resourcePath ?? "/nowhere")
        return fromUs && names.contains(name) ? name : nil
    }

    /// A small copy for its tile.
    static func thumbnail(_ name: String) -> CGImage? {
        if let hit = thumbs[name] { return hit }
        guard let url = bundled(name), let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 160,
        ] as CFDictionary)
        thumbs[name] = image
        return image
    }
}
