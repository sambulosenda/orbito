import Foundation

extension LightPattern: NamedEnumCodable, CaseIterable {
    public static var allCases: [LightPattern] { [.none, .blinds, .window, .palm, .branches, .water] }
    public static var names: [(String, LightPattern)] {
        [("none", .none), ("blinds", .blinds), ("window", .window), ("palm", .palm), ("branches", .branches), ("water", .water)]
    }

    public var title: String {
        switch self {
        case .none: "None"
        case .blinds: "Blinds"
        case .window: "Window"
        case .palm: "Palm"
        case .branches: "Branches"
        case .water: "Water"
        }
    }
}

/// Lights set up round the device by hand. What a project or an agent gives is held to what the
/// inspector's own sliders can say.
extension SceneLight: Codable {
    /// How many can be set up.
    public static let most = 5

    /// A number a light has: its name (saved, and an agent's), where it lives, and its bounds.
    struct Knob {
        let name: String
        let path: WritableKeyPath<SceneLight, Float>
        let range: ClosedRange<Float>
        let about: String
    }

    // (Key paths aren't Sendable to the compiler; these are constants.)
    nonisolated(unsafe) static let knobs: [Knob] = [
        Knob(name: "yaw", path: \.yawDeg, range: -180...180, about: "round the device, degrees: 0 in front, 90 its right, -90 its left, 180 behind"),
        Knob(name: "pitch", path: \.pitchDeg, range: -89...89, about: "over it, degrees: 89 straight above, below 0 from underneath"),
        Knob(name: "distance", path: \.distance, range: 1.5...12, about: "from the device, in half device heights; its brightness there stays the same"),
        Knob(name: "size", path: \.size, range: 0...3, about: "the lamp's radius: small for crisp shadows, big for soft ones"),
        Knob(name: "spread", path: \.spreadDeg, range: 10...130, about: "the beam's angle, degrees"),
        Knob(name: "edge", path: \.edge, range: 0...1, about: "how soft the beam's edge is"),
        Knob(name: "intensity", path: \.intensity, range: 0...10, about: "1 is as bright as the scene itself"),
        Knob(name: "shadow", path: \.shadow, range: 0...1, about: "how dark its shadow is; 0 casts none"),
        Knob(name: "aim_x", path: \.aimX, range: -4...4, about: "aimed this far right of the device's middle"),
        Knob(name: "aim_y", path: \.aimY, range: -4...4, about: "and this far above it"),
        Knob(name: "pattern_size", path: \.patternSize, range: 0.3...3, about: "how large the pattern is"),
        Knob(name: "pattern_angle", path: \.patternAngleDeg, range: -180...180, about: "the pattern turned, degrees"),
        Knob(name: "pattern_soft", path: \.patternSoft, range: 0...1, about: "how blurred the pattern is"),
        Knob(name: "pattern_speed", path: \.patternSpeed, range: 0...3, about: "how fast it stirs: 0 still, 0.4 a light breeze"),
    ]

    /// A plain white lamp, up and to the left.
    public static var plain: SceneLight { SceneLight(color: Rgb(r: 1, g: 1, b: 1), pattern: .none) }

    /// Where a new light goes: in front, on the side with fewer, so that it is seen to be there.
    public static func across(from lights: [SceneLight]) -> Float {
        let right = lights.filter { $0.yawDeg > 0 }.count
        return right * 2 > lights.count ? -40 : 40
    }

    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(_ s: String) { stringValue = s }
        init?(stringValue: String) { self.init(stringValue) }
        init?(intValue: Int) { nil }
    }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        self = .plain
        on = try c.decodeIfPresent(Bool.self, forKey: Key("on")) ?? true
        color = try c.decodeIfPresent(Rgb.self, forKey: Key("color")) ?? color
        pattern = (try c.decodeIfPresent(String.self, forKey: Key("pattern"))).flatMap(LightPattern.named) ?? .none
        for k in Self.knobs {
            if let v = try c.decodeIfPresent(Float.self, forKey: Key(k.name)), v.isFinite { self[keyPath: k.path] = k.range.held(v) }
        }
    }

    public func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: Key.self)
        if !on { try c.encode(on, forKey: Key("on")) }
        try c.encode(color, forKey: Key("color"))
        if pattern != .none { try c.encode(pattern, forKey: Key("pattern")) }
        for k in Self.knobs where self[keyPath: k.path] != Self.plain[keyPath: k.path] {
            try c.encode(self[keyPath: k.path], forKey: Key(k.name))
        }
    }

    /// As an agent reads it.
    public var described: [String: Any] {
        var r: [String: Any] = ["on": on, "color": color.hexString, "pattern": LightPattern.names.first { $0.1 == pattern }?.0 ?? "none"]
        for k in Self.knobs where pattern != .none || !k.name.hasPrefix("pattern") {
            r[k.name] = (Double(self[keyPath: k.path]) * 1000).rounded() / 1000
        }
        return r
    }
}

