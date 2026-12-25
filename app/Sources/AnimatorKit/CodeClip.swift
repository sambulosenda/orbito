import CryptoKit
import Foundation
import os

/// A clip drawn by code: an HTML page Bezelcut plays on a device's screen, frame by frame on a clock
/// of its own, and keeps as a movie so it joins a project like any recording (on Device 1, on
/// another device, after another clip). An agent writes the page; the controls are what anyone
/// would change about it later (the words, a colour, a number), shown in the inspector and kept
/// with the project, so the clip stays editable.
///
/// A clip's movie is named for everything that makes it (`stamp`): change the page or a value and
/// it's a new movie, the old one left as it was. Undo is then only a matter of which movie the
/// device plays, and a project can tell which of its files are code clips by their names.
public struct CodeClip: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable, CaseIterable { case text, color, number, toggle, choice, image }

    /// A control's value: words (also a colour as #RRGGBB, a choice, or an image's path), a
    /// number or a switch.
    public enum Value: Codable, Equatable, Sendable {
        case string(String)
        case number(Double)
        case bool(Bool)

        public init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let b = try? c.decode(Bool.self) { self = .bool(b) }
            else if let n = try? c.decode(Double.self) { self = .number(n) }
            else { self = .string(try c.decode(String.self)) }
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.singleValueContainer()
            switch self {
            case .string(let s): try c.encode(s)
            case .number(let n): try c.encode(n)
            case .bool(let b): try c.encode(b)
            }
        }

        /// From JSON as an agent sends it, for a control of `kind`.
        public init?(json: Any, for kind: Kind) {
            switch kind {
            case .number:
                if let n = json as? NSNumber, !(json is Bool) || CFGetTypeID(n) != CFBooleanGetTypeID() { self = .number(n.doubleValue) }
                else if let s = json as? String, let n = Double(s) { self = .number(n) }
                else { return nil }
            case .toggle:
                if let b = json as? Bool { self = .bool(b) } else { return nil }
            case .color:
                guard let s = json as? String, let hex = Self.hex(s) else { return nil }
                self = .string(hex)
            case .text, .choice, .image:
                if let s = json as? String { self = .string(s) }
                else if let n = json as? NSNumber { self = .string(n.stringValue) }
                else { return nil }
            }
        }

        public var json: Any {
            switch self {
            case .string(let s): return s
            case .number(let n): return n
            case .bool(let b): return b
            }
        }

        public var string: String? { if case .string(let s) = self { return s }; return nil }
        public var number: Double? { if case .number(let n) = self { return n }; return nil }
        public var bool: Bool? { if case .bool(let b) = self { return b }; return nil }

        /// "#RRGGBB" from "#rgb", "#rrggbb" or "rrggbb".
        public static func hex(_ s: String) -> String? {
            var h = s.trimmingCharacters(in: .whitespaces).uppercased()
            if h.hasPrefix("#") { h.removeFirst() }
            if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
            guard h.count == 6, h.allSatisfy(\.isHexDigit) else { return nil }
            return "#" + h
        }
    }

    public struct Control: Codable, Equatable, Sendable {
        /// What the page reads it by (`bezelcut.controls.<id>`, `var(--<id>)`, `data-control="<id>"`).
        public var id: String
        public var type: Kind
        /// Its name in the inspector.
        public var label: String
        public var defaultValue: Value
        public var min: Double?
        public var max: Double?
        public var step: Double?
        /// A choice's options.
        public var options: [String]?

        enum CodingKeys: String, CodingKey { case id, type, label, defaultValue = "default", min, max, step, options }

        public init(id: String, type: Kind, label: String, defaultValue: Value, min: Double? = nil, max: Double? = nil,
                    step: Double? = nil, options: [String]? = nil) {
            self.id = id
            self.type = type
            self.label = label
            self.defaultValue = defaultValue
            self.min = min
            self.max = max
            self.step = step
            self.options = options
        }

        /// How far a number goes on its slider: its own bounds, or ones that take in `value`.
        public func range(around value: Double) -> ClosedRange<Double> {
            let hi = max ?? Swift.max((min ?? 0) + 1, value * 2, value)
            let lo = min ?? Swift.min(hi > 0 ? 0 : hi * 2 - 1, value)
            return Swift.min(lo, hi)...hi
        }

        /// The nearest step to `x`, still within the control's bounds.
        public func stepped(_ x: Double) -> Value {
            let s = step ?? 0
            let near = Value.number(s > 0 ? (x / s).rounded() * s : x)
            return fitted(near) ?? near
        }

        /// `value` made to fit this control (a number within its range, a choice among its options).
        public func fitted(_ value: Value) -> Value? {
            switch (type, value) {
            case (.number, .number(let n)):
                var x = n
                if let lo = min { x = Swift.max(lo, x) }
                if let hi = max { x = Swift.min(hi, x) }
                return .number(x)
            case (.toggle, .bool): return value
            case (.color, .string(let s)): return Value.hex(s).map(Value.string)
            case (.choice, .string(let s)): return (options ?? []).isEmpty || options!.contains(s) ? value : nil
            case (.text, .string), (.image, .string): return value
            default: return nil
            }
        }
    }

    /// The same clip through all its versions: what an agent or the inspector changes it by.
    public var id: UUID
    public var name: String
    /// The page: a whole HTML document.
    public var source: String
    public var controls: [Control]
    /// Values set away from the controls' defaults.
    public var values: [String: Value]
    /// The movie's size in pixels, and how many pixels make one of the page's CSS pixels.
    public var width: Int
    public var height: Int
    public var scale: Double
    public var fps: Double
    public var duration: Double
    /// Pictures the page shows, by the name it uses for them (`<img src="name.png">`).
    public var images: [String: URL]

    public init(id: UUID = UUID(), name: String, source: String, controls: [Control], values: [String: Value] = [:],
                width: Int, height: Int, scale: Double, fps: Double = 30, duration: Double = 5, images: [String: URL] = [:]) {
        self.id = id
        self.name = name
        self.source = source
        self.controls = controls
        self.values = values
        self.width = width
        self.height = height
        self.scale = scale
        self.fps = fps
        self.duration = duration
        self.images = images
    }

    /// Read from a file, which someone else may have made: one that breaks the rules agents are
    /// held to (`problem`) isn't read at all.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        source = try c.decode(String.self, forKey: .source)
        controls = try c.decode([Control].self, forKey: .controls)
        values = try c.decode([String: Value].self, forKey: .values)
        width = try c.decode(Int.self, forKey: .width)
        height = try c.decode(Int.self, forKey: .height)
        scale = try c.decode(Double.self, forKey: .scale)
        fps = try c.decode(Double.self, forKey: .fps)
        duration = try c.decode(Double.self, forKey: .duration)
        images = try c.decode([String: URL].self, forKey: .images)
        if let problem { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: problem)) }
    }

    /// What about this clip can't be filmed, or would reach out of the folder it's filmed in.
    public var problem: String? {
        if source.utf8.count > Self.maxSource { return "The page is over \(Self.maxSource / 1_000_000) MB." }
        if name.count > 200 { return "Its name is too long." }
        if controls.count > 200 || images.count > 200 { return "It has too many controls or pictures." }
        if !Self.sizes.contains(width) || !Self.sizes.contains(height) { return "Its size isn't \(Self.sizes.lowerBound)-\(Self.sizes.upperBound) pixels." }
        if !Self.scales.contains(scale) { return "Its pixel scale isn't \(Self.scales.lowerBound)-\(Self.scales.upperBound)." }
        if !Self.fpsChoices.contains(fps) { return "Its frame rate isn't 24, 25, 30 or 60." }
        if !(0.1...Self.maxDuration).contains(duration) { return "It isn't 0.1-\(Int(Self.maxDuration)) seconds long." }
        var ids = Set<String>()
        for c in controls {
            if !Self.isControlID(c.id) { return "A control's id isn't a plain name." }
            if !ids.insert(c.id).inserted { return "Two controls are called \(c.id)." }
            if let lo = c.min, let hi = c.max, lo >= hi { return "\(c.id) goes from \(lo) to \(hi)." }
        }
        if let bad = images.keys.first(where: { !Self.isImageName($0) }) { return "“\(bad.prefix(80))” isn't a picture's file name." }
        if images.values.contains(where: { !$0.isFileURL }) { return "Its pictures aren't all files on this Mac." }
        return nil
    }

    /// A name the page reads a control by: letters, digits, - and _, a letter first.
    public static func isControlID(_ id: String) -> Bool {
        guard let first = id.unicodeScalars.first, CharacterSet.letters.contains(first), id.count <= 40 else { return false }
        return id.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || $0 == "_" || $0 == "-" }
    }

    /// A picture's name in the page's own folder: no path, nothing hidden, not the page itself.
    public static func isImageName(_ name: String) -> Bool {
        !name.isEmpty && name.utf8.count <= 200 && !name.hasPrefix(".") && name.lowercased() != "index.html"
            && !name.unicodeScalars.contains { $0 == "/" || $0 == "\\" || $0 == ":" || $0.value < 32 }
    }

    public static let sizes = 64...6000
    public static let scales = 1.0...4.0
    public static let maxSource = 20_000_000
    public static let maxDuration = 60.0
    public static let fpsChoices: Set<Double> = [24, 25, 30, 60]

    /// The value a control has now.
    public func value(_ id: String) -> Value? {
        guard let c = controls.first(where: { $0.id == id }) else { return nil }
        return values[id] ?? c.defaultValue
    }

    /// Every control's value, as the page reads them.
    public var resolvedValues: [String: Value] {
        Dictionary(uniqueKeysWithValues: controls.map { ($0.id, values[$0.id] ?? $0.defaultValue) })
    }

    /// The page's own size, in CSS pixels.
    public var points: CGSize { CGSize(width: Double(width) / scale, height: Double(height) / scale) }

    public var frameCount: Int { max(1, Int((duration * fps).rounded())) }

    // MARK: Files

    /// Everything that makes the movie, hashed.
    public var stamp: String {
        var h = SHA256()
        func add(_ s: String) { h.update(data: Data(s.utf8)); h.update(data: Data([0])) }
        add("v1")
        add(name)
        add(source)
        let enc = JSONEncoder()
        enc.outputFormatting = .sortedKeys
        // (Not where a control's own picture is: that moves with the project. When it shows, it's
        // among the values below, by its contents.)
        let plain = controls.map { c in var c = c; if c.type == .image { c.defaultValue = .string("") }; return c }
        add(String(decoding: (try? enc.encode(plain)) ?? Data(), as: UTF8.self))
        var values = resolvedValues
        for c in controls where c.type == .image {
            if let path = values[c.id]?.string, !path.isEmpty { values[c.id] = .string(Self.digest(of: URL(fileURLWithPath: path))) }
        }
        add(String(decoding: (try? enc.encode(values)) ?? Data(), as: UTF8.self))
        add("\(width)x\(height)@\(scale) \(fps)fps \(duration)s")
        for (name, url) in images.sorted(by: { $0.key < $1.key }) {
            add("\(name)=\(Self.digest(of: url))")
        }
        return h.finalize().map { String(format: "%02x", $0) }.joined().prefix(12).lowercased()
    }

    /// A picture's contents, hashed: what it shows, wherever it is (saving a project moves its
    /// pictures into its package, and the clip must keep its movie). Kept until the file changes,
    /// since a clip's name is asked for all the time.
    private static func digest(of url: URL) -> String {
        // (Only a file is read: never a web address, a device or a pipe.)
        guard url.isFileURL, let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              attrs[.type] as? FileAttributeType == .typeRegular else { return "missing" }
        let key = "\(url.path)@\((attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)/\((attrs[.size] as? NSNumber)?.int64Value ?? 0)"
        if let known = digests.withLock({ $0[key] }) { return known }
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return "missing" }
        let made = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        digests.withLock { $0[key] = made }
        return made
    }
    private static let digests = OSAllocatedUnfairLock<[String: String]>(initialState: [:])

    /// Every picture it shows: its `images`, and those its controls name.
    public var pictures: [URL] {
        Array(images.values) + controls.filter { $0.type == .image }.compactMap { c in
            value(c.id)?.string.flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
        }
    }

    /// Every picture it could show as it is: those, and its image controls' defaults, which one
    /// put back to its default shows.
    public var picturesNamed: [URL] {
        pictures + controls.filter { $0.type == .image }.compactMap { c in
            c.defaultValue.string.flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
        }
    }

    /// Follows pictures that have moved (`moved`: old path to where the file is now).
    mutating func follow(_ moved: [String: URL]) {
        images = images.mapValues { moved[$0.path] ?? $0 }
        for (i, c) in controls.enumerated() where c.type == .image {
            if let path = values[c.id]?.string, let to = moved[path] { values[c.id] = .string(to.path) }
            if let path = c.defaultValue.string, let to = moved[path] { controls[i].defaultValue = .string(to.path) }
        }
    }

    var shortID: String { String(id.uuidString.lowercased().prefix(8)) }

    /// The movie's file name: the clip's name (what the timeline shows), its id and its stamp.
    public var fileName: String {
        let safe = name.components(separatedBy: CharacterSet(charactersIn: "/:\\\0")).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces).prefix(40)
        return "\(safe.isEmpty ? "Code Clip" : String(safe)) \(shortID)-\(stamp).mov"
    }

    /// Where rendered clips are kept on this Mac.
    public static var folder: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Orbito/Code Clips", isDirectory: true)
    }

    public var movieURL: URL { Self.folder.appendingPathComponent(fileName) }

    /// The clip's description beside its movie, so a movie found anywhere can be told for what
    /// it is (and opened as a code clip) before any project holds it.
    public static func sidecarURL(forMovieNamed name: String) -> URL { folder.appendingPathComponent(name + ".json") }

    /// The clip a movie was made from, by its file name: "… 1a2b3c4d-0123456789ab.mov".
    public static func parts(ofFileNamed name: String) -> (id: String, stamp: String)? {
        guard name.hasSuffix(".mov") else { return nil }
        let base = name.dropLast(4)
        guard base.count >= 21 else { return nil }
        let tail = base.suffix(21)
        let id = tail.prefix(8), dash = tail.dropFirst(8).prefix(1), stamp = tail.suffix(12)
        let hex = CharacterSet(charactersIn: "0123456789abcdef")
        guard dash == "-", id.unicodeScalars.allSatisfy(hex.contains), stamp.unicodeScalars.allSatisfy(hex.contains) else { return nil }
        return (String(id), String(stamp))
    }

    public func writeSidecar() throws {
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(self).write(to: Self.sidecarURL(forMovieNamed: fileName), options: .atomic)
    }

    /// The clip a movie at `url` shows, from the description kept beside it on this Mac.
    public static func sidecar(forMovie url: URL) -> CodeClip? {
        guard parts(ofFileNamed: url.lastPathComponent) != nil,
              let data = try? Data(contentsOf: sidecarURL(forMovieNamed: url.lastPathComponent)) else { return nil }
        return try? JSONDecoder().decode(CodeClip.self, from: data)
    }

    // MARK: Screens

    /// A device's screen, as a clip's size: what a recording of that screen would be, so the
    /// device it plays on is picked from its size as for a recording.
    public struct Screen: Sendable {
        public let name: String
        public let width: Int
        public let height: Int
        public let scale: Double
        public let about: String
    }

    public static let screens: [Screen] = [
        Screen(name: "iphone", width: 1206, height: 2622, scale: 3, about: "iPhone Pro, 402×874 CSS px"),
        Screen(name: "iphone-pro-max", width: 1320, height: 2868, scale: 3, about: "iPhone Pro Max, 440×956 CSS px"),
        Screen(name: "iphone-duo", width: 2007, height: 2853, scale: 3, about: "the foldable iPhone Duo's inner screen, opened, 669×951 CSS px"),
        Screen(name: "iphone-duo-cover", width: 1398, height: 2034, scale: 3, about: "the iPhone Duo's outer screen, folded, 466×678 CSS px"),
        Screen(name: "watch", width: 416, height: 496, scale: 2, about: "Apple Watch, 208×248 CSS px"),
        Screen(name: "watch-ultra", width: 422, height: 514, scale: 2, about: "Apple Watch Ultra, 211×257 CSS px"),
        Screen(name: "laptop", width: 3024, height: 1964, scale: 2, about: "a MacBook Pro's whole screen, 1512×982 CSS px (menu bar included)"),
        Screen(name: "mac-window", width: 2400, height: 1600, scale: 2, about: "one Mac window floating on its own, 1200×800 CSS px"),
        Screen(name: "pixel-10-pro", width: 1280, height: 2856, scale: 3, about: "Pixel 10 Pro, 427×952 CSS px"),
        Screen(name: "pixel-10-pro-xl", width: 1344, height: 2992, scale: 3, about: "Pixel 10 Pro XL, 448×997 CSS px"),
        Screen(name: "galaxy-s26-ultra", width: 1440, height: 3120, scale: 3.75, about: "Galaxy S26 Ultra, 384×832 CSS px"),
    ]

    public static func screen(named name: String) -> Screen? { screens.first { $0.name == name } }
}

/// A project opens without a code clip that can't be read, not not at all: its movie, if there is
/// one, plays as any other. (Swift's own reading of `ProjectFile` uses this for its `codeClips`.)
extension KeyedDecodingContainer {
    func decodeIfPresent(_ type: [CodeClip].Type, forKey key: Key) throws -> [CodeClip]? {
        guard contains(key) else { return nil }
        return try? decode([TriedClip].self, forKey: key).prefix(500).compactMap(\.clip)
    }
}

private struct TriedClip: Decodable {
    var clip: CodeClip?
    init(from decoder: Decoder) throws { clip = try? CodeClip(from: decoder) }
}
