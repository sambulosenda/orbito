import Foundation

/// How much room a device takes up beside others. Lengths are in the device's own heights: the
/// engine draws every device's outline 1 high, a phone and a 27-inch display alike, which is why
/// its real height (`mm`) is here too.
public struct DeviceFootprint: Equatable, Sendable {
    /// Across the outline, and across the screen in it.
    public var width: Float
    public var screenWidth: Float
    /// Its top and what it stands on, up from the middle of the screen.
    public var top: Float
    public var bottom: Float
    /// How far a laptop's base comes out toward the viewer (0: it has none).
    public var reach: Float = 0
    /// The outline's real height.
    public var mm: Float
    /// Stands by itself (a laptop, a display), so it's never tipped over sideways.
    public var stands = false
    /// An upright phone: on a desk it's held up on a charging stand.
    public var docks = false

    public init(width: Float, screenWidth: Float, top: Float = 0.5, bottom: Float = -0.5, reach: Float = 0, mm: Float, stands: Bool = false, docks: Bool = false) {
        self.width = width
        self.screenWidth = screenWidth
        self.top = top
        self.bottom = bottom
        self.reach = reach
        self.mm = mm
        self.stands = stands
        self.docks = docks
    }

    /// A device's room, from what the engine draws for it. `aspect`: its screen's width over its
    /// height (nil: the device's own).
    public init(size: DeviceSize, aspect: Float? = nil, flat: Bool = false, screenOnly: Bool = false, duoPose: DuoPose = .open) {
        /// A plain outline with the same border all round (`border`: both sides', of its height),
        /// `long` millimetres on its longer side.
        func slab(_ a: Float, border: Float, long: Float, docks: Bool = false) -> DeviceFootprint {
            let screen = a * (1 - border)
            let width = screen + border
            return DeviceFootprint(width: width, screenWidth: screen, mm: a > 1 ? long / width : long, docks: docks && a < 0.85)
        }
        let given = aspect.map { min(max($0, 0.2), 5) }
        if size.isLaptop {
            let a = given ?? 1.547
            let mm: Float = [.laptop16, .laptop16Oled].contains(size) ? 239.4 : 212
            if screenOnly { self.init(width: a, screenWidth: a, mm: mm); return }
            let (width, screen) = (a * 0.956 + 0.044, a * 0.956)
            self = flat ? DeviceFootprint(width: width, screenWidth: screen, mm: mm)
                : DeviceFootprint(width: width, screenWidth: screen, bottom: -0.602, reach: 1.043, mm: mm, stands: true)
        } else if size.isMonitor {
            let a = given ?? 16.0 / 9
            // Millimetres: the whole of it with its stand, the screen, the border, the panel's top
            // above the middle of the screen.
            let (whole, screen, border, top): (Float, Float, Float, Float) = switch size {
            case .monitorXdr: (531, 335.4, 13.3, 181)
            case .imac: (461, 292.7, 13, 159.35)
            default: (478, 336, 13, 181)
            }
            if screenOnly { self.init(width: a, screenWidth: a, mm: screen); return }
            self = flat ? slab(a, border: 2 * border / (screen + 2 * border), long: (a * screen) + 2 * border)
                : DeviceFootprint(width: (a * screen + 2 * border) / whole, screenWidth: a * screen / whole,
                                  top: top / whole, bottom: top / whole - 1, mm: whole, stands: true)
        } else if screenOnly {
            let a = given ?? 0.46
            // A Mac app's window beside a phone: about a laptop's screen.
            self.init(width: a, screenWidth: a, mm: a >= 1.45 && a <= 1.95 ? 200 : a > 1 ? 150 / a : 150)
        } else if size == .duo {
            let narrow = duoPose == .closed
            self.init(width: narrow ? 0.699 : 1.397, screenWidth: narrow ? 0.648 : 1.346, mm: 117.8)
        } else if size.isWatch {
            // The outline is the whole watch's, its band included (flat: the case alone).
            let ultra = size != .watch
            let border: Float = flat ? 0.07 : ultra ? 0.123 : 0.091
            let case_: Float = flat ? 1 : 0.7
            let screen = (given ?? 0.82) * (case_ - border)
            self.init(width: screen + border, screenWidth: screen, mm: (ultra ? 49 : 46) / case_)
        } else {
            let a = given ?? 0.46
            // As the engine's `is_tablet`: anything squarer than 1.7 to 1.
            if max(a, 1 / a) < 1.7 {
                let long: Float = min(a, 1 / a) >= 0.73 ? 281.6 : 249.7
                self = slab(a, border: 0.05, long: long)
                return
            }
            let long: Float = switch size {
            case .proMax: 163.4
            case .iphone17: 149.6
            case .air: 156.2
            case .android: 152.8
            case .pixelXl: 162.8
            case .galaxy: 163.6
            default: 150
            }
            self = slab(a, border: flat ? 0.042 : 0.0355, long: long, docks: !flat)
        }
    }
}

