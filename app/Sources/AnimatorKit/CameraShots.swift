import AnimatorBindings
import Foundation

/// How a camera keyframe eases into the next one.
public enum CameraEasing: String, CaseIterable, Sendable, Codable {
    case linear, ease, easeIn, easeOut, easeInOut, smooth, spring, custom

    public var title: String {
        switch self {
        case .linear: return "Linear"
        case .ease: return "Ease"
        case .easeIn: return "Ease In"
        case .easeOut: return "Ease Out"
        case .easeInOut: return "Ease In-Out"
        case .smooth: return "Smooth"
        case .spring: return "Spring"
        case .custom: return "Custom"
        }
    }

    /// The bezier a named curve stands for (the curve editor starts from it). Spring has none.
    public var bezier: [Float]? {
        switch self {
        case .linear: return [0, 0, 1, 1]
        case .ease: return [0.25, 0.1, 0.25, 1]
        case .easeIn: return [0.42, 0, 1, 1]
        case .easeOut: return [0, 0, 0.58, 1]
        case .easeInOut: return [0.42, 0, 0.58, 1]
        case .smooth, .spring, .custom: return nil
        }
    }

    var ffi: CameraEase {
        switch self {
        case .linear: return .linear
        case .ease: return .ease
        case .easeIn: return .easeIn
        case .easeOut: return .easeOut
        case .easeInOut: return .easeInOut
        case .smooth: return .smooth
        case .spring: return .spring
        case .custom: return .custom
        }
    }
}

/// A camera pose in a custom move. `at` is 0...1 through the move, so moving or stretching the
/// move on the timeline carries its keyframes along.
public struct CameraKeyframe: Identifiable, Equatable, Sendable, Codable {
    public var id = UUID()
    public var at: Double
    /// Degrees: turn round the device (positive: from its right), tilt (positive: from above), roll.
    public var yaw: Float = 0
    public var pitch: Float = 0
    public var roll: Float = 0
    /// 1 = resting distance; 2 = twice as close.
    public var zoom: Float = 1
    /// Where the camera looks, in device heights from its centre (x right, y down).
    public var panX: Float = 0
    public var panY: Float = 0
    /// Focal length in mm (50 = neutral). Longer is flatter; the framing stays the same.
    public var lens: Float = 50
    /// Pulls the lens-blur focus nearer (−) or further (+), in device heights, and adds lens blur.
    public var focus: Float = 0
    public var blur: Float = 0
    /// Easing into the next keyframe; `curve` is used when it's `.custom`.
    public var easing: CameraEasing = .smooth
    public var curve: [Float] = [0.42, 0, 0.58, 1]

    public init(at: Double) { self.at = at }

    enum CodingKeys: String, CodingKey { case id, at, yaw, pitch, roll, zoom, panX, panY, lens, focus, blur, easing, curve }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        at = try c.decode(Double.self, forKey: .at)
        yaw = try c.decodeIfPresent(Float.self, forKey: .yaw) ?? 0
        pitch = try c.decodeIfPresent(Float.self, forKey: .pitch) ?? 0
        roll = try c.decodeIfPresent(Float.self, forKey: .roll) ?? 0
        zoom = try c.decodeIfPresent(Float.self, forKey: .zoom) ?? 1
        panX = try c.decodeIfPresent(Float.self, forKey: .panX) ?? 0
        panY = try c.decodeIfPresent(Float.self, forKey: .panY) ?? 0
        lens = try c.decodeIfPresent(Float.self, forKey: .lens) ?? 50
        focus = try c.decodeIfPresent(Float.self, forKey: .focus) ?? 0
        blur = try c.decodeIfPresent(Float.self, forKey: .blur) ?? 0
        easing = try c.decodeIfPresent(CameraEasing.self, forKey: .easing) ?? .smooth
        curve = try c.decodeIfPresent([Float].self, forKey: .curve) ?? [0.42, 0, 0.58, 1]
    }

    /// The same pose part way to `other` (for a keyframe added between two).
    public func blended(to other: CameraKeyframe, _ e: Float) -> CameraKeyframe {
        var k = self
        func l(_ a: Float, _ b: Float) -> Float { a + (b - a) * e }
        k.yaw = l(yaw, other.yaw); k.pitch = l(pitch, other.pitch); k.roll = l(roll, other.roll)
        k.zoom = exp(l(log(max(zoom, 0.05)), log(max(other.zoom, 0.05))))
        k.panX = l(panX, other.panX); k.panY = l(panY, other.panY)
        k.lens = exp(l(log(max(lens, 1)), log(max(other.lens, 1))))
        return k
    }
}

/// What a move animates: the camera, or the device itself (a custom move whose keyframes are
/// read as the device's pose: Turn, Tilt, Roll, Scale = zoom, Move = pan, Depth = lens).
public enum ShotTarget: String, Codable, Sendable { case camera, device }

