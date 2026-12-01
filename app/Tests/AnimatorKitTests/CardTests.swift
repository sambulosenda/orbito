import AVFoundation
import AnimatorKit
import XCTest

/// Intro and outro cards play before and after the video. The trap these guard: they used to be
/// laid over it, hiding its first and last seconds (and the zooms there) and keeping the length.
final class CardTests: XCTestCase {
    private func cards(intro: Bool = true, outro: Bool = true) -> CardSettings {
        var c = CardSettings()
        c.intro = intro
        c.outro = outro
        c.name = "Northwind"
        return c
    }

    func testTheCardsAddToTheLengthAndTheVideoStartsAsTheIntroLeaves() {
        let t = cards().timing(content: 10)
        XCTAssertEqual(t.lead, 2.5 - CardTiming.introOverlap, accuracy: 1e-9)
        XCTAssertEqual(t.tail, 3 - CardTiming.outroOverlap, accuracy: 1e-9)
        XCTAssertEqual(t.total, t.lead + 10 + t.tail, accuracy: 1e-9)
        XCTAssertEqual(t.outroStart, t.lead + 10 - CardTiming.outroOverlap, accuracy: 1e-9)
        XCTAssertEqual(cards(intro: false, outro: false).timing(content: 10).total, 10, accuracy: 1e-9)
    }

    func testACardWithNothingOnItIsLeftOut() {
        var c = cards()
        c.name = " "
        XCTAssertFalse(c.shows(.intro))
        XCTAssertEqual(c.timing(content: 5).total, 5, accuracy: 1e-9, "a blank card still took time")
        c.logo = URL(fileURLWithPath: "/tmp/logo.png")
        XCTAssertTrue(c.shows(.intro))
        c.layout = .textOnly
        XCTAssertFalse(c.shows(.intro), "Text Only hides the logo, so the card has nothing on it")
    }

    func testTheOutroHasItsOwnWordsAndFallsBackToTheIntrosName() {
        var c = cards()
        c.tagline = "Plan less."
        c.outroTagline = "Download on the App Store"
        XCTAssertEqual(c.words(.outro).name, "Northwind")
        XCTAssertEqual(c.words(.outro).line, "Download on the App Store")
        c.outroName = "Northwind Pro"
        XCTAssertEqual(c.words(.outro).name, "Northwind Pro")
        XCTAssertEqual(c.words(.intro).line, "Plan less.")
    }

    func testAnOlderProjectsOutroKeepsWhatItShowed() throws {
        // Saved before the outro had its own words and length.
        let json = #"{"intro":false,"outro":true,"name":"Northwind","tagline":"Plan less.","duration":4}"#
        let c = try JSONDecoder().decode(CardSettings.self, from: Data(json.utf8))
        XCTAssertEqual(c.outroTagline, "Plan less.")
        XCTAssertEqual(c.outroDuration, 4)
        let again = try JSONDecoder().decode(CardSettings.self, from: JSONEncoder().encode(c))
        XCTAssertEqual(again, c)
    }

    func testAnExportWithCardsRunsTheirLengthPastTheVideo() async throws {
        let folder = try scratchFolder(self)
        let clip = folder.appendingPathComponent("clip.mp4")
        try await writeVideo(width: 600, height: 1300, seconds: 2, to: clip)
        let output = folder.appendingPathComponent("cards.mp4")
        var options = ExportOptions()
        options.preset = .hd1080
        options.codec = .h264
        options.fps = 30
        options.motion = .static
        options.cards = cards()
        _ = try await Exporter().export(input: clip, output: output, options: options)
        let seconds = try await AVURLAsset(url: output).load(.duration).seconds
        XCTAssertEqual(seconds, options.cards.timing(content: 2).total, accuracy: 0.05)
    }

    /// An outro over the app keeps the device (it isn't taken out of the frame), lowers it under
    /// the words in a tall frame, and in a wide frame with the device to one side puts the words
    /// on the free side and leaves the device where it is.
    func testAnOutroOverTheAppKeepsTheDeviceAndPutsTheWordsClearOfIt() throws {
        let folder = try scratchFolder(self)
        let logo = folder.appendingPathComponent("logo.png")
        try writePNG(testImage(width: 256, height: 256), to: logo)
        var c = cards()
        c.intro = false
        c.outro = true
        c.logo = logo
        c.background = .product
        let timing = c.timing(content: 8)
        XCTAssertFalse(c.onScene(.outro), "the device stays")
        XCTAssertNil(CardTiming.deviceShown(cards: c, timing: timing, end: nil).end)

        let tall = CGSize(width: 1080, height: 1920)
        let move = try XCTUnwrap(c.productEnding(timing: timing, tall: true))
        XCTAssertTrue(move.isDevice)
        XCTAssertEqual(move.start + timing.lead, timing.outroStart, accuracy: 1e-6)
        XCTAssertGreaterThan(move.keys.last?.panY ?? 0, 0.2, "eased low")
        let words = TitleRenderer.cardLayers(c, frame: tall, timing: timing, palette: nil)
        XCTAssertFalse(words.isEmpty)
        XCTAssertLessThan(words.map { $0.y + $0.size / 2 }.max() ?? 1, 0.45, "the lockup in the upper part of the frame")
        XCTAssertGreaterThanOrEqual(words.map { $0.y - $0.size / 2 }.min() ?? 0, Float(Review.socialBands.top), "below Reels' top band")

        let wide = CGSize(width: 1920, height: 1080)
        XCTAssertNil(c.productEnding(timing: timing, tall: false, deviceSide: 0.15), "beside: the device stays put")
        let beside = TitleRenderer.cardLayers(c, frame: wide, timing: timing, palette: nil, deviceSide: 0.15)
        XCTAssertLessThan(beside.map(\.x).max() ?? 1, 0.5, "on the free (left) side")
        XCTAssertNotNil(c.productEnding(timing: timing, tall: false, deviceSide: 0), "centred: lowered under the words")

        var other = c
        other.background = .colours
        XCTAssertNil(other.productEnding(timing: timing, tall: true))
    }
}
