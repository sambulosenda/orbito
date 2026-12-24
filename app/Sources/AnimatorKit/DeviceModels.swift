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

    /// Baked rooms for the 3D desks (`<name>/stage.bin` and its atlases): the app bundle's
    /// Resources/Stages, or ~/Library/Application Support/Orbito/Stages (or `ORBITO_STAGES_FOLDER`,
    /// for a build with no bundle). A desk with no room
    /// there is drawn the procedural way.
    public static let stageFolder: URL? = {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Orbito/Stages")
        let chosen = ProcessInfo.processInfo.environment["ORBITO_STAGES_FOLDER"].map { URL(fileURLWithPath: $0) }
        return [chosen, Bundle.main.resourceURL?.appendingPathComponent("Stages"), support]
            .compactMap { $0 }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }()

    private static let configured: Void = {
        if let folder { setDeviceModelFolder(path: folder.path) }
        AppleModels.prepare()
        Hands.prepare()
        if let stageFolder { setStagePackFolder(path: stageFolder.path) }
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
    /// Any of the Android phones: Pixel 10 Pro (`.android`), Pixel 10 Pro XL, Galaxy S26 Ultra.
    public var isAndroid: Bool { [.android, .pixelXl, .galaxy].contains(self) }

    /// Any laptop: the MacBook Pro 14-inch (`.laptop`) or 16-inch with the notch, or either OLED
    /// model.
    public var isLaptop: Bool { [.laptop, .laptop16, .laptopOled, .laptop16Oled].contains(self) }

    /// The laptop a computer's recording plays on: Apple's newest, the OLED MacBook Pro, 16-inch
    /// at that screen's own size (3456 × 2234, or half that), 14-inch otherwise.
    public static func laptop(pixels: CGSize) -> DeviceSize {
        let size = [Int(pixels.width.rounded()), Int(pixels.height.rounded())]
        return [[3456, 2234], [1728, 1117]].contains(size) ? .laptop16Oled : .laptopOled
    }

    /// A device that comes in its own finishes (everything except iPhone Pro / Pro Max, which share
    /// the standard iPhone Pro lineup).
    public var hasOwnFinishes: Bool { isAndroid || isLaptop || isMonitor || isWatch || [.iphone17, .air, .duo].contains(self) }

    /// Any display on a stand: Studio Display (`.monitor`), Studio Display XDR, or the iMac.
    public var isMonitor: Bool { [.monitor, .monitorXdr, .imac].contains(self) }

    /// The finishes it comes in, the first the one it starts in.
    public var colors: [DeviceColor] {
        switch self {
        case .android, .pixelXl: [.obsidian, .porcelain, .moonstone, .jade]
        case .galaxy: [.black, .white, .skyBlue, .cobaltViolet, .silverShadow, .pinkGold]
        case .iphone17: [.lavender, .sage, .mistBlue, .white, .black]
        case .air: [.skyBlue, .lightGold, .cloudWhite, .spaceBlack]
        case .duo: [.nightSky, .starWhite]
        case .laptop, .laptop16, .laptopOled, .laptop16Oled: [.silver, .spaceBlack]
        case .monitor, .monitorXdr: [.silver]
        case .watch: [.jetBlack, .silver, .spaceGray, .roseGold]
        case .watchUltra, .watchUltra4: [.naturalTitanium, .blackTitanium]
        case .imac: [.silver, .blue, .green, .yellow, .orange, .pink, .purple]
        default: [.silver, .black, .glacier, .burgundy]
        }
    }

    /// The name of the drawn frame of it (Settings › Device Frames), for an Android phone.
    public var androidFrameName: String? {
        switch self {
        case .android: "Pixel 10 Pro"
        case .pixelXl: "Pixel 10 Pro XL"
        case .galaxy: "Galaxy S26 Ultra"
        default: nil
        }
    }

    /// The name of the drawn frame of it, for a phone the Flat look draws as itself: an Android
    /// phone, iPhone 17 or iPhone Air (the Pros share theirs by size).
    public var phoneFrameName: String? {
        switch self {
        case .iphone17: "iPhone 17"
        case .air: "iPhone Air"
        default: androidFrameName
        }
    }

    public var isWatch: Bool { watchFrameName != nil }

    public var watchFrameName: String? {
        switch self {
        case .watch: "Apple Watch"
        case .watchUltra: "Apple Watch Ultra"
        case .watchUltra4: "Apple Watch Ultra 4"
        default: nil
        }
    }

    /// The name of the drawn frame of it, for a display on a stand.
    public var displayFrameName: String? {
        switch self {
        case .monitor: "Studio Display"
        case .monitorXdr: "Studio Display XDR"
        case .imac: "iMac 24\""
        default: nil
        }
    }

    /// `color` if it comes in it, else the nearest finish it does: a light one for a light one, a
    /// dark one for a dark one (an older project's plain Android phone, silver or black, is a
    /// Pixel 10 Pro in Porcelain or Obsidian). Mirrors `DeviceSize::fit` in the renderer.
    public func fitting(_ color: DeviceColor) -> DeviceColor {
        let light: Set<DeviceColor> = [
            .silver, .porcelain, .silverShadow, .white, .lavender, .sage, .mistBlue, .skyBlue,
            .lightGold, .cloudWhite, .pinkGold, .starWhite, .roseGold, .naturalTitanium, .pink, .yellow, .green,
        ]
        let isLight = light.contains(color)
        switch self {
        case .android, .pixelXl:
            if colors.contains(color) { return color }
            if [.glacier, .blue, .skyBlue, .mistBlue].contains(color) { return .moonstone }
            if [.sage, .green].contains(color) { return .jade }
            return isLight ? .porcelain : .obsidian
        case .galaxy:
            if colors.contains(color) { return color }
            if [.blue, .glacier, .mistBlue, .moonstone].contains(color) { return .skyBlue }
            if [.burgundy, .orange, .pink, .roseGold, .lightGold].contains(color) { return .pinkGold }
            if [.purple, .lavender].contains(color) { return .cobaltViolet }
            if [.cloudWhite, .porcelain, .starWhite].contains(color) { return .white }
            return isLight ? .silverShadow : .black
        case .iphone17:
            if colors.contains(color) { return color }
            if [.burgundy, .orange, .cobaltViolet, .purple, .pink, .pinkGold, .roseGold].contains(color) { return .lavender }
            if [.glacier, .blue, .moonstone, .skyBlue].contains(color) { return .mistBlue }
            if [.jade, .green].contains(color) { return .sage }
            return isLight ? .white : .black
        case .air:
            if colors.contains(color) { return color }
            if [.glacier, .blue, .mistBlue, .moonstone, .cobaltViolet, .purple].contains(color) { return .skyBlue }
            if [.orange, .porcelain, .burgundy, .lavender, .yellow, .pink, .pinkGold, .roseGold, .naturalTitanium].contains(color) { return .lightGold }
            return isLight ? .cloudWhite : .spaceBlack
        case .duo:
            if colors.contains(color) { return color }
            return isLight ? .starWhite : .nightSky
        case .laptop, .laptop16, .laptopOled, .laptop16Oled:
            if colors.contains(color) { return color }
            return isLight ? .silver : .spaceBlack
        case .monitor, .monitorXdr:
            return .silver
        case .watch:
            if colors.contains(color) { return color }
            if [.burgundy, .orange, .pink, .pinkGold, .lightGold, .yellow].contains(color) { return .roseGold }
            if [.moonstone, .silverShadow, .glacier, .nightSky, .blue].contains(color) { return .spaceGray }
            return isLight ? .silver : .jetBlack
        case .watchUltra, .watchUltra4:
            if colors.contains(color) { return color }
            if [.orange, .lightGold].contains(color) || isLight { return .naturalTitanium }
            return .blackTitanium
        case .imac:
            if colors.contains(color) { return color }
            switch color {
            case .glacier, .moonstone, .mistBlue, .skyBlue, .nightSky: return .blue
            case .jade, .sage: return .green
            case .cobaltViolet, .lavender: return .purple
            case .lightGold, .naturalTitanium: return .yellow
            case .burgundy, .pinkGold, .roseGold: return .pink
            default: return .silver
            }
        default:
            // The iPhone Pro finishes (preserving legacy Blue and Orange).
            switch color {
            case .obsidian, .spaceBlack, .nightSky, .jetBlack, .spaceGray, .blackTitanium: return .black
            case .porcelain, .silverShadow, .white, .lavender, .sage, .cloudWhite, .lightGold, .pink, .yellow, .starWhite, .naturalTitanium: return .silver
            case .moonstone, .jade, .mistBlue, .skyBlue, .green: return .glacier
            case .cobaltViolet, .purple: return .blue
            case .pinkGold, .roseGold: return .burgundy
            default: return color
            }
        }
    }

    /// Screen sizes iPhones record at, in pixels (short side, long side).
    private static let iPhoneScreens: Set<[Int]> = [
        [640, 1136], [750, 1334], [828, 1792], [1080, 2340], [1125, 2436], [1170, 2532], [1179, 2556], [1206, 2622],
        [1242, 2208], [1242, 2688], [1260, 2736], [1284, 2778], [1290, 2796], [1320, 2868],
    ]
    /// Foldable iPhone Duo inner (7.6", 2007×2853; 1878×2670 from before the Simulator had one) and outer (5.4", 1398×2034) screen pixel sizes.
    private static let duoInnerScreens: Set<[Int]> = [[2007, 2853], [2006, 2852], [1878, 2670], [939, 1335], [1252, 1780]]
    private static let duoOuterScreens: Set<[Int]> = [[1398, 2034], [699, 1017], [932, 1356]]
    /// Screen sizes each Android phone records at, at full resolution and at the lower one it
    /// starts at (three quarters, on a Pixel; a Galaxy's 1080 × 2340 is an iPhone mini's too).
    private static let androidScreens: [(DeviceSize, Set<[Int]>)] = [
        (.android, [[1280, 2856], [960, 2142]]),
        (.pixelXl, [[1344, 2992], [1008, 2244]]),
        (.galaxy, [[1440, 3120]]),
    ]
    /// Widths Android phones record at, which no iPhone shares at a tall shape.
    private static let androidWidths: Set<Int> = [720, 1008, 1080, 1116, 1200, 1220, 1240, 1264, 1280, 1344, 1440]

    public static func isDuoInner(pixels: CGSize) -> Bool {
        let short = Int(min(pixels.width, pixels.height).rounded()), long = Int(max(pixels.width, pixels.height).rounded())
        return duoInnerScreens.contains([short, long])
    }

    public static func isDuoOuter(pixels: CGSize) -> Bool {
        let short = Int(min(pixels.width, pixels.height).rounded()), long = Int(max(pixels.width, pixels.height).rounded())
        return duoOuterScreens.contains([short, long])
    }

    public static func isDuo(pixels: CGSize) -> Bool {
        isDuoInner(pixels: pixels) || isDuoOuter(pixels: pixels)
    }

    /// The phone a recording most likely came from, by its pixel size.
    /// - An iPhone Duo's inner (2007×2853; the Simulator records 2006×2852) or outer (1398×2034) display: `.duo`.
    /// - A watch's small, nearly square screen: `.watch`, `.watchUltra` or `.watchUltra4`.
    /// - An iPhone's exact size: the Air at its own 1260 × 2736, the Pro Max at 2700 pixels or
    ///   more on the long side (the larger phones record at 2778 or more, the others at 2622 or
    ///   less), the Pro otherwise. (The 17 records at the Pro's size, so it's only ever chosen.)
    /// - An Android phone's exact size: that phone.
    /// - A tall recording at a width Android phones use and no iPhone does: Pixel 10 Pro.
    /// - Anything else (a scaled-down recording, a tablet): by its long side, as for an iPhone.
    /// Whether a recording is of a computer's screen or a window on one (a Mac app, a website)
    /// rather than a phone or a tablet: on its side, wider than a tablet (about 4:3) and narrower
    /// than a phone on its side (about 2:1), at a size no iPhone records at. It is shown as the
    /// screen alone (`Style.screenOnly`).
    public static func isComputerScreen(pixels: CGSize) -> Bool {
        guard pixels.width > pixels.height, pixels.height > 0 else { return false }
        if isDuo(pixels: pixels) { return false }
        let short = Int(pixels.height.rounded()), long = Int(pixels.width.rounded())
        guard !iPhoneScreens.contains([short, long]) else { return false }
        let aspect = pixels.width / pixels.height
        return aspect >= 1.45 && aspect <= 1.95
    }

    /// Whether a recording is of a watch's screen: upright, a little taller than wide (about 5:6,
    /// from 272×340 to 422×514), and smaller than any phone or tablet records at.
    public static func isWatch(pixels: CGSize) -> Bool {
        guard pixels.height > pixels.width, pixels.width >= 200, pixels.height <= 560 else { return false }
        let aspect = pixels.width / pixels.height
        return aspect >= 0.78 && aspect <= 0.87
    }

    /// A whole display (a Mac's or a monitor's, so a laptop's screen can show it) rather than a
    /// window: at least 1200 wide, at a display's shape (16:10, 16:9, or a MacBook's ~1.54).
    public static func isWholeScreen(pixels: CGSize) -> Bool {
        guard pixels.width >= 1200, pixels.height > 0 else { return false }
        let aspect = pixels.width / pixels.height
        return [1.6, 16.0 / 9, 1.539, 1.547].contains { abs(aspect - $0) < 0.012 }
    }

    /// The device a recording plays on among others: a laptop for a computer's screen, else the
    /// phone, tablet or watch it matches.
    public static func hardware(pixels: CGSize) -> DeviceSize {
        isComputerScreen(pixels: pixels) ? laptop(pixels: pixels) : matching(pixels: pixels)
    }

    public static func matching(pixels: CGSize) -> DeviceSize {
        if isDuo(pixels: pixels) { return .duo }
        if isWatch(pixels: pixels) {
            switch (Int(pixels.width.rounded()), Int(pixels.height.rounded())) {
            case (422, 514): return .watchUltra4
            case (410, _), (422, _): return .watchUltra
            default: return .watch
            }
        }
        let short = Int(min(pixels.width, pixels.height).rounded()), long = Int(max(pixels.width, pixels.height).rounded())
        let tall = short > 0 && Double(long) / Double(short) >= 1.9
        if !iPhoneScreens.contains([short, long]), let phone = androidScreens.first(where: { $0.1.contains([short, long]) }) { return phone.0 }
        if !iPhoneScreens.contains([short, long]) && tall && androidWidths.contains(short) { return .android }
        if [short, long] == [1260, 2736] { return .air }
        return long >= 2700 ? .proMax : .pro
    }
}
