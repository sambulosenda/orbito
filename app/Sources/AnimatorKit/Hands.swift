import Foundation
import AnimatorBindings

/// A hand holding the phone, its thumb playing the recording's touches (`Style.hand`). The
/// hand's files (tools/hands writes them) ship in the app's Resources (Hands/); `ORBITO_HANDS`
/// names another folder (tests, the QA copy), empty for none. Without one no hand is drawn.
///
/// The hand's shape is fitted to "Hand Arm" by thunk3d.scanner (CC BY 4.0): credit it wherever
/// hands ship.
public enum Hands {
    /// The skin a hand is drawn in (`Style.hand`; 0 is no hand).
    public enum Skin: UInt32, CaseIterable, Identifiable, Sendable {
        case light = 1, medium, dark
        public var id: UInt32 { rawValue }
        public var title: String {
            switch self {
            case .light: return "Light"
            case .medium: return "Medium"
            case .dark: return "Dark"
            }
        }
    }

    /// The phones a hand can hold: the 3D ones (not a flat frame, a bezel picture or the screen alone).
    public static func holds(_ style: Style) -> Bool {
        guard isAvailable, !style.flat, !style.screenOnly else { return false }
        switch style.deviceSize {
        case .pro, .proMax, .iphone17, .air, .android, .pixelXl, .galaxy: return true
        default: return false
        }
    }

    /// Whether the hand's files are there to draw one.
    public static var isAvailable: Bool { folder != nil }

    private static let prepared: Void = {
        if let folder { setHandFolder(path: folder.path) }
    }()

    /// Tells the renderer where the hand is, once per process.
    public static func prepare() { _ = prepared }

    /// Where the hand's files are: the override, the app's Resources, else the repo's (a bare
    /// debug binary, `swift test`).
    static let folder: URL? = {
        func usable(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.appendingPathComponent("hand_r.glb").path) }
        if let path = ProcessInfo.processInfo.environment["ORBITO_HANDS"] {
            let url = URL(fileURLWithPath: path, isDirectory: true)
            return !path.isEmpty && usable(url) ? url : nil
        }
        if let url = Bundle.main.resourceURL?.appendingPathComponent("Hands", isDirectory: true), usable(url) {
            return url
        }
        let repo = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/Hands", isDirectory: true)
        return usable(repo) ? repo : nil
    }()
}
