import AnimatorBindings
import Foundation

/// How a camera keyframe eases into the next one.
public enum CameraEasing: String, CaseIterable, Sendable, Codable {
    case linear, ease, easeIn, easeOut, easeInOut, spring, custom

    public var title: String {
        switch self {
        case .linear: return "Linear"
        case .ease: return "Ease"
        case .easeIn: return "Ease In"
        case .easeOut: return "Ease Out"
        case .easeInOut: return "Ease In-Out"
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
        case .spring, .custom: return nil
        }
    }

    var ffi: CameraEase {
        switch self {
        case .linear: return .linear
        case .ease: return .ease
        case .easeIn: return .easeIn
        case .easeOut: return .easeOut
        case .easeInOut: return .easeInOut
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
    /// Easing into the next keyframe; `curve` is used when it's `.custom`.
    public var easing: CameraEasing = .easeInOut
    public var curve: [Float] = [0.42, 0, 0.58, 1]

    public init(at: Double) { self.at = at }

    /// The same pose part way to `other` (for a keyframe added between two).
    public func blended(to other: CameraKeyframe, _ e: Float) -> CameraKeyframe {
        var k = self
        func l(_ a: Float, _ b: Float) -> Float { a + (b - a) * e }
        k.yaw = l(yaw, other.yaw); k.pitch = l(pitch, other.pitch); k.roll = l(roll, other.roll)
        k.zoom = exp(l(log(max(zoom, 0.05)), log(max(other.zoom, 0.05))))
        k.panX = l(panX, other.panX); k.panY = l(panY, other.panY)
        return k
    }
}

/// A camera move placed on the timeline (output seconds, from the trim start).
public struct CameraShot: Identifiable, Equatable, Sendable, Codable {
    public var id = UUID()
    public var kind: CameraMoveKind
    public var start: Double
    public var duration: Double = 3
    public var amount: Float = 0.5
    /// ZoomToArea: the framed rectangle of the screen (0..1, y down).
    public var rect: [Float] = [0.25, 0.3, 0.5, 0.3]
    /// Custom move: its keyframes (kept in time order).
    public var keys: [CameraKeyframe] = []
    /// Custom move: stay on the last keyframe's framing until the next custom move.
    public var hold = false

    public init(kind: CameraMoveKind, start: Double, duration: Double = 3) {
        self.kind = kind
        self.start = start
        self.duration = duration
        if kind == .keyframes {
            // A starting point: from the resting view, round to the right and a little closer.
            var end = CameraKeyframe(at: 1)
            end.yaw = 18
            end.zoom = 1.3
            keys = [CameraKeyframe(at: 0), end]
        }
    }

    enum CodingKeys: String, CodingKey { case id, kind, start, duration, amount, rect, keys, hold }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        kind = try c.decode(CameraMoveKind.self, forKey: .kind)
        start = try c.decode(Double.self, forKey: .start)
        duration = try c.decodeIfPresent(Double.self, forKey: .duration) ?? 3
        amount = try c.decodeIfPresent(Float.self, forKey: .amount) ?? 0.5
        rect = try c.decodeIfPresent([Float].self, forKey: .rect) ?? [0.25, 0.3, 0.5, 0.3]
        keys = try c.decodeIfPresent([CameraKeyframe].self, forKey: .keys) ?? []
        hold = try c.decodeIfPresent(Bool.self, forKey: .hold) ?? false
    }

    public var move: CameraMove {
        CameraMove(kind: kind, start: start, end: start + duration, amount: amount,
                   x: rect[0], y: rect[1], w: rect[2], h: rect[3],
                   keys: keys.sorted { $0.at < $1.at }.map { k in
                       let c = k.curve.count == 4 ? k.curve : [0.42, 0, 0.58, 1]
                       return CameraKey(t: start + k.at * duration, yawDeg: k.yaw, pitchDeg: k.pitch, rollDeg: k.roll,
                                        zoom: k.zoom, panX: k.panX, panY: k.panY, ease: k.easing.ffi,
                                        x1: c[0], y1: c[1], x2: c[2], y2: c[3])
                   },
                   hold: hold)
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
