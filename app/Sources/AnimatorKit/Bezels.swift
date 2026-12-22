import AnimatorBindings
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Device frames: pictures of a device with its screen cut out, which the flat look draws the
/// recording in. Two kinds:
/// - Bezelcut's own (`builtIn`), drawn by the renderer when asked for (`frame:<device>/<colour>`),
///   so there's always one for a recording.
/// - Those the user brings (Apple's Product Bezels, from developer.apple.com/design/resources,
///   downloaded and agreed to by the user; Bezelcut ships none of them). Installing copies the PNGs
///   into `folder` and finds each one's screen hole once, kept in `index.json` beside them.
public enum Bezels {
    /// Where Apple offers its bezels.
    public static let appleDownloads = URL(string: "https://developer.apple.com/design/resources/#product-bezels")!

    public enum Category: String, Codable, CaseIterable, Sendable {
        case iPhone, android, iPad, mac, watch, other

        public var title: String {
            switch self {
            case .iPhone: "iPhone"
            case .android: "Android"
            case .iPad: "iPad"
            case .mac: "Mac"
            case .watch: "Watch"
            case .other: "Other"
            }
        }
    }

    public enum Orientation: String, Codable, Sendable { case portrait, landscape }

    /// One picture: a device in one colour, held one way.
    public struct Bezel: Codable, Equatable, Identifiable, Sendable {
        /// The file's name without `.png`, as Apple named it; what a project keeps. One of
        /// Bezelcut's own has its whole device model id here (`frame:…`).
        public var id: String
        public var device: String
        public var color: String
        /// Nil when the picture comes one way only (a watch, a desktop).
        public var orientation: Orientation?
        public var category: Category
        /// The picture's size in pixels.
        public var width: Int
        public var height: Int
        /// The screen hole in pixels from the top left: x, y, width, height.
        public var screen: [Int]
        /// The hole's corner radius in pixels.
        public var screenCorner: Double

        public var screenAspect: Double { Double(screen[2]) / Double(max(screen[3], 1)) }
        /// One of Bezelcut's own, drawn by the renderer; not a file.
        public var isBuiltIn: Bool { id.hasPrefix(Bezels.builtInPrefix) }
    }

    /// A device and the pictures of it, in every colour and way round.
    public struct Device: Identifiable, Sendable {
        public var id: String { name }
        public let name: String
        public let category: Category
        public let bezels: [Bezel]
        /// Colours in the order of the files.
        public var colors: [String] {
            var seen: [String] = []
            for b in bezels where !seen.contains(b.color) { seen.append(b.color) }
            return seen
        }

        /// The picture held the way that suits a screen of `aspect` (width / height), in `color`
        /// (else the first colour) when that colour comes that way round, else in the first that does.
        public func bezel(color: String?, aspect: Double) -> Bezel? {
            let wanted = color.flatMap { c in colors.contains(c) ? c : nil } ?? colors.first
            let fit = { (b: Bezel) in Bezels.misfit(b, aspect) }
            guard let best = bezels.map(fit).min() else { return nil }
            // Portrait against landscape differs by far more than this; sizes of one way round by less.
            let suits = bezels.filter { fit($0) < best + 0.25 }
            return suits.filter { $0.color == wanted }.min { fit($0) < fit($1) } ?? suits.first
        }

        /// How far the best of its pictures is from a screen of `aspect`.
        func misfit(aspect: Double) -> Double {
            bezels.map { Bezels.misfit($0, aspect) }.min() ?? .infinity
        }
    }

    static func misfit(_ b: Bezel, _ aspect: Double) -> Double { abs(log(b.screenAspect / max(aspect, 1e-3))) }

    // MARK: Matching a recording

    /// The kind of device a recording of this size is from.
    public static func category(forScreen pixels: CGSize) -> Category {
        guard pixels.width > 0, pixels.height > 0 else { return .iPhone }
        if DeviceSize.isDuo(pixels: pixels) { return .iPhone }
        if DeviceSize.isWatch(pixels: pixels) { return .watch }
        if DeviceSize.isComputerScreen(pixels: pixels) || DeviceSize.isWholeScreen(pixels: pixels) { return .mac }
        let aspect = pixels.width / pixels.height
        return aspect > 0.6 && aspect < 1.7 ? .iPad : .iPhone
    }

