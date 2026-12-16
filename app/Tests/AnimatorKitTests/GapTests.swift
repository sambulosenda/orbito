@testable import AnimatorKit
import XCTest

/// Gaps on the main track: a deleted clip's time left empty, the device out of the frame.
final class GapTests: XCTestCase {
    /// Three clips of a 20 s recording: 2–6, 8–12 and 15–18.
    private func edits() -> EditList {
        var e = EditList(duration: 20)
        e.segments = [EditSegment(sourceStart: 2, sourceEnd: 6), EditSegment(sourceStart: 8, sourceEnd: 12),
                      EditSegment(sourceStart: 15, sourceEnd: 18)]
        return e
    }

    func testDeletingLeavingAGapKeepsEverythingAfterInPlace() {
        var e = edits()
        let before = (e.starts, e.duration)
        let id = e.segments[1].id
        XCTAssertTrue(e.deleteLeavingGap(segment: 1))
        XCTAssertEqual(e.starts, before.0)
        XCTAssertEqual(e.duration, before.1, accuracy: 1e-9)
        XCTAssertTrue(e.segments[1].isGap)
        XCTAssertEqual(e.segments[1].id, id)
        XCTAssertEqual(e.clipCount, 2)
        // Where the clip was, the device is out of the frame (output time: in point 1, lead 0.5).
        let hidden = e.hiddenRanges(trimStart: 1, lead: 0.5)
        XCTAssertEqual(hidden.starts, [3.5])
        XCTAssertEqual(hidden.ends, [7.5])
    }

    func testAGapAtTheEndGoesAndTheLastClipStays() {
        var e = edits()
        XCTAssertTrue(e.deleteLeavingGap(segment: 2))
        XCTAssertEqual(e.segments.count, 2)
        XCTAssertFalse(e.hasGaps)
        XCTAssertTrue(e.deleteLeavingGap(segment: 0))
        XCTAssertFalse(e.deleteLeavingGap(segment: 1), "the only clip left")
    }

    func testNeighbouringGapsBecomeOneAndCloseUp() {
        var e = edits()
        e.segments.append(EditSegment(sourceStart: 19, sourceEnd: 20))
        e.deleteLeavingGap(segment: 1)
        e.deleteLeavingGap(segment: 2)
        XCTAssertEqual(e.segments.count, 3)
        XCTAssertEqual(e.segments[1].hold, 7, accuracy: 1e-9)
        XCTAssertTrue(e.closeGaps())
        XCTAssertEqual(e.duration, 5, accuracy: 1e-9)
        XCTAssertFalse(e.closeGaps())
    }

    func testDeletingAGapClosesIt() {
        var e = edits()
        e.deleteLeavingGap(segment: 1)
        XCTAssertFalse(e.deleteGap(segment: 0), "not a gap")
        XCTAssertTrue(e.deleteGap(segment: 1))
        XCTAssertEqual(e.duration, 7, accuracy: 1e-9)
    }

    /// Saved before gaps existed: decodes with no gaps. Saved with one: a build that predates
    /// gaps reads a freeze (the extra key is ignored).
    func testOlderProjectsReadAndGapsRoundTrip() throws {
        var e = edits()
        let old = try JSONEncoder().encode(e)
        XCTAssertFalse(try JSONDecoder().decode(EditList.self, from: old).hasGaps)
        e.deleteLeavingGap(segment: 1)
        let back = try JSONDecoder().decode(EditList.self, from: try JSONEncoder().encode(e))
        XCTAssertEqual(back, e)
        XCTAssertTrue(back.segments[1].isGap && back.segments[1].freeze)
    }

    /// Touches in a gap's time are dropped: no recording plays there.
    func testATapInADeletedClipIsDropped() {
        var e = edits()
        e.deleteLeavingGap(segment: 1)
        XCTAssertNil(e.editedTime(ofSource: 9))
        XCTAssertEqual(e.editedTime(ofSource: 16) ?? -1, 9, accuracy: 1e-9)
    }

    /// The Position tool: later opens a gap before and eats the one after; nothing else moves.
    func testPositioningAClipOpensAndClosesGaps() {
        var e = edits()
        e.deleteLeavingGap(segment: 1)              // 2–6 | gap 4 | 15–18
        let end = e.duration
        XCTAssertEqual(e.position(segment: 2, by: -3), -3, accuracy: 1e-9)
        XCTAssertEqual(e.starts[2], 5, accuracy: 1e-9)
        XCTAssertEqual(e.segments[1].hold, 1, accuracy: 1e-9)
        XCTAssertEqual(e.duration, end - 3, accuracy: 1e-9, "the last clip has nothing after it to hold")
        // Only as far as the gap before goes.
        XCTAssertEqual(e.position(segment: 2, by: -5), -1, accuracy: 1e-9)
        XCTAssertFalse(e.hasGaps)
        // The first clip later: a gap opens before it, and the clip after can't be covered.
        XCTAssertEqual(e.position(segment: 0, by: 2), 0, accuracy: 1e-9)
        XCTAssertEqual(e.position(segment: 0, by: 2, rippleLater: true), 2, accuracy: 1e-9)
        XCTAssertTrue(e.segments[0].isGap)
        XCTAssertEqual(e.starts[1], 2, accuracy: 1e-9)
        XCTAssertEqual(e.starts[2], 6, accuracy: 1e-9)
    }

    func testMovingEarlierLeavesAGapAfterSoLaterClipsStay() {
        var e = edits()
        e.deleteLeavingGap(segment: 0)              // gap 4 | 8–12 | 15–18
        let third = e.starts[2]
        XCTAssertEqual(e.position(segment: 1, by: -1.5), -1.5, accuracy: 1e-9)
        XCTAssertEqual(e.starts[1], 2.5, accuracy: 1e-9)
        XCTAssertTrue(e.segments[2].isGap)
        XCTAssertEqual(e.starts[3], third, accuracy: 1e-9)
    }
}
