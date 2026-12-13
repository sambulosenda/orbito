@testable import AnimatorKit
import AVFoundation
import CryptoKit
import XCTest

/// Pre-rendered scenes: reading a pack, which recording goes on which screen, the export through
/// the renderer, and the library's downloads.
final class ScenePackTests: XCTestCase {
    /// A scene `frames` long, 320 × 180, with screens at these corner rectangles (x, y, w, h as
    /// frame fractions). No videos: for what reads `shot.json` only.
    private func writeShot(_ folder: URL, frames: Int = 30, width: Int = 320, height: Int = 180,
                           screens: [(id: String, aspect: Double, rect: [Double])], spill: Bool = false) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let list = screens.map { s -> [String: Any] in
            let (x, y, w, h) = (s.rect[0], s.rect[1], s.rect[2], s.rect[3])
            let corners = [[x, y], [x + w, y], [x + w, y + h], [x, y + h]]
            return ["id": s.id, "aspect": s.aspect, "spill_gain": 0.2, "corners": Array(repeating: corners, count: frames)]
        }
        var shot: [String: Any] = ["version": 1, "shot": folder.lastPathComponent, "width": width, "height": height, "fps": 30,
                                   "frames": frames, "plate": "plate.mp4", "matte": ["file": "matte.mp4"], "screens": list]
        if spill { shot["spill"] = ["file": "spill.mp4"] }
        try JSONSerialization.data(withJSONObject: shot).write(to: folder.appendingPathComponent("shot.json"))
    }

    /// A short H.264 video of one picture, drawn by `draw` (origin at the bottom left), tagged
    /// Rec. 709 as a pack's videos are (an untagged one is read back lighter).
    private func writeVideo(_ url: URL, width: Int, height: Int, frames: Int, draw: (CGContext) -> Void) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                                        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                                        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
        ])
        writer.add(input)
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        for i in 0..<frames {
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, try XCTUnwrap(adaptor.pixelBufferPool), &buffer)
            let pixels = try XCTUnwrap(buffer)
            CVPixelBufferLockBaseAddress(pixels, [])
            let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pixels), width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: CVPixelBufferGetBytesPerRow(pixels), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            draw(ctx)
            CVPixelBufferUnlockBaseAddress(pixels, [])
            XCTAssertTrue(adaptor.append(pixels, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 30)))
        }
        input.markAsFinished()
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed, "\(String(describing: writer.error))")
    }

    func testAPackReadsAndHoldsItsLastFrame() throws {
        let folder = try scratchFolder(self).appendingPathComponent("desk/front")
        try writeShot(folder, frames: 45, screens: [("display", 16.0 / 9, [0.25, 0.25, 0.5, 0.5])])
        let pack = try ScenePack.load(folder)
        XCTAssertEqual(pack.frames, 45)
        XCTAssertEqual(pack.duration, 1.5, accuracy: 1e-9)
        XCTAssertEqual(pack.screens.map(\.id), ["display"])
        XCTAssertEqual(pack.screens[0].corners[0], [0.25, 0.25, 0.75, 0.25, 0.75, 0.75, 0.25, 0.75])
        XCTAssertNil(pack.spill)
        XCTAssertEqual(pack.frameIndex(at: 0), 0)
        XCTAssertEqual(pack.frameIndex(at: 1.0), 30)
        // Past the camera's move the picture holds.
        XCTAssertEqual(pack.frameIndex(at: 9), 44)
        XCTAssertEqual(pack.frameIndex(at: -1), 0)
    }

    func testAMissingPackSaysWhereToGetIt() throws {
        let folder = try scratchFolder(self).appendingPathComponent("desk/front_push")
        XCTAssertThrowsError(try ScenePack.load(folder)) { error in
            let said = "\(error)"
            XCTAssertTrue(said.contains("desk/front_push") && said.contains("isn't on this Mac"), said)
        }
    }

    func testEachRecordingTakesTheScreenOfItsShape() throws {
        let folder = try scratchFolder(self).appendingPathComponent("desk/front")
        try writeShot(folder, screens: [("display", 16.0 / 9, [0.1, 0.1, 0.5, 0.5]), ("phone", 0.46, [0.8, 0.5, 0.05, 0.2])])
        let pack = try ScenePack.load(folder)
        // A Mac recording and a phone's, in either order.
        XCTAssertEqual(pack.screenOrder(for: [1.6, 0.46]), [0, 1])
        XCTAssertEqual(pack.screenOrder(for: [0.46, 1.6]), [1, 0])
        XCTAssertEqual(pack.screenOrder(for: [0.46]), [1])
        // Two phone recordings: the second takes what's left.
        XCTAssertEqual(pack.screenOrder(for: [0.46, 0.46]), [1, 0])
        // A third has nowhere to go.
        XCTAssertEqual(pack.screenOrder(for: [1.6, 0.46, 0.46]), [0, 1])
        // The main recording put on a named screen, whatever its shape.
        XCTAssertEqual(pack.screenOrder(for: [0.46, 1.6], preferred: "display"), [0, 1])
        XCTAssertEqual(pack.screenOrder(for: [0.46], preferred: "tablet"), [1])
    }

    func testAnotherShapeShowsThePartOverTheMainScreen() throws {
        let folder = try scratchFolder(self).appendingPathComponent("desk/front")
        try writeShot(folder, screens: [("display", 16.0 / 9, [0.1, 0.1, 0.5, 0.5]), ("phone", 0.46, [0.86, 0.5, 0.1, 0.4])])
        let pack = try ScenePack.load(folder)
        XCTAssertEqual(pack.view(for: 16.0 / 9, around: 0, at: 0), [0, 0, 1, 1])
        // 9:16 from a 16:9 scene: a strip (9/16)² of its width, over the screen, kept inside the frame.
        let strip = Float(9.0 / 16 * 9 / 16)
        let overDisplay = pack.view(for: 9.0 / 16, around: 0, at: 0)
        XCTAssertEqual(overDisplay[2], strip, accuracy: 1e-4)
        XCTAssertEqual(overDisplay[0] + strip / 2, 0.35, accuracy: 1e-4)
        XCTAssertEqual(Array(overDisplay[1...]), [0, strip, 1])
        let overPhone = pack.view(for: 9.0 / 16, around: 1, at: 0)
        XCTAssertEqual(overPhone[0], 1 - strip, accuracy: 1e-4, "the strip stays inside the scene")
        // Wider than the scene: its full width, a band of its height.
        let band = pack.view(for: 32.0 / 9, around: nil, at: 0)
        XCTAssertEqual(band, [0, 0.25, 1, 0.5])
    }

    /// A grey room with a screen over its middle: the exported frame has the recording there,
    /// the right way up, and the room untouched round it, also after the camera's move has ended.
    func testAnExportPutsTheRecordingOnTheScenesScreen() async throws {
        let root = try scratchFolder(self)
        let folder = root.appendingPathComponent("desk/front")
        try writeShot(folder, screens: [("display", 16.0 / 9, [0.25, 0.25, 0.5, 0.5])])
        try await writeVideo(folder.appendingPathComponent("plate.mp4"), width: 320, height: 180, frames: 30) { ctx in
            ctx.setFillColor(CGColor(red: 0.3, green: 0.3, blue: 0.3, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: 320, height: 180))
        }
        try await writeVideo(folder.appendingPathComponent("matte.mp4"), width: 320, height: 180, frames: 30) { ctx in
            ctx.setFillColor(.black)
            ctx.fill(CGRect(x: 0, y: 0, width: 320, height: 180))
            ctx.setFillColor(.white)
            ctx.fill(CGRect(x: 80, y: 45, width: 160, height: 90))
        }
        // The recording: red over its top half, blue under.
        let clip = root.appendingPathComponent("clip.mp4")
        try await writeVideo(clip, width: 640, height: 360, frames: 60) { ctx in
            ctx.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: 640, height: 180))
            ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 180, width: 640, height: 180))
        }
        var options = ExportOptions()
        options.preset = .hd1080
        options.motion = .static
        options.scene = SceneOptions(pack: folder, brightness: 1)
        // Looks a project may carry that a scene must not take: it has no depth to blur by.
        options.style.lensBlur = 0.6
        options.style.vignette = 0.8
        var rooms: [[Int]] = []
        for t in [0.5, 1.8] {
            options.stillTime = t
            let out = root.appendingPathComponent("still-\(t).png")
            _ = try await Exporter().export(input: clip, output: out, options: options)
            let px = try pixels(of: out)
            XCTAssertEqual(px.width, 1920)
            func at(_ x: Double, _ y: Double) -> [Int] {
                let i = (Int(y * Double(px.height)) * px.width + Int(x * Double(px.width))) * 4
                return [Int(px.bytes[i]), Int(px.bytes[i + 1]), Int(px.bytes[i + 2])]
            }
            let top = at(0.5, 0.36), bottom = at(0.5, 0.64), room = at(0.08, 0.5), corner = at(0.02, 0.03)
            XCTAssertTrue(top[0] > 200 && top[2] < 120, "t \(t): the screen's top half is \(top), expected red")
            XCTAssertTrue(bottom[2] > 200 && bottom[0] < 120, "t \(t): the screen's bottom half is \(bottom), expected blue")
            // The room is its own grey (77 as drawn; a video's round trip moves it a little),
            // with nothing of the recording or of the looks on it.
            for (name, p) in [("beside the screen", room), ("the corner", corner)] {
                XCTAssertTrue(p.allSatisfy { abs($0 - 77) < 22 && abs($0 - p[0]) < 5 }, "t \(t): \(name) is \(p), expected the room's grey (77)")
            }
            XCTAssertTrue(zip(room, corner).allSatisfy { abs($0 - $1) < 5 }, "t \(t): the room is \(room) by the screen and \(corner) in the corner")
            rooms.append(room)
        }
        XCTAssertTrue(zip(rooms[0], rooms[1]).allSatisfy { abs($0 - $1) < 5 }, "the room changed after the move ended: \(rooms)")
    }

    func testASceneRefusesBlurredRegions() async throws {
        let root = try scratchFolder(self)
        let folder = root.appendingPathComponent("desk/front")
        try writeShot(folder, screens: [("display", 16.0 / 9, [0.25, 0.25, 0.5, 0.5])])
        let clip = root.appendingPathComponent("clip.mp4")
        try await AnimatorKitTests.writeVideo(width: 640, height: 360, to: clip)
        var options = ExportOptions()
        options.scene = SceneOptions(pack: folder)
        options.censors = [CensorRegion(x: 0.1, y: 0.1, w: 0.2, h: 0.1, start: 0, end: 1)]
        do {
            _ = try await Exporter().export(input: clip, output: root.appendingPathComponent("out.png"), options: options)
            XCTFail("private text would have shown unblurred")
        } catch {
            XCTAssertTrue("\(error)".contains("Blurred regions"), "\(error)")
        }
    }
}

