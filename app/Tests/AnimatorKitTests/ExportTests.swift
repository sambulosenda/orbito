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
