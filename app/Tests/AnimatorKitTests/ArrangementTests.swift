import AnimatorKit
import XCTest

/// Groups of devices as the layouts stand them: every screen in view, in the frame, at sizes that
/// go together.
final class ArrangementTests: XCTestCase {
    private let kinds: [DeviceSize] = [.pro, .proMax, .galaxy, .laptopOled, .laptop16, .monitor, .imac, .duo, .watch]
    private let frames: [Float] = [16.0 / 9, 21.0 / 9, 4.0 / 3, 1, 4.0 / 5, 9.0 / 16]

    /// Every pair of devices, and some threes, with tablets among them.
    private var groups: [[DeviceFootprint]] {
        let all = kinds.map { DeviceFootprint(size: $0) } + [DeviceFootprint(size: .pro, aspect: 0.75), DeviceFootprint(size: .pro, aspect: 1.33)]
        let pairs = all.flatMap { a in all.map { [a, $0] } }
        return pairs + pairs.map { $0 + [DeviceFootprint(size: .pro)] }
    }

    private func layouts(_ a: DeviceArranger) -> [(String, [DeviceSpot])] {
        [("row", a.row(turn: 0)), ("angled", a.row(turn: 18)), ("hero", a.hero()), ("fan", a.fan())]
    }

    func testNoScreenIsCoveredAndTheGroupIsInTheFrame() {
        for devices in groups {
            for frame in frames {
                let a = DeviceArranger(devices: devices, frame: frame, fill: 0.9)
                for (name, spots) in layouts(a) {
                    let what = "\(name) \(frame) \(devices.map { "\($0.mm)x\($0.width)" })"
                    XCTAssertTrue(spots.allSatisfy { ($0.x + $0.y + $0.z + $0.scale).isFinite && $0.scale > 0 }, what)
                    for i in spots.indices {
                        let all = a.box(i, spots[i])
                        XCTAssertGreaterThan(all.left, -0.92, what); XCTAssertLessThan(all.right, 0.92, what)
                        XCTAssertGreaterThan(all.bottom, -0.92, what); XCTAssertLessThan(all.top, 0.92, what)
                        let screen = a.box(i, spots[i], screen: true)
                        for j in spots.indices where j != i && spots[j].z > spots[i].z {
                            let front = a.box(j, spots[j])
                            let across = min(screen.right, front.right) - max(screen.left, front.left)
                            let up = min(screen.top, front.top) - max(screen.bottom, front.bottom)
                            // (Leaning phones in a fan just touch.)
                            XCTAssertFalse(across > 0.03 && up > 0.03, "\(what): \(j) covers \(i) by \(across)")
                        }
                    }
                }
            }
        }
    }

    func testDevicesKeepTheirRealOrderOfSize() {
        let a = DeviceArranger(devices: [DeviceFootprint(size: .laptopOled), DeviceFootprint(size: .pro)], frame: 16.0 / 9, fill: 0.9)
        for (name, spots) in layouts(a) {
            XCTAssertEqual(spots[1].scale / spots[0].scale, 0.77, accuracy: 0.02, name)
        }
        // On one ground, for those that stand straight.
        let row = a.row(turn: 0)
        XCTAssertEqual(row[0].y + 0.602 * row[0].scale, row[1].y + 0.5 * row[1].scale, accuracy: 1e-3)
    }

    func testDevicesStandOnOneGroundAtSizesTheEngineDraws() {
        // The engine draws nothing under 0.2: a watch by two displays is that, and stands with them.
        let row = DeviceArranger(devices: [.monitor, .monitor, .watch].map { DeviceFootprint(size: $0) }, frame: 16.0 / 9, fill: 0.9)
        let phones = DeviceArranger(devices: [.pro, .pro].map { DeviceFootprint(size: $0) }, frame: 16.0 / 9, fill: 0.9)
        for (a, spots) in [(row, row.row(turn: 0)), (phones, phones.hero())] {
            let feet = zip(a.devices, spots).map { $1.y - $0.bottom * $1.scale }
            XCTAssertGreaterThanOrEqual(spots.map(\.scale).min()!, 0.2)
            for foot in feet { XCTAssertEqual(foot, feet[0], accuracy: 1e-3) }
        }
    }

    func testADeskKeepsItsFirstDeviceInPlaceAndShowsThemAll() {
        for devices in groups {
            for frame in frames {
                let a = DeviceArranger(devices: devices, frame: frame, fill: 0.9)
                let desk = a.desk()
                XCTAssertEqual(desk.spots[0].y, 0); XCTAssertEqual(desk.spots[0].z, 0); XCTAssertEqual(desk.spots[0].scale, 1)
                XCTAssertTrue((0.3...0.72).contains(desk.fill))
                let seen = DeviceArranger(devices: devices, frame: frame, fill: desk.fill)
                // (A tall frame can't hold a wide pair at the smallest size there is.)
                guard desk.fill > 0.3 else { continue }
                for i in desk.spots.indices {
                    let box = seen.box(i, desk.spots[i])
                    XCTAssertGreaterThan(box.left, -0.95); XCTAssertLessThan(box.right, 0.95)
                    if i > 0 { XCTAssertGreaterThan(box.left, seen.box(i - 1, desk.spots[i - 1]).right, "\(frame) \(devices)") }
                }
            }
        }
    }
}
