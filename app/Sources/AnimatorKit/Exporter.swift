import AVFoundation
import AnimatorBindings
import CoreVideo
import Foundation
@_exported import AnimatorBindings

/// Output quality tier. For the social aspects, the short edge is 2160 (4k) or 1080 (1080p).
public enum OutputPreset: String, CaseIterable, Sendable {
    case uhd4k = "4k"
    case hd1080 = "1080p"

    var shortEdge: Int { self == .uhd4k ? 2160 : 1080 }
}

/// Output shape. App Store preview sizes are fixed and ignore the quality tier.
public enum OutputAspect: String, CaseIterable, Sendable {
    case landscape = "16:9"
    case portrait = "9:16"
    case social = "4:5"
    case square = "1:1"
    case appStore886 = "appstore-886x1920"
    case appStore1080 = "appstore-1080x1920"

    public var isAppStore: Bool { self == .appStore886 || self == .appStore1080 }

    public func size(_ quality: OutputPreset) -> (width: Int, height: Int) {
        let s = quality.shortEdge
        switch self {
        case .landscape: return (s * 16 / 9, s)
        case .portrait: return (s, s * 16 / 9)
        case .social: return (s, s * 5 / 4)
        case .square: return (s, s)
        case .appStore886: return (886, 1920)
        case .appStore1080: return (1080, 1920)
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
    /// SF Symbol for compact UI.
    public let symbol: String
    public var id: String { name }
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
          preset: .zoomToArea, heroTime: 3.2, symbol: "plus.magnifyingglass"),
    .init(name: "spin-reveal", title: "Spin Reveal", summary: "Starts on the back and spins round to the front.",
          preset: .spinReveal, heroTime: 0.8, symbol: "arrow.trianglehead.2.clockwise.rotate.90"),
    .init(name: "slide-in", title: "Slide In", summary: "Slides in from the right, leaning into the move.",
          preset: .slideIn, heroTime: 0.62, symbol: "arrow.left"),
    .init(name: "static", title: "Still", summary: "A straight-on phone with no motion.",
          preset: .static, heroTime: 1.0, symbol: "iphone"),
]

public enum OutputCodec: String, CaseIterable, Sendable {
    case hevc, h264
}

public struct ExportOptions: Sendable {
    public var preset: OutputPreset = .uhd4k
    public var aspect: OutputAspect = .landscape
    public var codec: OutputCodec = .hevc
    public var fps: Int = 60
    public var motion: MotionPreset = .tiltSlide
    public var background: BackgroundChoice = .auto
    public var style: Style = defaultStyle
    /// Limit output length; nil uses the input's duration.
    public var maxSeconds: Double? = nil
    /// Trim, in seconds of the input. The output (and the motion preset's clock) starts at `start`.
    public var start: Double = 0
    public var end: Double? = nil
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
    case cancelled

