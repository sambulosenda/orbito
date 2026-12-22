import AVFoundation
@testable import AnimatorKit
import CoreGraphics
import ImageIO
import XCTest

final class NewFeaturesTests: XCTestCase {
    // MARK: - OutputAspect & CustomExportSize

    func testNewAspectsAndCustomSizeDimensionsAreEvenAndAccurate() {
        XCTAssertEqual(OutputAspect.ultrawide.size(.hd1080).width, 2520)
        XCTAssertEqual(OutputAspect.ultrawide.size(.hd1080).height, 1080)
        XCTAssertEqual(OutputAspect.ultrawide.size(.uhd4k).width, 3840)
        XCTAssertEqual(OutputAspect.ultrawide.size(.uhd4k).height, 1646)
        XCTAssertEqual(OutputAspect.classic.size(.hd1080).width, 1440)
        XCTAssertEqual(OutputAspect.classic.size(.hd1080).height, 1080)
        XCTAssertEqual(OutputAspect.photo.size(.hd1080).width, 1620)
        XCTAssertEqual(OutputAspect.photo.size(.hd1080).height, 1080)
        XCTAssertEqual(OutputAspect.portrait34.size(.hd1080).width, 1080)
        XCTAssertEqual(OutputAspect.portrait34.size(.hd1080).height, 1440)
        XCTAssertEqual(OutputAspect.portrait23.size(.hd1080).width, 1080)
        XCTAssertEqual(OutputAspect.portrait23.size(.hd1080).height, 1620)
        XCTAssertEqual(OutputAspect.appStore1920x886.size(.uhd4k).width, 1920)
        XCTAssertEqual(OutputAspect.appStore1920x886.size(.uhd4k).height, 886)
        XCTAssertTrue(OutputAspect.appStore1920x886.isAppStore)
        XCTAssertTrue(OutputAspect.appStore1920x886.isWide())
        XCTAssertEqual(OutputAspect.appStoreIPhone.size(.hd1080).width, 1290)
        XCTAssertEqual(OutputAspect.appStoreIPhone.size(.hd1080).height, 2796)
        XCTAssertFalse(OutputAspect.appStoreIPhone.isAppStore)
        XCTAssertTrue(OutputAspect.appStoreIPhone.isAppStoreScreenshot)
        XCTAssertTrue(OutputAspect.appStoreIPhone.isFixedSize)
        XCTAssertEqual(OutputAspect.appStoreIPad.size(.hd1080).width, 2064)
        XCTAssertEqual(OutputAspect.appStoreIPad.size(.hd1080).height, 2752)
        XCTAssertEqual(OutputAspect.appStoreMac.size(.hd1080).width, 2880)
        XCTAssertEqual(OutputAspect.appStoreMac.size(.hd1080).height, 1800)

        // CustomExportSize clamps to [320, 3840] and enforces even integers.
        let clamped = CustomExportSize(width: 111, height: 5001)
        XCTAssertEqual(clamped.width, 320)
        XCTAssertEqual(clamped.height, 3840)
        let odd = CustomExportSize(width: 1201, height: 903)
        XCTAssertEqual(odd.width, 1200)
        XCTAssertEqual(odd.height, 902)
        let resolved = OutputAspect.custom.size(.uhd4k, custom: odd)
        XCTAssertEqual(resolved.width, 1200)
        XCTAssertEqual(resolved.height, 902)
        XCTAssertTrue(OutputAspect.custom.isWide(custom: odd))
        XCTAssertFalse(OutputAspect.custom.isWide(custom: CustomExportSize(width: 800, height: 1200)))

        for aspect in OutputAspect.allCases {
            for tier in OutputPreset.allCases {
                let s = aspect.size(tier)
                XCTAssertEqual(s.width % 2, 0, "\(aspect) \(tier) width must be even")
                XCTAssertEqual(s.height % 2, 0, "\(aspect) \(tier) height must be even")
            }
        }
    }

    // MARK: - Style, TransitionKind & ProjectFile Codable Round-Trip & Backwards Compat

