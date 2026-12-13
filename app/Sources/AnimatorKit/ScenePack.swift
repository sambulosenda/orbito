import AVFoundation
import AnimatorBindings
import CoreVideo
import Foundation

/// A shot of a pre-rendered scene: a room rendered offline with a moving camera and dark screens,
/// which recordings are put on frame by frame (the renderer's `renderFrameScene`).
///
/// A pack is a folder (`scenes/pack_shot.sh` makes it):
///   plate.mp4   the room, in its finished colours
///   matte.mp4   how much of each pixel is screen: one grey picture per screen, stacked
///   spill.mp4   the glow a white screen adds to the room: one picture per screen, side by side
///   shot.json   size, frame rate and, per frame, where each screen's corners are
public struct ScenePack: Sendable, Equatable {
    public struct Screen: Sendable, Equatable {
        /// "display", "phone": what the screen is.
        public let id: String
        /// Its shape, width / height.
        public let aspect: Float
        /// The gain of its glow on the room.
        public let spillGain: Float
        /// Per frame, where the picture's top-left, top-right, bottom-right and bottom-left
        /// corners sit: eight numbers (x then y each), fractions of the frame from its top left.
        public let corners: [[Float]]
    }

    public let folder: URL
    public let shot: String
    public let width: Int
    public let height: Int
    public let fps: Int
    public let frames: Int
    public let screens: [Screen]
    public let plate: URL
    public let matte: URL
    public let spill: URL?

    /// How long the camera moves for; past it the last frame holds.
    public var duration: Double { Double(frames) / Double(fps) }
    public var aspect: Double { Double(width) / Double(height) }
    public var isPortrait: Bool { height > width }
    /// A small picture of the shot, for a picker.
    public var poster: URL { folder.appendingPathComponent("poster.jpg") }

    private struct File: Decodable {
        struct Screen: Decodable {
            let id: String
            let aspect: Float
            let spill_gain: Float?
            let corners: [[[Float]]]
        }
        struct Named: Decodable { let file: String }
        let version: Int
        let shot: String
        let width: Int
        let height: Int
        let fps: Int
        let frames: Int
        let plate: String
        let matte: Named
        let spill: Named?
        let screens: [Screen]
    }

    /// Reads the pack in `folder`.
    public static func load(_ folder: URL) throws -> ScenePack {
        let json = folder.appendingPathComponent("shot.json")
        guard FileManager.default.fileExists(atPath: json.path) else {
            let name = folder.deletingLastPathComponent().lastPathComponent + "/" + folder.lastPathComponent
            throw ExportError.reader("The scene “\(name)” isn't on this Mac yet. Download it under Scene › Rendered Scene, or turn the scene off.")
        }
        let file: File
        do {
            file = try JSONDecoder().decode(File.self, from: Data(contentsOf: json))
        } catch {
            throw ExportError.reader("the scene at \(folder.path) can't be read (\(json.lastPathComponent): \(error.localizedDescription))")
        }
        guard file.version == 1 else {
            throw ExportError.reader("the scene at \(folder.path) was made for a newer Bezelcut (version \(file.version))")
        }
        guard file.frames > 0, file.fps > 0, file.width > 0, file.height > 0, !file.screens.isEmpty else {
            throw ExportError.reader("the scene at \(folder.path) is empty")
        }
        let screens = try file.screens.map { s -> Screen in
            guard s.corners.count == file.frames, s.corners.allSatisfy({ $0.count == 4 && $0.allSatisfy { $0.count == 2 } }) else {
                throw ExportError.reader("the scene at \(folder.path) has no corners for some frames of its \(s.id)")
            }
            return Screen(id: s.id, aspect: s.aspect, spillGain: s.spill_gain ?? 0, corners: s.corners.map { $0.flatMap { $0 } })
        }
        return ScenePack(folder: folder, shot: file.shot, width: file.width, height: file.height, fps: file.fps,
                         frames: file.frames, screens: screens,
                         plate: folder.appendingPathComponent(file.plate),
                         matte: folder.appendingPathComponent(file.matte.file),
                         spill: file.spill.map { folder.appendingPathComponent($0.file) })
    }

    /// The pack's frame shown at `t` seconds: the last one from the end of the camera's move on.
    public func frameIndex(at t: Double) -> Int {
        min(frames - 1, max(0, Int((t * Double(fps) + 1e-3).rounded(.down))))
    }

    /// The screens in the order recordings of these shapes go on them: each recording takes the
    /// free screen closest to its shape (a phone recording the phone, a Mac's the display).
    /// `preferred` names the screen the first recording takes, when the pack has it.
    public func screenOrder(for aspects: [Float], preferred: String? = nil) -> [Int] {
        var free = Array(screens.indices)
        var out: [Int] = []
        for (n, aspect) in aspects.enumerated() {
            guard !free.isEmpty else { break }
            var pick = free.min { abs(log(screens[$0].aspect / aspect)) < abs(log(screens[$1].aspect / aspect)) }!
            if n == 0, let preferred, let named = free.first(where: { screens[$0].id == preferred }) { pick = named }
            out.append(pick)
            free.removeAll { $0 == pick }
        }
        return out
    }

