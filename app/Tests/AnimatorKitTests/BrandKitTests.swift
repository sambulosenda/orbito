import AnimatorKit
import XCTest

final class BrandKitTests: XCTestCase {
    private func project() -> BrandedSettings {
        var headline = Title()
        headline.gradient = true
        var picture = Title()
        picture.image = URL(fileURLWithPath: "/tmp/shot.png")
        var cards = CardSettings()
        cards.name = "Already named"
        var face = DeviceTrack(url: URL(fileURLWithPath: "/tmp/me.mov"), duration: 4, start: 0)
        face.face = FaceCam()
        let device = DeviceTrack(url: URL(fileURLWithPath: "/tmp/tablet.mov"), duration: 4, start: 0)
        return BrandedSettings(titles: [headline, picture], cards: cards, callouts: [Callout(), Callout()],
                               captions: CaptionStyle(), style: ExportOptions().style, extraTracks: [face, device],
                               background: .auto, gradient: (Rgb(r: 0, g: 0, b: 0), Rgb(r: 0, g: 0, b: 0)))
    }

    private var kit: BrandKit {
        var k = BrandKit()
        k.name = "Pace"
        k.logo = URL(fileURLWithPath: "/tmp/pace.png")
        k.primary = Rgb(r: 0.1, g: 0.7, b: 0.4)
        k.accent = Rgb(r: 1, g: 0.4, b: 0.1)
        k.font = "Avenir Next"
        return k
    }

    /// Words take the font, pointers the accent, the background and cards the primary; what the
    /// project already says (a card's name, a picture) stays.
    func testApplyingPutsEveryPartInTheBrand() {
        let k = kit
        let before = project()
        let out = k.apply(to: before, length: 12)
        XCTAssertEqual(out.titles[0].font, "Avenir Next")
        XCTAssertEqual(out.titles[0].color2, k.accentColor, "a gradient title falls to the accent")
        XCTAssertEqual(out.titles[1].font, "SF Pro", "a picture has no words to set")
        XCTAssertEqual(out.cards.font, "Avenir Next")
        XCTAssertEqual(out.cards.logo, k.logo)
        XCTAssertEqual(out.cards.name, "Already named", "a name typed stays")
        XCTAssertEqual(out.cards.colors?.top, k.primary)
        XCTAssertEqual(out.captions.font, "Avenir Next")
        XCTAssertEqual(out.captions.highlightColor, k.accentColor)
        XCTAssertTrue(out.callouts.allSatisfy { $0.color == k.accentColor })
        XCTAssertEqual(out.style.rippleColor, k.accentColor)
        XCTAssertFalse(out.style.rippleAutoColor)
        XCTAssertEqual(out.extraTracks[0].face?.ring, k.accentColor, "the face cam's ring")
        XCTAssertEqual(out.extraTracks[1], before.extraTracks[1], "a device track is left as it was")
        XCTAssertEqual(out.background, .gradient)
        XCTAssertEqual(out.gradient.top, k.primary)
        // The bottom a deep shade of it: white words read on it.
        XCTAssertLessThan(Double(out.gradient.bottom.r + out.gradient.bottom.g + out.gradient.bottom.b),
                          Double(k.primary.r + k.primary.g + k.primary.b) * 0.3)
    }

    /// A picture or video someone chose for the background stays; an empty card name takes the kit's.
    func testAChosenBackgroundAndAnEmptyNameAreHandled() {
        var p = project()
        p.background = .image
        p.cards.name = ""
        let out = kit.apply(to: p, length: 12)
        XCTAssertEqual(out.background, .image)
        XCTAssertEqual(out.cards.name, "Pace")
    }

    /// The corner logo spans the video, and applying again replaces it rather than adding another.
    func testTheCornerLogoIsAddedOnce() {
        var k = kit
        k.logoInCorner = true
        let once = k.apply(to: project(), length: 12)
        let twice = k.apply(to: once, length: 12)
        let logos = twice.titles.filter { $0.image == k.logo }
        XCTAssertEqual(logos.count, 1)
        XCTAssertEqual(logos[0].start, 0)
        XCTAssertEqual(logos[0].duration, 12)
        XCTAssertGreaterThan(logos[0].x, 0.8)
        XCTAssertLessThan(logos[0].y, 0.2)
        k.logoInCorner = false
        XCTAssertTrue(k.apply(to: twice, length: 12).titles.allSatisfy { $0.image != k.logo }, "turned off, it goes")
    }

    /// The kit and the cards' font are saved; a project from before has SF Pro on its cards.
    func testTheKitAndTheCardsFontAreSaved() throws {
        let k = kit
        XCTAssertEqual(try JSONDecoder().decode(BrandKit.self, from: JSONEncoder().encode(k)), k)
        XCTAssertTrue(BrandKit().isEmpty)
        XCTAssertFalse(k.isEmpty)
        var cards = CardSettings()
        cards.font = "New York"
        XCTAssertEqual(try JSONDecoder().decode(CardSettings.self, from: JSONEncoder().encode(cards)).font, "New York")
        let plain = try JSONEncoder().encode(CardSettings())
        XCTAssertFalse(String(decoding: plain, as: UTF8.self).contains("font"), "the usual font isn't written")
        XCTAssertEqual(try JSONDecoder().decode(CardSettings.self, from: plain).font, "SF Pro")
    }

    /// A headline lined up on its left beside the device keeps its left edge as a wider font
    /// sets it, rather than growing back into the device.
    func testALeftAlignedTitleKeepsItsLeftEdge() {
        var p = project()
        p.titles[0].align = .left
        p.titles[0].x = 0.7
        var k = kit
        k.font = "Avenir Next"
        let frame = CGSize(width: 1920, height: 1080)
        let out = k.apply(to: p, length: 12, frame: frame)
        let left = { (t: Title) in t.x - Float(TitleRenderer.box(t, frame: frame).width) / 2 }
        XCTAssertEqual(left(out.titles[0]), left(p.titles[0]), accuracy: 0.002)
        XCTAssertNotEqual(out.titles[0].x, p.titles[0].x, "it moved to keep that edge")
        XCTAssertEqual(k.apply(to: project(), length: 12, frame: frame).titles[0].x, project().titles[0].x, "a centred one stays centred")
    }
}
