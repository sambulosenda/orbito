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
        XCTAssertEqual(try JSONDecoder().decode(Style.self, from: Data(#"{"hand": 9}"#.utf8)).hand, 6)
    }

    /// Every skin has a picture, keeps its number, and the first three keep the ones old projects have.
    func testEverySkinIsThere() throws {
        let folder = try XCTUnwrap(Hands.folder)
        XCTAssertEqual([Hands.Skin.light, .medium, .dark].map(\.rawValue), [1, 2, 3])
        XCTAssertEqual(Set(Hands.Skin.allCases.map(\.rawValue)), Set(1...6))
        for skin in Hands.Skin.allCases {
            XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("hand_\(skin.title.lowercased()).jpg").path), skin.title)
            var style = defaultStyle
            style.hand = skin.rawValue
            XCTAssertEqual(try JSONDecoder().decode(Style.self, from: JSONEncoder().encode(style)).hand, skin.rawValue)
        }
    }

    /// The Duo can be held; only an upright phone's holding thumb presses taps.
    func testWhatCanBeHeld() {
        var style = defaultStyle
        XCTAssertTrue(Hands.thumbReaches(style, displayAspect: 0.46))
        XCTAssertFalse(Hands.thumbReaches(style, displayAspect: 2.17))
        XCTAssertFalse(Hands.thumbReaches(style, displayAspect: 0.75))
        style.deviceSize = .duo
        XCTAssertTrue(Hands.holds(style))
        XCTAssertFalse(Hands.thumbReaches(style, displayAspect: 0.46))
        style.flat = true
        XCTAssertFalse(Hands.holds(style))
    }

    /// Whose fingers press the taps is kept with the project, and written only when it isn't the usual.
    func testWhoseFingersPressIsSaved() throws {
        var style = defaultStyle
        XCTAssertEqual(Hands.Taps(style), .both)
        style.hand = Hands.Skin.light.rawValue
        Hands.Taps.finger.apply(to: &style)
        XCTAssertFalse(style.handThumb)
        XCTAssertTrue(style.handPointer)
        let back = try JSONDecoder().decode(Style.self, from: JSONEncoder().encode(style))
        XCTAssertEqual(Hands.Taps(back), .finger)
        Hands.Taps.thumb.apply(to: &style)
        XCTAssertEqual(Hands.Taps(style), .thumb)
        XCTAssertFalse(style.handPointer)
        Hands.Taps.both.apply(to: &style)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(style)) as? [String: Any])
        XCTAssertNil(json["handThumb"])
    }

    /// The times a hand is in the picture for follow the recording through cuts.
    func testAHandsTimesFollowTheEdits() throws {
        let clips = [HandClip(start: 2, end: 8)]
        let plain = handSpans(clips, edits: nil)
        XCTAssertEqual(plain.map(\.start), [2])
        XCTAssertEqual(plain.map(\.end), [8])
        XCTAssertTrue(handSpans([], edits: nil).isEmpty)
        let back = try JSONDecoder().decode([HandClip].self, from: JSONEncoder().encode(clips))
        XCTAssertEqual(back, clips)
    }

    /// A hand holding the phone across a cut keeps holding it: its time comes out as one stretch,
    /// not one a clip (it would let go and take the phone again at each cut). Two times with
    /// less between them than a hand needs to leave and come back are one too.
    func testAHandHoldsOnAcrossACut() {
        var list = EditList(duration: 12)
        list.segments = [EditSegment(sourceStart: 0, sourceEnd: 4), EditSegment(sourceStart: 4, sourceEnd: 6, speed: 2),
                         EditSegment(sourceStart: 7, sourceEnd: 12)]
        let across = handSpans([HandClip(start: 2, end: 9)], edits: list)
        XCTAssertEqual(across.count, 1)
        XCTAssertEqual(across.first?.start ?? 0, 2, accuracy: 1e-9)
        XCTAssertEqual(across.first?.end ?? 0, 7, accuracy: 1e-9) // 4 + 1 (2x) + 2 after the cut
        let near = handSpans([HandClip(start: 5, end: 8), HandClip(start: 1, end: 4)], edits: nil)
        XCTAssertEqual(near.map(\.start), [1])
        XCTAssertEqual(near.map(\.end), [8])
        let apart = handSpans([HandClip(start: 1, end: 4), HandClip(start: 7, end: 10)], edits: nil)
        XCTAssertEqual(apart.count, 2)
    }

    /// A hand given a time isn't there before it, and is there in it.
    func testAHandComesInForItsTime() async throws {
        try XCTSkipUnless(Hands.isAvailable, "the hand's files aren't built (tools/hands)")
        let folder = try scratchFolder(self)
        let clip = folder.appendingPathComponent("clip.mp4")
        try await writeVideo(width: 1206, height: 2622, seconds: 6, to: clip)
        func still(_ name: String, at time: String, _ extra: [String]) throws -> URL {
            let out = folder.appendingPathComponent(name + ".png")
            let run = try runCLI([clip.path, out.path, "--res", "1080p", "--preset", "static", "--still-time", time] + extra)
            XCTAssertEqual(run.status, 0, run.output)
            return out
        }
        let timed = ["--hand", "light", "--hand-at", "2-5.5"]
        XCTAssertLessThan(try difference(try still("plain-early", at: "1", []), try still("hand-early", at: "1", timed)), 0.0005, "the hand is there before its time")
        XCTAssertGreaterThan(try difference(try still("plain-mid", at: "3.5", []), try still("hand-mid", at: "3.5", timed)), 0.01, "the hand isn't there in its time")
        let bad = try runCLI([clip.path, folder.appendingPathComponent("o.png").path, "--hand", "light", "--hand-at", "2-3"])
        XCTAssertEqual(bad.status, 2)
    }

    /// Only pointing is kept with the project, written only when it's chosen, and not for the Duo.
    func testOnlyPointingIsSaved() throws {
        var style = defaultStyle
        XCTAssertTrue(style.handHold)
        XCTAssertTrue(try JSONDecoder().decode(Style.self, from: Data(#"{"hand": 1}"#.utf8)).handHold, "an older project's hand holds")
        style.hand = Hands.Skin.light.rawValue
        XCTAssertNil(try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(style)) as? [String: Any])["handHold"])
        style.handHold = false
        XCTAssertFalse(try JSONDecoder().decode(Style.self, from: JSONEncoder().encode(style)).handHold)
        try XCTSkipUnless(Hands.isAvailable, "the hand's files aren't built (tools/hands)")
        XCTAssertTrue(Hands.canOnlyPoint(style))
        style.deviceSize = .duo
        XCTAssertFalse(Hands.canOnlyPoint(style))
        style.deviceSize = .laptop
        XCTAssertFalse(Hands.canOnlyPoint(style))
    }

    /// Two hands are kept with the project, and are for the Duo; one hand is what an older project has.
    func testTwoHandsAreSaved() throws {
        var style = defaultStyle
        XCTAssertFalse(try JSONDecoder().decode(Style.self, from: Data(#"{"hand": 1}"#.utf8)).handBoth)
        style.hand = Hands.Skin.light.rawValue
        XCTAssertNil(try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(style)) as? [String: Any])["handBoth"])
        style.handBoth = true
        XCTAssertTrue(try JSONDecoder().decode(Style.self, from: JSONEncoder().encode(style)).handBoth)
        try XCTSkipUnless(Hands.isAvailable, "the hand's files aren't built (tools/hands)")
        XCTAssertFalse(Hands.canBeInBoth(style))
        style.deviceSize = .duo
        XCTAssertTrue(Hands.canBeInBoth(style))
    }

    /// A frame's picture is not held, even with Flat off (a look leaves the picture behind).
    func testAFramePictureIsNotHeld() throws {
        try XCTSkipUnless(Hands.isAvailable, "the hand's files aren't built (tools/hands)")
        var style = defaultStyle
        XCTAssertTrue(Hands.holds(style))
        for model in [Bezels.builtInPrefix + "iphone-18-pro/silver", Bezels.modelPrefix + "mine"] {
            style.deviceModel = model
            style.deviceSize = .pro
            XCTAssertFalse(Hands.holds(style), model)
            XCTAssertFalse(Hands.canOnlyPoint(style), model)
            style.deviceSize = .laptopOled
            XCTAssertFalse(Hands.opensLid(style), model)
        }
    }

    /// With only a pointing hand the phone floats: no hand is seen but round a tap, and it comes
    /// from the side of the hand it is.
    func testOnlyAPointingHandComesForATap() async throws {
        try XCTSkipUnless(Hands.isAvailable, "the hand's files aren't built (tools/hands)")
        let folder = try scratchFolder(self)
        let clip = folder.appendingPathComponent("clip.mp4"), log = folder.appendingPathComponent("taps.json")
        try await writeVideo(width: 1206, height: 2622, seconds: 6, to: clip)
        try Data(#"[{"t":3.0,"x":0.5,"y":0.4,"phase":"began"},{"t":4.0,"x":0.5,"y":0.4,"phase":"ended"}]"#.utf8).write(to: log)
        func still(_ name: String, at time: String, _ extra: [String]) throws -> URL {
            let out = folder.appendingPathComponent(name + ".png")
            let run = try runCLI([clip.path, out.path, "--res", "1080p", "--preset", "static", "--taps", log.path, "--still-time", time] + extra)
            XCTAssertEqual(run.status, 0, run.output)
            return out
        }
        let points = ["--hand", "light", "--hand-points"]
        XCTAssertLessThan(try difference(try still("plain-early", at: "1", []), try still("points-early", at: "1", points)), 0.0005, "a hand is there with nothing to tap")
        let plain = try pixels(of: try still("plain-tap", at: "3.5", []))
        /// How much of each half of the picture the hand changes.
        func sides(_ url: URL) throws -> (left: Int, right: Int) {
            let p = try pixels(of: url)
            var n = (left: 0, right: 0)
            for i in stride(from: 0, to: p.bytes.count, by: 4) {
                let d = (0..<3).reduce(0) { $0 + abs(Int(p.bytes[i + $1]) - Int(plain.bytes[i + $1])) }
                guard d > 24 else { continue }
                if i / 4 % p.width < p.width / 2 { n.left += 1 } else { n.right += 1 }
            }
            return n
        }
        let right = try sides(try still("right", at: "3.5", points)), left = try sides(try still("left", at: "3.5", points + ["--hand-left"]))
        XCTAssertGreaterThan(right.right, 3 * right.left, "\(right)")
        XCTAssertGreaterThan(left.left, 3 * left.right, "\(left)")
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
        XCTAssertTrue(Hands.opensLid(style))
        style.deviceSize = .pro
        XCTAssertFalse(Hands.opensLid(style))
        style.flat = true
        XCTAssertFalse(Hands.holds(style))
        style.flat = false
        style.screenOnly = true
        XCTAssertFalse(Hands.holds(style))
    }

    /// The tool draws the hand beside the phone, each skin its own, the left hand on the other
    /// side; and a laptop's opens its lid and is gone.
    func testTheToolDrawsTheHand() async throws {
        try XCTSkipUnless(Hands.isAvailable, "the hand's files aren't built (tools/hands)")
        let folder = try scratchFolder(self)
        let clip = folder.appendingPathComponent("clip.mp4")
        try await writeVideo(width: 1206, height: 2622, seconds: 5, to: clip)
        func still(_ name: String, _ extra: [String], at time: String = "0.4") throws -> URL {
            let out = folder.appendingPathComponent(name + ".png")
            let run = try runCLI([clip.path, out.path, "--res", "1080p", "--preset", "static", "--still-time", time] + extra)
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
        let laptop = ["--device-size", "laptop"], hand = laptop + ["--hand", "light"]
        XCTAssertGreaterThan(try difference(still("laptop", laptop, at: "0.65"), still("laptop-hand", hand, at: "0.65")), 0.01, "no hand opens the lid")
        XCTAssertLessThan(try difference(still("open", laptop, at: "4"), still("open-hand", hand, at: "4")), 0.0005, "the hand stays")
        // With clicks to make, it is on the trackpad for them, unless it is to open the lid only.
        let log = folder.appendingPathComponent("taps.json")
        try Data(#"[{"t":3.9,"x":0.5,"y":0.5,"phase":"began"},{"t":4.1,"x":0.5,"y":0.5,"phase":"ended"}]"#.utf8).write(to: log)
        let clicks = ["--taps", log.path]
        let bare = try still("click", laptop + clicks, at: "4")
        XCTAssertGreaterThan(try difference(bare, still("click-hand", hand + clicks, at: "4")), 0.01, "no hand is on the trackpad")
        XCTAssertLessThan(try difference(bare, still("click-lid", hand + clicks + ["--no-trackpad"], at: "4")), 0.0005, "it only opens the lid")
        let bad = try runCLI([clip.path, folder.appendingPathComponent("o.png").path, "--hand", "green"])
        XCTAssertEqual(bad.status, 2)
    }

    func testTheCameraLooksAtTheTrackpadAndBack() {
        var s = defaultStyle
        XCTAssertTrue(Hands.cameraIsUntouched(s))
        Hands.lookAtTrackpad(&s)
        XCTAssertGreaterThan(s.cameraPitchDeg, 15)
        XCTAssertFalse(Hands.cameraIsUntouched(s))
        Hands.lookBack(&s)
        XCTAssertTrue(Hands.cameraIsUntouched(s))
        s.cameraPitchDeg = 40
        Hands.lookBack(&s)
        XCTAssertEqual(s.cameraPitchDeg, 40, "a camera of the user's own stays")
    }
}
