import AVFoundation
import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A loaded input: a screen recording, or a still screenshot that the presets animate.
public struct MediaInput: @unchecked Sendable {
    public enum Kind { case video(AVAsset, AVAssetTrack), still(CGImage) }

    public let kind: Kind
    /// Width / height as displayed.
    public let displayAspect: Float
    /// Clockwise display rotation of decoded frames (always 0 for stills, which are pre-rotated).
    public let quarterTurns: UInt32
    /// Video length, or the chosen length of an animated still.
    public let duration: Double
    /// A representative frame, right way up (palette, thumbnails).
    public let poster: CGImage
    /// Quarter turns clockwise added to the file's own (a crop's `turns`): included in
    /// `quarterTurns`, `displayAspect` and `poster`.
    public var extraTurns: UInt32 = 0

    /// The recording turned `turns` quarter turns clockwise (footage recorded sideways).
    public func turned(_ turns: UInt32) -> MediaInput {
        let k = turns % 4
        guard k != extraTurns else { return self }
        let undo = (4 - extraTurns) % 4, by = (k + undo) % 4
        var m = MediaInput(kind: kind, displayAspect: by % 2 == 1 ? 1 / displayAspect : displayAspect,
                           quarterTurns: (quarterTurns + by) % 4, duration: duration,
                           poster: CropSettings.turn(poster, by: by))
        m.extraTurns = k
        return m
    }

    public var isStill: Bool { if case .still = kind { return true }; return false }

    /// Phone or tablet, guessed from the screen's shape (iPad screens are close to 4:3).
    public var deviceName: String {
        let a = max(Double(displayAspect), 1 / Double(displayAspect))
        return a < 1.7 ? "Tablet" : "Phone"
    }

    /// The iPad Pro a tablet-shaped recording plays on: the 13" for a screen as square as 0.73 or
    /// more (2064 × 2752), the 11" for a narrower one (1668 × 2420). Mirrors `tablet_long_mm` in
    /// the renderer.
    public var tabletName: String {
        let a = min(Double(displayAspect), 1 / Double(displayAspect))
        return a >= 0.73 ? "iPad Pro 13\"" : "iPad Pro 11\""
    }

    /// The recording's size in pixels, as displayed. (`poster` is no guide: a video's is a small
    /// thumbnail.)
    public func pixelSize() async throws -> CGSize {
        switch kind {
        case .still(let image):
            return CGSize(width: image.width, height: image.height)
        case .video(_, let track):
            let (size, transform) = try await track.load(.naturalSize, .preferredTransform)
            let shown = size.applying(transform)
            return extraTurns % 2 == 1 ? CGSize(width: abs(shown.height), height: abs(shown.width))
                : CGSize(width: abs(shown.width), height: abs(shown.height))
        }
    }

    public static let defaultStillDuration = 6.0

    public static func isImage(_ url: URL) -> Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) ?? false
    }

    /// With `edits`, a video is loaded as its edited composition, so every later step works on
    /// the edited timeline.
    public static func load(_ url: URL, stillDuration: Double = defaultStillDuration, edits: EditList? = nil) async throws -> MediaInput {
        try await load(Footage.single(url), stillDuration: stillDuration, edits: edits)
    }

    /// Several clips load as one recording, joined back to back.
    public static func load(_ footage: Footage, stillDuration: Double = defaultStillDuration, edits: EditList? = nil) async throws -> MediaInput {
        if footage.clips.count == 1, let url = footage.first, isImage(url) {
            let image = try loadImage(url)
            return MediaInput(kind: .still(image), displayAspect: Float(image.width) / Float(image.height),
                              quarterTurns: 0, duration: stillDuration, poster: image)
        }
        var asset: AVAsset = try await footage.asset()
        if let edits {
            asset = try await edits.composition(of: asset)
        }
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw ExportError.noVideoTrack }
        var info = try await VideoInfo.load(track)
        if let edits { info.duration = edits.duration }
        let poster = try await BackgroundResolver.thumbnail(asset, duration: info.duration)
        return MediaInput(kind: .video(asset, track), displayAspect: info.displayAspect,
                          quarterTurns: info.quarterTurns, duration: info.duration, poster: poster)
    }

    /// PNG, JPEG, HEIC... decoded at full size with its EXIF orientation applied.
    public static func loadImage(_ url: URL) throws -> CGImage {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { throw ExportError.reader("cannot open \(url.lastPathComponent)") }
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
        let w = props?[kCGImagePropertyPixelWidth] as? Int ?? 4096
        let h = props?[kCGImagePropertyPixelHeight] as? Int ?? 4096
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(w, h),
        ]
        guard let img = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else {
            throw ExportError.reader("cannot decode \(url.lastPathComponent)")
        }
        return img
    }

    /// Frames from `start` (seconds of the input), asked for in increasing output time.
    func makeSource(start: Double, seconds: Double) throws -> FrameSource {
        switch kind {
        case .still(let image):
            guard let pb = makeIOSurfaceBuffer(from: image) else { throw ExportError.pixelBuffer("cannot upload still") }
            return StillFrameSource(buffer: pb)
        case .video(let asset, let track):
            // Starting at the recording's end or after it (device tracks run on past it): a reader
            // there finds no frames, and what shows is the last one, held.
            if start >= duration - 1.0 / 30 {
                let tail = try VideoFrameSource(asset: asset, track: track, start: max(0, duration - 1), seconds: 1)
                defer { tail.finish() }
                return StillFrameSource(buffer: try tail.frame(at: .greatestFiniteMagnitude))
            }
            return try VideoFrameSource(asset: asset, track: track, start: start, seconds: seconds)
        }
    }
}