/// A camera move placed on the timeline (output seconds, from the trim start).
public struct CameraShot: Identifiable, Equatable, Sendable, Codable {
    public var id = UUID()
    public var kind: CameraMoveKind
    public var target: ShotTarget = .camera
    /// A device move's device: an extra device track's id, or nil for the main device.
    public var deviceTrack: UUID? = nil
    public var start: Double
    public var duration: Double = 3
    public var amount: Float = 0.5
    /// ZoomToArea: the framed rectangle of the screen (0..1, y down).
    public var rect: [Float] = [0.25, 0.3, 0.5, 0.3]
    /// Custom move: its keyframes (kept in time order).
    public var keys: [CameraKeyframe] = []
    /// Custom move: stay on the last keyframe's framing until the next custom move.
    public var hold = false
    /// Custom move: seconds to blend from the resting view into the first keyframe, and from the
    /// last keyframe back (or out of a hold into the next custom move).
    public var blend: Double = 0.8

    public init(kind: CameraMoveKind, start: Double, duration: Double = 3) {
        self.kind = kind
        self.start = start
        self.duration = duration
        if kind == .keyframes {
            // A starting point: from the resting view, round to the right and a little closer.
            var first = CameraKeyframe(at: 0)
            first.easing = .smooth
            var end = CameraKeyframe(at: 1)
            end.yaw = 18
            end.zoom = 1.3
            end.easing = .smooth
            keys = [first, end]
        }
    }

    enum CodingKeys: String, CodingKey { case id, kind, target, deviceTrack, start, duration, amount, rect, keys, hold, blend }

    /// A device move at `start`: from rest, a turn to the right that lifts a little.
    public static func deviceMove(start: Double, duration: Double = 3) -> CameraShot {
        var s = CameraShot(kind: .keyframes, start: start, duration: duration)
        s.target = .device
        var first = CameraKeyframe(at: 0)
        first.easing = .smooth
        var end = CameraKeyframe(at: 1)
        end.yaw = 25
        end.panY = -0.04
        end.easing = .smooth
        s.keys = [first, end]
        return s
    }

    public var isDevice: Bool { target == .device }
    /// A move of the main device (a camera move, or a device move of another device, is not).
    public var movesMainDevice: Bool { isDevice && deviceTrack == nil }
    /// Moves the extra device track `id`.
    public func moves(track id: UUID) -> Bool { isDevice && deviceTrack == id }
    public var displayTitle: String { isDevice ? "Device Move" : kind.title }
    public var displaySymbol: String { isDevice ? "iphone.gen3" : kind.symbol }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        kind = try c.decode(CameraMoveKind.self, forKey: .kind)
        target = try c.decodeIfPresent(ShotTarget.self, forKey: .target) ?? .camera
        deviceTrack = try c.decodeIfPresent(UUID.self, forKey: .deviceTrack)
        start = try c.decode(Double.self, forKey: .start)
        duration = try c.decodeIfPresent(Double.self, forKey: .duration) ?? 3
        amount = try c.decodeIfPresent(Float.self, forKey: .amount) ?? 0.5
        rect = try c.decodeIfPresent([Float].self, forKey: .rect) ?? [0.25, 0.3, 0.5, 0.3]
        keys = try c.decodeIfPresent([CameraKeyframe].self, forKey: .keys) ?? []
        hold = try c.decodeIfPresent(Bool.self, forKey: .hold) ?? false
        blend = try c.decodeIfPresent(Double.self, forKey: .blend) ?? 0.8
    }

    public var move: CameraMove {
        CameraMove(kind: kind, start: start, end: start + duration, amount: amount,
                   x: rect[0], y: rect[1], w: rect[2], h: rect[3],
                   keys: keys.sorted { $0.at < $1.at }.map { k in
                       let c = k.curve.count == 4 ? k.curve : [0.42, 0, 0.58, 1]
                       return CameraKey(t: start + k.at * duration, yawDeg: k.yaw, pitchDeg: k.pitch, rollDeg: k.roll,
                                        zoom: k.zoom, panX: k.panX, panY: k.panY, lensMm: k.lens,
                                        focus: k.focus, blur: k.blur, ease: k.easing.ffi,
                                        x1: c[0], y1: c[1], x2: c[2], y2: c[3])
                   },
                   hold: hold, blend: blend)
    }
}

public extension CameraMoveKind {
    static let choices: [(name: String, kind: CameraMoveKind, symbol: String, cli: String)] = [
        ("Zoom to Area", .zoomToArea, "plus.viewfinder", "zoom"),
        ("Orbit", .orbit, "rotate.3d", "orbit"),
        ("Push In", .pushIn, "arrow.down.right.and.arrow.up.left", "push-in"),
        ("Pull Back", .pullBack, "arrow.up.left.and.arrow.down.right", "pull-back"),
        ("Sweep", .sweep, "arrow.down.to.line", "sweep"),
        ("Custom Move", .keyframes, "point.topleft.down.to.point.bottomright.curvepath", "custom"),
    ]