private extension ClosedRange where Bound == Float {
    func held(_ v: Float) -> Float { Swift.min(upperBound, Swift.max(lowerBound, v)) }
}

/// Ready-made lights: a place, or a way of lighting.
public enum LightSetup: String, CaseIterable, Sendable {
    case blinds, window, palm, branches, water, sunset, neon, spotlight, threePoint = "three-point"

    public var title: String {
        switch self {
        case .blinds: "Blinds"
        case .window: "Window"
        case .palm: "Palm"
        case .branches: "Branches"
        case .water: "Water"
        case .sunset: "Sunset"
        case .neon: "Neon"
        case .spotlight: "Spotlight"
        case .threePoint: "Three-Point"
        }
    }

    public var help: String {
        switch self {
        case .blinds: "Afternoon sun through a window blind"
        case .window: "Morning light through a window's panes"
        case .palm: "Sun through palm leaves, stirring a little"
        case .branches: "Sun through a tree, stirring a little"
        case .water: "Light off moving water"
        case .sunset: "A low, warm sun from the side"
        case .neon: "Two coloured lamps, one each side"
        case .spotlight: "One lamp from above, the rest dark"
        case .threePoint: "A key, a fill and a rim light, as a portrait has"
        }
    }

    public var lights: [SceneLight] {
        func lamp(_ yaw: Float, _ pitch: Float, _ hex: String, _ intensity: Float, size: Float = 0.12, spread: Float = 75,
                  _ pattern: LightPattern = .none, speed: Float = 0, _ more: (inout SceneLight) -> Void = { _ in }) -> SceneLight {
            var l = SceneLight.plain
            (l.yawDeg, l.pitchDeg, l.color, l.intensity) = (yaw, pitch, Rgb(hex: hex) ?? l.color, intensity)
            (l.size, l.spreadDeg, l.pattern, l.patternSpeed) = (size, spread, pattern, speed)
            more(&l)
            return l
        }
        return switch self {
        case .blinds: [lamp(-50, 35, "#FFD69E", 0.8, .blinds)]
        case .window: [lamp(-48, 32, "#FFE8CC", 0.85, .window)]
        case .palm: [lamp(-50, 35, "#FFE5BF", 0.8, .palm, speed: 0.4)]
        case .branches: [lamp(-50, 35, "#FFE5BF", 0.8, .branches, speed: 0.4)]
        case .water: [lamp(-45, 40, "#CCF2FF", 1, .water, speed: 0.6)]
        case .sunset: [lamp(-72, 12, "#FF9A52", 1.5, size: 0.3, spread: 90)]
        case .neon: [lamp(-60, 18, "#FF3D7F", 3, size: 0.5, spread: 55), lamp(60, 26, "#3D7BFF", 3, size: 0.5, spread: 55)]
        case .spotlight: [lamp(-12, 58, "#FFF4E3", 1.6, size: 0.2, spread: 38) { $0.edge = 0.7 }]
        case .threePoint: [lamp(-42, 34, "#FFF6EA", 0.9, size: 0.8), lamp(55, 12, "#DCE8FF", 0.35, size: 1.6) { $0.shadow = 0.3 },
                           lamp(150, 40, "#FFFFFF", 2.2, size: 0.6) { $0.shadow = 0.4 }]
        }
    }

    /// How much of the scene's own light stays on with it.
    public var room: Float {
        switch self {
        case .neon: 0.5
        case .spotlight: 0.3
        case .threePoint: 0.55
        default: 0.45
        }
    }

    public func put(on style: inout Style) {
        style.lights = lights
        style.roomLight = room
    }

    /// The setup a style's lights are, if they are one.
    public init?(of style: Style) {
        guard !style.lights.isEmpty, let match = Self.allCases.first(where: { $0.lights == style.lights }) else { return nil }
        self = match
    }
}

