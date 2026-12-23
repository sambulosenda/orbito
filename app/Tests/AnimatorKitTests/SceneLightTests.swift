@testable import AnimatorKit
import XCTest

final class SceneLightTests: XCTestCase {
    private func saved(_ s: Style) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as? [String: Any])
    }

    func testAStyleWithoutLightsIsSavedAsItWas() throws {
        let file = try saved(defaultStyle)
        for key in ["lights", "roomLight", "realShadows"] { XCTAssertNil(file[key], key) }
        let back = try JSONDecoder().decode(Style.self, from: JSONEncoder().encode(defaultStyle))
        XCTAssertEqual(back.lights, [])
        XCTAssertEqual(back.roomLight, 1)
        XCTAssertFalse(back.realShadows)
    }

    func testEverySetupComesBackFromAFile() throws {
        for setup in LightSetup.allCases {
            var s = defaultStyle
            setup.put(on: &s)
            s.realShadows = true
            let back = try JSONDecoder().decode(Style.self, from: JSONEncoder().encode(s))
            XCTAssertEqual(back.lights, s.lights, setup.rawValue)
            XCTAssertEqual(back.roomLight, s.roomLight)
            XCTAssertTrue(back.realShadows)
            XCTAssertEqual(LightSetup(of: back), setup)
        }
    }

    func testAFileCannotAskForMoreThanTheLightsThereAre() throws {
        var file = try saved(defaultStyle)
        file["lights"] = Array(repeating: ["yaw": 900, "intensity": -4, "pattern": "disco"], count: 9)
        let s = try JSONDecoder().decode(Style.self, from: JSONSerialization.data(withJSONObject: file))
        XCTAssertEqual(s.lights.count, SceneLight.most)
        XCTAssertEqual(s.lights[0].yawDeg, 180)
        XCTAssertEqual(s.lights[0].intensity, 0)
        XCTAssertEqual(s.lights[0].pattern, .none)
    }

    func testAnAgentsLights() throws {
        var look = LightLook(defaultStyle), s = defaultStyle
        try look.apply(["light_setup": "palm"])
        try look.apply(["lights": [["yaw": 60, "color": "#FF0000", "pattern": "water"]], "room_light": 0.2, "real_shadows": true])
        look.put(on: &s)
        XCTAssertEqual(s.lights.count, 1)
        XCTAssertEqual(s.lights[0].yawDeg, 60)
        XCTAssertEqual(s.lights[0].pattern, .water)
        XCTAssertEqual(s.roomLight, 0.2, accuracy: 0.001)
        XCTAssertTrue(s.realShadows)
        XCTAssertThrowsError(try look.apply(["light_setup": "disco"]))
        XCTAssertThrowsError(try look.apply(["lights": [["brightness": 2]]]))
        XCTAssertThrowsError(try look.apply(["lights": Array(repeating: ["yaw": 1], count: 6)]))
        try look.apply(["light_setup": "none"])
        look.put(on: &s)
        XCTAssertEqual(s.lights, [])
        XCTAssertEqual(s.roomLight, 1)
    }
}
