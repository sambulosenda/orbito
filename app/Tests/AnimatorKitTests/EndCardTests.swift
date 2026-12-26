@testable import AnimatorKit
import XCTest

/// The outro as an end card: the app's icon beside its name over the app, a line, the button.
final class EndCardTests: XCTestCase {
    private func cards(logo: URL) -> CardSettings {
        var c = CardSettings()
        c.outro = true
        c.outroStyle = .endCard
        c.background = .product
        c.name = "Pace"
        c.logo = logo
        c.outroLine = "Every run at a glance"
        c.outroTagline = "Download on the App Store"
        return c
    }

    private func icon() throws -> URL {
        let url = try scratchFolder(self).appendingPathComponent("icon.png")
        let ctx = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 1, green: 0.6, blue: 0.2, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        try writePNG(ctx.makeImage()!, to: url)
        return url
    }

    func testTheLineIsKept() throws {
        var c = CardSettings()
        c.outroLine = "Every run at a glance"
        let back = try JSONDecoder().decode(CardSettings.self, from: JSONEncoder().encode(c))
        XCTAssertEqual(back.outroLine, "Every run at a glance")
        XCTAssertEqual(back, c)
    }

    /// In a tall frame, over the app: the icon on the name's row, everything above the middle
    /// (the device eases low under it), the button on one line.
    func testOverTheAppTheIconSitsBesideTheName() throws {
        let frame = CGSize(width: 1080, height: 1920)
        let timing = CardTiming(content: 8, outro: 2.5)
        let layers = TitleRenderer.cardLayers(cards(logo: try icon()), frame: frame, timing: timing, palette: nil)
        let logo = try XCTUnwrap(layers.first { $0.width == $0.height && $0.pieces.isEmpty && $0.width < 400 })
        let name = try XCTUnwrap(layers.first { $0 != logo })
        XCTAssertEqual(logo.y, name.y, accuracy: 0.02, "one row")
        XCTAssertLessThan(logo.x, name.x)
        for l in layers { XCTAssertLessThan(l.y + l.size / 2, 0.5) }
        // The button is the widest layer and no taller than one line of its text.
        let pill = try XCTUnwrap(layers.max { $0.width < $1.width })
        XCTAssertLessThan(pill.size, 0.06)
    }

    /// A long name at a large text size, beside its icon in a tall frame: the two stay inside the
    /// frame (made 2026-12-18, "Bible Crossword" at text size 1.2 ran off both edges).
    func testALongNameBesideItsIconStaysInTheFrame() throws {
        var c = cards(logo: try icon())
        c.name = "Bible Crossword Challenge"
        c.textScale = CardSettings.textScales.upperBound
        let frame = CGSize(width: 1080, height: 1920)
        let layers = TitleRenderer.cardLayers(c, frame: frame, timing: CardTiming(content: 8, outro: 2.5), palette: nil)
        for l in layers {
            let half = l.size * Float(l.width) / Float(l.height) * Float(frame.height / frame.width) / 2
            XCTAssertGreaterThanOrEqual(l.x - half, 0.05)
            XCTAssertLessThanOrEqual(l.x + half, 0.95)
        }
    }

    /// Beside a device moved aside in a wide frame: the words keep to the free side.
    func testBesideTheDeviceTheWordsKeepToTheFreeSide() throws {
        var c = cards(logo: try icon())
        c.outroTagline = "Download free for Mac"
        let frame = CGSize(width: 1920, height: 1080)
        let layers = TitleRenderer.cardLayers(c, frame: frame, timing: CardTiming(content: 8, outro: 2.5),
                                              palette: nil, deviceSide: 0.15)
        let frameAspect: Float = 1080 / 1920
        let right = layers.map { layer -> Float in
            let halfWidth = layer.size * (Float(layer.width) / Float(layer.height)) * frameAspect * 0.5
            return layer.x + halfWidth
        }.max() ?? 1
        XCTAssertLessThanOrEqual(right, 0.08 + 0.32 + 0.005)
    }

    /// A wide window under the card in a wide frame drops until its top clears the button, where
    /// the fixed drop left the line and button over its title bar; a small device keeps that drop.
    func testOverTheAppTheDeviceDropsClearOfTheWords() throws {
        let c = cards(logo: try icon())
        let frame = CGSize(width: 1920, height: 1080)
        let timing = c.timing(content: 8)
        let bottom = TitleRenderer.card(c, .outro, colors: (Rgb(r: 0, g: 0, b: 0), Rgb(r: 0, g: 0, b: 0)), frame: frame,
                                        start: timing.outroStart, end: timing.total, entering: true).map { $0.y + $0.size / 2 }.max()!
        let window = (top: Float(0.2), height: Float(0.7))
        let drop = try XCTUnwrap(c.productEnding(timing: timing, tall: false, device: window, frame: frame)?.keys[1].panY)
        XCTAssertGreaterThan(drop, CardSettings.productDrop.wide)
        XCTAssertGreaterThanOrEqual(window.top + drop * window.height - 0.04 * window.height, bottom, "its top under the words")
        let low = (top: Float(0.7), height: Float(0.25))
        XCTAssertEqual(c.productEnding(timing: timing, tall: false, device: low, frame: frame)?.keys[1].panY, CardSettings.productDrop.wide)
    }

