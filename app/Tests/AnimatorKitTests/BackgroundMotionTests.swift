@testable import AnimatorKit
import XCTest

final class BackgroundMotionTests: XCTestCase {
    /// Motion, its pace, grain and parallax are kept in the project, by name.
    func testBackgroundMotionIsSavedWithTheProject() throws {
        var style = defaultStyle
        style.bgMotion = .orbs
        style.bgMotionSpeed = 1.5
        style.bgGrain = 0.3
        style.bgParallax = 0.8
        let data = try JSONEncoder().encode(style)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["bgMotion"] as? String, "orbs")
        let back = try JSONDecoder().decode(Style.self, from: data)
        XCTAssertEqual(back.bgMotion, .orbs)
        XCTAssertEqual(back.bgMotionSpeed, 1.5)
        XCTAssertEqual(back.bgGrain, 0.3)
        XCTAssertEqual(back.bgParallax, 0.8)
    }

    /// A project from before the background moved opens as it was: still and flat to the
    /// camera. A flat background chosen since is kept flat (parallax 0 is written).
    func testAnOlderProjectOpensStillAndFlat() throws {
        let style = try JSONDecoder().decode(Style.self, from: Data(#"{"deviceScale": 0.8}"#.utf8))
        XCTAssertEqual(style.bgMotion, .none)
        XCTAssertEqual(style.bgParallax, 0)
        XCTAssertEqual(style.bgGrain, 0)
        var flat = defaultStyle
        flat.bgParallax = 0
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(flat)) as? [String: Any])
        XCTAssertEqual(json["bgParallax"] as? Double, 0)
        XCTAssertNil(json["bgMotion"], "no motion, nothing written")
    }

    /// Every motion, its intensity, whole-frame grain and the vignette are kept in the project.
    func testNewMotionsAndFinishesAreSavedWithTheProject() throws {
        for (name, motion) in BackgroundMotion.names where motion != .none {
            var style = defaultStyle
            style.bgMotion = motion
            style.bgMotionAmount = 1.4
            style.bgGrain = 0.2
            style.grainWholeFrame = true
            style.vignette = 0.45
            style.vignetteSoftness = 0.8
            let data = try JSONEncoder().encode(style)
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            XCTAssertEqual(json["bgMotion"] as? String, name)
            let back = try JSONDecoder().decode(Style.self, from: data)
            XCTAssertEqual(back.bgMotion, motion)
            XCTAssertEqual(back.bgMotionAmount, 1.4)
            XCTAssertEqual(back.grainWholeFrame, true)
            XCTAssertEqual(back.vignette, 0.45)
            XCTAssertEqual(back.vignetteSoftness, 0.8)
        }
    }

    /// A project from before these settings opens as it looked: motion as designed, grain on the
    /// background only, no vignette; and nothing is written for them while they're unchanged.
    func testAnOlderProjectOpensWithoutTheNewFinishes() throws {
        let style = try JSONDecoder().decode(Style.self, from: Data(#"{"bgMotion": "aurora", "bgGrain": 0.3}"#.utf8))
        XCTAssertEqual(style.bgMotionAmount, 1)
        XCTAssertFalse(style.grainWholeFrame)
        XCTAssertEqual(style.vignette, 0)
        XCTAssertEqual(style.vignetteSoftness, 0.5)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(style)) as? [String: Any])
        XCTAssertNil(json["bgMotionAmount"])
        XCTAssertNil(json["grainWholeFrame"])
        XCTAssertNil(json["vignette"])
    }

    /// An even background is pure white into the corners; without it they are darker, as they
    /// always were. It is kept with the project, and older ones open without it.
    func testAnEvenBackgroundIsWhiteIntoTheCorners() throws {
        var style = try JSONDecoder().decode(Style.self, from: Data("{}".utf8))
        XCTAssertFalse(style.bgEven)
        style.bgEven = true
        XCTAssertTrue(try JSONDecoder().decode(Style.self, from: JSONEncoder().encode(style)).bgEven)

        let folder = try scratchFolder(self)
        let input = folder.appendingPathComponent("in.png")
        try writePNG(testImage(width: 603, height: 1311), to: input)
        func corner(_ name: String, _ extra: [String]) throws -> [UInt8] {
            let out = folder.appendingPathComponent(name + ".png")
            let run = try runCLI([input.path, out.path, "--res", "1080p", "--preset", "static", "--bg", "solid", "--color1", "#FFFFFF"] + extra)
            XCTAssertEqual(run.status, 0, run.output)
            return Array(try pixels(of: out).bytes[0..<3])
        }
        XCTAssertEqual(try corner("even", ["--bg-even"]), [255, 255, 255])
        XCTAssertLessThan(try corner("usual", [])[0], 245)
    }

    /// Out-of-range intensity and vignette from a file are brought into range.
    func testNewFinishesAreClamped() throws {
        let style = try JSONDecoder().decode(Style.self, from: Data(#"{"bgMotion": "silk", "bgMotionAmount": 9, "vignette": -1, "vignetteSoftness": 4}"#.utf8))
        XCTAssertEqual(style.bgMotion, .silk)
        XCTAssertEqual(style.bgMotionAmount, 2)
        XCTAssertEqual(style.vignette, 0)
        XCTAssertEqual(style.vignetteSoftness, 1)
    }

    /// Nonsense from a file is brought into range.
    func testOutOfRangeValuesAreClamped() throws {
        let style = try JSONDecoder().decode(Style.self, from: Data(#"{"bgMotion": "aurora", "bgMotionSpeed": 40, "bgParallax": -2, "bgGrain": 9}"#.utf8))
        XCTAssertEqual(style.bgMotion, .aurora)
        XCTAssertEqual(style.bgMotionSpeed, 4)
        XCTAssertEqual(style.bgParallax, 0)
        XCTAssertEqual(style.bgGrain, 1)
    }

    /// Gradient styles, angle, image softening/darkening and media blend modes round-trip by name
    /// and default cleanly for older projects.
    func testGradientAndMediaBlendSettingsRoundTrip() throws {
        var style = defaultStyle
        style.bgGradient = .mesh
        style.bgGradientAngleDeg = -45
        style.bgImageBlur = 0.6
        style.bgImageDim = 0.35
        style.bgBlend = .softLight
        style.bgBlendColor = Rgb(r: 0.9, g: 0.25, b: 0.4)
        style.bgBlendOpacity = 0.7

        let data = try JSONEncoder().encode(style)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["bgGradient"] as? String, "mesh")
        XCTAssertEqual(json["bgBlend"] as? String, "soft-light")

        let back = try JSONDecoder().decode(Style.self, from: data)
        XCTAssertEqual(back.bgGradient, .mesh)
        XCTAssertEqual(back.bgGradientAngleDeg, -45)
        XCTAssertEqual(back.bgImageBlur, 0.6)
        XCTAssertEqual(back.bgImageDim, 0.35)
        XCTAssertEqual(back.bgBlend, .softLight)
        XCTAssertEqual(back.bgBlendColor.r, 0.9)
        XCTAssertEqual(back.bgBlendOpacity, 0.7)

        // Older projects omit these keys and decode cleanly with no blur/blend and linear gradient.
        let older = try JSONDecoder().decode(Style.self, from: Data(#"{"deviceScale": 0.8}"#.utf8))
        XCTAssertEqual(older.bgGradient, .linear)
        XCTAssertEqual(older.bgImageBlur, 0)
        XCTAssertEqual(older.bgImageDim, 0)
        XCTAssertEqual(older.bgBlend, .none)

        // Out-of-range values are clamped.
        let clamped = try JSONDecoder().decode(
            Style.self,
            from: Data(#"{"bgGradientAngleDeg": 999, "bgImageBlur": 5, "bgImageDim": 5, "bgBlendOpacity": -3}"#.utf8)
        )
        XCTAssertEqual(clamped.bgGradientAngleDeg, 180)
        XCTAssertEqual(clamped.bgImageBlur, 1)
        XCTAssertEqual(clamped.bgImageDim, 0.9)
        XCTAssertEqual(clamped.bgBlendOpacity, 0)
    }
}

final class AccentTests: XCTestCase {
    /// The accent is the strong colour on screen, however little of it there is; a grey screen has none.
    func testTheAccentIsTheStrongColourOnScreen() throws {
        func frame(_ fill: (Int, Int) -> (UInt8, UInt8, UInt8)) -> CGImage {
            let (w, h) = (100, 200)
            var px = [UInt8](repeating: 255, count: w * h * 4)
            for y in 0..<h { for x in 0..<w { let c = fill(x, y); let i = (y * w + x) * 4; (px[i], px[i + 1], px[i + 2]) = c } }
            let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            return ctx.makeImage()!
        }
        // A dark app with an orange card.
        let orange = accentColor(frame { x, y in (10..<90).contains(x) && (20..<70).contains(y) ? (252, 153, 61) : (18, 18, 20) })
        let o = try XCTUnwrap(orange)
        XCTAssertGreaterThan(o.r, 0.9); XCTAssertGreaterThan(o.g, 0.5); XCTAssertLessThan(o.b, 0.35)
        // A white window with a few small blue dots.
        let dots = accentColor(frame { x, y in (x % 25 < 3 && y % 40 < 3) ? (109, 124, 253) : (245, 245, 247) })
        let d = try XCTUnwrap(dots)
        XCTAssertGreaterThan(d.b, 0.9); XCTAssertLessThan(d.r, 0.6)
        // Greys only.
        XCTAssertNil(accentColor(frame { x, _ in let v = UInt8(40 + x); return (v, v, v) }))
    }
}