    /// The picture to show a recording of `pixels` in: of its kind (an iPhone Duo's
    /// inner or outer screen in that Duo picture), held its way round. `current` is kept as far as
    /// it fits (its device, else its colour where the new device has it); a phone otherwise follows
    /// the drawn phone's size (`size`: Pro Max or Pro, or an Android phone), a display the drawn
    /// display (Studio Display or Studio Display XDR), anything else the
    /// closest screen shape, the latest model on a tie; in `color` (the drawn device's finish) where it comes in it. Nil
    /// when no device is of its kind.
    public static func pick(forScreen pixels: CGSize, among devices: [Device], current: Bezel? = nil,
                            size: DeviceSize = .pro, color: String? = nil) -> Bezel? {
        guard pixels.width > 0, pixels.height > 0 else { return nil }
        var cat = category(forScreen: pixels)
        // Pixels don't tell an Android phone from an iPhone; the drawn phone's kind does.
        if cat == .iPhone, size.isAndroid, devices.contains(where: { $0.category == .android }) { cat = .android }
        let aspect = pixels.width / pixels.height
        var pool = devices.filter { $0.category == cat }
        if DeviceSize.isDuo(pixels: pixels) {
            let part = DeviceSize.isDuoInner(pixels: pixels) ? "Inner" : "Outer"
            let duos = pool.filter { $0.name.contains("Duo") && $0.name.contains(part) }
            pool = duos.isEmpty ? pool.filter { $0.name.contains("Duo") } : duos
        } else if cat == .iPhone {
            pool = pool.filter { !$0.name.contains("Duo") }
        }
        guard !pool.isEmpty else { return nil }
        // An Android phone's frame is the phone picked, whichever was shown before, as is an iPhone
        // 17's or an Air's (a Pro's follows its size). A display's is
        // the display picked, unless a computer's frame (an iMac's) was chosen over it.
        let displays = [DeviceSize.monitor, .monitorXdr].compactMap(\.displayFrameName)
        let overDisplay = current.map { !displays.contains($0.device) } ?? false
        // (The iMac's is its own whatever was shown: it is a computer, not a display.)
        let named: String? = switch cat {
        case .android: size.androidFrameName
        case .iPhone: size.phoneFrameName
        case .mac where !overDisplay || size == .imac: size.displayFrameName
        case .watch:
            // Both Ultra frames have the same aperture. Use the selected generation
            // or the recording's native dimensions if no frame has been chosen.
            size.watchFrameName ?? (current == nil ? DeviceSize.matching(pixels: pixels).watchFrameName : nil)
        default: nil
        }
        let own = named.flatMap { name in pool.first { $0.name == name } }
        if let current, let same = pool.first(where: { $0.name == current.device }), own == nil || own?.name == same.name {
            return same.bezel(color: current.color, aspect: aspect)
        }
        var chosen = own
        if cat == .iPhone && !DeviceSize.isDuo(pixels: pixels) && own == nil {
            let wantsMax = size == .proMax
            chosen = pool.reversed().first { $0.name.contains("Pro") && $0.name.contains("Pro Max") == wantsMax }
        }
        // Latest first, so the first of equals is the newest; but of a computer and a display
        // with the same screen shape (an iMac, a Studio Display), the computer.
        let latest = pool.reversed().sorted { $0.name.hasPrefix("iMac") && !$1.name.hasPrefix("iMac") }
        // (Clearly closer, not closer by a rounding error: two 16:9 screens differ by one.)
        let best = chosen ?? latest.min { $0.misfit(aspect: aspect) < $1.misfit(aspect: aspect) - 1e-4 }
        return best?.bezel(color: current.flatMap { best?.colors.contains($0.color) == true ? $0.color : nil } ?? color, aspect: aspect)
    }

    // MARK: Drawing

    /// How a style names an installed picture as its device model: `bezel:` and the picture's id.
    public static let modelPrefix = "bezel:"
    /// How it names one of Bezelcut's own: the id is the whole device model.
    public static let builtInPrefix = "frame:"

    /// Extra device tracks and command-line exports have no bezel picker.
    public static func ultra4Model(color: DeviceColor) -> String {
        let finish = DeviceSize.watchUltra4.fitting(color) == .blackTitanium ? "black-titanium" : "natural-titanium"
        return "frame:apple-watch-ultra-4/" + finish
    }

    public static func modelID(_ bezel: Bezel) -> String { bezel.isBuiltIn ? bezel.id : modelPrefix + bezel.id }

