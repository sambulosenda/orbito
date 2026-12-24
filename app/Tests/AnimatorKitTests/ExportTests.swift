import AVFoundation
import AnimatorKit
import XCTest

/// What an export leaves on disk. The trap these guard: the export used to delete whatever was
/// at the destination before writing, so stopping or failing part-way lost the last good file
/// and left a broken one in its place.
final class ExportTests: XCTestCase {
    private func smallOptions() -> ExportOptions {
        var options = ExportOptions()
        options.preset = .hd1080
        options.codec = .h264
        options.fps = 30
        options.motion = .static
        return options
    }

    func testAStoppedExportLeavesTheFileThatWasThere() async throws {
        let folder = try scratchFolder(self)
        let clip = folder.appendingPathComponent("clip.mp4")
        try await writeVideo(width: 1206, height: 2622, to: clip)
        let output = folder.appendingPathComponent("demo.mp4")
        let earlier = Data("the export from before".utf8)
        try earlier.write(to: output)

        let exporter = Exporter()
        exporter.cancel() // stops at the first frame
        do {
            _ = try await exporter.export(input: clip, output: output, options: smallOptions())
            XCTFail("a stopped export should not finish")
        } catch ExportError.cancelled {
        }
        XCTAssertEqual(try Data(contentsOf: output), earlier, "the earlier file was touched")
        let left = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        XCTAssertEqual(left, ["clip.mp4", "demo.mp4"], "something was left beside the destination")
    }

    func testAFinishedExportReplacesTheFileThatWasThere() async throws {
        let folder = try scratchFolder(self)
        let clip = folder.appendingPathComponent("clip.mp4")
        try await writeVideo(width: 1206, height: 2622, to: clip)
        let output = folder.appendingPathComponent("demo.mp4")
        try Data("the export from before".utf8).write(to: output)

        let stats = try await Exporter().export(input: clip, output: output, options: smallOptions())
        XCTAssertEqual(stats.frames, 30)
        let seconds = try await AVURLAsset(url: output).load(.duration).seconds
        XCTAssertEqual(seconds, 1, accuracy: 0.05, "the destination isn't the new video")
        let left = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        XCTAssertEqual(left, ["clip.mp4", "demo.mp4"], "something was left beside the destination")
    }

    func testAStoppedExportToANewNameLeavesNothing() async throws {
        let folder = try scratchFolder(self)
        let clip = folder.appendingPathComponent("clip.mp4")
        try await writeVideo(width: 1206, height: 2622, to: clip)
        let exporter = Exporter()
        exporter.cancel()
        do {
            _ = try await exporter.export(input: clip, output: folder.appendingPathComponent("new.gif"), options: smallOptions())
            XCTFail("a stopped export should not finish")
        } catch ExportError.cancelled {
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["clip.mp4"])
    }
}

/// The mark on an export that hasn't been paid for. The traps: a mark that is missing from the
/// last frame (a layer is gone at its end, and a still is taken there), and one drawn where a
/// tall video's own apps cover it.
final class WatermarkTests: XCTestCase {
    private func still(_ folder: URL, name: String, aspect: OutputAspect, watermark: Bool) async throws -> URL {
        let shot = folder.appendingPathComponent("shot.png")
        if !FileManager.default.fileExists(atPath: shot.path) { try writePNG(testImage(width: 603, height: 1311), to: shot) }
        var options = ExportOptions()
        options.preset = .hd1080
        options.aspect = aspect
        options.motion = .static
        options.stillDuration = 1
        options.watermark = watermark
        let output = folder.appendingPathComponent(name)
        _ = try await Exporter().export(input: shot, output: output, options: options)
        return output
    }

    /// The share of visibly different pixels inside a part of two pictures (fractions of the frame).
    private func difference(_ a: URL, _ b: URL, x: ClosedRange<Double>, y: ClosedRange<Double>) throws -> Double {
        let (pa, pb) = (try pixels(of: a), try pixels(of: b))
        XCTAssertEqual(pa.width, pb.width)
        XCTAssertEqual(pa.height, pb.height)
        var changed = 0, total = 0
        for row in Int(y.lowerBound * Double(pa.height))..<Int(y.upperBound * Double(pa.height)) {
            for column in Int(x.lowerBound * Double(pa.width))..<Int(x.upperBound * Double(pa.width)) {
                let i = (row * pa.width + column) * 4
                let d = abs(Int(pa.bytes[i]) - Int(pb.bytes[i])) + abs(Int(pa.bytes[i + 1]) - Int(pb.bytes[i + 1])) + abs(Int(pa.bytes[i + 2]) - Int(pb.bytes[i + 2]))
                if d > 24 { changed += 1 }
                total += 1
            }
        }
        return Double(changed) / Double(max(1, total))
    }

    func testTheMarkIsInTheBottomRightCornerAndNowhereElse() async throws {
        let folder = try scratchFolder(self)
        let plain = try await still(folder, name: "plain.png", aspect: .landscape, watermark: false)
        let marked = try await still(folder, name: "marked.png", aspect: .landscape, watermark: true)
        XCTAssertGreaterThan(try difference(plain, marked, x: 0.84...1, y: 0.9...1), 0.2, "no mark in the corner of the final frame")
        XCTAssertEqual(try difference(plain, marked, x: 0...1, y: 0...0.88), 0, "the mark changed the rest of the picture")
        XCTAssertEqual(try difference(plain, marked, x: 0...0.8, y: 0...1), 0, "the mark changed the rest of the picture")
    }

    func testATallVideoCarriesTheMarkAboveWhereCaptionsGo() async throws {
        let folder = try scratchFolder(self)
        let plain = try await still(folder, name: "plain.png", aspect: .portrait, watermark: false)
        let marked = try await still(folder, name: "marked.png", aspect: .portrait, watermark: true)
        XCTAssertGreaterThan(try difference(plain, marked, x: 0...0.4, y: 0.74...0.8), 0.2, "no mark above the captions")
        // Two renders of the same picture can differ by a few pixels on CI's GPU (3 of 414,720 seen, and 38 of
        // 1,036,800 on the right). A mark in either place would cover thousands.
        XCTAssertLessThan(try difference(plain, marked, x: 0...1, y: 0.8...1), 0.00005, "the mark is where captions cover it")
        XCTAssertLessThan(try difference(plain, marked, x: 0.5...1, y: 0...1), 0.00005, "the mark is where buttons cover it")
    }

    func testAnExportIsUnmarkedUnlessAsked() {
        XCTAssertFalse(ExportOptions().watermark)
    }
}
