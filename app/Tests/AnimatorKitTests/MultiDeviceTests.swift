import AVFoundation
import AnimatorKit
import XCTest

final class MultiDeviceTests: XCTestCase {
    func testMultiDeviceLayoutsArrangeAndLinkDevices() {
        let url = URL(fileURLWithPath: "/tmp/second.mp4")
        var style = defaultStyle
        var primary = PrimaryPlacement()
        var tracks = [DeviceTrack(url: url, duration: 5, start: 0)]

        // Angled Pair: side-by-side inward yaw, rigidly linked.
        let endAngled = MultiDeviceLayout.angledPair.apply(
            primaryDuration: 4, primaryStyle: &style, primaryPlacement: &primary, tracks: &tracks
        )
        XCTAssertNil(endAngled)
        XCTAssertLessThan(primary.posX, 0)
        XCTAssertGreaterThan(tracks[0].posX, 0)
        XCTAssertTrue(tracks[0].linked)
        XCTAssertGreaterThan(style.deviceYawDeg, 0)
        XCTAssertLessThan(tracks[0].yawDeg, 0)

        // Sequence: centered handoff, unlinked, second track starts where primary ends.
        let endSeq = MultiDeviceLayout.sequence.apply(
            primaryDuration: 4, primaryStyle: &style, primaryPlacement: &primary, tracks: &tracks
        )
        XCTAssertEqual(endSeq, 4)
        XCTAssertTrue(primary.isIdentity)
        XCTAssertFalse(tracks[0].linked)
        XCTAssertEqual(tracks[0].start, 4, accuracy: 1e-4)
        XCTAssertEqual(tracks[0].enter, .slide)
    }

    func testDeviceTrackAndRotationCodableRoundTrip() throws {
        var track = DeviceTrack(name: "iPad Demo", url: URL(fileURLWithPath: "/tmp/ipad.mp4"), duration: 7.5, start: 1.2)
        track.posX = 0.42
        track.posZ = -0.15
        track.yawDeg = -18
        track.linked = false
        track.motion = .spinReveal
        track.enter = .flip
        track.rotationMarkers = [DeviceRotation(at: 2.5, angleDeg: 90, duration: 0.7, rotateContent: true)]

        let data = try JSONEncoder().encode(track)
        let decoded = try JSONDecoder().decode(DeviceTrack.self, from: data)
        XCTAssertEqual(decoded, track)
    }

    func testMultiDeviceAndMidClipRotationExport() async throws {
        let folder = try scratchFolder(self)
        let phoneClip = folder.appendingPathComponent("phone.mp4")
        let tabletClip = folder.appendingPathComponent("tablet.mp4")
        try await writeVideo(width: 600, height: 1300, to: phoneClip)
        try await writeVideo(width: 1200, height: 900, to: tabletClip)

        var options = ExportOptions()
        options.preset = .hd1080
        options.codec = .h264
        options.fps = 30
        options.motion = .static
        options.primaryPlacement = PrimaryPlacement(posX: -0.32, posY: 0, posZ: 0.04, scale: 0.88)
        options.rotationMarkers = [DeviceRotation(at: 0.4, angleDeg: 90, duration: 0.3, rotateContent: false)]
        var extra = DeviceTrack(url: tabletClip, duration: 1.0, start: 0)
        extra.posX = 0.36
        extra.yawDeg = -16
        extra.linked = true
        options.extraTracks = [extra]

        let mp4 = folder.appendingPathComponent("multi.mp4")
        let stats = try await Exporter().export(input: phoneClip, output: mp4, options: options)
        XCTAssertEqual(stats.frames, 30)
        let dur = try await AVURLAsset(url: mp4).load(.duration).seconds
        XCTAssertEqual(dur, 1.0, accuracy: 0.08)

        let png = folder.appendingPathComponent("multi.png")
        var pngOpts = options
        pngOpts.kind = .png
        pngOpts.stillTime = 0.75
        let pngStats = try await Exporter().export(input: phoneClip, output: png, options: pngOpts)
        XCTAssertEqual(pngStats.frames, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: png.path))
    }

    /// An In point after the recording ends (a Sequence device plays on past it) exports that
    /// stretch, holding the recording's last frame, instead of failing with "no frames".
    func testExportStartingAfterThePrimaryRecordingEnds() async throws {
        let folder = try scratchFolder(self)
        let phoneClip = folder.appendingPathComponent("phone.mp4")
        let tabletClip = folder.appendingPathComponent("tablet.mp4")
        try await writeVideo(width: 600, height: 1300, seconds: 1, to: phoneClip)
        try await writeVideo(width: 1200, height: 900, seconds: 2, to: tabletClip)

        var options = ExportOptions()
        options.preset = .hd1080
        options.codec = .h264
        options.fps = 30
        options.motion = .static
        var extra = DeviceTrack(url: tabletClip, duration: 2, start: 1)
        extra.linked = false
        options.extraTracks = [extra]
        options.primaryVisibleEnd = 1
        options.start = 1.5
        let mp4 = folder.appendingPathComponent("after.mp4")
        let stats = try await Exporter().export(input: phoneClip, output: mp4, options: options)
        XCTAssertEqual(stats.frames, 45)
        for (kind, name) in [(OutputKind.png, "after.png"), (.gif, "after.gif")] {
            var o = options
            o.kind = kind
            _ = try await Exporter().export(input: phoneClip, output: folder.appendingPathComponent(name), options: o)
        }
    }

    /// A device whose recording has gone fails the export with an error that names it.
    func testExportWithAMissingDeviceRecordingNamesIt() async throws {
        let folder = try scratchFolder(self)
        let phoneClip = folder.appendingPathComponent("phone.mp4")
        try await writeVideo(width: 600, height: 1300, to: phoneClip)
        var options = ExportOptions()
        options.preset = .hd1080
        options.motion = .static
        options.extraTracks = [DeviceTrack(name: "Tablet", url: folder.appendingPathComponent("gone.mp4"), duration: 1)]
        do {
            _ = try await Exporter().export(input: phoneClip, output: folder.appendingPathComponent("out.mp4"), options: options)
            XCTFail("export should fail")
        } catch let ExportError.deviceTrack(message) {
            XCTAssertTrue(message.contains("gone.mp4") && message.contains("Tablet"), message)
        }
    }

    func testSequenceHandoffSlidesDeviceOneOutWhereItHides() {
        let t = MultiDeviceLayout.handoffTransition(primaryVisibleEnd: 5, trimStart: 1, trimEnd: 11)
        XCTAssertEqual(t?.at ?? -1, 4, accuracy: 1e-9)
        XCTAssertEqual(t?.kind, .slide)
        // Not when Device 1 stays to the end, or is gone before the output starts.
        XCTAssertNil(MultiDeviceLayout.handoffTransition(primaryVisibleEnd: nil, trimStart: 0, trimEnd: 11))
        XCTAssertNil(MultiDeviceLayout.handoffTransition(primaryVisibleEnd: 11, trimStart: 0, trimEnd: 11))
        XCTAssertNil(MultiDeviceLayout.handoffTransition(primaryVisibleEnd: 5, trimStart: 6, trimEnd: 11))
    }
}
