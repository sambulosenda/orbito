import AnimatorKit
import XCTest

final class RecordingSizeTests: XCTestCase {
    /// The trap this guards: a video's poster frame is a small thumbnail, so anything that needs
    /// the recording's size in pixels must ask for `pixelSize()`.
    func testAVideosPixelSizeIsItsOwnNotItsPosters() async throws {
        let folder = try scratchFolder(self)
        let url = folder.appendingPathComponent("clip.mp4")
        try await writeVideo(width: 1080, height: 2400, to: url)
        let media = try await MediaInput.load(url)
        let size = try await media.pixelSize()
        XCTAssertEqual(size, CGSize(width: 1080, height: 2400))
        XCTAssertLessThan(media.poster.height, 2400, "the poster is now full size: pixelSize() may no longer be needed")
        XCTAssertEqual(DeviceSize.matching(pixels: size), .android)
    }

    func testAScreenshotsPixelSizeIsThePictures() async throws {
        let folder = try scratchFolder(self)
        let url = folder.appendingPathComponent("shot.png")
        try writePNG(testImage(width: 1320, height: 2868), to: url)
        let size = try await MediaInput.load(url).pixelSize()
        XCTAssertEqual(size, CGSize(width: 1320, height: 2868))
    }
}

final class TapLogTests: XCTestCase {
    private func log(_ entries: String, in folder: URL) throws -> URL {
        let url = folder.appendingPathComponent("taps-\(UUID().uuidString).json")
        try Data(entries.utf8).write(to: url)
        return url
    }

    func testATapInPixelsAndInUnitsIsTheSameTap() throws {
        let folder = try scratchFolder(self)
        let size = CGSize(width: 1206, height: 2622)
        let inPixels = try TouchImport.load(try log(#"[{"t":0.3,"x":603,"y":655.5,"phase":"began"},{"t":0.5,"x":603,"y":655.5,"phase":"ended"}]"#, in: folder), videoSize: size)
        let inUnits = try TouchImport.load(try log(#"[{"t":0.3,"x":0.5,"y":0.25,"phase":"began"},{"t":0.5,"x":0.5,"y":0.25,"phase":"ended"}]"#, in: folder), videoSize: size)
        XCTAssertEqual(inPixels.tracks.count, 1)
        XCTAssertEqual(inUnits.tracks.count, 1)
        let (a, b) = (inPixels.tracks[0].points[0], inUnits.tracks[0].points[0])
        XCTAssertEqual(a.x, b.x, accuracy: 1e-5)
        XCTAssertEqual(a.y, b.y, accuracy: 1e-5)
        XCTAssertEqual(a.x, 0.5, accuracy: 1e-5)
        XCTAssertEqual(a.y, 0.25, accuracy: 1e-5)
    }

    func testALogThatIsNotAListOfTapsIsRefused() throws {
        let folder = try scratchFolder(self)
        XCTAssertThrowsError(try TouchImport.load(try log(#"{"t":1}"#, in: folder), videoSize: CGSize(width: 10, height: 10)))
        XCTAssertThrowsError(try TouchImport.load(try log(#"[{"t":1,"x":"left","y":2}]"#, in: folder), videoSize: CGSize(width: 10, height: 10)))
    }
}
