import AVFoundation
import AnimatorBindings
import CoreImage
import CoreText
import CoreVideo
import ImageIO
import UniformTypeIdentifiers
import VideoToolbox
import Foundation
@_exported import AnimatorBindings

/// Output quality tier. For the social aspects, the short edge is 2160 (4k) or 1080 (1080p).
public enum OutputPreset: String, CaseIterable, Sendable, Codable {
    case uhd4k = "4k"
    case hd1080 = "1080p"
    /// 2560x1440 at 16:9: for agents' exports (the Share sheet offers 4K and 1080p).
    case qhd1440 = "1440p"

    var shortEdge: Int { self == .uhd4k ? 2160 : self == .qhd1440 ? 1440 : 1080 }
}

/// Custom pixel dimensions for `OutputAspect.custom`, clamped to even values in 320...3840.
public struct CustomExportSize: Codable, Equatable, Hashable, Sendable {
    public var width: Int
    public var height: Int

    public init(width: Int = 1920, height: Int = 1080) {
        self.width = Self.clamped(width)
        self.height = Self.clamped(height)
    }

    public static func clamped(_ value: Int) -> Int {
        min(max(value, 320), 3840) / 2 * 2
    }

    public var clamped: CustomExportSize { CustomExportSize(width: width, height: height) }
}

/// Output shape. App Store preview/screenshot sizes and custom dimensions ignore the quality tier.
public enum OutputAspect: String, CaseIterable, Sendable, Codable {
    case landscape = "16:9"
    case ultrawide = "21:9"
    case classic = "4:3"
    case photo = "3:2"
    case portrait = "9:16"
    case social = "4:5"
    case portrait34 = "3:4"
    case portrait23 = "2:3"
    case square = "1:1"
    case appStore886 = "appstore-886x1920"
    case appStore1080 = "appstore-1080x1920"
    case appStore1920x886 = "appstore-1920x886"
    case appStoreIPhone = "appstore-iphone-1290x2796"
    case appStoreIPad = "appstore-ipad-2064x2752"
    case appStoreMac = "appstore-mac-2880x1800"
    case custom = "custom"

    /// App Store Preview video formats (H.264, 30 fps, 15–30 s).
    public var isAppStore: Bool {
        self == .appStore886 || self == .appStore1080 || self == .appStore1920x886
    }

    /// Fixed App Store screenshot pixel sizes (iPhone 6.9", iPad 13", Mac 16:10).
    public var isAppStoreScreenshot: Bool {
        self == .appStoreIPhone || self == .appStoreIPad || self == .appStoreMac
    }

    /// True when the format carries fixed or explicit pixel dimensions instead of using the 4K/1080p tier.
    public var isFixedSize: Bool { isAppStore || isAppStoreScreenshot || self == .custom }

    /// True when wider than tall (used for side-by-side templates, resting scale and layout).
    public func isWide(custom: CustomExportSize? = nil) -> Bool {
        let s = size(.hd1080, custom: custom)
        return s.width > s.height
    }

    /// How long App Store Connect lets an app preview be (seconds); it refuses anything else.
    public static let appStorePreviewLengths: ClosedRange<Double> = 15...30

    public func size(_ quality: OutputPreset, custom: CustomExportSize? = nil) -> (width: Int, height: Int) {
        let s = quality.shortEdge
        switch self {
        case .landscape: return (s * 16 / 9, s)
        case .ultrawide:
            if quality == .uhd4k { return (3840, 1646) }
            return ((s * 21 / 9) / 2 * 2, s)
        case .classic: return ((s * 4 / 3) / 2 * 2, s)
        case .photo: return ((s * 3 / 2) / 2 * 2, s)
        case .portrait: return (s, s * 16 / 9)
        case .social: return (s, s * 5 / 4)
        case .portrait34: return (s, (s * 4 / 3) / 2 * 2)
        case .portrait23: return (s, (s * 3 / 2) / 2 * 2)
        case .square: return (s, s)
        case .appStore886: return (886, 1920)
        case .appStore1080: return (1080, 1920)
        case .appStore1920x886: return (1920, 886)
        case .appStoreIPhone: return (1290, 2796)
        case .appStoreIPad: return (2064, 2752)
        case .appStoreMac: return (2880, 1800)
        case .custom:
            let c = (custom ?? CustomExportSize()).clamped
            return (c.width, c.height)
        }
    }
}

/// The renderer's default look.
public let defaultStyle: Style = defaultRenderSettings(width: 16, height: 9, screenAspect: 0.5).style

/// Motion presets by their CLI / UI name, in display order.
public struct MotionPresetInfo: Identifiable, Sendable {
    /// CLI name, e.g. "spin-reveal".
    public let name: String
    public let title: String
    public let summary: String
    public let preset: MotionPreset
    /// A moment that shows the preset's character, for still thumbnails.
    public let heroTime: Double
    /// A settled moment for Reduce Motion (avoids landing mid-zoom or mid-spin).
    public let settledTime: Double
    /// SF Symbol for compact UI.
    public let symbol: String
    public var id: String { name }

    public init(name: String, title: String, summary: String, preset: MotionPreset,
                heroTime: Double, settledTime: Double = 2.5, symbol: String) {
        self.name = name
        self.title = title
        self.summary = summary
        self.preset = preset
        self.heroTime = heroTime
        self.settledTime = settledTime
        self.symbol = symbol
    }
}