    /// The picture's id when a style's device model is one.
    public static func bezelID(deviceModel: String) -> String? {
        if deviceModel.hasPrefix(builtInPrefix) {
            // Legacy flat bezel IDs from older projects map to their official successors (the renderer reads them so too).
            switch deviceModel {
            case "frame:studio-display-xdr/black": return "frame:studio-display-xdr/silver"
            case "frame:apple-watch-ultra/natural": return "frame:apple-watch-ultra/natural-titanium"
            case "frame:apple-watch-ultra/black": return "frame:apple-watch-ultra/black-titanium"
            default:
                return deviceModel
                    .replacingOccurrences(of: "frame:android-phone/black", with: "frame:pixel-10-pro/obsidian")
                    .replacingOccurrences(of: "frame:android-phone/silver", with: "frame:pixel-10-pro/porcelain")
            }
        }
        return deviceModel.hasPrefix(modelPrefix) ? String(deviceModel.dropFirst(modelPrefix.count)) : nil
    }

    /// Bezelcut's own frames: every device it draws, in each colour and way round.
    public static let builtIn: [Bezel] = builtinFrames().map { f in
        let category: Category = switch f.category {
        case "iPhone": .iPhone
        case "Android": .android
        case "iPad": .iPad
        case "Mac": .mac
        case "Watch": .watch
        default: .other
        }
        return Bezel(id: f.modelId, device: f.device, color: f.color,
                     orientation: f.turns ? (f.landscape ? .landscape : .portrait) : nil, category: category,
                     width: Int(f.width), height: Int(f.height), screen: f.screen.map { Int($0.rounded()) },
                     screenCorner: Double(f.screenCorner))
    }

    /// The longest side a picture is drawn from: plenty for a device filling a 4K frame, and a
    /// third of the memory of Apple's largest.
    static let maxSide = 3072

    private static let lock = NSLock()
    private static var prepared: Set<String> = []