    public var description: String {
        switch self {
        case .cancelled: return "cancelled"
        case .noVideoTrack: return "input has no video track"
        case .reader(let m): return "reader: \(m)"
        case .writer(let m): return "writer: \(m)"
        case .pixelBuffer(let m): return "pixel buffer: \(m)"
        }
    }
}

/// Decodes `input` with AVAssetReader, renders each output frame through the Rust core straight
/// into IOSurface-backed encoder buffers, and encodes with AVAssetWriter. No pixel copies on the CPU.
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
        let asset = AVURLAsset(url: input)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw ExportError.noVideoTrack
        }
        let info = try await VideoInfo.load(track)
        let screenAspect = info.displayAspect
        let quarterTurns = info.quarterTurns
        let background = try await BackgroundResolver.resolve(options.background, asset: asset, duration: info.duration)
        let start = max(0, min(options.start, info.duration))
        let end = min(options.end ?? info.duration, info.duration)
        guard end > start + 0.01 else { throw ExportError.reader("trim end must be after start") }
        var seconds = end - start
        if let cap = options.maxSeconds { seconds = min(seconds, cap) }
        return try await Task.detached(priority: .userInitiated) {
            try self.run(asset: asset, track: track, screenAspect: screenAspect, quarterTurns: quarterTurns, background: background, seconds: seconds,
                         output: output, options: options, progress: progress)
        }.value
    }

    private func run(
        asset: AVAsset, track: AVAssetTrack, screenAspect: Float, quarterTurns: UInt32, background: ResolvedBackground, seconds: Double,
        output: URL, options: ExportOptions, progress: (@Sendable (Double) -> Void)?
    ) throws -> ExportStats {
        let (w, h) = options.aspect.size(options.preset)
        var settings = defaultRenderSettings(width: UInt32(w), height: UInt32(h), screenAspect: screenAspect)
        settings.inputQuarterTurns = quarterTurns
        settings.preset = options.motion
        background.apply(to: &settings)
        settings.style = options.style
        let renderer = try FrameRenderer(settings: settings)

        // Reader: BGRA, IOSurface-backed, Metal-compatible buffers.
        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(start: CMTime(seconds: max(0, options.start), preferredTimescale: 600),
                                       duration: CMTime(seconds: seconds + 0.1, preferredTimescale: 600))
        let readerOutput = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ])
        readerOutput.alwaysCopiesSampleData = false
        reader.add(readerOutput)

        // Writer.
        try? FileManager.default.removeItem(at: output)
        let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
        let isHEVC = options.codec == .hevc
        // Bits per pixel per frame, tuned so 4K60 lands near 40 Mb/s HEVC and 70 Mb/s H.264.
        let bitsPerPixel = isHEVC ? 0.08 : 0.14
        let bitrate = Int(Double(w * h * options.fps) * bitsPerPixel)
        let writerInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: isHEVC ? AVVideoCodecType.hevc : AVVideoCodecType.h264,
            AVVideoWidthKey: w,
            AVVideoHeightKey: h,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: bitrate,
                AVVideoExpectedSourceFrameRateKey: options.fps,
                AVVideoMaxKeyFrameIntervalKey: options.fps * 2,
            ],
        ])
        writerInput.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: writerInput, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: w,
            kCVPixelBufferHeightKey as String: h,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ])
        writer.add(writerInput)

        guard reader.startReading() else { throw ExportError.reader(reader.error?.localizedDescription ?? "start failed") }
        guard writer.startWriting() else { throw ExportError.writer(writer.error?.localizedDescription ?? "start failed") }
        writer.startSession(atSourceTime: .zero)
        guard let pool = adaptor.pixelBufferPool else { throw ExportError.writer("no pixel buffer pool") }

        var stats = ExportStats()
        let clock = ContinuousClock()
        let wallStart = clock.now
        func elapsed(_ since: ContinuousClock.Instant) -> Double {
            let d = clock.now - since
            return Double(d.components.seconds) + Double(d.components.attoseconds) * 1e-18
        }

        // Sample-and-hold: screen recordings are often variable frame rate, so each output frame
        // shows the latest input frame at or before its time.
        var mark = clock.now
        var current = readerOutput.copyNextSampleBuffer()
        var next = readerOutput.copyNextSampleBuffer()
        // Output time 0 is the trim start (or the first frame, if the track starts later).
        let firstPTS = max(max(0, options.start), current.map { CMSampleBufferGetPresentationTimeStamp($0).seconds } ?? 0)
        stats.decodeSeconds += elapsed(mark)
        guard current != nil else { throw ExportError.reader(reader.error?.localizedDescription ?? "no frames") }

        let frameCount = Int((seconds * Double(options.fps)).rounded(.down))
        for i in 0..<frameCount {
            if isCancelled {
                writer.cancelWriting()
                reader.cancelReading()
                try? FileManager.default.removeItem(at: output)
                throw ExportError.cancelled
            }
            let t = Double(i) / Double(options.fps)

            mark = clock.now
            while let n = next, CMSampleBufferGetPresentationTimeStamp(n).seconds - firstPTS <= t + 1e-6 {
                current = n
                next = readerOutput.copyNextSampleBuffer()
            }
            stats.decodeSeconds += elapsed(mark)
            guard let inputBuffer = current.flatMap(CMSampleBufferGetImageBuffer) else {
                throw ExportError.reader("sample without image buffer")
            }

            var outBuffer: CVPixelBuffer?
            let status = CVPixelBufferPoolCreatePixelBuffer(nil, pool, &outBuffer)
            guard status == kCVReturnSuccess, let outBuffer else { throw ExportError.pixelBuffer("pool status \(status)") }

            mark = clock.now
            try renderer.renderFrame(t: t, inputSurface: ioSurfacePointer(inputBuffer), outputSurface: ioSurfacePointer(outBuffer))
            stats.renderSeconds += elapsed(mark)

            mark = clock.now
            while !writerInput.isReadyForMoreMediaData {
                if writer.status == .failed { throw ExportError.writer(writer.error?.localizedDescription ?? "failed") }
                Thread.sleep(forTimeInterval: 0.0002)
            }
            stats.encodeWaitSeconds += elapsed(mark)
            let pts = CMTime(value: CMTimeValue(i), timescale: CMTimeScale(options.fps))
            guard adaptor.append(outBuffer, withPresentationTime: pts) else {
                throw ExportError.writer(writer.error?.localizedDescription ?? "append failed")
            }
            stats.frames += 1
            if i % 30 == 0 { progress?(Double(i) / Double(frameCount)) }
        }
        reader.cancelReading()

        mark = clock.now
        writerInput.markAsFinished()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        stats.finishSeconds = elapsed(mark)
        if writer.status != .completed { throw ExportError.writer(writer.error?.localizedDescription ?? "finish failed") }

        stats.wallSeconds = elapsed(wallStart)
        stats.outputSeconds = Double(stats.frames) / Double(options.fps)
        progress?(1)
        return stats
    }
}
