import AnimatorBindings
import AppKit
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// On-screen UI chrome composited onto the device display in 3D space (rotates, reflects, and
/// moves with the device). All controls default to off so existing projects are unchanged.
public struct ScreenChrome: Codable, Equatable, Hashable, Sendable {
    public enum StatusBarStyle: String, CaseIterable, Codable, Hashable, Sendable {
        case off, auto, light, dark

        public var title: String {
            switch self {
            case .off: return "Off"
            case .auto: return "Auto"
            case .light: return "Light"
            case .dark: return "Dark"
            }
        }
    }

    public enum ChromeTheme: String, CaseIterable, Codable, Hashable, Sendable {
        case off, light, dark

        public var title: String {
            switch self {
            case .off: return "Off"
            case .light: return "Light"
            case .dark: return "Dark"
            }
        }
    }

    public enum ScreenBackdropStyle: String, CaseIterable, Codable, Hashable, Sendable {
        case gradient, solid, image

        public var title: String {
            switch self {
            case .gradient: return "Gradient"
            case .solid: return "Solid"
            case .image: return "Image"
            }
        }
    }

    /// Transparent iOS status bar overlay (`9:41`, signal, Wi-Fi, battery).
    public var statusBar: StatusBarStyle = .off
    /// Custom clock text shown in the status bar / menu bar (e.g. "9:41").
    public var statusBarTime: String = "9:41"
    /// A Safari window around the recording: traffic lights, toolbar buttons and the address field.
    public var browserFrame: ChromeTheme = .off
    /// Address shown in the browser URL pill.
    public var browserURL: String = "bezelcut.app"
    /// The macOS menu bar along the top of the screen, drawn over the desktop as macOS draws it.
    public var menuBar: Bool = false
    /// The macOS Dock along the bottom of the screen, with this Mac's icons for Apple's apps.
    public var dock: Bool = false
    /// Inner desktop padding around the recording (`0` edge-to-edge .. `0.16`).
    public var screenPadding: Float = 0
    /// Desktop wallpaper style shown behind padded / menu-bar / dock chrome.
    public var screenBackdrop: ScreenBackdropStyle = .gradient
    public var screenBackdropColor1: Rgb = Rgb(r: 0.72, g: 0.80, b: 0.96)
    public var screenBackdropColor2: Rgb = Rgb(r: 0.86, g: 0.80, b: 0.95)
    /// The picture file the desktop shows when `screenBackdrop` is `.image` (the gradient, if
    /// it can't be read).
    public var screenBackdropImage: String?
    /// The app whose name and menus the menu bar shows when there is no browser window (with
    /// one it is Safari): the recorded app's name. Finder, when nil or empty.
    public var menuBarApp: String?

    public init() {}

    /// True when any on-screen chrome layer should be rendered.
    public var isActive: Bool {
        statusBar != .off || browserFrame != .off || menuBar || dock || screenPadding > 0.001
    }

    /// True when any desktop-style chrome insets or frames the recording.
    public var hasDesktopChrome: Bool {
        browserFrame != .off || menuBar || dock || screenPadding > 0.001
    }
}

/// Premultiplied sRGB RGBA8 overlay texture plus normalized `[x, y, w, h]` content viewport
/// uploaded straight to `FrameRenderer.setScreenChrome`.
public struct RenderedChrome: Sendable {
    public let width: UInt32
    public let height: UInt32
    public let rgba: Data
    public let contentRect: [Float]
}

/// CoreGraphics renderer for `ScreenChrome` overlays (iOS Status Bar + macOS Browser Frame,
/// Menu Bar, Dock, and Desktop Wallpaper/Padding).
public enum ChromeRenderer {
    /// Renders `chrome` at high resolution for `screenAspect` (`width / height`), or returns `nil`
    /// when nothing is active. `poster` is sampled when `statusBar == .auto` to pick crisp light
    /// or dark ink automatically.
    public static func render(_ chrome: ScreenChrome, screenAspect: Float, poster: CGImage?) -> RenderedChrome? {
        guard chrome.isActive else { return nil }
        let aspect = max(0.3, min(3.5, Double(screenAspect.isFinite ? screenAspect : 0.5)))
        let longEdge: Double = 2048
        let (w, h): (Int, Int) = aspect >= 1.0
            ? (Int(longEdge), max(64, Int((longEdge / aspect / 2).rounded()) * 2))
            : (max(64, Int((longEdge * aspect / 2).rounded()) * 2), Int(longEdge))

        let bytesPerRow = w * 4
        var data = Data(count: bytesPerRow * h)
        let contentRect: [Float] = data.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress,
                  let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let ctx = CGContext(data: base, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: bytesPerRow, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                return [0, 0, 1, 1]
            }
            // Top-left origin matching WGSL UV (0,0 = top-left, 1,1 = bottom-right).
            ctx.translateBy(x: 0, y: CGFloat(h))
            ctx.scaleBy(x: 1, y: -1)
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)
            ctx.setAllowsFontSmoothing(true)

            let W = CGFloat(w), H = CGFloat(h)
            let darkUI = chrome.browserFrame != .light
            var content = CGRect(x: 0, y: 0, width: W, height: H)

