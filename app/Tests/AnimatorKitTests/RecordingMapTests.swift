@testable import AnimatorKit
import CoreGraphics
import CoreText
import XCTest

/// Reading what a screen is called (RecordingAnalysis): its heading, not a figure or the clock,
/// and a heading on two lines read whole.
final class RecordingMapTests: XCTestCase {
    private func screen(_ texts: [(String, CGFloat, CGFloat)]) -> CGImage {
        let w = 600, h = 1300
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(gray: 0.97, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        for (text, size, top) in texts {
            let font = CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                kCTFontAttributeName as NSAttributedString.Key: font,
                kCTForegroundColorAttributeName as NSAttributedString.Key: CGColor(gray: 0.1, alpha: 1),
            ]))
            ctx.textPosition = CGPoint(x: 40, y: CGFloat(h) - top - size)
            CTLineDraw(line, ctx)
        }
        return ctx.makeImage()!
    }

    func testTheHeadingIsTheBiggestWordsNotAFigureOrTheClock() {
        let image = screen([("9:41", 30, 12), ("Today", 56, 150), ("23.5 km", 90, 260), ("Morning run", 34, 520), ("Evening ride", 34, 600)])
        let read = RecordingAnalysis.heading(image)
        XCTAssertEqual(read.title, "Today")
        XCTAssertTrue(read.words.contains("Morning run"), "\(read.words)")
        XCTAssertFalse(read.words.contains("9:41"), "the status bar is left out")
    }

    func testAHeadingOnTwoLinesIsReadWhole() {
        let image = screen([("A launch film", 60, 300), ("from ten seconds", 60, 372), ("One recording of a running app.", 26, 470)])
        XCTAssertEqual(RecordingAnalysis.prominent(image), "A launch film from ten seconds")
    }

    /// A title over a paragraph is the title alone.
    func testATitleOverAParagraphIsReadAlone() {
        let image = screen([("General", 44, 300), ("Manage your overall setup and", 34, 360), ("preferences for iPhone, such as", 34, 404),
                            ("software updates and language.", 34, 448)])
        XCTAssertEqual(RecordingAnalysis.prominent(image), "General")
    }

    func testFiguresAreNotWords() {
        XCTAssertFalse(RecordingAnalysis.wordy("23.5 km"))
        XCTAssertFalse(RecordingAnalysis.wordy("9:41"))
        XCTAssertTrue(RecordingAnalysis.wordy("Morning run"))
    }
}