/// Where a device stands in a group: in the first device's heights (x right, y down, z toward the
/// viewer), its size against the first's own, and its turn in degrees.
public struct DeviceSpot: Equatable, Sendable {
    public var x: Float = 0
    public var y: Float = 0
    public var z: Float = 0
    public var scale: Float = 1
    public var yaw: Float = 0
    public var roll: Float = 0

    public init(x: Float = 0, y: Float = 0, z: Float = 0, scale: Float = 1, yaw: Float = 0, roll: Float = 0) {
        (self.x, self.y, self.z, self.scale, self.yaw, self.roll) = (x, y, z, scale, yaw, roll)
    }
}

/// Puts devices of different sizes together so they read as real things side by side: each at
/// about its real size against the others, on the same ground, no screen behind another device,
/// and the whole group inside the frame. It works on what the camera sees (a near phone looks
/// larger, a turned laptop's base swings out), as the engine frames the first device alone.
public struct DeviceArranger: Sendable {
    public let devices: [DeviceFootprint]
    /// The frame's width over its height.
    public let frame: Float
    private let distance: Float
    private let slope: Float
    private let eye: Float

    /// The share of the frame a group fills, across and down.
    private static let room: (Float, Float) = (0.86, 0.82)

    /// `fill`: the style's device scale, which sets how far back the camera stands.
    public init(devices: [DeviceFootprint], frame: Float, fill: Float) {
        self.devices = devices
        self.frame = max(0.2, frame)
        // As the engine's `size_framing_for`, in heights rather than its half heights.
        let tan15: Float = 0.267949
        let fill = min(max(fill, 0.3), 2.2)
        let lead = devices.first ?? DeviceFootprint(width: 0.48, screenWidth: 0.45, mm: 150)
        let across = lead.width / 2 / (fill * 0.8) / (tan15 * self.frame)
        if lead.reach > 0 {
            let lens: Float = 1.7
            let near = lead.reach / lens
            let d = max(((lead.top - lead.bottom) / (fill * 0.88 * tan15) + near) / 2, across)
            eye = ((d - near) * lead.top + lead.bottom * d) / (2 * d - near)
            distance = d * lens
            slope = tan15 / lens
        } else {
            distance = max((lead.top - lead.bottom) / 2 / fill / tan15, across)
            slope = tan15
            eye = (lead.top + lead.bottom) / 2
        }
    }

    /// Where a point is in the frame: -1...1 across and up.
    private func seen(_ x: Float, _ y: Float, _ z: Float) -> (Float, Float) {
        let d = max(0.2, distance - z) * slope
        return (x / (d * frame), (y - eye) / d)
    }

    /// What a device covers of the frame there: all of it, or its screen alone. `upTo`: only what
    /// of a laptop's base is no nearer than that, which is what a phone standing that far out is
    /// beside (the base's front corners look wider, but they're below it in the picture).
    public func box(_ i: Int, _ s: DeviceSpot, screen: Bool = false, upTo: Float = .infinity) -> (left: Float, right: Float, bottom: Float, top: Float) {
        let d = devices[i]
        let half = (screen ? d.screenWidth : d.width) / 2
        var corners: [(Float, Float, Float)] = [(-half, d.top, 0), (half, d.top, 0), (-half, d.reach > 0 ? -0.5 : d.bottom, 0), (half, d.reach > 0 ? -0.5 : d.bottom, 0)]
        let (yaw, roll) = (s.yaw * .pi / 180, -s.roll * .pi / 180)
        if d.reach > 0, !screen {
            for x in [-half, half] {
                let reach = min(max(((upTo - s.z) / s.scale + x * sin(yaw)) / cos(yaw), 0), d.reach)
                corners += [(x, d.bottom, 0), (x, d.bottom, reach)]
            }
        }
        var out: (left: Float, right: Float, bottom: Float, top: Float) = (.infinity, -.infinity, .infinity, -.infinity)
        for c in corners {
            let (x, y) = (c.0 * cos(roll) - c.1 * sin(roll), c.0 * sin(roll) + c.1 * cos(roll))
            let p = seen(s.x + s.scale * (x * cos(yaw) + c.2 * sin(yaw)), -s.y + s.scale * y,
                         s.z + s.scale * (c.2 * cos(yaw) - x * sin(yaw)))
            out = (min(out.left, p.0), max(out.right, p.0), min(out.bottom, p.1), max(out.top, p.1))
        }
        return out
    }

