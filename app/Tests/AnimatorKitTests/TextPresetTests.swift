@testable import AnimatorKit
import AnimatorBindings
import XCTest

/// Text presets and the background options they need (lines, opacity, border, gradient fill).
/// The traps: a preset must never move, retime or reword a title; older titles and copied
/// styles must still read; and a `lines` background must really hug each line.
final class TextPresetTests: XCTestCase {
    func testBuiltInPresetsHaveUniqueIdsAndCanBeNamed() {
        let ids = TextPreset.builtIn.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "two presets share an id")
        XCTAssertGreaterThanOrEqual(ids.count, 15)
        for name in ["Headline", "Big Statement", "Subtitle", "Caption", "Label"] {
            XCTAssertNotNil(TextPreset.named(name), "the original preset \(name) is gone")
        }
        XCTAssertEqual(TextPreset.named("social caption")?.id, "social-caption")
        XCTAssertEqual(TextPreset.named("SOCIAL-CAPTION")?.name, "Social Caption")
    }

    func testAPresetChangesTheLookButNotTheWordsPlaceTimingOrLayer() throws {
        var t = Title()
        t.text = "Keep me"; t.x = 0.2; t.y = 0.8; t.start = 4; t.duration = 2; t.depth = .scene; t.rotation = 12
        let preset = try XCTUnwrap(TextPreset.named("gradient-pill"))
        preset.style.apply(to: &t, keepLayer: true)
        XCTAssertEqual(t.text, "Keep me")
        XCTAssertEqual(t.x, 0.2); XCTAssertEqual(t.y, 0.8)
        XCTAssertEqual(t.start, 4); XCTAssertEqual(t.duration, 2)
        XCTAssertEqual(t.depth, .scene)
        XCTAssertEqual(t.rotation, 12)
        XCTAssertEqual(t.background, .pill)
        XCTAssertTrue(t.backgroundGradient)
        XCTAssertTrue(preset.style.matches(t), "a title just given a preset doesn't show it as its preset")
        t.color = Rgb(r: 0, g: 1, b: 0)
        XCTAssertFalse(preset.style.matches(t), "a changed title still claims the preset")
    }

    func testEveryPresetGivesTheSameLookAppliedToAnyTitle() {
        // Applying must set everything, so a preset over a busy title looks as over a plain one.
        var busy = Title()
        busy.gradient = true; busy.stroke = true; busy.uppercase = true; busy.background = .lines
        busy.backgroundBorder = 0.1; busy.backgroundOpacity = 0.2; busy.tracking = 0.3; busy.gradientAngle = 33
        for p in TextPreset.builtIn {
            var a = Title(), b = busy
            p.style.apply(to: &a, keepLayer: true)
            p.style.apply(to: &b, keepLayer: true)
            XCTAssertEqual(TitleStyle(a), TitleStyle(b), "\(p.name) leaves some of the old look behind")
        }
    }

    func testTitlesAndStylesSavedBeforeTheNewOptionsReadWithTheOldLook() throws {
        let old = #"{"text":"Hi","background":"pill","shadow":true}"#
        let t = try JSONDecoder().decode(Title.self, from: Data(old.utf8))
        XCTAssertEqual(t.gradientAngle, 180)
        XCTAssertFalse(t.uppercase)
        XCTAssertEqual(t.backgroundOpacity, 1)
        XCTAssertEqual(t.backgroundCorner, 0.28)
        XCTAssertEqual(t.backgroundBorder, 0)
        XCTAssertFalse(t.backgroundGradient)
        XCTAssertTrue(t.plainBackground, "an old pill isn't drawn the old way")
        let again = try JSONDecoder().decode(Title.self, from: JSONEncoder().encode(t))
        XCTAssertEqual(again, t)

        // A style copied by an older build (no newer fields) still pastes.
        let copied = #"{"font":"SF Pro","weight":"bold","size":0.075,"color":{"r":1,"g":1,"b":1},"background":"box","backgroundColor":{"r":0,"g":0,"b":0},"stroke":false,"strokeColor":{"r":0,"g":0,"b":0},"shadow":true,"depth":"front","animIn":"rise","animOut":"fade"}"#
        let style = try JSONDecoder().decode(TitleStyle.self, from: Data(copied.utf8))
        var u = Title()
        u.backgroundBorder = 0.1
        style.apply(to: &u)
        XCTAssertEqual(u.background, .box)
        XCTAssertEqual(u.backgroundBorder, 0, "a missing field should mean the default")
    }

    func testCapitalsAreShownButTheWordsKeepTheirCase() {
        var t = Title()
        t.text = "Ship it"; t.uppercase = true
        XCTAssertEqual(t.shownText, "SHIP IT")
        XCTAssertEqual(t.text, "Ship it")
        let wide = TitleRenderer.box(t, frame: CGSize(width: 1920, height: 1080))
        t.uppercase = false
        XCTAssertGreaterThan(wide.width, TitleRenderer.box(t, frame: CGSize(width: 1920, height: 1080)).width)
    }

    func testALinesBackgroundHugsEachLine() throws {
        // A long line over a short one, centred: beside the short line there is no box.
        var t = Title()
        t.text = "A much longer first line\nShort"
        t.background = .lines; t.shadow = false
        t.backgroundColor = Rgb(r: 1, g: 0, b: 0)
        let pic = try XCTUnwrap(TitleRenderer.picture(t, shortSide: 1080, maxWidth: 1700, drawText: false))
        func alpha(_ x: Double, _ y: Double) -> UInt8 {
            let px = Int(Double(pic.width) * x), py = Int(Double(pic.height) * y)
            return pic.data[(py * pic.width + px) * 4 + 3]
        }
        XCTAssertGreaterThan(alpha(0.1, 0.25), 200, "the long line has no box")
        XCTAssertGreaterThan(alpha(0.5, 0.75), 200, "the short line has no box")
        XCTAssertEqual(alpha(0.1, 0.75), 0, "the box spreads beside the short line, as a single box would")
    }

    func testAnOutlineBadgeIsClearInsideAndDrawnAtItsEdge() throws {
        var t = Title()
        t.text = "New"
        t.background = .pill; t.backgroundOpacity = 0; t.backgroundBorder = 0.06; t.shadow = false
        let pic = try XCTUnwrap(TitleRenderer.picture(t, shortSide: 1080, maxWidth: 1700, drawText: false))
        let mid = pic.height / 2
        func alpha(_ x: Int) -> UInt8 { pic.data[(mid * pic.width + x) * 4 + 3] }
        let edge = (0..<pic.width).first { alpha($0) > 200 }
        XCTAssertNotNil(edge, "no border")
        XCTAssertEqual(alpha(pic.width / 2), 0, "the badge is filled")
    }

    func testGradientAnglesRunTheWayCSSDoes() {
        let r = CGRect(x: 0, y: 0, width: 200, height: 100)
        let (a, b) = TitleRenderer.gradientEnds(r, angle: 90)
        XCTAssertEqual(a.x, 0, accuracy: 0.001); XCTAssertEqual(b.x, 200, accuracy: 0.001)
        XCTAssertEqual(a.y, 50, accuracy: 0.001)
        let (c, d) = TitleRenderer.gradientEnds(r, angle: 0)
        XCTAssertEqual(c.y, 100, accuracy: 0.001, "0° should run bottom to top"); XCTAssertEqual(d.y, 0, accuracy: 0.001)
        let (e, f) = TitleRenderer.gradientEnds(r, angle: 180)
        XCTAssertEqual(e.y, 0); XCTAssertEqual(f.y, 100)
    }

    func testEveryPresetRenders() {
        for p in TextPreset.builtIn {
            var t = Title()
            t.text = "Two lines\nof words"
            p.style.apply(to: &t)
            XCTAssertNotNil(TitleRenderer.picture(t, shortSide: 1080, maxWidth: 1700), "\(p.name) draws nothing")
        }
    }
}
