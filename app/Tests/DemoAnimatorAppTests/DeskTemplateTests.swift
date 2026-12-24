import AnimatorKit
@testable import DemoAnimatorApp
import XCTest

@MainActor
final class DeskTemplateTests: XCTestCase {
    func testCutsCoverTheTrimmedOutputAndPreserveDeviceMoves() {
        var device = CameraShot(kind: .keyframes, start: 0.2)
        device.target = .device
        let original = [device, CameraShot(kind: .orbit, start: 1)]
        let desks = Template.all.filter { $0.choreography != nil }
        XCTAssertEqual(desks.count, 7)
        for template in desks {
            for length in [0.3, 1.8, 2.5, 4.5, 5.5, 10] {
                let shots = template.shots(from: original, length: length, pair: DeskPair())
                XCTAssertEqual(shots.filter(\.isDevice), [device])
                let camera = shots.filter { !$0.isDevice }
                if length < 2.5 { XCTAssertEqual(camera.count, 1) }
                var end = 0.0
                for shot in camera {
                    XCTAssertEqual(shot.start, end, accuracy: 1e-6, template.name)
                    XCTAssertGreaterThan(shot.duration, 0)
                    XCTAssertEqual(shot.keys.first?.at, 0)
                    XCTAssertEqual(shot.keys.last?.at, 1)
                    end += shot.duration
                }
                XCTAssertEqual(end, length, accuracy: 1e-6, template.name)
            }
        }
    }

    func testDeskMovesSettleAndKeepTheKeyboardInWideShots() throws {
        for template in Template.all where template.choreography != nil {
            let shots = template.shots(from: [], length: 8, pair: DeskPair())
            let final = try XCTUnwrap(shots.last)
            let end = try XCTUnwrap(final.keys.last)
            let settled = try XCTUnwrap(final.keys.dropLast().last)
            XCTAssertLessThan(settled.at, 1)
            XCTAssertEqual(end.zoom, settled.zoom)
            XCTAssertEqual(end.yaw, settled.yaw)
            XCTAssertNotEqual(end.id, settled.id)
            for key in shots.flatMap(\.keys) where key.pitch >= 13 {
                XCTAssertLessThanOrEqual(key.zoom, 1.011)
                XCTAssertGreaterThan(key.panY, 0.08)
            }
            for shot in template.shots(from: [], length: 3, pair: DeskPair()) {
                let x = shot.keys.map(\.panX)
                XCTAssertLessThan((x.max() ?? 0) - (x.min() ?? 0), 0.2)
            }
        }
    }

    func testEcosystemOnlyCutsToThePhoneWhenPresent() throws {
        let desk = try XCTUnwrap(Template.all.first { $0.choreography == .ecosystemDesk })
        let solo = desk.shots(from: [], length: 8).flatMap(\.keys)
        XCTAssertTrue(solo.allSatisfy { abs($0.panX) < 0.2 })
        let pair = desk.shots(from: [], length: 8, pair: DeskPair()).flatMap(\.keys)
        let phone = try XCTUnwrap(pair.first { $0.panX > 0.7 })
        XCTAssertEqual(phone.panX, 0.8, accuracy: 0.05)
        XCTAssertLessThan(phone.focus, 0)
        // A second device gets its cut on every desk, not that one alone.
        for template in Template.all where template.choreography != nil {
            XCTAssertTrue(template.shots(from: [], length: 8, pair: DeskPair()).flatMap(\.keys).contains { $0.panX > 0.7 }, template.name)
        }
    }

    func testAPhoneByItselfStaysWholeInItsCloseUps() {
        for template in Template.all where template.choreography != nil {
            for length in [2.0, 4, 8, 20] {
                let keys = template.shots(from: [], length: length, tall: true).flatMap(\.keys)
                XCTAssertFalse(keys.isEmpty, template.name)
                for key in keys {
                    XCTAssertLessThanOrEqual(key.zoom, 1.27, "\(template.name) at \(length) s")
                    if key.zoom > 1.08 { XCTAssertEqual(key.panY, 0, accuracy: 0.03, template.name) }
                }
            }
        }
    }
}