    func testNewStyleFieldsAndTransitionsRoundTripAndDecodeSafelyFromOlderProjects() throws {
        var style = defaultStyle
        style.screenSharpen = 0.85
        style.customFinish = true
        style.customFinishColor = Rgb(r: 0.15, g: 0.72, b: 0.35)
        style.hideNotch = true
        style.hand = 1
        style.handLeft = true
        style.gradeExposure = 0.6
        style.gradeContrast = 1.25
        style.gradeSaturation = 1.4

        var chrome = ScreenChrome()
        chrome.statusBar = .auto
        chrome.statusBarTime = "10:10"
        chrome.browserFrame = .dark
        chrome.browserURL = "example.com"
        chrome.menuBar = true
        chrome.dock = true
        chrome.screenPadding = 0.08

        var track = DeviceTrack(url: URL(fileURLWithPath: "/tmp/second.mp4"), duration: 5, start: 0)
        track.customFinish = true
        track.customFinishColor = Rgb(r: 0.8, g: 0.2, b: 0.4)
        track.hideNotch = true
        track.enter = .fade
        track.leave = .dipToBlack

        var file = ProjectFile(
            video: "/tmp/main.mp4",
            motion: .float,
            aspect: .custom,
            backgroundMode: .solid,
            color1: Rgb(r: 0.1, g: 0.1, b: 0.12),
            color2: Rgb(r: 0, g: 0, b: 0),
            style: style,
            audio: AudioSettings(),
            titles: [],
            cards: CardSettings(),
            shots: [],
            crop: CropSettings(),
            censors: [],
            touches: TouchSet(),
            edits: nil,
            trimStart: 0,
            trimEnd: 5,
            extraTracks: [track]
        )
        file.customSize = CustomExportSize(width: 1440, height: 900)
        file.screenChrome = chrome

        let decoded = try ProjectFile.decode(file.encoded())
        XCTAssertEqual(decoded.aspect, .custom)
        XCTAssertEqual(decoded.customSize, CustomExportSize(width: 1440, height: 900))
        XCTAssertEqual(decoded.style.screenSharpen, 0.85, accuracy: 0.001)
        XCTAssertTrue(decoded.style.customFinish)
        XCTAssertEqual(decoded.style.customFinishColor.g, 0.72, accuracy: 0.001)
        XCTAssertTrue(decoded.style.hideNotch)
        XCTAssertEqual(decoded.style.hand, 1)
        XCTAssertTrue(decoded.style.handLeft)
        XCTAssertEqual(decoded.style.gradeExposure, 0.6, accuracy: 0.001)
        XCTAssertEqual(decoded.style.gradeContrast, 1.25, accuracy: 0.001)
        XCTAssertEqual(decoded.style.gradeSaturation, 1.4, accuracy: 0.001)
        XCTAssertEqual(decoded.screenChrome, chrome)
        XCTAssertEqual(decoded.extraTracks?.first?.customFinish, true)
        XCTAssertEqual(decoded.extraTracks?.first?.hideNotch, true)
        XCTAssertEqual(decoded.extraTracks?.first?.enter, .fade)
        XCTAssertEqual(decoded.extraTracks?.first?.leave, .dipToBlack)

        let opts = decoded.renderOptions()
        XCTAssertEqual(opts.resolvedSize().width, 1440)
        XCTAssertEqual(opts.resolvedSize().height, 900)
        XCTAssertEqual(opts.screenChrome, chrome)

        // TransitionKind named round-trip
        XCTAssertEqual(TransitionKind.named("fade"), .fade)
        XCTAssertEqual(TransitionKind.named("dip-to-black"), .dipToBlack)

        // Legacy Style JSON without any new fields decodes with neutral defaults.
        let legacyData = Data("{\"deviceScale\":0.8}".utf8)
        let legacyStyle = try JSONDecoder().decode(Style.self, from: legacyData)
        XCTAssertEqual(legacyStyle.screenSharpen, defaultStyle.screenSharpen, accuracy: 0.001)
        XCTAssertFalse(legacyStyle.customFinish)
        XCTAssertFalse(legacyStyle.hideNotch)
        XCTAssertEqual(legacyStyle.hand, 0)
        XCTAssertFalse(legacyStyle.handLeft)
        XCTAssertEqual(legacyStyle.gradeExposure, 0, accuracy: 0.001)
        XCTAssertEqual(legacyStyle.gradeContrast, 1, accuracy: 0.001)
        XCTAssertEqual(legacyStyle.gradeSaturation, 1, accuracy: 0.001)
        // (A project from before the keyboard's light looks as it did.)
        XCTAssertFalse(legacyStyle.keyLightAuto)
        XCTAssertEqual(legacyStyle.keyLight, 0)
    }

