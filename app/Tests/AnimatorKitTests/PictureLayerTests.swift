@testable import AnimatorKit
import XCTest

/// Pictures on the video: titles that show a picture in place of words (`Title.image`).
final class PictureLayerTests: XCTestCase {
    /// A 400×200 picture on disk.
    private func widePicture() throws -> URL {
        let url = try scratchFolder(self).appendingPathComponent("Logo.png")
        try writePNG(testImage(width: 400, height: 200), to: url)
        return url
    }

    func testAPictureIsSizedByItsLongerSideAndKeptThroughSaving() throws {
        let url = try widePicture()
        let t = Title.picture(url)
        XCTAssertTrue(t.isPicture)
        XCTAssertEqual(t.text, "")
        // Its longer side is 40% of the frame's shorter side: 2:1, so its height is 20%.
        XCTAssertEqual(t.size, 0.2, accuracy: 1e-6)
        XCTAssertEqual(TitleRenderer.pictureAspect(url) ?? 0, 2, accuracy: 1e-9)

        let back = try JSONDecoder().decode(Title.self, from: JSONEncoder().encode(t))
        XCTAssertEqual(back.image, url)
        XCTAssertEqual(back, t)

        // A title saved before pictures existed is words, as it was.
        let old = try JSONDecoder().decode(Title.self, from: Data(#"{"text": "Hello"}"#.utf8))
        XCTAssertFalse(old.isPicture)
    }

    func testAPicturesBoxIsItsSizeInTheFrame() throws {
        var t = Title.picture(try widePicture())
        t.size = 0.25
        // 1080 tall: 270 high and 540 wide.
        let box = TitleRenderer.box(t, frame: CGSize(width: 1920, height: 1080))
        XCTAssertEqual(box.height, 0.25, accuracy: 1e-6)
        XCTAssertEqual(box.width, 540.0 / 1920, accuracy: 1e-6)
        // In a tall frame the shorter side is the width.
        let tall = TitleRenderer.box(t, frame: CGSize(width: 1080, height: 1920))
        XCTAssertEqual(tall.height, 270.0 / 1920, accuracy: 1e-6)
    }

    func testAPictureIsOneLayerThatMovesAsAWhole() throws {
        var t = Title.picture(try widePicture())
        t.size = 0.25
        t.depth = .back
        t.start = 2
        t.duration = 3
        t.animIn = .typewriter
        t.shadow = false
        let frame = CGSize(width: 1920, height: 1080)
        let layers = TitleRenderer.titleLayers([t], frame: frame, lead: 1)
        XCTAssertEqual(layers.count, 1)
        let layer = try XCTUnwrap(layers.first)
        XCTAssertEqual(layer.start, 3, accuracy: 1e-9)
        XCTAssertEqual(layer.end, 6, accuracy: 1e-9)
        XCTAssertEqual(layer.depth, .back)
        // Letters can't type in: the nearest whole move instead, and no pieces.
        XCTAssertEqual(layer.animIn, TextAnim.typewriter.wholeEquivalent)
        XCTAssertTrue(layer.pieces.isEmpty)
        // Drawn at its size, with a thin margin; its middle is the picture, opaque.
        XCTAssertEqual(Int(layer.width), 540 + 4, accuracy: 2)
        XCTAssertEqual(Int(layer.height), 270 + 4, accuracy: 2)
        XCTAssertEqual(Double(layer.size), Double(layer.height) / 1080, accuracy: 0.002)
        let middle = (Int(layer.height) / 2 * Int(layer.width) + Int(layer.width) / 2) * 4
        XCTAssertEqual(layer.rgba[middle + 3], 255)
    }

    func testAShadowMakesRoomAroundThePicture() throws {
        var t = Title.picture(try widePicture())
        t.size = 0.25
        t.shadow = true
        let layer = try XCTUnwrap(TitleRenderer.titleLayers([t], frame: CGSize(width: 1920, height: 1080), lead: 0).first)
        XCTAssertGreaterThan(Int(layer.height), 270 + 20)
        // The corner is outside the picture: see-through, or only the shadow's faint edge.
        XCTAssertLessThan(layer.rgba[3], 40)
    }

    func testAMissingPictureDrawsNothingButCanStillBeFound() throws {
        var t = Title.picture(try widePicture())
        t.image = URL(fileURLWithPath: "/nowhere/Gone.png")
        XCTAssertTrue(TitleRenderer.titleLayers([t], frame: CGSize(width: 1920, height: 1080), lead: 0).isEmpty)
        // A box to click on, so it can be replaced or deleted.
        XCTAssertGreaterThan(TitleRenderer.box(t, frame: CGSize(width: 1920, height: 1080)).width, 0)
    }

    func testThePolishChecksLeavePicturesAlone() throws {
        var t = Title.picture(try widePicture())
        t.size = 0.03
        t.duration = 0.4
        t.y = 0.99
        var i = ReviewInput(aspect: .landscape, timing: CardTiming(content: 12))
        i.titles = [t]
        // Not words: nothing to read, so nothing is too small, too brief or too near the edge.
        XCTAssertTrue(Review.check(i).isEmpty)
        XCTAssertEqual(Review.fixTitles([t], aspect: .landscape, content: 12).titles, [t])
    }
}
