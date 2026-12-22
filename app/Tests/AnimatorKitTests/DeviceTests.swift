@testable import AnimatorKit
import AVFoundation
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

    func testIPhone17AndAirComeInTheirOwnFinishes() {
        // The Air's own screen size opens on it, on its side too; the 17 shares the Pro's.
        XCTAssertEqual(DeviceSize.matching(pixels: CGSize(width: 1260, height: 2736)), .air)
        XCTAssertEqual(DeviceSize.matching(pixels: CGSize(width: 2736, height: 1260)), .air)
        XCTAssertEqual(DeviceSize.matching(pixels: CGSize(width: 1206, height: 2622)), .pro)
        XCTAssertEqual(DeviceSize.iphone17.fitting(.sage), .sage)
        XCTAssertEqual(DeviceSize.iphone17.fitting(.silver), .white)
        XCTAssertEqual(DeviceSize.iphone17.fitting(.burgundy), .lavender)
        XCTAssertEqual(DeviceSize.iphone17.fitting(.glacier), .mistBlue)
        XCTAssertEqual(DeviceSize.air.fitting(.black), .spaceBlack)
        XCTAssertEqual(DeviceSize.air.fitting(.silver), .cloudWhite)
        XCTAssertEqual(DeviceSize.air.fitting(.orange), .lightGold)
        XCTAssertEqual(DeviceSize.pro.fitting(.lavender), .silver)
        XCTAssertEqual(DeviceSize.pro.fitting(.spaceBlack), .black)
        XCTAssertEqual(DeviceSize.pro.fitting(.skyBlue), .glacier)
        // Each phone's own finishes fit it unchanged.
        for size in [DeviceSize.iphone17, .air] { for c in size.colors { XCTAssertEqual(size.fitting(c), c) } }
    }

    func testAnAndroidRecordingOpensOnItsOwnPhone() {
        // (width, height, the phone): each phone's screen at full and at its lower resolution,
        // on its side too; any other Android screen on Pixel 10 Pro.
        let cases: [(CGFloat, CGFloat, DeviceSize)] = [
            (1280, 2856, .android), (960, 2142, .android), (2856, 1280, .android),
            (1344, 2992, .pixelXl), (1008, 2244, .pixelXl), (2992, 1344, .pixelXl),
            (1440, 3120, .galaxy), (3120, 1440, .galaxy),
            (1080, 2400, .android), (720, 1600, .android), (2400, 1080, .android),
        ]
        for (w, h, expected) in cases {
            XCTAssertEqual(DeviceSize.matching(pixels: CGSize(width: w, height: h)), expected, "\(Int(w))×\(Int(h))")
        }
        // Each phone comes in its own finishes; a finish it hasn't is swapped for its first.
        XCTAssertEqual(DeviceSize.galaxy.fitting(.obsidian), .black)
        XCTAssertEqual(DeviceSize.android.fitting(.jade), .jade)
        XCTAssertEqual(DeviceSize.android.fitting(.silver), .porcelain, "an older project's silver Android phone")
        XCTAssertEqual(DeviceSize.android.fitting(.black), .obsidian)
        XCTAssertEqual(DeviceSize.pro.fitting(.cobaltViolet), .blue)
        XCTAssertEqual(DeviceSize.pro.fitting(.orange), .orange)
    }

    func testAnIPhoneDuoRecordingOpensOnIPhoneDuo() {
        // Inner 7.6" display (portrait & landscape) and Outer 5.4" cover display.
        // (2007×2853 is the inner screen; the Simulator records it as 2006×2852.)
        for (w, h) in [(2007, 2853), (2852, 2006), (1878, 2670), (2670, 1878), (1398, 2034), (2034, 1398)] {
            XCTAssertEqual(DeviceSize.matching(pixels: CGSize(width: w, height: h)), .duo, "\(w)×\(h)")
            XCTAssertTrue(DeviceSize.isDuo(pixels: CGSize(width: w, height: h)))
            XCTAssertFalse(DeviceSize.isComputerScreen(pixels: CGSize(width: w, height: h)))
        }
        XCTAssertTrue(DeviceSize.isDuoInner(pixels: CGSize(width: 2670, height: 1878)))
        XCTAssertTrue(DeviceSize.isDuoOuter(pixels: CGSize(width: 1398, height: 2034)))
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

    func testWatchBandSurvivesProjectsAndTrackCopiesIndependentlyOfCase() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        var style = defaultStyle
        style.deviceSize = .watchUltra4
        style.deviceColor = .blackTitanium
        let original = try encoder.encode(style)
        XCTAssertFalse(String(decoding: original, as: UTF8.self).contains("watchBand"))
        XCTAssertEqual(try decoder.decode(Style.self, from: original).watchBand, .automatic)
        var track = DeviceTrack(url: URL(fileURLWithPath: "/test.png"))
        track.deviceSize = .watchUltra4
        XCTAssertNil(try decoder.decode(DeviceTrack.self, from: encoder.encode(track)).watchBand)
        for (name, band) in WatchBand.names {
            XCTAssertEqual(WatchBand.named(name), band)
            style.watchBand = band
            let saved = try decoder.decode(Style.self, from: encoder.encode(style))
            XCTAssertEqual(saved.watchBand, band)
            XCTAssertEqual(saved.deviceColor, .blackTitanium)
            track.watchBand = band
            var copy = DeviceTrack(url: track.url)
            copy.takeDevice(of: try decoder.decode(DeviceTrack.self, from: encoder.encode(track)))
            XCTAssertEqual(copy.watchBand, band)
        }
    }

    func testUltraGenerationsSurviveSavingAndOpening() throws {
        for watch in [DeviceSize.watchUltra, .watchUltra4] {
            var style = defaultStyle
            style.deviceSize = watch
            style.deviceColor = .blackTitanium
            let back = try JSONDecoder().decode(Style.self, from: JSONEncoder().encode(style))
            XCTAssertEqual(back.deviceSize, watch)
            XCTAssertEqual(back.deviceColor, .blackTitanium)
        }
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

    /// A watch's screen (every size watches record at) plays on a watch; nothing a phone, a
    /// tablet or a small window records at does.
    func testAWatchRecordingPlaysOnAWatch() {
        for (w, h) in [(272, 340), (312, 390), (324, 394), (352, 430), (368, 448), (374, 446), (396, 484), (416, 496)] {
            XCTAssertEqual(DeviceSize.matching(pixels: CGSize(width: w, height: h)), .watch, "\(w)×\(h)")
        }
        XCTAssertEqual(DeviceSize.matching(pixels: CGSize(width: 410, height: 502)), .watchUltra)
        XCTAssertEqual(DeviceSize.matching(pixels: CGSize(width: 422, height: 514)), .watchUltra4)
        for (w, h) in [(496, 416), (1668, 2420), (2064, 2752), (886, 1920), (400, 400), (832, 992)] {
            XCTAssertFalse([.watch, .watchUltra, .watchUltra4].contains(DeviceSize.matching(pixels: CGSize(width: w, height: h))), "\(w)×\(h)")
        }
    }

    func testA16InchMacBookProsRecordingPlaysOnThe16Inch() {
        // (The OLED model, Apple's newest.)
        XCTAssertEqual(DeviceSize.laptop(pixels: CGSize(width: 3456, height: 2234)), .laptop16Oled)
        XCTAssertEqual(DeviceSize.laptop(pixels: CGSize(width: 1728, height: 1117)), .laptop16Oled)
        XCTAssertEqual(DeviceSize.laptop(pixels: CGSize(width: 3024, height: 1964)), .laptopOled)
        XCTAssertEqual(DeviceSize.laptop(pixels: CGSize(width: 1920, height: 1080)), .laptopOled)
        XCTAssertTrue(DeviceSize.laptopOled.isLaptop && DeviceSize.laptop16Oled.isLaptop)
        XCTAssertEqual(DeviceSize.named("laptop-oled"), .laptopOled)
        XCTAssertEqual(DeviceSize.named("laptop"), .laptop, "a saved project's laptop keeps its notch")
        XCTAssertTrue(DeviceSize.laptop16.isLaptop)
        XCTAssertEqual(DeviceSize.laptop16.fitting(.white), .silver)
        XCTAssertEqual(DeviceSize.laptop16.fitting(.black), .spaceBlack)
        XCTAssertEqual(DeviceSize.laptopOled.colors, [.silver, .spaceBlack])
    }

    func testOfficialFinishesAndLegacyFallbacks() {
        XCTAssertEqual(DeviceSize.duo.colors, [.nightSky, .starWhite])
        XCTAssertEqual(DeviceSize.duo.fitting(.black), .nightSky)
        XCTAssertEqual(DeviceSize.duo.fitting(.silver), .starWhite)

        XCTAssertEqual(DeviceSize.galaxy.colors, [.black, .white, .skyBlue, .cobaltViolet, .silverShadow, .pinkGold])
        XCTAssertEqual(DeviceSize.galaxy.fitting(.glacier), .skyBlue)
        XCTAssertEqual(DeviceSize.galaxy.fitting(.burgundy), .pinkGold)

        XCTAssertEqual(DeviceSize.monitor.colors, [.silver])
        XCTAssertEqual(DeviceSize.monitorXdr.colors, [.silver])
        XCTAssertEqual(DeviceSize.monitorXdr.fitting(.black), .silver)

        XCTAssertEqual(DeviceSize.watch.colors, [.jetBlack, .silver, .spaceGray, .roseGold])
        XCTAssertEqual(DeviceSize.watch.fitting(.black), .jetBlack)
        XCTAssertEqual(DeviceSize.watch.fitting(.burgundy), .roseGold)

        XCTAssertEqual(DeviceSize.watchUltra.colors, [.naturalTitanium, .blackTitanium])
        XCTAssertEqual(DeviceSize.watchUltra.fitting(.silver), .naturalTitanium)
        XCTAssertEqual(DeviceSize.watchUltra.fitting(.black), .blackTitanium)

        XCTAssertEqual(DeviceSize.watchUltra4.colors, [.naturalTitanium, .blackTitanium])
        XCTAssertEqual(DeviceSize.watchUltra4.fitting(.silver), .naturalTitanium)
        XCTAssertEqual(DeviceSize.watchUltra4.fitting(.black), .blackTitanium)

        // Every finish a device advertises fits itself unchanged.
        for size in DeviceSize.names.map(\.1) {
            for color in size.colors {
                XCTAssertEqual(size.fitting(color), color, "\(size) \(color)")
            }
        }
    }

    func testEveryDeviceChoiceHasANameToSaveUnder() {
        XCTAssertEqual(Set(DeviceSize.names.map(\.0)), ["pro", "pro-max", "iphone-17", "air", "android", "pixel-xl", "galaxy", "laptop", "laptop-16", "laptop-oled", "laptop-16-oled", "duo", "watch", "watch-ultra", "watch-ultra-4", "monitor", "monitor-xdr", "imac"])
        XCTAssertEqual(Set(Stage.names.map(\.0)), ["none", "concrete", "walnut", "oak", "obsidian", "loft", "midnight"])
        XCTAssertEqual(Set(Stage.allCases), Set(Stage.names.map(\.1)))
        for (name, value) in Stage.names { XCTAssertEqual(Stage.named(name), value) }
        XCTAssertEqual(Set(DeviceColor.names.map(\.0)), ["silver", "black", "glacier", "burgundy", "blue", "orange",
                                                         "obsidian", "porcelain", "moonstone", "jade", "cobalt-violet", "silver-shadow", "white", "pink-gold",
                                                         "lavender", "sage", "mist-blue", "sky-blue", "light-gold", "cloud-white", "space-black",
                                                         "green", "pink", "yellow", "purple",
                                                         "night-sky", "star-white",
                                                         "jet-black", "space-gray", "rose-gold",
                                                         "natural-titanium", "black-titanium"])
        // Every finish a phone comes in can be saved.
        for size in DeviceSize.names.map(\.1) { for color in size.colors { XCTAssertNotNil(DeviceColor.names.first { $0.1 == color }) } }
        XCTAssertEqual(Set(DuoPose.names.map(\.0)), ["open", "book", "closed", "tabletop", "tent", "open-portrait", "handheld"])
        XCTAssertEqual(Set(DuoPose.allCases), Set(DuoPose.names.map(\.1)))
        for (name, value) in DeviceSize.names { XCTAssertEqual(DeviceSize.named(name), value) }
        for (name, value) in DuoPose.names { XCTAssertEqual(DuoPose.named(name), value) }
    }

    func testDuoStyleAndFoldMarkersSurviveCoding() throws {
        var style = defaultStyle
        style.deviceSize = .duo
        style.duoPose = .tabletop
        style.duoFoldDeg = 108
        let back = try JSONDecoder().decode(Style.self, from: JSONEncoder().encode(style))
        XCTAssertEqual(back.deviceSize, .duo)
        XCTAssertEqual(back.duoPose, .tabletop)
        XCTAssertEqual(back.duoFoldDeg, 108, accuracy: 0.01)
        let fold = DeviceFold(at: 2.5, pose: .open, foldDeg: 180, duration: 0.8)
        let backFold = try JSONDecoder().decode(DeviceFold.self, from: JSONEncoder().encode(fold))
        XCTAssertEqual(backFold, fold)
        XCTAssertEqual(backFold.marker(trimStart: 0.5).at, 2.0, accuracy: 1e-6)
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

/// Recording a foldable's Simulator, which has two screens.
final class DuoSimulatorTests: XCTestCase {
    func testTheLitScreenOfAFoldableIsTheOneRecorded() throws {
        func displays(coverLit: Bool) -> Data {
            Data("""
            {"result":{"displays":[
              {"displayId":1,"nativeSize":[1398,2034],"backlightState":"\(coverLit ? "activeOn" : "off")","active":\(coverLit),"type":{"integrated":{}}},
              {"displayId":3,"nativeSize":[2007,2853],"backlightState":"\(coverLit ? "off" : "activeOn")","active":\(!coverLit),"type":{"integrated":{}}},
              {"displayId":7,"nativeSize":[7680,4320],"backlightState":"activeOn","active":true,"type":{"external":{}}}
            ]}}
            """.utf8)
        }
        let closed = try XCTUnwrap(SimulatorRecording.duoScreen(listedIn: displays(coverLit: true)))
        XCTAssertEqual(closed.id, "1")
        XCTAssertFalse(closed.inner)
        let open = try XCTUnwrap(SimulatorRecording.duoScreen(listedIn: displays(coverLit: false)))
        XCTAssertEqual(open.id, "3")
        XCTAssertTrue(open.inner)
        XCTAssertNil(SimulatorRecording.duoScreen(listedIn: Data("{}".utf8)))
        // Both screens, whichever is lit, to record the one a pose is about to light.
        for coverLit in [true, false] {
            let both = try XCTUnwrap(SimulatorRecording.duoScreens(listedIn: displays(coverLit: coverLit)))
            XCTAssertEqual(both.cover, "1")
            XCTAssertEqual(both.inner, "3")
        }
        XCTAssertNil(SimulatorRecording.duoScreens(listedIn: Data("{}".utf8)))
        // A fold has been made once one screen alone is lit: part-way through, both are.
        XCTAssertEqual(SimulatorRecording.onlyLit(listedIn: displays(coverLit: true)), false)
        XCTAssertEqual(SimulatorRecording.onlyLit(listedIn: displays(coverLit: false)), true)
        let midFold = Data(String(decoding: displays(coverLit: true), as: UTF8.self).replacingOccurrences(of: "\"off\"", with: "\"activeOn\"").utf8)
        XCTAssertNil(SimulatorRecording.onlyLit(listedIn: midFold))
    }

    /// A take of a booted foldable Simulator that Bezelcut folds itself, when DUO_SIM names one
    /// and ORBITO_DUO_POSE the built duo-pose (a diagnostic): DUO_POSES ("open,closed,book")
    /// are asked for two seconds apart.
    func testAFoldableSimulatorIsFoldedWhileRecorded() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let id = env["DUO_SIM"], env["ORBITO_DUO_POSE"] != nil, let names = env["DUO_POSES"] else { throw XCTSkip("DUO_SIM, ORBITO_DUO_POSE or DUO_POSES not set") }
        let url = URL(fileURLWithPath: env["DUO_OUT"] ?? FileManager.default.temporaryDirectory.appendingPathComponent("duo-\(UUID().uuidString).mov").path)
        let recording = try await SimulatorRecording.start(SimulatorDevice(id: id, name: "iPhone Duo"), to: url)
        for name in names.split(separator: ",") {
            try await Task.sleep(for: .seconds(2))
            recording.triggerDuoPose(try XCTUnwrap(DuoPose.named(String(name))))
        }
        try await Task.sleep(for: .seconds(3))
        let made = try await recording.stop()
        let folds = recording.recordedFolds
        print("DUO folds \(folds.map { fold in "\(String(format: "%.2f", fold.at)):\(DuoPose.names.first { $0.1 == fold.pose }?.0 ?? "?")\(fold.turned == true ? ":turned" : "")" }.joined(separator: ",")) outer \(recording.outerURL?.path ?? "none")")
        print("DUO \(made.path) \(try await MediaInput.load(made).pixelSize())")
        // Each pose asked for is a fold, in order, and no others.
        XCTAssertEqual(folds.filter { $0.at > 0 }.map(\.pose), try names.split(separator: ",").map { try XCTUnwrap(DuoPose.named(String($0))) })
    }

    /// As a foldable opens, the simulator shades its cover and then turns it off; the cover's
    /// video ends on the last picture before either.
    func testACoverRecordingEndsBeforeItIsShadedOrDark() {
        // Going back from the end: dark, shaded (as measured on a real take: 0.70 of 0.90), lit.
        XCTAssertEqual(SimulatorRecording.lastLit([0.02, 0.02, 0.695, 0.695, 0.902, 0.902, 0.902, 0.902, 0.902]), 7)
        XCTAssertEqual(SimulatorRecording.lastLit([0.695, 0.902, 0.902]), 2)
        XCTAssertEqual(SimulatorRecording.lastLit([0.9, 0.9]), 0)
        // A screen that got a little brighter or darker is kept.
        XCTAssertEqual(SimulatorRecording.lastLit([0.82, 0.9]), 0)
        XCTAssertNil(SimulatorRecording.lastLit([0.01, 0.02]))
        // A fold that opened the phone is marked where its screen lit, a moment before; one
        // whose screen lit at once, and the closing before it, stay where they were.
        let shut = DeviceFold(at: 0, pose: .closed), opened = DeviceFold(at: 8.0, pose: .open)
        XCTAssertEqual(SimulatorRecording.folds([shut, opened], lighting: true, litAt: 10.9).map(\.at), [0, 10.55])
        XCTAssertEqual(SimulatorRecording.folds([shut, opened], lighting: true, litAt: 8.2).map(\.at), [0, 8.0])
        XCTAssertEqual(SimulatorRecording.folds([shut], lighting: true, litAt: 10.9), [shut])
        // Shutting it is the same: the cover lights seconds after (4.5 s on a real take), and
        // the fold is marked there. Only the fold that lit that screen moves.
        let reshut = DeviceFold(at: 36.04, pose: .closed)
        XCTAssertEqual(SimulatorRecording.folds([shut, opened, reshut], lighting: false, litAt: 40.5).map(\.at), [0, 8.0, 40.15])
        XCTAssertEqual(SimulatorRecording.folds([shut, opened], lighting: false, litAt: 40.5).map(\.at), [0, 8.0])
        // A slow simulator wouldn't record the inner screen until it was on, 9 s after the
        // fold was asked for: the fold still moves to where it lit.
        let asked = DeviceFold(at: 1.06, pose: .open)
        XCTAssertEqual(SimulatorRecording.folds([shut, asked], lighting: true, litAt: 10.2).map(\.at), [0, 9.85])
        // The shading's first, faint frame goes too.
        XCTAssertEqual(SimulatorRecording.lastLit([0.02, 0.695, 0.85, 0.902, 0.902, 0.902, 0.902, 0.902]), 6)
    }

    /// A cover recording, when COVER_FILE names one and COVER_END its last second (a diagnostic).
    func testACoverRecordingNamedInTheEnvironment() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["COVER_FILE"], let end = env["COVER_END"].flatMap(Double.init) else { throw XCTSkip("COVER_FILE not set") }
        let asset = AVURLAsset(url: URL(fileURLWithPath: path))
        let cut = await SimulatorRecording.lastLit(asset, lasting: CMTime(seconds: end, preferredTimescale: 600))
        print("COVER cut \(cut.map { String(format: "%.2f", $0.seconds) } ?? "none")")
    }

    /// A screen's recording, when SCREEN_FILE names one (a diagnostic): how long it was still off.
    func testAScreenRecordingNamedInTheEnvironment() async throws {
        guard let path = ProcessInfo.processInfo.environment["SCREEN_FILE"] else { throw XCTSkip("SCREEN_FILE not set") }
        let asset = AVURLAsset(url: URL(fileURLWithPath: path))
        let dark = await SimulatorRecording.firstLit(asset, lasting: try await asset.load(.duration))
        print("SCREEN lit after \(dark.map { String(format: "%.2f", $0) } ?? "never")")
        // SCREEN_FROM, SCREEN_TO: its mean brightness a tenth of a second apart between them.
        guard let from = ProcessInfo.processInfo.environment["SCREEN_FROM"].flatMap(Double.init),
              let to = ProcessInfo.processInfo.environment["SCREEN_TO"].flatMap(Double.init) else { return }
        let pictures = AVAssetImageGenerator(asset: asset)
        pictures.maximumSize = CGSize(width: 48, height: 48)
        pictures.requestedTimeToleranceBefore = .zero
        pictures.requestedTimeToleranceAfter = .zero
        var line = "SCREEN levels"
        for time in stride(from: from, to: to, by: 0.1) {
            guard let image = try? await pictures.image(at: CMTime(seconds: time, preferredTimescale: 600)).image else { continue }
            var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
            guard let context = CGContext(data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { continue }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            var sum = 0
            for i in stride(from: 0, to: pixels.count, by: 4) { sum += Int(pixels[i]) + Int(pixels[i + 1]) + Int(pixels[i + 2]) }
            line += String(format: " %.1f:%.3f", time, Double(sum) / Double(pixels.count / 4 * 3 * 255))
        }
        print(line)
    }

    /// A real take of a booted foldable Simulator, when DUO_SIM names one (a diagnostic): the
    /// screen that's lit is recorded.
    func testAFoldableSimulatorIsRecorded() async throws {
        guard let id = ProcessInfo.processInfo.environment["DUO_SIM"] else { throw XCTSkip("DUO_SIM not set") }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("duo-\(UUID().uuidString).mov")
        let recording = try await SimulatorRecording.start(SimulatorDevice(id: id, name: "iPhone Duo"), to: url)
        // (DUO_SECONDS: long enough to fold and unfold it by hand meanwhile.)
        try await Task.sleep(for: .seconds(Double(ProcessInfo.processInfo.environment["DUO_SECONDS"] ?? "") ?? 4))
        let made = try await recording.stop()
        print("DUO folds \(recording.recordedFolds.map { "\($0.pose) at \(String(format: "%.2f", $0.at))" }) outer \(recording.outerURL?.path ?? "none")")
        // Unfolded it's the inner screen, the right way up (wider than tall); closed, the cover.
        let size = try await MediaInput.load(made).pixelSize()
        XCTAssertTrue(DeviceSize.isDuo(pixels: size), "\(size)")
        if DeviceSize.isDuoInner(pixels: size) { XCTAssertGreaterThan(size.width, size.height) }
        print("DUO \(made.path) \(size)")
    }
}
