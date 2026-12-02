@testable import AnimatorKit
import XCTest

/// When the device counts as grazing the frame's edge (Review.grazes).
final class GrazeTests: XCTestCase {
    private func sample(_ body: CGRect) -> DeviceSample {
        DeviceSample(time: 0, screen: body.insetBy(dx: body.width * 0.05, dy: body.height * 0.05), body: body)
    }

    /// A phone at rest: just past the edge, or just inside it, grazes; well past or well in doesn't.
    func testAPhoneAtRestGrazesNearTheEdge() {
        XCTAssertTrue(Review.grazes(sample(CGRect(x: 0.4, y: 0.1, width: 0.36, height: 0.92))), "2% past the bottom")
        XCTAssertTrue(Review.grazes(sample(CGRect(x: 0.4, y: 0.1, width: 0.36, height: 0.897))), "a hair inside")
        XCTAssertFalse(Review.grazes(sample(CGRect(x: 0.4, y: 0.1, width: 0.36, height: 0.8))), "room below")
        XCTAssertFalse(Review.grazes(sample(CGRect(x: 0.4, y: 0.1, width: 0.36, height: 1.0))), "a tenth of it past: cropped")
    }

    /// A close-up of a laptop, its base far below the frame: its lid a tenth of the frame past the
    /// top is cropped on purpose, though that's a thirtieth of its whole height.
    func testACloseUpsCropIsOnPurposePastATenthOfTheFrame() {
        let close = CGRect(x: -0.5, y: -0.1, width: 1.64, height: 3.04)
        XCTAssertFalse(Review.grazes(sample(close)))
        XCTAssertTrue(Review.grazes(sample(close.offsetBy(dx: 0, dy: 0.06))), "4% past the top")
    }
}
