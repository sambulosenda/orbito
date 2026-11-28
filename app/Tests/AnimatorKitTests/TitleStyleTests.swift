import AnimatorBindings
import AnimatorKit
import XCTest

/// The title options from the Matte-style text inspector (italic, spacing, gradient fill, stroke
/// width, shadow). The traps: a project saved before them must open looking the same, and a
/// gradient must actually run top to bottom through the letters.
final class TitleStyleTests: XCTestCase {
    func testATitleSavedBeforeTheNewOptionsOpensWithTheOldLook() throws {
        let old = #"{"text":"Hello","font":"SF Pro","weight":"bold","size":0.075,"shadow":true,"stroke":true}"#
        let t = try JSONDecoder().decode(Title.self, from: Data(old.utf8))
        XCTAssertFalse(t.italic)
        XCTAssertFalse(t.gradient)
        XCTAssertEqual(t.tracking, 0)
        XCTAssertEqual(t.lineHeight, 0.95)
        XCTAssertEqual(t.strokeWidth, 0.14, "the outline was 14% of the font size")
        XCTAssertEqual(t.shadowStrength, 1)
        XCTAssertEqual(t.shadowBlur, 1)
        XCTAssertEqual(t.shadowX, 0)
        XCTAssertEqual(t.shadowY, 0)
        let again = try JSONDecoder().decode(Title.self, from: JSONEncoder().encode(t))
        XCTAssertEqual(again, t, "the new options don't survive saving")
    }

    func testAProjectWithAbsurdTitleNumbersOpensAndRendersWithoutCrashing() throws {
        let bad = #"{"text":"Hi","size":1e30,"shadow":true,"shadowBlur":1e38,"shadowX":-1e38,"lineHeight":1e20,"stroke":true,"strokeWidth":1e9,"tracking":-1e9}"#
        let t = try JSONDecoder().decode(Title.self, from: Data(bad.utf8))
        XCTAssertLessThanOrEqual(t.size, 1)
        XCTAssertLessThanOrEqual(t.shadowBlur, 3)
        XCTAssertGreaterThanOrEqual(t.shadowX, -0.3)
        XCTAssertLessThanOrEqual(t.lineHeight, 1.8)
        XCTAssertLessThanOrEqual(t.strokeWidth, 0.3)
        XCTAssertGreaterThanOrEqual(t.tracking, -0.1)
        // Even set directly, a title too big to draw is left out rather than trapping.
        var huge = Title()
        huge.size = .infinity
        huge.shadowBlur = .greatestFiniteMagnitude
        XCTAssertTrue(TitleRenderer.titleLayers([huge], frame: CGSize(width: 1920, height: 1080), lead: 0).isEmpty)
        _ = TitleRenderer.titleLayers([t], frame: CGSize(width: 1920, height: 1080), lead: 0)
    }

    func testAGradientTitleRunsFromItsTopColourToItsBottomColour() throws {
        var t = Title()
        t.text = "HH"
        t.size = 0.15
        t.shadow = false
        t.gradient = true
        t.color = Rgb(r: 1, g: 0, b: 0)
        t.color2 = Rgb(r: 0, g: 0, b: 1)
        let layer = try XCTUnwrap(TitleRenderer.titleLayers([t], frame: CGSize(width: 1920, height: 1080), lead: 0).last)
        let w = Int(layer.width), h = Int(layer.height)
        let px = [UInt8](layer.rgba)
        // Average colour of the letters' pixels in a band of rows.
        func average(rows: Range<Int>) -> (r: Double, b: Double) {
            var r = 0.0, b = 0.0, n = 0.0
            for y in rows {
                for x in 0..<w {
                    let i = (y * w + x) * 4
                    guard px[i + 3] > 200 else { continue }
                    r += Double(px[i]); b += Double(px[i + 2]); n += 1
                }
            }
            return n > 0 ? (r / n, b / n) : (0, 0)
        }
        // The letters' own rows: from the first to the last row with ink in it.
        let inked = (0..<h).filter { y in (0..<w).contains { px[(y * w + $0) * 4 + 3] > 200 } }
        let top = try XCTUnwrap(inked.first), bottom = try XCTUnwrap(inked.last)
        let third = max(1, (bottom - top) / 3)
        let upper = average(rows: top..<top + third)
        let lower = average(rows: bottom - third..<bottom + 1)
        XCTAssertGreaterThan(upper.r, upper.b, "the top of the letters should be the first colour")
        XCTAssertGreaterThan(lower.b, lower.r, "the bottom of the letters should be the second colour")
    }
}
