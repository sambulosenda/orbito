import AppKit
import Foundation

/// One of a simulator's own screens.
public struct SimulatorScreen: Equatable, Sendable {
    /// As simctl's `--display` takes it.
    public let id: String
    /// As the simulator's touchscreen names it.
    public let unique: String
    public let lit: Bool
    /// A foldable's inner screen: its picture comes on its side, top along the left edge.
    public let inner: Bool
}

/// A touch for a simulator's screen. Points are 0-1 of the screen as it's seen (upright), from
/// its top left.
public enum SimulatorGesture: Equatable, Sendable {
    case tap(x: Double, y: Double)
    case hold(x: Double, y: Double, seconds: Double)
    case swipe(x1: Double, y1: Double, x2: Double, y2: Double, seconds: Double, flick: Bool)

    /// How long the finger is down.
    public var seconds: Double {
        switch self {
        case .tap: return 0.07
        case .hold(_, _, let s), .swipe(_, _, _, _, let s, _): return s
        }
    }

    /// The finger's path as it's seen: seconds after it comes down, and where. A swipe eases
    /// to a stop as duo-pose draws it (a flick keeps its speed).
    public var path: [(after: Double, x: Double, y: Double)] {
        switch self {
        case .tap(let x, let y): return [(0, x, y), (seconds, x, y)]
        case .hold(let x, let y, let s): return [(0, x, y), (s, x, y)]
        case .swipe(let x1, let y1, let x2, let y2, let s, let flick):
            let steps = max(2, Int(s * 30))
            return (0...steps).map { i in
                let t = Double(i) / Double(steps)
                let eased = flick ? t * t : t * t * (3 - 2 * t)
                return (t * s, x1 + (x2 - x1) * eased, y1 + (y2 - y1) * eased)
            }
        }
    }
}

/// What an app on a simulator's screen shows, as VoiceOver reads it: its elements, each with
/// where it is (0-1 of the screen as it's seen, from its top left).
public struct SimulatorTree: Equatable, Sendable {
    public struct Element: Equatable, Sendable {
        public var label: String?
        public var value: String?
        public var id: String?
        public var traits: UInt64
        /// x, y, width, height: 0-1 of the screen.
        public var frame: CGRect

        public var center: CGPoint { CGPoint(x: frame.midX, y: frame.midY) }
        public var isButton: Bool { traits & 1 != 0 }
        public var isLink: Bool { traits & 2 != 0 }
        public var isImage: Bool { traits & 4 != 0 }
        public var isSelected: Bool { traits & 8 != 0 }
        public var isKeyboardKey: Bool { traits & 32 != 0 }
        public var isText: Bool { traits & 64 != 0 }
        public var isDisabled: Bool { traits & 256 != 0 }
        public var isSearchField: Bool { traits & 1024 != 0 }
        public var isAdjustable: Bool { traits & 4096 != 0 }
        public var isHeader: Bool { traits & 65536 != 0 }
        /// A text field (UIKit's private text-entry trait).
        public var isTextEntry: Bool { traits & (1 << 18) != 0 }

        /// What a person would call it: button, link, field, header, text, image or element.
        public var role: String {
            if isTextEntry || isSearchField { return "field" }
            if isKeyboardKey { return "key" }
            if isAdjustable { return "adjustable" }
            if isButton { return "button" }
            if isLink { return "link" }
            if isHeader { return "header" }
            if isText { return "text" }
            if isImage { return "image" }
            return "element"
        }

        /// Something a tap does something to.
        public var isTappable: Bool { !isDisabled && (isButton || isLink || isTextEntry || isSearchField || isAdjustable) && !isKeyboardKey }
    }

    /// The app in front's bundle ID (SpringBoard's on the home screen).
    public var app: String
    /// The screen's size in points.
    public var size: CGSize
    public var elements: [Element]
    /// How many elements there are below the screen, to scroll to.
    public var below: Int = 0

    /// Reads duo-pose's `tree` JSON; nil if it isn't that.
    public init?(json: Data) {
        guard let root = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let width = (root["width"] as? NSNumber)?.doubleValue, let height = (root["height"] as? NSNumber)?.doubleValue,
              let list = root["elements"] as? [[String: Any]] else { return nil }
        app = root["app"] as? String ?? ""
        below = (root["below"] as? NSNumber)?.intValue ?? 0
        size = CGSize(width: width, height: height)
        elements = list.compactMap { e in
            guard let f = e["frame"] as? [NSNumber], f.count == 4 else { return nil }
            return Element(label: e["label"] as? String, value: e["value"] as? String, id: e["id"] as? String,
                           traits: (e["traits"] as? NSNumber)?.uint64Value ?? 0,
                           frame: CGRect(x: f[0].doubleValue, y: f[1].doubleValue, width: f[2].doubleValue, height: f[3].doubleValue))
        }
    }

