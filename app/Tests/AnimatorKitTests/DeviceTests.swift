import AnimatorKit
import XCTest

final class DeviceChoiceTests: XCTestCase {
    func testAnIPhoneRecordingOpensOnItsOwnPhone() {
        // (width, height, the phone it should open on)
        let cases: [(CGFloat, CGFloat, DeviceSize)] = [
            (1206, 2622, .pro), (1179, 2556, .pro), (1170, 2532, .pro), (1080, 2340, .pro),
            (1320, 2868, .proMax), (1290, 2796, .proMax), (1284, 2778, .proMax),
            (2622, 1206, .pro), (2868, 1320, .proMax), // on their sides
        ]
        for (w, h, expected) in cases {
            XCTAssertEqual(DeviceSize.matching(pixels: CGSize(width: w, height: h)), expected, "\(Int(w))×\(Int(h))")
        }
    }

    func testAnAndroidRecordingOpensOnTheAndroidPhone() {
        for (w, h) in [(1080, 2400), (1440, 3120), (1280, 2856), (1344, 2992), (720, 1600), (2400, 1080)] {
            XCTAssertEqual(DeviceSize.matching(pixels: CGSize(width: w, height: h)), .android, "\(w)×\(h)")
        }
    }

    func testAnythingElseGoesByItsLongSide() {
        // A scaled-down recording, a 16:9 video at an Android width, a tablet, nothing at all.
        XCTAssertEqual(DeviceSize.matching(pixels: CGSize(width: 886, height: 1920)), .pro)
        XCTAssertEqual(DeviceSize.matching(pixels: CGSize(width: 1080, height: 1920)), .pro)
        XCTAssertEqual(DeviceSize.matching(pixels: CGSize(width: 1668, height: 2420)), .pro)
        XCTAssertEqual(DeviceSize.matching(pixels: CGSize(width: 2064, height: 2752)), .proMax)
        XCTAssertEqual(DeviceSize.matching(pixels: .zero), .pro)
    }
}

final class DeviceModelsTests: XCTestCase {
    func testModelFilesAreGroupedIntoFamiliesByName() throws {
        let folder = try scratchFolder(self)
        for name in ["pixel-black.glb", "pixel-white.glb", "Tablet.glb", "my-phone-red.GLB", "notes.txt", "pixel-black.usdz"] {
            try Data().write(to: folder.appendingPathComponent(name))
        }
        let families = DeviceModels.families(in: folder)
        XCTAssertEqual(families.map(\.id), ["Tablet", "my-phone", "pixel"])
        let pixel = try XCTUnwrap(families.last)
        XCTAssertEqual(pixel.colors.map(\.id), ["black", "white"])
        XCTAssertEqual(pixel.colors.map(\.name), ["Black", "White"])
        // The id given to the renderer is the file's name without its extension.
        XCTAssertEqual(DeviceModels.id(family: "pixel", color: "black"), "pixel-black")
        XCTAssertEqual(DeviceModels.id(family: "Tablet", color: families[0].colors[0].id), "Tablet")
        XCTAssertEqual(DeviceModels.id(family: "my-phone", color: "red"), "my-phone-red")
    }

    func testAnEmptyOrMissingFolderHasNoModels() throws {
        let folder = try scratchFolder(self)
        XCTAssertTrue(DeviceModels.families(in: folder).isEmpty)
        XCTAssertTrue(DeviceModels.families(in: folder.appendingPathComponent("nowhere")).isEmpty)
    }
}

final class StyleCodingTests: XCTestCase {
    func testDeviceChoicesSurviveSavingAndOpening() throws {
        var style = defaultStyle
        style.deviceColor = .orange
        style.deviceSize = .android
        style.deviceLogo = false
        let back = try JSONDecoder().decode(Style.self, from: JSONEncoder().encode(style))
        XCTAssertEqual(back.deviceColor, .orange)
        XCTAssertEqual(back.deviceSize, .android)
        XCTAssertFalse(back.deviceLogo)
    }

    func testAProjectSavedBeforeTheseChoicesOpensWithTheDefaults() throws {
        // What an older project holds: none of the three keys.
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(defaultStyle)) as? [String: Any])
        for key in ["deviceColor", "deviceSize", "deviceLogo"] { XCTAssertNil(json[key], "\(key) is written even at its default") }
        json["shadowOpacity"] = 0.5
        let style = try JSONDecoder().decode(Style.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(style.deviceColor, .silver)
        XCTAssertEqual(style.deviceSize, .pro)
        XCTAssertTrue(style.deviceLogo)
        XCTAssertEqual(style.shadowOpacity, 0.5)
    }

    func testARadiusSavedWhenItWasASettingOpensAsTheStandardDevice() throws {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(defaultStyle)) as? [String: Any])
        json["cornerRadius"] = 0.9
        let style = try JSONDecoder().decode(Style.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(style.cornerRadius, defaultStyle.cornerRadius)
    }

    func testEveryDeviceChoiceHasANameToSaveUnder() {
        XCTAssertEqual(Set(DeviceSize.names.map(\.0)), ["pro", "pro-max", "android", "laptop"])
        XCTAssertEqual(Set(DeviceColor.names.map(\.0)), ["silver", "black", "glacier", "burgundy", "blue", "orange"])
        for (name, value) in DeviceSize.names { XCTAssertEqual(DeviceSize.named(name), value) }
    }

    /// A whole display plays on a laptop; a window (at a size no display has) floats as itself.
    func testAWholeScreenIsToldFromAWindow() {
        for (w, h) in [(1440, 900), (2880, 1800), (3024, 1964), (3456, 2234), (1920, 1080), (2560, 1600), (1470, 956)] {
            XCTAssertTrue(DeviceSize.isWholeScreen(pixels: CGSize(width: w, height: h)), "\(w)x\(h) is a display")
        }
        for (w, h) in [(800, 532), (1200, 700), (1300, 800), (1206, 2622)] {
            XCTAssertFalse(DeviceSize.isWholeScreen(pixels: CGSize(width: w, height: h)), "\(w)x\(h) is a window")
        }
    }
}
