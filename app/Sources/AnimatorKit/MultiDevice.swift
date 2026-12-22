import AnimatorBindings
import CoreGraphics
import Foundation

/// World-space offset and scale of the primary device in a multi-device scene.
/// At default `(0, 0, 0, 1)`, single-device rendering behaves identically to before.
public struct PrimaryPlacement: Equatable, Sendable, Codable {
    public var posX: Float = 0
    public var posY: Float = 0
    public var posZ: Float = 0
    public var scale: Float = 1

    public init(posX: Float = 0, posY: Float = 0, posZ: Float = 0, scale: Float = 1) {
        self.posX = posX
        self.posY = posY
        self.posZ = posZ
        self.scale = scale
    }

    public var isIdentity: Bool {
        abs(posX) < 1e-4 && abs(posY) < 1e-4 && abs(posZ) < 1e-4 && abs(scale - 1) < 1e-4
    }
}

/// A mid-clip rotation marker (e.g. portrait to landscape) on a device track.
public struct DeviceRotation: Identifiable, Equatable, Sendable, Codable {
    public var id = UUID()
    /// Edited-timeline seconds when the turn begins.
    public var at: Double
    /// Target clockwise roll angle in degrees (typically 0, 90, -90, 180).
    public var angleDeg: Float = 90
    /// Length of the smooth transition in seconds.
    public var duration: Double = 0.65
    /// When true, also counter-rotates the video texture once past the turn's midpoint.
    public var rotateContent = false

    public init(id: UUID = UUID(), at: Double, angleDeg: Float = 90, duration: Double = 0.65, rotateContent: Bool = false) {
        self.id = id
        self.at = at
        self.angleDeg = angleDeg
        self.duration = duration
        self.rotateContent = rotateContent
    }

    public var label: String {
        let deg = Int(angleDeg.rounded())
        switch deg {
        case 0: return "Portrait (0°)"
        case 90: return "Landscape Right (90°)"
        case -90, 270: return "Landscape Left (−90°)"
        case 180, -180: return "Upside Down (180°)"
        default: return "Rotate \(deg)°"
        }
    }

    /// Converts to the renderer's `RotationMarker` in output time (shifted by `trimStart`).
    public func marker(trimStart: Double) -> RotationMarker {
        RotationMarker(at: at - trimStart, angleDeg: angleDeg, duration: max(0.05, duration), rotateContent: rotateContent)
    }
}

extension DuoPose: CaseIterable, Identifiable {
    public static var allCases: [DuoPose] { [.closed, .book, .open, .openPortrait, .handheld, .tabletop, .tent] }
    public var id: String { title }

    public var title: String {
        switch self {
        case .closed: return "Closed"
        case .book: return "Book"
        case .open: return "Open"
        case .tabletop: return "Tabletop"
        case .tent: return "Tent"
        case .openPortrait: return "Open Portrait"
        case .handheld: return "Handheld"
        }
    }

    public var symbol: String {
        switch self {
        case .closed: return "iphone.gen3"
        case .book: return "book.pages"
        case .open: return "ipad.landscape"
        case .tabletop: return "laptopcomputer"
        case .tent: return "triangle"
        case .openPortrait: return "ipad"
        case .handheld: return "hand.raised"
        }
    }

    /// Whether the hinge lies across in this pose: the phone is held turned a quarter.
    public var isTurned: Bool { self == .openPortrait || self == .handheld || self == .tabletop }

    public var defaultFoldDeg: Float {
        switch self {
        case .closed: return 0
        case .book: return 132
        case .open: return 180
        case .tabletop: return 108
        case .tent: return 68
        case .openPortrait: return 180
        case .handheld: return 120
        }
    }
}

/// A timeline fold keyframe on a foldable iPhone Duo (e.g. Closed → Open, Book → Tabletop).
public struct DeviceFold: Identifiable, Equatable, Sendable, Codable {
    public var id = UUID()
    /// Edited-timeline seconds when the fold transition begins.
    public var at: Double
    /// Target Duo posture.
    public var pose: DuoPose = .open
    /// Target hinge opening angle in degrees (0 = closed, 180 = flat open).
    public var foldDeg: Float = 180
    /// Length of the smooth fold animation in seconds.
    public var duration: Double = 0.75
    /// The recording was turned with the phone: Bezelcut turned the simulator as it posed it, so
    /// where the pose lays the hinge across (Open Portrait, Handheld, Tabletop) the app's own
    /// upright layout was recorded and isn't turned again. (Nil, as false, in older projects.)
    public var turned: Bool?
    /// A laptop's lid key, not a foldable's fold: `foldDeg` is the lid's angle from shut
    /// (0 shut, `lidRestDeg` as it rests open, to `lidMaxDeg` leaning back) and the pose is
    /// unused. A project's lid keys play on a laptop, its folds on a foldable. (Nil: a fold.)
    public var lid: Bool?

