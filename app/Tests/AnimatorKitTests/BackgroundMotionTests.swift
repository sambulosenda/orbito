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
