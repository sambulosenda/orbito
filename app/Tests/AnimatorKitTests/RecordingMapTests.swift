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
        XCTAssertEqual(RecordingAnalysis.prominent(image), "General",
                       "OCR: \(ScreenText.read(image).map { ($0.topCandidates(1).first?.string ?? "", $0.boundingBox) })")
    }

    func testFiguresAreNotWords() {
        XCTAssertFalse(RecordingAnalysis.wordy("23.5 km"))
        XCTAssertFalse(RecordingAnalysis.wordy("9:41"))
        XCTAssertTrue(RecordingAnalysis.wordy("Morning run"))
    }

    /// Even when OCR boxes for the first lines of a paragraph sit close to the title's measured
    /// height (as Vision `.accurate` can do on wide lines), both a short-title break and a
    /// continuing paragraph return the title on its own.
    func testJoinedRejectsParagraphContinuingPastTitleTolerance() {
        let wideTitle = (rect: CGRect(x: 0.07, y: 0.24, width: 0.72, height: 0.0262), text: "Display & Brightness")
        let wideLines: [(rect: CGRect, text: String)] = [
            wideTitle,
            (CGRect(x: 0.07, y: 0.28, width: 0.82, height: 0.0295), "Manage your overall setup and"),
            (CGRect(x: 0.07, y: 0.315, width: 0.84, height: 0.0292), "preferences for iPhone, such as"),
            (CGRect(x: 0.07, y: 0.35, width: 0.80, height: 0.0278), "software updates and language."),
        ]
        XCTAssertEqual(RecordingAnalysis.joined(wideTitle, in: wideLines).text, "Display & Brightness")

        let shortTitle = (rect: CGRect(x: 0.07, y: 0.24, width: 0.27, height: 0.0262), text: "General")
        let shortLines: [(rect: CGRect, text: String)] = [
            shortTitle,
            (CGRect(x: 0.07, y: 0.28, width: 0.83, height: 0.032), "Manage your overall setup and"),
            (CGRect(x: 0.07, y: 0.315, width: 0.86, height: 0.032), "preferences for iPhone, such as"),
        ]
        XCTAssertEqual(RecordingAnalysis.joined(shortTitle, in: shortLines).text, "General")
    }

    /// Vision `.accurate` can pad wide body lines past their glyph ink (49 px for 34 pt text vs
    /// 39 px for a 44 pt heading); `tightRect` measures the actual inked rows so the heading wins.
    func testTightRectRecoversTrueGlyphHeightFromPaddedVisionBoxes() {
        let image = screen([
            ("General", 44, 300),
            ("Manage your overall setup and", 34, 360),
            ("preferences for iPhone, such as", 34, 404),
            ("software updates and language.", 34, 448),
        ])
        let padded: [(String, CGRect)] = [
            ("General", CGRect(x: 0.0665, y: 0.7320, width: 0.2770, height: 0.0298)),
            ("Manage your overall setup and", CGRect(x: 0.0541, y: 0.6831, width: 0.8468, height: 0.0378)),
            ("preferences for iPhone, such as", CGRect(x: 0.0541, y: 0.6500, width: 0.8739, height: 0.0377)),
            ("software updates and language.", CGRect(x: 0.0667, y: 0.6231, width: 0.8700, height: 0.0277)),
        ]
        let lines = padded.map { (rect: RecordingAnalysis.tightRect(in: image, visionBox: $0.1), text: $0.0) }
        let top = lines.max { (RecordingAnalysis.size($0), -$0.rect.minY) < (RecordingAnalysis.size($1), -$1.rect.minY) }
        XCTAssertEqual(top?.text, "General")
        XCTAssertEqual(top.map { RecordingAnalysis.joined($0, in: lines).text }, "General")
    }
}