    func testKeyboardLightIsAutomaticInANewProjectAndSurvivesSaving() throws {
        func saved(_ s: Style) throws -> Style { try JSONDecoder().decode(Style.self, from: JSONEncoder().encode(s)) }
        XCTAssertTrue(defaultStyle.keyLightAuto)
        XCTAssertTrue(try saved(defaultStyle).keyLightAuto)
        var set = defaultStyle
        set.keyLightAuto = false
        set.keyLight = 0.4
        let back = try saved(set)
        XCTAssertFalse(back.keyLightAuto)
        XCTAssertEqual(back.keyLight, 0.4, accuracy: 0.001)
    }

    // MARK: - ScreenChrome Renderer

    func testScreenChromeStatusBarAutoInkAndDesktopViewportInset() throws {
        // Inactive chrome returns nil.
        XCTAssertNil(ChromeRenderer.render(ScreenChrome(), screenAspect: 0.5, poster: nil))

        // iOS status bar keeps full [0, 0, 1, 1] content rect and adapts ink to poster top brightness.
        let whitePoster = solidImage(width: 64, height: 128, r: 0.96, g: 0.96, b: 0.96)
        let blackPoster = solidImage(width: 64, height: 128, r: 0.05, g: 0.05, b: 0.05)
        XCTAssertGreaterThan(ChromeRenderer.topBandLuminance(of: whitePoster), 0.85)
        XCTAssertLessThan(ChromeRenderer.topBandLuminance(of: blackPoster), 0.15)

        var sb = ScreenChrome()
        sb.statusBar = .auto
        let onLight = try XCTUnwrap(ChromeRenderer.render(sb, screenAspect: 0.46, poster: whitePoster))
        let onDark = try XCTUnwrap(ChromeRenderer.render(sb, screenAspect: 0.46, poster: blackPoster))
        XCTAssertEqual(onLight.contentRect, [0, 0, 1, 1])
        XCTAssertNotEqual(onLight.rgba, onDark.rgba, "Auto status bar ink should differ between bright and dark screens")

        // Desktop chrome (browser + menu bar + dock + padding) insets contentRect and clears interior alpha.
        var desktop = ScreenChrome()
        desktop.browserFrame = .dark
        desktop.browserURL = "bezelcut.app"
        desktop.menuBar = true
        desktop.dock = true
        desktop.screenPadding = 0.06
        let rendered = try XCTUnwrap(ChromeRenderer.render(desktop, screenAspect: 16.0 / 10.0, poster: nil))
        XCTAssertGreaterThan(rendered.contentRect[0], 0.02)
        XCTAssertGreaterThan(rendered.contentRect[1], 0.08)
        XCTAssertLessThan(rendered.contentRect[2], 0.96)
        XCTAssertLessThan(rendered.contentRect[3], 0.85)

        // Centre of contentRect must be transparent (alpha == 0) so the video shows through;
        // top edge (menu bar) must be opaque.
        let w = Int(rendered.width), h = Int(rendered.height)
        let cx = Int((rendered.contentRect[0] + rendered.contentRect[2] * 0.5) * Float(w))
        let cy = Int((rendered.contentRect[1] + rendered.contentRect[3] * 0.5) * Float(h))
        let centerAlpha = rendered.rgba[(cy * w + cx) * 4 + 3]
        let topAlpha = rendered.rgba[(4 * w + w / 2) * 4 + 3]
        XCTAssertEqual(centerAlpha, 0, "Content viewport inside desktop chrome must be cleared transparent")
        XCTAssertGreaterThan(topAlpha, 160, "Menu bar at top must be rendered opaque/translucent")
    }