    /// Hands the renderer the picture a style's device model names (`bezel:<id>`), once: read
    /// from the folder, at most `maxSide` pixels long, premultiplied. Nothing for any other model.
    /// A picture that's missing or unreadable is logged, and the plain device is drawn instead.
    public static func prepare(deviceModel: String, folder: URL = folder) {
        // One of Bezelcut's own is drawn by the renderer itself.
        guard let id = bezelID(deviceModel: deviceModel), !id.hasPrefix(builtInPrefix) else { return }
        lock.lock()
        defer { lock.unlock() }
        guard !prepared.contains(id) else { return }
        prepared.insert(id)
        guard let bezel = bezel(id: id, in: folder) else {
            print("[bezel] \(id) isn't installed")
            return
        }
        let opts = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: maxSide,
                    kCGImageSourceCreateThumbnailWithTransform: false] as CFDictionary
        guard let src = CGImageSourceCreateWithURL(imageURL(bezel, in: folder) as CFURL, nil),
              let image = max(bezel.width, bezel.height) > maxSide
                ? CGImageSourceCreateThumbnailAtIndex(src, 0, opts) : CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            print("[bezel] can't read \(id)")
            return
        }
        let (w, h) = (image.width, image.height)
        var rgba = Data(count: w * h * 4)
        let drawn = rgba.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return }
        let k = Float(w) / Float(bezel.width)
        do {
            try registerBezel(id: id, width: UInt32(w), height: UInt32(h), rgba: rgba,
                              hole: bezel.screen.map { Float($0) * k }, corner: Float(bezel.screenCorner) * k)
        } catch {
            print("[bezel] \(id): \(error)")
        }
    }

    // MARK: Folder

    /// `ORBITO_BEZELS_FOLDER` overrides it (tests, the QA copy).
    public static var folder: URL {
        if let path = ProcessInfo.processInfo.environment["ORBITO_BEZELS_FOLDER"], !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("Orbito/Bezels", isDirectory: true)
    }

    static func indexURL(in folder: URL) -> URL { folder.appendingPathComponent("index.json") }

    /// The installed pictures, from the index.
    public static func installed(in folder: URL = folder) -> [Bezel] {
        guard let data = try? Data(contentsOf: indexURL(in: folder)),
              let list = try? JSONDecoder().decode([Bezel].self, from: data) else { return [] }
        // Names are read from the file name again, so a better reading reaches frames added before it.
        return list.map { b in
            guard let p = parse(name: b.id) else { return b }
            var b = b
            (b.device, b.color, b.orientation, b.category) = (p.device, p.color, p.orientation, category(of: p.device))
            return b
        }
    }

    /// Every picture there is grouped into devices, by category then name: the installed ones and
    /// Bezelcut's own. A device that's both (an iPhone 18 Pro) is one device, the installed pictures
    /// first, so they're the ones used in the colours both come in.
    public static func devices(in folder: URL = folder) -> [Device] {
        group(installed(in: folder) + builtIn)
    }

    public static func group(_ bezels: [Bezel]) -> [Device] {
        var order: [String] = []
        var byName: [String: [Bezel]] = [:]
        for b in bezels {
            if byName[b.device] == nil { order.append(b.device) }
            byName[b.device, default: []].append(b)
        }
        let cats = Category.allCases
        return order.map { Device(name: $0, category: byName[$0]![0].category, bezels: byName[$0]!) }
            .sorted {
                let (a, b) = (cats.firstIndex(of: $0.category)!, cats.firstIndex(of: $1.category)!)
                return a != b ? a < b : $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
    }

    public static func bezel(id: String, in folder: URL = folder) -> Bezel? {
        id.hasPrefix(builtInPrefix) ? builtIn.first { $0.id == id } : installed(in: folder).first { $0.id == id }
    }

    public static func imageURL(_ bezel: Bezel, in folder: URL = folder) -> URL {
        folder.appendingPathComponent(bezel.id + ".png")
    }

    // MARK: Names

    /// Device, colour and orientation from Apple's file names, which come in a few forms:
    /// - `iPad Pro (M5) 11" - Silver - Portrait`, `iMac 24" - Silver`
    /// - `Apple Watch S11 - 42mm - Aluminum Jet Black + Sport Band Black` (the size belongs to the device)
    /// - `iPhone Duo - Night Sky - Inner Open Landscape` (a pose before the orientation: the device
    ///   becomes `iPhone Duo (Inner Open)`)
    /// - `iMac M4 24-inch Blue`, `MacBook Pro M5 14-inch Space Black` (no dashes: the colour follows the size)
    /// - `Studio Display 2026 On Dark Background`
    public static func parse(name: String) -> (device: String, color: String, orientation: Orientation?)? {
        var parts = name.components(separatedBy: " - ").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.allSatisfy({ !$0.isEmpty }) else { return nil }
        if parts.count == 1 { return parseUndashed(name) }
        var orientation: Orientation?
        var pose: String?
        let last = parts.last!
        for (word, o) in [("Portrait", Orientation.portrait), ("Landscape", .landscape)] {
            if last.caseInsensitiveCompare(word) == .orderedSame {
                orientation = o; parts.removeLast()
            } else if last.lowercased().hasSuffix(" " + word.lowercased()) {
                orientation = o; parts.removeLast()
                pose = String(last.dropLast(word.count)).trimmingCharacters(in: .whitespaces)
            }
        }
        guard parts.count >= 2 else { return nil }
        let color = parts.removeLast()
        var device = parts.joined(separator: " - ")
        // Apple shortens some watch names ("AW Ultra 4").
        if device.hasPrefix("AW ") { device = "Apple Watch " + device.dropFirst(3) }
        if let pose { device += " (\(pose))" }
        return (device, color, orientation)
    }

    private static func parseUndashed(_ name: String) -> (device: String, color: String, orientation: Orientation?)? {
        let ns = name as NSString
        // "… 24-inch Blue": the colour is what follows the size.
        if let m = try? NSRegularExpression(pattern: #"^(.*\b\d+(?:\.\d+)?-inch)\s+(.+)$"#).firstMatch(in: name, range: NSRange(location: 0, length: ns.length)) {
            return (ns.substring(with: m.range(at: 1)), ns.substring(with: m.range(at: 2)), nil)
        }
        // "Studio Display 2026 On Dark Background".
        if let r = name.range(of: " On ") {
            return (String(name[..<r.lowerBound]), String(name[r.upperBound...]), nil)
        }
        return nil
    }

    public static func category(of device: String) -> Category {
        let d = device.lowercased()
        if d.contains("iphone") { return .iPhone }
        if d.contains("ipad") { return .iPad }
        if d.contains("watch") || d.hasPrefix("aw ") { return .watch }
        if d.contains("macbook") || d.contains("imac") || d.contains("display") || d.contains("mac ") { return .mac }
        return .other
    }

    // MARK: Screen hole

    /// The screen hole of a device picture: the transparent region holding its centre, bounded
    /// by the device all round. Nil when the centre is opaque or the clear region reaches the
    /// picture's edge (not a device with a screen cut out).
    public static func screenHole(of image: CGImage) -> (rect: [Int], corner: Double)? {
        let w = image.width, h = image.height
        guard w > 8, h > 8 else { return nil }
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        // Rows from the top, as CGContext keeps them in memory; alpha is each pixel's 4th byte.
        let clear: (Int) -> Bool = { px[$0 * 4 + 3] < 128 }
        let start = (h / 2) * w + w / 2
        guard clear(start) else { return nil }

        var seen = [Bool](repeating: false, count: w * h)
        var stack = [start]
        seen[start] = true
        var (minX, minY, maxX, maxY) = (w, h, 0, 0)
        while let i = stack.popLast() {
            let x = i % w, y = i / w
            if x == 0 || y == 0 || x == w - 1 || y == h - 1 { return nil }
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            for n in [i - 1, i + 1, i - w, i + w] where !seen[n] && clear(n) {
                seen[n] = true
                stack.append(n)
            }
        }
        let rect = [minX, minY, maxX - minX + 1, maxY - minY + 1]
        guard rect[2] > w / 8, rect[3] > h / 8 else { return nil }

        // The corner: how far in from each corner of the hole, along the diagonal, the hole
        // begins (a round corner of radius r leaves r(1 - 1/√2) on each axis). The smallest of
        // the four: a screen with rounder corners than its hole would show gaps there, one with
        // squarer corners only tucks them under the device.
        let reach = min(rect[2], rect[3]) / 2
        var d = reach
        for (cx, cy, sx, sy) in [(minX, minY, 1, 1), (maxX, minY, -1, 1), (minX, maxY, 1, -1), (maxX, maxY, -1, -1)] {
            var k = 0
            while k < reach, !seen[(cy + sy * k) * w + cx + sx * k] { k += 1 }
            d = min(d, k)
        }
        let corner = Double(d) / (1 - 1 / 2.0.squareRoot())
        return (rect, corner)
    }

    // MARK: Installing

    public struct InstallResult: Sendable {
        public var added: [String] = []
        /// File name and why it was left out.
        public var skipped: [(String, String)] = []
    }

    /// PNGs under `urls` (files, folders, mounted disk images), skipping hidden folders such as a
    /// disk image's background picture.
    public static func pngs(under urls: [URL]) -> [URL] {
        var found: [URL] = []
        let fm = FileManager.default
        for url in urls {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
            if !isDir.boolValue {
                if url.pathExtension.lowercased() == "png" { found.append(url) }
                continue
            }
            let e = fm.enumerator(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsPackageDescendants])
            while let f = e?.nextObject() as? URL {
                if f.pathExtension.lowercased() == "png" { found.append(f) }
            }
        }
        return found
    }

    /// Copies the device pictures under `urls` into `folder`, finding each one's screen hole.
    /// A picture already installed under the same name is replaced.
    @discardableResult
    public static func install(from urls: [URL], into folder: URL = folder) throws -> InstallResult {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        var index = installed(in: folder)
        var result = InstallResult()
        for file in pngs(under: urls) {
            let name = file.deletingPathExtension().lastPathComponent
            guard let parsed = parse(name: name) else {
                result.skipped.append((file.lastPathComponent, "not named like a device frame"))
                continue
            }
            guard let src = CGImageSourceCreateWithURL(file as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
                result.skipped.append((file.lastPathComponent, "can't be read"))
                continue
            }
            guard let hole = screenHole(of: image) else {
                result.skipped.append((file.lastPathComponent, "no screen cut out in the middle"))
                continue
            }
            let dest = folder.appendingPathComponent(name + ".png")
            if file.standardizedFileURL != dest.standardizedFileURL {
                try? fm.removeItem(at: dest)
                try fm.copyItem(at: file, to: dest)
            }
            let bezel = Bezel(id: name, device: parsed.device, color: parsed.color, orientation: parsed.orientation,
                              category: category(of: parsed.device), width: image.width, height: image.height,
                              screen: hole.rect, screenCorner: hole.corner)
            index.removeAll { $0.id == name }
            index.append(bezel)
            result.added.append(name)
        }
        try write(index, in: folder)
        return result
    }

    /// Removes pictures (all of them when `ids` is nil).
    public static func remove(_ ids: [String]? = nil, from folder: URL = folder) throws {
        var index = installed(in: folder)
        let gone = ids.map { Set($0) } ?? Set(index.map(\.id))
        for id in gone { try? FileManager.default.removeItem(at: folder.appendingPathComponent(id + ".png")) }
        index.removeAll { gone.contains($0.id) }
        try write(index, in: folder)
    }

    static func write(_ index: [Bezel], in folder: URL) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(index).write(to: indexURL(in: folder), options: .atomic)
    }
}
