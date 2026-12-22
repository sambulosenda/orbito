import XCTest

/// End-to-end checks of the command-line tool: each renders a still (one frame, no encoding) and
/// compares pictures. They guard the places where the tool and the app once disagreed.
final class CLITests: XCTestCase {
    /// Renders one frame of `input` to a PNG with the given extra arguments.
    private func still(_ input: URL, _ name: String, in folder: URL, _ extra: [String] = []) throws -> URL {
        let out = folder.appendingPathComponent(name + ".png")
        let run = try runCLI([input.path, out.path, "--res", "1080p", "--preset", "static", "--still-time", "0.4"] + extra)
        XCTAssertEqual(run.status, 0, run.output)
        return out
    }

    func testTheToolPicksThePhoneFromTheRecordingAsTheAppDoes() async throws {
        let folder = try scratchFolder(self)
        // (the recording's size, the phone it should come out on, a phone it should not)
        for (w, h, expected, other) in [(1080, 2400, "android", "pro"), (1320, 2868, "pro-max", "pro"), (1206, 2622, "pro", "pro-max")] {
            let clip = folder.appendingPathComponent("\(w)x\(h).mp4")
            try await writeVideo(width: w, height: h, to: clip)
            let auto = try still(clip, "\(w)-auto", in: folder)
            let same = try still(clip, "\(w)-\(expected)", in: folder, ["--device-size", expected])
            let different = try still(clip, "\(w)-\(other)", in: folder, ["--device-size", other])
            XCTAssertLessThan(try difference(auto, same), 0.0005, "\(w)×\(h) should come out on \(expected)")
            XCTAssertGreaterThan(try difference(auto, different), 0.002, "\(w)×\(h): \(expected) and \(other) look the same")
        }
    }

    func testUltra4RecordingSelectsTheNewWatch() throws {
        let folder = try scratchFolder(self)
        let shot = folder.appendingPathComponent("watch.png")
        try writePNG(testImage(width: 422, height: 514), to: shot)
        let auto = try still(shot, "auto", in: folder)
        let explicit = try still(shot, "ultra4", in: folder, ["--device-size", "watch-ultra-4"])
        let old = try still(shot, "ultra", in: folder, ["--device-size", "watch-ultra"])
        XCTAssertLessThan(try difference(auto, explicit), 0.0005)
        XCTAssertGreaterThan(try difference(auto, old), 0.001)
    }

    func testATapLogInPixelsLandsWhereItWasRecorded() async throws {
        let folder = try scratchFolder(self)
        let clip = folder.appendingPathComponent("clip.mp4")
        try await writeVideo(width: 1206, height: 2622, to: clip)
        let pixelLog = folder.appendingPathComponent("pixels.json"), unitLog = folder.appendingPathComponent("units.json")
        try Data(#"[{"t":0.3,"x":603,"y":1311,"phase":"began"},{"t":0.55,"x":603,"y":1311,"phase":"ended"}]"#.utf8).write(to: pixelLog)
        try Data(#"[{"t":0.3,"x":0.5,"y":0.5,"phase":"began"},{"t":0.55,"x":0.5,"y":0.5,"phase":"ended"}]"#.utf8).write(to: unitLog)
        let plain = try still(clip, "plain", in: folder)
        let inPixels = try still(clip, "pixels", in: folder, ["--taps", pixelLog.path])
        let inUnits = try still(clip, "units", in: folder, ["--taps", unitLog.path])
        XCTAssertLessThan(try difference(inPixels, inUnits), 0.0005, "the same tap, written two ways, should draw the same")
        XCTAssertGreaterThan(try difference(inPixels, plain), 0.0005, "the tap's ripple isn't drawn at all")
    }

    func testTheLogoSwitchAndColourChangeThePicture() async throws {
        let folder = try scratchFolder(self)
        let shot = folder.appendingPathComponent("shot.png")
        try writePNG(testImage(width: 1206, height: 2622), to: shot)
        // Turned to show the back.
        let back = ["--yaw", "180"]
        let silver = try still(shot, "silver", in: folder, back)
        let plain = try still(shot, "plain", in: folder, back + ["--no-logo"])
        let orange = try still(shot, "orange", in: folder, back + ["--device-color", "orange"])
        XCTAssertGreaterThan(try difference(silver, plain), 0.0003, "--no-logo changed nothing")
        XCTAssertGreaterThan(try difference(silver, orange), 0.02, "--device-color changed nothing")
    }

    func testABadChoiceIsRefusedWithTheChoicesListed() throws {
        let folder = try scratchFolder(self)
        let shot = folder.appendingPathComponent("shot.png")
        try writePNG(testImage(width: 600, height: 1300), to: shot)
        let size = try runCLI([shot.path, folder.appendingPathComponent("o.png").path, "--device-size", "huge"])
        XCTAssertEqual(size.status, 2)
        XCTAssertTrue(size.output.contains("pro, pro-max, iphone-17, air, duo, android (Pixel 10 Pro), pixel-xl, galaxy, laptop-oled, laptop-16-oled (OLED MacBook Pro 14, 16), laptop, laptop-16 (with the notch), imac (iMac 24), monitor (Studio Display), monitor-xdr, watch, watch-ultra or watch-ultra-4"), size.output)
        let colour = try runCLI([shot.path, folder.appendingPathComponent("o.png").path, "--device-color", "teal"])
        XCTAssertEqual(colour.status, 2)
        XCTAssertTrue(colour.output.contains("silver, black, glacier, burgundy, blue or orange"), colour.output)
    }

    func testIPhoneDuoPosesAndOuterScreenRenderDistinctly() throws {
        let folder = try scratchFolder(self)
        let inner = folder.appendingPathComponent("inner.png")
        let outer = folder.appendingPathComponent("outer.png")
        try writePNG(testImage(width: 1335, height: 939), to: inner)
        try writePNG(testImage(width: 699, height: 1017), to: outer)
        let open = try still(inner, "duo-open", in: folder, ["--device-size", "duo", "--duo-pose", "open", "--outer-video", outer.path])
        let closed = try still(inner, "duo-closed", in: folder, ["--device-size", "duo", "--duo-pose", "closed", "--outer-video", outer.path])
        let tabletop = try still(inner, "duo-tabletop", in: folder, ["--device-size", "duo", "--duo-pose", "tabletop"])
        XCTAssertGreaterThan(try difference(open, closed), 0.03, "open and closed Duo poses should look distinct")
        XCTAssertGreaterThan(try difference(open, tabletop), 0.03, "open and tabletop Duo poses should look distinct")
    }

    func testListingDevicesPrintsTheIdsToUse() throws {
        let folder = try scratchFolder(self)
        for name in ["pixel-black.glb", "pixel-white.glb"] { try Data().write(to: folder.appendingPathComponent(name)) }
        let run = try runCLI(["--list-devices", "--device-folder", folder.path])
        XCTAssertEqual(run.status, 0)
        XCTAssertTrue(run.output.contains("pixel: pixel-black, pixel-white"), run.output)
    }
}
