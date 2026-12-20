import AVFoundation
import AnimatorBindings
import AnimatorKit
import XCTest

/// The shadow's floor, distance and tint, the scene camera, and an audio clip's speed. The traps:
/// a project from before them must open as it was, a file can't push them out of range, and a
/// clip at another speed must take the time it should.
final class SceneOptionsTests: XCTestCase {
    func testAStyleSavedBeforeTheNewOptionsOpensAsItWas() throws {
        let old = #"{"cornerRadius":0.42,"deviceScale":0.78,"shadowOpacity":0.75}"#
        let s = try JSONDecoder().decode(Style.self, from: Data(old.utf8))
        XCTAssertFalse(s.shadowBelow)
        XCTAssertEqual(s.shadowDistance, 1)
        XCTAssertFalse(s.shadowTinted)
        XCTAssertEqual(s.cameraYawDeg, 0)
        XCTAssertEqual(s.cameraPitchDeg, 0)
        XCTAssertEqual(s.cameraDistance, 1)
        XCTAssertEqual(s.cameraLens, 1)
        XCTAssertEqual(s.stage, .none)
        // And a default style writes none of them, so its file reads the same as before.
        let written = String(decoding: try JSONEncoder().encode(defaultStyle), as: UTF8.self)
        for key in ["shadowBelow", "shadowDistance", "shadowTint", "cameraYawDeg", "cameraLens", "stage"] {
            XCTAssertFalse(written.contains(key), "\(key) is written for a default style")
        }
    }

    func testDeskStageAndStudioDisplaySurviveSaving() throws {
        for stage in Stage.allCases {
            for mood in StageMood.allCases {
                var s = defaultStyle
                s.stage = stage
                s.stageMood = mood
                s.stagePropMask = StageProp.peripherals.rawValue | StageProp.plant.rawValue
                s.deviceSize = .monitor
                let again = try JSONDecoder().decode(Style.self, from: JSONEncoder().encode(s))
                XCTAssertEqual(again.stage, stage)
                XCTAssertEqual(again.stageMood, mood)
                XCTAssertEqual(again.stagePropMask, s.stagePropMask)
                XCTAssertEqual(again.deviceSize, .monitor)
            }
        }
    }

    func testTheNewOptionsSurviveSavingAndAreKeptInRange() throws {
        var s = defaultStyle
        s.shadowBelow = true
        s.shadowDistance = 2
        s.shadowTinted = true
        s.shadowTint = Rgb(r: 0.2, g: 0.5, b: 1)
        s.cameraYawDeg = 170
        s.envBackground = true
        s.envPitchDeg = 20
        s.envContrast = 1.4
        s.studio = .halo
        s.cameraPitchDeg = 80
        s.cameraPanX = 0.25
        s.cameraLens = 1.6
        let again = try JSONDecoder().decode(Style.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(again, s)

        let bad = #"{"shadowDistance":1e30,"cameraYawDeg":-1e30,"cameraLens":0,"cameraDistance":1e9,"envContrast":99,"envPitchDeg":-400,"cameraPitchDeg":90}"#
        let clamped = try JSONDecoder().decode(Style.self, from: Data(bad.utf8))
        XCTAssertLessThanOrEqual(clamped.shadowDistance, 3)
        XCTAssertGreaterThanOrEqual(clamped.cameraYawDeg, -180)
        XCTAssertFalse(clamped.envBackground)
        XCTAssertLessThanOrEqual(clamped.envContrast, 4)
        XCTAssertGreaterThanOrEqual(clamped.envPitchDeg, -90)
        XCTAssertLessThanOrEqual(clamped.cameraPitchDeg, 85)
        XCTAssertEqual(Style.wrappedYaw(190), -170, accuracy: 1e-4)
        XCTAssertEqual(Style.wrappedYaw(-540), -180, accuracy: 1e-4)
        XCTAssertGreaterThanOrEqual(clamped.cameraLens, 0.4)
        XCTAssertLessThanOrEqual(clamped.cameraDistance, 3)
    }

    func testAnAudioClipSavedBeforeSpeedPlaysAtNormalSpeed() throws {
        let old = #"{"id":"6A1E2C9B-1D2E-4F00-9A00-000000000001","url":"file:///tmp/a.m4a","lane":0,"start":1,"sourceIn":0,"volume":0.8,"fadeIn":0,"fadeOut":0,"loop":false,"duck":false}"#
        let clip = try JSONDecoder().decode(AudioClip.self, from: Data(old.utf8))
        XCTAssertEqual(clip.speed, 1)
        XCTAssertEqual(clip.start, 1)
        let silly = try JSONDecoder().decode(AudioClip.self, from: Data(old.replacingOccurrences(of: "\"duck\":false", with: "\"duck\":false,\"speed\":1e30").utf8))
        XCTAssertLessThanOrEqual(silly.speed, 4)
    }

    func testAClipAtDoubleSpeedTakesHalfTheTime() async throws {
        let dir = try scratchFolder(self)
        let url = dir.appendingPathComponent("tone.caf")
        try writeTone(seconds: 4, to: url)
        var clip = AudioClip(url: url, lane: .effects, start: 0)
        clip.speed = 2
        var settings = AudioSettings()
        settings.clips = [clip]
        let built = try await AudioMixBuilder.build(recording: nil, start: 0, seconds: 10, settings: settings)
        let mix = try XCTUnwrap(built)
        let track = try XCTUnwrap(mix.composition.tracks(withMediaType: .audio).first)
        let played = track.timeRange.duration.seconds
        XCTAssertEqual(played, 2, accuracy: 0.05, "4 s of sound at 2x should take 2 s")
    }

    /// A few seconds of a sine tone.
    private func writeTone(seconds: Double, to url: URL) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
        let frames = AVAudioFrameCount(44_100 * seconds)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        let samples = buffer.floatChannelData![0]
        for i in 0..<Int(frames) { samples[i] = 0.3 * sin(Float(i) * 2 * .pi * 440 / 44_100) }
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        try file.write(from: buffer)
    }
}