    /// A device on a desk can't drop through it, and a phone's stand stays where it is: there the
    /// camera rises, as far as the device would have dropped.
    func testOnADeskTheCameraRisesUnderTheWords() throws {
        let c = cards(logo: try icon())
        let frame = CGSize(width: 1920, height: 1080)
        let timing = c.timing(content: 8)
        let standing = try XCTUnwrap(c.productStanding(timing: timing, tall: false, onDesk: true) { s in 0.2 - 0.7 * s.keys[1].panY })
        XCTAssertEqual(standing.top, 0.2, accuracy: 1e-4)
        XCTAssertEqual(standing.height, 0.7, accuracy: 1e-4)
        let shot = try XCTUnwrap(c.productEnding(timing: timing, tall: false, onDesk: true, device: standing, frame: frame))
        XCTAssertFalse(shot.isDevice, "nothing on the desk moves")
        let bottom = TitleRenderer.card(c, .outro, colors: (Rgb(r: 0, g: 0, b: 0), Rgb(r: 0, g: 0, b: 0)), frame: frame,
                                        start: timing.outroStart, end: timing.total, entering: true).map { $0.y + $0.size / 2 }.max()!
        XCTAssertGreaterThanOrEqual(0.2 - 0.7 * shot.keys[1].panY, bottom, "its top under the words")
        XCTAssertEqual(shot.keys[1].panY, shot.keys[2].panY, "held to the end")
    }

    /// Under an outro over the app the main device holds its last frame. On a desk the others do
    /// too: a phone that went would leave its stand empty.
    func testDevicesOnADeskStayUnderTheOutro() throws {
        var c = cards(logo: try icon())
        let timing = c.timing(content: 6)
        XCTAssertEqual(timing.deskHold(cards: c, onDesk: true), timing.tail)
        XCTAssertEqual(timing.deskHold(cards: c, onDesk: false), 0)
        c.background = .colours
        XCTAssertEqual(timing.deskHold(cards: c, onDesk: true), 0, "a card of its own covers them")
    }

    /// A card over a desk has its words on the wall, not on the background the desk hides: dark on
    /// a pale wall whatever that background, white on a dark one.
    func testWordsOverADeskReadOnItsWall() throws {
        var c = cards(logo: try icon())
        c.logo = nil
        let timing = c.timing(content: 6)
        let night = (Rgb(r: 0.05, g: 0.05, b: 0.1), Rgb(r: 0, g: 0, b: 0)), day = (Rgb(r: 1, g: 1, b: 1), Rgb(r: 0.9, g: 0.9, b: 0.9))
        // How light the words are: their colour where they're solid.
        func light(_ desk: Stage, _ palette: (Rgb, Rgb)) throws -> Double {
            let words = try XCTUnwrap(TitleRenderer.cardLayers(c, frame: CGSize(width: 960, height: 540), timing: timing, palette: palette, desk: desk).first)
            let px = [UInt8](words.rgba)
            let solid = stride(from: 0, to: px.count, by: 4).filter { px[$0 + 3] > 250 }.map { Double(px[$0]) / 255 }
            return solid.reduce(0, +) / Double(max(1, solid.count))
        }
        XCTAssertLessThan(try light(.oak, night), 0.3)
        XCTAssertLessThan(try light(.concrete, night), 0.3)
        XCTAssertGreaterThan(try light(.walnut, day), 0.8)
        XCTAssertGreaterThan(try light(.none, night), 0.8, "off a desk, by the background as before")
        XCTAssertLessThan(try light(.none, day), 0.3)
    }

    /// Where the device stands is measured with the ending on at two drops: a laptop, whose body
    /// reaches down past the lid the drop is counted in, still drops clear of the words.
    func testHowFarADropMovesTheDeviceIsMeasured() throws {
        let c = cards(logo: try icon())
        let timing = c.timing(content: 8)
        // The device's top at the end: 0.35 of the frame with no drop, 0.3 lower for each device
        // height dropped (a lid 0.3 tall, on a body measuring 0.6 with its base).
        let standing = try XCTUnwrap(c.productStanding(timing: timing, tall: false) { s in 0.35 + 0.3 * s.keys[1].panY })
        XCTAssertEqual(standing.height, 0.3, accuracy: 1e-4)
        XCTAssertEqual(standing.top, 0.35 + 0.3 * 0.04, accuracy: 1e-4, "measured with the ending's zoom on")
        XCTAssertNil(c.productStanding(timing: timing, tall: false) { _ in 0.4 }, "a drop that doesn't move it: nothing to go by")
    }
}