    /// The part of the plate an output of shape `aspect` (width / height) shows: all of it when
    /// the shapes match, else the widest or tallest part that fits, kept over the screen `around`.
    public func view(for aspect: Double, around screen: Int?, at t: Double) -> [Float] {
        let own = self.aspect
        guard abs(aspect / own - 1) > 0.005 else { return [0, 0, 1, 1] }
        var centre: (x: Float, y: Float) = (0.5, 0.5)
        if let screen, screens.indices.contains(screen) {
            let c = screens[screen].corners[frameIndex(at: t)]
            centre = ((c[0] + c[2] + c[4] + c[6]) / 4, (c[1] + c[3] + c[5] + c[7]) / 4)
        }
        if aspect < own {
            let w = Float(aspect / own)
            return [min(max(centre.x - w / 2, 0), 1 - w), 0, w, 1]
        }
        let h = Float(own / aspect)
        return [0, min(max(centre.y - h / 2, 0), 1 - h), 1, h]
    }
}

/// How a project uses a scene pack.
public struct SceneOptions: Sendable, Equatable, Codable {
    /// The pack's folder.
    public var pack: URL
    /// Screen brightness: at 1 a recording's white is the frame's white; a little under leaves
    /// room for the room's reflections on the glass.
    public var brightness: Float = 0.9
    /// The screen the main recording goes on ("display", "phone"); nil picks by its shape.
    public var mainScreen: String? = nil

    public init(pack: URL, brightness: Float = 0.9, mainScreen: String? = nil) {
        self.pack = pack
        self.brightness = brightness
        self.mainScreen = mainScreen
    }
}

/// One of a pack's videos, by time: read forward as an export does, restarted where a scrub
/// lands, and held at its last frame past the end.
final class HeldVideo: @unchecked Sendable {
    private let asset: AVAsset
    private let track: AVAssetTrack
    private let frames: Int
    private let fps: Int
    private var reader: AVAssetReader?
    private var output: AVAssetReaderTrackOutput?
    private var current: CMSampleBuffer?
    private var next: CMSampleBuffer?
    private var last = -1
    private let lock = NSLock()

    init(url: URL, frames: Int, fps: Int) async throws {
        asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw ExportError.reader("\(url.lastPathComponent) has no video (in the scene at \(url.deletingLastPathComponent().path))")
        }
        self.track = track
        self.frames = frames
        self.fps = fps
    }

    private func restart(at index: Int) throws {
        reader?.cancelReading()
        let r = try AVAssetReader(asset: asset)
        r.timeRange = CMTimeRange(start: CMTime(value: CMTimeValue(index), timescale: CMTimeScale(fps)), duration: .positiveInfinity)
        let o = AVAssetReaderTrackOutput(track: track, outputSettings: ioSurfaceBGRAAttributes)
        o.alwaysCopiesSampleData = false
        r.add(o)
        guard r.startReading() else { throw ExportError.reader(r.error?.localizedDescription ?? "the scene's video didn't open") }
        reader = r
        output = o
        current = o.copyNextSampleBuffer()
        next = o.copyNextSampleBuffer()
    }

    /// The picture of frame `index` (the last frame's past the end).
    func frame(_ index: Int) throws -> CVPixelBuffer {
        lock.lock()
        defer { lock.unlock() }
        let index = min(max(index, 0), frames - 1)
        // Forward a little: read on. Back, or far ahead: start again there.
        if reader == nil || index < last || index > last + 2 * fps { try restart(at: index) }
        last = index
        let t = (Double(index) + 0.5) / Double(fps)
        while let n = next, CMSampleBufferGetPresentationTimeStamp(n).seconds <= t {
            current = n
            next = output?.copyNextSampleBuffer()
        }
        guard let pb = current.flatMap(CMSampleBufferGetImageBuffer) else {
            throw ExportError.reader(reader?.error?.localizedDescription ?? "the scene's video has no picture at frame \(index)")
        }
        return pb
    }

    deinit { reader?.cancelReading() }
}

/// A scene pack's pictures for any time.
public final class ScenePlayback: @unchecked Sendable {
    public struct Frame {
        public let plate: CVPixelBuffer
        public let matte: CVPixelBuffer
        public let spill: CVPixelBuffer?
        /// The pack's frame these are: `ScenePack.Screen.corners[index]` go with them.
        public let index: Int
    }

    /// A recording's picture for one frame.
    public struct Recording {
        /// nil: nothing to show at this moment (its screen stays dark).
        public var buffer: CVPixelBuffer?
        /// Clockwise quarter turns that bring it upright.
        public var quarterTurns: UInt32
        /// The part of it shown: x, y, width, height as fractions of the upright picture.
        public var crop: [Float]