    /// Moves device `i` across until its near edge (or its screen's) is `gap` (of half the frame)
    /// from `edge`.
    private func slide(_ i: Int, _ spots: inout [DeviceSpot], rightOf edge: Float, gap: Float, screen: Bool = false, upTo: Float = .infinity) {
        for _ in 0..<4 { spots[i].x += (edge + gap - box(i, spots[i], screen: screen, upTo: upTo).left) * depth(spots[i]) }
    }

    private func slide(_ i: Int, _ spots: inout [DeviceSpot], leftOf edge: Float, gap: Float) {
        for _ in 0..<4 { spots[i].x += (edge - gap - box(i, spots[i]).right) * depth(spots[i]) }
    }

    /// Heights across to one half-frame, at a device's distance.
    private func depth(_ s: DeviceSpot) -> Float { max(0.2, distance - s.z) * slope * frame }

    /// Where a group starts from: its size, and where its ground's middle is.
    private struct Start {
        var size: Float = 1
        var x: Float = 0
        var y: Float = 0
    }

    /// Lays the group out over and over until what's seen of it is centred and fills its room.
    /// (Laid out once and then moved, a near phone would shift more than the laptop behind it,
    /// and end up over its screen.)
    private func fitted(_ lay: (Start) -> [DeviceSpot]) -> [DeviceSpot] {
        var start = Start()
        var out = lay(start)
        for _ in 0..<24 {
            let boxes = out.indices.map { box($0, out[$0]) }
            let (l, r) = (boxes.map(\.left).min()!, boxes.map(\.right).max()!)
            let (b, t) = (boxes.map(\.bottom).min()!, boxes.map(\.top).max()!)
            start.size *= min(2 * Self.room.0 / max(r - l, 1e-3), 2 * Self.room.1 / max(t - b, 1e-3))
            start.x -= (l + r) / 2 * distance * slope * frame
            start.y += (b + t) / 2 * distance * slope
            out = lay(start)
        }
        return out
    }

    /// Each device's size against the first: its real one, softened, so a phone beside a 27-inch
    /// display is plainly the smaller but still readable.
    private func sizes(softened: Float = 0.75) -> [Float] {
        devices.map { pow($0.mm / max(devices[0].mm, 1), softened) }
    }

    /// A size as the engine draws it, which keeps every device between these.
    private static func drawn(_ scale: Float) -> Float { min(max(scale, 0.2), 3) }

    /// Upright on one ground, facing front.
    private func standing(_ start: Start) -> [DeviceSpot] {
        let scales = sizes()
        return devices.indices.map { i in
            var s = DeviceSpot()
            s.x = start.x
            s.scale = Self.drawn(scales[i] * start.size)
            s.y = start.y + devices[i].bottom * s.scale
            return s
        }
    }

    /// A laptop's base reaches out in front of its screen: what stands beside it stands beside
    /// the deck, not back in line with the lid.
    private func besideTheDeck(_ spots: inout [DeviceSpot], share: Float) {
        let deck = spots.indices.map { devices[$0].reach * spots[$0].scale }.max() ?? 0
        for i in spots.indices where devices[i].reach == 0 { spots[i].z = deck * share }
    }

    private var mixed: Bool {
        guard let small = devices.map(\.mm).min(), let large = devices.map(\.mm).max() else { return false }
        return large > small * 1.25 || devices.contains(where: \.stands)
    }

    /// A tall frame has no room for a laptop with a phone beside it: the wide ones go above, the
    /// others under them.
    private var stacks: Bool { frame < 1 && devices.contains { $0.width > 1 } }

    /// Side by side, `turn` degrees inward at the ends (0: all facing front).
    public func row(turn: Float) -> [DeviceSpot] {
        if stacks { return stack(turn: turn) }
        return fitted { row($0, turn: turn) }
    }