    public init(app: String, size: CGSize, elements: [Element], below: Int = 0) {
        self.below = below
        self.app = app
        self.size = size
        self.elements = elements
    }
}

/// Touches a simulator's screens, and looks at them, with no mouse and no Simulator window:
/// duo-pose (app/Tools/duo-pose), run inside the simulator, posts each touch as the simulator's
/// own touchscreen would. It's started once, so a touch lands as it's asked for.
public final class SimulatorHands: @unchecked Sendable {
    public let device: SimulatorDevice
    private let process = Process()
    private let input = Pipe()
    private let lock = NSLock()
    private var heard = ""
    private var screens: [SimulatorScreen] = []

    /// Nil when there's no duo-pose (no iOS Simulator SDK when Bezelcut was built) or it won't start.
    public init?(_ device: SimulatorDevice) async {
        self.device = device
        guard let tool = DuoHinge.tool else { return nil }
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        process.arguments = ["simctl", "spawn", device.id, tool.path, "serve"]
        process.standardInput = input
        let out = Pipe()
        process.standardOutput = out
        process.standardError = Pipe()
        out.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil } else { self?.lock.withLock { self?.heard += String(decoding: data, as: UTF8.self) } }
        }
        guard (try? process.run()) != nil, await hears("ready", within: 6) else {
            end()
            return nil
        }
        screens = await Self.screens(of: device)
    }

    deinit { end() }

    public var isRunning: Bool { process.isRunning }

    /// Folds and turns a foldable to `pose`, as its recording does; false if it couldn't be asked.
    @discardableResult
    public func pose(_ pose: DuoPose) -> Bool {
        guard process.isRunning else { return false }
        let lines = "orient \(pose.isTurned ? DuoHinge.across : "portrait")\nhinge \(Int(pose.defaultFoldDeg.rounded()))\n"
        return (try? input.fileHandleForWriting.write(contentsOf: Data(lines.utf8))) != nil
    }

    /// Lets duo-pose finish: it leaves when its input closes.
    public func end() {
        try? input.fileHandleForWriting.close()
    }

    /// Waits until duo-pose has said a line starting `words`; false if it doesn't in time.
    private func hears(_ words: String, within seconds: Double) async -> Bool {
        let until = Date().addingTimeInterval(seconds)
        while Date() < until, process.isRunning {
            let found = lock.withLock { () -> Bool in
                guard let at = heard.range(of: words + "\n") ?? (heard.hasSuffix(words) ? nil : heard.range(of: words + " ")) else { return false }
                heard.removeSubrange(heard.startIndex..<at.upperBound)
                return true
            }
            if found { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    // MARK: Screens

    /// The simulator's own screens, from Xcode's `devicectl device info displays`.
    public static func screens(of device: SimulatorDevice) async -> [SimulatorScreen] {
        guard let data = await SimulatorRecording.displays(device) else { return [] }
        return screens(listedIn: data, duo: device.isDuo)
    }

    static func screens(listedIn data: Data, duo: Bool) -> [SimulatorScreen] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let displays = (root["result"] as? [String: Any])?["displays"] as? [[String: Any]] else { return [] }
        let own = displays.compactMap { d -> (screen: SimulatorScreen, area: Int)? in
            guard let id = d["displayId"] as? Int, let unique = d["uniqueId"] as? String,
                  (d["type"] as? [String: Any])?["integrated"] != nil else { return nil }
            let size = d["nativeSize"] as? [Int] ?? []
            let state = d["backlightState"] as? String
            let lit = state.map { $0 != "off" } ?? (d["active"] as? Bool ?? false)
            return (SimulatorScreen(id: String(id), unique: unique, lit: lit, inner: false), size.count == 2 ? size[0] * size[1] : 0)
        }
        // A foldable's inner screen is its larger.
        guard duo, own.count >= 2, let largest = own.map(\.area).max(), own.filter({ $0.area == largest }).count == 1 else { return own.map(\.screen) }
        return own.map { SimulatorScreen(id: $0.screen.id, unique: $0.screen.unique, lit: $0.screen.lit, inner: $0.area == largest) }
    }

    /// The screen to touch or look at: the one asked for (a foldable's inner or cover), else
    /// the one that's lit (the inner when both are, as they are part-way through a fold).
    public func screen(inner: Bool? = nil) async throws -> SimulatorScreen {
        let now = await Self.screens(of: device)
        if !now.isEmpty { screens = now }
        if let inner {
            guard screens.count >= 2, let found = screens.first(where: { $0.inner == inner }) else {
                throw SimulatorError.failed("\(device.name) has one screen: leave `screen` out.")
            }
            return found
        }
        guard let found = screens.first(where: { $0.lit && $0.inner }) ?? screens.first(where: \.lit) ?? screens.first else {
            throw SimulatorError.failed("\(device.name)'s screens couldn't be read. Is it still running?")
        }
        return found
    }

    // MARK: Looking

    /// Whether a screen's picture shows anything: one that's off is black all over (an app
    /// that's dark still has something lit on it).
    public static func showsSomething(_ png: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(png as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return false }
        let w = 96, h = 96
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        guard let context = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        for i in stride(from: 0, to: pixels.count, by: 4) where max(pixels[i], pixels[i + 1], pixels[i + 2]) > 20 { return true }
        return false
    }

    /// A picture of a screen as it's seen (a foldable's inner screen turned upright), as a PNG
    /// no longer than `longest` pixels.
    public func look(at screen: SimulatorScreen, longest: CGFloat = 1100) async throws -> Data {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("look-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: file) }
        let device = device
        let taken = await Task.detached(priority: .userInitiated) { () -> Bool in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
            p.arguments = ["simctl", "io", device.id, "screenshot", "--display=\(screen.id)", "--type=png", file.path]
            p.standardOutput = Pipe()
            p.standardError = Pipe()
            guard (try? p.run()) != nil else { return false }
            p.waitUntilExit()
            return p.terminationStatus == 0
        }.value
        guard taken, let source = CGImageSourceCreateWithURL(file as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw SimulatorError.failed("\(device.name)'s screen couldn't be pictured. Is it still running?")
        }
        guard let png = Self.upright(image, turn: screen.inner && image.height > image.width, longest: longest) else {
            throw SimulatorError.failed("The picture of \(device.name)'s screen couldn't be made.")
        }
        return png
    }

    /// What the app in front shows, as VoiceOver reads it. (A foldable's inner screen isn't
    /// turned upright as its picture is.)
    public func tree() async throws -> SimulatorTree {
        // An app still opening has nothing to read for a moment.
        let until = Date().addingTimeInterval(4)
        while true {
            do { return try await readTree() } catch {
                if Date() > until || !process.isRunning { throw error }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    private func readTree() async throws -> SimulatorTree {
        guard process.isRunning else { throw SimulatorError.failed("\(device.name) can't be read any more. Is it still running?") }
        lock.withLock { heard = "\n" }
        guard (try? input.fileHandleForWriting.write(contentsOf: Data("tree\n".utf8))) != nil else {
            throw SimulatorError.failed("\(device.name) can't be read any more. Is it still running?")
        }
        let until = Date().addingTimeInterval(8)
        while Date() < until, process.isRunning {
            let found: (json: String?, done: Bool) = lock.withLock {
                guard let end = heard.range(of: "ok tree\n") ?? heard.range(of: "error tree\n") else { return (nil, false) }
                let before = heard[..<end.lowerBound]
                let json: String? = before.range(of: "\ntree ", options: .backwards)
                    .map { String(before[$0.upperBound...]).trimmingCharacters(in: .newlines) }
                heard.removeSubrange(heard.startIndex..<end.upperBound)
                return (json, true)
            }
            if found.done {
                guard let json = found.json, let tree = SimulatorTree(json: Data(json.utf8)) else {
                    throw SimulatorError.failed("What \(device.name) shows couldn't be read. Is an app open?")
                }
                return tree
            }
            try? await Task.sleep(for: .milliseconds(10))
        }
        throw SimulatorError.failed("What \(device.name) shows couldn't be read in time.")
    }

    /// `image` scaled to `longest`, and turned a quarter clockwise with `turn`.
    static func upright(_ image: CGImage, turn: Bool, longest: CGFloat) -> Data? {
        let scale = min(1, longest / CGFloat(max(image.width, image.height)))
        let w = (CGFloat(image.width) * scale).rounded(), h = (CGFloat(image.height) * scale).rounded()
        let size = turn ? CGSize(width: h, height: w) : CGSize(width: w, height: h)
        guard let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        if turn {
            // A quarter clockwise: the picture's left edge (its top) to the top.
            context.translateBy(x: 0, y: size.height)
            context.rotate(by: -.pi / 2)
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let made = context.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: made).representation(using: .png, properties: [:])
    }

    // MARK: Touching

    /// A point of a screen as it's seen, as its panel has it: a foldable's inner panel lies on
    /// its side, its top along the left edge.
    static func panel(x: Double, y: Double, of screen: SimulatorScreen) -> (x: Double, y: Double) {
        screen.inner ? (y, 1 - x) : (x, y)
    }

    /// The line that asks duo-pose for `gesture` on `screen`.
    static func line(_ gesture: SimulatorGesture, on screen: SimulatorScreen) -> String {
        func at(_ x: Double, _ y: Double) -> String {
            let p = panel(x: min(max(x, 0), 1), y: min(max(y, 0), 1), of: screen)
            return String(format: "%.4f %.4f", p.x, p.y)
        }
        switch gesture {
        case .tap(let x, let y): return "tap \(screen.unique) \(at(x, y))"
        case .hold(let x, let y, let s): return "hold \(screen.unique) \(at(x, y)) \(String(format: "%.3f", s))"
        case .swipe(let x1, let y1, let x2, let y2, let s, let flick):
            return "swipe \(screen.unique) \(at(x1, y1)) \(at(x2, y2)) \(String(format: "%.3f", s))\(flick ? " flick" : "")"
        }
    }

    /// Makes `gesture` on `screen`, returning once the finger has lifted. `began` is called as
    /// the finger comes down (the first touch of a screen takes a moment longer to).
    public func perform(_ gesture: SimulatorGesture, on screen: SimulatorScreen, began: @Sendable () -> Void = {}) async throws {
        guard process.isRunning else { throw SimulatorError.failed("\(device.name) can't be touched any more. Is it still running?") }
        // A screen not touched before: its touchscreen is made first, so the touch's time is its own.
        let warm = "warm \(screen.unique)"
        guard (try? input.fileHandleForWriting.write(contentsOf: Data((warm + "\n").utf8))) != nil, await hears("ok " + warm, within: 5) else {
            throw SimulatorError.failed("\(device.name)'s screen couldn't be reached.")
        }
        let line = Self.line(gesture, on: screen)
        lock.withLock { heard = "" }
        guard (try? input.fileHandleForWriting.write(contentsOf: Data((line + "\n").utf8))) != nil else {
            throw SimulatorError.failed("\(device.name) can't be touched any more. Is it still running?")
        }
        began()
        guard await hears("ok " + line, within: gesture.seconds + 5) else {
            throw SimulatorError.failed("The touch didn't reach \(device.name).")
        }
    }

    // MARK: Keys

    /// The keys that can be pressed by name.
    public static let keys = ["return", "tab", "delete", "escape", "space", "up", "down", "left", "right"]

    /// The first character of `text` no US keyboard has (an accent, an emoji), which can't be
    /// typed; nil when all of it can.
    public static func untypeable(in text: String) -> Character? {
        let typed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 \n\t-=[]\\;'`,./_+{}|:\"~<>?!@#$%^&*()")
        return text.first { !typed.contains($0) }
    }

    /// What types `text`, a key every `apart` seconds; nil if some of it can't be typed.
    static func line(typing text: String, apart: Double) -> String? {
        guard !text.isEmpty, untypeable(in: text) == nil else { return nil }
        return "type \(Data(text.utf8).base64EncodedString()) \(String(format: "%.3f", min(max(apart, 0.01), 1)))"
    }

    /// Types `text` on a keyboard into whatever has the keyboard's attention, a key every
    /// `apart` seconds, returning once the last is pressed.
    public func type(_ text: String, apart: Double = 0.06) async throws {
        guard let line = Self.line(typing: text, apart: apart) else {
            throw SimulatorError.failed("That can't be typed: only what a US keyboard has.")
        }
        try await send(line, within: Double(text.count) * (min(max(apart, 0.01), 1) + 0.05) + 6)
    }

    /// Presses one key by name (`keys`).
    public func press(_ key: String) async throws {
        guard Self.keys.contains(key) else { throw SimulatorError.failed("No key is called \(key).") }
        try await send("key \(key)", within: 6)
    }

    private func send(_ line: String, within seconds: Double) async throws {
        lock.withLock { heard = "" }
        guard process.isRunning, (try? input.fileHandleForWriting.write(contentsOf: Data((line + "\n").utf8))) != nil else {
            throw SimulatorError.failed("\(device.name) can't be typed on any more. Is it still running?")
        }
        guard await hears("ok " + line, within: seconds) else {
            throw SimulatorError.failed("The keys didn't reach \(device.name).")
        }
    }
}