/// Motion presets in display order.
public let motionPresets: [MotionPresetInfo] = [
    .init(name: "tilt-slide", title: "Tilt & Slide", summary: "Springs up into frame and untilts, then sways.",
          preset: .tiltSlide, heroTime: 0.62, symbol: "arrow.up.forward"),
    .init(name: "float", title: "Float", summary: "Settles in gently, then bobs and sways.",
          preset: .float, heroTime: 2.4, symbol: "cloud"),
    .init(name: "parallax-tilt", title: "Parallax Tilt", summary: "Sweeps slowly side to side for depth.",
          preset: .parallaxTilt, heroTime: 0.45, symbol: "rotate.3d"),
    .init(name: "zoom-to-area", title: "Zoom to Area", summary: "Pushes in on the top of the screen, then back out.",
          preset: .zoomToArea, heroTime: 3.2, settledTime: 0.5, symbol: "plus.magnifyingglass"),
    .init(name: "spin-reveal", title: "Spin Reveal", summary: "Starts on the back and spins round to the front.",
          preset: .spinReveal, heroTime: 0.62, symbol: "arrow.trianglehead.2.clockwise.rotate.90"),
    .init(name: "slide-in", title: "Slide In", summary: "Slides in from the right, leaning into the move.",
          preset: .slideIn, heroTime: 0.68, symbol: "arrow.left"),
    .init(name: "static", title: "Still", summary: "A straight-on phone with no motion.",
          preset: .static, heroTime: 1.0, settledTime: 0.5, symbol: "iphone"),
    .init(name: "orbit-glide", title: "Orbit Glide", summary: "Arrives from depth, then the view glides round and back.",
          preset: .orbitGlide, heroTime: 3.0, symbol: "rotate.3d.circle"),
    .init(name: "orbit-high", title: "High Orbit", summary: "Seen from above, turning slowly.",
          preset: .orbitHigh, heroTime: 3.0, symbol: "arrow.down.circle"),
    .init(name: "orbit-low", title: "Low Orbit", summary: "Seen from below, turning slowly: a heroic angle.",
          preset: .orbitLow, heroTime: 3.0, symbol: "arrow.up.circle"),
    .init(name: "rise-up", title: "Rise Up", summary: "Starts lying on its back and stands up to face you.",
          preset: .riseUp, heroTime: 0.55, symbol: "arrow.up.to.line"),
    .init(name: "flip-forward", title: "Flip Forward", summary: "Tumbles forward from face-down onto its screen.",
          preset: .flipForward, heroTime: 0.66, symbol: "arrow.down.forward.circle"),
    .init(name: "flip-back", title: "Flip Back", summary: "Tips back over its top edge and lands facing you.",
          preset: .flipBack, heroTime: 0.66, symbol: "arrow.up.backward.circle"),
    .init(name: "turn-around", title: "Turn Around", summary: "Shows its screen, turns all the way round once, and settles.",
          preset: .turnAround, heroTime: 2.46, settledTime: 1.2, symbol: "arrow.clockwise.circle"),
    .init(name: "turn-from-side", title: "Turn from Side", summary: "Starts edge-on and turns to face you.",
          preset: .turnFromSide, heroTime: 0.5, symbol: "rectangle.portrait.rotate"),
    .init(name: "drop-in", title: "Drop In", summary: "Drops in from above and lands with a bounce.",
          preset: .dropIn, heroTime: 0.45, symbol: "arrow.down.to.line"),
    .init(name: "lift-up", title: "Lift Up", summary: "Rises slowly from below the frame.",
          preset: .liftUp, heroTime: 0.9, symbol: "arrow.up"),
    .init(name: "push-top", title: "Push Top", summary: "Pushes in on the top of the screen, holds, and pulls back.",
          preset: .pushTop, heroTime: 3.0, settledTime: 0.9, symbol: "arrow.up.left.and.arrow.down.right"),
    .init(name: "push-center", title: "Push Center", summary: "Pushes in on the middle of the screen, holds, and pulls back.",
          preset: .pushCenter, heroTime: 3.0, settledTime: 0.9, symbol: "plus.magnifyingglass"),
    .init(name: "push-bottom", title: "Push Bottom", summary: "Pushes in on the bottom of the screen, holds, and pulls back.",
          preset: .pushBottom, heroTime: 3.0, settledTime: 0.9, symbol: "arrow.down.right.and.arrow.up.left"),
    .init(name: "drift-across", title: "Drift Across", summary: "Drifts in from far left and settles with a slow sway.",
          preset: .driftAcross, heroTime: 1.25, symbol: "arrow.right"),
    .init(name: "hover-in", title: "Hover In", summary: "Floats up out of the distance and hovers.",
          preset: .hoverIn, heroTime: 1.15, symbol: "cloud.sun"),
    .init(name: "sweep-up", title: "Sweep Up", summary: "Seen from above as it comes up, then levels out.",
          preset: .sweepUp, heroTime: 0.5, symbol: "arrow.up.forward"),
    .init(name: "twist-in", title: "Twist In", summary: "Twists upright as it comes forward.",
          preset: .twistIn, heroTime: 0.45, symbol: "arrow.trianglehead.counterclockwise.rotate.90"),
    .init(name: "tilt-pop", title: "Tilt Pop", summary: "Pops forward with a lively tilt that settles.",
          preset: .tiltPop, heroTime: 0.3, symbol: "sparkles"),
    .init(name: "front-on", title: "Front On", summary: "Rises in and settles dead straight, facing you square on.",
          preset: .frontOn, heroTime: 0.8, symbol: "rectangle.portrait"),
    .init(name: "showcase", title: "Showcase", summary: "Presents the screen, turns to show its side and back, and returns.",
          preset: .showcase, heroTime: 3.0, settledTime: 1.2, symbol: "rotate.3d"),
    .init(name: "flat-glide", title: "Flat Glide", summary: "Lies nearly flat and glides across, rising as it goes.",
          preset: .flatGlide, heroTime: 1.45, symbol: "arrow.left.to.line"),
    .init(name: "lean-in", title: "Lean In", summary: "Leans in toward you, then eases back.",
          preset: .leanIn, heroTime: 2.6, settledTime: 1.0, symbol: "arrow.down.right.and.arrow.up.left.circle"),
    .init(name: "dangle", title: "Dangle", summary: "Drops in hanging from above and swings like a pendulum to rest.",
          preset: .dangle, heroTime: 0.9, symbol: "pendulum.2"),
    .init(name: "hoist-down", title: "Hoist Down", summary: "Lowered slowly from above as if on a rope, swaying a little.",
          preset: .hoistDown, heroTime: 1.2, symbol: "arrow.down.to.line.compact"),
    .init(name: "edge-reveal", title: "Edge Reveal", summary: "Slides out from behind the left edge, turning to face you.",
          preset: .edgeReveal, heroTime: 0.7, symbol: "rectangle.lefthalf.inset.filled.arrow.left"),
    .init(name: "roll-up", title: "Roll Up", summary: "Lies on its side, face up, and springs upright.",
          preset: .rollUp, heroTime: 0.5, symbol: "rotate.right"),
    .init(name: "rise-from-afar", title: "Rise from Afar", summary: "Lies flat in the distance and slowly stands up and comes forward.",
          preset: .riseFromAfar, heroTime: 1.4, settledTime: 4.5, symbol: "arrow.up.and.down.and.sparkles"),
    .init(name: "tip-up", title: "Tip Up", summary: "Starts face down close to you and tips up to stand facing you.",
          preset: .tipUp, heroTime: 1.0, symbol: "arrow.uturn.up"),
    .init(name: "turn-and-sink", title: "Turn and Sink", summary: "Shows its back up close, then turns to the front as it sinks into place.",
          preset: .turnAndSink, heroTime: 0.9, symbol: "arrow.turn.left.down"),
    .init(name: "grand-entrance", title: "Grand Entrance", summary: "Swoops in edge-on from afar, swings past you one way then the other, and settles.",
          preset: .grandEntrance, heroTime: 2.4, settledTime: 5.5, symbol: "sparkles"),
    .init(name: "rise-and-grow", title: "Rise and Grow", summary: "Starts small and lying flat, then lifts up and grows to full size.",
          preset: .riseAndGrow, heroTime: 1.4, symbol: "arrow.up.left.and.arrow.down.right"),
    .init(name: "double-flip", title: "Double Flip", summary: "Turns in from the side, then spins all the way round and lands facing you.",
          preset: .doubleFlip, heroTime: 1.9, settledTime: 3.5, symbol: "arrow.triangle.2.circlepath"),
    .init(name: "zoom-look-around", title: "Zoom and Look", summary: "Zooms in, looks to one side then the other, and pulls back.",
          preset: .zoomLookAround, heroTime: 1.6, settledTime: 5.2, symbol: "eyes"),
]

public enum OutputCodec: String, CaseIterable, Sendable, Codable {
    case hevc, h264
    /// ProRes 4444 in a .mov: large files that keep alpha (for a transparent background).
    case prores4444

    /// The file extension videos in this codec are written with.
    public var fileExtension: String { self == .prores4444 ? "mov" : "mp4" }
}

/// What the export writes. Inferred from the output file extension when not set.
public enum OutputKind: String, CaseIterable, Sendable, Codable {
    case mp4, gif, png

    public init?(url: URL) {
        switch url.pathExtension.lowercased() {
        case "mp4", "m4v", "mov": self = .mp4
        case "gif": self = .gif
        case "png": self = .png
        default: return nil
        }
    }
}

public struct ExportOptions: Sendable {
    public var preset: OutputPreset = .uhd4k
    public var aspect: OutputAspect = .landscape
    /// Custom pixel dimensions when `aspect == .custom`.
    public var customSize: CustomExportSize? = nil
    public var codec: OutputCodec = .hevc

