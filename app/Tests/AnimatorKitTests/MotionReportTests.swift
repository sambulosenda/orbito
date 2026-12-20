@testable import AnimatorKit
import CoreGraphics
import XCTest

final class MotionReportTests: XCTestCase {
    private let step = 1.0 / 30

    /// The screen as a box centred at x (0...1 of the frame), at time t.
    private func sample(_ t: Double, x: Double, size: Double = 0.3) -> DeviceSample {
        let r = CGRect(x: x - size / 4, y: 0.5 - size / 2, width: size / 2, height: size)
        return DeviceSample(time: t, screen: r, body: r.insetBy(dx: -0.01, dy: -0.01))
    }

    /// x over `seconds`, sampled at 30 a second.
    private func run(_ seconds: Double, _ x: (Double) -> Double) -> [DeviceSample] {
        stride(from: 0.0, through: seconds, by: step).map { sample($0, x: x($0)) }
    }

    private func smooth(_ u: Double) -> Double { let c = min(max(u, 0), 1); return c * c * (3 - 2 * c) }

    func testAnEasedMoveIsOneMoveAndNothingToFix() {
        let samples = run(3) { t in 0.3 + 0.4 * smooth((t - 1) / 1) }
        let r = MotionReport.analyze(samples, aspect: 16.0 / 9, shots: [], step: step)
        XCTAssertEqual(r.moves.count, 1)
        let m = r.moves[0]
        XCTAssertEqual(m.start, 1, accuracy: 0.1)
        XCTAssertEqual(m.end, 2, accuracy: 0.1)
        XCTAssertTrue(m.easesIn && m.easesOut)
        XCTAssertEqual(m.peakAt, 1.5, accuracy: 0.1)
        // 0.4 of the width is 0.71 frame heights at 16:9, fastest at 1.5x the average.
        XCTAssertEqual(m.peakSpeed, 0.4 * 16 / 9 * 1.5, accuracy: 0.05)
        XCTAssertTrue(r.issues.isEmpty, r.issues.map(\.message).joined(separator: "; "))
        XCTAssertEqual(r.holds.count, 2)
    }

    func testAMoveAtFullSpeedFromTheStartAndToTheEndIsFlagged() {
        let samples = run(3) { t in 0.3 + 0.4 * min(max(t - 1, 0), 1) }
        let r = MotionReport.analyze(samples, aspect: 16.0 / 9, shots: [], step: step)
        XCTAssertEqual(r.moves.count, 1)
        let kinds = Set(r.issues.map(\.kind))
        XCTAssertTrue(kinds.contains(.abruptStart))
        XCTAssertTrue(kinds.contains(.abruptStop))
    }

    func testAnEntranceFromOutsideTheFrameIsNotAnAbruptStart() {
        // Rises from below the frame at full speed, then eases to a stop in view.
        let samples = stride(from: 0.0, through: 2, by: step).map { t -> DeviceSample in
            let y = 1.6 - 1.1 * (1 - pow(1 - min(t, 1), 3))
            let r = CGRect(x: 0.4, y: y - 0.15, width: 0.2, height: 0.3)
            return DeviceSample(time: t, screen: r, body: r)
        }
        let r = MotionReport.analyze(samples, aspect: 1, shots: [], step: step)
        XCTAssertEqual(r.moves.count, 1)
        XCTAssertTrue(r.moves[0].fromOffFrame)
        XCTAssertFalse(r.issues.contains { $0.kind == .abruptStart })
    }

    func testAShortRestBetweenMovesIsFlagged() {
        let samples = run(4) { t in
            t < 1.85 ? 0.3 + 0.2 * smooth((t - 1) / 0.85) : 0.5 + 0.2 * smooth((t - 2) / 0.85)
        }
        let r = MotionReport.analyze(samples, aspect: 1, shots: [], step: step)
        XCTAssertEqual(r.moves.count, 2)
        XCTAssertTrue(r.issues.contains { $0.kind == .shortHold }, r.issues.map(\.message).joined(separator: "; "))
    }

    func testACameraMoveThatHardlyChangesThePictureIsHesitant() {
        let shot = CameraShot(kind: .pushIn, start: 0.5, duration: 2)
        let samples = run(3) { t in 0.5 + 0.012 * smooth((t - 0.5) / 2) }
        let r = MotionReport.analyze(samples, aspect: 1, shots: [shot], step: step)
        XCTAssertEqual(r.issues.filter { $0.kind == .hesitant }.map(\.shotIDs), [[shot.id]])
        // A real move over the same span is not.
        let bold = MotionReport.analyze(run(3) { t in 0.3 + 0.3 * smooth((t - 0.5) / 2) }, aspect: 1, shots: [shot], step: step)
        XCTAssertFalse(bold.issues.contains { $0.kind == .hesitant })
    }

    func testACutIsAJumpNotAMove() {
        let samples = run(2) { t in t < 1 ? 0.3 : 0.7 }
        let r = MotionReport.analyze(samples, aspect: 1, shots: [], step: step)
        XCTAssertTrue(r.moves.isEmpty)
        XCTAssertEqual(r.issues.map(\.kind), [.jump])
        XCTAssertEqual(r.issues[0].time, 1, accuracy: step * 1.5)
    }

    func testOverlappingCameraMovesAreFlaggedWithBothIDs() {
        let a = CameraShot(kind: .orbit, start: 1, duration: 2)
        let b = CameraShot(kind: .pushIn, start: 2.5, duration: 2)
        let c = CameraShot(kind: .pushIn, start: 5, duration: 1)
        let r = MotionReport.analyze(run(6) { _ in 0.5 }, aspect: 1, shots: [a, b, c], step: step)
        let overlaps = r.issues.filter { $0.kind == .overlap }
        XCTAssertEqual(overlaps.count, 1)
        XCTAssertEqual(Set(overlaps[0].shotIDs), [a.id, b.id])
    }

    func testAMoveNamesTheShotsUnderWay() {
        let shot = CameraShot(kind: .orbit, start: 0.9, duration: 1.2)
        let samples = run(3) { t in 0.3 + 0.4 * smooth((t - 1) / 1) }
        let r = MotionReport.analyze(samples, aspect: 1, shots: [shot], step: step)
        XCTAssertEqual(r.moves.first?.shotIDs, [shot.id])
    }
}