        public init(buffer: CVPixelBuffer?, quarterTurns: UInt32 = 0, crop: [Float] = [0, 0, 1, 1]) {
            self.buffer = buffer
            self.quarterTurns = quarterTurns
            self.crop = crop
        }
    }

    public let pack: ScenePack
    private let plate: HeldVideo
    private let matte: HeldVideo
    private let spill: HeldVideo?

    public static func open(_ pack: ScenePack) async throws -> ScenePlayback {
        let spill: HeldVideo?
        if let url = pack.spill { spill = try await HeldVideo(url: url, frames: pack.frames, fps: pack.fps) } else { spill = nil }
        return ScenePlayback(pack: pack,
                             plate: try await HeldVideo(url: pack.plate, frames: pack.frames, fps: pack.fps),
                             matte: try await HeldVideo(url: pack.matte, frames: pack.frames, fps: pack.fps),
                             spill: spill)
    }

    private init(pack: ScenePack, plate: HeldVideo, matte: HeldVideo, spill: HeldVideo?) {
        self.pack = pack
        self.plate = plate
        self.matte = matte
        self.spill = spill
    }

    public func frame(at t: Double) throws -> Frame {
        let i = pack.frameIndex(at: t)
        return Frame(plate: try plate.frame(i), matte: try matte.frame(i), spill: try spill?.frame(i), index: i)
    }

    /// A recording handed to `draw(_:t:main:extras:options:output:)`: its media, how it is
    /// cropped, and its picture now (nil: not on at this moment).
    public struct Source {
        public var media: MediaInput
        public var crop: CropSettings
        public var buffer: CVPixelBuffer?

        public init(media: MediaInput, crop: CropSettings, buffer: CVPixelBuffer?) {
            self.media = media
            self.crop = crop
            self.buffer = buffer
        }

        /// Its shape as shown, width / height.
        var aspect: Float { media.displayAspect * crop.rect[2] / max(crop.rect[3], 1e-3) }
    }

    /// Draws output time `t` of the scene with a project's recordings on its screens: the main
    /// one, then each row of extra device tracks (clips one device plays in turn share a
    /// screen). Face cams have no screen here. The export and the preview both draw with this.
    public func draw(_ renderer: FrameRenderer, t: Double, main: Source, extras: [(track: DeviceTrack, source: Source)],
                     options: SceneOptions?, output: CVPixelBuffer) throws {
        var rows: [(key: UUID, shape: Float, shown: Source?)] = []
        for (track, source) in extras where !track.isFaceCam && !track.hidden {
            let key = track.lane ?? track.id
            if let r = rows.firstIndex(where: { $0.key == key }) {
                if rows[r].shown == nil, source.buffer != nil { rows[r].shown = source }
            } else {
                rows.append((key, source.aspect, source.buffer != nil ? source : nil))
            }
        }
        func recording(_ s: Source?) -> Recording {
            Recording(buffer: s?.buffer, quarterTurns: s?.media.quarterTurns ?? 0, crop: s?.crop.rect ?? [0, 0, 1, 1])
        }
        try draw(renderer, t: t, recordings: [recording(main)] + rows.map { recording($0.shown) },
                 order: pack.screenOrder(for: [main.aspect] + rows.map(\.shape), preferred: options?.mainScreen),
                 brightness: options?.brightness ?? 0.9, output: output)
    }

    /// Draws output time `t` of the scene with `recordings` on its screens: `recordings[n]` goes
    /// on the pack's screen `order[n]` (see `ScenePack.screenOrder(for:preferred:)`); a screen with
    /// none stays dark.
    public func draw(_ renderer: FrameRenderer, t: Double, recordings: [Recording], order: [Int], brightness: Float,
                     output: CVPixelBuffer) throws {
        let f = try frame(at: t)
        var onScreen = [Int: Recording]()
        for (n, screen) in order.enumerated() where n < recordings.count && recordings[n].buffer != nil {
            onScreen[screen] = recordings[n]
        }
        let screens = try pack.screens.enumerated().map { i, s in
            SceneScreen(surface: try onScreen[i]?.buffer.map(ioSurfacePointer) ?? 0,
                        corners: s.corners[f.index], aspect: s.aspect, spillGain: s.spillGain,
                        quarterTurns: onScreen[i]?.quarterTurns ?? 0, crop: onScreen[i]?.crop ?? [0, 0, 1, 1])
        }
        let outputAspect = Double(CVPixelBufferGetWidth(output)) / Double(max(1, CVPixelBufferGetHeight(output)))
        try renderer.renderFrameScene(t: t, plateSurface: ioSurfacePointer(f.plate), matteSurface: ioSurfacePointer(f.matte),
                                      spillSurface: try f.spill.map(ioSurfacePointer) ?? 0, screens: screens,
                                      brightness: brightness, view: pack.view(for: outputAspect, around: order.first, at: t),
                                      outputSurface: ioSurfacePointer(output))
    }
}
