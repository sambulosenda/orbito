import AVFoundation
import AnimatorBindings
import CoreVideo
import Foundation

public enum OutputPreset: String, CaseIterable, Sendable {
    case uhd4k = "4k"
    case hd1080 = "1080p"

    public var size: (width: Int, height: Int) {
        switch self {
        case .uhd4k: return (3840, 2160)
        case .hd1080: return (1920, 1080)
        }
    }
}

public enum OutputCodec: String, CaseIterable, Sendable {
    case hevc, h264
}

public struct ExportOptions: Sendable {
    public var preset: OutputPreset = .uhd4k
    public var codec: OutputCodec = .hevc
    public var fps: Int = 60
    /// Limit output length; nil uses the input's duration.
    public var maxSeconds: Double? = nil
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

    public var description: String {
        switch self {
        case .noVideoTrack: return "input has no video track"
        case .reader(let m): return "reader: \(m)"
        case .writer(let m): return "writer: \(m)"
        case .pixelBuffer(let m): return "pixel buffer: \(m)"
        }
    }
}

private func ioSurfacePointer(_ pb: CVPixelBuffer) throws -> UInt64 {
    guard let surface = CVPixelBufferGetIOSurface(pb)?.takeUnretainedValue() else {
        throw ExportError.pixelBuffer("not IOSurface-backed")
    }
    return UInt64(UInt(bitPattern: Unmanaged.passUnretained(surface).toOpaque()))
}

/// Decodes `input` with AVAssetReader, renders each output frame through the Rust core straight
/// into IOSurface-backed encoder buffers, and encodes with AVAssetWriter. No pixel copies on the CPU.
public final class Exporter {
    public init() {}

    public func export(
        input: URL, output: URL, options: ExportOptions,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> ExportStats {
        let asset = AVURLAsset(url: input)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw ExportError.noVideoTrack
        }
        let (naturalSize, transform, duration) = try await track.load(.naturalSize, .preferredTransform, .timeRange)
        let shown = naturalSize.applying(transform)
        let screenAspect = Float(abs(shown.width) / abs(shown.height))
        // Clockwise display rotation in quarter turns (portrait iPhone recordings are stored
        // landscape with a 90 degree transform). Mirroring is ignored.
        let degrees = atan2(Double(transform.b), Double(transform.a)) * 180 / .pi
        let quarterTurns = UInt32((Int((degrees / 90).rounded()) % 4 + 4) % 4)
        var seconds = duration.duration.seconds
        if let cap = options.maxSeconds { seconds = min(seconds, cap) }
        return try await Task.detached(priority: .userInitiated) {
            try self.run(asset: asset, track: track, screenAspect: screenAspect, quarterTurns: quarterTurns, seconds: seconds,
                         output: output, options: options, progress: progress)
        }.value
    }

    private func run(
        asset: AVAsset, track: AVAssetTrack, screenAspect: Float, quarterTurns: UInt32, seconds: Double,
        output: URL, options: ExportOptions, progress: (@Sendable (Double) -> Void)?
    ) throws -> ExportStats {
        let (w, h) = options.preset.size
        var settings = defaultRenderSettings(width: UInt32(w), height: UInt32(h), screenAspect: screenAspect)
        settings.inputQuarterTurns = quarterTurns
        let renderer = try FrameRenderer(settings: settings)

        // Reader: BGRA, IOSurface-backed, Metal-compatible buffers.
        let reader = try AVAssetReader(asset: asset)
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
        let bitrate: Int = switch (options.preset, isHEVC) {
        case (.uhd4k, true): 40_000_000
        case (.uhd4k, false): 70_000_000
        case (.hd1080, true): 12_000_000
        case (.hd1080, false): 20_000_000
        }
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
        let firstPTS = current.map { CMSampleBufferGetPresentationTimeStamp($0).seconds } ?? 0
        stats.decodeSeconds += elapsed(mark)
        guard current != nil else { throw ExportError.reader(reader.error?.localizedDescription ?? "no frames") }

        let frameCount = Int((seconds * Double(options.fps)).rounded(.down))
        for i in 0..<frameCount {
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