    /// A laptop's lid as it rests open, and the furthest it leans back, degrees from shut.
    public static let lidRestDeg: Float = 92
    public static let lidMaxDeg: Float = 135

    public init(id: UUID = UUID(), at: Double, pose: DuoPose = .open, foldDeg: Float? = nil, duration: Double = 0.75, turned: Bool? = nil) {
        self.id = id
        self.at = at
        self.pose = pose
        self.foldDeg = foldDeg ?? pose.defaultFoldDeg
        self.duration = duration
        self.turned = turned
    }

    /// A laptop's lid eased to `degrees` from shut, from `at`, over `duration` seconds.
    public init(lidAt at: Double, degrees: Float, duration: Double = 1.2) {
        self.init(at: at, pose: .open, foldDeg: min(max(degrees, 0), Self.lidMaxDeg), duration: duration)
        lid = true
    }

    public var isLid: Bool { lid ?? false }

    public var label: String {
        let deg = Int(foldDeg.rounded())
        if isLid { return deg <= 1 ? "Lid Shut" : abs(foldDeg - Self.lidRestDeg) < 1.5 ? "Lid Open" : "Lid \(deg)°" }
        return "\(pose.title) (\(deg)°)"
    }

    public var symbol: String { isLid ? (foldDeg <= 1 ? "laptopcomputer.slash" : "laptopcomputer") : pose.symbol }

    /// Converts to the renderer's `FoldMarker` in output time (shifted by `trimStart`).
    public func marker(trimStart: Double) -> FoldMarker {
        FoldMarker(at: at - trimStart, pose: pose, foldDeg: foldDeg, duration: max(0.05, duration), turned: turned ?? false)
    }
}

extension Array where Element == DeviceFold {
    /// Those that play on a device of this size: a laptop's lid keys on a laptop, a foldable's
    /// folds on anything else.
    public func playing(on size: DeviceSize) -> [DeviceFold] { filter { $0.isLid == size.isLaptop } }
}

/// A face cam: the presenter's video in a bubble in a corner of the frame, over everything (the
/// cards too), unmoved by the camera. A track with one is drawn so rather than on a device.
public struct FaceCam: Equatable, Sendable, Codable {
    public enum Corner: String, CaseIterable, Sendable, Codable {
        case bottomRight, bottomLeft, topRight, topLeft

        public var name: String {
            switch self {
            case .bottomRight: return "Bottom Right"
            case .bottomLeft: return "Bottom Left"
            case .topRight: return "Top Right"
            case .topLeft: return "Top Left"
            }
        }
    }

    public var corner: Corner = .bottomRight
    /// Its diameter, a fraction of the frame's height.
    public var size: Float = 0.28
    /// A rounded square rather than a circle.
    public var rounded = false
    public var ring = Rgb(r: 1, g: 1, b: 1)

    public init() {}

    /// Sizes it can be.
    public static let sizes: ClosedRange<Float> = 0.12...0.5

    /// Its centre in a frame of `aspect` (width / height): in its corner, 4% of the frame's height
    /// from each edge.
    public func centre(aspect: Float) -> (x: Float, y: Float) {
        let r = min(max(size, Self.sizes.lowerBound), Self.sizes.upperBound) / 2
        let (mx, my) = ((0.04 + r) / max(0.2, aspect), 0.04 + r)
        switch corner {
        case .bottomRight: return (1 - mx, 1 - my)
        case .bottomLeft: return (mx, 1 - my)
        case .topRight: return (1 - mx, my)
        case .topLeft: return (mx, my)
        }
    }
}