    /// Exact output pixel dimensions for this export configuration.
    public func resolvedSize(_ qualityOverride: OutputPreset? = nil) -> (width: Int, height: Int) {
        aspect.size(qualityOverride ?? preset, custom: customSize)
    }
    /// HEVC Main 10. Rendered into half-float buffers so gradients don't band.
    public var tenBit = false
    /// Touches drawn as ripples and used by auto-zoom.
    public var touches = TouchSet()
    public var audio = AudioSettings()
    public var titles: [Title] = []
    public var callouts: [Callout] = []
    public var captions = CaptionTrack()
    public var cards = CardSettings()
    /// Cuts, speed changes and freezes (nil: the recording as is). Trim and every other time
    /// (titles, touches) are on the edited timeline.
    public var edits: EditList? = nil
    public var cameraShots: [CameraShot] = []
    public var crop = CropSettings()
    /// Blurred regions on the edited timeline (see `censorRegions`).
    public var censors: [CensorRegion] = []
    /// The times hands are in the picture for on the edited timeline (see `handSpans`).
    public var handSpans: [HandSpan] = []
    /// What the hands type on a laptop, on the edited timeline (see `Typing.keys`).
    public var typing: [TypedKey] = []
    public var fps: Int = 60
    public var motion: MotionPreset = .tiltSlide
    public var background: BackgroundChoice = .auto
    /// A picture lighting the device in place of the studio.
    public var environment: URL? = nil
    /// On-screen UI chrome (iOS status bar, browser frame, macOS menu bar, dock, desktop padding).
    public var screenChrome = ScreenChrome()
    public var style: Style = defaultStyle
    /// Limit output length; nil uses the input's duration.
    public var maxSeconds: Double? = nil
    /// Trim, in seconds of the input. The output (and the motion preset's clock) starts at `start`.
    public var start: Double = 0
    public var end: Double? = nil
    /// nil: from the output file extension (MP4 otherwise).
    public var kind: OutputKind? = nil
    /// PNG: the moment to capture, in seconds of the output; nil is the final pose.
    public var stillTime: Double? = nil
    /// GIF settings. The width shrinks until the file fits `gifMaxBytes`.
    public var gifFPS: Int = 20
    public var gifWidth: Int = 800
    public var gifMaxBytes: Int = 15_000_000
    /// Length of the animation when the input is a still screenshot.
    public var stillDuration: Double = MediaInput.defaultStillDuration
    /// Draws the "Made with Bezelcut" mark over the output (see `Watermark`).
    public var watermark = false
    /// Only this stretch of the output (seconds from its start, cards included), for a preview of
    /// part of the video: the motion, cards and moves keep their own clock (unlike `start`/`end`,
    /// the trim, which restart it). nil: the whole output.
    public var window: ClosedRange<Double>? = nil
    /// The most the video may average, in bits per second (H.264 and HEVC), for small web files.
    /// nil: Bezelcut's own rate for the size.
    public var maxBitrate: Int? = nil
    /// World-space offset and scale of the primary device in multi-device scenes.
    public var primaryPlacement = PrimaryPlacement()
    /// Mid-clip rotation markers on the primary device (edited timeline seconds).
    public var rotationMarkers: [DeviceRotation] = []
    /// Timeline fold keyframes on a foldable iPhone Duo (edited timeline seconds).
    public var foldMarkers: [DeviceFold] = []
    /// Optional paired outer cover screen video/screenshot for iPhone Duo.
    public var outerVideo: URL? = nil
    /// Seconds offset of `outerVideo` relative to the primary video.
    public var outerVideoOffset: Double = 0
    /// Optional time after which the primary device hides (used for sequential device handoffs).
    public var primaryVisibleEnd: Double? = nil
    /// Additional 3D devices composited in the same scene.
    public var extraTracks: [DeviceTrack] = []
    /// A pre-rendered scene the recordings play in, in place of the 3D devices: the main
    /// recording and each of `extraTracks` go on one of its screens (see `ScenePack.screenOrder`).
    public var scene: SceneOptions? = nil
    public init() {}
}

public struct ExportStats: Sendable, CustomStringConvertible {
    public var frames = 0
    public var outputSeconds = 0.0
    public var wallSeconds = 0.0
    public var decodeSeconds = 0.0
    public var renderSeconds = 0.0
    public var encodeWaitSeconds = 0.0
    public var finishSeconds = 0.0

    public var description: String {
        String(
            format: "%d frames (%.2f s of video) in %.2f s wall = %.1f fps (%.2fx realtime)\n  decode %.2f s, render %.2f s, encoder backpressure %.2f s, finish %.2f s",
            frames, outputSeconds, wallSeconds, Double(frames) / wallSeconds, outputSeconds / wallSeconds,
            decodeSeconds, renderSeconds, encodeWaitSeconds, finishSeconds)
    }
}

public enum ExportError: Error, CustomStringConvertible {
    case noVideoTrack
    case reader(String)
    case writer(String)
    case pixelBuffer(String)
    /// An extra device's recording can't be read (moved or deleted): the message names it.
    case deviceTrack(String)
    /// The desk's photoreal room isn't here and couldn't be downloaded: the message says what to do.
    case room(String)
    case cancelled

    public var description: String {
        switch self {
        case .cancelled: return "cancelled"
        case .deviceTrack(let m), .room(let m): return m
        case .noVideoTrack: return "input has no video track"
        case .reader(let m): return "reader: \(m)"
        case .writer(let m): return "writer: \(m)"
        case .pixelBuffer(let m): return "pixel buffer: \(m)"
        }
    }
}