    func testScreenChromeDesktopPictureFillsTheDesktopAndAMissingOneFallsBackToTheGradient() throws {
        var chrome = ScreenChrome()
        chrome.menuBar = true
        chrome.dock = true
        let gradient = try XCTUnwrap(ChromeRenderer.render(chrome, screenAspect: 1.54, poster: nil))

        // A picture that can't be read draws the gradient, as if none were chosen.
        chrome.screenBackdrop = .image
        chrome.screenBackdropImage = "/nowhere/missing.jpg"
        let missing = try XCTUnwrap(ChromeRenderer.render(chrome, screenAspect: 1.54, poster: nil))
        XCTAssertEqual(missing.contentRect, gradient.contentRect)
        XCTAssertEqual(Array(missing.rgba.prefix(8)), Array(gradient.rgba.prefix(8)))

        // A red picture fills the desktop: the top-left corner (clear of the Apple menu) is red.
        let file = try scratchFolder(self).appendingPathComponent("red.png")
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(dest, solidImage(width: 64, height: 40, r: 0.9, g: 0.1, b: 0.1), nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        chrome.screenBackdropImage = file.path
        let red = try XCTUnwrap(ChromeRenderer.render(chrome, screenAspect: 1.54, poster: nil))
        let px = Array(red.rgba.prefix(4))
        XCTAssertGreaterThan(px[0], 200)
        XCTAssertLessThan(px[1], 60)
        // The window still ends above the Dock, and the picture changes nothing about the layout.
        XCTAssertEqual(red.contentRect, gradient.contentRect)

        // Round trip, and an older project without the key still decodes.
        let data = try JSONEncoder().encode(chrome)
        XCTAssertEqual(try JSONDecoder().decode(ScreenChrome.self, from: data), chrome)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json.removeValue(forKey: "screenBackdropImage")
        let older = try JSONDecoder().decode(ScreenChrome.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(older.screenBackdropImage)
    }

    // MARK: - End-to-End Custom Size, Range Export & New Style Render

    func testCustomSizeAndRangeExportWriteExactDimensionsAndFrameCount() async throws {
        let folder = try scratchFolder(self)
        let clip = folder.appendingPathComponent("clip.mp4")
        try await writeVideo(width: 1206, height: 2622, seconds: 2, to: clip) // 2.0 s @ 30 fps

        // 1. Custom 640×480 PNG with custom metallic finish, hideNotch, colour grade, and status bar.
        let pngOut = folder.appendingPathComponent("custom.png")
        var pngOpts = ExportOptions()
        pngOpts.aspect = .custom
        pngOpts.customSize = CustomExportSize(width: 640, height: 480)
        pngOpts.motion = .static
        pngOpts.style.customFinish = true
        pngOpts.style.customFinishColor = Rgb(r: 0.2, g: 0.65, b: 0.45)
        pngOpts.style.hideNotch = true
        pngOpts.style.gradeExposure = 0.25
        pngOpts.style.gradeContrast = 1.1
        pngOpts.style.gradeSaturation = 1.15
        pngOpts.screenChrome.statusBar = .light
        _ = try await Exporter().export(input: clip, output: pngOut, options: pngOpts)
        let img = try pixels(of: pngOut)
        XCTAssertEqual(img.width, 640)
        XCTAssertEqual(img.height, 480)

        // 2. Range export (`window = 0.5...1.0`) writes exactly 15 frames at 30 fps.
        let rangeOut = folder.appendingPathComponent("range.mp4")
        var rangeOpts = ExportOptions()
        rangeOpts.aspect = .custom
        rangeOpts.customSize = CustomExportSize(width: 640, height: 480)
        rangeOpts.codec = .h264
        rangeOpts.fps = 30
        rangeOpts.motion = .static
        rangeOpts.window = 0.5...1.0
        let stats = try await Exporter().export(input: clip, output: rangeOut, options: rangeOpts)
        XCTAssertEqual(stats.frames, 15)
        let dur = try await AVURLAsset(url: rangeOut).load(.duration).seconds
        XCTAssertEqual(dur, 0.5, accuracy: 0.05)
    }

    private func solidImage(width: Int, height: Int, r: CGFloat, g: CGFloat, b: CGFloat) -> CGImage {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: r, green: g, blue: b, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()!
    }
}
