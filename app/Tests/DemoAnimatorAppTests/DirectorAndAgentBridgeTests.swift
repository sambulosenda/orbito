import AnimatorKit
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import DemoAnimatorApp
import XCTest

@MainActor
final class DirectorAndAgentBridgeTests: XCTestCase {

    override func tearDown() {
        AgentBridge.shared.testModels = nil
        AgentBridge.shared.marks.removeAll()
        super.tearDown()
    }

    private func makeModel() -> AppModel {
        let model = AppModel()
        model.startUndo()
        return model
    }

    /// Creates a minimal PNG in /tmp via pure CoreGraphics so `PreviewController` and `Director`
    /// have real dimensions and duration without requiring an active NSApplication or VideoToolbox.
    private func makeTempStill(width: Int = 120, height: Int = 260) throws -> URL {
        let url = URL(fileURLWithPath: "/tmp/bezelcut-app-test-\(UUID().uuidString.prefix(8)).png")
        let ctx = try XCTUnwrap(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(red: 0.2, green: 0.4, blue: 0.9, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try XCTUnwrap(ctx.makeImage())
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func makeLoadedModel(duration: Double = 10, width: Int = 120, height: Int = 260) async throws -> AppModel {
        let url = try makeTempStill(width: width, height: height)
        let model = makeModel()
        let footage = Footage.single(url, duration: duration)
        model.footage = footage
        model.sourceDuration = duration
        model.preview.stillDuration = duration
        let loaded = await model.preview.load(footage)
        XCTAssertTrue(loaded, "preview.load failed: \(model.preview.error ?? "unknown")")
        model.resetHistory()
        return model
    }

    private func callBridge(_ op: String, args: [String: Any] = [:], agent: String = "Claude") async throws -> [String: Any] {
        let req = try JSONSerialization.data(withJSONObject: ["op": op, "args": args, "agent": agent])
        let raw = await AgentBridge.shared.answer(req)
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: raw) as? [String: Any])
    }

    // MARK: - AgentBridge Contract Tests

    func testStatusAndWindowLookupRefusals() async throws {
        AgentBridge.shared.testModels = []

        let status = try await callBridge("status")
        XCTAssertEqual(status["ok"] as? Bool, true)
        let res = try XCTUnwrap(status["result"] as? [String: Any])
        XCTAssertEqual((res["windows"] as? [[String: Any]])?.count, 0)

        let noProject = try await callBridge("edit_title", args: ["op": "list"])
        XCTAssertEqual(noProject["ok"] as? Bool, false)
        XCTAssertEqual(noProject["code"] as? String, "NO_PROJECT")

        let noSuch = try await callBridge("edit_title", args: ["project": "live:zzzzzz", "op": "list"])
        XCTAssertEqual(noSuch["ok"] as? Bool, false)
        XCTAssertEqual(noSuch["code"] as? String, "NO_SUCH_PROJECT")

        let unknown = try await callBridge("nonexistent_tool")
        XCTAssertEqual(unknown["ok"] as? Bool, false)
        XCTAssertEqual(unknown["code"] as? String, "UNKNOWN_OP")
    }

    func testEditTitleLifecycleSystemFontsAndUndoOverBridge() async throws {
        let model = try await makeLoadedModel(duration: 10)
        AgentBridge.shared.testModels = [model]
        let proj = "live:\(model.agentID)"

        // Add title using system font (New York) — verifies 1.8 system font acceptance.
        let added = try await callBridge("edit_title", args: [
            "project": proj,
            "op": "add",
            "text": "Walk every street",
            "font": "New York",
            "time": 1.0,
            "duration": 3.0,
        ])
        XCTAssertEqual(added["ok"] as? Bool, true, "\(added)")
        let addRes = try XCTUnwrap(added["result"] as? [String: Any])
        XCTAssertEqual(addRes["changed"] as? Bool, true)
        let titleDict = try XCTUnwrap(addRes["title"] as? [String: Any])
        let titleID = try XCTUnwrap(titleDict["id"] as? String)
        XCTAssertEqual(model.titles.count, 1)
        XCTAssertEqual(model.titles[0].font, "New York")
        XCTAssertEqual(model.titles[0].text, "Walk every street")

        // Edit existing title via op: set.
        let edited = try await callBridge("edit_title", args: [
            "project": proj,
            "op": "set",
            "id": titleID,
            "text": "Updated headline",
            "font": "SF Mono",
        ])
        XCTAssertEqual(edited["ok"] as? Bool, true, "\(edited)")
        XCTAssertEqual(model.titles[0].text, "Updated headline")
        XCTAssertEqual(model.titles[0].font, "SF Mono")

        // Undo reverts the set back to "Walk every street".
        let undone = try await callBridge("undo", args: ["project": proj])
        XCTAssertEqual(undone["ok"] as? Bool, true, "\(undone)")
        XCTAssertEqual(model.titles[0].text, "Walk every street")

        // Delete removes it.
        let deleted = try await callBridge("edit_title", args: [
            "project": proj,
            "op": "delete",
            "id": titleID,
        ])
        XCTAssertEqual(deleted["ok"] as? Bool, true, "\(deleted)")
        XCTAssertTrue(model.titles.isEmpty)
    }

    func testExpectedRevisionRejectsStaleState() async throws {
        let model = try await makeLoadedModel(duration: 8)
        AgentBridge.shared.testModels = [model]
        let proj = "live:\(model.agentID)"

        let staleRev = model.revision
        model.style.bloom = 0.35
        model.checkpoint()
        XCTAssertGreaterThan(model.revision, staleRev)

        let reply = try await callBridge("edit_title", args: [
            "project": proj,
            "expected_revision": staleRev,
            "op": "add",
            "text": "Should be rejected",
        ])
        XCTAssertEqual(reply["ok"] as? Bool, false)
        XCTAssertEqual(reply["code"] as? String, "STALE_STATE")
        XCTAssertTrue(model.titles.isEmpty)
    }

    func testLockedTitlesTrackRefusesAgentEdit() async throws {
        let model = try await makeLoadedModel(duration: 8)
        model.setLocked(.titles, true)
        AgentBridge.shared.testModels = [model]

        let reply = try await callBridge("edit_title", args: [
            "project": "live:\(model.agentID)",
            "op": "add",
            "text": "Blocked by lock",
        ])
        XCTAssertEqual(reply["ok"] as? Bool, false)
        XCTAssertEqual(reply["code"] as? String, "LOCKED")
        XCTAssertTrue(model.titles.isEmpty)
    }

    func testBridgeUndoRefusesUserEditedSinceAndReportsUserChanges() async throws {
        let model = try await makeLoadedModel(duration: 8)
        AgentBridge.shared.testModels = [model]
        let proj = "live:\(model.agentID)"

        let r1 = try await callBridge("edit_title", args: [
            "project": proj,
            "op": "add",
            "text": "Agent headline",
        ])
        XCTAssertEqual(r1["ok"] as? Bool, true)

        // User edits after the agent's call.
        model.style.vignette = 0.6
        model.checkpoint()

        // Agent's undo refuses with USER_EDITED_SINCE and keeps the user's vignette intact.
        let r2 = try await callBridge("undo", args: ["project": proj])
        XCTAssertEqual(r2["ok"] as? Bool, false)
        XCTAssertEqual(r2["code"] as? String, "USER_EDITED_SINCE")
        XCTAssertEqual(model.style.vignette, 0.6, accuracy: 0.001)
    }

    func testUserContextAndProgressOverBridge() async throws {
        let model = try await makeLoadedModel(duration: 8)
        AgentBridge.shared.testModels = [model]
        let proj = "live:\(model.agentID)"

        let prog = try await callBridge("progress", args: ["project": proj, "step": "Checking framing"])
        XCTAssertEqual(prog["ok"] as? Bool, true)
        XCTAssertEqual(model.agentProgress?.step, "Checking framing")

        let emptyStep = try await callBridge("progress", args: ["project": proj, "step": ""])
        XCTAssertEqual(emptyStep["ok"] as? Bool, false)
        XCTAssertEqual(emptyStep["code"] as? String, "BAD_REQUEST")

        let cleared = try await callBridge("progress", args: ["project": proj, "done": true])
        XCTAssertEqual(cleared["ok"] as? Bool, true)
        XCTAssertNil(model.agentProgress)

        let ctx = try await callBridge("user_context", args: ["project": proj])
        XCTAssertEqual(ctx["ok"] as? Bool, true)
        let res = try XCTUnwrap(ctx["result"] as? [String: Any])
        XCTAssertNotNil(res["playhead"])
    }

    // MARK: - Director Tests

    func testSharpestCapsPhoneMagnificationTighterThanLandscapeWindow() async throws {
        // Portrait phone recording (1206×2622 -> scaled down proportionally 603×1311 or 120×260)
        let phoneModel = try await makeLoadedModel(duration: 8, width: 120, height: 260)
        phoneModel.aspect = .landscape
        let phoneCap = phoneModel.sharpest(screenWidth: 0.25)

        // Landscape Mac window recording (260×120)
        let windowModel = try await makeLoadedModel(duration: 8, width: 260, height: 120)
        windowModel.aspect = .landscape
        let windowCap = windowModel.sharpest(screenWidth: 0.25)

        XCTAssertTrue(phoneCap.isFinite && phoneCap > 0)
        XCTAssertTrue(windowCap.isFinite && windowCap > 0)
        XCTAssertGreaterThan(windowCap, phoneCap * 2, "Landscape windows allow higher zoom before softening than phone UI")
    }

    func testPointerReadyStartDelaysBlankTapZoomAndLeadsPointerEntry() async throws {
        let model = try await makeLoadedModel(duration: 10)
        // Record a tap at t = 4.0 inside the zoom box, marked as a blank tap (nothing to see before).
        let tap = TouchTrack(points: [TouchPoint(t: 4.0, x: 0.5, y: 0.5)])
        model.touches = TouchSet(tracks: [tap])
        model.blankTaps = [4.0]

        var shot = CameraShot(kind: .zoomToArea, start: 1.0, duration: 4.0)
        shot.rect = [0.3, 0.3, 0.4, 0.4]

        // Without pointer, zoom waits until ~0.6 s before tap (3.4 s).
        let delayed = try XCTUnwrap(model.pointerReadyStart(shot))
        XCTAssertEqual(delayed, 3.4, accuracy: 0.05)

        // With a Mac pointer outside the box until t = 2.6, zoom leads in ~0.3 s earlier (2.3 s).
        let pointer = TouchTrack(points: [
            TouchPoint(t: 2.0, x: 0.1, y: 0.1),
            TouchPoint(t: 2.6, x: 0.15, y: 0.15),
            TouchPoint(t: 3.8, x: 0.48, y: 0.48),
        ])
        var withPointer = TouchSet(tracks: [tap])
        withPointer.pointer = PointerPath(path: pointer, height: 0.04)
        model.touches = withPointer
        let pointerLed = try XCTUnwrap(model.pointerReadyStart(shot))
        XCTAssertEqual(pointerLed, 2.3, accuracy: 0.05)
    }

    func testDirectCameraGeneratesSingleKeyframedShotVisitingTaps() async throws {
        let model = try await makeLoadedModel(duration: 12, width: 600, height: 1300)
        model.touches = TouchSet(tracks: [
            TouchTrack(points: [TouchPoint(t: 2.5, x: 0.3, y: 0.25)]),
            TouchTrack(points: [TouchPoint(t: 6.5, x: 0.7, y: 0.75)]),
        ])

        model.directCamera()

        let cameraShots = model.shots.filter { !$0.isDevice }
        XCTAssertEqual(cameraShots.count, 1, "Director replaces camera moves with one flowing move")
        let move = try XCTUnwrap(cameraShots.first)
        XCTAssertEqual(move.kind, .keyframes)
        XCTAssertGreaterThanOrEqual(move.keys.count, 3)

        // Keyframes must be strictly finite and sorted in normalized time [0, 1].
        var prevAt = -Double.infinity
        for k in move.keys {
            XCTAssertTrue(k.at.isFinite && k.zoom.isFinite && k.yaw.isFinite && k.pitch.isFinite)
            XCTAssertGreaterThanOrEqual(k.at, prevAt - 1e-6)
            XCTAssertGreaterThanOrEqual(k.at, 0)
            XCTAssertLessThanOrEqual(k.at, 1.0001)
            prevAt = k.at
        }
    }

    /// With a hand on a laptop's trackpad the director keeps the deck in every shot; without it
    /// goes back to close-ups, and a camera the user moved is left alone.
    func testTheCameraFollowsTheTrackpadHand() async throws {
        try XCTSkipUnless(Hands.isAvailable, "the hand's files aren't built (tools/hands)")
        let model = try await makeLoadedModel(duration: 12, width: 1512, height: 982)
        model.style.deviceSize = .laptop
        model.touches = TouchSet(tracks: [TouchSet.tap(at: 3, x: 0.3, y: 0.25), TouchSet.tap(at: 7, x: 0.7, y: 0.75)])
        model.applyDirector()
        func keys() -> [CameraKeyframe] { model.shots.first { !$0.isDevice }?.keys ?? [] }
        XCTAssertGreaterThan(keys().map(\.zoom).max() ?? 0, 1.2, "close-ups of the clicks")
        model.setLaptopHand(2)
        XCTAssertTrue(model.handIsOnDeck && model.cameraShowsTrackpad)
        XCTAssertLessThan(keys().map(\.zoom).max() ?? 9, 1.1, "the whole laptop, always")
        XCTAssertGreaterThan(keys().map(\.pitch).min() ?? 0, 15)
        model.setLaptopHand(2, trackpad: false)
        XCTAssertGreaterThan(keys().map(\.zoom).max() ?? 0, 1.2, "only the lid: close-ups again")
        // Moved by hand: it stays.
        let i = try XCTUnwrap(model.shots.firstIndex { !$0.isDevice })
        model.shots[i].keys[1].yaw += 5
        let own = model.shots
        model.setLaptopHand(2, trackpad: true)
        XCTAssertEqual(model.shots, own)
        // No moves at all: the scene's camera goes there and back.
        model.setLaptopHand(0)
        model.shots.removeAll()
        model.setLaptopHand(2)
        XCTAssertEqual(model.style.cameraPitchDeg, Hands.deskPitch)
        model.setLaptopHand(0)
        XCTAssertTrue(Hands.cameraIsUntouched(model.style))
    }

    /// Hands that type: asked for by an agent, told back, saved, undone, and looked down at.
    func testAnAgentHasTheHandsType() async throws {
        try XCTSkipUnless(Hands.isAvailable, "the hand's files aren't built (tools/hands)")
        let model = try await makeLoadedModel(duration: 12, width: 1512, height: 982)
        AgentBridge.shared.testModels = [model]
        let id = "live:\(model.agentID)"
        let types: [[String: Any]] = [["text": "hello", "start": 2, "speed": 9]]
        let phone = try await callBridge("set_style", args: ["project": id, "device": "iphone-pro", "hand": "light", "hand_types": types])
        XCTAssertNotNil(phone["error"], "a phone has no keys")
        XCTAssertTrue(model.typing.isEmpty)
        let none = try await callBridge("set_style", args: ["project": id, "device": "macbook-pro-14", "hand": "none", "hand_types": types])
        XCTAssertNotNil(none["error"], "no hand to type")
        // A template's lights stay when the same call turns the room down.
        _ = try await callBridge("set_style", args: ["project": id, "template": "Blinds", "room_light": 0.3])
        XCTAssertFalse(model.style.lights.isEmpty)
        XCTAssertEqual(model.style.roomLight, 0.3, accuracy: 0.001)
        _ = try await callBridge("set_style", args: ["project": id, "device": "macbook-pro-14", "hand": "light", "hand_types": types, "hand_touch_screen": true])
        XCTAssertEqual(model.typing.map(\.text), ["hello"])
        XCTAssertEqual(model.typing.first?.rate, 9)
        XCTAssertTrue(model.style.handTouchScreen && model.handIsOnDeck && model.cameraShowsTrackpad)
        XCTAssertEqual(model.projectFile(savedIn: nil)?.typing, model.typing)
        _ = try await callBridge("set_style", args: ["project": id, "hand_types": [[String: Any]]()])
        XCTAssertTrue(model.typing.isEmpty)
        XCTAssertFalse(model.handIsOnDeck)
    }

    /// A hand asked for together with a device goes on the new device, not the one it replaces.
    func testAHandAndADeviceInOneRequest() async throws {
        try XCTSkipUnless(Hands.isAvailable, "the hand's files aren't built (tools/hands)")
        let model = try await makeLoadedModel(duration: 12, width: 1512, height: 982)
        model.style.deviceSize = .laptop
        model.touches = TouchSet(tracks: [TouchSet.tap(at: 3, x: 0.3, y: 0.25)])
        AgentBridge.shared.testModels = [model]
        let reply = try await callBridge("set_style", args: ["project": "live:\(model.agentID)", "device": "iphone-pro", "hand": "light"])
        XCTAssertEqual(reply["ok"] as? Bool, true, "\(reply)")
        XCTAssertEqual(model.style.hand, 1)
        XCTAssertTrue(Hands.cameraIsUntouched(model.style), "tilted for the laptop it was")
        XCTAssertEqual(model.style.cameraPitchDeg, 0)
    }

    func testUltra4OverBridge() async throws {
        let model = try await makeLoadedModel(width: 422, height: 514)
        AgentBridge.shared.testModels = [model]
        let reply = try await callBridge("set_style", args: [
            "project": "live:\(model.agentID)",
            "device": "watch-ultra-4",
            "device_color": "black-titanium",
        ])
        XCTAssertEqual(reply["ok"] as? Bool, true, "\(reply)")
        XCTAssertEqual(model.style.deviceSize, .watchUltra4)
        XCTAssertEqual(model.style.deviceColor, .blackTitanium)
        let style = try XCTUnwrap(reply["result"] as? [String: Any])
        XCTAssertEqual(style["device"] as? String, "watch-ultra-4")
        XCTAssertEqual(style["device_color"] as? String, "black-titanium")
    }

    func testSetStyleEvenBackgroundAndOnlyAPointingHandOverBridge() async throws {
        try XCTSkipUnless(Hands.isAvailable, "the hand's files aren't built (tools/hands)")
        let model = try await makeLoadedModel(duration: 8)
        model.style.deviceSize = .pro
        AgentBridge.shared.testModels = [model]
        let proj = "live:\(model.agentID)"
        let reply = try await callBridge("set_style", args: ["project": proj, "background_even": true, "hand": "light", "hand_hold": false])
        XCTAssertEqual(reply["ok"] as? Bool, true, "\(reply)")
        XCTAssertTrue(model.style.bgEven)
        XCTAssertFalse(model.style.handHold)
        let res = try XCTUnwrap(reply["result"] as? [String: Any])
        XCTAssertEqual(res["background_even"] as? Bool, true)
        XCTAssertEqual(res["hand_hold"] as? Bool, false)
        model.style.deviceSize = .duo
        let refused = try await callBridge("set_style", args: ["project": proj, "hand_hold": false])
        XCTAssertEqual(refused["ok"] as? Bool, false, "\(refused)")

        // It is the device the call leaves that counts, whichever it was.
        model.style.deviceSize = .laptopOled
        model.style.handHold = true
        let both = try await callBridge("set_style", args: ["project": proj, "device": "iphone-pro", "hand": "fair", "hand_hold": false])
        XCTAssertEqual(both["ok"] as? Bool, true, "\(both)")
        XCTAssertEqual(model.style.deviceSize, .pro)
        XCTAssertFalse(model.style.handHold)
        // And a refusal leaves nothing changed.
        let before = model.style
        for args: [String: Any] in [["device": "iphone-duo", "hand_hold": false], ["hand_both": true], ["device": "watch", "hand": "dark"]] {
            let no = try await callBridge("set_style", args: args.merging(["project": proj]) { $1 })
            XCTAssertEqual(no["ok"] as? Bool, false, "\(no)")
            XCTAssertEqual(model.style, before)
        }
        let two = try await callBridge("set_style", args: ["project": proj, "device": "iphone-duo", "hand_hold": true, "hand_both": true])
        XCTAssertEqual((two["result"] as? [String: Any])?["hand_both"] as? Bool, true, "\(two)")
        XCTAssertTrue(model.style.handBoth)
    }

    /// The user's brand kit is for every project, so it changes only with a step that is made.
    func testARefusedStepLeavesTheBrandKit() async throws {
        let model = try await makeLoadedModel(duration: 8)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("presets-\(UUID().uuidString).json")
        setenv("DEMO_ANIMATOR_PRESETS_FILE", file.path, 1)
        let mine = model.presets
        model.presets.brand = nil
        defer {
            model.presets = mine
            unsetenv("DEMO_ANIMATOR_PRESETS_FILE")
            try? FileManager.default.removeItem(at: file)
        }
        model.style.deviceSize = .pro
        AgentBridge.shared.testModels = [model]
        let brand: [String: Any] = ["project": "live:\(model.agentID)", "save_brand": true, "brand_name": "Acme", "brand_color": "#22AA55"]
        let no = try await callBridge("set_style", args: brand.merging(["hand_both": true]) { $1 })
        XCTAssertEqual(no["ok"] as? Bool, false, "\(no)")
        XCTAssertNil(model.presets.brand)
        // Kept with a step that is made, and with nothing else to change.
        let yes = try await callBridge("set_style", args: brand.merging(["hand": "light"]) { $1 })
        XCTAssertEqual(yes["ok"] as? Bool, true, "\(yes)")
        XCTAssertEqual(model.presets.brand?.name, "Acme")
        let alone = try await callBridge("set_style", args: brand.merging(["brand_name": "Other"]) { $1 })
        XCTAssertEqual(alone["ok"] as? Bool, true, "\(alone)")
        XCTAssertEqual(model.presets.brand?.name, "Other")
    }

    func testSetStyleCustomFinishNotchGradingChromeOuterVideoAndCustomSizeOverBridge() async throws {
        let model = try await makeLoadedModel(duration: 8)
        let cover = try makeTempStill(width: 140, height: 204)
        AgentBridge.shared.testModels = [model]
        let proj = "live:\(model.agentID)"

        let reply = try await callBridge("set_style", args: [
            "project": proj,
            "width": 1200,
            "height": 900,
            "device_color": "#22AA55",
            "hide_notch": true,
            "key_light": 0.7,
            "screen_sharpen": 0.9,
            "exposure": 0.5,
            "contrast": 1.2,
            "saturation": 1.3,
            "status_bar": "light",
            "status_bar_time": "10:15",
            "browser_frame": "dark",
            "browser_url": "bezelcut.app",
            "menu_bar": true,
            "dock": true,
            "screen_padding": 0.08,
            "outer_video": cover.path,
            "outer_video_offset": 1.25,
        ])
        XCTAssertEqual(reply["ok"] as? Bool, true, "\(reply)")
        let res = try XCTUnwrap(reply["result"] as? [String: Any])
        XCTAssertEqual(model.aspect, .custom)
        XCTAssertEqual(model.customSize, CustomExportSize(width: 1200, height: 900))
        XCTAssertTrue(model.style.customFinish)
        XCTAssertEqual(model.style.customFinishColor.g, 0xAA / 255.0, accuracy: 0.01)
        XCTAssertTrue(model.style.hideNotch)
        XCTAssertFalse(model.style.keyLightAuto, "a level of its own takes over")
        XCTAssertEqual(model.style.keyLight, 0.7, accuracy: 0.01)
        XCTAssertEqual(model.style.screenSharpen, 0.9, accuracy: 0.01)
        XCTAssertEqual(model.style.gradeExposure, 0.5, accuracy: 0.01)
        XCTAssertEqual(model.style.gradeContrast, 1.2, accuracy: 0.01)
        XCTAssertEqual(model.style.gradeSaturation, 1.3, accuracy: 0.01)
        XCTAssertEqual(model.screenChrome.statusBar, .light)
        XCTAssertEqual(model.screenChrome.statusBarTime, "10:15")
        XCTAssertEqual(model.screenChrome.browserFrame, .dark)
        XCTAssertEqual(model.screenChrome.browserURL, "bezelcut.app")
        XCTAssertTrue(model.screenChrome.menuBar)
        XCTAssertTrue(model.screenChrome.dock)
        XCTAssertEqual(model.screenChrome.screenPadding, 0.08, accuracy: 0.001)
        XCTAssertEqual(model.style.deviceSize, .duo)
        XCTAssertEqual(model.outerVideo?.path, cover.path)
        XCTAssertEqual(model.outerVideoOffset, 1.25, accuracy: 0.01)
        XCTAssertEqual(res["outer_video"] as? String, cover.path)

        // Clear outer_video via empty string.
        let cleared = try await callBridge("set_style", args: [
            "project": proj,
            "outer_video": "",
        ])
        XCTAssertEqual(cleared["ok"] as? Bool, true, "\(cleared)")
        XCTAssertNil(model.outerVideo)

        // Fade & Dip-to-Black transitions via edit_timeline op: ending.
        let ending = try await callBridge("edit_timeline", args: [
            "project": proj,
            "op": "ending",
            "entrance": "dip-to-black",
            "exit": "fade",
        ])
        XCTAssertEqual(ending["ok"] as? Bool, true, "\(ending)")
        XCTAssertEqual(model.entrance, .dipToBlack)
        XCTAssertEqual(model.exitMove, .fade)
    }
}
