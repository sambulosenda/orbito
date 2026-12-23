import Foundation
import AnimatorBindings

/// A hand holding the phone, its thumb playing the recording's touches (`Style.hand`). The
/// hand's files (tools/hands writes them) ship in the app's Resources (Hands/); `ORBITO_HANDS`
/// names another folder (tests, the QA copy), empty for none. Without one no hand is drawn.
///
/// The hand's shape is fitted to "Hand Arm" by thunk3d.scanner (CC BY 4.0): credit it wherever
/// hands ship.
/// A time a hand is in the picture for: it reaches in to take the phone at the start and lets go
/// and leaves at the end. Times are recording seconds (like touches). With no such times a hand
/// holds the phone throughout.
public struct HandClip: Identifiable, Equatable, Sendable, Codable {
    public var id = UUID()
    public var start: Double
    public var end: Double

    /// The shortest a hand is there for: time to come in, hold a moment and leave.
    public static let shortest = 2.0

    public init(start: Double, end: Double) {
        self.start = start
        self.end = end
    }
}

/// The times hands are in the picture for on the edited timeline, for the renderer, in order.
/// A time comes through the edits a piece a clip; pieces with less between them than a hand
/// needs to leave and come back are one stretch, so a hand holds on across a cut or a freeze
/// in place of letting go and taking the phone again.
public func handSpans(_ clips: [HandClip], edits: EditList?) -> [HandSpan] {
    let pieces = clips.flatMap { c -> [HandSpan] in
        guard let edits else { return [HandSpan(start: c.start, end: c.end)] }
        return edits.editedSpans(sourceStart: c.start, sourceEnd: c.end).map { HandSpan(start: $0.0, end: $0.1) }
    }.sorted { $0.start < $1.start }
    var out: [HandSpan] = []
    for p in pieces {
        if let last = out.last, p.start - last.end < HandClip.shortest {
            out[out.count - 1].end = max(last.end, p.end)
        } else {
            out.append(p)
        }
    }
    return out
}

public enum Hands {
    /// The skin a hand is drawn in (`Style.hand`; 0 is no hand).
    public enum Skin: UInt32, CaseIterable, Identifiable, Sendable {
        // From the lightest to the darkest, as they are offered; the numbers are the saved ones.
        case fair = 4, light = 1, medium = 2, brown = 5, dark = 3, deep = 6
        public var id: UInt32 { rawValue }
        public var title: String {
            switch self {
            case .fair: return "Fair"
            case .light: return "Light"
            case .medium: return "Medium"
            case .brown: return "Brown"
            case .dark: return "Dark"
            case .deep: return "Deep"
            }
        }
        /// The skin's average colour (sRGB, 0-255), for a swatch of it.
        public var tone: (red: Double, green: Double, blue: Double) {
            switch self {
            case .fair: return (221, 176, 152)
            case .light: return (204, 152, 124)
            case .medium: return (176, 122, 92)
            case .brown: return (143, 95, 69)
            case .dark: return (108, 70, 52)
            case .deep: return (80, 50, 37)
            }
        }
        /// "fair, light, … or deep", for messages.
        public static var names: String {
            let all = allCases.map { $0.title.lowercased() }
            return all.dropLast().joined(separator: ", ") + " or " + (all.last ?? "")
        }
    }