            if chrome.hasDesktopChrome {
                // One macOS point, on a 14-inch MacBook Pro at its default 1512 x 982 scaling: the
                // menu bar, Dock and toolbar are sized in these, so they sit as they do on a real one.
                let pt = min(H / 982, W / 1512)
                // As deep as the notch (7 mm of a 196 mm screen), which the menu bar sits beside.
                let menuH: CGFloat = chrome.menuBar ? round(35 * pt) : 0
                // The Dock's bar (65 pt) and its gap to the screen's edge. It floats over the foot of
                // the window, as on a Mac: Padding of 8% or more lifts the window clear of it.
                let dockH: CGFloat = chrome.dock ? round(72 * pt) : 0
                let padFrac = CGFloat(min(max(chrome.screenPadding, 0), 0.16))
                let padY = round(H * padFrac)
                let padX = round(H * padFrac)
                let minPadForDesktop: CGFloat = (chrome.menuBar || chrome.dock) && padFrac < 0.015 ? round(H * 0.022) : 0
                let insetX = max(padX, minPadForDesktop)
                let insetTop = menuH + max(padY, minPadForDesktop)
                let insetBottom = max(padY, minPadForDesktop)
                let windowRect = CGRect(
                    x: insetX,
                    y: insetTop,
                    width: max(W * 0.25, W - insetX * 2),
                    height: max(H * 0.25, H - insetTop - insetBottom)
                )
                let titleH: CGFloat = chrome.browserFrame != .off ? max(28, round(52 * pt)) : 0
                let videoRect = CGRect(
                    x: windowRect.minX,
                    y: windowRect.minY + titleH,
                    width: windowRect.width,
                    height: max(H * 0.2, windowRect.height - titleH)
                )
                content = videoRect

                let hasExposedWallpaper = insetX > 0.5 || insetTop > 0.5 || insetBottom > 0.5
                // A window with a toolbar has rounder corners than a plain one (20 pt to 16).
                let windowRadius = round((chrome.browserFrame != .off ? 20 : 16) * pt)
                // How bright the wallpaper is behind the menu bar and behind the Dock: the menu
                // bar's ink and (with no browser window to follow) the Dock's glass suit it.
                var topLuminance: Float = 0.2, bottomLuminance: Float = 0.2
                if hasExposedWallpaper {
                    drawWallpaper(ctx: ctx, size: CGSize(width: W, height: H), chrome: chrome)
                    topLuminance = bandLuminance(base, width: w, bytesPerRow: bytesPerRow, rows: 0..<max(4, Int(menuH)))
                    bottomLuminance = bandLuminance(base, width: w, bytesPerRow: bytesPerRow, rows: max(0, h - max(4, Int(dockH)))..<h)
                    // Soft window elevation shadow on the desktop wallpaper.
                    let radius = windowRadius
                    ctx.saveGState()
                    // (A shadow's offset is in the bitmap's own space, y up, whatever the CTM: down is negative.)
                    ctx.setShadow(offset: CGSize(width: 0, height: -round(16 * pt)),
                                  blur: round(38 * pt),
                                  color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.34))
                    ctx.setFillColor(CGColor(srgbRed: 0.08, green: 0.08, blue: 0.10, alpha: 1))
                    ctx.addPath(CGPath(roundedRect: windowRect, cornerWidth: radius, cornerHeight: radius, transform: nil))
                    ctx.fillPath()
                    ctx.restoreGState()
                }

                let cornerR: CGFloat = hasExposedWallpaper ? windowRadius : 0

                // Clear the content viewport cleanly (keeping rounded bottom corners when windowed).
                ctx.saveGState()
                if cornerR > 0 {
                    ctx.addPath(CGPath(roundedRect: windowRect, cornerWidth: cornerR, cornerHeight: cornerR, transform: nil))
                    ctx.clip()
                }
                ctx.setBlendMode(.clear)
                ctx.fill(videoRect)
                ctx.restoreGState()

                if chrome.browserFrame != .off {
                    drawBrowserToolbar(ctx: ctx, windowRect: windowRect, titleH: titleH, cornerR: cornerR,
                                       theme: chrome.browserFrame, urlText: chrome.browserURL)
                }