final class SceneLibraryTests: XCTestCase {
    private func point(_ name: String, at value: String) {
        let before = ProcessInfo.processInfo.environment[name]
        setenv(name, value, 1)
        addTeardownBlock { if let before { setenv(name, before, 1) } else { unsetenv(name) } }
    }

    private func shotJSON(frames: Int = 30) throws -> Data {
        let corners = [[0.25, 0.25], [0.75, 0.25], [0.75, 0.75], [0.25, 0.75]]
        let shot: [String: Any] = ["version": 1, "shot": "front", "width": 320, "height": 180, "fps": 30, "frames": frames,
                                   "plate": "plate.mp4", "matte": ["file": "matte.mp4"],
                                   "screens": [["id": "display", "aspect": 1.78, "corners": Array(repeating: corners, count: frames)]]]
        return try JSONSerialization.data(withJSONObject: shot)
    }

    func testNamesFromACatalogueCannotLeaveTheScenesFolder() {
        XCTAssertNotNil(SceneLibrary.parts("desk/front_push"))
        for bad in ["desk", "desk/", "/front", "../x", "desk/../../x", "desk/front/extra", "Desk/front", "desk/fr ont", "desk/.hidden", ""] {
            XCTAssertNil(SceneLibrary.parts(bad), bad)
        }
        XCTAssertTrue(SceneLibrary.isFileName("plate.mp4"))
        for bad in ["../plate.mp4", "a/b.mp4", ".hidden", "", "pl ate.mp4"] {
            XCTAssertFalse(SceneLibrary.isFileName(bad), bad)
        }
        XCTAssertEqual(SceneLibrary.title("front_push"), "Front Push")
        XCTAssertEqual(SceneLibrary.title("v_desk"), "Desk")
    }