    /// Whose fingers press the recording's taps.
    public enum Taps: String, CaseIterable, Identifiable, Sendable {
        /// The holding hand's thumb where it reaches, the other hand's finger elsewhere.
        case both
        /// The thumb alone: taps out of its reach show as ripples only.
        case thumb
        /// The other hand's finger alone; the holding hand only holds.
        case finger
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .both: return "Both"
            case .thumb: return "Thumb"
            case .finger: return "Finger"
            }
        }

        public init(_ style: Style) {
            self = !style.handThumb ? .finger : style.handPointer ? .both : .thumb
        }

        public func apply(to style: inout Style) {
            style.handThumb = self != .finger
            style.handPointer = self != .thumb
        }
    }

    /// The camera that shows a hand on a laptop's trackpad: down at the deck, and back enough for
    /// all of it. (From straight ahead the deck is edge-on and the arm is before the screen.)
    public static let deskPitch: Float = 28, deskDistance: Float = 1.24, deskPan: Float = 0.21
    /// From less of a tilt than this the arm is in front of the screen.
    public static let leastPitch: Float = 12

    /// Whether the camera is where it starts, or where `lookAtTrackpad` puts it.
    static func cameraIs(_ s: Style, pitch: Float, distance: Float, pan: Float) -> Bool {
        abs(s.cameraPitchDeg - pitch) < 0.01 && abs(s.cameraDistance - distance) < 0.001 && abs(s.cameraPanY - pan) < 0.001
            && s.cameraYawDeg == 0 && s.cameraPanX == 0
    }

    public static func cameraIsUntouched(_ s: Style) -> Bool { cameraIs(s, pitch: 0, distance: 1, pan: 0) }

    /// Moves the camera to show the trackpad.
    public static func lookAtTrackpad(_ s: inout Style) {
        (s.cameraYawDeg, s.cameraPitchDeg, s.cameraPanX, s.cameraPanY, s.cameraDistance) = (0, deskPitch, 0, deskPan, deskDistance)
    }

    /// Puts the camera back, if it is still where `lookAtTrackpad` put it.
    public static func lookBack(_ s: inout Style) {
        guard cameraIs(s, pitch: deskPitch, distance: deskDistance, pan: deskPan) else { return }
        (s.cameraPitchDeg, s.cameraPanY, s.cameraDistance) = (0, 0, 1)
    }

    /// What a hand can hold: a 3D phone, upright or on its side, an iPad (any phone with an iPad's
    /// recording) and the Duo; not a flat frame, a bezel picture or the screen alone.
    public static func holds(_ style: Style) -> Bool {
        guard isAvailable, isSolid(style) else { return false }
        switch style.deviceSize {
        case .pro, .proMax, .iphone17, .air, .android, .pixelXl, .galaxy, .duo: return true
        default: return false
        }
    }

    /// Whether the device can float with only a pointing hand reaching in for the taps (`handHold`
    /// off): a phone or an iPad. The Duo is always held.
    public static func canOnlyPoint(_ style: Style) -> Bool { holds(style) && style.deviceSize != .duo }

    /// Whether it can be in two hands (`handBoth`): the Duo, while it lies open.
    public static func canBeInBoth(_ style: Style) -> Bool { holds(style) && style.deviceSize == .duo }

    /// Whether a hand opens this device's lid: a 3D laptop's. It comes in as the lid opens from
    /// shut (as the laptop enters, or at a lid key), pushes it up and leaves; and, with
    /// `handPointer`, is on its trackpad while the recording's pointer moves or clicks.
    public static func opensLid(_ style: Style) -> Bool {
        isAvailable && isSolid(style) && style.deviceSize.isLaptop
    }

    /// Whether the device is a 3D one, as the engine draws hands on: a look can turn Flat off and
    /// leave the frame's picture.
    private static func isSolid(_ style: Style) -> Bool {
        !style.flat && !style.screenOnly && !style.deviceModel.hasPrefix(Bezels.modelPrefix) && !style.deviceModel.hasPrefix(Bezels.builtInPrefix)
    }

    /// Whether the holding hand's thumb can press taps: on an upright phone. A phone on its side,
    /// an iPad and the Duo are held by their side edge, and the other hand presses them all.
    public static func thumbReaches(_ style: Style, displayAspect: Float) -> Bool {
        style.deviceSize != .duo && displayAspect < 1 / 1.7
    }

    /// Whether the hand's files are there to draw one.
    public static var isAvailable: Bool { folder != nil }

    /// The credit the hand's licence asks for wherever it ships (the scan it is shaped from is
    /// CC BY 4.0): what it is, whose, under what, each with its link, and that it was changed.
    public static let credit: [(text: String, link: String?)] = [
        ("The hands are based on ", nil),
        ("“Hand Arm”", "https://sketchfab.com/3d-models/hand-arm-98a7d5a11f754259916d9f49ffe977ca"),
        (" by ", nil),
        ("thunk3d.scanner", "https://sketchfab.com/thunk3d.scanner"),
        (", licensed under ", nil),
        ("CC BY 4.0", "https://creativecommons.org/licenses/by/4.0/"),
        (", reshaped and repainted.", nil),
    ]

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