/// An additional 3D device composited in the same scene on its own video track.
public struct DeviceTrack: Identifiable, Equatable, @unchecked Sendable, Codable {
    public var id = UUID()
    public var name: String
    /// Path to the recording or screenshot shown on this device.
    public var url: URL
    /// Start on the project's timeline (edited seconds).
    public var start: Double = 0
    /// How long this device stays on screen (seconds).
    public var duration: Double = 6
    /// Seconds into the source file where playback starts.
    public var sourceIn: Double = 0
    /// World-space placement in device heights (x right, y down, z toward camera).
    public var posX: Float = 0.34
    public var posY: Float = 0
    public var posZ: Float = 0
    /// Scale relative to the primary device.
    public var scale: Float = 0.9
    public var yawDeg: Float = -16
    public var pitchDeg: Float = 0
    public var rollDeg: Float = 0
    /// Device hardware & surface finish.
    public var deviceModel: String = ""
    public var deviceColor: DeviceColor = .black
    public var deviceSize: DeviceSize = .pro
    public var watchBand: WatchBand?
    public var deviceLogo: Bool = false
    public var flat: Bool = false
    /// The screen alone, with no device around it (nil: off, as for a track saved before it
    /// existed), and how round its corners are (nil: the usual).
    public var screenOnly: Bool? = nil
    public var screenCorner: Float? = nil
    public var clay: Bool = false
    public var clayColor: Rgb = Rgb(r: 0.93, g: 0.93, b: 0.92)
    /// Custom brushed/anodised metallic device finish (nil: off).
    public var customFinish: Bool? = nil
    public var customFinishColor: Rgb? = nil
    /// Omit Dynamic Island, Android punch-hole camera, or MacBook notch (nil: off).
    public var hideNotch: Bool? = nil
    /// When true, this device is linked to the primary device group and shares its motion preset,
    /// transitions, and device keyframe moves as one rigid 3D composition.
    public var linked: Bool = true
    /// Used when `linked == false`.
    public var motion: MotionPreset = .float
    public var motionSpeed: Float = 1
    public var motionBounce: Float = 0.5
    public var enter: TransitionKind? = nil
    public var leave: TransitionKind? = nil
    public var crop = CropSettings()
    public var rotationMarkers: [DeviceRotation] = []
    public var censors: [Censor] = []
    public var touches = TouchSet()
    public var hidden: Bool = false
    /// The track's name on the timeline, when someone has given it one ("Device 2" otherwise).
    public var label: String? = nil
    /// Cuts, speed changes and freezes in this track's recording (its own seconds); nil: as
    /// recorded. The track plays the edited recording, `sourceIn` and `duration` in edited time.
    public var edits: EditList? = nil
    /// The first clip of the row this one follows on (nil: it starts a row of its own). The clips
    /// of a row are one device playing several recordings, one after another.
    public var lane: UUID? = nil
    /// Drawn as a face cam rather than on a device (nil: a device).
    public var face: FaceCam? = nil

    /// A face cam, not a device in the scene.
    public var isFaceCam: Bool { face != nil }

    public init(id: UUID = UUID(), name: String? = nil, url: URL, duration: Double = 6, start: Double = 0) {
        self.id = id
        self.name = name ?? url.deletingPathExtension().lastPathComponent
        self.url = url
        self.start = start
        self.duration = max(0.2, duration)
    }

