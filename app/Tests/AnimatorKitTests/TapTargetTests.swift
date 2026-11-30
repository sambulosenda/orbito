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

    func testNothingIsFoundAwayFromWords() {
        XCTAssertNil(TapTargets.locate(in: screen(), at: CGPoint(x: 0.5, y: 0.9)))
    }
}
