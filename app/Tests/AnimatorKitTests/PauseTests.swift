@testable import AnimatorKit
import XCTest

final class PauseSoundTests: XCTestCase {
    /// 0.1 s windows from the start; true from `from` to `to` seconds.
    private func loud(_ seconds: Double, from: Double, to: Double) -> [Bool] {
        (0..<Int(seconds * 10)).map { Double($0) / 10 >= from - 1e-9 && Double($0) / 10 < to - 1e-9 }
    }

    /// The trap this guards: pauses were found from the picture alone, so a voice-over on a still
    /// screen was cut. Seen on a narrated recording: the opening pause ran into the first word,
    /// and its cut took the start of it ("Open Settings…" came out as "Settings…").
    func testSpeechAtTheEndOfAPauseIsKept() {
        let pauses = IdleDetection.removing(sound: loud(16, from: 1.5, to: 6.3), window: 0.1,
                                            from: [Pause(start: 0.07, end: 9.4)])
        XCTAssertEqual(pauses.count, 2)
        XCTAssertEqual(pauses[0].start, 0.07, accuracy: 1e-9)
        XCTAssertEqual(pauses[0].end, 1.25, accuracy: 1e-9)
        XCTAssertEqual(pauses[1].start, 6.55, accuracy: 1e-9)
    }

    func testSpeechInsideAPauseSplitsIt() {
        let pauses = IdleDetection.removing(sound: loud(10, from: 3, to: 4), window: 0.1,
                                            from: [Pause(start: 0, end: 10)])
        XCTAssertEqual(pauses.count, 2)
        XCTAssertEqual(pauses[0].end, 2.75, accuracy: 1e-9)
        XCTAssertEqual(pauses[1].start, 4.25, accuracy: 1e-9)
        XCTAssertEqual(pauses[1].end, 10, accuracy: 1e-9)
    }

    func testASilentRecordingKeepsItsPauses() {
        let p = [Pause(start: 1, end: 3), Pause(start: 5, end: 8)]
        XCTAssertEqual(IdleDetection.removing(sound: Array(repeating: false, count: 100), window: 0.1, from: p), p)
    }
}

final class SplitBoundaryTests: XCTestCase {
    /// The trap this guards: after a split, the cut is where the segments' lengths add up to,
    /// which rounding can put a hair past the playhead. Speed (or anything acting on "the clip at
    /// the playhead") then went to the clip before the cut instead of the one that starts there.
    func testTheClipAtACutIsTheOneThatStartsThere() {
        var misses: [Double] = []
        for k in 1..<400 {
            var e = EditList(duration: 16.167)
            e.removeSource([Pause(start: 0.0667, end: 1.7667), Pause(start: 9.4, end: 9.5333)])
            let t = Double(k) * 0.03
            guard let before = e.segmentIndex(at: t), e.split(at: t) else { continue }
            if e.segmentIndex(at: t) != before + 1 { misses.append(t) }
        }
        XCTAssertEqual(misses, [])
    }

    /// A fold is kept out of what the first pass cuts: the cut is what's left either side.
    func testCutsLeaveAFoldAlone() {
        let cuts = [Pause(start: 1, end: 12.9), Pause(start: 31, end: 49.6)]
        // One inside a cut splits it; one outside changes nothing; a sliver left over goes.
        XCTAssertEqual(IdleDetection.cuts(cuts, keeping: [Pause(start: 31.9, end: 34.05)]),
                       [Pause(start: 1, end: 12.9), Pause(start: 31, end: 31.9), Pause(start: 34.05, end: 49.6)])
        XCTAssertEqual(IdleDetection.cuts(cuts, keeping: [Pause(start: 13.7, end: 15.8)]), cuts)
        XCTAssertEqual(IdleDetection.cuts([Pause(start: 5, end: 6)], keeping: [Pause(start: 5.05, end: 7)]), [])
    }

    /// A recording's pauses, when PAUSE_FILE names one (a diagnostic).
    func testThePausesOfARecordingNamedInTheEnvironment() async throws {
        guard let path = ProcessInfo.processInfo.environment["PAUSE_FILE"] else { throw XCTSkip("PAUSE_FILE not set") }
        let pauses = try await IdleDetection.find(.single(URL(fileURLWithPath: path)))
        print("PAUSES " + pauses.map { String(format: "%.2f-%.2f", $0.start, $0.end) }.joined(separator: " "))
    }
}