    func testAShotDownloadsOnceItsFilesCheckOut() async throws {
        let root = try scratchFolder(self)
        let (site, here) = (root.appendingPathComponent("site"), root.appendingPathComponent("installed"))
        let remote = site.appendingPathComponent("desk/front")
        try FileManager.default.createDirectory(at: remote, withIntermediateDirectories: true)
        var files: [[String: Any]] = []
        for (name, data) in [("plate.mp4", Data("plate".utf8)), ("matte.mp4", Data("matte".utf8)), ("poster.jpg", Data("poster".utf8)),
                             ("shot.json", try shotJSON())] {
            try data.write(to: remote.appendingPathComponent(name))
            files.append(["name": name, "bytes": data.count, "sha256": SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()])
        }
        func publish(_ files: [[String: Any]]) throws {
            let entry: [String: Any] = ["id": "desk/front", "portrait": false, "seconds": 1.0, "screens": ["display"], "files": files]
            let escape: [String: Any] = ["id": "desk/../../out", "portrait": false, "seconds": 1.0, "screens": ["display"], "files": files]
            try JSONSerialization.data(withJSONObject: ["version": 1, "shots": [entry, escape]]).write(to: site.appendingPathComponent("index.json"))
        }
        point("ORBITO_SCENES_FOLDER", at: here.path)
        point("ORBITO_SCENES_URL", at: site.appendingPathComponent("index.json").absoluteString)

        // A file that isn't what the catalogue says: nothing is installed.
        var wrong = files
        wrong[0]["sha256"] = String(repeating: "0", count: 64)
        try publish(wrong)
        var offered = await SceneLibrary.all()
        XCTAssertEqual(offered.map(\.id), ["desk/front"], "a name that climbs out of the folder is not offered")
        XCTAssertFalse(offered[0].installed)
        do {
            try await SceneLibrary.download(offered[0])
            XCTFail("a damaged file was accepted")
        } catch {
            XCTAssertTrue("\(error)".contains("damaged"), "\(error)")
        }
        XCTAssertFalse(SceneLibrary.isInstalled("desk/front"))
        XCTAssertEqual(SceneLibrary.installed(), [])
        let left = (try? FileManager.default.contentsOfDirectory(atPath: here.path)) ?? []
        XCTAssertEqual(left, [], "a failed download left something behind")

        // As published: it installs, and is then one of the shots on this Mac.
        try publish(files)
        offered = await SceneLibrary.all()
        try await SceneLibrary.download(offered[0])
        XCTAssertTrue(SceneLibrary.isInstalled("desk/front"))
        let installed = SceneLibrary.installed()
        XCTAssertEqual(installed.map(\.id), ["desk/front"])
        XCTAssertEqual(installed[0].title, "Front")
        XCTAssertEqual(installed[0].screens, ["display"])
        XCTAssertEqual(SceneChoice(id: "desk/front").options.pack.standardizedFileURL, here.appendingPathComponent("desk/front").standardizedFileURL)
        // And the catalogue no longer offers it as a download.
        let after = await SceneLibrary.all()
        XCTAssertEqual(after.map(\.installed), [true])
    }

    func testAProjectKeepsItsScene() throws {
        XCTAssertEqual(SceneChoice(id: "desk/v_front_push").title, "Desk · Front Push")
        let choice = SceneChoice(id: "desk/front_push", brightness: 0.8, mainScreen: "phone")
        let back = try JSONDecoder().decode(SceneChoice.self, from: JSONEncoder().encode(choice))
        XCTAssertEqual(back, choice)
    }
}
