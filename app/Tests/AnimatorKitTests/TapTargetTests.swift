@testable import AnimatorKit
import CoreGraphics
import CoreText
import XCTest

/// Finding what was tapped (TapTargets): the words under the finger and the rest of their row.
final class TapTargetTests: XCTestCase {
    /// A plain settings-like screen: rows of words, each with a value at the right.
    private func screen() -> CGImage {
        let w = 600, h = 1300
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(gray: 0.96, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        let font = CTFontCreateWithName("Helvetica" as CFString, 34, nil)
        func draw(_ text: String, x: CGFloat, top: CGFloat) {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                kCTFontAttributeName as NSAttributedString.Key: font,
                kCTForegroundColorAttributeName as NSAttributedString.Key: CGColor(gray: 0.1, alpha: 1),
            ]))
            ctx.textPosition = CGPoint(x: x, y: CGFloat(h) - top - 34)
            CTLineDraw(line, ctx)
        }
        for (i, (label, value)) in [("General", "iOS 27"), ("Accessibility", "On"), ("Privacy", "Ask")].enumerated() {
            let top = 300 + CGFloat(i) * 120
            draw(label, x: 60, top: top)
            draw(value, x: 430, top: top)
        }
        return ctx.makeImage()!
    }

    func testTheRowUnderTheFingerIsFound() throws {
        // A tap on "Accessibility" (the second row), a little right of its words.
        let finger = CGPoint(x: 0.4, y: (420.0 + 17) / 1300)
        let hit = try XCTUnwrap(TapTargets.locate(in: screen(), at: finger))
        XCTAssertTrue(hit.text?.hasPrefix("Accessibility") == true, hit.text ?? "nil")
        XCTAssertTrue(hit.rect.contains(finger))
        // The row only: not the rows above and below it.
        XCTAssertGreaterThan(hit.rect.minY, (300.0 + 34) / 1300)
        XCTAssertLessThan(hit.rect.maxY, 540.0 / 1300)
        // From its label on (fast reading can miss a short value beside it; the label is enough).
        XCTAssertLessThan(hit.rect.minX, 60.0 / 600)
        XCTAssertGreaterThan(hit.rect.maxX, 0.4)
    }

    /// A row tapped far along from its label: the whole row.
    func testARowTappedAwayFromItsWordsIsTheWholeRow() throws {
        let finger = CGPoint(x: 0.6, y: (300.0 + 17) / 1300)
        let hit = try XCTUnwrap(TapTargets.locate(in: screen(), at: finger))
        XCTAssertTrue(hit.text?.hasPrefix("General") == true, hit.text ?? "nil")
        XCTAssertLessThan(hit.rect.minX, 0.05)
        XCTAssertGreaterThan(hit.rect.maxX, 0.95)
    }

    /// Words as a screen reads: Unwalked's time picker, and a row of its loops.
    private func line(_ text: String, _ x0: CGFloat, _ x1: CGFloat, _ y: CGFloat, _ h: CGFloat) -> (rect: CGRect, text: String) {
        (CGRect(x: x0, y: y - h / 2, width: x1 - x0, height: h), text)
    }

    func testOneOfARowOfChoicesIsThatChoiceAlone() throws {
        let lines = [line("40", 0.055, 0.247, 0.727, 0.055), line("min", 0.273, 0.360, 0.744, 0.019),
                     line("20", 0.134, 0.176, 0.810, 0.013), line("40", 0.362, 0.407, 0.810, 0.013),
                     line("60", 0.593, 0.636, 0.810, 0.013), line("90", 0.822, 0.868, 0.810, 0.013),
                     line("Find my first loop", 0.332, 0.670, 0.891, 0.019)]
        let hit = try XCTUnwrap(TapTargets.control(at: CGPoint(x: 0.614, y: 0.807), among: lines, wide: 0.46))
        XCTAssertEqual(hit.text, "60")
        // Its own part of the row: not the choices beside it.
        XCTAssertGreaterThan(hit.rect.minX, 0.45)
        XCTAssertLessThan(hit.rect.maxX, 0.78)
        XCTAssertTrue(hit.rect.contains(CGPoint(x: 0.614, y: 0.807)))
        // A value and its unit are still one thing.
        XCTAssertEqual(TapTargets.control(at: CGPoint(x: 0.15, y: 0.73), among: lines, wide: 0.46)?.text, "40 min")
    }

    func testARowWithALotOnItIsNamedByItsTitle() throws {
        let lines = [line("Curtain Road", 0.093, 0.344, 0.717, 0.016), line("41 min", 0.091, 0.200, 0.739, 0.013),
                     line("3.2 km", 0.666, 0.834, 0.728, 0.019), line("new", 0.850, 0.909, 0.733, 0.008),
                     line("Anning Street", 0.091, 0.360, 0.797, 0.019), line("40 min", 0.091, 0.206, 0.817, 0.013),
                     line("3.2 km", 0.666, 0.834, 0.806, 0.019), line("new", 0.850, 0.909, 0.810, 0.008)]
        let hit = try XCTUnwrap(TapTargets.control(at: CGPoint(x: 0.5, y: 0.805), among: lines, wide: 0.46))
        XCTAssertEqual(hit.text, "Anning Street")
        // Tapped nearer the detail under the title: the same row, the same name.
        XCTAssertEqual(TapTargets.control(at: CGPoint(x: 0.3, y: 0.82), among: lines, wide: 0.46)?.text, "Anning Street")
        XCTAssertEqual(TapTargets.control(at: CGPoint(x: 0.5, y: 0.727), among: lines, wide: 0.46)?.text, "Curtain Road")
        // The whole row is the control.
        XCTAssertLessThan(hit.rect.minX, 0.05)
        XCTAssertGreaterThan(hit.rect.maxX, 0.95)
    }

    func testNothingIsFoundAwayFromWords() {
        XCTAssertNil(TapTargets.locate(in: screen(), at: CGPoint(x: 0.5, y: 0.9)))
    }
}