/// The lights of a style as an agent changes them.
public struct LightLook {
    public struct Wrong: LocalizedError {
        public let message: String
        public var errorDescription: String? { message }
    }

    var lights: [SceneLight]
    var room: Float
    var real: Bool

    public init(_ s: Style) { (lights, room, real) = (s.lights, s.roomLight, s.realShadows) }

    public func put(on s: inout Style) { (s.lights, s.roomLight, s.realShadows) = (lights, room, real) }

    /// Changes what `args` names, or throws saying what is wrong with it.
    public mutating func apply(_ args: [String: Any]) throws {
        if let name = args["light_setup"] as? String {
            if name == "none" {
                (lights, room) = ([], 1)
            } else {
                guard let setup = LightSetup(rawValue: name) else {
                    throw Wrong(message: "No light setup \"\(name)\". There are: none, \(LightSetup.allCases.map(\.rawValue).joined(separator: ", ")).")
                }
                (lights, room) = (setup.lights, setup.room)
            }
        }
        if let given = args["lights"] {
            guard let list = given as? [[String: Any]] else { throw Wrong(message: "lights is a list of lights, each an object.") }
            guard list.count <= SceneLight.most else { throw Wrong(message: "Up to \(SceneLight.most) lights; \(list.count) given.") }
            lights = try list.map(Self.light)
        }
        if let v = (args["room_light"] as? NSNumber)?.floatValue, v.isFinite { room = min(1, max(0, v)) }
        if let v = args["real_shadows"] as? Bool { real = v }
    }

    private static func light(_ o: [String: Any]) throws -> SceneLight {
        var l = SceneLight.plain
        for (key, value) in o {
            switch key {
            case "on": l.on = value as? Bool ?? true
            case "color":
                guard let c = (value as? String).flatMap(Rgb.init(hex:)) else { throw Wrong(message: "A light's color is #RRGGBB.") }
                l.color = c
            case "pattern":
                guard let p = (value as? String).flatMap(LightPattern.named) else {
                    throw Wrong(message: "A light's pattern is one of: \(LightPattern.names.map(\.0).joined(separator: ", ")).")
                }
                l.pattern = p
            default:
                guard let k = SceneLight.knobs.first(where: { $0.name == key }) else {
                    throw Wrong(message: "A light has no \"\(key)\". It has: on, color, pattern, \(SceneLight.knobs.map(\.name).joined(separator: ", ")).")
                }
                guard let v = (value as? NSNumber)?.floatValue, v.isFinite else { throw Wrong(message: "A light's \(key) is a number.") }
                l[keyPath: k.path] = min(k.range.upperBound, max(k.range.lowerBound, v))
            }
        }
        return l
    }

    // What the agent's tools say of these.
    public static var setupSchema: [String: Any] {
        ["type": "string", "enum": ["none"] + LightSetup.allCases.map(\.rawValue),
         "description": "Lights the scene as a place or a lamp would, with real shadows, and dims its own light to suit. "
             + LightSetup.allCases.map { "\($0.rawValue): \($0.help.prefix(1).lowercased() + $0.help.dropFirst())" }.joined(separator: "; ") + ". none takes the lights away."]
    }
    public static var lightsSchema: [String: Any] {
        var props: [String: Any] = ["on": ["type": "boolean"], "color": ["type": "string", "description": "#RRGGBB"],
                                    "pattern": ["type": "string", "enum": LightPattern.names.map(\.0), "description": "What it shines through."]]
        for k in SceneLight.knobs { props[k.name] = ["type": "number", "description": "\(k.range.lowerBound) to \(k.range.upperBound): \(k.about)."] }
        return ["type": "array", "maxItems": SceneLight.most, "items": ["type": "object", "properties": props],
                "description": "Up to five lights placed by hand, aimed at the main device, in place of those there; [] for none. What a light leaves out is as a plain white lamp has it."]
    }
    public static var roomSchema: [String: Any] {
        ["type": "number", "description": "0 to 1: how much of the scene's own light stays on beside the lights. About 0.45 lets a pattern show; 1 leaves it be."]
    }
    public static var shadowsSchema: [String: Any] {
        ["type": "boolean", "description": "The scene's own shadow is cast by the devices and hands themselves, on each other and on what is behind, in place of a soft outline."]
    }
}
