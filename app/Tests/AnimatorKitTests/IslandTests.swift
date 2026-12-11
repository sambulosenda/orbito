import CoreGraphics
import XCTest
@testable import AnimatorKit

final class IslandTests: XCTestCase {
    /// A phone's screen (402 x 874), `screen` grey all over, with an island `width` points across if given.
    private func frame(screen: CGFloat, island width: CGFloat?) -> CGImage {
        let ctx = CGContext(data: nil, width: 402, height: 874, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(gray: screen, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 402, height: 874))
        if let width {
            // 37 points tall, 14 from the top (the context's y is up).
            ctx.setFillColor(gray: 0, alpha: 1)
            ctx.addPath(CGPath(roundedRect: CGRect(x: (402 - width) / 2, y: 874 - 14 - 37, width: width, height: 37),
                               cornerWidth: 18.5, cornerHeight: 18.5, transform: nil))
            ctx.fillPath()
        }
        return ctx.makeImage()!
    }

    /// An iPhone 17 Pro's island on a light screen is found, at its size and place.
    func testARecordedIslandIsFound() throws {
        let island = try XCTUnwrap(RecordedIsland.find(in: frame(screen: 0.95, island: 126)))
        XCTAssertEqual(island.width, 126.0 / 402, accuracy: 0.015)
        XCTAssertEqual(island.height, 37.0 / 874, accuracy: 0.005)
        XCTAssertEqual(island.y, 32.5 / 874, accuracy: 0.004)
    }

    /// No island recorded, or one on a black screen (which doesn't show): none.
    func testNoIslandWhereNoneShows() {
        XCTAssertNil(RecordedIsland.find(in: frame(screen: 0.95, island: nil)))
        XCTAssertNil(RecordedIsland.find(in: frame(screen: 0.02, island: 126)))
        XCTAssertNil(RecordedIsland.find(in: frame(screen: 0.02, island: nil)))
    }
}