    /// Builds the renderer's `DeviceLayerConfig` for this track at the given `trimStart`.
    /// `frameAspect` is the output's (width / height): where a face cam's corner is.
    /// `moves`: this device's own device moves, on the renderer's clock.
    public func layerConfig(media: MediaInput, trimStart: Double, baseStyle: Style, frameAspect: Float = 16.0 / 9,
                            moves: [CameraMove] = [], rowStart: Double? = nil) -> DeviceLayerConfig {
        let r = crop.rect
        let croppedAspect = media.displayAspect * r[2] / max(r[3], 1e-3)
        let frame = flat && deviceSize == .watchUltra4 && deviceModel.isEmpty
            ? Bezels.ultra4Model(color: deviceColor) : deviceModel
        Bezels.prepare(deviceModel: frame)
        return DeviceLayerConfig(
            screenAspect: croppedAspect,
            inputQuarterTurns: media.quarterTurns,
            cropX: r[0],
            cropY: r[1],
            cropW: r[2],
            cropH: r[3],
            start: start - trimStart,
            end: start + duration - trimStart,
            posX: posX,
            posY: posY,
            posZ: posZ,
            scale: scale,
            yawDeg: yawDeg,
            pitchDeg: pitchDeg,
            rollDeg: rollDeg,
            deviceModel: frame,
            deviceColor: deviceColor,
            deviceSize: deviceSize,
            watchBand: watchBand ?? .automatic,
            deviceLogo: deviceLogo,
            flat: flat,
            screenOnly: screenOnly ?? false,
            screenCorner: screenCorner ?? defaultStyle.screenCorner,
            clay: clay,
            clayColor: clayColor,
            customFinish: customFinish ?? false,
            customFinishColor: customFinishColor ?? defaultStyle.customFinishColor,
            hideNotch: hideNotch ?? false,
            // The device's own corners: the same on every device, not a setting.
            cornerRadius: defaultStyle.cornerRadius,
            linked: linked,
            preset: motion,
            motionSpeed: motionSpeed,
            motionBounce: motionBounce,
            enter: enter,
            leave: leave,
            rotationMarkers: rotationMarkers.map { $0.marker(trimStart: trimStart) },
            censors: censors.map(\.region),
            touches: (edits?.remap(touches) ?? touches).tracks,
            touchOffset: sourceIn,
            indicatorRadius: touches.indicatorRadius,
            rippleSize: baseStyle.rippleSize,
            rippleColor: baseStyle.rippleColor,
            rippleAutoColor: baseStyle.rippleAutoColor,
            hideIndicators: baseStyle.hideIndicators,
            deviceMoves: moves,
            faceCam: face.map { f in
                let c = f.centre(aspect: frameAspect)
                return FaceCamLayout(x: c.x, y: c.y, size: min(max(f.size, FaceCam.sizes.lowerBound), FaceCam.sizes.upperBound),
                                     rounded: f.rounded, ring: f.ring, ringWidth: 0.025)
            },
            // A clip after another on the same device: the device's motion keeps going.
            motionStart: rowStart.flatMap { $0 < start ? $0 - trimStart : nil }
        )
    }
}

