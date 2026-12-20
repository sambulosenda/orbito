@testable import AnimatorKit
import XCTest

final class CaptionPresetTests: XCTestCase {
    private let words = ["Record", "your", "screen", "and", "ship", "a", "demo", "today"].enumerated().map {
        CaptionWord(text: $1, start: Double($0) * 0.3, end: Double($0) * 0.3 + 0.28) }
    private var cue: CaptionCue { CaptionCue(start: 0, end: 2.4, text: words.map(\.text).joined(separator: " "), words: words) }

    func testEveryPresetRenders() {
        for p in CaptionPreset.allCases {
            var s = CaptionStyle()
            p.apply(to: &s)
            let layers = CaptionRenderer.layers(track: CaptionTrack(cues: [cue], style: s), frame: CGSize(width: 1080, height: 1920),
                                                trimStart: 0, palette: nil)
            XCTAssertFalse(layers.isEmpty, p.rawValue)
            XCTAssertTrue(layers.allSatisfy { $0.rgba.contains { $0 != 0 } }, p.rawValue)
        }
    }

    func testPresetKeepsPlaceAndGroupingAndLooksTheSameWhateverCameBefore() {
        var busy = CaptionStyle()
        CaptionPreset.mono.apply(to: &busy)
        busy.position = .top
        busy.maxWordsPerCue = 3
        busy.glow = true
        busy.highlightBox = true
        var plain = CaptionStyle()
        for p in CaptionPreset.allCases {
            var a = busy, b = plain
            p.apply(to: &a)
            p.apply(to: &b)
            XCTAssertEqual(a.position, .top)
            XCTAssertEqual(a.maxWordsPerCue, 3)
            XCTAssertEqual(a.look, b.look, p.rawValue)
        }
        plain.position = .middle
        plain.takeLook(busy)
        XCTAssertEqual(plain.position, .middle)
        XCTAssertTrue(plain.glow)
    }

    func testOldCaptionStyleJSONReadsWithDefaults() throws {
        let old = #"{"preset":"editorial","font":"New York","weight":"semibold","size":0.044,"position":"lowerThird","#
            + #""textColor":{"r":1,"g":1,"b":1},"highlightColor":{"r":1,"g":0.8,"b":0.4},"highlightWords":false,"background":"none","#
            + #""backgroundColor":{"r":0,"g":0,"b":0},"stroke":false,"shadow":true,"anim":"rise","uppercase":false,"maxWordsPerCue":5}"#
        let s = try JSONDecoder().decode(CaptionStyle.self, from: Data(old.utf8))
        XCTAssertEqual(s.preset, .editorial)
        XCTAssertEqual(s.font, "New York")
        XCTAssertTrue(s.plainLook)
        let back = try JSONDecoder().decode(CaptionStyle.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back, s)
    }

    /// Per-line boxes: the second line's box is narrower, so beside it (inside the first line's
    /// width) is clear.
    func testLinesBackgroundHugsEachLine() throws {
        var s = CaptionStyle()
        CaptionPreset.socialLines.apply(to: &s)
        s.highlightWords = false
        let image = try XCTUnwrap(CaptionRenderer.image(style: s, words: ["Record your screen and ship a demo today, really"],
                                                        highlight: nil, shortSide: 1080, maxWidth: 700))
        let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let px = ctx.data!.assumingMemoryBound(to: UInt8.self)
        func alpha(_ x: Int, _ yFromTop: Int) -> UInt8 { px[(yFromTop * image.width + x) * 4 + 3] }
        // Somewhere in each half the first line's box is opaque near its left end...
        let topRow = (0..<image.height).first { y in (0..<image.width).contains { alpha($0, y) == 255 } }!
        let bottomRow = (0..<image.height).last { y in (0..<image.width).contains { alpha($0, y) == 255 } }!
        let topLeft = (0..<image.width).first { alpha($0, topRow + 4) == 255 }!
        let bottomLeft = (0..<image.width).first { alpha($0, bottomRow - 4) == 255 }!
        XCTAssertGreaterThan(bottomLeft, topLeft + 20, "the last line's box should start further in than the first's")
    }

    /// Karaoke: the spoken word's box moves from slice to slice.
    func testKaraokeBoxFollowsTheSpokenWord() {
        var s = CaptionStyle()
        CaptionPreset.karaoke.apply(to: &s)
        let layers = CaptionRenderer.layers(track: CaptionTrack(cues: [cue], style: s), frame: CGSize(width: 1080, height: 1920),
                                            trimStart: 0, palette: nil)
        XCTAssertEqual(layers.count, words.count)
        XCTAssertNotEqual(layers[0].rgba, layers[1].rgba)
    }

    func testSavedLookKeepsOnlyTheLook() {
        var s = CaptionStyle()
        CaptionPreset.neon.apply(to: &s)
        s.position = .top
        let saved = SavedCaptionLook(id: "mine-1", name: "Mine", style: s)
        XCTAssertEqual(saved.style.position, CaptionStyle().position)
        XCTAssertTrue(saved.style.glow)
    }
}
