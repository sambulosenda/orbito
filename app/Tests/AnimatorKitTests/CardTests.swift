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
}
