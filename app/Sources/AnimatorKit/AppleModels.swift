import Foundation
import AnimatorBindings

/// The devices the renderer draws from their makers' own 3D models in place of its own: Apple's
/// MacBook Pro (OLED), iPhone 18 Pro and Pro Max, iPhone 17 and iPhone Air, and Samsung's Galaxy
/// S26 Ultra, converted by scripts/device-model. The files
/// ship in the app's Resources (AppleModels/); `ORBITO_APPLE_MODELS` names another folder (tests,
/// the QA copy), empty for none. Without one, the renderer draws its own.
public enum AppleModels {
    /// Which file each size is drawn from. The 16-inch MacBook is the 14-inch's model at the
    /// larger size: Apple publishes one.
    static let files: [(DeviceSize, String)] = [
        (.laptopOled, "macbook-pro-oled"),
        (.laptop16Oled, "macbook-pro-oled"),
        (.pro, "iphone-18-pro"),
        (.proMax, "iphone-18-pro-max"),
        (.iphone17, "iphone-17"),
        (.air, "iphone-air"),
        (.galaxy, "galaxy-s26-ultra"),
    ]

    private static let lock = NSLock()
    private static var done = false

    /// Hands the models to the renderer, once per process. Cheap after the first call.
    public static func prepare() {
        lock.lock()
        defer { lock.unlock() }
        guard !done else { return }
        done = true
        guard let folder else { return }
        var loaded: [String: Data] = [:]
        for (size, name) in files {
            let url = folder.appendingPathComponent(name).appendingPathExtension("bclm")
            guard let bytes = loaded[name] ?? (try? Data(contentsOf: url)) else { continue }
            loaded[name] = bytes
            do {
                try registerDeviceModel(size: size, bytes: bytes)
            } catch {
                print("[apple-model] \(name): \(error)")
            }
        }
    }

    /// Where the models are: the override, the app's Resources, else the repo's (a bare
    /// debug binary, `swift test`).
    static var folder: URL? {
        if let path = ProcessInfo.processInfo.environment["ORBITO_APPLE_MODELS"] {
            return path.isEmpty ? nil : URL(fileURLWithPath: path, isDirectory: true)
        }
        if let url = Bundle.main.resourceURL?.appendingPathComponent("AppleModels", isDirectory: true),
           FileManager.default.fileExists(atPath: url.path) {
            return url
        }
        let repo = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/AppleModels", isDirectory: true)
        return FileManager.default.fileExists(atPath: repo.path) ? repo : nil
    }
}