    private func row(_ start: Start, turn: Float) -> [DeviceSpot] {
        var spots = standing(start)
        besideTheDeck(&spots, share: 0.4)
        let last = Float(max(1, devices.count - 1))
        for i in spots.indices {
            spots[i].yaw = turn * (1 - 2 * Float(i) / last) * (devices[i].stands ? 0.6 : 1)
            guard i > 0 else { continue }
            // (Two laptops stand clear of each other's whole bases.)
            let far = [i - 1, i].filter { devices[$0].reach == 0 }.map { spots[$0].z }.max() ?? .infinity
            let byDeck = far < .infinity && (devices[i - 1].reach > 0 || devices[i].reach > 0)
            slide(i, &spots, rightOf: box(i - 1, spots[i - 1], upTo: far).right, gap: byDeck ? 0.05 : 0.03, upTo: far)
        }
        return spots
    }

    /// The first device large, the others by its right side: in front of it where they're smaller
    /// (a phone by a laptop's front corner), behind it where they're larger. Their edges may
    /// cross its body, never its screen.
    public func hero() -> [DeviceSpot] {
        stacks ? stack(turn: 10) : fitted(hero)
    }

    private func hero(_ start: Start) -> [DeviceSpot] {
        var spots = standing(start)
        spots[0].yaw = devices[0].stands ? 8 : 12
        for i in spots.indices.dropFirst() {
            spots[i].yaw = devices[i].stands ? -8 : -16
            if devices[i].mm < devices[0].mm * 0.8 {
                spots[i].z = devices[0].reach * spots[0].scale + 0.12 * start.size
            } else {
                spots[i].z = -devices[i].reach * spots[i].scale - 0.16 * Float(i) * start.size
                if devices[i].mm <= devices[0].mm * 1.25 {
                    spots[i].scale = Self.drawn(spots[i].scale * 0.88)
                    spots[i].y = start.y + devices[i].bottom * spots[i].scale
                }
            }
            let before = box(i - 1, spots[i - 1])
            if i > 1 {
                slide(i, &spots, rightOf: before.right, gap: 0.03)
            } else if spots[i].z > 0 {
                slide(i, &spots, rightOf: box(0, spots[0], screen: true).right, gap: 0.012)
            } else {
                // Behind: a laptop's or a display's own screen starts where the first device ends.
                slide(i, &spots, rightOf: before.right, gap: devices[i].stands ? 0.012 : 0.03, screen: devices[i].stands)
            }
        }
        return spots
    }

    /// Spread from the largest in the middle, the others leaning out on either side.
    public func fan() -> [DeviceSpot] {
        stacks ? stack(turn: 12) : fitted(fan)
    }

    private func fan(_ start: Start) -> [DeviceSpot] {
        var spots = standing(start)
        guard mixed else {
            let middle = Float(devices.count - 1) / 2
            for i in spots.indices {
                let d = Float(i) - middle
                spots[i].yaw = -d * 14
                spots[i].roll = d * 7
                spots[i].z = -abs(d) * 0.14 * start.size
                spots[i].y += abs(d) * 0.04 * start.size
                if i > 0 { slide(i, &spots, rightOf: box(i - 1, spots[i - 1]).right, gap: -0.02) }
            }
            return spots
        }
        let centre = devices.indices.max { devices[$0].mm < devices[$1].mm } ?? 0
        let screen = box(centre, spots[centre], screen: true)
        var (left, right) = (screen.left, screen.right)
        for (n, i) in devices.indices.filter({ $0 != centre }).enumerated() {
            // A first device beside a larger one keeps its place on the left.
            let onRight = centre == 0 ? n % 2 == 0 : n % 2 == 1
            let side: Float = onRight ? 1 : -1
            spots[i].z = devices[centre].reach * spots[centre].scale + 0.12 * start.size
            spots[i].yaw = -side * (devices[i].stands ? 8 : 14)
            spots[i].roll = devices[i].stands ? 0 : side * 6
            if onRight {
                slide(i, &spots, rightOf: right, gap: 0.012)
                right = box(i, spots[i]).right
            } else {
                slide(i, &spots, leftOf: left, gap: 0.012)
                left = box(i, spots[i]).left
            }
        }
        return spots
    }

    /// For a tall frame: the wide devices one above the other, the rest in a row under them,
    /// larger than life: across a tall frame a phone at its real size beside a laptop is tiny.
    private func stack(turn: Float) -> [DeviceSpot] {
        fitted { stack($0, turn: turn) }
    }

