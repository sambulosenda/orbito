import AnimatorBindings
import Foundation

/// Device models that can replace the built-in phone: any `<family>-<colour>.glb` in the Devices
/// folder (the app bundle's Resources/Devices, or ~/Library/Application Support/Orbito/Devices).
/// The app ships none; the folder is for models you have the rights to use. `Style.deviceModel`
/// holds the file's name without `.glb` (empty for the built-in phone), so projects stay portable.
public enum DeviceModels {
    public struct Family: Identifiable, Sendable {
        public let id: String
        public let name: String
        /// (id, name), in file order.
        public let colors: [(id: String, name: String)]
    }

    public static let folder: URL? = {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Orbito/Devices")
        return [Bundle.main.resourceURL?.appendingPathComponent("Devices"), support]
            .compactMap { $0 }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }()

    private static let configured: Void = {
        if let folder { setDeviceModelFolder(path: folder.path) }
    }()

    /// Tells the renderer where models are. Cheap after the first call.
    public static func configure() { _ = configured }

    /// A file with no colour in its name (no dash) is a family of its own with one unnamed colour.
    public static func id(family: String, color: String) -> String { color.isEmpty ? family : "\(family)-\(color)" }

    /// The family and colour of a model id, if its file is in the folder.
    public static func parse(_ id: String) -> (family: Family, color: String)? {
        let (f, c) = split(id)
        guard let family = installed.first(where: { $0.id == f }), family.colors.contains(where: { $0.id == c }) else { return nil }
        return (family, c)
    }

    private static func split(_ id: String) -> (family: String, color: String) {
        guard let dash = id.lastIndex(of: "-") else { return (id, "") }
        return (String(id[..<dash]), String(id[id.index(after: dash)...]))
    }

    /// The models in the folder, grouped into families by the part of the name before the last
    /// dash. Read once: a model added while the app is running shows up at the next launch.
    public static let installed: [Family] = folder.map(families(in:)) ?? []

    /// The models in a folder: every `.glb`, grouped into families by the part of its name before
    /// the last dash, in name order.
    public static func families(in folder: URL) -> [Family] {
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return [] }
        let ids = files.filter { $0.pathExtension.lowercased() == "glb" }.map { $0.deletingPathExtension().lastPathComponent }.sorted()
        var families: [(id: String, colors: [(id: String, name: String)])] = []
        for id in ids {
            let (f, c) = split(id)
            let color = (id: c, name: c.isEmpty ? "Default" : c.prefix(1).uppercased() + c.dropFirst())
            if let i = families.firstIndex(where: { $0.id == f }) {
                families[i].colors.append(color)
            } else {
                families.append((f, [color]))
            }
        }
        return families.map { Family(id: $0.id, name: $0.id, colors: $0.colors) }
    }
}

extension DeviceSize {
    /// The phone a recording most likely came from, by its pixel size: the larger phones record
    /// at 2778 pixels or more on the long side, the others at 2622 or less. Anything else (a
    /// scaled-down recording, a tablet) reads as the Pro.
    public static func matching(pixels: CGSize) -> DeviceSize {
        max(pixels.width, pixels.height) >= 2700 ? .proMax : .pro
    }
}
