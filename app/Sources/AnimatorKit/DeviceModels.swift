import AnimatorBindings
import Foundation

/// Device models that can replace the generic phone. Each colour is a file `<family>-<colour>.glb`
/// in the Devices folder: the app bundle's Resources/Devices, or
/// ~/Library/Application Support/Demo Animator/Devices. `Style.deviceModel` holds the file's id
/// (empty for the generic phone), so projects stay portable.
public enum DeviceModels {
    public struct Family: Identifiable, Sendable {
        public let id: String
        public let name: String
        /// (id, name), first is the default.
        public let colors: [(id: String, name: String)]
    }

    public static let catalog: [Family] = [
        Family(id: "iphone17pro", name: "iPhone 17 Pro",
               colors: [("orange", "Cosmic Orange"), ("blue", "Deep Blue"), ("grey", "Silver")]),
        Family(id: "iphone18promax", name: "iPhone 18 Pro Max",
               colors: [("black", "Black"), ("silver", "Silver"), ("glacier", "Glacier"), ("burgundy", "Burgundy")]),
        Family(id: "iphone18pro", name: "iPhone 18 Pro",
               colors: [("burgundy", "Burgundy"), ("black", "Black"), ("silver", "Silver"), ("glacier", "Glacier")]),
    ]

    public static let folder: URL? = {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Demo Animator/Devices")
        return [Bundle.main.resourceURL?.appendingPathComponent("Devices"), support]
            .compactMap { $0 }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }()

    private static let configured: Void = {
        if let folder { setDeviceModelFolder(path: folder.path) }
    }()

    /// Tells the renderer where models are. Cheap after the first call.
    public static func configure() { _ = configured }

    public static func id(family: String, color: String) -> String { "\(family)-\(color)" }

    /// The family and colour of a model id, if it's in the catalog.
    public static func parse(_ id: String) -> (family: Family, color: String)? {
        guard let dash = id.lastIndex(of: "-") else { return nil }
        let f = String(id[..<dash]), c = String(id[id.index(after: dash)...])
        guard let family = catalog.first(where: { $0.id == f }), family.colors.contains(where: { $0.id == c }) else { return nil }
        return (family, c)
    }

    public static func isInstalled(_ id: String) -> Bool {
        guard let folder else { return false }
        return FileManager.default.fileExists(atPath: folder.appendingPathComponent("\(id).glb").path)
    }

    /// Families with at least one colour installed, each with only its installed colours.
    public static var installed: [Family] {
        catalog.compactMap { f in
            let colors = f.colors.filter { isInstalled(id(family: f.id, color: $0.id)) }
            return colors.isEmpty ? nil : Family(id: f.id, name: f.name, colors: colors)
        }
    }
}
