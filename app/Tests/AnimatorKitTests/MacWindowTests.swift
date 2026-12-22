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

    /// The pointer's path is kept with the project, follows the cuts, and an older project
    /// without one still opens.
    func testThePointerPathIsSavedAndFollowsTheCuts() throws {
        var set = TouchSet(tracks: [TouchSet.tap(at: 3, x: 0.5, y: 0.5)], source: .imported)
        let path = TouchTrack(points: [TouchPoint(t: 1, x: 0.1, y: 0.2), TouchPoint(t: 3, x: 0.5, y: 0.5), TouchPoint(t: 9, x: 0.7, y: 0.6)])
        set.pointer = PointerPath(path: path, height: 0.025)
        let back = try JSONDecoder().decode(TouchSet.self, from: JSONEncoder().encode(set))
        XCTAssertEqual(back, set)
        XCTAssertEqual(back.pointer?.scale, PointerPath.defaultScale)
        XCTAssertEqual(back.pointer?.drawnHeight ?? 0, 0.025 * PointerPath.defaultScale, accuracy: 1e-6)
        let old = try JSONDecoder().decode(TouchSet.self, from: Data(#"{"indicatorRadius":0,"source":"imported","tracks":[]}"#.utf8))
        XCTAssertNil(old.pointer)
        // 2–6 s of the recording, then 8–12 s: the point at 9 s plays at 5 s; the one at 1 s is gone.
        var e = EditList(duration: 12)
        e.segments = [EditSegment(sourceStart: 2, sourceEnd: 6), EditSegment(sourceStart: 8, sourceEnd: 12)]
        let cut = e.remap(set)
        XCTAssertEqual(cut.pointer?.path.points.map(\.t), [1, 5])
        // Taps cleared, the pointer stays.
        XCTAssertEqual(TouchSet.pointerOnly(set.pointer).pointer, set.pointer)
    }

    /// What's scrolled is kept with the pointer, a point a frame, and what was scrolled in a
    /// moment that's cut doesn't jump into the rest.
    func testScrollsAreRecordedAndFollowTheCuts() throws {
        var raw: [(t: Double, x: Float, y: Float)] = []
        for i in 0..<120 { MacWindowRecording.addScroll(&raw, t: 1 + Double(i) / 240, dx: 0, dy: -0.01) }
        MacWindowRecording.addScroll(&raw, t: 4, dx: 0, dy: -0.2)
        MacWindowRecording.addScroll(&raw, t: 9, dx: 0, dy: 0.5)
        XCTAssertLessThan(raw.count, 45, "about a point a frame")
        XCTAssertEqual(raw.last?.y ?? 0, -0.9, accuracy: 1e-4)
        let scroll = TouchTrack(points: raw.map { TouchPoint(t: Float($0.t), x: $0.x, y: $0.y) })
        var set = TouchSet()
        set.pointer = PointerPath(path: TouchTrack(points: [TouchPoint(t: 0, x: 0.5, y: 0.5)]), height: 0.02, scroll: scroll)
        XCTAssertEqual(try JSONDecoder().decode(TouchSet.self, from: JSONEncoder().encode(set)), set)
        // An older project's pointer has none.
        let old = try JSONDecoder().decode(PointerPath.self, from: Data(#"{"path":{"points":[]},"height":0.02,"scale":1.5}"#.utf8))
        XCTAssertNil(old.scroll)
        // Without 3-6 s, the 0.2 scrolled there is gone from the sum.
        var e = EditList(duration: 12)
        e.segments = [EditSegment(sourceStart: 0, sourceEnd: 3), EditSegment(sourceStart: 6, sourceEnd: 12)]
        let cut = try XCTUnwrap(e.remap(set).pointer?.scroll)
        XCTAssertEqual(cut.points.last?.t ?? 0, 6, accuracy: 1e-4)
        XCTAssertEqual(cut.points.last?.y ?? 0, -0.7, accuracy: 1e-4)
    }
}