protocol FrameSource: AnyObject {
    func frame(at t: Double) throws -> CVPixelBuffer
    func finish()
}

final class StillFrameSource: FrameSource {
    let buffer: CVPixelBuffer
    init(buffer: CVPixelBuffer) { self.buffer = buffer }
    func frame(at t: Double) throws -> CVPixelBuffer { buffer }
    func finish() {}
}

/// Sample-and-hold over AVAssetReader: screen recordings are often variable frame rate, so each
/// output time shows the latest input frame at or before it.
final class VideoFrameSource: FrameSource {
    private let reader: AVAssetReader
    private let output: AVAssetReaderTrackOutput
    private var current: CMSampleBuffer?
    private var next: CMSampleBuffer?
    private let origin: Double

    init(asset: AVAsset, track: AVAssetTrack, start: Double, seconds: Double) throws {
        reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(start: CMTime(seconds: max(0, start), preferredTimescale: 600),
                                       duration: CMTime(seconds: seconds + 0.1, preferredTimescale: 600))
        output = AVAssetReaderTrackOutput(track: track, outputSettings: ioSurfaceBGRAAttributes)
        output.alwaysCopiesSampleData = false
        reader.add(output)
        guard reader.startReading() else { throw ExportError.reader(reader.error?.localizedDescription ?? "start failed") }
        current = output.copyNextSampleBuffer()
        next = output.copyNextSampleBuffer()
        guard current != nil else { throw ExportError.reader(reader.error?.localizedDescription ?? "no frames") }
        // Output time 0 is the trim start (or the first frame, if the track starts later).
        origin = max(max(0, start), current.map { CMSampleBufferGetPresentationTimeStamp($0).seconds } ?? 0)
    }

    func frame(at t: Double) throws -> CVPixelBuffer {
        while let n = next, CMSampleBufferGetPresentationTimeStamp(n).seconds - origin <= t + 1e-6 {
            current = n
            next = output.copyNextSampleBuffer()
        }
        guard let pb = current.flatMap(CMSampleBufferGetImageBuffer) else { throw ExportError.reader("sample without image buffer") }
        return pb
    }

    func finish() { reader.cancelReading() }
}

func makeIOSurfaceBuffer(width: Int, height: Int) -> CVPixelBuffer? {
    var pb: CVPixelBuffer?
    CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, ioSurfaceBGRAAttributes as CFDictionary, &pb)
    return pb
}

/// Uploads a CGImage into a BGRA IOSurface-backed buffer the core can wrap.
public func makeIOSurfaceBuffer(from image: CGImage) -> CVPixelBuffer? {
    guard let pb = makeIOSurfaceBuffer(width: image.width, height: image.height) else { return nil }
    CVPixelBufferLockBaseAddress(pb, [])
    defer { CVPixelBufferUnlockBaseAddress(pb, []) }
    let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb), width: image.width, height: image.height,
                        bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pb),
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    ctx?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return pb
}

/// A background video's frames, looped: frame(at:) for any output time. Reads forward and
/// starts a new reader when time wraps or jumps back (a seek), so preview and export show the
/// same frame for the same time.
public final class LoopingFrameSource: @unchecked Sendable {
    private let asset: AVAsset
    private let track: AVAssetTrack
    public let duration: Double
    private var source: VideoFrameSource?
    private var last = -1.0
    private let lock = NSLock()

    public static func open(_ url: URL) async throws -> LoopingFrameSource {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw ExportError.noVideoTrack }
        let duration = try await asset.load(.duration).seconds
        guard duration > 0.05 else { throw ExportError.reader("background video is empty") }
        return LoopingFrameSource(asset: asset, track: track, duration: duration)
    }

    private init(asset: AVAsset, track: AVAssetTrack, duration: Double) {
        self.asset = asset
        self.track = track
        self.duration = duration
    }

    public func frame(at t: Double) throws -> CVPixelBuffer {
        lock.lock()
        defer { lock.unlock() }
        let local = max(0, t).truncatingRemainder(dividingBy: duration)
        if source == nil || local < last - 1e-6 {
            source?.finish()
            source = try VideoFrameSource(asset: asset, track: track, start: 0, seconds: duration)
        }
        last = local
        return try source!.frame(at: local)
    }

    deinit { source?.finish() }
}

/// Synchronized video or still-image frame source for the iPhone Duo's outer cover display.
public final class OuterScreenSource: @unchecked Sendable {
    public let url: URL
    public let displayAspect: Float
    public let quarterTurns: UInt32
    private let looping: LoopingFrameSource?
    private let stillBuffer: CVPixelBuffer?

    public static func open(_ url: URL) async throws -> OuterScreenSource {
        let media = try await MediaInput.load(url)
        switch media.kind {
        case .still:
            let pb = try media.makeSource(start: 0, seconds: media.duration).frame(at: 0)
            return OuterScreenSource(url: url, displayAspect: media.displayAspect, quarterTurns: media.quarterTurns, looping: nil, stillBuffer: pb)
        case .video:
            let src = try await LoopingFrameSource.open(url)
            return OuterScreenSource(url: url, displayAspect: media.displayAspect, quarterTurns: media.quarterTurns, looping: src, stillBuffer: nil)
        }
    }

    private init(url: URL, displayAspect: Float, quarterTurns: UInt32, looping: LoopingFrameSource?, stillBuffer: CVPixelBuffer?) {
        self.url = url
        self.displayAspect = displayAspect
        self.quarterTurns = quarterTurns
        self.looping = looping
        self.stillBuffer = stillBuffer
    }

    public func frame(at t: Double) throws -> CVPixelBuffer {
        if let pb = stillBuffer { return pb }
        return try looping!.frame(at: t)
    }
}
