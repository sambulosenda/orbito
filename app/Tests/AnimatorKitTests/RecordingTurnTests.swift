@testable import AnimatorKit
import AnimatorBindings
import CoreGraphics
import XCTest

final class RecordingTurnTests: XCTestCase {
    func testAQuarterTurnMovesPointsAsThePictureTurns() {
        // Turned right: the top left corner goes to the top right, the top right to the bottom right.
        XCTAssertEqual(CropSettings.turn(CGPoint(x: 0, y: 0), by: 1), CGPoint(x: 1, y: 0))
        XCTAssertEqual(CropSettings.turn(CGPoint(x: 1, y: 0), by: 1), CGPoint(x: 1, y: 1))
        XCTAssertEqual(CropSettings.turn(CGPoint(x: 0.2, y: 0.3), by: 4), CGPoint(x: 0.2, y: 0.3))
        let p = CGPoint(x: 0.2, y: 0.7)
        XCTAssertEqual(CropSettings.turn(CropSettings.turn(p, by: 1), by: 3).x, p.x, accuracy: 1e-9)
        // A box along the top turned right runs down the right side.
        let r = CropSettings.turn([0.1, 0, 0.5, 0.2], by: 1)
        XCTAssertEqual(r.map { Double($0) }, [0.8, 0.1, 0.2, 0.5].map { $0 }, accuracy: 1e-6)
    }

    func testTouchesTurnWithThePicture() {
        let set = TouchSet(tracks: [TouchSet.tap(at: 1, x: 0.25, y: 0.1)], source: .manual)
        let turned = CropSettings.turn(set, by: 1)
        XCTAssertEqual(turned.tracks[0].points[0].x, 0.9, accuracy: 1e-6)
        XCTAssertEqual(turned.tracks[0].points[0].y, 0.25, accuracy: 1e-6)
        XCTAssertEqual(turned.tracks[0].points[0].t, 1)
    }

    func testAPictureTurnsClockwise() throws {
        // 4 × 2, its left half red: turned right it's 2 × 4 with red on top.
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 4, height: 2, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 4, height: 2))
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
        let turned = CropSettings.turn(try XCTUnwrap(ctx.makeImage()), by: 1)
        XCTAssertEqual(turned.width, 2)
        XCTAssertEqual(turned.height, 4)
        let data = try XCTUnwrap(turned.dataProvider?.data as Data?)
        let row = turned.bytesPerRow
        XCTAssertGreaterThan(data[0], 200, "top is red")
        XCTAssertGreaterThan(data[3 * row + 2], 200, "bottom is blue")
    }

    func testTurnedMediaSwapsItsShapeAndUnturnsCleanly() throws {
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try XCTUnwrap(ctx.makeImage())
        let media = MediaInput(kind: .still(image), displayAspect: 2, quarterTurns: 0, duration: 6, poster: image)
        let right = media.turned(1)
        XCTAssertEqual(right.displayAspect, 0.5)
        XCTAssertEqual(right.quarterTurns, 1)
        XCTAssertEqual(right.extraTurns, 1)
        XCTAssertEqual(right.poster.width, 20)
        let back = right.turned(0)
        XCTAssertEqual(back.displayAspect, 2)
        XCTAssertEqual(back.quarterTurns, 0)
        XCTAssertEqual(back.poster.width, 40)
        let half = right.turned(2)
        XCTAssertEqual(half.displayAspect, 2)
        XCTAssertEqual(half.quarterTurns, 2)
    }

    func testCropReadsOldFilesAndWritesTurnsOnlyWhenTurned() throws {
        let old = try JSONDecoder().decode(CropSettings.self, from: Data(#"{"top":0.06,"bottom":0,"left":0,"right":0}"#.utf8))
        XCTAssertEqual(old.top, 0.06)
        XCTAssertEqual(old.turns, 0)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(old), as: UTF8.self).contains("turns"))
        var turned = old
        turned.turns = 3
        XCTAssertEqual(try JSONDecoder().decode(CropSettings.self, from: JSONEncoder().encode(turned)), turned)
    }

    func testTapShapeAndOpacityRoundTripAndDefault() throws {
        var s = defaultStyle
        XCTAssertEqual(s.rippleShape, 0)
        XCTAssertEqual(s.rippleOpacity, 1)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(s), as: UTF8.self).contains("rippleShape"))
        s.rippleShape = 2
        s.rippleOpacity = 0.5
        let back = try JSONDecoder().decode(Style.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back.rippleShape, 2)
        XCTAssertEqual(back.rippleOpacity, 0.5)
    }
}

private func XCTAssertEqual(_ a: [Double], _ b: [Double], accuracy: Double, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(a.count, b.count, file: file, line: line)
    for (x, y) in zip(a, b) { XCTAssertEqual(x, y, accuracy: accuracy, file: file, line: line) }
}
