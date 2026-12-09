import AVFoundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest

/// A folder for one test's files, removed when the test ends.
func scratchFolder(_ test: XCTestCase) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("orbito-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    test.addTeardownBlock { try? FileManager.default.removeItem(at: url) }
    return url
}

/// A plain picture with a few blocks on it, so a screen has something to show.
func testImage(width: Int, height: Int) -> CGImage {
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    ctx.setFillColor(CGColor(red: 0.95, green: 0.95, blue: 0.97, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    ctx.setFillColor(CGColor(red: 0.1, green: 0.4, blue: 0.9, alpha: 1))
    ctx.fill(CGRect(x: 0, y: height * 8 / 9, width: width, height: height / 9))
    ctx.setFillColor(CGColor(red: 0.2, green: 0.2, blue: 0.25, alpha: 1))
    ctx.fill(CGRect(x: width / 10, y: height / 2, width: width / 2, height: height / 20))
    return ctx.makeImage()!
}

func writePNG(_ image: CGImage, to url: URL) throws {
    let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(dest, image, nil)
    XCTAssertTrue(CGImageDestinationFinalize(dest))
}

/// A short H.264 recording of `testImage` at exactly this size.
func writeVideo(width: Int, height: Int, seconds: Double = 1, to url: URL) async throws {
    let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
    ])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: width,
        kCVPixelBufferHeightKey as String: height,
    ])
    writer.add(input)
    XCTAssertTrue(writer.startWriting())
    writer.startSession(atSourceTime: .zero)
    let image = testImage(width: width, height: height)
    let frames = Int(seconds * 30)
    for i in 0..<frames {
        while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, try XCTUnwrap(adaptor.pixelBufferPool), &buffer)
        let pixels = try XCTUnwrap(buffer)
        CVPixelBufferLockBaseAddress(pixels, [])
        let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pixels), width: width, height: height, bitsPerComponent: 8,
                            bytesPerRow: CVPixelBufferGetBytesPerRow(pixels), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        CVPixelBufferUnlockBaseAddress(pixels, [])
        XCTAssertTrue(adaptor.append(pixels, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 30)))
    }
    input.markAsFinished()
    await writer.finishWriting()
    XCTAssertEqual(writer.status, .completed, "\(String(describing: writer.error))")
}

/// The pixels of a PNG as RGBA bytes.
func pixels(of url: URL) throws -> (width: Int, height: Int, bytes: [UInt8]) {
    let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil), "no image at \(url.path)")
    let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
    let ctx = CGContext(data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return (image.width, image.height, bytes)
}

/// The share of pixels that differ visibly between two pictures of the same size (0 = the same).
func difference(_ a: URL, _ b: URL) throws -> Double {
    let (pa, pb) = (try pixels(of: a), try pixels(of: b))
    XCTAssertEqual(pa.width, pb.width)
    XCTAssertEqual(pa.height, pb.height)
    var changed = 0
    for i in stride(from: 0, to: min(pa.bytes.count, pb.bytes.count), by: 4) {
        let d = abs(Int(pa.bytes[i]) - Int(pb.bytes[i])) + abs(Int(pa.bytes[i + 1]) - Int(pb.bytes[i + 1])) + abs(Int(pa.bytes[i + 2]) - Int(pb.bytes[i + 2]))
        if d > 24 { changed += 1 }
    }
    return Double(changed) / Double(pa.width * pa.height)
}

/// Runs the command-line tool built alongside the tests. Returns its exit status and what it printed.
@discardableResult
func runCLI(_ arguments: [String], environment: [String: String] = [:]) throws -> (status: Int32, output: String) {
    // Test bundles sit beside the built products.
    let products = Bundle(for: CLITests.self).bundleURL.deletingLastPathComponent()
    let tool = products.appendingPathComponent("demo-animator-cli")
    try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: tool.path), "demo-animator-cli isn't built at \(tool.path)")
    let process = Process()
    process.executableURL = tool
    process.arguments = arguments
    if !environment.isEmpty {
        process.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 }
    }
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (process.terminationStatus, String(decoding: data, as: UTF8.self))
}
