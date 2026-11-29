@testable import AnimatorKit
import XCTest

/// The screen alone, with no device around it: how a Mac app or a website is shown.
final class ScreenOnlyTests: XCTestCase {
    func testAMacOrWebRecordingIsShownAsTheScreenAlone() {
        for (w, h) in [(2880, 1800), (1920, 1080), (1440, 900), (3024, 1890), (1280, 800)] {
            XCTAssertTrue(DeviceSize.isComputerScreen(pixels: CGSize(width: w, height: h)), "\(w)×\(h)")
        }
    }

    func testPhonesAndTabletsKeepTheirDevice() {
        let devices: [(Int, Int)] = [
            (1179, 2556), (2556, 1179), // an iPhone, upright and on its side
            (2400, 1080), // an Android phone on its side
            (2732, 2048), (2388, 1668), (2048, 1536), // iPads on their side
            (1080, 1920), // anything upright
        ]
        for (w, h) in devices {
            XCTAssertFalse(DeviceSize.isComputerScreen(pixels: CGSize(width: w, height: h)), "\(w)×\(h)")
        }
        XCTAssertFalse(DeviceSize.isComputerScreen(pixels: .zero))
    }

    func testTheChoiceIsSavedAndAnOlderProjectHasTheDevice() throws {
        var style = defaultStyle
        XCTAssertFalse(style.screenOnly)
        // Not written at its default, so a file stays as it was.
        let plain = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(style)) as? [String: Any])
        XCTAssertNil(plain["screenOnly"])
        XCTAssertNil(plain["screenCorner"])

        style.screenOnly = true
        style.screenCorner = 0.05
        let back = try JSONDecoder().decode(Style.self, from: JSONEncoder().encode(style))
        XCTAssertTrue(back.screenOnly)
        XCTAssertEqual(back.screenCorner, 0.05, accuracy: 1e-6)

        // A file can say anything: corners are kept to what can be drawn.
        var json = plain
        json["screenCorner"] = 9
        let bounded = try JSONDecoder().decode(Style.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(bounded.screenCorner, 0.5)
    }

    func testADeviceTrackSavedBeforeItExistedOpensWithItsDevice() throws {
        let track = DeviceTrack(url: URL(fileURLWithPath: "/tmp/Clip.mov"))
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(track)) as? [String: Any])
        XCTAssertNil(json["screenOnly"])
        json.removeValue(forKey: "screenCorner")
        let old = try JSONDecoder().decode(DeviceTrack.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(old.screenOnly)

        var screen = track
        screen.screenOnly = true
        XCTAssertEqual(try JSONDecoder().decode(DeviceTrack.self, from: JSONEncoder().encode(screen)).screenOnly, true)
    }

    /// Rendered: the screen alone has no bezel, so the picture reaches the corner of the device's box.
    func testTheScreenAloneIsDrawnWithoutABezel() throws {
        let folder = try scratchFolder(self)
        let shot = folder.appendingPathComponent("Window.png")
        // A window-shaped picture, solid red, so any bezel shows as another colour at its edge.
        let ctx = CGContext(data: nil, width: 1600, height: 1000, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 0.9, green: 0.1, blue: 0.1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 1600, height: 1000))
        try writePNG(ctx.makeImage()!, to: shot)

        func render(_ extra: [String]) throws -> (width: Int, height: Int, bytes: [UInt8]) {
            let out = folder.appendingPathComponent("o\(extra.count).png")
            let run = try runCLI([shot.path, out.path, "--res", "1080p", "--preset", "static", "--still-time", "0.4",
                                  "--bg", "solid", "--color1", "#000000"] + extra)
            XCTAssertEqual(run.status, 0, run.output)
            return try pixels(of: out)
        }
        // The CLI picks the screen alone for a 16:10 picture by itself.
        let image = try render([])
        // Somewhere along the middle row, red must run without a dark bezel before it: find the
        // first non-background pixel from the left and check it is already the picture's red.
        let y = image.height / 2
        var x = 0
        while x < image.width {
            let i = (y * image.width + x) * 4
            if Int(image.bytes[i]) + Int(image.bytes[i + 1]) + Int(image.bytes[i + 2]) > 60 { break }
            x += 1
        }
        XCTAssertLessThan(x, image.width / 2, "nothing drawn")
        let edge = (y * image.width + x + 3) * 4
        XCTAssertGreaterThan(image.bytes[edge], 150, "red at the edge, no bezel")
        XCTAssertLessThan(image.bytes[edge + 1], 90)
    }
}
