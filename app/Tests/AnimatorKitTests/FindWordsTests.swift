import CoreGraphics
import CoreText
import XCTest
@testable import AnimatorKit

final class FindWordsTests: XCTestCase {
    /// A page 1440×900 with `lines` of large black words, one under another, from the middle.
    private func page(_ lines: [String]) -> CGImage {
        let ctx = CGContext(data: nil, width: 1440, height: 900, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 1440, height: 900))
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 64, nil)
        for (i, text) in lines.enumerated() {
            let s = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: CGColor(red: 0, green: 0, blue: 0, alpha: 1)])
            ctx.textPosition = CGPoint(x: 420, y: 520 - CGFloat(i) * 80)
            CTLineDraw(CTLineCreateWithAttributedString(s), ctx)
        }
        return ctx.makeImage()!
    }

    /// A heading set on two lines is found by its whole words, its punctuation aside.
    func testWordsThatWrapAreFound() throws {
        let image = page(["Six looks. Seven", "templates."])
        let r = try XCTUnwrap(TapTargets.find("Six looks. Seven templates.", in: image))
        // Both lines: from above the first (y 380/900 from the top) to below the second.
        XCTAssertLessThan(r.minY, 0.42)
        XCTAssertGreaterThan(r.maxY, 0.5)
        XCTAssertNotNil(TapTargets.find("six looks seven", in: image), "one line, punctuation aside")
        XCTAssertNil(TapTargets.find("Eight looks", in: image))
    }
}
