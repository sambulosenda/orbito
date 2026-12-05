import XCTest
@testable import AnimatorKit

final class BlankDetectionTests: XCTestCase {
    func testAFlatScreenWithAStatusBarIsBlankAndAScreenWithThingsOnItIsnt() {
        var white = [UInt8](repeating: 239, count: 1000)
        for i in 0..<15 { white[i] = 20 } // the clock and the island
        XCTAssertTrue(BlankDetection.isBlank(white[...]))
        var app = white
        for i in 300..<500 { app[i] = 40 } // a button
        XCTAssertFalse(BlankDetection.isBlank(app[...]))
        XCTAssertTrue(BlankDetection.isBlank([UInt8](repeating: 0, count: 1000)[...]))
    }

    func testBlankStretchesRunToTheNextFrameThatIsnt() {
        let seen: [(t: Double, blank: Bool)] = [(0, false), (2.75, true), (3.2, false), (5, true), (5.1, false), (9, true)]
        XCTAssertEqual(BlankDetection.stretches(seen, end: 10, least: 0.25), [Pause(start: 2.75, end: 3.2), Pause(start: 9, end: 10)])
    }
}
