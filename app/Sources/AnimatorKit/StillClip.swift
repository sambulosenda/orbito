import AVFoundation
import CoreGraphics
import CryptoKit
import Foundation

/// A screenshot as a clip: compositions only hold video, so each screenshot becomes a short
/// cached movie (two frames, 60 s apart) and joins the other clips like a recording. The
/// project keeps pointing at the image; the movie is rebuilt whenever it's missing.
public enum StillClip {
    /// Longest hold a screenshot clip can have (the movie's length).
    public static let maxHold = 60.0
    public static let defaultHold = 3.0

    /// The movie for `image`, stored rotated `quarterTurns` counterclockwise so that a composition
    /// track using the recordings' rotation shows it upright.
    public static func movie(for image: URL, quarterTurns: UInt32) async throws -> URL {
        let attrs = try? FileManager.default.attributesOfItem(atPath: image.path)
        let stamp = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let key = SHA256.hash(data: Data("\(image.path)|\(stamp)|\(quarterTurns)|v1".utf8))
            .map { String(format: "%02x", $0) }.joined().prefix(24)
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DemoAnimator/Stills", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let out = dir.appendingPathComponent("\(key).mov")
        if FileManager.default.fileExists(atPath: out.path) { return out }

        let picture = rotated(try MediaInput.loadImage(image), counterclockwise: quarterTurns)
        let tmp = dir.appendingPathComponent("\(key)-\(UUID().uuidString).mov")
        try await write(picture, to: tmp)
        try? FileManager.default.removeItem(at: out)
        try FileManager.default.moveItem(at: tmp, to: out)
        return out
    }

    private static func write(_ image: CGImage, to url: URL) async throws {
        // H.264 sizes must be even.
        let w = image.width / 2 * 2, h = image.height / 2 * 2
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: w,
            AVVideoHeightKey: h,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 20_000_000],
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        guard writer.startWriting() else { throw ExportError.writer(writer.error?.localizedDescription ?? "start failed") }
        writer.startSession(atSourceTime: .zero)
        guard let frame = makeIOSurfaceBuffer(from: image) else { throw ExportError.pixelBuffer("cannot upload screenshot") }
        for t in [0.0, maxHold] {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            adaptor.append(frame, withPresentationTime: CMTime(seconds: t, preferredTimescale: 600))
        }
        input.markAsFinished()
        await writer.finishWriting()
        if writer.status != .completed { throw ExportError.writer(writer.error?.localizedDescription ?? "couldn't write the screenshot") }
    }

    /// The image turned `turns` quarter turns counterclockwise.
    static func rotated(_ image: CGImage, counterclockwise turns: UInt32) -> CGImage {
        let k = Int(turns % 4)
        guard k != 0 else { return image }
        let w = image.width, h = image.height
        let (nw, nh) = k % 2 == 1 ? (h, w) : (w, h)
        guard let ctx = CGContext(data: nil, width: nw, height: nh, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        switch k {
        case 1: ctx.translateBy(x: CGFloat(h), y: 0)
        case 2: ctx.translateBy(x: CGFloat(w), y: CGFloat(h))
        default: ctx.translateBy(x: 0, y: CGFloat(w))
        }
        ctx.rotate(by: CGFloat(k) * .pi / 2)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage() ?? image
    }
}