                // Subtle hairline border around the elevated window.
                if hasExposedWallpaper {
                    ctx.saveGState()
                    ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: darkUI ? 0.16 : 0.35))
                    ctx.setLineWidth(max(1.5, H * 0.0014))
                    ctx.addPath(CGPath(roundedRect: windowRect.insetBy(dx: 0.75, dy: 0.75),
                                       cornerWidth: cornerR, cornerHeight: cornerR, transform: nil))
                    ctx.strokePath()
                    ctx.restoreGState()
                }

                if chrome.menuBar {
                    let app = String((chrome.menuBarApp ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(28))
                    let menus = chrome.browserFrame != .off
                        ? ["Safari", "File", "Edit", "View", "History", "Bookmarks", "Window", "Help"]
                        : app.isEmpty ? ["Finder", "File", "Edit", "View", "Go", "Window", "Help"]
                        : [app, "File", "Edit", "View", "Window", "Help"]
                    drawMenuBar(ctx: ctx, width: W, height: menuH, pt: pt, lightInk: topLuminance < 0.6, menus: menus,
                                timeText: chrome.statusBarTime.isEmpty ? "9:41" : chrome.statusBarTime)
                }
                if chrome.dock {
                    // What the Dock's glass is over, blurred: the desktop, and the foot of the
                    // window with the recording in it (a still of it: the overlay is drawn once).
                    let size = CGSize(width: W, height: H)
                    let page = poster.flatMap { blurredCopy($0, width: 28) }
                    let footLuminance = page?.footLuminance ?? bottomLuminance
                    let darkDock = chrome.browserFrame == .dark || (chrome.browserFrame == .off && footLuminance < 0.45)
                    let windowPath = CGPath(roundedRect: windowRect, cornerWidth: cornerR, cornerHeight: cornerR, transform: nil)
                    drawDock(ctx: ctx, canvas: size, pt: pt, dark: darkDock, browserOpen: chrome.browserFrame != .off) { ctx in
                        if let desktop = blurredWallpaper(chrome) {
                            drawUpright(desktop, in: fillRect(for: desktop, in: size), ctx: ctx)
                        } else {
                            drawWallpaper(ctx: ctx, size: size, chrome: chrome)
                        }
                        ctx.saveGState()
                        ctx.addPath(windowPath)
                        ctx.clip()
                        if let page {
                            drawUpright(page.image, in: videoRect, ctx: ctx)
                        } else {
                            ctx.setFillColor(darkDock
                                ? CGColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 1)
                                : CGColor(srgbRed: 0.97, green: 0.97, blue: 0.97, alpha: 1))
                            ctx.fill(windowRect)
                        }
                        ctx.restoreGState()
                    }
                }
            }

            if chrome.statusBar != .off {
                let useLightInk: Bool
                switch chrome.statusBar {
                case .light: useLightInk = true
                case .dark: useLightInk = false
                case .auto: useLightInk = topBandLuminance(of: poster) < 0.56
                case .off: useLightInk = true
                }
                drawIOSStatusBar(ctx: ctx, width: W, height: H, lightInk: useLightInk,
                                 timeText: chrome.statusBarTime.isEmpty ? "9:41" : chrome.statusBarTime)
            }

            return [
                Float(content.minX / W),
                Float(content.minY / H),
                Float(content.width / W),
                Float(content.height / H),
            ]
        }

        return RenderedChrome(width: UInt32(w), height: UInt32(h), rgba: data, contentRect: contentRect)
    }

    // MARK: - Wallpaper

    /// The desktop picture, when the chrome has one that can be read.
    private static func wallpaperImage(_ chrome: ScreenChrome) -> CGImage? {
        guard chrome.screenBackdrop == .image, let path = chrome.screenBackdropImage, !path.isEmpty else { return nil }
        return systemImages.image("wallpaper:" + path) {
            guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
            return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 2560,
            ] as CFDictionary)
        }
    }

    /// The desktop picture blurred, which is what shows through the Dock's glass.
    private static func blurredWallpaper(_ chrome: ScreenChrome) -> CGImage? {
        guard let image = wallpaperImage(chrome), let path = chrome.screenBackdropImage else { return nil }
        return systemImages.image("wallpaper-blur:" + path) { blurredCopy(image, width: 40)?.image }
    }

    /// A picture shrunk to a few dozen pixels across: drawn back at full size it is the picture
    /// blurred. With it, how bright its foot (the bottom sixth) is.
    private static func blurredCopy(_ image: CGImage, width w: Int) -> (image: CGImage, footLuminance: Float)? {
        let h = max(8, Int((Double(w) * Double(image.height) / Double(max(1, image.width))).rounded()))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let small = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        small.interpolationQuality = .high
        small.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let made = small.makeImage(), let data = small.data else { return nil }
        return (made, bandLuminance(data, width: w, bytesPerRow: small.bytesPerRow, rows: (h - max(1, h / 6))..<h, step: 1))
    }

    /// Where a picture goes to fill a canvas of `size`, cropped evenly to its shape.
    private static func fillRect(for image: CGImage, in size: CGSize) -> CGRect {
        let scale = max(size.width / CGFloat(image.width), size.height / CGFloat(image.height))
        let w = CGFloat(image.width) * scale, h = CGFloat(image.height) * scale
        return CGRect(x: (size.width - w) * 0.5, y: (size.height - h) * 0.5, width: w, height: h)
    }

    private static func drawWallpaper(ctx: CGContext, size: CGSize, chrome: ScreenChrome) {
        let rect = CGRect(origin: .zero, size: size)
        if let image = wallpaperImage(chrome) {
            ctx.saveGState()
            ctx.clip(to: rect)
            drawUpright(image, in: fillRect(for: image, in: size), ctx: ctx)
            ctx.restoreGState()
            return
        }
        let c1 = CGColor(srgbRed: CGFloat(chrome.screenBackdropColor1.r),
                         green: CGFloat(chrome.screenBackdropColor1.g),
                         blue: CGFloat(chrome.screenBackdropColor1.b), alpha: 1)
        if chrome.screenBackdrop == .solid {
            ctx.setFillColor(c1)
            ctx.fill(rect)
            return
        }
        let c2 = CGColor(srgbRed: CGFloat(chrome.screenBackdropColor2.r),
                         green: CGFloat(chrome.screenBackdropColor2.g),
                         blue: CGFloat(chrome.screenBackdropColor2.b), alpha: 1)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        if let grad = CGGradient(colorsSpace: space, colors: [c1, c2] as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: size.width, y: size.height), options: [])
        }
        // Subtle luminous highlight orb for a rich macOS wallpaper feel.
        let glow1 = CGColor(srgbRed: min(1, CGFloat(chrome.screenBackdropColor1.r) + 0.25),
                            green: min(1, CGFloat(chrome.screenBackdropColor1.g) + 0.22),
                            blue: min(1, CGFloat(chrome.screenBackdropColor1.b) + 0.30), alpha: 0.35)
        let clear = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0)
        if let rad = CGGradient(colorsSpace: space, colors: [glow1, clear] as CFArray, locations: [0, 1]) {
            let center = CGPoint(x: size.width * 0.24, y: size.height * 0.22)
            ctx.drawRadialGradient(rad, startCenter: center, startRadius: 0,
                                   endCenter: center, endRadius: max(size.width, size.height) * 0.62, options: [])
        }
    }

    // MARK: - macOS Browser Chrome

    /// A Safari window's toolbar as macOS draws it now: the traffic lights, then glass capsules
    /// holding the sidebar button, back and forward, the address in the middle, share, and new
    /// tab with the tab overview.
    private static func drawBrowserToolbar(ctx: CGContext, windowRect: CGRect, titleH: CGFloat, cornerR: CGFloat,
                                           theme: ScreenChrome.ChromeTheme, urlText: String) {
        let dark = theme == .dark
        let u = titleH / 52 // one point of Safari's 52 pt toolbar
        let barRect = CGRect(x: windowRect.minX, y: windowRect.minY, width: windowRect.width, height: titleH)
        ctx.saveGState()
        if cornerR > 0 {
            ctx.addPath(CGPath(roundedRect: windowRect, cornerWidth: cornerR, cornerHeight: cornerR, transform: nil))
            ctx.clip()
        }
        ctx.setFillColor(dark
            ? CGColor(srgbRed: 0.118, green: 0.118, blue: 0.125, alpha: 1)
            : CGColor(srgbRed: 0.953, green: 0.953, blue: 0.957, alpha: 1))
        ctx.fill(barRect)

        // A faint line where the toolbar meets the page.
        ctx.setFillColor(dark
            ? CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.07)
            : CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.07))
        ctx.fill(CGRect(x: barRect.minX, y: barRect.maxY - max(1, u), width: barRect.width, height: max(1, u)))

        // Traffic lights (close / minimise / zoom).
        let midY = barRect.midY
        let dotD = 13 * u
        let pitch = 21 * u
        let startX = barRect.minX + 23 * u
        let lights: [(CGFloat, CGFloat, CGFloat)] = [
            (1.000, 0.373, 0.341),
            (0.996, 0.737, 0.180),
            (0.157, 0.784, 0.251),
        ]
        for (i, rgb) in lights.enumerated() {
            let cx = startX + CGFloat(i) * pitch
            let dotRect = CGRect(x: cx - dotD * 0.5, y: midY - dotD * 0.5, width: dotD, height: dotD)
            ctx.setFillColor(CGColor(srgbRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1))
            ctx.fillEllipse(in: dotRect)
            ctx.setStrokeColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.12))
            ctx.setLineWidth(max(1, 0.5 * u))
            ctx.strokeEllipse(in: dotRect)
        }

        let ink = dark ? CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.78) : CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.68)
        let dim = dark ? CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.30) : CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.26)
        let lightsEnd = startX + pitch * 2 + dotD * 0.5
        let itemH = 34 * u

        // A glass capsule, which the toolbar's buttons and the address sit on.
        func capsule(x: CGFloat, width: CGFloat) -> CGRect {
            let rect = CGRect(x: x, y: midY - itemH * 0.5, width: width, height: itemH)
            let path = CGPath(roundedRect: rect, cornerWidth: itemH * 0.5, cornerHeight: itemH * 0.5, transform: nil)
            ctx.saveGState()
            if !dark {
                ctx.setShadow(offset: CGSize(width: 0, height: -0.5 * u), blur: 3 * u,
                              color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.13))
            }
            ctx.setFillColor(dark ? CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.10) : CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            ctx.addPath(path)
            ctx.fillPath()
            ctx.restoreGState()
            ctx.setStrokeColor(dark ? CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.09) : CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.05))
            ctx.setLineWidth(max(1, 0.75 * u))
            ctx.addPath(path)
            ctx.strokePath()
            return rect
        }

        // The buttons either side of the address, on a window wide enough to hold them.
        let roomy = barRect.width >= 640 * u
        var leftEnd = lightsEnd + 14 * u
        var rightStart = barRect.maxX - 14 * u
        if roomy {
            let sidebar = capsule(x: lightsEnd + 16 * u, width: 44 * u)
            drawSymbol(["sidebar.left"], ctx: ctx, centerX: sidebar.midX, centerY: midY, pointSize: 15 * u, color: ink)
            let nav = capsule(x: sidebar.maxX + 8 * u, width: 72 * u)
            drawSymbol(["chevron.left"], ctx: ctx, centerX: nav.minX + nav.width * 0.30, centerY: midY, pointSize: 14 * u,
                       weight: .medium, color: ink)
            drawSymbol(["chevron.right"], ctx: ctx, centerX: nav.minX + nav.width * 0.70, centerY: midY, pointSize: 14 * u,
                       weight: .medium, color: dim)
            leftEnd = nav.maxX + 14 * u

            let tabs = capsule(x: barRect.maxX - 12 * u - 76 * u, width: 76 * u)
            drawSymbol(["plus"], ctx: ctx, centerX: tabs.minX + tabs.width * 0.30, centerY: midY, pointSize: 14 * u, color: ink)
            drawSymbol(["square.on.square"], ctx: ctx, centerX: tabs.minX + tabs.width * 0.70, centerY: midY, pointSize: 14 * u, color: ink)
            let share = capsule(x: tabs.minX - 8 * u - 40 * u, width: 40 * u)
            drawSymbol(["square.and.arrow.up"], ctx: ctx, centerX: share.midX, centerY: midY - 1 * u, pointSize: 14 * u, color: ink)
            rightStart = share.minX - 14 * u
        }

        // The address, centred.
        let halfRoom = min(barRect.midX - leftEnd, rightStart - barRect.midX)
        let pillW = max(60 * u, min(barRect.width * 0.44, halfRoom * 2))
        let pillRect = capsule(x: barRect.midX - pillW * 0.5, width: pillW)

        // Padlock and address, centred in it; reload at its right end.
        let trimmed = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayURL = trimmed.isEmpty ? "bezelcut.app" : String(trimmed.prefix(48))
        let fontSize = 13 * u
        let font = CTFontCreateUIFontForLanguage(.system, fontSize, nil) ?? CTFontCreateWithName("HelveticaNeue" as CFString, fontSize, nil)
        let textColor = dark
            ? CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.88)
            : CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.84)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: displayURL, attributes: [
            kCTFontAttributeName as NSAttributedString.Key: font,
            kCTForegroundColorAttributeName as NSAttributedString.Key: textColor,
        ]))
        var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
        let textW = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
        let lock = symbolImage(["lock.fill"], pointSize: 10 * u, weight: .regular)
        let lockW = lock?.size.width ?? 0
        let lockGap = 5 * u
        let startContentX = pillRect.midX - (lockW + lockGap + textW) * 0.5
        ctx.saveGState()
        ctx.clip(to: pillRect.insetBy(dx: 12 * u, dy: 0))
        if let lock {
            drawTinted(lock.image, in: CGRect(x: startContentX, y: midY - lock.size.height * 0.5,
                                              width: lock.size.width, height: lock.size.height), ctx: ctx, color: dim)
        }
        drawFlippedText(line, in: ctx, x: startContentX + lockW + lockGap, baselineY: midY + (ascent - descent) * 0.5)
        ctx.restoreGState()
        if pillW > 220 * u {
            drawSymbol(["arrow.clockwise"], ctx: ctx, centerX: pillRect.maxX - 18 * u, centerY: midY, pointSize: 12 * u,
                       weight: .medium, color: ink)
        }
        ctx.restoreGState()
    }

    // MARK: - macOS Menu Bar

    /// The menu bar as macOS draws it: no strip of its own, just the Apple menu, the front app's
    /// menus and the status items over the wallpaper, in white or black ink to suit it. Nothing
    /// is drawn in the middle, where a MacBook's notch hangs.
    private static func drawMenuBar(ctx: CGContext, width: CGFloat, height: CGFloat, pt: CGFloat, lightInk: Bool,
                                    menus: [String], timeText: String) {
        let ink = lightInk
            ? CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.96)
            : CGColor(srgbRed: 0.05, green: 0.05, blue: 0.07, alpha: 0.92)
        ctx.saveGState()
        ctx.clip(to: CGRect(x: 0, y: 0, width: width, height: height))
        if lightInk {
            ctx.setShadow(offset: CGSize(width: 0, height: -0.5 * pt), blur: 2.5 * pt,
                          color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.28))
        }
        let fontSize = 13 * pt
        let boldFont = CTFontCreateUIFontForLanguage(.emphasizedSystem, fontSize, nil)
            ?? CTFontCreateWithName("HelveticaNeue-Bold" as CFString, fontSize, nil)
        let regFont = CTFontCreateUIFontForLanguage(.system, fontSize, nil)
            ?? CTFontCreateWithName("HelveticaNeue" as CFString, fontSize, nil)
        let midY = height * 0.5
        let notchLeft = width * 0.43, notchRight = width * 0.57

        // Left: the Apple menu, then the front app's name in bold and its menus.
        drawSymbol(["apple.logo"], ctx: ctx, centerX: 24 * pt, centerY: midY - 0.5 * pt, pointSize: 15 * pt,
                   weight: .medium, color: ink)
        var x = 46 * pt
        for (i, label) in menus.enumerated() {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: label, attributes: [
                kCTFontAttributeName as NSAttributedString.Key: i == 0 ? boldFont : regFont,
                kCTForegroundColorAttributeName as NSAttributedString.Key: ink,
            ]))
            var a: CGFloat = 0, d: CGFloat = 0, l: CGFloat = 0
            let w = CGFloat(CTLineGetTypographicBounds(line, &a, &d, &l))
            if x + w > notchLeft - 8 * pt { break }
            drawFlippedText(line, in: ctx, x: x, baselineY: midY + (a - d) * 0.5)
            x += w + 19 * pt
        }

        // Right, from the edge inward: the date and time, Control Centre, Spotlight, Wi-Fi, battery.
        let clock = CTLineCreateWithAttributedString(NSAttributedString(string: "\(menuBarDate())  \(timeText)", attributes: [
            kCTFontAttributeName as NSAttributedString.Key: regFont,
            kCTForegroundColorAttributeName as NSAttributedString.Key: ink,
        ]))
        var a: CGFloat = 0, d: CGFloat = 0, l: CGFloat = 0
        let clockW = CGFloat(CTLineGetTypographicBounds(clock, &a, &d, &l))
        var rx = width - 15 * pt - clockW
        if rx > notchRight {
            drawFlippedText(clock, in: ctx, x: rx, baselineY: midY + (a - d) * 0.5)
        }
        let items: [([String], CGFloat)] = [
            (["switch.2"], 15), (["magnifyingglass"], 14), (["wifi"], 15), (["battery.100percent", "battery.100"], 17),
        ]
        for (names, size) in items {
            guard let symbol = symbolImage(names, pointSize: size * pt, weight: .medium) else { continue }
            rx -= 15 * pt + symbol.size.width
            if rx < notchRight + 8 * pt { break }
            drawTinted(symbol.image, in: CGRect(x: rx, y: midY - symbol.size.height * 0.5,
                                                width: symbol.size.width, height: symbol.size.height), ctx: ctx, color: ink)
        }
        ctx.restoreGState()
    }

    /// Today as the menu bar writes it beside the clock ("Sat 19 Dec", or "Sat Dec 19" in the US).
    private static func menuBarDate() -> String {
        let f = DateFormatter()
        f.locale = .current
        f.setLocalizedDateFormatFromTemplate("EEEdMMM")
        return f.string(from: Date()).replacingOccurrences(of: ",", with: "")
    }

    // MARK: - macOS Dock

    private enum DockItem {
        case app(String)
        case divider, downloads, trash
    }

    /// A new Mac's Dock, near enough: the apps here are Apple's own, their icons read from this
    /// Mac when the chrome is drawn (none ship with Bezelcut). One that isn't installed is left out.
    private static let dockItems: [DockItem] = [
        .app("com.apple.finder"), .app("com.apple.Safari"), .app("com.apple.MobileSMS"), .app("com.apple.mail"),
        .app("com.apple.Maps"), .app("com.apple.Photos"), .app("com.apple.iCal"), .app("com.apple.Notes"),
        .app("com.apple.Music"), .app("com.apple.AppStore"), .app("com.apple.systempreferences"),
        .divider, .downloads, .trash,
    ]

    /// The Dock: a glass bar floating just above the bottom edge, the app icons at their real
    /// size against a 14-inch screen, a divider, then Downloads and the Trash. Finder always has
    /// its running dot; Safari has one when the browser window is showing.
    /// `backdrop` draws what is behind the Dock, blurred, into the bar's shape: the glass shows it.
    private static func drawDock(ctx: CGContext, canvas: CGSize, pt: CGFloat, dark: Bool, browserOpen: Bool,
                                 backdrop: (CGContext) -> Void) {
        var tiles: [(image: CGImage?, running: Bool)] = [] // a nil image is the divider
        for item in dockItems {
            switch item {
            case .app(let id):
                guard let icon = appIcon(id) else { continue }
                tiles.append((icon, id == "com.apple.finder" || (browserOpen && id == "com.apple.Safari")))
            case .divider: tiles.append((nil, false))
            case .downloads: if let icon = downloadsIcon() { tiles.append((icon, false)) }
            case .trash: if let icon = trashIcon() { tiles.append((icon, false)) }
            }
        }
        let icons = tiles.filter { $0.image != nil }.count
        guard icons > 0 else { return }

        // Sized in points, then shrunk to fit a screen too narrow for it (a portrait one).
        let naturalW = (10 + 56 * CGFloat(icons) + 13 * CGFloat(tiles.count - icons)) * pt
        let k = pt * min(1, canvas.width * 0.94 / naturalW)
        let tile = 56 * k, dividerW = 13 * k, inset = 5 * k
        let barW = inset * 2 + tile * CGFloat(icons) + dividerW * CGFloat(tiles.count - icons)
        let barH = tile + 9 * k
        let barRect = CGRect(x: (canvas.width - barW) * 0.5, y: canvas.height - 6 * k - barH, width: barW, height: barH)
        let barR = 20 * k
        let barPath = CGPath(roundedRect: barRect, cornerWidth: barR, cornerHeight: barR, transform: nil)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return }
        func white(_ alpha: CGFloat) -> CGColor { CGColor(srgbRed: 1, green: 1, blue: 1, alpha: alpha) }

        // Its shadow on whatever is under it (the window's foot, the desktop).
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -5 * k), blur: 20 * k,
                      color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.26))
        ctx.setFillColor(CGColor(srgbRed: 0.5, green: 0.5, blue: 0.5, alpha: 1))
        ctx.addPath(barPath)
        ctx.fillPath()
        ctx.restoreGState()

        // The glass: what is behind it blurred, a tint that is lighter toward the top where it
        // catches the light, and a sheen under its top edge.
        ctx.saveGState()
        ctx.addPath(barPath)
        ctx.clip()
        backdrop(ctx)
        let tint = dark
            ? [CGColor(srgbRed: 0.13, green: 0.13, blue: 0.15, alpha: 0.50), CGColor(srgbRed: 0.09, green: 0.09, blue: 0.11, alpha: 0.62)]
            : [white(0.56), white(0.38)]
        if let gradient = CGGradient(colorsSpace: space, colors: tint as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: barRect.minY), end: CGPoint(x: 0, y: barRect.maxY), options: [])
        }
        if let sheen = CGGradient(colorsSpace: space, colors: [white(dark ? 0.10 : 0.30), white(0)] as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(sheen, start: CGPoint(x: 0, y: barRect.minY), end: CGPoint(x: 0, y: barRect.minY + barH * 0.38), options: [])
        }
        ctx.restoreGState()

        // The rim: light runs round the edge of the glass, brightest along the top and at the foot.
        ctx.saveGState()
        let rimW = max(1.5, 1.4 * k)
        ctx.addPath(CGPath(roundedRect: barRect.insetBy(dx: rimW * 0.5, dy: rimW * 0.5), cornerWidth: barR - rimW * 0.5,
                           cornerHeight: barR - rimW * 0.5, transform: nil))
        ctx.setLineWidth(rimW)
        ctx.replacePathWithStrokedPath()
        ctx.clip()
        let rim = dark ? [white(0.50), white(0.12), white(0.07), white(0.26)] : [white(0.95), white(0.40), white(0.28), white(0.70)]
        if let gradient = CGGradient(colorsSpace: space, colors: rim as CFArray, locations: [0, 0.35, 0.7, 1]) {
            ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: barRect.minY), end: CGPoint(x: 0, y: barRect.maxY), options: [])
        }
        ctx.restoreGState()

        ctx.saveGState()
        let ink: (CGFloat) -> CGColor = { alpha in
            dark ? CGColor(srgbRed: 1, green: 1, blue: 1, alpha: alpha) : CGColor(srgbRed: 0, green: 0, blue: 0, alpha: alpha)
        }
        var x = barRect.minX + inset
        for entry in tiles {
            guard let image = entry.image else {
                ctx.setFillColor(ink(0.22))
                ctx.fill(CGRect(x: x + (dividerW - max(1, k)) * 0.5, y: barRect.midY - tile * 0.34, width: max(1, k), height: tile * 0.68))
                x += dividerW
                continue
            }
            drawUpright(image, in: CGRect(x: x, y: barRect.minY + 2 * k, width: tile, height: tile), ctx: ctx)
            if entry.running {
                let d = 3.8 * k
                ctx.setFillColor(ink(dark ? 0.85 : 0.70))
                ctx.fillEllipse(in: CGRect(x: x + (tile - d) * 0.5, y: barRect.maxY - d - 2.6 * k, width: d, height: d))
            }
            x += tile
        }
        ctx.restoreGState()
    }

    // MARK: - System Images

    /// Bitmaps of this Mac's own icons, kept once made: the renderer runs on every edit.
    private final class ImageCache: @unchecked Sendable {
        private let lock = NSLock()
        private var images: [String: CGImage?] = [:]

        func image(_ key: String, make: () -> CGImage?) -> CGImage? {
            lock.lock()
            defer { lock.unlock() }
            if let hit = images[key] { return hit }
            let made = make()
            images[key] = made
            return made
        }
    }

    private static let systemImages = ImageCache()

    private static func bitmap(of image: NSImage, side: CGFloat = 256) -> CGImage? {
        var rect = CGRect(x: 0, y: 0, width: side, height: side)
        return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }

    private static func appIcon(_ bundleID: String) -> CGImage? {
        systemImages.image(bundleID) {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
            return bitmap(of: NSWorkspace.shared.icon(forFile: url.path))
        }
    }

    /// The Downloads folder as macOS ships its picture (a folder with a down arrow), or a plain
    /// folder. Not the real folder's own icon: asking for that could raise the Downloads-folder
    /// permission prompt.
    private static func downloadsIcon() -> CGImage? {
        systemImages.image("downloads") {
            let shipped = "/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/DownloadsFolder.icns"
            return bitmap(of: NSImage(contentsOfFile: shipped) ?? NSWorkspace.shared.icon(for: .folder))
        }
    }

    private static func trashIcon() -> CGImage? {
        systemImages.image("trash") { NSImage(named: NSImage.trashEmptyName).flatMap { bitmap(of: $0) } }
    }

    /// An SF Symbol as a bitmap `pointSize` pixels tall as type, with the size to draw it at.
    /// Rasterised at twice that so it stays sharp.
    private static func symbolImage(_ names: [String], pointSize: CGFloat, weight: NSFont.Weight) -> (image: CGImage, size: CGSize)? {
        let config = NSImage.SymbolConfiguration(pointSize: pointSize * 2, weight: weight)
        for name in names {
            guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) else { continue }
            var rect = CGRect(origin: .zero, size: image.size)
            guard let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { continue }
            return (cg, CGSize(width: image.size.width * 0.5, height: image.size.height * 0.5))
        }
        return nil
    }

    /// Draws the first of `names` this macOS has, centred on a point, in `color`.
    private static func drawSymbol(_ names: [String], ctx: CGContext, centerX: CGFloat, centerY: CGFloat, pointSize: CGFloat,
                                   weight: NSFont.Weight = .regular, color: CGColor) {
        guard let symbol = symbolImage(names, pointSize: pointSize, weight: weight) else { return }
        drawTinted(symbol.image, in: CGRect(x: centerX - symbol.size.width * 0.5, y: centerY - symbol.size.height * 0.5,
                                            width: symbol.size.width, height: symbol.size.height), ctx: ctx, color: color)
    }

    /// Draws `image`'s shape filled with `color` (a template image, as SF Symbols are).
    private static func drawTinted(_ image: CGImage, in rect: CGRect, ctx: CGContext, color: CGColor) {
        ctx.saveGState()
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        drawUpright(image, in: rect, ctx: ctx)
        ctx.setBlendMode(.sourceIn)
        ctx.setFillColor(color)
        ctx.fill(rect.insetBy(dx: -1, dy: -1))
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }

    /// Draws `image` the right way up in this top-left-origin context.
    private static func drawUpright(_ image: CGImage, in rect: CGRect, ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(origin: .zero, size: rect.size))
        ctx.restoreGState()
    }

    /// Mean sRGB luminance (`0..1`) of a band of rows of the bitmap being drawn (row 0 is the top).
    private static func bandLuminance(_ base: UnsafeMutableRawPointer, width: Int, bytesPerRow: Int, rows: Range<Int>,
                                      step: Int = 4) -> Float {
        let px = base.assumingMemoryBound(to: UInt8.self)
        var sum: Float = 0, count: Float = 0
        for y in stride(from: rows.lowerBound, to: rows.upperBound, by: step) {
            for x in stride(from: 0, to: width, by: step * 4) {
                let i = y * bytesPerRow + x * 4
                sum += (0.2126 * Float(px[i]) + 0.7152 * Float(px[i + 1]) + 0.0722 * Float(px[i + 2])) / 255
                count += 1
            }
        }
        return count > 0 ? sum / count : 0.2
    }

    // MARK: - iOS Status Bar (transparent)

    private static func drawIOSStatusBar(ctx: CGContext, width: CGFloat, height: CGFloat, lightInk: Bool, timeText: String) {
        let ink = lightInk
            ? CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.96)
            : CGColor(srgbRed: 0.06, green: 0.06, blue: 0.08, alpha: 0.94)
        let portrait = height >= width
        // Proportioned like iOS 18+ status bar ears on modern iPhones & iPads.
        let barH = portrait ? height * 0.048 : height * 0.042
        let midY = barH * 0.56
        let fontSize = barH * 0.34
        let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, fontSize, nil)
            ?? CTFontCreateWithName("HelveticaNeue-Semibold" as CFString, fontSize, nil)

        ctx.saveGState()
        if lightInk {
            ctx.setShadow(offset: CGSize(width: 0, height: 1), blur: 3,
                          color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.22))
        }

        // Left ear: Time ("9:41")
        let timeStr = String(timeText.trimmingCharacters(in: .whitespacesAndNewlines).prefix(10))
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: timeStr.isEmpty ? "9:41" : timeStr, attributes: [
            kCTFontAttributeName as NSAttributedString.Key: font,
            kCTForegroundColorAttributeName as NSAttributedString.Key: ink,
        ]))
        var a: CGFloat = 0, d: CGFloat = 0, l: CGFloat = 0
        let timeW = CGFloat(CTLineGetTypographicBounds(line, &a, &d, &l))
        let leftCenterX = portrait ? width * 0.165 : width * 0.08
        drawFlippedText(line, in: ctx, x: leftCenterX - timeW * 0.5, baselineY: midY + (a - d) * 0.5)

        // Right ear: Signal bars + Wi-Fi + Battery
        let iconH = fontSize * 0.80
        let rightEdge = portrait ? width * 0.925 : width * 0.955
        let battW = drawBatteryIcon(ctx: ctx, rightX: rightEdge, centerY: midY, height: iconH, color: ink)
        let wifiX = rightEdge - battW - iconH * 1.12
        drawWifiIcon(ctx: ctx, centerX: wifiX, centerY: midY + iconH * 0.05, size: iconH * 1.15, color: ink)
        let sigRight = wifiX - iconH * 0.95
        drawSignalBars(ctx: ctx, rightX: sigRight, centerY: midY, height: iconH * 0.92, color: ink)
        ctx.restoreGState()
    }

    // MARK: - Vector Status Icons

    private static func drawSignalBars(ctx: CGContext, rightX: CGFloat, centerY: CGFloat, height: CGFloat, color: CGColor) {
        let barW = height * 0.24
        let gap = height * 0.14
        let totalW = barW * 4 + gap * 3
        let leftX = rightX - totalW
        let bottomY = centerY + height * 0.5
        ctx.setFillColor(color)
        for i in 0..<4 {
            let frac = 0.34 + 0.22 * CGFloat(i)
            let h = height * frac
            let r = CGRect(x: leftX + CGFloat(i) * (barW + gap), y: bottomY - h, width: barW, height: h)
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: barW * 0.42, cornerHeight: barW * 0.42, transform: nil))
            ctx.fillPath()
        }
    }

    private static func drawWifiIcon(ctx: CGContext, centerX: CGFloat, centerY: CGFloat, size: CGFloat, color: CGColor) {
        let origin = CGPoint(x: centerX, y: centerY + size * 0.34)
        ctx.saveGState()
        ctx.setFillColor(color)
        let dotR = size * 0.11
        ctx.fillEllipse(in: CGRect(x: origin.x - dotR, y: origin.y - dotR * 1.4, width: dotR * 2, height: dotR * 2))
        ctx.setStrokeColor(color)
        ctx.setLineCap(.round)
        ctx.setLineWidth(max(1.5, size * 0.12))
        for rFrac in [0.38, 0.64, 0.90] as [CGFloat] {
            let r = size * rFrac
            // In flipped top-down coordinates, angles -3π/4 to -π/4 sweep upward.
            ctx.addArc(center: origin, radius: r, startAngle: -CGFloat.pi * 0.76, endAngle: -CGFloat.pi * 0.24, clockwise: false)
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    @discardableResult
    private static func drawBatteryIcon(ctx: CGContext, rightX: CGFloat, centerY: CGFloat, height: CGFloat, color: CGColor) -> CGFloat {
        let nubW = height * 0.14
        let nubGap = height * 0.10
        let bodyW = height * 2.05
        let bodyRect = CGRect(x: rightX - nubW - nubGap - bodyW, y: centerY - height * 0.5, width: bodyW, height: height)
        let cornerR = height * 0.30
        let stroke = max(1.2, height * 0.10)

        ctx.saveGState()
        // Outer shell
        ctx.setStrokeColor(color.copy(alpha: 0.45) ?? color)
        ctx.setLineWidth(stroke)
        ctx.addPath(CGPath(roundedRect: bodyRect, cornerWidth: cornerR, cornerHeight: cornerR, transform: nil))
        ctx.strokePath()

        // Full charge interior pill
        let inset = stroke * 1.45
        let fillRect = bodyRect.insetBy(dx: inset, dy: inset)
        ctx.setFillColor(color)
        ctx.addPath(CGPath(roundedRect: fillRect, cornerWidth: max(1, cornerR - inset), cornerHeight: max(1, cornerR - inset), transform: nil))
        ctx.fillPath()

        // Right terminal nub
        let nubH = height * 0.36
        let nubRect = CGRect(x: rightX - nubW, y: centerY - nubH * 0.5, width: nubW, height: nubH)
        ctx.setFillColor(color.copy(alpha: 0.50) ?? color)
        ctx.addPath(CGPath(roundedRect: nubRect, cornerWidth: nubW * 0.45, cornerHeight: nubW * 0.45, transform: nil))
        ctx.fillPath()
        ctx.restoreGState()
        return bodyW + nubGap + nubW
    }

    private static func drawFlippedText(_ line: CTLine, in ctx: CGContext, x: CGFloat, baselineY: CGFloat) {
        ctx.saveGState()
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        ctx.textPosition = CGPoint(x: x, y: baselineY)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    /// Mean sRGB luminance (`0..1`) of the top 6% band of `poster`, used for `.auto` status bar ink.
    static func topBandLuminance(of poster: CGImage?) -> Float {
        guard let poster, poster.width > 0, poster.height > 0 else { return 0.2 }
        let sw = 32, sh = 4
        let bandH = max(1, Int(Double(poster.height) * 0.06))
        guard let crop = poster.cropping(to: CGRect(x: 0, y: 0, width: poster.width, height: bandH)) else { return 0.2 }
        var px = [UInt8](repeating: 0, count: sw * sh * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: &px, width: sw, height: sh, bitsPerComponent: 8, bytesPerRow: sw * 4,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 0.2 }
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: sw, height: sh))
        var sum: Float = 0
        for i in stride(from: 0, to: px.count, by: 4) {
            let r = Float(px[i]) / 255
            let g = Float(px[i + 1]) / 255
            let b = Float(px[i + 2]) / 255
            sum += 0.2126 * r + 0.7152 * g + 0.0722 * b
        }
        return sum / Float(sw * sh)
    }
}
