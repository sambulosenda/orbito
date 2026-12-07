import XCTest
@testable import AnimatorKit

final class DeviceRowTests: XCTestCase {
    private func row() -> [DeviceTrack] {
        let url = URL(fileURLWithPath: "/tmp/a.mp4")
        var a = DeviceTrack(url: url, duration: 4, start: 0)
        a.posX = 0.3
        var b = DeviceTrack(url: url, duration: 3, start: 4)
        b.lane = a.id
        b.posX = -1
        return [a, b]
    }

    func testARowTakesItsFirstClipsDevice() {
        let t = row()
        let synced = DeviceTrack.syncRows(t, from: [])
        XCTAssertEqual(synced[1].posX, 0.3)
        XCTAssertEqual(synced[1].start, 4, "timing stays the clip's own")
    }

    func testAChangeToAnyClipGoesToTheRow() {
        let old = DeviceTrack.syncRows(row(), from: [])
        var new = old
        new[1].yawDeg = 30
        new[1].hidden = true
        let synced = DeviceTrack.syncRows(new, from: old)
        XCTAssertEqual(synced[0].yawDeg, 30)
        XCTAssertTrue(synced[0].hidden)
    }

    func testClipsOnOtherRowsAreLeftAlone() {
        var t = row()
        var c = DeviceTrack(url: t[0].url, duration: 2, start: 0)
        c.posX = 0.9
        t.append(c)
        XCTAssertEqual(DeviceTrack.syncRows(t, from: [])[2].posX, 0.9)
    }

    func testAFollowingClipKeepsTheRowsMotionClock() {
        let t = row()
        XCTAssertEqual(t[1].rowStart(in: t), 0)
        XCTAssertEqual(t[0].rowStart(in: t), 0)
    }
}
