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

/// One of the values a keyframe can set. A keyframe sets all of them (a whole pose) or only
/// some, and a value it leaves alone passes through it between the keyframes that do set it.
public enum CameraChannel: Int, CaseIterable, Sendable, Codable, Identifiable {
    // The engine's order: a keyframe's `keyed` has a bit for each.
    case yaw, pitch, roll, zoom, panX, panY, lens, focus, blur

    public var id: Int { rawValue }
    public var bit: UInt16 { 1 << UInt16(rawValue) }
    public static let all: UInt16 = 0x1FF

    public var keyPath: WritableKeyPath<CameraKeyframe, Float> {
        switch self {
        case .yaw: return \.yaw
        case .pitch: return \.pitch
        case .roll: return \.roll
        case .zoom: return \.zoom
        case .panX: return \.panX
        case .panY: return \.panY
        case .lens: return \.lens
        case .focus: return \.focus
        case .blur: return \.blur
        }
    }

    /// The value at rest.
    public var rest: Float { self == .zoom ? 1 : self == .lens ? 50 : 0 }
    /// A device move reads the same values as the device's pose; it has no focus or blur.
    public static let device: [CameraChannel] = [.yaw, .pitch, .roll, .zoom, .panX, .panY, .lens]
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
    /// Which values this keyframe sets (a `CameraChannel.bit` each): all of them unless it was
    /// made for some values only. The others still hold what they pass through here as.
    public var keyed: UInt16 = CameraChannel.all

    public init(at: Double) { self.at = at }

    public func sets(_ c: CameraChannel) -> Bool { keyed & c.bit != 0 }
    public var isWhole: Bool { keyed & CameraChannel.all == CameraChannel.all }

    enum CodingKeys: String, CodingKey { case id, at, yaw, pitch, roll, zoom, panX, panY, lens, focus, blur, easing, curve, keyed }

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
        keyed = try c.decodeIfPresent(UInt16.self, forKey: .keyed) ?? CameraChannel.all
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
    /// Custom move: seconds for the way back after the last keyframe, when it differs from the
    /// way in (nil: `blend` both ways).
    public var blendOut: Double? = nil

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

