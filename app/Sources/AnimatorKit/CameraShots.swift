import AnimatorBindings
import Foundation

/// A camera move placed on the timeline (output seconds, from the trim start).
public struct CameraShot: Identifiable, Equatable, Sendable, Codable {
    public var id = UUID()
    public var kind: CameraMoveKind
    public var start: Double
    public var duration: Double = 3
    public var amount: Float = 0.5
    /// ZoomToArea: the framed rectangle of the screen (0..1, y down).
    public var rect: [Float] = [0.25, 0.3, 0.5, 0.3]

    public init(kind: CameraMoveKind, start: Double, duration: Double = 3) {
        self.kind = kind
        self.start = start
        self.duration = duration
    }

    public var move: CameraMove {
        CameraMove(kind: kind, start: start, end: start + duration, amount: amount,
                   x: rect[0], y: rect[1], w: rect[2], h: rect[3])
    }
}

public extension CameraMoveKind {
    static let choices: [(name: String, kind: CameraMoveKind, symbol: String, cli: String)] = [
        ("Zoom to Area", .zoomToArea, "plus.viewfinder", "zoom"),
        ("Orbit", .orbit, "rotate.3d", "orbit"),
        ("Push In", .pushIn, "arrow.down.right.and.arrow.up.left", "push-in"),
        ("Pull Back", .pullBack, "arrow.up.left.and.arrow.down.right", "pull-back"),
        ("Sweep", .sweep, "arrow.down.to.line", "sweep"),
    ]

    var title: String { Self.choices.first { $0.kind == self }?.name ?? "Move" }
    var symbol: String { Self.choices.first { $0.kind == self }?.symbol ?? "video" }
}
