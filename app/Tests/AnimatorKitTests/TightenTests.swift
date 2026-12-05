import XCTest
@testable import AnimatorKit

final class TightenTests: XCTestCase {
    private func left(_ length: Double, _ cuts: [(from: Double, to: Double)]) -> Double { length - cuts.reduce(0) { $0 + $1.to - $1.from } }

    func testTheWaitsAreShortenedAndEveryTapStays() {
        // Two taps, a long wait, two more: 23 s to fit 15.
        let taps = [3.5, 4.9, 17.9, 20.0]
        let cuts = Tighten.cuts(events: taps, length: 23.3, aim: 15)
        XCTAssertFalse(cuts.isEmpty)
        XCTAssertEqual(left(23.3, cuts), 15, accuracy: 0.3)
        for cut in cuts {
            XCTAssertLessThan(cut.from, cut.to)
            // No tap is cut, nor the 1.2 s after it that shows what it did.
            for tap in taps { XCTAssertFalse(tap > cut.from - 1e-9 && tap + 1.2 < cut.to + 1e-9 && tap >= cut.from, "tap at \(tap) cut") }
            for tap in taps { XCTAssertFalse(cut.from < tap + 1.19 && cut.to > tap - 0.01 && cut.from > tap - 0.01, "what \(tap) did is cut") }
        }
        // In order, apart.
        for (a, b) in zip(cuts, cuts.dropFirst()) { XCTAssertLessThan(a.to, b.from) }
    }

    func testAVideoShortEnoughOrWithNothingInItIsLeftAlone() {
        XCTAssertTrue(Tighten.cuts(events: [2, 5], length: 12, aim: 15).isEmpty)
        XCTAssertTrue(Tighten.cuts(events: [], length: 40, aim: 15).isEmpty)
    }

    func testWaitsAreNeverShortenedBelowWhatShowsATapsResult() {
        // Twenty taps two and a half seconds apart can't fit in 15 s: every wait is left at least 2 s.
        let taps = (0..<20).map { 1.0 + Double($0) * 2.5 }
        let cuts = Tighten.cuts(events: taps, length: 52, aim: 15)
        for (a, b) in zip(taps, taps.dropFirst()) {
            let gone = cuts.filter { $0.from >= a && $0.to <= b }.reduce(0) { $0 + $1.to - $1.from }
            XCTAssertGreaterThanOrEqual(b - a - gone, Tighten.least - 1e-6)
        }
    }
}