    enum CodingKeys: String, CodingKey { case id, kind, target, deviceTrack, start, duration, amount, rect, keys, hold, blend, blendOut }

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
        // The file may be someone else's (a template they sent): times within a day, a whole rect.
        start = min(max(try c.decode(Double.self, forKey: .start), -86_400), 86_400)
        duration = min(max(try c.decodeIfPresent(Double.self, forKey: .duration) ?? 3, 0), 86_400)
        amount = try c.decodeIfPresent(Float.self, forKey: .amount) ?? 0.5
        if let r = try c.decodeIfPresent([Float].self, forKey: .rect), r.count == 4 { rect = r }
        keys = try c.decodeIfPresent([CameraKeyframe].self, forKey: .keys) ?? []
        hold = try c.decodeIfPresent(Bool.self, forKey: .hold) ?? false
        blend = min(max(try c.decodeIfPresent(Double.self, forKey: .blend) ?? 0.8, 0), 86_400)
        blendOut = try c.decodeIfPresent(Double.self, forKey: .blendOut).map { min(max($0, 0), 86_400) }
    }

    public var move: CameraMove {
        CameraMove(kind: kind, start: start, end: start + duration, amount: amount,
                   x: rect[0], y: rect[1], w: rect[2], h: rect[3],
                   keys: keys.sorted { $0.at < $1.at }.map { k in
                       let c = k.curve.count == 4 ? k.curve : [0.42, 0, 0.58, 1]
                       return CameraKey(t: start + k.at * duration, yawDeg: k.yaw, pitchDeg: k.pitch, rollDeg: k.roll,
                                        zoom: k.zoom, panX: k.panX, panY: k.panY, lensMm: k.lens,
                                        focus: k.focus, blur: k.blur, ease: k.easing.ffi,
                                        x1: c[0], y1: c[1], x2: c[2], y2: c[3], mask: k.keyed)
                   },
                   hold: hold, blend: blend, blendOut: blendOut)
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
        keys.append(newKey(at: local))
        return keys.count - 1
    }

    /// A keyframe for `local` holding the pose the move has there, easing on as the one before it does.
    private func newKey(at local: Double) -> CameraKeyframe {
        var key = keys.isEmpty ? CameraKeyframe(at: local) : framing(at: local)
        if let before = keys.filter({ $0.at <= local }).max(by: { $0.at < $1.at }) {
            key.easing = before.easing
            key.curve = before.curve
        }
        return key
    }

    /// The whole pose the keyframes give at `local` (0...1 through the move; outside the first and
    /// last keyframe, theirs), as a keyframe there.
    func framing(at local: Double) -> CameraKeyframe {
        var key = CameraKeyframe(at: local)
        guard kind == .keyframes, let lo = keys.map(\.at).min(), let hi = keys.map(\.at).max() else { return key }
        var probe = self
        probe.blend = 0
        probe.hold = true
        let v = sampleCameraMove(mv: probe.move, t: start + min(max(local, lo), hi) * duration)
        guard v.count >= 9 else { return key }
        key.yaw = v[0]; key.pitch = v[1]; key.zoom = v[2]; key.panX = v[3]; key.panY = v[4]
        key.lens = v[5]; key.roll = v[6]; key.focus = v[7]; key.blur = v[8]
        return key
    }

    /// The index of the keyframe within `snap` of `local`, if there is one.
    func keyIndex(at local: Double, snap: Double) -> Int? {
        guard let i = keys.indices.min(by: { abs(keys[$0].at - local) < abs(keys[$1].at - local) }),
              abs(keys[i].at - local) <= snap else { return nil }
        return i
    }

    /// Whether a keyframe at `local` sets `channel`.
    func isKeyed(_ channel: CameraChannel, at local: Double, snap: Double) -> Bool {
        keyIndex(at: local, snap: snap).map { keys[$0].sets(channel) } ?? false
    }

    /// Whether `channel` changes over the move (some keyframe sets it away from the others).
    func isAnimated(_ channel: CameraChannel) -> Bool {
        let values = keys.filter { $0.sets(channel) }.map { $0[keyPath: channel.keyPath] }
        guard let first = values.first else { return false }
        return values.contains { abs($0 - first) > 1e-4 }
    }

    /// Sets one value at `local`, keying it there: on the keyframe within `snap`, or on a new one
    /// that sets only this value, so the others keep travelling past it. Returns its index.
    @discardableResult
    mutating func set(_ channel: CameraChannel, to value: Float, at local: Double, snap: Double) -> Int {
        let i = touchKey(at: local, snap: snap)
        keys[i][keyPath: channel.keyPath] = value
        keys[i].keyed |= channel.bit
        let id = keys[i].id
        settle()
        return keys.firstIndex { $0.id == id } ?? i
    }

    /// The keyframe within `snap` of `local`, or a new one there that sets nothing yet (it holds
    /// the pose the move has there): set values on it and mark them in `keyed`. Returns its index.
    mutating func touchKey(at local: Double, snap: Double) -> Int {
        if let found = keyIndex(at: local, snap: snap) { return found }
        var key = newKey(at: local)
        key.keyed = 0
        keys.append(key)
        return keys.count - 1
    }

    /// Keys every value at `local`, as the pose the move has there. Returns the keyframe's index.
    @discardableResult
    mutating func keyAll(at local: Double, snap: Double) -> Int {
        guard let i = keyIndex(at: local, snap: snap) else { return keyframe(at: local, snap: 0) }
        settle()
        keys[i].keyed = CameraChannel.all
        return i
    }

    /// Stops the keyframe at `local` setting `channel`; a keyframe left setting nothing goes
    /// (unless the move would have fewer than two). False if there was nothing to remove.
    @discardableResult
    mutating func unkey(_ channel: CameraChannel, at local: Double, snap: Double) -> Bool {
        guard let i = keyIndex(at: local, snap: snap), keys[i].sets(channel) else { return false }
        // The value has to be set somewhere, or it would fall back to rest.
        guard keys.contains(where: { $0.id != keys[i].id && $0.sets(channel) }) else { return false }
        if keys[i].keyed & CameraChannel.all == channel.bit {
            guard keys.count > 2 else { return false }
            keys.remove(at: i)
        } else {
            keys[i].keyed &= ~channel.bit
        }
        settle()
        return true
    }

    /// Removes a keyframe. A value only it set stays as it was: the nearest keyframe left takes
    /// it over, rather than the value dropping back to rest.
    mutating func removeKey(_ id: UUID) {
        guard let i = keys.firstIndex(where: { $0.id == id }) else { return }
        settle()
        let gone = keys.remove(at: i)
        for c in CameraChannel.allCases where gone.sets(c) && !keys.contains(where: { $0.sets(c) }) {
            guard let j = keys.indices.min(by: { abs(keys[$0].at - gone.at) < abs(keys[$1].at - gone.at) }) else { break }
            keys[j][keyPath: c.keyPath] = gone[keyPath: c.keyPath]
            keys[j].keyed |= c.bit
        }
        settle()
    }

    /// Moves some of a keyframe's values (`mask`) to another time, leaving the rest where they
    /// are: the keyframe itself moves if those are all it sets, else they split off into a new
    /// one. Returns the keyframe that holds them now.
    mutating func moveChannels(_ mask: UInt16, ofKey id: UUID, to at: Double) -> UUID {
        guard let i = keys.firstIndex(where: { $0.id == id }) else { return id }
        let moving = keys[i].keyed & mask
        guard moving != 0 else { return id }
        let at = min(1, max(0, at))
        if keys[i].keyed & ~mask & CameraChannel.all == 0 {
            keys[i].at = at
            settle()
            return id
        }
        var split = keys[i]
        split.id = UUID()
        split.at = at
        split.keyed = moving
        keys[i].keyed &= ~moving
        keys.append(split)
        settle()
        return split.id
    }

    /// A keyframe dropped on another's time joins it, where the two set different values.
    mutating func mergeKey(_ id: UUID, snap: Double) -> UUID {
        guard let i = keys.firstIndex(where: { $0.id == id }),
              let j = keys.indices.filter({ $0 != i && abs(keys[$0].at - keys[i].at) <= snap && keys[$0].keyed & keys[i].keyed == 0 })
                  .min(by: { abs(keys[$0].at - keys[i].at) < abs(keys[$1].at - keys[i].at) }) else { return id }
        let into = keys[j].id
        for c in CameraChannel.allCases where keys[i].sets(c) {
            keys[j][keyPath: c.keyPath] = keys[i][keyPath: c.keyPath]
            keys[j].keyed |= c.bit
        }
        keys.remove(at: i)
        settle()
        return into
    }

    /// Stops a keyframe setting the values in `mask`. A value nothing else sets stays keyed
    /// (it would fall back to rest), and a keyframe left setting nothing goes, unless the move
    /// would have fewer than two. False if nothing changed.
    @discardableResult
    mutating func clear(_ mask: UInt16, ofKey id: UUID) -> Bool {
        guard let i = keys.firstIndex(where: { $0.id == id }) else { return false }
        settle()
        var bits = keys[i].keyed & mask
        for c in CameraChannel.allCases where bits & c.bit != 0 && !keys.contains(where: { $0.id != id && $0.sets(c) }) {
            bits &= ~c.bit
        }
        guard bits != 0 else { return false }
        if keys[i].keyed & ~bits & CameraChannel.all == 0 {
            guard keys.count > 2 else { return false }
            keys.remove(at: i)
        } else {
            keys[i].keyed &= ~bits
        }
        settle()
        return true
    }

    /// Keeps what keyframes hold for the values they don't set true to the move: the value each
    /// passes through there as. Call after an edit that changes a value or a keyframe's time.
    mutating func settle() {
        guard keys.contains(where: { !$0.isWhole }) else { return }
        let poses = keys.map { $0.isWhole ? $0 : framing(at: $0.at) }
        for i in keys.indices where !keys[i].isWhole {
            for c in CameraChannel.allCases where !keys[i].sets(c) {
                keys[i][keyPath: c.keyPath] = poses[i][keyPath: c.keyPath]
            }
        }
    }

    /// The times (0...1) of the keyframes before and after `local`, for stepping between them.
    func neighbours(of local: Double, snap: Double) -> (before: Double?, after: Double?) {
        let times = keys.map(\.at).sorted()
        return (times.last { $0 < local - snap }, times.first { $0 > local + snap })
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
