import AnimatorBindings
import Foundation

// Saving projects: the generated renderer types, encoded by field name.

extension Rgb: Codable {
    enum K: String, CodingKey { case r, g, b }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        self.init(r: try c.decode(Float.self, forKey: .r), g: try c.decode(Float.self, forKey: .g), b: try c.decode(Float.self, forKey: .b))
    }
    public func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: K.self)
        try c.encode(r, forKey: .r); try c.encode(g, forKey: .g); try c.encode(b, forKey: .b)
    }
}

extension TouchPoint: Codable {
    enum K: String, CodingKey { case t, x, y }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        self.init(t: try c.decode(Float.self, forKey: .t), x: try c.decode(Float.self, forKey: .x), y: try c.decode(Float.self, forKey: .y))
    }
    public func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: K.self)
        try c.encode(t, forKey: .t); try c.encode(x, forKey: .x); try c.encode(y, forKey: .y)
    }
}

extension TouchTrack: Codable {
    enum K: String, CodingKey { case points }
    public init(from d: Decoder) throws {
        self.init(points: try d.container(keyedBy: K.self).decode([TouchPoint].self, forKey: .points))
    }
    public func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: K.self)
        try c.encode(points, forKey: .points)
    }
}

/// Enums by name, so files stay readable and survive reordering.
public protocol NamedEnumCodable: Codable {
    static var names: [(String, Self)] { get }
}

extension NamedEnumCodable where Self: Equatable {
    public init(from d: Decoder) throws {
        let s = try d.singleValueContainer().decode(String.self)
        guard let v = Self.names.first(where: { $0.0 == s })?.1 else {
            throw DecodingError.dataCorrupted(.init(codingPath: d.codingPath, debugDescription: "unknown value \(s)"))
        }
        self = v
    }
    public func encode(to e: Encoder) throws {
        var c = e.singleValueContainer()
        try c.encode(Self.names.first { $0.1 == self }?.0 ?? "")
    }
}

extension MotionPreset: NamedEnumCodable {
    public static var names: [(String, MotionPreset)] {
        [("tilt-slide", .tiltSlide), ("float", .float), ("parallax-tilt", .parallaxTilt), ("zoom-to-area", .zoomToArea),
         ("spin-reveal", .spinReveal), ("slide-in", .slideIn), ("static", .static)]
    }
}

extension TextAnim: NamedEnumCodable {
    public static var names: [(String, TextAnim)] {
        [("none", .none), ("fade", .fade), ("rise", .rise), ("pop", .pop), ("slide", .slide), ("focus", .focus), ("reveal", .reveal)]
    }
}

extension LayerDepth: NamedEnumCodable {
    public static var names: [(String, LayerDepth)] { [("front", .front), ("back", .back), ("scene", .scene)] }
}

extension CameraMoveKind: NamedEnumCodable {
    public static var names: [(String, CameraMoveKind)] {
        [("zoom", .zoomToArea), ("orbit", .orbit), ("push-in", .pushIn), ("pull-back", .pullBack), ("sweep", .sweep), ("custom", .keyframes)]
    }
}

extension Style: Codable {
    enum K: String, CodingKey {
        case cornerRadius, deviceScale, shadowSoftness, shadowOpacity, lightAngleDeg, reflection, flat, motionSpeed,
             motionBounce, rippleSize, rippleColor, rippleAutoColor, hideIndicators, autoZoom, zoomHold, motionDelay,
             deviceX, deviceY, deviceYawDeg, devicePitchDeg, deviceRollDeg
    }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        var s = defaultStyle
        func f(_ k: K) throws -> Float? { try c.decodeIfPresent(Float.self, forKey: k) }
        func b(_ k: K) throws -> Bool? { try c.decodeIfPresent(Bool.self, forKey: k) }
        s.cornerRadius = try f(.cornerRadius) ?? s.cornerRadius
        s.deviceScale = try f(.deviceScale) ?? s.deviceScale
        s.shadowSoftness = try f(.shadowSoftness) ?? s.shadowSoftness
        s.shadowOpacity = try f(.shadowOpacity) ?? s.shadowOpacity
        s.lightAngleDeg = try f(.lightAngleDeg) ?? s.lightAngleDeg
        s.reflection = try f(.reflection) ?? s.reflection
        s.flat = try b(.flat) ?? s.flat
        s.motionSpeed = try f(.motionSpeed) ?? s.motionSpeed
        s.motionBounce = try f(.motionBounce) ?? s.motionBounce
        s.rippleSize = try f(.rippleSize) ?? s.rippleSize
        s.rippleColor = try c.decodeIfPresent(Rgb.self, forKey: .rippleColor) ?? s.rippleColor
        s.rippleAutoColor = try b(.rippleAutoColor) ?? s.rippleAutoColor
        s.hideIndicators = try b(.hideIndicators) ?? s.hideIndicators
        s.autoZoom = try f(.autoZoom) ?? s.autoZoom
        s.zoomHold = try f(.zoomHold) ?? s.zoomHold
        s.deviceX = try f(.deviceX) ?? s.deviceX
        s.deviceY = try f(.deviceY) ?? s.deviceY
        s.deviceYawDeg = try f(.deviceYawDeg) ?? s.deviceYawDeg
        s.devicePitchDeg = try f(.devicePitchDeg) ?? s.devicePitchDeg
        s.deviceRollDeg = try f(.deviceRollDeg) ?? s.deviceRollDeg
        s.motionDelay = 0 // derived from the intro card when rendering
        self = s
    }
    public func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: K.self)
        try c.encode(cornerRadius, forKey: .cornerRadius)
        try c.encode(deviceScale, forKey: .deviceScale)
        try c.encode(shadowSoftness, forKey: .shadowSoftness)
        try c.encode(shadowOpacity, forKey: .shadowOpacity)
        try c.encode(lightAngleDeg, forKey: .lightAngleDeg)
        try c.encode(reflection, forKey: .reflection)
        try c.encode(flat, forKey: .flat)
        try c.encode(motionSpeed, forKey: .motionSpeed)
        try c.encode(motionBounce, forKey: .motionBounce)
        try c.encode(rippleSize, forKey: .rippleSize)
        try c.encode(rippleColor, forKey: .rippleColor)
        try c.encode(rippleAutoColor, forKey: .rippleAutoColor)
        try c.encode(hideIndicators, forKey: .hideIndicators)
        try c.encode(autoZoom, forKey: .autoZoom)
        try c.encode(zoomHold, forKey: .zoomHold)
        try c.encode(deviceX, forKey: .deviceX)
        try c.encode(deviceY, forKey: .deviceY)
        try c.encode(deviceYawDeg, forKey: .deviceYawDeg)
        try c.encode(devicePitchDeg, forKey: .devicePitchDeg)
        try c.encode(deviceRollDeg, forKey: .deviceRollDeg)
    }
}