/// Renders every output frame through the Rust core straight into IOSurface-backed buffers, from a
/// video (AVAssetReader, no CPU copies) or a still screenshot, and writes MP4, GIF or PNG.
public final class Exporter: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    public init() {}

    /// Stops a running export at the next frame; `export` then throws `ExportError.cancelled`.
    public func cancel() {
        lock.lock(); cancelled = true; lock.unlock()
    }

    private var isCancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return cancelled
    }

    public func export(
        input: URL, output: URL, options: ExportOptions,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> ExportStats {
        try await export(footage: .single(input), output: output, options: options, progress: progress)
    }

    public func export(
        footage: Footage, output: URL, options: ExportOptions,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> ExportStats {
        let scene = try await Self.load(footage: footage, options: options)
        let (media, start, seconds, timing) = (scene.media, scene.start, scene.seconds, scene.timing)
        let (extraMedia, background, backgroundVideo) = (scene.extraMedia, scene.background, scene.backgroundVideo)
        let kind = options.kind ?? OutputKind(url: output) ?? .mp4
        var recording: AVAsset?
        if case .video(let asset, _) = media.kind { recording = asset }
        let audio = kind == .mp4
            ? try await AudioMixBuilder.build(recording: recording, start: start, seconds: seconds, settings: options.audio,
                                              lead: timing.lead, tail: timing.tail)
            : nil
        func job(_ output: URL) -> Job {
            Job(media: media, extraMedia: extraMedia, background: background, start: start, seconds: seconds,
                timing: timing, output: output, options: options,
                progress: progress, audio: audio, backgroundVideo: backgroundVideo, outerScreen: scene.outerScreen,
                playback: scene.playback)
        }
        try await job(output).fetchRoom { try self.checkCancelled() }
        return try await Task.detached(priority: .userInitiated) {
            // The file is written in a scratch folder and moved to `output` once it is complete:
            // a failed or stopped export leaves nothing behind, and a file already at `output`
            // is only ever replaced by a finished one.
            let scratch: URL
            do {
                scratch = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                                      appropriateFor: output, create: true)
            } catch {
                throw ExportError.writer(error.localizedDescription)
            }
            defer { try? FileManager.default.removeItem(at: scratch) }
            let job = job(scratch.appendingPathComponent(output.lastPathComponent))
            let stats: ExportStats
            switch kind {
            case .mp4: stats = try self.writeMovie(job)
            case .png: stats = try self.writePNG(job)
            case .gif: stats = try self.writeGIF(job)
            }
            // Stopped during the last of the writing (or a still, which has no frames to stop
            // between): the file that was there stays.
            try self.checkCancelled()
            do {
                if FileManager.default.fileExists(atPath: output.path) {
                    _ = try FileManager.default.replaceItemAt(output, withItemAt: job.output)
                } else {
                    try FileManager.default.moveItem(at: job.output, to: output)
                }
            } catch {
                throw ExportError.writer(error.localizedDescription)
            }
            return stats
        }.value
    }

    /// What a render reads before drawing a frame: the recordings, the background, and where
    /// the trim and the cards put the video.
    fileprivate struct Scene {
        let media: MediaInput
        let extraMedia: [(track: DeviceTrack, media: MediaInput)]
        let background: ResolvedBackground
        let start: Double
        let seconds: Double
        let timing: CardTiming
        let backgroundVideo: LoopingFrameSource?
        let outerScreen: OuterScreenSource?
        let playback: ScenePlayback?
    }

    fileprivate static func load(footage: Footage, options: ExportOptions) async throws -> Scene {
        let media = try await MediaInput.load(footage, stillDuration: options.stillDuration, edits: options.edits).turned(options.crop.turns)
        let background = try BackgroundResolver.resolve(options.background, poster: media.poster)
        var extraMedia: [(track: DeviceTrack, media: MediaInput)] = []
        for track in options.extraTracks where !track.hidden {
            do {
                let loaded = try await MediaInput.load(track.url, stillDuration: track.duration, edits: track.edits)
                extraMedia.append((track, loaded))
            } catch {
                // Named, so the failure says which device's file to put back (or hide).
                throw ExportError.deviceTrack("Couldn't read “\(track.url.lastPathComponent)”, the recording on device “\(track.name)” (it was at \(track.url.path)). Put it back, or hide or delete that device.")
            }
        }
        let sceneDuration = max(media.duration, extraMedia.map { $0.track.start + $0.track.duration }.max() ?? 0)
        let start = max(0, min(options.start, sceneDuration))
        let end = min(options.end ?? sceneDuration, sceneDuration)
        guard end > start + 0.01 else { throw ExportError.reader("trim end must be after start") }
        var seconds = end - start
        if let cap = options.maxSeconds { seconds = min(seconds, cap) }
        var backgroundVideo: LoopingFrameSource?
        if let url = options.background.videoURL { backgroundVideo = try await LoopingFrameSource.open(url) }
        var outerScreen: OuterScreenSource?
        if options.style.deviceSize == .duo, let url = options.outerVideo {
            outerScreen = try? await OuterScreenSource.open(url)
        }
        var playback: ScenePlayback?
        if let scene = options.scene {
            // A blurred region is someone's private text: never show it for want of the blur.
            guard options.censors.isEmpty, options.extraTracks.allSatisfy({ $0.censors.isEmpty }) else {
                throw ExportError.reader("Blurred regions aren't drawn in a scene yet. Remove them, or take the recording out of the scene.")
            }
            playback = try await ScenePlayback.open(try ScenePack.load(scene.pack))
        }
        return Scene(media: media, extraMedia: extraMedia, background: background, start: start, seconds: seconds,
                     timing: options.cards.timing(content: seconds), backgroundVideo: backgroundVideo, outerScreen: outerScreen,
                     playback: playback)
    }

    fileprivate struct Job {
        let media: MediaInput
        let extraMedia: [(track: DeviceTrack, media: MediaInput)]
        let background: ResolvedBackground
        let start: Double
        /// The video's length (the trim).
        let seconds: Double
        /// Where the video sits in the output, with the cards around it.
        let timing: CardTiming
        let output: URL
        let options: ExportOptions
        let progress: (@Sendable (Double) -> Void)?
        let audio: AudioMix?
        /// Frames for a video background, looped from the output's start.
        let backgroundVideo: LoopingFrameSource?
        /// Synchronized outer cover display media for a foldable iPhone Duo.
        let outerScreen: OuterScreenSource?
        /// The pre-rendered scene the recordings play in (`ExportOptions.scene`).
        let playback: ScenePlayback?

        final class ExtraSources {
            private let items: [(track: DeviceTrack, source: FrameSource, trimStart: Double)]

            private let holdAt: Double?

            init(extraMedia: [(track: DeviceTrack, media: MediaInput)], trimStart: Double, holdAt: Double? = nil) throws {
                self.holdAt = holdAt
                var built: [(DeviceTrack, FrameSource, Double)] = []
                for (track, media) in extraMedia {
                    let src = try media.makeSource(start: max(0, track.sourceIn), seconds: max(0.1, track.duration))
                    built.append((track, src, trimStart))
                }
                items = built
            }

            /// Past the video's end at `holdAt` (output seconds), the last frame of a device that stays.
            func frames(at t: Double) throws -> [CVPixelBuffer?] {
                try items.map { track, source, trimStart in
                    let end = holdAt.map { $0 + trimStart }
                    let scene = end.map { track.stays(at: $0) ? min(t + trimStart, track.heldTime($0)) : t + trimStart } ?? t + trimStart
                    let local = scene - track.start
                    guard local >= -1e-4, local <= track.duration + 1e-4 else { return nil }
                    return try source.frame(at: max(0, min(local, track.duration)))
                }
            }

            func finish() {
                for (_, source, _) in items { source.finish() }
            }
        }

        /// Whether the devices stand on a desk (a see-through background has none).
        var onDesk: Bool { options.style.stage != .none && options.background != .transparent }
        var deskHold: Double { timing.deskHold(cards: options.cards, onDesk: onDesk) }

        func makeExtraSources() throws -> ExtraSources {
            try ExtraSources(extraMedia: extraMedia, trimStart: start - timing.lead,
                             holdAt: deskHold > 0 ? timing.contentEnd : nil)
        }

        /// The output's frames at `fps` that are written: all of them, or those in `options.window`.
        func frames(fps: Int) -> Range<Int> {
            let all = Int((timing.total * Double(fps)).rounded(.down))
            guard let w = options.window else { return 0..<all }
            let a = min(max(0, Int((w.lowerBound * Double(fps)).rounded(.down))), all)
            let b = min(max(a, Int((w.upperBound * Double(fps)).rounded(.down))), all)
            return a..<b
        }

        /// The recording's time (from the trim start) shown at output time `t`: held at the
        /// video's first frame under the intro and its last under the outro.
        func videoTime(_ t: Double) -> Double {
            guard timing.hasCards else { return t }
            return min(max(t - timing.lead, 0), max(0, seconds - 1.0 / 120))
        }

        /// Renders output time `t` (with motion blur over `frameDuration` when it's above 0),
        /// with extra devices and background video when present.
        func draw(_ renderer: FrameRenderer, t: Double, frameDuration: Double, input: CVPixelBuffer,
                  extras: [CVPixelBuffer?] = [], output: CVPixelBuffer) throws {
            if let playback {
                var sources: [(track: DeviceTrack, source: ScenePlayback.Source)] = []
                for (i, e) in extraMedia.enumerated() {
                    sources.append((e.track, .init(media: e.media, crop: e.track.crop, buffer: i < extras.count ? extras[i] : nil)))
                }
                try playback.draw(renderer, t: t, main: .init(media: media, crop: options.crop, buffer: input), extras: sources,
                                  options: options.scene, output: output)
                return
            }
            let bg = try backgroundVideo.map { try $0.frame(at: t) }
            let bgPtr = try bg.map(ioSurfacePointer) ?? 0
            // The cover screen's recording isn't cut with the video: it's read at the recording's
            // own time for this moment, so it stays in step past a cut, a freeze or a speed change.
            let edited = start + videoTime(t)
            let outerPb = try outerScreen.map { try $0.frame(at: max(0, (options.edits?.sourceTime(at: edited) ?? edited) + options.outerVideoOffset)) }
            let outerPtr = try outerPb.map(ioSurfacePointer) ?? 0
            let samples: UInt32 = frameDuration > 0 ? Exporter.motionBlurSamples : 1
            if extraMedia.isEmpty && outerPtr == 0 {
                try renderer.renderFrameWithBackground(t: t, frameDuration: frameDuration, maxSamples: samples,
                                                       inputSurface: ioSurfacePointer(input),
                                                       backgroundSurface: bgPtr,
                                                       outputSurface: ioSurfacePointer(output))
            } else {
                let extraPtrs: [UInt64] = try extras.map { pb in
                    guard let pb else { return 0 }
                    return try ioSurfacePointer(pb)
                }
                try renderer.renderFrameMultiDuo(t: t, frameDuration: frameDuration, maxSamples: samples,
                                                 inputSurface: ioSurfacePointer(input),
                                                 outerSurface: outerPtr,
                                                 extraSurfaces: extraPtrs,
                                                 backgroundSurface: bgPtr,
                                                 outputSurface: ioSurfacePointer(output))
            }
        }

        /// Downloads the photoreal room the desk is in, if it isn't here: the video is never
        /// drawn with another desk in its place. `stopped` throws once the export is stopped.
        func fetchRoom(_ stopped: @escaping @Sendable () throws -> Void = {}) async throws {
            guard playback == nil, Rooms.mayMiss(options.style) else { return }
            // Which room depends on the devices, which the renderer knows: a small one is asked.
            guard let room = try renderer(width: 64, height: 64, anyDesk: true).missingRoom() else { return }
            do {
                try await withThrowingTaskGroup(of: Void.self) { group in
                    group.addTask { try await Rooms.fetch(room) }
                    group.addTask {
                        while true {
                            try stopped()
                            try await Task.sleep(for: .milliseconds(200))
                        }
                    }
                    try await group.next()
                    group.cancelAll()
                }
            } catch let missing as Rooms.Unavailable {
                throw ExportError.room(missing.description)
            }
        }

        /// `anyDesk`: with the drawn desk if the room isn't here, only to ask about the scene.
        func renderer(width: Int, height: Int, tenBit: Bool = false, anyDesk: Bool = false) throws -> FrameRenderer {
            DeviceModels.configure()
            var settings = defaultRenderSettings(width: UInt32(width), height: UInt32(height), screenAspect: media.displayAspect)
            settings.inputQuarterTurns = media.quarterTurns
            settings.apply(crop: options.crop, displayAspect: media.displayAspect)
            settings.preset = options.motion
            background.apply(to: &settings)
            Bezels.prepare(deviceModel: options.style.deviceModel)
            settings.style = options.style
            if playback != nil {
                // The scene is the picture: no lens to blur it (there is no depth), and no second
                // helping of the looks it was rendered with.
                settings.style.lensBlur = 0
                settings.style.bloom = 0
                settings.style.vignette = 0
            }
            settings.style.motionDelay = Float(timing.lead)
            settings.style.bgLoop = Float(timing.total)
            settings.applyScroll(isStill: media.isStill, displayAspect: media.displayAspect, length: media.duration)
            settings.tenBit = tenBit
            let renderer = try FrameRenderer(settings: settings)
            if options.environment != nil { EnvironmentPicture.apply(options.environment, to: renderer) }
            if let rendered = ChromeRenderer.render(options.screenChrome, screenAspect: media.displayAspect, poster: media.poster) {
                renderer.setScreenChrome(width: rendered.width, height: rendered.height, rgba: rendered.rgba, contentRect: rendered.contentRect)
            }
            // Everything is timed from the video's start, which the intro moves `lead` in.
            let lead = timing.lead, origin = start - lead
            func moves(_ device: Bool) -> [CameraMove] {
                options.cameraShots.filter { device ? $0.movesMainDevice : !$0.isDevice }.map { var s = $0; s.start += lead; return s.move }
            }
            renderer.setCameraMoves(moves: moves(false))
            renderer.setDeviceMoves(moves: moves(true))
            // (Placed first: how far it's lowered goes by where it stands.)
            renderer.setPrimaryPlacement(posX: options.primaryPlacement.posX, posY: options.primaryPlacement.posY,
                                         posZ: options.primaryPlacement.posZ, scale: options.primaryPlacement.scale)
            // An outro over the app lowers the device under its words (on a desk, the camera rises).
            // Where the device stands under the card at the end (its own moves and the camera's on, the
            // camera settled there), for how far to drop it.
            let standing = options.cards.productStanding(timing: timing, tall: height > width * 6 / 5, deviceSide: options.style.deviceX, onDesk: onDesk) { trial in
                var trial = trial
                trial.start += lead
                if onDesk { renderer.setCameraMoves(moves: moves(false) + [trial.move]) } else { renderer.setDeviceMoves(moves: moves(true) + [trial.move]) }
                return CardSettings.bodyExtent(renderer.deviceOutlines(times: [timing.total - 0.05], aspect: Float(width) / Float(height)))?.top
            }
            let ending = options.cards.productEnding(timing: timing, tall: height > width * 6 / 5, deviceSide: options.style.deviceX, onDesk: onDesk,
                                                     device: standing, frame: CGSize(width: width, height: height)).map { s -> CameraMove in
                var s = s
                s.start += lead
                return s.move
            }
            let last = ending.map { [$0] } ?? []
            renderer.setCameraMoves(moves: moves(false) + (onDesk ? last : []))
            renderer.setDeviceMoves(moves: moves(true) + (onDesk ? [] : last))
            let hidden = options.edits?.hiddenRanges(trimStart: start, lead: lead) ?? (starts: [], ends: [])
            renderer.setPrimaryHidden(starts: hidden.starts, ends: hidden.ends)
            var transitions = options.edits?.deviceTransitions(from: start, to: start + seconds, lead: lead) ?? []
            if var handoff = MultiDeviceLayout.handoffTransition(primaryVisibleEnd: options.primaryVisibleEnd,
                                                                 trimStart: start, trimEnd: start + seconds) {
                handoff.at += lead
                transitions.append(handoff)
            }
            renderer.setTransitions(transitions: transitions)
            // Under an outro, and past its own end, the recording stands on a frame.
            renderer.setCensors(regions: options.censors.held(to: min(start + seconds, media.duration) - DeviceTrack.lastFrame))
            renderer.setHandSpans(spans: options.handSpans)
            renderer.setTyping(keys: options.typing)
            let shown = CardTiming.deviceShown(cards: options.cards, timing: timing, end: options.primaryVisibleEnd.map { $0 - origin })
            renderer.setPrimaryVisibleStart(start: shown.start)
            renderer.setPrimaryVisibleEnd(end: shown.end)
            renderer.setRotationMarkers(markers: options.rotationMarkers.map { $0.marker(trimStart: origin) })
            renderer.setFoldMarkers(markers: options.foldMarkers.playing(on: options.style.deviceSize).map { $0.marker(trimStart: origin) })
            if let outer = outerScreen {
                renderer.setOuterScreenInfo(screenAspect: outer.displayAspect, inputQuarterTurns: outer.quarterTurns)
            }
            if !extraMedia.isEmpty {
                renderer.setExtraDevices(devices: extraMedia.map { e in
                    e.track.layerConfig(media: e.media, trimStart: origin, baseStyle: options.style,
                                        frameAspect: Float(width) / Float(max(1, height)),
                                        moves: options.cameraShots.filter { $0.moves(track: e.track.id) }.map { var s = $0; s.start += lead; return s.move },
                                        rowStart: e.track.rowStart(in: options.extraTracks),
                                        held: deskHold > 0 ? (start + seconds, start + seconds + deskHold) : nil)
                })
            }
            let frame = CGSize(width: width, height: height)
            let palette = (background.top, background.bottom)
            var layers = TitleRenderer.titleLayers(options.titles, frame: frame, lead: lead)
            layers += CaptionRenderer.layers(track: options.captions, frame: frame, trimStart: start, palette: palette)
                .placed(in: timing)
            let screen = options.crop.rect.map { CGFloat($0) }
            layers += CalloutRenderer.layers(options.callouts, frame: frame, lead: lead,
                                             screen: CGRect(x: screen[0], y: screen[1], width: screen[2], height: screen[3]),
                                             screenAspect: CGFloat(media.displayAspect) * screen[2] / screen[3],
                                             firstIndex: layers.count)
            renderer.setHighlights(highlights: CalloutRenderer.highlights(options.callouts, lead: lead,
                                                                          screen: CGRect(x: screen[0], y: screen[1], width: screen[2], height: screen[3]),
                                                                          screenAspect: CGFloat(media.displayAspect) * screen[2] / screen[3]))
            // The cards cover the titles and captions under them; the mark goes over everything.
            layers += TitleRenderer.cardLayers(options.cards, frame: frame, timing: timing, palette: palette, deviceSide: options.style.deviceX,
                                               desk: onDesk ? options.style.stage : .none)
            if options.watermark {
                layers += Watermark.layers(frame: frame, length: timing.total, social: !options.aspect.isAppStore)
            }
            renderer.setOverlays(layers: layers)
            renderer.setTouches(tracks: options.touches.tracks, offset: origin, indicatorRadius: options.touches.indicatorRadius)
            renderer.setPointer(path: options.touches.pointer?.path, height: options.touches.pointer?.drawnHeight ?? 0)
            renderer.setScroll(track: options.touches.pointer?.scroll)
            if !anyDesk, playback == nil, let room = renderer.missingRoom() {
                throw ExportError.room("This desk's room (\(room)) can't be read. Delete it from \(Rooms.folder.path) and try again, or turn off Photoreal Room in the Scene inspector's Desk Stage.")
            }
            return renderer
        }
    }

    private static func elapsed(_ since: ContinuousClock.Instant) -> Double {
        let d = ContinuousClock.now - since
        return Double(d.components.seconds) + Double(d.components.attoseconds) * 1e-18
    }

    private func checkCancelled() throws {
        if isCancelled { throw ExportError.cancelled }
    }

    // MARK: MP4

    private func writeMovie(_ job: Job) throws -> ExportStats {
        let options = job.options
        let (w, h) = options.resolvedSize()
        let isHEVC = options.codec == .hevc
        let isProRes = options.codec == .prores4444
        let tenBit = isHEVC && options.tenBit
        let renderer = try job.renderer(width: w, height: h, tenBit: tenBit)
        let source = try job.media.makeSource(start: job.start, seconds: min(job.seconds, max(0.1, job.media.duration - job.start)))
        defer { source.finish() }
        let extraSources = try job.makeExtraSources()
        defer { extraSources.finish() }

        try? FileManager.default.removeItem(at: job.output)
        let writer = try AVAssetWriter(outputURL: job.output, fileType: isProRes ? .mov : .mp4)
        // Bits per pixel per frame, tuned so 4K60 lands near 40 Mb/s HEVC and 70 Mb/s H.264.
        // A photographed-looking scene has detail everywhere, where a studio backdrop is mostly flat.
        let bitsPerPixel = (isHEVC ? 0.08 : 0.14) * (job.playback != nil ? 2.5 : 1)
        let bitrate = min(Int(Double(w * h * options.fps) * bitsPerPixel), options.maxBitrate ?? .max)
        var settings: [String: Any] = [
            AVVideoCodecKey: isProRes ? AVVideoCodecType.proRes4444 : isHEVC ? AVVideoCodecType.hevc : AVVideoCodecType.h264,
            AVVideoWidthKey: w,
            AVVideoHeightKey: h,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
            AVVideoCompressionPropertiesKey: {
                var p: [String: Any] = [
                    AVVideoAverageBitRateKey: bitrate,
                    AVVideoExpectedSourceFrameRateKey: options.fps,
                    AVVideoMaxKeyFrameIntervalKey: options.fps * 2,
                ]
                if tenBit { p[AVVideoProfileLevelKey] = kVTProfileLevel_HEVC_Main10_AutoLevel as String }
                return p
            }(),
        ]
        // ProRes has fixed data rates per resolution: no bitrate or keyframe settings.
        if isProRes { settings.removeValue(forKey: AVVideoCompressionPropertiesKey) }
        let writerInput = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        writerInput.expectsMediaDataInRealTime = false
        var attrs = ioSurfaceBGRAAttributes
        if tenBit { attrs[kCVPixelBufferPixelFormatTypeKey as String] = kCVPixelFormatType_64RGBAHalf }
        attrs[kCVPixelBufferWidthKey as String] = w
        attrs[kCVPixelBufferHeightKey as String] = h
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: writerInput, sourcePixelBufferAttributes: attrs)
        writer.add(writerInput)
        let audioWriter = try job.audio.map { try AudioWriter(mix: $0, window: options.window) }
        if let audioWriter { writer.add(audioWriter.input) }
        guard writer.startWriting() else { throw ExportError.writer(writer.error?.localizedDescription ?? "start failed") }
        // Leaving early (stopped, or anything below failing) stops the writer and the audio feeding it.
        var finished = false
        defer {
            if !finished {
                audioWriter?.cancel()
                writer.cancelWriting()
            }
        }
        writer.startSession(atSourceTime: .zero)
        try audioWriter?.start()
        guard let pool = adaptor.pixelBufferPool else { throw ExportError.writer("no pixel buffer pool") }

        var stats = ExportStats()
        let wallStart = ContinuousClock.now
        let frames = job.frames(fps: options.fps)
        let frameCount = frames.count
        for i in frames {
            try checkCancelled()
            let t = Double(i) / Double(options.fps)
            var mark = ContinuousClock.now
            let input = try source.frame(at: job.videoTime(t))
            let extras = try extraSources.frames(at: t)
            stats.decodeSeconds += Self.elapsed(mark)

            var outBuffer: CVPixelBuffer?
            let status = CVPixelBufferPoolCreatePixelBuffer(nil, pool, &outBuffer)
            guard status == kCVReturnSuccess, let outBuffer else { throw ExportError.pixelBuffer("pool status \(status)") }
            // The renderer writes sRGB-encoded Rec. 709-primaries values; say so, so the encoder's
            // RGB-to-YCbCr conversion doesn't guess.
            CVBufferSetAttachment(outBuffer, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2, .shouldPropagate)
            CVBufferSetAttachment(outBuffer, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2, .shouldPropagate)
            CVBufferSetAttachment(outBuffer, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate)

            mark = ContinuousClock.now
            try job.draw(renderer, t: t, frameDuration: 1 / Double(options.fps), input: input, extras: extras, output: outBuffer)
            stats.renderSeconds += Self.elapsed(mark)

            mark = ContinuousClock.now
            while !writerInput.isReadyForMoreMediaData {
                if writer.status == .failed { throw ExportError.writer(writer.error?.localizedDescription ?? "failed") }
                try checkCancelled()
                Thread.sleep(forTimeInterval: 0.0002)
            }
            stats.encodeWaitSeconds += Self.elapsed(mark)
            let pts = CMTime(value: CMTimeValue(i - frames.lowerBound), timescale: CMTimeScale(options.fps))
            guard adaptor.append(outBuffer, withPresentationTime: pts) else {
                throw ExportError.writer(writer.error?.localizedDescription ?? "append failed")
            }
            stats.frames += 1
            if i % 30 == 0 { job.progress?(Double(i - frames.lowerBound) / Double(max(1, frameCount))) }
        }

        let mark = ContinuousClock.now
        writerInput.markAsFinished()
        audioWriter?.wait()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        stats.finishSeconds = Self.elapsed(mark)
        if writer.status != .completed { throw ExportError.writer(writer.error?.localizedDescription ?? "finish failed") }
        finished = true
        stats.wallSeconds = Self.elapsed(wallStart)
        stats.outputSeconds = Double(stats.frames) / Double(options.fps)
        job.progress?(1)
        return stats
    }

    // MARK: PNG

    /// Most sub-frames averaged for one exported frame's motion blur (only fast moves use them all).
    static let motionBlurSamples: UInt32 = 16

    private func writePNG(_ job: Job) throws -> ExportStats {
        let (w, h) = job.options.resolvedSize()
        let renderer = try job.renderer(width: w, height: h)
        let source = try job.media.makeSource(start: job.start, seconds: min(job.seconds, max(0.1, job.media.duration - job.start)))
        defer { source.finish() }
        let extraSources = try job.makeExtraSources()
        defer { extraSources.finish() }
        let wallStart = ContinuousClock.now
        // Default: the video's final pose, one frame before it ends (before the outro card
        // starts to arrive over it).
        let t = job.options.stillTime.map { min(max(0, $0), max(0, job.timing.total - 1.0 / 60)) }
            ?? max(0, (job.timing.outro > 0 ? job.timing.outroStart : job.timing.contentEnd) - 1.0 / 60)
        guard let out = makeIOSurfaceBuffer(width: w, height: h) else { throw ExportError.pixelBuffer("no output buffer") }
        try job.draw(renderer, t: t, frameDuration: 0, input: try source.frame(at: job.videoTime(t)), extras: try extraSources.frames(at: t), output: out)
        guard let image = cgImage(out) else { throw ExportError.pixelBuffer("cannot read frame") }
        try writeImage(image, to: job.output, type: UTType.png)
        var stats = ExportStats()
        stats.frames = 1
        stats.wallSeconds = Self.elapsed(wallStart)
        job.progress?(1)
        return stats
    }

    // MARK: GIF

    private func writeGIF(_ job: Job) throws -> ExportStats {
        let options = job.options
        let wallStart = ContinuousClock.now
        let full = options.resolvedSize(.hd1080)
        let fps = min(max(options.gifFPS, 10), 30)
        var width = min(options.gifWidth, full.width)
        var stats = ExportStats()
        // Shrink until the file fits the size cap (at most four attempts).
        for attempt in 0..<4 {
            let height = Int((Double(width) * Double(full.height) / Double(full.width) / 2).rounded()) * 2
            let renderer = try job.renderer(width: width, height: height)
            let source = try job.media.makeSource(start: job.start, seconds: min(job.seconds, max(0.1, job.media.duration - job.start)))
            defer { source.finish() }
            let extraSources = try job.makeExtraSources()
            defer { extraSources.finish() }
            guard let out = makeIOSurfaceBuffer(width: width, height: height),
                  let dest = CGImageDestinationCreateWithURL(job.output as CFURL, UTType.gif.identifier as CFString,
                                                             job.frames(fps: fps).count, nil) else {
                throw ExportError.writer("cannot create GIF")
            }
            CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
            let frameProps = [kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFDelayTime: 1.0 / Double(fps),
                kCGImagePropertyGIFUnclampedDelayTime: 1.0 / Double(fps),
            ]] as CFDictionary
            let frames = job.frames(fps: fps)
            let frameCount = frames.count
            for i in frames {
                try checkCancelled()
                let t = Double(i) / Double(fps)
                try job.draw(renderer, t: t, frameDuration: 1 / Double(fps), input: try source.frame(at: job.videoTime(t)), extras: try extraSources.frames(at: t), output: out)
                guard let image = cgImage(out).flatMap(orderedDither) else { throw ExportError.pixelBuffer("cannot read frame") }
                CGImageDestinationAddImage(dest, image, frameProps)
                job.progress?((Double(attempt) + Double(i - frames.lowerBound) / Double(max(1, frameCount))) / Double(attempt + 1) * 0.98)
            }
            guard CGImageDestinationFinalize(dest) else { throw ExportError.writer("GIF encoding failed") }
            stats.frames = frameCount
            let size = (try? FileManager.default.attributesOfItem(atPath: job.output.path)[.size] as? Int) ?? 0
            if size <= options.gifMaxBytes || width <= 320 { break }
            width = max(320, Int(Double(width) * 0.75) / 2 * 2)
        }
        stats.outputSeconds = Double(job.frames(fps: fps).count) / Double(fps)
        stats.wallSeconds = Self.elapsed(wallStart)
        job.progress?(1)
        return stats
    }

    private let ciContext = CIContext(options: [.cacheIntermediates: false])

    /// GIF frames get at most 256 colours, which bands smooth gradients. An 8x8 Bayer offset of
    /// about +-1.5 palette steps breaks the bands up; being a fixed pattern, it stays still between
    /// frames and compresses well.
    private func orderedDither(_ image: CGImage) -> CGImage? {
        let bayer: [Int] = [0, 32, 8, 40, 2, 34, 10, 42, 48, 16, 56, 24, 50, 18, 58, 26,
                            12, 44, 4, 36, 14, 46, 6, 38, 60, 28, 52, 20, 62, 30, 54, 22,
                            3, 35, 11, 43, 1, 33, 9, 41, 51, 19, 59, 27, 49, 17, 57, 25,
                            15, 47, 7, 39, 13, 45, 5, 37, 63, 31, 55, 23, 61, 29, 53, 21]
        let w = image.width, h = image.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let data = ctx.data else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let px = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
        let strength = 12 // total spread in 8-bit levels
        for y in 0..<h {
            let row = (y & 7) * 8
            for x in 0..<w {
                let o = bayer[row + (x & 7)] * strength / 64 - strength / 2
                let i = (y * w + x) * 4
                for c in 0..<3 { px[i + c] = UInt8(clamping: Int(px[i + c]) + o) }
            }
        }
        return ctx.makeImage()
    }

    private func cgImage(_ pb: CVPixelBuffer) -> CGImage? {
        ciContext.createCGImage(CIImage(cvPixelBuffer: pb),
                                from: CGRect(x: 0, y: 0, width: CVPixelBufferGetWidth(pb), height: CVPixelBufferGetHeight(pb)),
                                format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
    }

    private func writeImage(_ image: CGImage, to url: URL, type: UTType) throws {
        try? FileManager.default.removeItem(at: url)
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else {
            throw ExportError.writer("cannot write \(url.lastPathComponent)")
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { throw ExportError.writer("cannot write \(url.lastPathComponent)") }
    }
}

// MARK: - Stills

/// A video's frames as pictures, and where its device is, without writing a file: what an agent
/// looks at to judge a video (bezelcut-mcp's render_frame and render_contact_sheet). Drawn as an
/// export draws them: the same renderer, set up the same way.
public final class FrameStills: @unchecked Sendable {
    private let job: Exporter.Job
    private let lock = NSLock()
    private var renderers: [String: FrameRenderer] = [:]
    private let context = CIContext(options: [.cacheIntermediates: false])

    /// Where the video sits in the output, with the cards around it.
    public var timing: CardTiming { job.timing }
    /// A screenshot, not a recording.
    public var isStill: Bool { job.media.isStill }
    /// The recording's length as edited (the trim's out point can be no later).
    public var length: Double { job.media.duration }
    /// The recording's shape as shown (width / height), before a crop.
    public var displayAspect: CGFloat { CGFloat(job.media.displayAspect) }

    public init(footage: Footage, options: ExportOptions) async throws {
        let scene = try await Exporter.load(footage: footage, options: options)
        job = Exporter.Job(media: scene.media, extraMedia: scene.extraMedia, background: scene.background, start: scene.start,
                           seconds: scene.seconds, timing: scene.timing, output: URL(fileURLWithPath: "/dev/null"),
                           options: options, progress: nil, audio: nil, backgroundVideo: scene.backgroundVideo, outerScreen: scene.outerScreen,
                           playback: scene.playback)
        try await job.fetchRoom()
    }

    /// The frames at `times` (seconds of the output, the cards included), each `width` × `height`.
    /// The scene is framed for that shape, so another shape than the options' shows the video
    /// as it would be exported in it.
    public func images(at times: [Double], width: Int, height: Int) throws -> [CGImage] {
        guard !times.isEmpty else { return [] }
        lock.lock(); defer { lock.unlock() }
        let renderer = try renderer(width: width, height: height)
        let last = max(0, job.timing.total - 1.0 / 60)
        let clamped = times.map { min(max(0, $0), last) }
        let order = clamped.indices.sorted { clamped[$0] < clamped[$1] }
        // Read forward from a little before the first: one pass through the recording.
        let from = max(0, job.videoTime(clamped[order[0]]) - 0.25)
        let source = try job.media.makeSource(start: job.start + from,
                                              seconds: max(0.1, min(job.seconds - from, job.media.duration - job.start - from)))
        defer { source.finish() }
        let extras = try job.makeExtraSources()
        defer { extras.finish() }
        var images = [CGImage?](repeating: nil, count: times.count)
        for i in order {
            let t = clamped[i]
            guard let out = makeIOSurfaceBuffer(width: width, height: height) else { throw ExportError.pixelBuffer("no output buffer") }
            try job.draw(renderer, t: t, frameDuration: 0, input: try source.frame(at: max(0, job.videoTime(t) - from)),
                         extras: try extras.frames(at: t), output: out)
            guard let image = context.createCGImage(CIImage(cvPixelBuffer: out), from: CGRect(x: 0, y: 0, width: width, height: height),
                                                    format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)) else {
                throw ExportError.pixelBuffer("cannot read frame")
            }
            images[i] = image
        }
        return images.compactMap { $0 }
    }

    /// Where the device is at `times` (seconds of the video from its in point, as titles are
    /// timed) in a frame of `aspect`'s shape. A time when it isn't shown has no sample.
    public func deviceSamples(at times: [Double], aspect: OutputAspect, customSize: CustomExportSize? = nil) throws -> [DeviceSample] {
        guard !times.isEmpty else { return [] }
        lock.lock(); defer { lock.unlock() }
        // Any renderer of the scene will do: the outline is worked out for the shape asked.
        let renderer = try renderers.values.first ?? renderer(width: 160, height: 90)
        let size = aspect.size(.hd1080, custom: customSize ?? job.options.customSize)
        let n = renderer.deviceOutlines(times: times.map { max(0, $0 + job.timing.lead) }, aspect: Float(size.width) / Float(size.height))
        guard n.count == times.count * 16 else { return [] }
        return times.enumerated().compactMap { i, t in
            var p: [CGPoint] = []
            for k in 0..<8 {
                let x = CGFloat(n[i * 16 + k * 2]), y = CGFloat(n[i * 16 + k * 2 + 1])
                if x.isFinite && y.isFinite { p.append(CGPoint(x: x, y: y)) }
            }
            return p.count == 8 ? DeviceSample(time: t, screen: Array(p[0..<4]), body: Array(p[4..<8])) : nil
        }
    }

    /// The point of the device's screen (0...1) under frame position (x, y) (0...1) of a frame of
    /// `aspect`'s shape, at `t` seconds of the video from its in point; nil where the screen isn't.
    public func screenPoint(at t: Double, x: Float, y: Float, aspect: OutputAspect, customSize: CustomExportSize? = nil) throws -> CGPoint? {
        lock.lock(); defer { lock.unlock() }
        // The camera is worked out for the renderer's own shape: a small one in this shape.
        let full = aspect.size(.hd1080, custom: customSize ?? job.options.customSize)
        let renderer = try renderer(width: max(2, full.width / 8 / 2 * 2), height: max(2, full.height / 8 / 2 * 2))
        guard let p = renderer.screenPoint(t: max(0, t + job.timing.lead), x: x, y: y), p.count == 2 else { return nil }
        return CGPoint(x: CGFloat(p[0]), y: CGFloat(p[1]))
    }

    /// Small pictures of what the recording shows at `times` (seconds of the recording as edited,
    /// so a video time plus the in point): a screenshot's picture for every time. nil where one
    /// couldn't be made.
    public func recordingFrames(at times: [Double], maxSize: CGFloat = 240) async -> [CGImage?] {
        switch job.media.kind {
        case .still(let image):
            let turned = CropSettings.turn(image, by: job.media.extraTurns)
            return times.map { _ in turned }
        case .video(let asset, _):
            let gen = AVAssetImageGenerator(asset: asset)
            gen.appliesPreferredTrackTransform = true
            gen.maximumSize = CGSize(width: maxSize, height: maxSize)
            gen.requestedTimeToleranceBefore = CMTime(seconds: 0.05, preferredTimescale: 600)
            gen.requestedTimeToleranceAfter = CMTime(seconds: 0.05, preferredTimescale: 600)
            let end = max(0, job.media.duration - 0.05)
            func key(_ t: CMTime) -> Int { Int((t.seconds * 1000).rounded()) }
            let requests = times.map { CMTime(seconds: min(max(0, $0), end), preferredTimescale: 600) }
            var byTime: [Int: CGImage] = [:]
            for await result in gen.images(for: requests) {
                if let img = try? result.image { byTime[key(result.requestedTime)] = img }
            }
            let turns = job.media.extraTurns
            return requests.map { byTime[key($0)].map { CropSettings.turn($0, by: turns) } }
        }
    }

    /// The frames at `times` (seconds of the output) laid out `columns` across, each `cellWidth`
    /// wide in the shape `aspect`, with the time it shows under each (as `label` words it).
    public func contactSheet(at times: [Double], aspect: OutputAspect, customSize: CustomExportSize? = nil, columns: Int, cellWidth: Int,
                             label: (Double) -> String) throws -> CGImage {
        let full = aspect.size(.hd1080, custom: customSize ?? job.options.customSize)
        let w = max(32, cellWidth / 2 * 2)
        let h = max(32, Int((Double(w) * Double(full.height) / Double(full.width) / 2).rounded()) * 2)
        let frames = try images(at: times, width: w, height: h)
        let cols = max(1, min(columns, frames.count)), rows = (frames.count + cols - 1) / cols
        let gap = max(6, w / 50), strip = max(18, w / 14)
        let width = cols * w + (cols + 1) * gap, height = rows * (h + strip) + (rows + 1) * gap
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw ExportError.pixelBuffer("cannot make contact sheet")
        }
        ctx.setFillColor(CGColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let font = CTFontCreateUIFontForLanguage(.system, CGFloat(strip) * 0.62, nil)
        for (i, frame) in frames.enumerated() {
            let col = i % cols, row = i / cols
            // CoreGraphics counts y from the bottom: the first row goes at the top.
            let x = gap + col * (w + gap)
            let top = height - gap - row * (h + strip + gap)
            ctx.draw(frame, in: CGRect(x: x, y: top - h, width: w, height: h))
            let text = NSAttributedString(string: label(times[i]), attributes: [
                kCTFontAttributeName as NSAttributedString.Key: font as Any,
                kCTForegroundColorAttributeName as NSAttributedString.Key: CGColor(gray: 0.86, alpha: 1),
            ])
            let line = CTLineCreateWithAttributedString(text)
            ctx.textPosition = CGPoint(x: CGFloat(x) + 2, y: CGFloat(top - h - strip) + CGFloat(strip) * 0.3)
            CTLineDraw(line, ctx)
        }
        guard let sheet = ctx.makeImage() else { throw ExportError.pixelBuffer("cannot make contact sheet") }
        return sheet
    }

    private func renderer(width: Int, height: Int) throws -> FrameRenderer {
        let key = "\(width)x\(height)"
        if let r = renderers[key] { return r }
        let r = try job.renderer(width: width, height: height)
        renderers[key] = r
        return r
    }
}

extension CGImage {
    /// The picture as PNG.
    public func pngData() -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, self, nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }
}