/// Ready-made multi-device stage compositions (1-click auto-arrange for 2+ devices).
public enum MultiDeviceLayout: String, CaseIterable, Identifiable, Sendable {
    case angledPair
    case sideBySide
    case heroAndSupport
    case fan
    case sequence
    case ecosystemDesk

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .angledPair: return "Angled Pair"
        case .sideBySide: return "Side by Side"
        case .heroAndSupport: return "Hero + Support"
        case .fan: return "Fan"
        case .sequence: return "Sequence"
        case .ecosystemDesk: return "Ecosystem Desk"
        }
    }

    public var symbol: String {
        switch self {
        case .angledPair: return "rectangle.2.swap"
        case .sideBySide: return "rectangle.split.2x1"
        case .heroAndSupport: return "rectangle.on.rectangle"
        case .fan: return "square.stack.3d.forward.dottedline"
        case .sequence: return "film.stack"
        case .ecosystemDesk: return "laptopcomputer.and.iphone"
        }
    }

    /// Device 1 sliding out at a Sequence handoff, in output seconds: it leaves over the moment
    /// before `primaryVisibleEnd`, as the next device slides in (the same 1.2 s the engine gives
    /// an extra device's own entrance). Nil when Device 1 stays to the end.
    public static func handoffTransition(primaryVisibleEnd: Double?, trimStart: Double, trimEnd: Double) -> Transition? {
        guard let end = primaryVisibleEnd, end > trimStart, end < trimEnd - 0.01 else { return nil }
        return Transition(at: end - trimStart, kind: .slide, duration: 1.2)
    }

    public var help: String {
        switch self {
        case .angledPair: return "Devices angled inward toward each other as a linked hero pair"
        case .sideBySide: return "Devices evenly spaced side by side, facing forward"
        case .heroAndSupport: return "Primary device large in front; extra devices tucked behind to the right"
        case .fan: return "Devices fanned in a 3D arc with depth stagger"
        case .sequence: return "Play each device one after another in the centre with smooth transitions"
        case .ecosystemDesk: return "Studio Display or MacBook on a 3D desk paired with an iPhone on a MagSafe stand"
        }
    }

    /// Arranges the primary device and `tracks` into this composition.
    /// Returns the optional `primaryVisibleEnd` (set only for `.sequence`).
    @discardableResult
    public func apply(
        primaryDuration: Double,
        primaryStyle: inout Style,
        primaryPlacement: inout PrimaryPlacement,
        tracks: inout [DeviceTrack]
    ) -> Double? {
        guard !tracks.isEmpty else {
            primaryPlacement = PrimaryPlacement()
            return nil
        }
        let total = tracks.count + 1
        // Reset lens-shift offset so the shared camera centers the whole composition.
        primaryStyle.deviceX = 0
        primaryStyle.deviceY = 0
        primaryStyle.devicePitchDeg = 0
        primaryStyle.deviceRollDeg = 0

        switch self {
        case .sideBySide:
            let spacing: Float = total == 2 ? 0.66 : 0.56
            let scale: Float = total == 2 ? 0.88 : max(0.62, 0.92 - Float(total - 2) * 0.12)
            let startX = -spacing * Float(total - 1) / 2
            primaryPlacement = PrimaryPlacement(posX: startX, posY: 0, posZ: 0, scale: scale)
            primaryStyle.deviceYawDeg = 0
            for i in tracks.indices {
                tracks[i].posX = startX + spacing * Float(i + 1)
                tracks[i].posY = 0
                tracks[i].posZ = 0
                tracks[i].scale = scale
                tracks[i].yawDeg = 0
                tracks[i].pitchDeg = 0
                tracks[i].rollDeg = 0
                tracks[i].linked = true
                tracks[i].start = 0
                tracks[i].enter = nil
                tracks[i].leave = nil
            }
            return nil

        case .angledPair:
            let spacing: Float = total == 2 ? 0.64 : 0.54
            let scale: Float = total == 2 ? 0.9 : max(0.64, 0.92 - Float(total - 2) * 0.12)
            let startX = -spacing * Float(total - 1) / 2
            primaryPlacement = PrimaryPlacement(posX: startX, posY: 0, posZ: 0.04, scale: scale)
            primaryStyle.deviceYawDeg = 18
            for i in tracks.indices {
                let frac = Float(i + 1) / Float(max(1, total - 1)) // 0..1
                tracks[i].posX = startX + spacing * Float(i + 1)
                tracks[i].posY = 0
                tracks[i].posZ = 0.04
                tracks[i].scale = scale
                tracks[i].yawDeg = 18 - 36 * frac
                tracks[i].pitchDeg = 0
                tracks[i].rollDeg = 0
                tracks[i].linked = true
                tracks[i].start = 0
                tracks[i].enter = nil
                tracks[i].leave = nil
            }
            return nil

        case .heroAndSupport:
            primaryPlacement = PrimaryPlacement(posX: -0.22, posY: 0, posZ: 0.16, scale: 0.94)
            primaryStyle.deviceYawDeg = 12
            for i in tracks.indices {
                let step = Float(i)
                tracks[i].posX = 0.30 + step * 0.24
                tracks[i].posY = 0.02 + step * 0.02
                tracks[i].posZ = -0.18 - step * 0.14
                tracks[i].scale = max(0.65, 0.84 - step * 0.06)
                tracks[i].yawDeg = -16 - step * 4
                tracks[i].pitchDeg = 0
                tracks[i].rollDeg = 0
                tracks[i].linked = true
                tracks[i].start = 0
                tracks[i].enter = nil
                tracks[i].leave = nil
            }
            return nil

        case .fan:
            let scale: Float = total == 2 ? 0.88 : max(0.66, 0.9 - Float(total - 2) * 0.1)
            let mid = Float(total - 1) / 2
            let d0 = -mid
            primaryPlacement = PrimaryPlacement(posX: d0 * 0.42, posY: abs(d0) * 0.04, posZ: -abs(d0) * 0.14, scale: scale)
            primaryStyle.deviceYawDeg = -d0 * 14
            primaryStyle.deviceRollDeg = d0 * 7
            for i in tracks.indices {
                let d = Float(i + 1) - mid
                tracks[i].posX = d * 0.42
                tracks[i].posY = abs(d) * 0.04
                tracks[i].posZ = -abs(d) * 0.14
                tracks[i].scale = scale
                tracks[i].yawDeg = -d * 14
                tracks[i].pitchDeg = 0
                tracks[i].rollDeg = d * 7
                tracks[i].linked = true
                tracks[i].start = 0
                tracks[i].enter = nil
                tracks[i].leave = nil
            }
            return nil

        case .sequence:
            primaryPlacement = PrimaryPlacement()
            primaryStyle.deviceYawDeg = 0
            var cursor = max(0.5, primaryDuration)
            for i in tracks.indices {
                tracks[i].posX = 0
                tracks[i].posY = 0
                tracks[i].posZ = 0
                tracks[i].scale = 1
                tracks[i].yawDeg = 0
                tracks[i].pitchDeg = 0
                tracks[i].rollDeg = 0
                tracks[i].linked = false
                tracks[i].start = cursor
                tracks[i].enter = .slide
                tracks[i].leave = i < tracks.count - 1 ? .slide : nil
                cursor += tracks[i].duration
            }
            return primaryDuration

        case .ecosystemDesk:
            // Seat the primary Studio Display / MacBook cleanly on the 3D desk (scale 1.0, posY 0 so
            // its base stays flush at floor_y) and dock the companion phone on its auto-generated
            // machined aluminium MagSafe stand to the right!
            if primaryStyle.stage == .none { primaryStyle.stage = .walnut }
            primaryStyle.stageProps = true
            primaryStyle.stagePropMask |= StageProp.peripherals.rawValue
            primaryPlacement = PrimaryPlacement(posX: -0.15, posY: 0, posZ: 0, scale: 1.0)
            primaryStyle.deviceYawDeg = 0
            let companionY: Float = primaryStyle.deviceSize.isLaptop ? 0.17 : 0.264
            for i in tracks.indices {
                let step = Float(i)
                tracks[i].posX = 0.80 + step * 0.28
                tracks[i].posY = companionY
                tracks[i].posZ = 0.14 - step * 0.18
                tracks[i].scale = max(0.46, 0.56 - step * 0.04)
                tracks[i].yawDeg = -18 - step * 4
                tracks[i].pitchDeg = 0
                tracks[i].rollDeg = 0
                tracks[i].linked = true
                tracks[i].start = 0
                tracks[i].enter = nil
                tracks[i].leave = nil
            }
            return nil
        }
    }
}

