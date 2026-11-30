@testable import AnimatorKit
import XCTest

/// A saved project as the renderer draws it (ProjectFile.renderOptions): what the app exports and
/// what the agent server renders and reviews come from the same file the same way.
final class ProjectFileTests: XCTestCase {
    private func project() -> ProjectFile {
        var title = Title()
        title.text = "Hello"
        var zoom = CameraShot(kind: .zoomToArea, start: 2)
        zoom.target = .camera
        var push = CameraShot(kind: .zoomToArea, start: 4)
        push.target = .device
        var audio = AudioSettings()
        audio.music = URL(fileURLWithPath: "/tmp/music.m4a")
        audio.clips = [AudioClip(url: URL(fileURLWithPath: "/tmp/voice.m4a"), lane: .voice, start: 1),
                       AudioClip(url: URL(fileURLWithPath: "/tmp/beat.m4a"), lane: .music, start: 0)]
        return ProjectFile(video: "/tmp/rec.mov", motion: .float, aspect: .portrait, backgroundMode: .gradient,
                           color1: Rgb(r: 1, g: 0, b: 0), color2: Rgb(r: 0, g: 0, b: 1), style: defaultStyle, audio: audio,
                           titles: [title], cards: CardSettings(), shots: [zoom, push], crop: CropSettings(), censors: [],
                           touches: TouchSet(), edits: nil, trimStart: 1.5, trimEnd: 9)
    }

    func testEverythingOnIsDrawn() {
        let o = project().renderOptions()
        XCTAssertEqual(o.aspect, .portrait)
        XCTAssertEqual(o.motion, .float)
        XCTAssertEqual(o.titles.map(\.text), ["Hello"])
        XCTAssertEqual(o.cameraShots.count, 2)
        XCTAssertEqual(o.audio.clips.count, 2)
        XCTAssertNotNil(o.audio.music)
        XCTAssertEqual(o.background, .gradient(top: Rgb(r: 1, g: 0, b: 0), bottom: Rgb(r: 0, g: 0, b: 1)))
        XCTAssertEqual(o.start, 1.5)
        XCTAssertEqual(o.end, 9)
    }

    func testRowsSwitchedOffAreLeftOut() {
        var f = project()
        f.offLanes = [.titles, .music, .device]
        let o = f.renderOptions()
        XCTAssertTrue(o.titles.isEmpty)
        XCTAssertNil(o.audio.music)
        XCTAssertEqual(o.audio.clips.map(\.lane), [.voice])
        XCTAssertEqual(o.cameraShots.map(\.isDevice), [false], "the camera's move stays, the device's goes")
    }

    func testABackgroundPictureThatIsGoneFallsBackToAutomatic() {
        var f = project()
        f.backgroundMode = .image
        XCTAssertEqual(f.renderOptions().background, .auto)
        f.backgroundImage = URL(fileURLWithPath: "/tmp/bg.png")
        XCTAssertEqual(f.renderOptions().background, .image(URL(fileURLWithPath: "/tmp/bg.png")))
    }

    /// What create_project writes (version 3, the background as a word) reads as a project.
    func testAProjectFromTheAgentServerReads() throws {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: project().encoded()) as? [String: Any])
        json["version"] = 3
        json["backgroundMode"] = "blur"
        let file = try ProjectFile.decode(JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(file.renderOptions().background, .blurredVideo)
    }

    /// The device is checked every quarter second but while it arrives and leaves.
    func testTheDeviceIsCheckedBetweenItsEntranceAndExit() {
        XCTAssertEqual(Review.deviceTimes(content: 3, entrance: true, exit: false), [1, 1.25, 1.5, 1.75, 2, 2.25, 2.5, 2.75, 3])
        XCTAssertEqual(Review.deviceTimes(content: 1, entrance: false, exit: false), [0, 0.25, 0.5, 0.75, 1])
        XCTAssertEqual(Review.deviceTimes(content: 3, entrance: true, exit: true).last ?? 0, 3 - Review.exitLength, accuracy: 0.25)
        XCTAssertTrue(Review.deviceTimes(content: 0.8, entrance: true, exit: false).isEmpty)
    }
}