    var title: String { Self.choices.first { $0.kind == self }?.name ?? "Move" }
    var symbol: String { Self.choices.first { $0.kind == self }?.symbol ?? "video" }
}

public extension CameraShot {
    /// Preset moves that can become a custom move with the same shape. (Zoom to Area frames a
    /// screen area, which keyframes don't describe; it has its own canvas handles.)
    var canEditAsKeyframes: Bool { [.orbit, .pushIn, .pullBack, .sweep].contains(kind) }

    /// The keyframe at `local` (0...1 through the move): an existing one within `snap`, else a new
    /// one there with the pose the move has at that moment. Returns its index.
    mutating func keyframe(at local: Double, snap: Double) -> Int {
        if let i = keys.indices.min(by: { abs(keys[$0].at - local) < abs(keys[$1].at - local) }),
           abs(keys[i].at - local) <= snap {
            return i
        }
        let ordered = keys.sorted { $0.at < $1.at }
        var key: CameraKeyframe
        if let before = ordered.last(where: { $0.at <= local }), let after = ordered.first(where: { $0.at > local }) {
            key = before.blended(to: after, Float((local - before.at) / max(after.at - before.at, 1e-6)))
        } else {
            key = (ordered.last(where: { $0.at <= local }) ?? ordered.first) ?? CameraKeyframe(at: local)
        }
        key.id = UUID()
        key.at = local
        keys.append(key)
        return keys.count - 1
    }

    /// The camera's pose from this move at `t` (output seconds): turn and tilt in degrees, zoom.
    func pose(at t: Double) -> (yaw: Float, pitch: Float, zoom: Float) {
        let v = sampleCameraMove(mv: move, t: t)
        return (v[0], v[1], v[2])
    }

    /// The same move as editable Smooth keyframes. Keyframes are added one at a time where the
    /// converted move strays furthest from the original, until it's within `tolerance` of the
    /// move's size or has `maxKeys` (so a preset stays easy to edit).
    func asKeyframes(tolerance: Float = 0.05, maxKeys: Int = 8) -> CameraShot {
        let n = 60
        let fractions = (0...n).map { Double($0) / Double(n) }
        let original = fractions.map { pose(at: start + $0 * duration) }
        // One scale for every channel: degrees, and zoom as if 0.1x were 3 degrees.
        func v(_ p: (yaw: Float, pitch: Float, zoom: Float)) -> [Float] { [p.yaw, p.pitch, (p.zoom - 1) * 30] }
        let size = max(1, original.map { v($0).map(abs).max() ?? 0 }.max() ?? 1)

        var picked = [0, n]
        var shot = self
        shot.kind = .keyframes
        shot.hold = false
        func build() {
            shot.keys = picked.sorted().map { i in
                let p = original[i]
                var k = CameraKeyframe(at: fractions[i])
                k.yaw = (p.yaw * 10).rounded() / 10
                k.pitch = (p.pitch * 10).rounded() / 10
                k.zoom = (p.zoom * 100).rounded() / 100
                k.easing = .smooth
                return k
            }
        }
        build()
        while picked.count < maxKeys {
            var worst: Float = 0, at = -1
            for (i, f) in fractions.enumerated() where !picked.contains(i) {
                let a = v(original[i]), b = v(shot.pose(at: start + f * duration))
                let gap = zip(a, b).map { abs($0 - $1) }.max() ?? 0
                if gap > worst { worst = gap; at = i }
            }
            guard at >= 0, worst / size > tolerance else { break }
            picked.append(at)
            build()
        }
        return shot
    }
}

public extension CameraShot {
    /// The move after an edit to the footage under it, `map` taking a video time to where that
    /// moment now plays: its start and end follow their footage, and so does each of a custom
    /// move's keyframes, rather than stretching with the move (a freeze near the end would slide
    /// every framing after a cut past it). Keyframes brought onto one time (their footage cut)
    /// keep the last framing there. A move squeezed under 0.8 s keeps its length.
    func rippled(_ map: (Double) -> Double) -> CameraShot {
        var out = self
        let a = max(0, map(start)), b = map(start + duration)
        out.start = a
        out.duration = b - a > 0.8 ? b - a : duration
        guard kind == .keyframes, !keys.isEmpty, b - a > 0.8 else { return out }
        var moved: [CameraKeyframe] = []
        for k in keys {
            var k = k
            k.at = min(1, max(0, (map(start + k.at * duration) - a) / out.duration))
            if let last = moved.last, k.at - last.at < 1e-5 { moved[moved.count - 1] = k } else { moved.append(k) }
        }
        moved.sort { $0.at < $1.at }
        out.keys = moved
        return out
    }
}
