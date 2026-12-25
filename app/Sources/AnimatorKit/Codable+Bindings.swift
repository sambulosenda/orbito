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
    /// The value saved under `name`, if any.
    public static func named(_ name: String) -> Self? { names.first { $0.0 == name }?.1 }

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
            + motionPresets.dropFirst(7).map { ($0.name, $0.preset) }
    }
}

extension TextAnim: NamedEnumCodable {
    public static var names: [(String, TextAnim)] {
        [("none", .none), ("fade", .fade), ("rise", .rise), ("descend", .descend), ("pop", .pop), ("slide", .slide),
         ("focus", .focus), ("zoom", .zoom), ("settle", .settle), ("squeeze", .squeeze), ("drift", .drift),
         ("swing", .swing), ("streak", .streak), ("reveal", .reveal), ("typewriter", .typewriter), ("cascade", .cascade),
         ("dissolve", .dissolve), ("ascend", .ascend), ("wave", .wave), ("tracking", .tracking), ("gather", .gather),
         ("words", .words), ("pop-words", .popWords), ("stack", .stack), ("fade-lines", .fadeLines),
         ("slide-lines", .slideLines), ("drop-lines", .dropLines), ("weave", .weave), ("slide-right", .slideRight),
         ("bounce", .bounce), ("punch", .punch), ("pulse", .pulse), ("wobble", .wobble), ("flip", .flip),
         ("tumble", .tumble), ("twirl", .twirl), ("shuffle", .shuffle), ("scatter", .scatter), ("rain", .rain),
         ("orbit", .orbit), ("swoop", .swoop)]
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

extension TransitionKind: NamedEnumCodable {
    public static var names: [(String, TransitionKind)] {
        [("slide", .slide), ("flip", .flip), ("tumble", .tumble), ("drop", .drop), ("push", .push),
         ("fade", .fade), ("dip-to-black", .dipToBlack)]
    }
}

extension BackgroundPattern: NamedEnumCodable {
    public static var names: [(String, BackgroundPattern)] {
        [("none", .none), ("dots", .dots), ("grid", .grid), ("lines", .lines), ("checks", .checks),
         ("diagonal", .diagonal), ("waves", .waves)]
    }
}

extension BackgroundMotion: NamedEnumCodable {
    public static var names: [(String, BackgroundMotion)] {
        [("none", .none), ("aurora", .aurora), ("sweep", .sweep), ("orbs", .orbs), ("silk", .silk), ("flow", .flow), ("rays", .rays),
         ("horizon", .horizon)]
    }
}

extension GradientKind: NamedEnumCodable {
    public static var names: [(String, GradientKind)] {
        [("linear", .linear), ("radial", .radial), ("mesh", .mesh)]
    }
}

extension BackgroundBlend: NamedEnumCodable {
    public static var names: [(String, BackgroundBlend)] {
        [("none", .none), ("multiply", .multiply), ("screen", .screen), ("overlay", .overlay),
         ("soft-light", .softLight), ("color", .color)]
    }
}

extension Studio: NamedEnumCodable {
    public static var names: [(String, Studio)] {
        [("soft", .soft), ("strips", .strips), ("ring", .ring), ("rim", .rim), ("bright", .bright), ("halo", .halo)]
    }
}

extension DeviceColor: NamedEnumCodable {
    public static var names: [(String, DeviceColor)] {
        [("silver", .silver), ("black", .black), ("glacier", .glacier), ("burgundy", .burgundy), ("blue", .blue), ("orange", .orange),
         ("obsidian", .obsidian), ("porcelain", .porcelain), ("moonstone", .moonstone), ("jade", .jade),
         ("cobalt-violet", .cobaltViolet), ("silver-shadow", .silverShadow), ("white", .white), ("pink-gold", .pinkGold),
         ("lavender", .lavender), ("sage", .sage), ("mist-blue", .mistBlue),
         ("sky-blue", .skyBlue), ("light-gold", .lightGold), ("cloud-white", .cloudWhite), ("space-black", .spaceBlack),
         ("green", .green), ("pink", .pink), ("yellow", .yellow), ("purple", .purple),
         ("night-sky", .nightSky), ("star-white", .starWhite),
         ("jet-black", .jetBlack), ("space-gray", .spaceGray), ("rose-gold", .roseGold),
         ("natural-titanium", .naturalTitanium), ("black-titanium", .blackTitanium)]
    }
}

extension WatchBand: NamedEnumCodable {
    public static var names: [(String, WatchBand)] {
        [("automatic", .automatic), ("ocean-grey", .oceanGrey), ("ocean-black", .oceanBlack), ("ocean-kelp", .oceanKelp),
         ("alpine-desert", .alpineDesert), ("alpine-olive", .alpineOlive), ("alpine-burgundy", .alpineBurgundy),
         ("trail-burgundy", .trailBurgundy), ("trail-umber", .trailUmber), ("trail-sand", .trailSand),
         ("milanese-natural", .milaneseNatural), ("milanese-black", .milaneseBlack)]
    }
}

extension DeviceSize: NamedEnumCodable {
    public static var names: [(String, DeviceSize)] { [("pro", .pro), ("pro-max", .proMax), ("iphone-17", .iphone17), ("air", .air), ("android", .android), ("pixel-xl", .pixelXl), ("galaxy", .galaxy), ("laptop", .laptop), ("laptop-16", .laptop16), ("laptop-oled", .laptopOled), ("laptop-16-oled", .laptop16Oled), ("duo", .duo), ("watch", .watch), ("watch-ultra", .watchUltra), ("watch-ultra-4", .watchUltra4), ("monitor", .monitor), ("monitor-xdr", .monitorXdr), ("imac", .imac)] }
}

extension Stage: NamedEnumCodable {
    public static var names: [(String, Stage)] { [("none", .none), ("concrete", .concrete), ("walnut", .walnut), ("oak", .oak), ("obsidian", .obsidian), ("loft", .loft), ("midnight", .midnight)] }
}

/// Bitmask flags matching `stage::PROP_*` in the Rust engine.
public enum StageProp: UInt32, CaseIterable, Identifiable, Sendable {
    case peripherals = 1
    case lamp = 2
    case plant = 4
    case wallArt = 8

    public static let allMask: UInt32 = 15
    public var id: UInt32 { rawValue }

    public var title: String {
        switch self {
        case .peripherals: "Peripherals"
        case .lamp: "Lamp"
        case .plant: "Plant"
        case .wallArt: "Wall Art"
        }
    }

    public var symbol: String {
        switch self {
        case .peripherals: "keyboard"
        case .lamp: "lamp.desk"
        case .plant: "leaf"
        case .wallArt: "photo.artframe"
        }
    }
}

extension StageMood: NamedEnumCodable {
    public static var names: [(String, StageMood)] { [("auto", .auto), ("daylight", .daylight), ("golden-hour", .goldenHour), ("night", .night)] }
}

extension StageMood: CaseIterable, Identifiable {
    public static var allCases: [StageMood] { [.auto, .daylight, .goldenHour, .night] }
    public var id: String { Self.names.first { $0.1 == self }?.0 ?? "auto" }

    public var title: String {
        switch self {
        case .auto: "Auto"
        case .daylight: "Day"
        case .goldenHour: "Golden"
        case .night: "Night"
        }
    }
}

extension Stage: CaseIterable, Identifiable {
    public static var allCases: [Stage] { [.none, .concrete, .walnut, .oak, .obsidian, .loft, .midnight] }
    public var id: String { Self.names.first { $0.1 == self }?.0 ?? "none" }

    public var title: String {
        switch self {
        case .none: "None"
        case .concrete: "Concrete"
        case .walnut: "Walnut"
        case .oak: "Oak"
        case .obsidian: "Obsidian"
        case .loft: "Golden Loft"
        case .midnight: "Midnight"
        }
    }

    public var summary: String {
        switch self {
        case .none: "No desk — device floats on the studio backdrop."
        case .concrete: "Raw architectural concrete desk with warm window light and studio props."
        case .walnut: "Oiled dark walnut desk with charcoal felt mat, acoustic slats, and warm lamp."
        case .oak: "Natural pale oak desk with bright Scandinavian daylight plaster wall."
        case .obsidian: "Dark honed Nero Marquina slate desk with black leather mat and keynote lighting."
        case .loft: "Sun-drenched golden-hour loft with smoked oak, Venetian blind sunlight, and brass lamp."
        case .midnight: "Pro creator dark studio with dual amber/indigo bias wash and warm desk lamp."
        }
    }
}

extension DuoPose: NamedEnumCodable {
    public static var names: [(String, DuoPose)] { [("open", .open), ("book", .book), ("closed", .closed), ("tabletop", .tabletop), ("tent", .tent), ("open-portrait", .openPortrait), ("handheld", .handheld)] }
}

extension Style: Codable {
    enum K: String, CodingKey {
        case cornerRadius, deviceScale, shadowSoftness, shadowOpacity, lightAngleDeg, reflection, flat, screenOnly, screenCorner, motionSpeed,
             motionBounce, rippleSize, rippleColor, rippleAutoColor, rippleShape, rippleOpacity, hideIndicators, autoZoom, zoomHold, motionDelay,
             deviceX, deviceY, deviceYawDeg, devicePitchDeg, deviceRollDeg, deviceModel, deviceColor, deviceSize, watchBand, duoPose, duoFoldDeg, duoHingeShade, lidIntro, keyLight, keyLightAuto, deviceLogo, islandWidth, islandHeight, islandY,
             studio, envIntensity, envYawDeg, envPitchDeg, envContrast, envBackground, motionBlur, lensBlur, focusOffset, bloom, bloomThreshold, bloomSpread,
             screenLight, pattern, patternColor, patternOpacity, patternSize, patternWeight, patternRotationDeg,
             bgVideoBlur, bgVideoDim, bgImageBlur, bgImageDim, bgGradient, bgGradientAngleDeg,
             bgBlend, bgBlendColor, bgBlendOpacity, bgMotion, bgMotionSpeed, bgMotionAmount, bgGrain, grainWholeFrame, bgEven, vignette, vignetteSoftness, hand, handLeft, handPointer, handThumb, handHold, handBoth, handTouchScreen, bgParallax, clay, clayColor, scrollScreen,
             shadowBelow, shadowDistance, shadowTinted, shadowTint, glow, glowColor,
             cameraYawDeg, cameraPitchDeg, cameraPanX, cameraPanY, cameraDistance, cameraLens, stage, stageRoom, stageProps, stagePropMask, stageMood,
             screenSharpen, customFinish, customFinishColor, hideNotch, gradeExposure, gradeContrast, gradeSaturation,
             lights, roomLight, realShadows
    }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        var s = defaultStyle
        func f(_ k: K) throws -> Float? { try c.decodeIfPresent(Float.self, forKey: k) }
        func b(_ k: K) throws -> Bool? { try c.decodeIfPresent(Bool.self, forKey: k) }
        // cornerRadius isn't read: the device's corners are its design, not a setting, so a radius
        // saved when it was one opens as the standard device.
        s.deviceScale = try f(.deviceScale) ?? s.deviceScale
        s.shadowSoftness = try f(.shadowSoftness) ?? s.shadowSoftness
        s.shadowOpacity = try f(.shadowOpacity) ?? s.shadowOpacity
        s.lightAngleDeg = try f(.lightAngleDeg) ?? s.lightAngleDeg
        s.reflection = try f(.reflection) ?? s.reflection
        s.flat = try b(.flat) ?? s.flat
        s.screenOnly = try b(.screenOnly) ?? s.screenOnly
        s.motionSpeed = try f(.motionSpeed) ?? s.motionSpeed
        s.motionBounce = try f(.motionBounce) ?? s.motionBounce
        s.rippleSize = try f(.rippleSize) ?? s.rippleSize
        s.rippleColor = try c.decodeIfPresent(Rgb.self, forKey: .rippleColor) ?? s.rippleColor
        s.rippleAutoColor = try b(.rippleAutoColor) ?? s.rippleAutoColor
        s.rippleShape = min(2, try c.decodeIfPresent(UInt32.self, forKey: .rippleShape) ?? s.rippleShape)
        s.rippleOpacity = min(max(try f(.rippleOpacity) ?? s.rippleOpacity, 0), 1)
        s.hideIndicators = try b(.hideIndicators) ?? s.hideIndicators
        s.autoZoom = try f(.autoZoom) ?? s.autoZoom
        s.zoomHold = try f(.zoomHold) ?? s.zoomHold
        s.deviceX = try f(.deviceX) ?? s.deviceX
        s.deviceY = try f(.deviceY) ?? s.deviceY
        s.deviceYawDeg = try f(.deviceYawDeg) ?? s.deviceYawDeg
        s.devicePitchDeg = try f(.devicePitchDeg) ?? s.devicePitchDeg
        s.deviceRollDeg = try f(.deviceRollDeg) ?? s.deviceRollDeg
        s.deviceModel = try c.decodeIfPresent(String.self, forKey: .deviceModel) ?? s.deviceModel
        s.deviceColor = try c.decodeIfPresent(DeviceColor.self, forKey: .deviceColor) ?? s.deviceColor
        s.deviceSize = try c.decodeIfPresent(DeviceSize.self, forKey: .deviceSize) ?? s.deviceSize
        s.watchBand = try c.decodeIfPresent(WatchBand.self, forKey: .watchBand) ?? .automatic
        s.duoPose = try c.decodeIfPresent(DuoPose.self, forKey: .duoPose) ?? s.duoPose
        if let f = try f(.duoFoldDeg), f.isFinite { s.duoFoldDeg = min(180, max(0, f)) }
        s.duoHingeShade = try b(.duoHingeShade) ?? s.duoHingeShade
        s.lidIntro = try b(.lidIntro) ?? s.lidIntro
        // A project from before the keys had a light keeps them unlit, as it was made.
        s.keyLightAuto = try b(.keyLightAuto) ?? false
        if let k = try f(.keyLight), k.isFinite { s.keyLight = min(1, max(0, k)) }
        s.deviceLogo = try c.decodeIfPresent(Bool.self, forKey: .deviceLogo) ?? s.deviceLogo
        if let w = try f(.islandWidth), let h = try f(.islandHeight), let y = try f(.islandY), [w, h, y].allSatisfy({ $0.isFinite && $0 > 0 && $0 < 0.6 }) {
            (s.islandWidth, s.islandHeight, s.islandY) = (w, h, y)
        }
        s.studio = try c.decodeIfPresent(Studio.self, forKey: .studio) ?? s.studio
        s.envIntensity = try f(.envIntensity) ?? s.envIntensity
        s.envYawDeg = try f(.envYawDeg) ?? s.envYawDeg
        s.envBackground = try b(.envBackground) ?? s.envBackground
        s.motionBlur = try f(.motionBlur) ?? s.motionBlur
        s.lensBlur = try f(.lensBlur) ?? s.lensBlur
        s.focusOffset = try f(.focusOffset) ?? s.focusOffset
        s.bloom = try f(.bloom) ?? s.bloom
        s.bloomThreshold = try f(.bloomThreshold) ?? s.bloomThreshold
        s.bloomSpread = try f(.bloomSpread) ?? s.bloomSpread
        s.screenLight = try f(.screenLight) ?? s.screenLight
        s.pattern = try c.decodeIfPresent(BackgroundPattern.self, forKey: .pattern) ?? s.pattern
        s.patternColor = try c.decodeIfPresent(Rgb.self, forKey: .patternColor) ?? s.patternColor
        s.patternOpacity = try f(.patternOpacity) ?? s.patternOpacity
        s.patternSize = try f(.patternSize) ?? s.patternSize
        s.patternWeight = try f(.patternWeight) ?? s.patternWeight
        s.patternRotationDeg = try f(.patternRotationDeg) ?? s.patternRotationDeg
        s.bgVideoBlur = try f(.bgVideoBlur) ?? s.bgVideoBlur
        s.bgVideoDim = try f(.bgVideoDim) ?? s.bgVideoDim
        s.bgImageBlur = min(1, max(0, try f(.bgImageBlur) ?? 0))
        s.bgImageDim = min(0.9, max(0, try f(.bgImageDim) ?? 0))
        s.bgGradient = try c.decodeIfPresent(GradientKind.self, forKey: .bgGradient) ?? .linear
        if let ang = try f(.bgGradientAngleDeg), ang.isFinite {
            s.bgGradientAngleDeg = min(180, max(-180, ang))
        }
        s.bgBlend = try c.decodeIfPresent(BackgroundBlend.self, forKey: .bgBlend) ?? .none
        s.bgBlendColor = try c.decodeIfPresent(Rgb.self, forKey: .bgBlendColor) ?? s.bgBlendColor
        s.bgBlendOpacity = min(1, max(0, try f(.bgBlendOpacity) ?? s.bgBlendOpacity))
        // Missing in projects from before the background moved: still, and flat to the camera.
        s.bgMotion = try c.decodeIfPresent(BackgroundMotion.self, forKey: .bgMotion) ?? .none
        s.bgMotionSpeed = min(4, max(0.1, try f(.bgMotionSpeed) ?? 1))
        s.bgGrain = min(1, max(0, try f(.bgGrain) ?? 0))
        s.bgParallax = min(1, max(0, try f(.bgParallax) ?? 0))
        s.clay = try b(.clay) ?? s.clay
        s.clayColor = try c.decodeIfPresent(Rgb.self, forKey: .clayColor) ?? s.clayColor
        s.scrollScreen = try b(.scrollScreen) ?? s.scrollScreen
        // Newer settings are kept to the ranges the inspector sets (a file can say anything).
        func bounded(_ k: K, _ range: ClosedRange<Float>, _ fallback: Float) throws -> Float {
            guard let v = try f(k), v.isFinite else { return fallback }
            return min(range.upperBound, max(range.lowerBound, v))
        }
        // Missing in projects from before they could be set: as designed, background-only grain,
        // no vignette.
        s.bgMotionAmount = try bounded(.bgMotionAmount, 0...2, 1)
        s.grainWholeFrame = try b(.grainWholeFrame) ?? false
        s.bgEven = try b(.bgEven) ?? false
        s.vignette = try bounded(.vignette, 0...1, 0)
        s.vignetteSoftness = try bounded(.vignetteSoftness, 0...1, 0.5)
        // No hand in projects from before there were hands.
        s.hand = min(UInt32(Hands.Skin.allCases.count), try c.decodeIfPresent(UInt32.self, forKey: .hand) ?? 0)
        s.handLeft = try b(.handLeft) ?? false
        s.handPointer = try b(.handPointer) ?? true
        s.handThumb = try b(.handThumb) ?? true
        s.handHold = try b(.handHold) ?? true
        s.handBoth = try b(.handBoth) ?? false
        s.handTouchScreen = try b(.handTouchScreen) ?? false
        s.shadowBelow = try b(.shadowBelow) ?? s.shadowBelow
        s.shadowDistance = try bounded(.shadowDistance, 0.3...3, s.shadowDistance)
        s.shadowTinted = try b(.shadowTinted) ?? s.shadowTinted
        s.shadowTint = try c.decodeIfPresent(Rgb.self, forKey: .shadowTint) ?? s.shadowTint
        s.glow = min(max(try c.decodeIfPresent(Float.self, forKey: .glow) ?? 0, 0), 1)
        s.glowColor = try c.decodeIfPresent(Rgb.self, forKey: .glowColor) ?? s.glowColor
        s.cameraYawDeg = try bounded(.cameraYawDeg, -180...180, s.cameraYawDeg)
        s.cameraPitchDeg = try bounded(.cameraPitchDeg, -85...85, s.cameraPitchDeg)
        s.envPitchDeg = try bounded(.envPitchDeg, -90...90, s.envPitchDeg)
        s.envContrast = try bounded(.envContrast, 0.25...4, s.envContrast)
        s.envIntensity = min(8, max(0, s.envIntensity))
        s.cameraPanX = try bounded(.cameraPanX, -1...1, s.cameraPanX)
        s.cameraPanY = try bounded(.cameraPanY, -1...1, s.cameraPanY)
        s.cameraDistance = try bounded(.cameraDistance, 0.3...3, s.cameraDistance)
        s.cameraLens = try bounded(.cameraLens, 0.4...3, s.cameraLens)
        s.stage = try c.decodeIfPresent(Stage.self, forKey: .stage) ?? .none
        // A desk saved before there were photoreal rooms keeps the drawn one it was made with.
        s.stageRoom = try b(.stageRoom) ?? (s.stage == .none)
        s.stageProps = try b(.stageProps) ?? true
        s.stagePropMask = try c.decodeIfPresent(UInt32.self, forKey: .stagePropMask) ?? StageProp.allMask
        s.stageMood = try c.decodeIfPresent(StageMood.self, forKey: .stageMood) ?? .auto
        s.screenSharpen = try bounded(.screenSharpen, 0...1, s.screenSharpen)
        s.customFinish = try b(.customFinish) ?? false
        s.customFinishColor = try c.decodeIfPresent(Rgb.self, forKey: .customFinishColor) ?? s.customFinishColor
        s.hideNotch = try b(.hideNotch) ?? false
        s.gradeExposure = try bounded(.gradeExposure, -2...2, 0)
        s.gradeContrast = try bounded(.gradeContrast, 0.5...1.5, 1)
        s.gradeSaturation = try bounded(.gradeSaturation, 0...2, 1)
        s.lights = Array((try c.decodeIfPresent([SceneLight].self, forKey: .lights) ?? []).prefix(SceneLight.most))
        s.roomLight = try bounded(.roomLight, 0...1, 1)
        s.realShadows = try b(.realShadows) ?? false
        s.screenCorner = try bounded(.screenCorner, 0...0.5, s.screenCorner)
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
        // Written only when used, as the device's choices are, so a file stays as it was without them.
        if screenOnly { try c.encode(screenOnly, forKey: .screenOnly) }
        if screenCorner != defaultStyle.screenCorner { try c.encode(screenCorner, forKey: .screenCorner) }
        try c.encode(motionSpeed, forKey: .motionSpeed)
        try c.encode(motionBounce, forKey: .motionBounce)
        try c.encode(rippleSize, forKey: .rippleSize)
        try c.encode(rippleColor, forKey: .rippleColor)
        try c.encode(rippleAutoColor, forKey: .rippleAutoColor)
        if rippleShape != 0 { try c.encode(rippleShape, forKey: .rippleShape) }
        if rippleOpacity != 1 { try c.encode(rippleOpacity, forKey: .rippleOpacity) }
        try c.encode(hideIndicators, forKey: .hideIndicators)
        try c.encode(autoZoom, forKey: .autoZoom)
        try c.encode(zoomHold, forKey: .zoomHold)
        try c.encode(deviceX, forKey: .deviceX)
        try c.encode(deviceY, forKey: .deviceY)
        try c.encode(deviceYawDeg, forKey: .deviceYawDeg)
        try c.encode(devicePitchDeg, forKey: .devicePitchDeg)
        try c.encode(deviceRollDeg, forKey: .deviceRollDeg)
        if !deviceModel.isEmpty { try c.encode(deviceModel, forKey: .deviceModel) }
        if deviceColor != .silver { try c.encode(deviceColor, forKey: .deviceColor) }
        if watchBand != .automatic { try c.encode(watchBand, forKey: .watchBand) }
        if deviceSize != .pro { try c.encode(deviceSize, forKey: .deviceSize) }
        if duoPose != .open { try c.encode(duoPose, forKey: .duoPose) }
        if abs(duoFoldDeg - defaultStyle.duoFoldDeg) > 0.01 { try c.encode(duoFoldDeg, forKey: .duoFoldDeg) }
        if duoHingeShade { try c.encode(duoHingeShade, forKey: .duoHingeShade) }
        if !deviceLogo { try c.encode(deviceLogo, forKey: .deviceLogo) }
        if !lidIntro { try c.encode(lidIntro, forKey: .lidIntro) }
        if keyLightAuto { try c.encode(keyLightAuto, forKey: .keyLightAuto) }
        if keyLight > 0 { try c.encode(keyLight, forKey: .keyLight) }
        if islandWidth > 0 {
            try c.encode(islandWidth, forKey: .islandWidth)
            try c.encode(islandHeight, forKey: .islandHeight)
            try c.encode(islandY, forKey: .islandY)
        }
        try c.encode(studio, forKey: .studio)
        try c.encode(envIntensity, forKey: .envIntensity)
        try c.encode(envYawDeg, forKey: .envYawDeg)
        if envBackground { try c.encode(envBackground, forKey: .envBackground) }
        if envPitchDeg != 0 { try c.encode(envPitchDeg, forKey: .envPitchDeg) }
        if envContrast != 1 { try c.encode(envContrast, forKey: .envContrast) }
        try c.encode(motionBlur, forKey: .motionBlur)
        try c.encode(lensBlur, forKey: .lensBlur)
        try c.encode(focusOffset, forKey: .focusOffset)
        try c.encode(bloom, forKey: .bloom)
        try c.encode(bloomThreshold, forKey: .bloomThreshold)
        try c.encode(bloomSpread, forKey: .bloomSpread)
        try c.encode(screenLight, forKey: .screenLight)
        if pattern != .none {
            try c.encode(pattern, forKey: .pattern)
            try c.encode(patternColor, forKey: .patternColor)
            try c.encode(patternOpacity, forKey: .patternOpacity)
            try c.encode(patternSize, forKey: .patternSize)
            try c.encode(patternWeight, forKey: .patternWeight)
            try c.encode(patternRotationDeg, forKey: .patternRotationDeg)
        }
        try c.encode(bgVideoBlur, forKey: .bgVideoBlur)
        try c.encode(bgVideoDim, forKey: .bgVideoDim)
        if bgImageBlur > 0 { try c.encode(bgImageBlur, forKey: .bgImageBlur) }
        if bgImageDim > 0 { try c.encode(bgImageDim, forKey: .bgImageDim) }
        if bgGradient != .linear { try c.encode(bgGradient, forKey: .bgGradient) }
        if abs(bgGradientAngleDeg - defaultStyle.bgGradientAngleDeg) > 0.01 {
            try c.encode(bgGradientAngleDeg, forKey: .bgGradientAngleDeg)
        }
        if bgBlend != .none {
            try c.encode(bgBlend, forKey: .bgBlend)
            try c.encode(bgBlendColor, forKey: .bgBlendColor)
            try c.encode(bgBlendOpacity, forKey: .bgBlendOpacity)
        }
        if bgMotion != .none {
            try c.encode(bgMotion, forKey: .bgMotion)
            try c.encode(bgMotionSpeed, forKey: .bgMotionSpeed)
            if bgMotionAmount != 1 { try c.encode(bgMotionAmount, forKey: .bgMotionAmount) }
        }
        if bgGrain > 0 {
            try c.encode(bgGrain, forKey: .bgGrain)
            if grainWholeFrame { try c.encode(grainWholeFrame, forKey: .grainWholeFrame) }
        }
        if bgEven { try c.encode(bgEven, forKey: .bgEven) }
        if vignette > 0 {
            try c.encode(vignette, forKey: .vignette)
            try c.encode(vignetteSoftness, forKey: .vignetteSoftness)
        }
        if hand != 0 {
            try c.encode(hand, forKey: .hand)
            if handLeft { try c.encode(handLeft, forKey: .handLeft) }
            if !handPointer { try c.encode(handPointer, forKey: .handPointer) }
            if !handThumb { try c.encode(handThumb, forKey: .handThumb) }
            if !handHold { try c.encode(handHold, forKey: .handHold) }
            if handBoth { try c.encode(handBoth, forKey: .handBoth) }
            if handTouchScreen { try c.encode(handTouchScreen, forKey: .handTouchScreen) }
        }
        // Always written: a project from before parallax opens flat, so 0 must be told apart.
        try c.encode(bgParallax, forKey: .bgParallax)
        if !scrollScreen { try c.encode(scrollScreen, forKey: .scrollScreen) }
        if clay {
            try c.encode(clay, forKey: .clay)
            try c.encode(clayColor, forKey: .clayColor)
        }
        // Only what differs from the default, so files from before read the same.
        if shadowBelow { try c.encode(shadowBelow, forKey: .shadowBelow) }
        if shadowDistance != 1 { try c.encode(shadowDistance, forKey: .shadowDistance) }
        if glow > 0 {
            try c.encode(glow, forKey: .glow)
            try c.encode(glowColor, forKey: .glowColor)
        }
        if shadowTinted {
            try c.encode(shadowTinted, forKey: .shadowTinted)
            try c.encode(shadowTint, forKey: .shadowTint)
        }
        if cameraYawDeg != 0 { try c.encode(cameraYawDeg, forKey: .cameraYawDeg) }
        if cameraPitchDeg != 0 { try c.encode(cameraPitchDeg, forKey: .cameraPitchDeg) }
        if cameraPanX != 0 { try c.encode(cameraPanX, forKey: .cameraPanX) }
        if cameraPanY != 0 { try c.encode(cameraPanY, forKey: .cameraPanY) }
        if cameraDistance != 1 { try c.encode(cameraDistance, forKey: .cameraDistance) }
        if cameraLens != 1 { try c.encode(cameraLens, forKey: .cameraLens) }
        if stage != .none {
            try c.encode(stage, forKey: .stage)
            try c.encode(stageRoom, forKey: .stageRoom)
        }
        if !stageProps { try c.encode(stageProps, forKey: .stageProps) }
        if stagePropMask != StageProp.allMask { try c.encode(stagePropMask, forKey: .stagePropMask) }
        if stageMood != .auto { try c.encode(stageMood, forKey: .stageMood) }
        if abs(screenSharpen - defaultStyle.screenSharpen) > 0.005 { try c.encode(screenSharpen, forKey: .screenSharpen) }
        if customFinish {
            try c.encode(customFinish, forKey: .customFinish)
            try c.encode(customFinishColor, forKey: .customFinishColor)
        }
        if hideNotch { try c.encode(hideNotch, forKey: .hideNotch) }
        if abs(gradeExposure) > 0.001 { try c.encode(gradeExposure, forKey: .gradeExposure) }
        if abs(gradeContrast - 1) > 0.001 { try c.encode(gradeContrast, forKey: .gradeContrast) }
        if abs(gradeSaturation - 1) > 0.001 { try c.encode(gradeSaturation, forKey: .gradeSaturation) }
        if !lights.isEmpty { try c.encode(lights, forKey: .lights) }
        if roomLight != 1 { try c.encode(roomLight, forKey: .roomLight) }
        if realShadows { try c.encode(realShadows, forKey: .realShadows) }
    }
}

public extension Style {
    /// `degrees` turned into -180...180: the same direction.
    static func wrappedYaw(_ degrees: Float) -> Float {
        guard degrees.isFinite else { return 0 }
        let r = (degrees + 180).truncatingRemainder(dividingBy: 360)
        return (r < 0 ? r + 360 : r) - 180
    }
}