    private func stack(_ start: Start, turn: Float) -> [DeviceSpot] {
        var spots = devices.map { _ in DeviceSpot() }
        let wide = devices.indices.filter { devices[$0].width > 1 }
        let narrow = devices.indices.filter { devices[$0].width <= 1 }
        // The row under them no wider than they are.
        let large = min(1.45, 1.35 / max(0.1, narrow.map { devices[$0].width + 0.06 }.reduce(0, +)))
        let scales = sizes(softened: 0.1).enumerated().map { Self.drawn($1 * start.size * (narrow.contains($0) ? large : 1)) }
        for i in spots.indices { (spots[i].x, spots[i].scale) = (start.x, scales[i]) }
        var floor = start.y
        for i in wide {
            spots[i].yaw = turn * 0.6
            spots[i].y = floor + devices[i].top * scales[i]
            floor = spots[i].y - devices[i].bottom * scales[i] + 0.12 * start.size
        }
        for (n, i) in narrow.enumerated() {
            spots[i].yaw = narrow.count > 1 ? turn * (1 - 2 * Float(n) / Float(narrow.count - 1)) : -turn
            spots[i].y = floor + devices[i].top * scales[i]
            if n > 0 { slide(i, &spots, rightOf: box(narrow[n - 1], spots[narrow[n - 1]]).right, gap: 0.05) }
        }
        // The row under the wide ones' middle.
        if let first = narrow.first, let last = narrow.last {
            let shift = (spots[first].x + spots[last].x) / 2 - start.x
            for i in narrow { spots[i].x -= shift }
        }
        return spots
    }

    // MARK: On a desk

    /// How far a charging stand holds a phone off the desk, against the phone's own height.
    private static let dock: Float = 0.14
    /// The most a device fills of the frame on a desk, so the room shows round it.
    private static let deskFill: Float = 0.72

    /// On a desk, which is built around the first device: that one keeps its own size and stands
    /// where the desk has it (only moved sideways), the others on the desk at its right. Also how
    /// large the first device may be for all of them to show (the style's device scale).
    public func desk() -> (spots: [DeviceSpot], fill: Float) {
        var fill = Self.deskFill
        var out = [DeviceSpot]()
        for _ in 0..<12 {
            let a = DeviceArranger(devices: devices, frame: frame, fill: fill)
            out = a.onDesk()
            let boxes = out.indices.map { a.box($0, out[$0]) }
            let wide = boxes.map(\.right).max()! - boxes.map(\.left).min()!
            let tall = 2 * max(boxes.map(\.top).max()!, -boxes.map(\.bottom).min()!)
            let over = max(wide / 1.8, tall / 1.8)
            if over <= 1.001 { break }
            fill = max(0.3, fill / over)
        }
        return (out, fill)
    }

    private func onDesk() -> [DeviceSpot] {
        // Over and over from a place further along, until the group's middle is the frame's.
        var x: Float = 0
        var out = onDesk(from: x)
        for _ in 0..<8 {
            let boxes = out.indices.map { box($0, out[$0]) }
            x -= (boxes.map(\.right).max()! + boxes.map(\.left).min()!) / 2 * distance * slope * frame
            out = onDesk(from: x)
        }
        return out
    }

    private func onDesk(from x: Float) -> [DeviceSpot] {
        let scales = sizes()
        let first = devices[0]
        var spots = devices.map { _ in DeviceSpot(x: x) }
        for i in spots.indices.dropFirst() {
            let d = devices[i]
            spots[i].scale = scales[i]
            spots[i].yaw = d.stands ? -14 : -18
            // A phone a little in front of the screen; a laptop or display back on the desk.
            spots[i].z = d.stands ? -0.42 * d.reach * scales[i] - 0.1 : 0.14
            // A laptop's desk leans with its base; a phone's is below its stand.
            let top = first.reach > 0 ? -0.566 - 0.036 * spots[i].z / first.reach : first.bottom - (first.docks ? Self.dock : 0)
            let lift = d.docks ? Self.dock * scales[i] : 0
            spots[i].y = -(top + lift - d.bottom * scales[i])
            slide(i, &spots, rightOf: box(i - 1, spots[i - 1]).right, gap: 0.07)
        }
        return spots
    }

    /// Where the camera goes to show one device of a group by itself: how far across and down
    /// (in the first device's heights), how close, and what it focuses on.
    public func closeUp(on i: Int, in spots: [DeviceSpot]) -> (panX: Float, panY: Float, zoom: Float, focus: Float) {
        let (d, s) = (devices[i], spots[i])
        let across = 2 * depth(s), down = across / frame
        let middle = (d.top + d.bottom) / 2 * s.scale
        return (s.x, s.y - middle + eye, min(0.76 * down / ((d.top - d.bottom) * s.scale), 0.8 * across / (d.width * s.scale)), -s.z)
    }
}
