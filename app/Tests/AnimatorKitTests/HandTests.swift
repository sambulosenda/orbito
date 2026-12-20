@testable import AnimatorKit
import XCTest

final class HandTests: XCTestCase {
    /// The hand, which one holds and the second hand are kept in the project.
    func testTheHandIsSavedWithTheProject() throws {
        var style = defaultStyle
        style.hand = Hands.Skin.dark.rawValue
        style.handLeft = true
        style.handPointer = false
        let data = try JSONEncoder().encode(style)
        let back = try JSONDecoder().decode(Style.self, from: data)
        XCTAssertEqual(back.hand, 3)
        XCTAssertTrue(back.handLeft)
        XCTAssertFalse(back.handPointer)
    }

    /// A project from before hands opens without one, and nothing is written while there is none.
    func testAnOlderProjectOpensWithoutAHand() throws {
        let style = try JSONDecoder().decode(Style.self, from: Data(#"{"deviceScale": 0.8}"#.utf8))
        XCTAssertEqual(style.hand, 0)
        XCTAssertFalse(style.handLeft)
        XCTAssertTrue(style.handPointer)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(style)) as? [String: Any])
        XCTAssertNil(json["hand"])
        XCTAssertNil(json["handLeft"])
        XCTAssertNil(json["handPointer"])
        // A skin that doesn't exist is the last that does.
        XCTAssertEqual(try JSONDecoder().decode(Style.self, from: Data(#"{"hand": 9}"#.utf8)).hand, 3)
    }

    /// Only a 3D phone is held: not a laptop, a flat frame or the screen alone.
    func testOnlyA3DPhoneIsHeld() throws {
        try XCTSkipUnless(Hands.isAvailable, "the hand's files aren't built (tools/hands)")
        var style = defaultStyle
        style.deviceSize = .pro
        XCTAssertTrue(Hands.holds(style))
        style.deviceSize = .galaxy
        XCTAssertTrue(Hands.holds(style))
        style.deviceSize = .laptop
        XCTAssertFalse(Hands.holds(style))
        style.deviceSize = .pro
        style.flat = true
        XCTAssertFalse(Hands.holds(style))
        style.flat = false
        style.screenOnly = true
        XCTAssertFalse(Hands.holds(style))
    }

    /// The tool draws the hand beside the phone, each skin its own, the left hand on the other
    /// side; and a laptop gets none.
    func testTheToolDrawsTheHand() async throws {
        try XCTSkipUnless(Hands.isAvailable, "the hand's files aren't built (tools/hands)")
        let folder = try scratchFolder(self)
        let clip = folder.appendingPathComponent("clip.mp4")
        try await writeVideo(width: 1206, height: 2622, to: clip)
        func still(_ name: String, _ extra: [String]) throws -> URL {
            let out = folder.appendingPathComponent(name + ".png")
            let run = try runCLI([clip.path, out.path, "--res", "1080p", "--preset", "static", "--still-time", "0.4"] + extra)
            XCTAssertEqual(run.status, 0, run.output)
            return out
        }
        let plain = try still("plain", [])
        let light = try still("light", ["--hand", "light"])
        let dark = try still("dark", ["--hand", "dark"])
        let left = try still("left", ["--hand", "light", "--hand-left"])
        XCTAssertGreaterThan(try difference(plain, light), 0.01, "no hand is drawn")
        XCTAssertGreaterThan(try difference(light, dark), 0.003, "the skins look the same")
        XCTAssertGreaterThan(try difference(light, left), 0.01, "the left hand is the right one")
        let laptop = try still("laptop", ["--device-size", "laptop"])
        let laptopHand = try still("laptop-hand", ["--device-size", "laptop", "--hand", "light"])
        XCTAssertLessThan(try difference(laptop, laptopHand), 0.0005, "a hand holds a laptop")
        let bad = try runCLI([clip.path, folder.appendingPathComponent("o.png").path, "--hand", "green"])
        XCTAssertEqual(bad.status, 2)
    }
}
