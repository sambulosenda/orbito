import AnimatorBindings
import Foundation
import XCTest
@testable import AnimatorKit

/// Under an outro over the app a device stands on a frame of its recording. A blur that covers that
/// frame has to stay as long as the frame does, or what it hides shows for the length of the card.
final class HeldCensorTests: XCTestCase {
    private let area: [Float] = [0.1, 0.1, 0.8, 0.8]

    private func still(_ options: ExportOptions, clip: URL, at t: Double, to name: String) async throws -> [UInt8] {
        var o = options
        o.kind = .png
        o.stillTime = t
        let url = clip.deletingLastPathComponent().appendingPathComponent(name)
        _ = try await Exporter().export(input: clip, output: url, options: o)
        return try pixels(of: url).bytes
    }

    /// How many of the picture's values are clearly different.
    private func different(_ a: [UInt8], _ b: [UInt8]) -> Int {
        zip(a, b).filter { abs(Int($0) - Int($1)) > 12 }.count
    }

    private func options() -> ExportOptions {
        var o = ExportOptions()
        o.preset = .hd1080
        o.motion = .static
        o.cards.outro = true
        o.cards.background = .product
        o.cards.name = "Pace"
        return o
    }

    func testABlurStaysOnTheMainDevicesHeldFrame() async throws {
        let clip = try scratchFolder(self).appendingPathComponent("clip.mp4")
        try await writeVideo(width: 600, height: 1300, seconds: 2, to: clip)
        var o = options()
        let t = o.cards.timing(content: 2).total - 0.1
        func region(_ a: Double, _ b: Double) -> CensorRegion { CensorRegion(x: area[0], y: area[1], w: area[2], h: area[3], start: a, end: b) }
        let bare = try await still(o, clip: clip, at: t, to: "bare.png")
        o.censors = [region(-1e9, 1e9)]
        let always = try await still(o, clip: clip, at: t, to: "always.png")
        o.censors = [region(1, 2)]
        let timed = try await still(o, clip: clip, at: t, to: "timed.png")
        XCTAssertGreaterThan(different(bare, always), 5000, "the blur shows at all")
        XCTAssertEqual(different(timed, always), 0, "and stays on the held frame")
    }

    /// Only a blur that covers the frame stays: one that ended earlier doesn't come back.
    func testOnlyABlurOnTheHeldFrameStays() {
        func region(_ a: Double, _ b: Double) -> CensorRegion { CensorRegion(x: 0, y: 0, w: 1, h: 1, start: a, end: b) }
        let held = [region(0, 2), region(3, 4), region(5, 5.98), region(5, 9), region(7, 9)].held(to: 5.99)
        XCTAssertEqual(held.map(\.start), [0, 3, 5, 5, 7])
        XCTAssertEqual(held.map(\.end), [2, 4, 1e9, 1e9, 9])
    }

    /// A device still there as the video ends is held on its last frame, a face cam isn't.
    func testWhichDevicesAreHeld() {
        var track = DeviceTrack(url: URL(fileURLWithPath: "/clip.mp4"), duration: 6, start: 0)
        XCTAssertTrue(track.stays(at: 6))
        XCTAssertEqual(track.heldTime(6), 6 - DeviceTrack.lastFrame, accuracy: 1e-9)
        XCTAssertTrue(track.stays(at: 4), "one that runs on past the trim")
        XCTAssertFalse(track.stays(at: 7), "one that ended before")
        track.start = 6
        XCTAssertFalse(track.stays(at: 6), "one that starts as the video ends")
        track.start = 0
        track.face = FaceCam()
        XCTAssertFalse(track.stays(at: 6))
    }

    func testABlurStaysOnAnotherDevicesHeldFrame() async throws {
        let folder = try scratchFolder(self)
        let clip = folder.appendingPathComponent("clip.mp4"), other = folder.appendingPathComponent("other.mp4")
        try await writeVideo(width: 600, height: 1300, seconds: 2, to: clip)
        try await writeVideo(width: 600, height: 1300, seconds: 2, to: other)
        var o = options()
        o.style.stage = .oak
        o.style.stageMood = .daylight
        var track = DeviceTrack(url: other, duration: 2, start: 0)
        track.linked = false
        track.posX = 0.8
        let t = o.cards.timing(content: 2).total - 0.1
        o.extraTracks = [track]
        let bare = try await still(o, clip: clip, at: t, to: "bare.png")
        track.censors = [Censor(rect: area, start: 0, end: 2, label: "Area", wholeVideo: true)]
        o.extraTracks = [track]
        let always = try await still(o, clip: clip, at: t, to: "always.png")
        track.censors = [Censor(rect: area, start: 1, end: 2, label: "Area")]
        o.extraTracks = [track]
        let timed = try await still(o, clip: clip, at: t, to: "timed.png")
        XCTAssertGreaterThan(different(bare, always), 1000, "the blur shows at all")
        XCTAssertEqual(different(timed, always), 0, "and stays on the held frame")
    }
}
