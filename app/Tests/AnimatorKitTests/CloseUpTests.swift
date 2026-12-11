import CoreGraphics
import XCTest
@testable import AnimatorKit

final class CloseUpTests: XCTestCase {
    /// A 240×240 picture: `draw` paints it on white.
    private func picture(_ draw: (CGContext) -> Void) -> CGImage {
        let ctx = CGContext(data: nil, width: 240, height: 240, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 240, height: 240))
        draw(ctx)
        return ctx.makeImage()!
    }

    /// A flat or smoothly shaded box has no detail; lines of text do.
    func testDetailTellsAnEmptyBoxFromText() {
        let page = picture { ctx in
            // An orange box shading darker, top half; lines of "text" below.
            let colors = [CGColor(red: 0.95, green: 0.6, blue: 0.25, alpha: 1), CGColor(red: 0.6, green: 0.35, blue: 0.1, alpha: 1)] as CFArray
            let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 1])!
            ctx.saveGState(); ctx.clip(to: CGRect(x: 0, y: 120, width: 240, height: 120))
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 240), end: CGPoint(x: 0, y: 120), options: [])
            ctx.restoreGState()
            ctx.setFillColor(CGColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1))
            for row in 0..<8 { for word in 0..<6 { ctx.fill(CGRect(x: 10 + word * 38, y: 10 + row * 13, width: 30, height: 4)) } }
        }
        let box = CGRect(x: 0.1, y: 0.05, width: 0.8, height: 0.4), text = CGRect(x: 0, y: 0.55, width: 1, height: 0.45)
        XCTAssertLessThan(Review.detail(page, in: box), Review.emptyDetail)
        XCTAssertGreaterThan(Review.detail(page, in: text), 0.4)
        XCTAssertLessThan(Review.detail(picture { _ in }, in: box), Review.emptyDetail, "a blank canvas")
    }

    /// On a page with an empty box in the middle and text below it, the window with the most in
    /// it is on the text, though the box is nearer where it was asked for.
    func testTheFullestPartOfAPageIsItsTextNotItsEmptyBox() {
        let page = picture { ctx in
            let colors = [CGColor(red: 0.95, green: 0.6, blue: 0.25, alpha: 1), CGColor(red: 0.6, green: 0.35, blue: 0.1, alpha: 1)] as CFArray
            let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 1])!
            ctx.saveGState(); ctx.clip(to: CGRect(x: 20, y: 90, width: 200, height: 140))
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 230), end: CGPoint(x: 0, y: 90), options: [])
            ctx.restoreGState()
            ctx.setFillColor(CGColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1))
            for row in 0..<6 { for word in 0..<4 { ctx.fill(CGRect(x: 50 + word * 36, y: 8 + row * 12, width: 28, height: 4)) } }
        }
        let map = Review.DetailMap(page)!
        let found = map.fullest(size: CGSize(width: 0.5, height: 0.3), near: CGPoint(x: 0.5, y: 0.4))!
        XCTAssertGreaterThan(found.rect.minY, 0.6, "on the text at the bottom")
        XCTAssertGreaterThan(found.share, 0.5)
        XCTAssertLessThan(Review.DetailMap(picture { _ in })!.fullest(size: CGSize(width: 0.5, height: 0.3), near: CGPoint(x: 0.5, y: 0.5))!.share, 0.05)
    }

    /// A screen bigger than the frame is a close-up, and what of it is in view is found; one
    /// that fits isn't.
    func testACloseUpIsWhereTheScreenSpillsOutOfTheFrame() {
        let fits = DeviceSample(time: 1, screen: CGRect(x: 0.3, y: 0.1, width: 0.4, height: 0.8), body: CGRect(x: 0.28, y: 0.08, width: 0.44, height: 0.84))
        // Twice the frame's size, its top left quarter in view.
        let close = DeviceSample(time: 2, screen: CGRect(x: 0, y: 0, width: 2, height: 2), body: CGRect(x: -0.05, y: -0.05, width: 2.1, height: 2.1))
        let views = Review.closeUpViews([fits, close])
        XCTAssertEqual(views.map(\.time), [2])
        XCTAssertEqual(views[0].view.minX, 0, accuracy: 0.001)
        XCTAssertEqual(views[0].view.maxX, 0.5, accuracy: 0.04)
        XCTAssertEqual(views[0].view.maxY, 0.5, accuracy: 0.04)
    }

    /// Over half a second in close on nothing is reported, unless there's a tap in it.
    func testOnlyALastingEmptyCloseUpWithoutATapIsReported() {
        let blank = picture { _ in }
        let view = CGRect(x: 0, y: 0, width: 0.5, height: 0.5)
        let views = stride(from: 2.0, through: 3.0, by: 0.25).map { Review.CloseUpView(time: $0, view: view) }
        let frames = [CGImage?](repeating: blank, count: views.count)
        let found = Review.emptyCloseUps(views, frames: frames, taps: [], shots: [], aspect: .portrait)
        XCTAssertEqual(found.map(\.kind), [.closeUpEmpty])
        XCTAssertEqual(found.first?.start ?? 0, 2, accuracy: 1e-6)
        XCTAssertTrue(Review.emptyCloseUps(views, frames: frames, taps: [2.6], shots: [], aspect: .portrait).isEmpty, "a close-up on a tap")
        XCTAssertTrue(Review.emptyCloseUps(Array(views.prefix(1)), frames: frames, taps: [], shots: [], aspect: .portrait).isEmpty, "too brief")
    }

    /// A Mac recording's pointer: a close-up it hasn't reached yet is empty even with a click
    /// coming, and one it's in isn't.
    func testACloseUpBeforeThePointerArrivesIsEmpty() {
        let blank = picture { _ in }
        let view = CGRect(x: 0, y: 0, width: 0.5, height: 0.5)
        let views = stride(from: 2.0, through: 3.0, by: 0.25).map { Review.CloseUpView(time: $0, view: view) }
        let frames = [CGImage?](repeating: blank, count: views.count)
        // Outside the view until 2.6 s, then on the target; the click at 2.75.
        let pointer: (Double) -> CGPoint? = { $0 < 2.6 ? CGPoint(x: 0.9, y: 0.9) : CGPoint(x: 0.25, y: 0.25) }
        let found = Review.emptyCloseUps(views, frames: frames, taps: [2.75], shots: [], aspect: .portrait, pointer: pointer)
        XCTAssertEqual(found.map(\.kind), [.closeUpEmpty], "in close before the pointer gets there")
        XCTAssertEqual(found.first?.start ?? 0, 2, accuracy: 1e-6)
        XCTAssertTrue(Review.emptyCloseUps(views, frames: frames, taps: [2.75], shots: [], aspect: .portrait,
                                           pointer: { _ in CGPoint(x: 0.25, y: 0.25) }).isEmpty, "the pointer there all along")
    }
}
