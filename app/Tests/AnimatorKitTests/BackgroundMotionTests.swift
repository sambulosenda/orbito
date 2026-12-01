@testable import AnimatorKit
import XCTest

final class BackgroundMotionTests: XCTestCase {
    /// Motion, its pace, grain and parallax are kept in the project, by name.
    func testBackgroundMotionIsSavedWithTheProject() throws {
        var style = defaultStyle
        style.bgMotion = .orbs
        style.bgMotionSpeed = 1.5
        style.bgGrain = 0.3
        style.bgParallax = 0.8
        let data = try JSONEncoder().encode(style)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["bgMotion"] as? String, "orbs")
        let back = try JSONDecoder().decode(Style.self, from: data)
        XCTAssertEqual(back.bgMotion, .orbs)
        XCTAssertEqual(back.bgMotionSpeed, 1.5)
        XCTAssertEqual(back.bgGrain, 0.3)
        XCTAssertEqual(back.bgParallax, 0.8)
    }

    /// A project from before the background moved opens as it was: still and flat to the
    /// camera. A flat background chosen since is kept flat (parallax 0 is written).
    func testAnOlderProjectOpensStillAndFlat() throws {
        let style = try JSONDecoder().decode(Style.self, from: Data(#"{"deviceScale": 0.8}"#.utf8))
        XCTAssertEqual(style.bgMotion, .none)
        XCTAssertEqual(style.bgParallax, 0)
        XCTAssertEqual(style.bgGrain, 0)
        var flat = defaultStyle
        flat.bgParallax = 0
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(flat)) as? [String: Any])
        XCTAssertEqual(json["bgParallax"] as? Double, 0)
        XCTAssertNil(json["bgMotion"], "no motion, nothing written")
    }

    /// Nonsense from a file is brought into range.
    func testOutOfRangeValuesAreClamped() throws {
        let style = try JSONDecoder().decode(Style.self, from: Data(#"{"bgMotion": "aurora", "bgMotionSpeed": 40, "bgParallax": -2, "bgGrain": 9}"#.utf8))
        XCTAssertEqual(style.bgMotion, .aurora)
        XCTAssertEqual(style.bgMotionSpeed, 4)
        XCTAssertEqual(style.bgParallax, 0)
        XCTAssertEqual(style.bgGrain, 1)
    }
}

final class AccentTests: XCTestCase {
    /// The accent is the strong colour on screen, however little of it there is; a grey screen has none.
    func testTheAccentIsTheStrongColourOnScreen() throws {
        func frame(_ fill: (Int, Int) -> (UInt8, UInt8, UInt8)) -> CGImage {
            let (w, h) = (100, 200)
            var px = [UInt8](repeating: 255, count: w * h * 4)
            for y in 0..<h { for x in 0..<w { let c = fill(x, y); let i = (y * w + x) * 4; (px[i], px[i + 1], px[i + 2]) = c } }
            let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            return ctx.makeImage()!
        }
        // A dark app with an orange card.
        let orange = accentColor(frame { x, y in (10..<90).contains(x) && (20..<70).contains(y) ? (252, 153, 61) : (18, 18, 20) })
        let o = try XCTUnwrap(orange)
        XCTAssertGreaterThan(o.r, 0.9); XCTAssertGreaterThan(o.g, 0.5); XCTAssertLessThan(o.b, 0.35)
        // A white window with a few small blue dots.
        let dots = accentColor(frame { x, y in (x % 25 < 3 && y % 40 < 3) ? (109, 124, 253) : (245, 245, 247) })
        let d = try XCTUnwrap(dots)
        XCTAssertGreaterThan(d.b, 0.9); XCTAssertLessThan(d.r, 0.6)
        // Greys only.
        XCTAssertNil(accentColor(frame { x, _ in let v = UInt8(40 + x); return (v, v, v) }))
    }
}