// MARK: Rows: one device, several clips

extension DeviceTrack {
    /// The row this clip sits in: its first clip's id.
    public var row: UUID { lane ?? id }

    /// When this clip's row starts: its earliest clip's start.
    public func rowStart(in tracks: [DeviceTrack]) -> Double {
        tracks.filter { $0.row == row }.map(\.start).min() ?? start
    }

    /// Takes on `other`'s device: hardware, finish, where it stands, how it moves, and whether it
    /// shows. What it plays, and when, stay its own.
    public mutating func takeDevice(of o: DeviceTrack) {
        posX = o.posX; posY = o.posY; posZ = o.posZ; scale = o.scale
        yawDeg = o.yawDeg; pitchDeg = o.pitchDeg; rollDeg = o.rollDeg
        deviceModel = o.deviceModel; deviceColor = o.deviceColor; deviceSize = o.deviceSize
        watchBand = o.watchBand
        deviceLogo = o.deviceLogo; flat = o.flat; screenOnly = o.screenOnly; screenCorner = o.screenCorner
        clay = o.clay; clayColor = o.clayColor
        customFinish = o.customFinish; customFinishColor = o.customFinishColor; hideNotch = o.hideNotch
        linked = o.linked; motion = o.motion; motionSpeed = o.motionSpeed; motionBounce = o.motionBounce
        hidden = o.hidden; face = o.face
    }

    public func sameDevice(as o: DeviceTrack) -> Bool {
        var c = self
        c.takeDevice(of: o)
        return c == self
    }

    /// Keeps every row one device: a clip whose device changed (from `old`) passes the change to
    /// the rest of its row; otherwise the row's first clip does.
    public static func syncRows(_ tracks: [DeviceTrack], from old: [DeviceTrack]) -> [DeviceTrack] {
        let rows = Dictionary(grouping: tracks.indices, by: { tracks[$0].row })
        guard rows.values.contains(where: { $0.count > 1 }) else { return tracks }
        let before = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var out = tracks
        for (row, idx) in rows where idx.count > 1 {
            let changed = idx.first { i in before[tracks[i].id].map { !tracks[i].sameDevice(as: $0) } ?? false }
            guard let src = changed ?? idx.first(where: { tracks[$0].id == row }) ?? idx.first else { continue }
            for i in idx where i != src { out[i].takeDevice(of: tracks[src]) }
        }
        return out
    }
}
