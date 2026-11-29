@testable import AnimatorKit
import XCTest

/// Recording a window on this Mac: which windows are offered, and its clicks as taps.
final class MacWindowTests: XCTestCase {
    private func window(_ id: CGWindowID, _ app: String, _ title: String) -> MacWindow {
        MacWindow(id: id, appName: app, title: title)
    }

    func testUntitledHelpersAreLeftOutAndAnAppWithoutTitlesShowsOnce() {
        let listed = MacWindowRecorder.listed([
            (window(1, "Telegram", ""), 300_000), (window(2, "Telegram", ""), 90_000), (window(3, "Telegram", "Chats"), 600_000),
            (window(4, "Calculator", ""), 80_000),
            (window(5, "QuickTime Player", ""), 50_000), (window(6, "QuickTime Player", ""), 400_000),
        ])
        XCTAssertEqual(Set(listed.map(\.id)), [3, 4, 6])
        XCTAssertEqual(window(3, "Telegram", "Chats").name, "Telegram — Chats")
        XCTAssertEqual(window(4, "Calculator", "").name, "Calculator")
    }

    func testClicksBecomeTapsAndADragOneTrack() {
        let touches = MacWindowRecording.touches([
            (1.0, 0.2, 0.3, "began"), (1.08, 0.2, 0.3, "ended"),
            (2.0, 0.1, 0.8, "began"),
            (2.001, 0.12, 0.8, "moved"), // too soon after the last: dropped
            (2.05, 0.3, 0.8, "moved"), (2.10, 0.6, 0.8, "moved"), (2.15, 0.6, 0.8, "ended"),
            (3.0, 0.5, 0.5, "began"), // still pressed when recording stopped
        ])
        XCTAssertEqual(touches.tracks.count, 3)
        XCTAssertFalse(touches.tracks[0].isDrag)
        XCTAssertEqual(touches.tracks[0].begin, 1.0, accuracy: 1e-6)
        XCTAssertTrue(touches.tracks[1].isDrag)
        XCTAssertEqual(touches.tracks[1].points.count, 4)
        XCTAssertEqual(touches.tracks[2].points.count, 1)
        XCTAssertEqual(touches.source, .imported)
        XCTAssertEqual(touches.indicatorRadius, 0, "nothing in the video to paint over")
    }
}
