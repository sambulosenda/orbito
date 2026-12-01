import AnimatorKit
import AVFoundation
import XCTest

final class FaceCamTests: XCTestCase {
    /// Each corner keeps the same margin from its two edges, whatever the frame's shape.
    func testAFaceCamSitsInItsCornerClearOfTheEdges() {
        var face = FaceCam()
        face.size = 0.3
        for aspect: Float in [16.0 / 9, 1, 9.0 / 16] {
            for corner in FaceCam.Corner.allCases {
                face.corner = corner
                let c = face.centre(aspect: aspect)
                let rx = face.size / 2 / aspect, ry = face.size / 2
                XCTAssertGreaterThan(c.x - rx, 0, "\(corner) at \(aspect)")
                XCTAssertLessThan(c.x + rx, 1, "\(corner) at \(aspect)")
                XCTAssertGreaterThan(c.y - ry, 0, "\(corner) at \(aspect)")
                XCTAssertLessThan(c.y + ry, 1, "\(corner) at \(aspect)")
                // Its margin across, in pixels, matches its margin down.
                let across = (corner == .bottomRight || corner == .topRight ? 1 - (c.x + rx) : c.x - rx) * aspect
                let down = corner == .bottomRight || corner == .bottomLeft ? 1 - (c.y + ry) : c.y - ry
                XCTAssertEqual(across, down, accuracy: 1e-4)
            }
        }
    }

    /// A project from before face cams opens with plain device tracks; a face cam round-trips.
    func testAFaceCamIsSavedWithItsTrack() throws {
        var track = DeviceTrack(url: URL(fileURLWithPath: "/tmp/me.mov"), duration: 4, start: 0)
        let plain = try JSONDecoder().decode(DeviceTrack.self, from: JSONEncoder().encode(track))
        XCTAssertNil(plain.face)
        var face = FaceCam()
        face.corner = .topLeft
        face.size = 0.22
        face.rounded = true
        track.face = face
        let back = try JSONDecoder().decode(DeviceTrack.self, from: JSONEncoder().encode(track))
        XCTAssertEqual(back.face, face)
        XCTAssertTrue(back.isFaceCam)
    }

    /// Exported, the face cam's video shows in its corner, and the rest of the frame is as it
    /// would be without it (it isn't a device in the scene, so nothing moves to make room).
    func testAFaceCamExportsAsABubbleInItsCorner() async throws {
        let folder = try scratchFolder(self)
        let phone = folder.appendingPathComponent("phone.mp4")
        let me = folder.appendingPathComponent("me.mp4")
        try await writeVideo(width: 600, height: 1300, to: phone)
        try await writeVideo(width: 1280, height: 720, to: me)

        var options = ExportOptions()
        options.preset = .hd1080
        options.motion = .static
        options.kind = .png
        options.stillTime = 0.5
        let without = folder.appendingPathComponent("without.png")
        _ = try await Exporter().export(input: phone, output: without, options: options)

        var track = DeviceTrack(url: me, duration: 1, start: 0)
        track.face = FaceCam()
        track.linked = false
        options.extraTracks = [track]
        let with = folder.appendingPathComponent("with.png")
        _ = try await Exporter().export(input: phone, output: with, options: options)

        let (a, b) = (try pixels(of: without), try pixels(of: with))
        XCTAssertEqual(a.width, b.width)
        func differs(_ x: Double, _ y: Double) -> Bool {
            let i = (Int(y * Double(a.height)) * a.width + Int(x * Double(a.width))) * 4
            return (0..<3).map { abs(Int(a.bytes[i + $0]) - Int(b.bytes[i + $0])) }.max()! > 24
        }
        let c = FaceCam().centre(aspect: Float(a.width) / Float(a.height))
        XCTAssertTrue(differs(Double(c.x), Double(c.y)), "the face cam's video in its corner")
        XCTAssertFalse(differs(0.5, 0.5), "the device where it was")
        XCTAssertFalse(differs(0.1, 0.15), "the background elsewhere as it was")
    }
}
