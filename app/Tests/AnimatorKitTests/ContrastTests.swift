@testable import AnimatorKit
import CoreGraphics
import XCTest

/// Titles hard to read over the app's screen (Review.lowContrastTitles), which the app's review
/// and the agent server's both run.
final class ContrastTests: XCTestCase {
    private func plain(_ grey: CGFloat) -> CGImage {
        let ctx = CGContext(data: nil, width: 40, height: 80, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(gray: grey, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 80))
        return ctx.makeImage()!
    }

    private func title(_ change: (inout Title) -> Void = { _ in }) -> Title {
        var t = Title()
        t.text = "Ship faster"
        t.start = 1
        t.duration = 3
        t.y = 0.5
        t.color = Rgb(r: 1, g: 1, b: 0.98)
        change(&t)
        return t
    }

    /// The whole frame is the screen, as if the device filled it.
    private let onScreen: (Double, Float, Float) -> CGPoint? = { _, x, y in CGPoint(x: CGFloat(x), y: CGFloat(y)) }

    func testWhiteWordsOverAWhiteScreenAreHardToRead() {
        let t = title()
        let probes = Review.contrastProbes([t], content: 10)
        XCTAssertEqual(probes.map(\.t), [1.5, 2.5, 3.7])
        XCTAssertEqual(Review.lowContrastTitles(probes, frames: probes.map { _ in plain(0.97) }, aspect: .landscape, screenPoint: onScreen), [t.id])
    }

    func testWhiteWordsOverADarkScreenRead() {
        let probes = Review.contrastProbes([title()], content: 10)
        XCTAssertTrue(Review.lowContrastTitles(probes, frames: probes.map { _ in plain(0.1) }, aspect: .landscape, screenPoint: onScreen).isEmpty)
    }

    /// Off the screen (on the backdrop round the device) nothing is read, so nothing is flagged.
    func testWordsOffTheScreenAreLeftToTheBackdrop() {
        let probes = Review.contrastProbes([title()], content: 10)
        XCTAssertTrue(Review.lowContrastTitles(probes, frames: probes.map { _ in plain(0.97) }, aspect: .landscape) { _, _, _ in nil }.isEmpty)
    }

    /// A pill, an outline, a title behind the device, one after the video and one with no words
    /// aren't looked at.
    func testOnlyTitlesStandingOnTheScreenAreLookedAt() {
        let skipped = [
            title { $0.background = .pill },
            title { $0.stroke = true },
            title { $0.depth = .back },
            title { $0.start = 12 },
            title { $0.text = "  " },
        ]
        XCTAssertTrue(Review.contrastProbes(skipped, content: 10).isEmpty)
    }
}
