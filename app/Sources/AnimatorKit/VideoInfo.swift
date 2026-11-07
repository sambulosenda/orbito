import AVFoundation

/// What the renderer needs to know about the input video track.
public struct VideoInfo: Sendable {
    /// Width / height as displayed (after rotation).
    public var displayAspect: Float
    /// Clockwise display rotation in quarter turns, from the track's preferredTransform.
    public var quarterTurns: UInt32
    public var duration: Double

    public static func load(_ track: AVAssetTrack) async throws -> VideoInfo {
        let (naturalSize, transform, range) = try await track.load(.naturalSize, .preferredTransform, .timeRange)
        let shown = naturalSize.applying(transform)
        // Portrait iPhone recordings are stored landscape with a 90 degree transform. Mirroring is ignored.
        let degrees = atan2(Double(transform.b), Double(transform.a)) * 180 / .pi
        let turns = UInt32((Int((degrees / 90).rounded()) % 4 + 4) % 4)
        return VideoInfo(displayAspect: Float(abs(shown.width) / abs(shown.height)),
                         quarterTurns: turns, duration: range.duration.seconds)
    }
}

/// Pixel buffer attributes for BGRA frames the Rust core can wrap without copying.
public let ioSurfaceBGRAAttributes: [String: Any] = [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
    kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
    kCVPixelBufferMetalCompatibilityKey as String: true,
]

func ioSurfacePointer(_ pb: CVPixelBuffer) throws -> UInt64 {
    guard let surface = CVPixelBufferGetIOSurface(pb)?.takeUnretainedValue() else {
        throw ExportError.pixelBuffer("not IOSurface-backed")
    }
    return UInt64(UInt(bitPattern: Unmanaged.passUnretained(surface).toOpaque()))
}
