@testable import AnimatorKit
import CoreGraphics
import XCTest

final class MotionCardTests: XCTestCase {
    /// A stat reads as typed at the end, counting up from zero in its own format.
    func testAStatCountsUpInItsOwnFormat() {
        let users = StatCount("2,500+")
        XCTAssertEqual(users.prefix, "")
        XCTAssertEqual(users.suffix, "+")
        XCTAssertEqual(users.value, 2500)
        XCTAssertTrue(users.grouped)
        let frames = users.frames(count: 12)
        XCTAssertEqual(frames.first, "0+")
        XCTAssertEqual(frames.last, "2,500+")
        XCTAssertEqual(StatCount("99.9%").frames(count: 8).last, "99.9%")
        XCTAssertEqual(StatCount("$1.2M").frames(count: 8).last, "$1.2M")
        XCTAssertEqual(StatCount("10×").frames(count: 30).count, 11, "0 to 10: a step a number, no repeats")
        XCTAssertEqual(StatCount("Fast").frames(count: 8), ["Fast"])
    }

    /// New card settings are kept; a project from before opens with title cards on their colours.
    func testCardStylesAreSavedAndOlderCardsOpenAsTheyWere() throws {
        var c = CardSettings()
        c.intro = true
        c.introStyle = .features
        c.outroStyle = .endCard
        c.background = .scene
        c.features = ["Records in 3D", "Names taps"]
        c.statValue = "10×"
        c.statLabel = "faster"
        c.url = "orbitostudio.app"
        let back = try JSONDecoder().decode(CardSettings.self, from: JSONEncoder().encode(c))
        XCTAssertEqual(back, c)
        let old = try JSONDecoder().decode(CardSettings.self, from: Data(#"{"intro": true, "outro": false, "name": "Bezelcut", "tagline": "", "duration": 2.5}"#.utf8))
        XCTAssertEqual(old.introStyle, .title)
        XCTAssertEqual(old.background, .colours)
        XCTAssertTrue(old.features.isEmpty)
    }

    /// A card shows once it has what its style needs.
    func testACardShowsOnceItHasWhatItsStyleNeeds() {
        var c = CardSettings()
        c.intro = true
        c.introStyle = .features
        XCTAssertFalse(c.shows(.intro))
        c.features = ["  ", "Records in 3D"]
        XCTAssertTrue(c.shows(.intro))
        XCTAssertEqual(c.featureLines, ["Records in 3D"])
        c.introStyle = .stat
        XCTAssertFalse(c.shows(.intro))
        c.statValue = "2,500+"
        XCTAssertTrue(c.shows(.intro))
    }

    /// On the scene's background the device is out of the frame while a card is up.
    func testTheDeviceStaysOutOfTheFrameWhileACardIsOnTheScene() {
        var c = CardSettings()
        c.intro = true
        c.outro = true
        c.name = "Bezelcut"
        let timing = c.timing(content: 10)
        let colours = CardTiming.deviceShown(cards: c, timing: timing, end: nil)
        XCTAssertNil(colours.start)
        XCTAssertNil(colours.end)
        c.background = .scene
        let scene = CardTiming.deviceShown(cards: c, timing: timing, end: nil)
        XCTAssertEqual(scene.start, timing.lead)
        XCTAssertEqual(scene.end, timing.contentEnd)
        XCTAssertEqual(CardTiming.deviceShown(cards: c, timing: timing, end: 5).end, 5, "a device track taking over first")
    }

    /// A feature list ticks its lines in turn; a stat's number is a run of pictures, one after
    /// another; on the scene there's no card background layer.
    func testFeatureListsTickInTurnAndAStatCountsInSteps() {
        var c = CardSettings()
        c.intro = true
        c.name = "Bezelcut"
        c.introStyle = .features
        c.features = ["One", "Two", "Three"]
        c.background = .scene
        let frame = CGSize(width: 1280, height: 720)
        let layers = TitleRenderer.cardLayers(c, frame: frame, timing: c.timing(content: 10), palette: nil)
        XCTAssertFalse(layers.contains { $0.width > 100 && $0.size >= 0.99 }, "no full-frame background on the scene")
        let ticks = layers.filter { $0.animIn == .pop && $0.width == $0.height }
        XCTAssertEqual(ticks.count, 3)
        XCTAssertEqual(ticks.map(\.start), ticks.map(\.start).sorted())
        XCTAssertGreaterThan(ticks[2].start - ticks[0].start, 0.5)

        c.introStyle = .stat
        c.statValue = "2,500+"
        let stat = TitleRenderer.cardLayers(c, frame: frame, timing: c.timing(content: 10), palette: nil)
        XCTAssertGreaterThan(stat.count, 6, "a picture a step")
        let numbers = stat.sorted { $0.start < $1.start }
        for (a, b) in zip(numbers, numbers.dropFirst()) where b.start < numbers.last!.start {
            XCTAssertLessThanOrEqual(a.start, b.start)
        }
    }
}
