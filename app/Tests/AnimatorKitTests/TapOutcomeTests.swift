import XCTest
@testable import AnimatorKit

final class TapOutcomeTests: XCTestCase {
    private func cells(_ boxes: [CGRect]) -> [Bool] {
        var moved = [Bool](repeating: false, count: TapOutcomes.columns * TapOutcomes.rows)
        for y in 0..<TapOutcomes.rows {
            for x in 0..<TapOutcomes.columns {
                let p = CGPoint(x: (CGFloat(x) + 0.5) / CGFloat(TapOutcomes.columns), y: (CGFloat(y) + 0.5) / CGFloat(TapOutcomes.rows))
                if boxes.contains(where: { $0.contains(p) }) { moved[y * TapOutcomes.columns + x] = true }
            }
        }
        return moved
    }

    func testWhatATapChangedIsTheBoxRoundIt() throws {
        // A route drawn on the map above the sheet, and the clock ticking over in the corner.
        let found = try XCTUnwrap(TapOutcomes.changed(cells([CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.35), CGRect(x: 0.05, y: 0.01, width: 0.04, height: 0.012)])))
        XCTAssertEqual(found.rect.minY, 0.1, accuracy: 0.03)
        XCTAssertEqual(found.rect.maxY, 0.45, accuracy: 0.03)
        XCTAssertEqual(found.share, 0.28, accuracy: 0.03)
        // Next to nothing changing is nothing.
        XCTAssertNil(TapOutcomes.changed(cells([CGRect(x: 0.5, y: 0.5, width: 0.05, height: 0.03)])))
    }

    func testACloseUpOnTheButtonLeavesOutTheMapAboveIt() {
        let button = CGRect(x: 0, y: 0.72, width: 1, height: 0.28)
        // The map changed: out of a close-up on the button at the bottom.
        XCTAssertTrue(TapOutcomes.leavesOut(CGRect(x: 0.05, y: 0.1, width: 0.9, height: 0.4), view: button))
        // The button's own row changed (a switch, a choice lighting up): in it.
        XCTAssertFalse(TapOutcomes.leavesOut(CGRect(x: 0.5, y: 0.78, width: 0.25, height: 0.05), view: button))
        // A whole new screen: mostly out of it.
        XCTAssertTrue(TapOutcomes.leavesOut(CGRect(x: 0, y: 0.05, width: 1, height: 0.95), view: button))
    }
}
