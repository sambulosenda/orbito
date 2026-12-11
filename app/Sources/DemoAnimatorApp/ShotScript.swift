import AnimatorKit
import AppKit
import ImageIO
import SwiftUI

/// Debug harness: DEMO_ANIMATOR_SHOTS=<dir> [DEMO_ANIMATOR_INPUT=<video>] walks through the main
/// states and saves PNGs of the window, so the UI can be reviewed without screen-recording access.
@MainActor
enum ShotScript {
    /// DEMO_ANIMATOR_ICON=<png>: renders the 1024 px app icon with the engine and quits.
    ///
    /// The icon is one idea: the phone the app films, held in space by a single ring, the way a
    /// planet is drawn. The phone is the engine's own, turned so that it has an edge and a
    /// thickness; the ring passes behind it at the top and in front of it below. Nothing else:
    /// at 16 pixels it is a pale slab with a warm stroke across it, which is still this app.
    static func renderIcon(to url: URL) {
        let tune = IconTune.load()
        let side = 1024
        var style = defaultStyle
        style.deviceScale = Float(tune.n("scale", 0.72))
        style.deviceYawDeg = Float(tune.n("yaw", -28))
        style.devicePitchDeg = Float(tune.n("pitch", -4))
        style.deviceRollDeg = Float(tune.n("roll", 10))
        style.deviceX = Float(tune.n("x", 0))
        style.deviceY = Float(tune.n("y", 0))
        style.cornerRadius = 0.5
        // The flat device: a plain slab with no island, buttons or metal frame, so the icon shows
        // a phone without showing any one maker's phone.
        style.flat = tune.n("flat", 1) != 0
        style.shadowOpacity = 0 // the icon draws the phone's shadow itself, where it wants it
        style.reflection = Float(tune.n("reflection", Double(style.reflection)))
        style.lightAngleDeg = Float(tune.n("lightAngle", Double(style.lightAngleDeg)))
        style.envIntensity = Float(tune.n("envIntensity", Double(style.envIntensity)))
        style.envYawDeg = Float(tune.n("envYaw", Double(style.envYawDeg)))
        let screen = iconScreen(tune)
        func render(_ c: Rgb) -> CGImage? {
            let thumbs = ThumbnailRenderer(width: side, height: side)
            thumbs.configure(poster: screen, palette: [c, c], style: style)
            return thumbs.image(.static, at: 2.4, cached: false)
        }
        // The same picture on black and on white gives the phone cut out of its backdrop (the
        // phone is the part that doesn't change), so the ring can pass behind it whatever the pose.
        guard let a = render(Rgb(r: 0, g: 0, b: 0)), let b = render(Rgb(r: 1, g: 1, b: 1)),
              let phone = cutOut(onBlack: a, onWhite: b, side: side) else { return }
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        // macOS icon grid: 824 pt body centred on a 1024 canvas.
        let body = CGRect(x: 100, y: 100, width: 824, height: 824)
        let path = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: CGColor(gray: 0, alpha: 0.3))
        ctx.addPath(path); ctx.setFillColor(CGColor(gray: 0, alpha: 1)); ctx.fillPath()
        ctx.restoreGState()
        ctx.addPath(path); ctx.clip()
        let artRect = body.insetBy(dx: -40, dy: -40)
        drawBackdrop(ctx, in: body, tune: tune, glow: true)
        drawPhone(ctx, phone.image, in: artRect, tune: tune, shadowOnly: false)
        drawRing(ctx, backdrop: phone.backdrop, artRect: artRect, tune: tune, shadows: true)
        // A light rim along the top edge of the body.
        ctx.saveGState()
        ctx.addPath(path); ctx.setLineWidth(8); ctx.replacePathWithStrokedPath(); ctx.clip()
        let rim = CGGradient(colorsSpace: space,
                             colors: [CGColor(red: 1, green: 1, blue: 1, alpha: 0.32), CGColor(red: 1, green: 1, blue: 1, alpha: 0)] as CFArray,
                             locations: [0, 1])!
        ctx.drawLinearGradient(rim, start: CGPoint(x: 0, y: body.maxY), end: CGPoint(x: 0, y: body.midY + 120), options: [])
        ctx.restoreGState()
        if let img = ctx.makeImage() { writePNG(img, to: url) }
        writeLayeredIcon(to: url.deletingPathExtension().appendingPathExtension("icon"), phone: phone.image,
                         backdrop: phone.backdrop, body: body, artRect: artRect, tune: tune)
    }

    /// The numbers of the icon's design, each with the value it ships with.
    /// DEMO_ANIMATOR_ICON_TUNE=<json file> replaces any of them, to try a change without building.
    private struct IconTune {
        var values: [String: Any] = [:]

        static func load() -> IconTune {
            guard let path = ProcessInfo.processInfo.environment["DEMO_ANIMATOR_ICON_TUNE"],
                  let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return IconTune() }
            return IconTune(values: json)
        }

        func n(_ key: String, _ standard: Double) -> Double { (values[key] as? NSNumber)?.doubleValue ?? standard }

        /// A colour as "r,g,b" or "r,g,b,a", each 0 to 1.
        func colour(_ key: String, _ standard: String) -> CGColor {
            let parts = ((values[key] as? String) ?? standard).split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            return CGColor(red: parts[0], green: parts[1], blue: parts[2], alpha: parts.count > 3 ? parts[3] : 1)
        }

        func text(_ key: String, _ standard: String) -> String { (values[key] as? String) ?? standard }
    }

    private static func writePNG(_ image: CGImage, to url: URL) {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
    }

    /// The ground the phone floats over: an indigo (the site's), lighter towards the top left where
    /// the light comes from, with a soft glow behind the phone so its edge never sinks into it.
    private static func drawBackdrop(_ ctx: CGContext, in body: CGRect, tune: IconTune, glow: Bool) {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let wash = CGGradient(colorsSpace: space, colors: [tune.colour("bgTop", "0.42,0.44,0.98"), tune.colour("bgMid", "0.30,0.33,0.88"),
                                                           tune.colour("bgBottom", "0.13,0.12,0.45")] as CFArray,
                              locations: [0, CGFloat(tune.n("bgMidAt", 0.45)), 1])!
        ctx.drawLinearGradient(wash, start: CGPoint(x: body.minX + body.width * 0.2, y: body.maxY),
                               end: CGPoint(x: body.maxX - body.width * 0.2, y: body.minY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        guard glow else { return }
        let centre = CGPoint(x: body.midX + tune.n("glowX", -40), y: body.midY + tune.n("glowY", 90))
        let light = CGGradient(colorsSpace: space, colors: [tune.colour("glow", "0.72,0.74,1.00,0.38"), tune.colour("glowEdge", "0.72,0.74,1.00,0")] as CFArray,
                               locations: [0, 1])!
        ctx.drawRadialGradient(light, startCenter: centre, startRadius: 0, endCenter: centre, endRadius: tune.n("glowRadius", 430), options: [])
    }

    /// The phone, with the shadow it throws on the ground behind it (down and to the right,
    /// away from the light). `shadowOnly`: just the shadow, for the layered icon.
    private static func drawPhone(_ ctx: CGContext, _ phone: CGImage, in rect: CGRect, tune: IconTune, shadowOnly: Bool) {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: tune.n("shadowX", 18), height: -tune.n("shadowY", 34)), blur: tune.n("shadowBlur", 60),
                      color: tune.colour("shadow", "0,0,0,0.6"))
        ctx.draw(phone, in: rect)
        ctx.restoreGState()
        if shadowOnly {
            // Take the phone itself back out, leaving what fell outside it.
            ctx.saveGState()
            ctx.setBlendMode(.destinationOut)
            ctx.draw(phone, in: rect)
            ctx.restoreGState()
        }
    }

    /// The same icon as an Icon Composer document beside the PNG, one picture per layer, so macOS
    /// gives it the system glass and its dark, tinted and clear looks. The fill is the backdrop.
    private static func writeLayeredIcon(to doc: URL, phone: CGImage, backdrop: CGImage, body: CGRect, artRect: CGRect, tune: IconTune) {
        let assets = doc.appendingPathComponent("Assets")
        try? FileManager.default.removeItem(at: doc)
        try? FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        // A layer covers the whole icon shape, so the body of the PNG is scaled up to fill it.
        func layer(_ name: String, _ draw: (CGContext) -> Void) {
            guard let ctx = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            let k = 1024 / body.width
            ctx.scaleBy(x: k, y: k); ctx.translateBy(x: -body.minX, y: -body.minY)
            draw(ctx)
            if let image = ctx.makeImage() { writePNG(image, to: assets.appendingPathComponent(name + ".png")) }
        }
        layer("shadow") { drawPhone($0, phone, in: artRect, tune: tune, shadowOnly: true) }
        layer("phone") { $0.draw(phone, in: artRect) }
        layer("ring") { drawRing($0, backdrop: backdrop, artRect: artRect, tune: tune, shadows: false) }
        // A group's layers are (name, takes the glass look), front to back. An icon may have four groups.
        func group(_ layers: [(String, Bool)], shadow: String) -> [String: Any] {
            ["layers": layers.map { ["image-name": $0.0 + ".png", "name": $0.0, "glass": $0.1] as [String: Any] },
             "shadow": ["kind": shadow, "opacity": 0.5],
             "translucency": ["enabled": false, "value": 0.5]]
        }
        func srgb(_ c: CGColor) -> String {
            let p = c.components ?? [0, 0, 0, 1]
            return String(format: "srgb:%.5f,%.5f,%.5f,1.00000", p[0], p[1], p[2])
        }
        let document: [String: Any] = [
            // The backdrop: the PNG's gradient, and a deeper one for the dark look.
            "fill-specializations": [
                // (Top to bottom here, where the PNG's runs corner to corner with a glow in it, so
                // the far end is kept lighter: straight down, the PNG's own would be a dark slab.)
                ["value": ["linear-gradient": [srgb(tune.colour("bgTop", "0.42,0.44,0.98")), srgb(tune.colour("layeredBottom", "0.17,0.16,0.56"))]]],
                ["appearance": "dark",
                 "value": ["linear-gradient": [srgb(tune.colour("darkTop", "0.20,0.20,0.50")), srgb(tune.colour("darkBottom", "0.04,0.04,0.12"))]]],
            ],
            // Front to back.
            "groups": [
                group([("ring", true)], shadow: "neutral"), group([("phone", true), ("shadow", false)], shadow: "none"),
            ],
            "supported-platforms": ["squares": ["macOS"]],
        ]
        if let json = try? JSONSerialization.data(withJSONObject: document, options: [.prettyPrinted, .sortedKeys]) {
            try? json.write(to: doc.appendingPathComponent("icon.json"))
        }
    }

    /// The phone's screen in the icon: lit and almost empty, so the phone is the brightest thing
    /// there and reads as a phone, not as a picture of some app.
    private static func iconScreen(_ tune: IconTune) -> CGImage {
        let w = 390, h = 844
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let wash = CGGradient(colorsSpace: space, colors: [tune.colour("screenTop", "1,1,1"), tune.colour("screenBottom", "0.86,0.89,0.96")] as CFArray,
                              locations: [0, 1])!
        ctx.drawLinearGradient(wash, start: CGPoint(x: 0, y: h), end: CGPoint(x: Double(w) * 0.35, y: 0),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        // (No island: the flat device has none, and the slab's shape is what says "phone".)
        return ctx.makeImage()!
    }

    /// The phone lifted off its backdrop, from the same render on black and on white: where the two
    /// match the picture is solid, and the difference is how much backdrop shows through. Also gives
    /// the backdrop as a mask (white where there is no phone).
    private static func cutOut(onBlack: CGImage, onWhite: CGImage, side: Int) -> (image: CGImage, backdrop: CGImage)? {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        func pixels(_ image: CGImage) -> [UInt8] {
            var data = [UInt8](repeating: 0, count: side * side * 4)
            data.withUnsafeMutableBytes { buffer in
                let c = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                c?.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            }
            return data
        }
        let p = pixels(onBlack), q = pixels(onWhite)
        var rgba = [UInt8](repeating: 0, count: side * side * 4), gray = [UInt8](repeating: 0, count: side * side)
        for i in 0..<side * side {
            let j = i * 4
            let through = max(0, min(255, (Int(q[j]) - Int(p[j]) + Int(q[j + 1]) - Int(p[j + 1]) + Int(q[j + 2]) - Int(p[j + 2])) / 3))
            let alpha = 255 - through
            // On black the picture is already multiplied by its opacity.
            rgba[j] = UInt8(min(Int(p[j]), alpha)); rgba[j + 1] = UInt8(min(Int(p[j + 1]), alpha))
            rgba[j + 2] = UInt8(min(Int(p[j + 2]), alpha)); rgba[j + 3] = UInt8(alpha)
            gray[i] = UInt8(through)
        }
        guard let colour = CGDataProvider(data: Data(rgba) as CFData), let mask = CGDataProvider(data: Data(gray) as CFData),
              let image = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: space,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: colour, decode: nil, shouldInterpolate: true, intent: .defaultIntent),
              let backdrop = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: side,
                                     space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                                     provider: mask, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return (image, backdrop)
    }

    /// The ring round the phone: its far half behind the phone, its near half in front, wider
    /// where it is nearer. Its colour runs from gold at the front to a deep red-orange that sinks into the
    /// ground at the back, which is what makes it go round the phone and not lie across it.
    private static func drawRing(_ ctx: CGContext, backdrop: CGImage, artRect: CGRect, tune: IconTune, shadows: Bool) {
        let full = CGRect(x: 0, y: 0, width: 1024, height: 1024)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let centre = CGPoint(x: tune.n("ringX", 512), y: tune.n("ringY", 548))
        let a = tune.n("ringA", 338), b = tune.n("ringB", 128), tilt = tune.n("ringTilt", -16) * .pi / 180
        let thickness = tune.n("ringWidth", 54), taper = tune.n("ringTaper", 22)
        // Positions are in top-left coordinates; angles run clockwise from the right tip, so
        // 0...π is the near half of the ring and π...2π the far half.
        func point(_ t: Double) -> CGPoint {
            let x = a * cos(t), y = b * sin(t)
            return CGPoint(x: centre.x + x * cos(tilt) - y * sin(tilt), y: centre.y + x * sin(tilt) + y * cos(tilt))
        }
        func width(_ t: Double) -> Double { thickness + taper * sin(t) }
        // A band along the ring between two angles. `lo` and `hi` are its edges across the ring's
        // width (−0.5 the outer edge, 0.5 the inner), so the whole ring is −0.5...0.5.
        func band(_ from: Double, _ to: Double, lo: (Double) -> Double = { _ in -0.5 }, hi: (Double) -> Double = { _ in 0.5 }) -> CGPath {
            let n = 240
            var one: [CGPoint] = [], other: [CGPoint] = []
            for i in 0...n {
                let t = from + (to - from) * Double(i) / Double(n)
                let p = point(t), q = point(t + 0.001)
                let dx = q.x - p.x, dy = q.y - p.y, len = (dx * dx + dy * dy).squareRoot()
                let nx = -dy / len, ny = dx / len, w = width(t)
                one.append(CGPoint(x: p.x + nx * w * hi(t), y: p.y + ny * w * hi(t)))
                other.append(CGPoint(x: p.x + nx * w * lo(t), y: p.y + ny * w * lo(t)))
            }
            let path = CGMutablePath()
            path.addLines(between: one + other.reversed())
            path.closeSubpath()
            return path
        }

        // Round the ring from its right tip: the near half first (0.25 is the front), then the far half.
        let stops: [(CGFloat, CGColor)] = [
            (0.00, tune.colour("ringRight", "1.00,0.60,0.20")),
            (0.25, tune.colour("ringFront", "1.00,0.80,0.33")),
            (0.50, tune.colour("ringLeft", "1.00,0.52,0.30")),
            (0.75, tune.colour("ringBack", "0.95,0.40,0.30,0.85")),
            (1.00, tune.colour("ringRight", "1.00,0.60,0.20")),
        ]
        func colour(_ f: CGFloat) -> [CGFloat] {
            let i = max(1, stops.firstIndex { $0.0 >= f } ?? stops.count - 1)
            let (f0, c0) = stops[i - 1], (f1, c1) = stops[i]
            let k = (f - f0) / (f1 - f0), p = c0.components!, q = c1.components!
            return (0..<4).map { p[$0] + (q[$0] - p[$0]) * k }
        }
        // The colours round the ring as a picture (each pixel coloured by its angle), drawn through the ring's shape.
        let lut = (0..<2048).map { colour(CGFloat($0) / 2047) }
        var pixels = [UInt8](repeating: 0, count: 1024 * 1024 * 4)
        for y in 0..<1024 {
            for x in 0..<1024 {
                let dx = Double(x) + 0.5 - centre.x, dy = Double(y) + 0.5 - centre.y
                let u = (dx * cos(tilt) + dy * sin(tilt)) / a, v = (-dx * sin(tilt) + dy * cos(tilt)) / b
                var f = atan2(v, u) / (2 * .pi)
                if f < 0 { f += 1 }
                let c = lut[min(2047, Int(f * 2047))], i = (y * 1024 + x) * 4
                pixels[i] = UInt8(c[0] * c[3] * 255); pixels[i + 1] = UInt8(c[1] * c[3] * 255)
                pixels[i + 2] = UInt8(c[2] * c[3] * 255); pixels[i + 3] = UInt8(c[3] * 255)
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let trail = CGImage(width: 1024, height: 1024, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 4096, space: space,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return }

        // Where the ring may draw: anywhere on its near half, and on the backdrop (not the phone) on its far half.
        let along = CGPoint(x: cos(tilt) * 1000, y: sin(tilt) * 1000), near = CGPoint(x: -sin(tilt) * 1000, y: cos(tilt) * 1000)
        guard let g = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
        g.setFillColor(gray: 0, alpha: 1); g.fill(full)
        g.draw(backdrop, in: artRect)
        g.translateBy(x: 0, y: 1024); g.scaleBy(x: 1, y: -1)
        g.addLines(between: [
            CGPoint(x: centre.x - along.x, y: centre.y - along.y), CGPoint(x: centre.x + along.x, y: centre.y + along.y),
            CGPoint(x: centre.x + along.x + near.x, y: centre.y + along.y + near.y),
            CGPoint(x: centre.x - along.x + near.x, y: centre.y - along.y + near.y),
        ])
        g.setFillColor(gray: 1, alpha: 1); g.fillPath()
        guard let allowed = g.makeImage() else { return }

        ctx.saveGState()
        ctx.clip(to: full, mask: allowed)
        ctx.translateBy(x: 0, y: 1024); ctx.scaleBy(x: 1, y: -1)
        if shadows {
            // What the ring throws on the phone where it crosses in front of it.
            ctx.setShadow(offset: CGSize(width: 0, height: -tune.n("ringShadowY", 16)), blur: tune.n("ringShadowBlur", 26),
                          color: tune.colour("ringShadow", "0.05,0.05,0.10,0.45"))
        }
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        ctx.saveGState()
        ctx.addPath(band(0, 2 * .pi)); ctx.clip()
        ctx.translateBy(x: 0, y: 1024); ctx.scaleBy(x: 1, y: -1)
        ctx.draw(trail, in: full)
        ctx.restoreGState()
        // Lit from above: a shade along the ring's lower edge and a light along its upper one,
        // which is what makes it a rounded band with some body and not a flat stripe. (Across
        // its width the upper edge is the inner one on the near half and the outer one on the far.)
        ctx.addPath(band(0, 2 * .pi, lo: { -sin($0) * 0.38 - abs(sin($0)) * 0.12 }, hi: { -sin($0) * 0.38 + abs(sin($0)) * 0.12 }))
        ctx.setFillColor(tune.colour("ringShade", "0.78,0.22,0.10,0.22")); ctx.fillPath()
        ctx.addPath(band(0, 2 * .pi, lo: { sin($0) * 0.2 - abs(sin($0)) * 0.1 }, hi: { sin($0) * 0.2 + abs(sin($0)) * 0.1 }))
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: tune.n("ringGloss", 0.42))); ctx.fillPath()
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }

    static func runIfRequested(_ model: AppModel) async {
        let env = ProcessInfo.processInfo.environment
        if let icon = env["DEMO_ANIMATOR_ICON"] {
            renderIcon(to: URL(fileURLWithPath: icon))
            NSApp.terminate(nil)
            return
        }
        guard let dir = env["DEMO_ANIMATOR_SHOTS"] else { return }
        // Every run but the export one checks a plain recording, without the first pass on open.
        model.directsOnOpen = env["DEMO_ANIMATOR_EXPORT"] != nil || env["DEMO_ANIMATOR_TEMPLATES"] != nil || env["DEMO_ANIMATOR_SITE_STEPS"] != nil
        let out = URL(fileURLWithPath: dir)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
        func shot(_ name: String) async {
            await wait(0.6)
            save(out.appendingPathComponent(name + ".png"), preview: model.preview)
            print("shot \(name)")
            fflush(stdout)
        }
        func appearance(_ dark: Bool) async {
            NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            await wait(0.4)
        }
        if let w = mainWindow() { w.setContentSize(NSSize(width: 1440, height: 900)); w.center() }
        await wait(1.0)
        // DEMO_ANIMATOR_SITE_STEPS=<video>: captures step-style, step-motion and step-share for orbitostudio.app.
        if let video = env["DEMO_ANIMATOR_SITE_STEPS"] {
            await appearance(true)
            mainWindow()?.ignoresMouseEvents = true
            let prevTab = UserDefaults.standard.string(forKey: "presetTrayTab")
            UserDefaults.standard.set("Templates", forKey: "presetTrayTab")
            model.open(URL(fileURLWithPath: video))
            while model.preview.duration == 0 || model.detectingTaps { await wait(0.1) }
            await wait(0.8)
            if let template = Template.all.first(where: { $0.name == "Headline" }) {
                model.apply(template, cardName: "Pace")
            }
            await wait(0.8)
            if let i = model.titles.firstIndex(where: { $0.text != Template.secondLine }) {
                model.titles[i].text = env["DEMO_ANIMATOR_HEADLINE"] ?? "Your week, at a glance"
                model.titles[i].start = 0.2
                model.titles[i].duration = max(6.0, model.outputLength - 0.4)
            }
            model.titles.removeAll { $0.text == Template.secondLine }
            model.shots.removeAll { !$0.isDevice }
            model.selectedTitle = nil
            model.editingTitle = nil
            model.switchMode(to: .style)
            let t = Double(env["DEMO_ANIMATOR_AT"] ?? "") ?? 3.45
            await wait(0.6)
            model.endTemplatePreview()
            model.preview.pause()
            model.preview.seek(to: t)
            scrollInspector(to: 0)
            await wait(0.6)
            await shot("step-style")

            UserDefaults.standard.set("Motion", forKey: "presetTrayTab")
            await wait(0.5)
            model.previewMotion(nil)
            model.preview.pause()
            model.preview.seek(to: t)
            scrollInspector(to: 1.0)
            await wait(0.6)
            await shot("step-motion")

            model.batchPresets = ["youtube-4k", "web-1080", "reels"]
            model.exportFolder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Movies")
            model.switchMode(to: .share)
            model.preview.pause()
            model.preview.seek(to: t)
            await wait(0.8)
            await shot("step-share")

            if let prevTab { UserDefaults.standard.set(prevTab, forKey: "presetTrayTab") }
            else { UserDefaults.standard.removeObject(forKey: "presetTrayTab") }
            NSApp.terminate(nil)
            return
        }
        // DEMO_ANIMATOR_FEATURES=<video>: walks the lighting, post effects, motion blur,
        // transitions and device moves in the real app, saving a window shot of each and
        // printing preview render times.
        if let video = env["DEMO_ANIMATOR_FEATURES"] {
            await appearance(true)
            model.open(URL(fileURLWithPath: video))
            while model.preview.duration == 0 || model.detectingTaps { await wait(0.1) }
            model.switchMode(to: .style)
            model.motion = .tiltSlide
            let settle = min(model.preview.duration - 0.2, 3.0)
            func still(_ name: String, at t: Double) async {
                model.preview.pause()
                model.preview.seek(to: t)
                await shot(name)
            }
            await still("f01-default-soft", at: settle)
            for studio in Studio.allCases where studio != .soft {
                model.style.studio = studio
                await still("f02-studio-\(studio)", at: settle)
            }
            model.style.studio = .rim
            model.backgroundMode = .solid
            model.color1 = Color(red: 0.05, green: 0.05, blue: 0.07)
            model.style.screenLight = 0.6
            model.style.bloom = 0.4
            await still("f03-dark-rim-screenlight-bloom", at: settle)
            model.style.screenLight = 0
            model.style.bloom = 0
            model.backgroundMode = .auto
            model.style.studio = .soft
            model.style.deviceYawDeg = 28
            model.style.lensBlur = 0.8
            await still("f04-lens-blur", at: settle)
            model.style.lensBlur = 0
            model.style.deviceYawDeg = 0

            // Motion blur: a fast preset, paused mid-move, then timed playback.
            model.motion = .spinReveal
            model.style.motionBlur = 0
            await still("f05-spin-no-blur", at: 0.45)
            model.style.motionBlur = 0.5
            await still("f06-spin-motion-blur", at: 0.45)
            for blur: Float in [0, 0.5] {
                model.style.motionBlur = blur
                model.preview.seek(to: 0)
                model.preview.play()
                await wait(0.4)
                let f0 = model.preview.framesRendered
                await wait(2.0)
                let fps = Double(model.preview.framesRendered - f0) / 2.0
                print(String(format: "preview motion blur %.0f%%: %.1f ms/frame, %.0f fps", blur * 100, model.preview.renderMs, fps))
                fflush(stdout)
                model.preview.pause()
            }

            // A transition at a cut, then a device move.
            model.motion = .static
            let cut = min(3.0, model.preview.duration * 0.5)
            model.preview.seek(to: cut)
            model.splitAtPlayhead()
            await wait(1.5)
            model.setTransition(.flip, intoClip: 1)
            await still("f07-flip-before-cut", at: cut - 0.2)
            await still("f08-flip-after-cut", at: cut + 0.15)
            model.setTransition(.push, intoClip: 1)
            await still("f09-push-after-cut", at: cut + 0.2)
            model.preview.seek(to: 0.5)
            model.addDeviceMove()
            await still("f10-device-move-mid", at: 0.5 + 1.5)
            await still("f11-device-move-end", at: 0.5 + 2.9)

            // Save and reopen.
            let file = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("features.demoanimator")
            let before = model.snapshot
            model.write(to: file)
            model.open(file)
            await wait(3.0)
            let after = model.snapshot
            print("reopened equal: \(before == after), transition \(model.transition(intoClip: 1).map { "\($0)" } ?? "none"), device moves \(model.shots.filter(\.isDevice).count), studio \(model.style.studio)")
            if before != after {
                print("diff: style \(before.style == after.style) shots \(before.shots == after.shots) edits \(before.edits == after.edits) motion \(before.motion == after.motion) bg \(before.backgroundMode == after.backgroundMode) c1 \(before.color1 == after.color1) c2 \(before.color2 == after.color2) titles \(before.titles == after.titles) censors \(before.censors == after.censors) audio \(before.audio == after.audio) touches \(before.touches == after.touches) cards \(before.cards == after.cards) crop \(before.crop == after.crop) clips \(before.clips == after.clips) aspect \(before.aspect == after.aspect)")
            }
            fflush(stdout)
            NSApp.terminate(nil)
            return
        }
        // DEMO_ANIMATOR_TEXT=<video>: a two-line title caught mid-entrance with several text
        // animations, then an outro card in each layout. DEMO_ANIMATOR_LOGO=<png> adds a logo.
        if let video = env["DEMO_ANIMATOR_TEXT"] {
            await appearance(true)
            model.open(URL(fileURLWithPath: video))
            while model.preview.duration == 0 || model.detectingTaps { await wait(0.1) }
            model.switchMode(to: .style)
            model.motion = .static
            var t = Title()
            t.text = "Ship faster\nwith less effort"
            t.size = 0.08
            t.y = 0.2
            t.start = 0.5
            t.duration = 4
            for (name, anim, at) in [("cascade", TextAnim.cascade, 0.75), ("typewriter", .typewriter, 0.8), ("ascend", .ascend, 0.8),
                                     ("wave", .wave, 0.75), ("tracking", .tracking, 0.65), ("words", .words, 0.8),
                                     ("stack", .stack, 0.75), ("weave", .weave, 0.75), ("swing", .swing, 0.62),
                                     ("streak", .streak, 0.62), ("flip", .flip, 0.75), ("tumble", .tumble, 0.75),
                                     ("twirl", .twirl, 0.75), ("shuffle", .shuffle, 0.7), ("scatter", .scatter, 0.7),
                                     ("rain", .rain, 0.8), ("bounce", .bounce, 0.65), ("punch", .punch, 0.58)] {
                t.animIn = anim
                model.titles = [t]
                model.preview.pause()
                model.preview.seek(to: model.preview.trimStart + at)
                await shot("t-\(name)")
            }
            t.background = .pill
            t.animIn = .words
            model.titles = [t]
            model.preview.seek(to: model.preview.trimStart + 0.8)
            await shot("t-words-pill")
            model.titles = []
            model.cards.outro = true
            model.cards.name = "Northwind"
            model.cards.outroTagline = "Plan less. Ship more."
            if let logo = env["DEMO_ANIMATOR_LOGO"] { model.cards.logo = URL(fileURLWithPath: logo) }
            for anim: TextAnim in [.orbit, .swoop] {
                model.cards.layout = .logoTop
                model.cards.logoAnim = anim
                let cardStart = model.preview.timelineTime(atOutput: model.preview.cardTiming.outroStart)
                model.preview.seek(to: cardStart + 0.25 + 0.3)
                await shot("c-logo-\(anim)")
            }
            model.cards.logoAnim = .pop
            for layout in CardLayout.allCases {
                model.cards.layout = layout
                model.cards.textAnim = .cascade
                model.preview.seek(to: model.preview.holdTime(.outro))
                await shot("c-\(layout.rawValue)")
            }
            NSApp.terminate(nil)
            return
        }
        // DEMO_ANIMATOR_PRESETS=<video> (with DEMO_ANIMATOR_PRESETS_FILE): saves a look and a
        // motion, resets the project, applies them back and checks they match.
        if let video = env["DEMO_ANIMATOR_PRESETS"] {
            await appearance(true)
            model.open(URL(fileURLWithPath: video))
            while model.preview.duration == 0 || model.detectingTaps { await wait(0.1) }
            model.switchMode(to: .style)
            model.style.studio = .rim
            model.style.bloom = 0.3
            model.style.deviceYawDeg = 18
            model.backgroundMode = .gradient
            model.color1 = Color(red: 0.1, green: 0.1, blue: 0.14)
            model.color2 = Color(red: 0.0, green: 0.0, blue: 0.02)
            model.motion = .float
            model.style.motionSpeed = 1.4
            model.style.motionBlur = 0.8
            model.preview.seek(to: 1)
            model.addDeviceMove()
            let look = model.style, motionStyle = model.style, moves = model.shots.count
            model.saveCurrentLook(named: "Night")
            model.saveCurrentMotion(named: "Quick float", includeMoves: true)
            // Back to defaults.
            model.apply(Look.all[0])
            model.style.motionSpeed = 1
            model.style.motionBlur = 0.5
            model.motion = .tiltSlide
            model.shots = []
            await wait(0.5)
            let reloaded = PresetLibrary.load()
            print("library: \(reloaded.looks.map(\.name)) \(reloaded.motions.map(\.summary))")
            if let l = reloaded.looks.first { model.apply(l.look) }
            if let m = reloaded.motions.first { model.apply(m) }
            await wait(1.0)
            var a = model.style, b = look
            a.motionSpeed = 0; b.motionSpeed = 0; a.motionBlur = 0; b.motionBlur = 0
            print("look back: \(a == b) (studio \(model.style.studio), bloom \(model.style.bloom), bg \(model.backgroundMode))")
            print("motion back: \(model.motion == .float && model.style.motionSpeed == motionStyle.motionSpeed && model.style.motionBlur == motionStyle.motionBlur), moves \(model.shots.count)/\(moves)")
            model.preview.seek(to: 2)
            await shot("p-tray")
            fflush(stdout)
            NSApp.terminate(nil)
            return
        }
        // DEMO_ANIMATOR_DIRECT=<video>: runs the director and saves frames along its move.
        if let video = env["DEMO_ANIMATOR_DIRECT"] {
            await appearance(true)
            model.open(URL(fileURLWithPath: video))
            while model.preview.duration == 0 || model.detectingTaps { await wait(0.1) }
            model.switchMode(to: .style)
            model.motion = .static
            if env["DEMO_ANIMATOR_ASPECT"] == "portrait" { model.aspect = .portrait; await wait(1.0) }
            // DEMO_ANIMATOR_MUSIC=<file>: with that music under it, its beat and shape found.
            if let music = env["DEMO_ANIMATOR_MUSIC"] {
                await wait(1.5)
                model.addAudio([URL(fileURLWithPath: music)], lane: .music)
                for _ in 0..<100 where model.beatClip == nil { await wait(0.1) }
                model.switchMode(to: .style)
                print("music: \(model.musicShape.map { "\($0)" } ?? "no beat")")
            }
            // DEMO_ANIMATOR_SCALE / DEMO_ANIMATOR_DEVICE_X: the device smaller and aside, as beside a headline.
            if let v = env["DEMO_ANIMATOR_SCALE"].flatMap(Float.init) { model.style.deviceScale = v }
            if let v = env["DEMO_ANIMATOR_DEVICE_X"].flatMap(Float.init) { model.style.deviceX = v }
            print("video \(model.preview.videoSize)")
            await model.findTapTargets()
            // DEMO_ANIMATOR_PLAN=1: as a storyboard frames it, one "auto" shot per tap (an agent's
            // board), so close-ups are made on taps the director alone would leave wide.
            if env["DEMO_ANIMATOR_PLAN"] != nil {
                let taps = model.touches.tracks.sorted { $0.begin < $1.begin }
                let plan = taps.enumerated().map { i, tap in
                    PlannedBeat(from: i == 0 ? model.preview.trimStart : taps[i - 1].begin + 0.5,
                                to: i + 1 < taps.count ? taps[i + 1].begin + 0.5 : model.preview.trimEnd, at: tap.begin,
                                target: model.tapTargets.first { abs($0.sourceTime - tap.begin) < 0.25 }?.rect,
                                point: tap.points.first.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) }, result: true)
                }
                model.checkpoint()
                model.applyDirector(plan: plan)
            } else {
                model.directCamera()
            }
            await wait(0.5)
            let directed = model.shots.first { !$0.isDevice }
            print("director: taps \(model.editedTouches.tracks.count), keys \(directed?.keys.count ?? 0), length \(String(format: "%.1f", directed?.duration ?? 0))")
            print("taps at \(model.editedTouches.tracks.map { String(format: "%.2f", $0.begin - model.preview.trimStart) }), blank (recording s) \(model.blankTaps.map { String(format: "%.2f", $0) })")
            print("keys " + (directed?.keys.map { String(format: "%.2f:z%.2f", $0.at * (directed?.duration ?? 0), $0.zoom) }.joined(separator: " ") ?? ""))
            if let directed {
                for (i, k) in directed.keys.enumerated() where i > 0 && i < directed.keys.count - 1 && i <= 5 {
                    model.preview.pause()
                    model.preview.seek(to: model.preview.trimStart + directed.start + k.at * directed.duration)
                    await shot(String(format: "d-%d-zoom%.1f-pan%.2f,%.2f", i, k.zoom, k.panX, k.panY))
                }
                // DEMO_ANIMATOR_AROUND_TAPS=1: the picture before each tap, as the camera arrives.
                if env["DEMO_ANIMATOR_AROUND_TAPS"] != nil {
                    for (i, tap) in model.editedTouches.tracks.enumerated() {
                        for before in [0.6, 0.4, 0.2, 0.0] {
                            model.preview.pause()
                            model.preview.seek(to: tap.begin - before)
                            await shot(String(format: "t%d-minus%.1f", i + 1, before))
                        }
                    }
                }
            }
            fflush(stdout)
            NSApp.terminate(nil)
            return
        }
        // DEMO_ANIMATOR_CLIPS=<video>: splits into three clips, trims and moves them, and prints
        // the edit after each step.
        if let video = env["DEMO_ANIMATOR_CLIPS"] {
            await appearance(true)
            model.open(URL(fileURLWithPath: video))
            while model.preview.duration == 0 || model.detectingTaps { await wait(0.1) }
            model.switchMode(to: .edit)
            func dump(_ label: String) {
                let segs = model.edits?.segments ?? []
                let parts = segs.map { String(format: "[%.2f-%.2f]", $0.sourceStart, $0.sourceEnd) }.joined(separator: " ")
                print(String(format: "%@: %d clips, %.2f s: %@", label, segs.count, model.edits?.duration ?? model.preview.duration, parts))
                fflush(stdout)
            }
            model.preview.seek(to: 4); model.splitAtPlayhead(); await wait(1.2)
            model.preview.seek(to: 9); model.splitAtPlayhead(); await wait(1.2)
            dump("split")
            let mid = model.edits!.starts[1] + model.edits!.segments[1].duration
            model.trimClip(1, leading: false, toEdited: mid - 1); await wait(1.2)
            dump("trim clip 2 end -1 s")
            model.trimClip(1, leading: false, toEdited: mid + 5); await wait(1.2)
            dump("grow clip 2 end +5 s (should stop at the next clip's start)")
            model.moveClip(2, to: 0); await wait(1.2)
            dump("move clip 3 first")
            model.undo(); await wait(1.2)
            dump("undo")
            await shot("clips")
            NSApp.terminate(nil)
            return
        }
        // DEMO_ANIMATOR_AUDIO=<video> with DEMO_ANIMATOR_MUSIC and DEMO_ANIMATOR_SOUND: adds a
        // music clip and a sound on every tap, plays, and saves the timeline.
        if let video = env["DEMO_ANIMATOR_AUDIO"], let music = env["DEMO_ANIMATOR_MUSIC"], let sound = env["DEMO_ANIMATOR_SOUND"] {
            await appearance(true)
            model.open(URL(fileURLWithPath: video))
            while model.preview.duration == 0 || model.detectingTaps { await wait(0.1) }
            model.switchMode(to: .edit)
            var m = AudioClip(url: URL(fileURLWithPath: music), lane: .music)
            m.loop = true; m.fadeIn = 0.5; m.fadeOut = 1.5; m.duck = true
            var click = AudioClip(url: URL(fileURLWithPath: sound), lane: .effects, start: 0.2)
            click.volume = 0.9
            model.audio.clips = [m, click]
            model.placeOnEveryTap(click.id)
            await wait(2.0) // waveforms and the preview's mix
            print("audio clips: \(model.audio.clips.count) (taps \(model.editedTouches.tracks.count)), lanes \(AudioTrack.lanes(model).map(\.title))")
            model.preview.seek(to: model.preview.trimStart)
            model.preview.play()
            await wait(1.5)
            print("preview audio playing: \(model.preview.isMusicPlaying)")
            model.preview.pause()
            model.select(.audio(m.id))
            model.preview.seek(to: model.preview.trimStart + 3); await wait(0.5)
            model.splitAtPlayhead()
            let parts = model.audio.clips.filter { $0.url == m.url }.map { "\($0.start)+\($0.duration ?? -1)@\(String(format: "%.2f", $0.sourceIn))" }
            print("music after split: \(parts)")
            let before = model.audio.clips.count
            model.importFiles([URL(fileURLWithPath: sound), URL(fileURLWithPath: music)]); await wait(1.5)
            print("import media: +\(model.audio.clips.count - before), lanes \(model.audio.clips.suffix(2).map(\.lane.title))")
            await shot("audio-timeline")
            fflush(stdout)
            NSApp.terminate(nil)
            return
        }
        // DEMO_ANIMATOR_TITLEBAR=<video>: a selected title left open for a window capture.
        if let video = env["DEMO_ANIMATOR_TITLEBAR"] {
            model.open(URL(fileURLWithPath: video))
            while model.preview.duration == 0 || model.detectingTaps { await wait(0.1) }
            model.switchMode(to: .edit)
            model.preview.seek(to: model.preview.trimStart + 1.5)
            model.addTitle()
            if env["DEMO_ANIMATOR_TITLE_TWO"] != nil, let i = model.titles.indices.last {
                model.titles[i].text = "Ship demos\nin minutes"; model.titles[i].align = .left
                TitlePreset.all[3].apply(&model.titles[i])
                model.titles[i].size = 0.06
            }
            if let len = env["DEMO_ANIMATOR_STILL_LEN"].flatMap(Double.init) {
                model.setStillLength(len); await wait(1.5)
                print("still length: \(model.preview.duration), trim \(model.preview.trimStart)-\(model.preview.trimEnd)")
            }
            model.preview.pause()
            model.preview.seek(to: model.preview.trimStart + 2.5)
            print("titlebar ready")
            fflush(stdout)
            return
        }
        // DEMO_ANIMATOR_POLISH=<video> with DEMO_ANIMATOR_MUSIC: a busy timeline left open for a
        // window capture (titles, moves, a device move with keyframes, a blur, audio, a group).
        if let video = env["DEMO_ANIMATOR_POLISH"] {
            model.open(URL(fileURLWithPath: video))
            while model.preview.duration == 0 || model.detectingTaps { await wait(0.1) }
            model.switchMode(to: .edit)
            let t0 = model.preview.trimStart
            model.preview.seek(to: t0 + 0.5); model.addTitle()
            model.preview.seek(to: t0 + 2.5); model.addTitle()
            model.preview.seek(to: t0 + 4); model.addShot(.orbit)
            model.preview.seek(to: t0 + 1); model.motion = .grandEntrance; model.editMotionAsKeyframes()
            model.censors.append(Censor(rect: [0.1, 0.2, 0.4, 0.05], start: t0 + 6, end: t0 + 9, label: "Email"))
            if let music = env["DEMO_ANIMATOR_MUSIC"] { model.addAudio([URL(fileURLWithPath: music)], lane: .music) }
            await wait(1.0)
            model.setSelection([.title(model.titles[1].id), .shot(model.shots[0].id), .shot(model.shots[1].id)])
            model.preview.seek(to: t0 + 3)
            model.selectedKeyframe = model.shots.last?.keys[3].id
            try? await Task.sleep(for: .seconds(1))
            model.timelineNotice = "A screenshot has nothing to split. Split works on recordings and on audio clips."
            print("polish ready")
            fflush(stdout)
            return
        }
        // DEMO_ANIMATOR_TIMELINE=<video> (and DEMO_ANIMATOR_STILL=<image>): copy, paste,
        // duplicate, group delete, keyframe edits on the timeline, and the can't-do messages.
        if let video = env["DEMO_ANIMATOR_TIMELINE"] {
            model.open(URL(fileURLWithPath: video))
            while model.preview.duration == 0 || model.detectingTaps { await wait(0.1) }
            model.switchMode(to: .edit)
            let t0 = model.preview.trimStart
            model.preview.seek(to: t0 + 1); model.addTitle()
            model.preview.seek(to: t0 + 2); model.addDeviceMove()
            await wait(0.3)
            let title = model.titles[0].id, move = model.shots[0].id
            model.setSelection([.title(title), .shot(move)])
            print("timeline: selected \(model.allSelected.count), tools shown \(model.hasTimelineSelection)")
            model.copyTimelineSelection()
            model.preview.seek(to: t0 + 6); model.pasteTimeline(); await wait(0.2)
            print("paste: titles \(model.titles.map { String(format: "%.1f", $0.start) }), moves \(model.shots.map { String(format: "%.1f", $0.start) }), selected \(model.allSelected.count)")
            model.duplicateTimelineSelection(); await wait(0.2)
            print("duplicate: titles \(model.titles.map { String(format: "%.1f", $0.start) }), moves \(model.shots.map { String(format: "%.1f", $0.start) })")
            model.deleteAllSelected(); await wait(0.2)
            print("group delete: titles \(model.titles.count), moves \(model.shots.count), selection \(model.allSelected.count)")
            await wait(1.2) // let the undo step settle
            model.undo(); await wait(0.4)
            print("undo: titles \(model.titles.count), moves \(model.shots.count)")
            model.toggleInSelection(.title(title)); model.toggleInSelection(.title(title))
            print("toggle twice: \(model.allSelected.count) selected")
            // Keyframes: add at 0.5, move it, delete it, and refuse deleting below two.
            var mv = model.shots.first { $0.id == move }!
            let before = mv.keys.count
            let j = mv.keyframe(at: 0.5, snap: 0.02)
            model.shots[model.shots.firstIndex { $0.id == move }!] = mv
            mv = model.shots.first { $0.id == move }!
            print("keyframes: \(before) -> \(mv.keys.count), new at \(mv.keys[j].at)")
            model.selectAllTimelineItems()
            print("select all: \(model.allSelected.count)")
            // Ripple: cut 3–5 s out; a title at 6 s should move to 4 s, one at 1 s stays.
            model.titles = [model.titles[0]]; model.titles[0].start = 6; model.titles[0].duration = 2
            var early = model.titles[0]; early.id = UUID(); early.start = 1; model.titles.append(early)
            model.shots = []
            await wait(1.2)
            model.preview.seek(to: t0 + 3); model.splitAtPlayhead(); await wait(0.6)
            model.preview.seek(to: t0 + 5); model.splitAtPlayhead(); await wait(0.6)
            model.preview.seek(to: t0 + 4); model.select(nil); model.deleteClipAtPlayhead(); await wait(0.8)
            print("ripple: titles at \(model.titles.map { String(format: "%.2f+%.2f", $0.start, $0.duration) }) (want 4.00+2.00, 1.00+2.00)")
            model.titles[0].start = 4.5; await wait(1.2)
            model.freezeAtPlayhead(seconds: 2); await wait(0.8)
            print("ripple freeze 2 s at 4: titles at \(model.titles.map { String(format: "%.2f", $0.start) }) (want 6.50, 1.00)")
            model.select(nil)
            model.preview.seek(to: t0 + 0.0001); model.splitAtPlayhead()
            print("split at the very start: notice '\(model.timelineNotice ?? "none")'")
            if let still = env["DEMO_ANIMATOR_STILL"] {
                model.open(URL(fileURLWithPath: still))
                while model.preview.duration == 0 { await wait(0.1) }
                await wait(0.5)
                model.timelineNotice = nil
                model.splitAtPlayhead()
                print("split on a screenshot: notice '\(model.timelineNotice ?? "none")'")
            }
            await shot("timeline-edit")
            fflush(stdout)
            NSApp.terminate(nil)
            return
        }
        // DEMO_ANIMATOR_BAKE=<video>: turns motions into keyframes and checks the preview looks
        // the same before and after (and that undo brings the preset back).
        // DEMO_ANIMATOR_POSE=<video>: posing a device move on the canvas. A drag right must turn
        // the screen to the right and (with Option) carry the device right and down with the
        // pointer, and a pose past the camera's limits must survive a touch.
        if let video = env["DEMO_ANIMATOR_POSE"] {
            model.open(URL(fileURLWithPath: video))
            while model.preview.duration == 0 || model.detectingTaps { await wait(0.1) }
            model.switchMode(to: .edit)
            let t0 = model.preview.trimStart
            model.preview.seek(to: t0 + 1); model.addDeviceMove()
            guard let s = model.shots.indices.last else { NSApp.terminate(nil); return }
            model.shots[s].keys[1] = CameraKeyframe(at: 1) // end pose: at rest
            // Just inside the move's end, where the last keyframe's pose shows.
            model.preview.pause()
            model.preview.seek(to: t0 + 1 + model.shots[s].duration - 0.02); await wait(0.6)
            // Where the screen's centre is in the frame, and how much taller its left edge is than its right.
            func measure() async -> (x: Double, y: Double, lean: Double) {
                await wait(0.3)
                let p = model.preview
                guard let c = p.framePoint(x: 0.5, y: 0.5), let a = p.framePoint(x: 0, y: 0), let b = p.framePoint(x: 0, y: 1),
                      let d = p.framePoint(x: 1, y: 0), let e = p.framePoint(x: 1, y: 1) else { return (0, 0, 0) }
                return (c.x, c.y, abs(b.y - a.y) / max(abs(e.y - d.y), 1e-6))
            }
            let aspect = Float(model.preview.width) / Float(model.preview.height)
            let rest = await measure()
            let unit = CanvasCamera.moveUnit(model.preview, scale: 1)
            let from = model.shots[s].keys[1]
            model.shots[s].keys[1] = CanvasCamera.dragged(from, dx: 0.1, dy: 0.1, aspect: aspect, panning: true, device: true, unit: unit)
            let moved = await measure()
            print(String(format: "pose move: drag +0.100, +0.100 of the canvas -> device %+.3f, %+.3f (expect about +0.100, +0.100)",
                         moved.x - rest.x, moved.y - rest.y))
            model.shots[s].keys[1] = CanvasCamera.dragged(from, dx: 0.2, dy: 0, aspect: aspect, panning: false, device: true, unit: unit)
            let turned = await measure()
            print(String(format: "pose turn: drag right -> Turn %+.1f, left edge / right edge %.3f (rest %.3f; above rest = screen faces right)",
                         model.shots[s].keys[1].yaw, turned.lean, rest.lean))
            model.shots[s].keys[1] = CanvasCamera.dragged(from, dx: 0.1, dy: 0, aspect: aspect, panning: false, rolling: true, device: true, unit: unit)
            await wait(0.3)
            if let top = model.preview.framePoint(x: 0.5, y: 0), let centre = model.preview.framePoint(x: 0.5, y: 0.5) {
                print(String(format: "pose roll: shift-drag right -> Roll %+.1f, top of the screen %+.3f across from its centre (right of it = clockwise)",
                             model.shots[s].keys[1].roll, top.x - centre.x))
            }
            // The path the canvas draws: the device's centre through the move, start to end.
            model.shots[s].keys[1] = CanvasCamera.dragged(from, dx: 0.1, dy: 0.1, aspect: aspect, panning: true, device: true, unit: unit)
            await wait(0.3)
            let shot = model.shots[s]
            if let a = model.preview.framePoint(at: shot.start, x: 0.5, y: 0.5),
               let b = model.preview.framePoint(at: shot.start + shot.duration, x: 0.5, y: 0.5) {
                print(String(format: "pose path: centre goes from %.3f, %.3f to %.3f, %.3f (the end is where the playhead shows it: %.3f, %.3f)",
                             a.x, a.y, b.x, b.y, moved.x, moved.y))
            }
            var wide = from
            wide.yaw = 170; wide.pitch = 80; wide.panX = 1.2
            let kept = CanvasCamera.clamped(wide, device: true), camera = CanvasCamera.clamped(wide, device: false)
            print("pose limits: device keeps \(kept.yaw), \(kept.pitch), \(kept.panX); a camera move is held to \(camera.yaw), \(camera.pitch), \(camera.panX)")
            fflush(stdout)
            // DEMO_ANIMATOR_HOLD=<seconds>: keep the posed move on screen, to look at the canvas.
            if let hold = env["DEMO_ANIMATOR_HOLD"].flatMap(Double.init) { await wait(hold) }
            NSApp.terminate(nil)
            return
        }
        if let video = env["DEMO_ANIMATOR_BAKE"] {
            model.open(URL(fileURLWithPath: video))
            while model.preview.duration == 0 || model.detectingTaps { await wait(0.1) }
            func pixels() -> [UInt8] {
                guard let img = model.preview.lastFrameImage() else { return [] }
                let (w, h) = (img.width, img.height)
                var buf = [UInt8](repeating: 0, count: w * h * 4)
                let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                ctx?.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
                return buf
            }
            let times = [0.3, 0.8, 1.5, 2.5, 4.0]
            func frames() async -> [[UInt8]] {
                var out: [[UInt8]] = []
                for t in times { model.preview.seek(to: model.preview.trimStart + t); await wait(0.5); out.append(pixels()) }
                return out
            }
            for preset in [MotionPreset.rollUp, .doubleFlip, .grandEntrance, .tiltSlide, .spinReveal] {
                model.shots = []
                model.motion = preset
                model.style.deviceYawDeg = preset == .tiltSlide ? 15 : 0
                await wait(0.6)
                let a = await frames()
                model.editMotionAsKeyframes(); await wait(0.6)
                let keys = model.shots.last?.keys.count ?? 0
                let b = await frames()
                let diffs = zip(a, b).map { x, y -> String in
                    guard x.count == y.count, !x.isEmpty else { return "n/a" }
                    let bad = stride(from: 0, to: x.count, by: 4).filter { i in (0..<3).contains { abs(Int(x[i + $0]) - Int(y[i + $0])) > 24 } }.count
                    return String(format: "%.2f%%", 100 * Double(bad) / Double(x.count / 4))
                }
                let selected = model.selectedShot == model.shots.last?.id
                model.undo(); await wait(0.4)
                print("bake \(preset): keys \(keys), motion now static: \(keys > 0), selected: \(selected), pixels off: \(diffs), undo -> \(model.motion) shots \(model.shots.count)")
            }
            fflush(stdout)
            NSApp.terminate(nil)
            return
        }
        if let video = env["DEMO_ANIMATOR_PROJECT"], let path = env["DEMO_ANIMATOR_OUT"] {
            model.open(URL(fileURLWithPath: video))
            while model.preview.duration == 0 || model.detectingTaps { await wait(0.1) }
            model.motion = .spinReveal
            model.apply(Look.all[4])
            model.preview.seek(to: 2); model.addTitle()
            if let i = model.titles.indices.last { model.titles[i].text = "Saved title" }
            model.preview.seek(to: 6); model.addShot(.orbit)
            model.censors.append(Censor(rect: [0.1, 0.2, 0.4, 0.05], start: 1, end: 4, label: "Area"))
            model.audio.musicVolume = 0.42
            model.preview.seek(to: 8); model.splitAtPlayhead(); await wait(1.2)
            model.preview.setTrim(start: 1.5, end: 12)
            await wait(1.0)
            let before = model.snapshot
            let url = URL(fileURLWithPath: path)
            model.write(to: url)
            print("saved: edited=\(model.isEdited), title '\(model.fileName)'")
            model.style.shadowSoftness = 0.1
            await wait(0.6)
            print("after a change: edited=\(model.isEdited)")
            // Open something else, then the project again.
            model.open(URL(fileURLWithPath: env["DEMO_ANIMATOR_INPUT"] ?? video))
            while model.preview.duration == 0 || model.detectingTaps { await wait(0.1) }
            await wait(0.8)
            model.open(url)
            await wait(3.0)
            // Reopened, the recordings are the package's copies of them: the same otherwise.
            let fromPackage = model.footage?.clips.allSatisfy { ProjectPackage.isInsidePackage($0.url) } ?? false
            var after = model.snapshot
            if after.clips.count == before.clips.count {
                for i in after.clips.indices { after.clips[i].url = before.clips[i].url }
            }
            print("recordings from the package: \(fromPackage), Media: \((try? FileManager.default.contentsOfDirectory(atPath: url.appendingPathComponent("Media").path).sorted()) ?? [])")
            print("reopened equal: \(before == after), trim \(String(format: "%.2f-%.2f", model.preview.trimStart, model.preview.trimEnd)), clips \(model.clipSegments.count), title '\(model.titles.first?.text ?? "-")', edited=\(model.isEdited), undo '\(model.undoTitle)'")
            if before != after {
                print("diff: motion \(before.motion == after.motion) style \(before.style == after.style) bg \(before.backgroundMode == after.backgroundMode) c1 \(before.color1 == after.color1) titles \(before.titles == after.titles) shots \(before.shots == after.shots) censors \(before.censors == after.censors) audio \(before.audio == after.audio) edits \(before.edits == after.edits) touches \(before.touches == after.touches) cards \(before.cards == after.cards)")
            }
            NSApp.terminate(nil)
            return
        }
        // DEMO_ANIMATOR_EXPORT=<video> DEMO_ANIMATOR_OUT=<folder>: what a first-time user gets.
        // Opens the recording, changes nothing, and exports the 1080p web video.
        if let video = env["DEMO_ANIMATOR_EXPORT"], let folder = env["DEMO_ANIMATOR_OUT"] {
            model.open(URL(fileURLWithPath: video))
            while model.preview.duration == 0 || model.detectingTaps { await wait(0.1) }
            await wait(1.0)
            print("first pass: \(model.directedSummary ?? "nothing"); exit \(model.exitMove.map { "\($0)" } ?? "none"), can undo \(model.canUndo)")
            print("defaults: motion \(model.motion), taps \(model.touches.tracks.count), auto zoom \(model.style.autoZoom), moves \(model.shots.count), titles \(model.titles.count), cards intro \(model.cards.intro) outro \(model.cards.outro), length \(String(format: "%.1f", model.outputLength))s")
            // DEMO_ANIMATOR_TEMPLATE=<name>: with that template applied. DEMO_ANIMATOR_CARD_NAME,
            // DEMO_ANIMATOR_HEADLINE and DEMO_ANIMATOR_SUBTITLE give its words (the site's
            // template clips use them); without them it is "Orbito" and "Ship faster".
            if let name = env["DEMO_ANIMATOR_TEMPLATE"], let template = Template.all.first(where: { $0.name == name }) {
                model.apply(template, cardName: env["DEMO_ANIMATOR_CARD_NAME"] ?? "Orbito")
                await wait(1.0)
                print("template \(name): moves \(model.shots.count), titles \(model.titles.map { String(format: "%.1f–%.1f", $0.start, $0.start + $0.duration) }), exit \(model.exitMove.map { "\($0)" } ?? "none")")
                print("stand-in titles: \(model.standInTitles.map(\.text))")
                if let i = model.titles.firstIndex(where: { $0.text != Template.secondLine }) {
                    model.titles[i].text = env["DEMO_ANIMATOR_HEADLINE"] ?? "Ship faster"
                }
                if let line = env["DEMO_ANIMATOR_SUBTITLE"], let i = model.titles.firstIndex(where: { $0.text == Template.secondLine }) {
                    model.titles[i].text = line
                }
                print("after typing a headline: \(model.standInTitles.map(\.text))")
            }
            // DEMO_ANIMATOR_SAVE_PROJECT=<path.orbito>: saves the project as it now is, and quits.
            if let save = env["DEMO_ANIMATOR_SAVE_PROJECT"] {
                await wait(1.0)
                model.write(to: URL(fileURLWithPath: save))
                print("saved project: \(save), device scale \(model.style.deviceScale)")
                fflush(stdout)
                NSApp.terminate(nil)
                return
            }
            // DEMO_ANIMATOR_UNDO_PASS=1: instead of exporting, take the first pass back with its Undo.
            if env["DEMO_ANIMATOR_UNDO_PASS"] != nil {
                await wait(1.0)
                model.undoFirstPass()
                await wait(1.5)
                print("after undo: moves \(model.shots.count), exit \(model.exitMove.map { "\($0)" } ?? "none"), length \(String(format: "%.1f", model.outputLength))s, can redo \(model.canRedo), summary \(model.directedSummary ?? "hidden")")
                fflush(stdout)
                NSApp.terminate(nil)
                return
            }
            // DEMO_ANIMATOR_SHAPE_FIT=1: a title low in a 16:9 frame, then the shape changed to 9:16
            // by hand: the title should move clear of the apps' buttons as a step of its own, and
            // the summary's Undo should take back the move and keep the shape.
            if env["DEMO_ANIMATOR_SHAPE_FIT"] != nil {
                model.aspect = .landscape
                await wait(1.5)
                var low = Title()
                low.text = "Share it with the team"
                low.y = 0.84
                low.start = 1
                low.duration = 3
                model.titles.append(low)
                await wait(1.0)
                let y0 = model.titles.last?.y ?? 0
                model.aspect = .portrait
                await wait(2.0)
                print("shape fit: y \(y0) -> \(model.titles.last?.y ?? 0); summary \(model.directedSummary ?? "none"); undo '\(model.undoTitle)'")
                model.undoFirstPass()
                await wait(1.0)
                print("after its undo: aspect \(model.aspect.rawValue), y \(model.titles.last?.y ?? 0), undo '\(model.undoTitle)'")
                fflush(stdout)
                NSApp.terminate(nil)
                return
            }
            // DEMO_ANIMATOR_POLISH_VIDEO=1: then Polish Whole Video, after giving it something to fix: a
            // title on screen too briefly to read, and a small one low down, under the apps'
            // buttons in 9:16 (DEMO_ANIMATOR_ASPECT=portrait). DEMO_ANIMATOR_POLISH_UNDO=1: then
            // its Undo, instead of exporting.
            if env["DEMO_ANIMATOR_POLISH_VIDEO"] != nil {
                if let a = env["DEMO_ANIMATOR_ASPECT"], let aspect = OutputAspect.allCases.first(where: { "\($0)" == a }) { model.aspect = aspect }
                // DEMO_ANIMATOR_CLIP_TOUCH=1: a cut through the longest touch, its finger still down
                // (a second of footage out from just after it goes down).
                if env["DEMO_ANIMATOR_CLIP_TOUCH"] != nil,
                   let g = model.touches.tracks.max(by: { $0.end - $0.begin < $1.end - $1.begin }) {
                    let before = model.workingEdits
                    var after = before
                    after.removeSource([Pause(start: g.begin + 0.06, end: g.begin + 1.06)])
                    model.ripple(from: before, to: after)
                    await model.reload(edits: after)?.value
                    print(String(format: "clipped touch %.2f–%.2f s", g.begin, g.end))
                }
                // DEMO_ANIMATOR_LOOK=<name>, DEMO_ANIMATOR_MOTION=<motion>: that built-in look, that motion.
                if let name = env["DEMO_ANIMATOR_LOOK"], let look = Look.all.first(where: { $0.name == name }) { model.apply(look) }
                if let m = env["DEMO_ANIMATOR_MOTION"], let motion = MotionPreset.named(m) { model.motion = motion }
                // DEMO_ANIMATOR_YAW=<degrees>: the device turned that much in the look (+ to its right).
                if let yaw = env["DEMO_ANIMATOR_YAW"].flatMap(Float.init) { model.style.deviceYawDeg = yaw }
                // DEMO_ANIMATOR_POLISH_TITLE=<words>: instead, one title added as Overlays › Title adds
                // it (at the top, the device made room for it) at DEMO_ANIMATOR_TITLE_AT seconds: a
                // long one reaches under the apps' interface in 9:16, and the room below is the device's.
                if let words = env["DEMO_ANIMATOR_POLISH_TITLE"] {
                    await wait(1.0)
                    model.preview.pause()
                    model.preview.seek(to: model.preview.trimStart + (Double(env["DEMO_ANIMATOR_TITLE_AT"] ?? "") ?? 4.4))
                    model.addTitle()
                    model.editingTitle = nil
                    model.titles[model.titles.count - 1].text = words
                } else {
                    var brief = Title()
                    brief.text = "Plan the week in one place"
                    brief.start = 1
                    brief.duration = 0.8
                    var low = Title()
                    low.text = "Share it"
                    low.start = 3
                    low.duration = 2.5
                    low.y = 0.9
                    low.size = 0.03
                    model.titles += [brief, low]
                }
                // DEMO_ANIMATOR_NO_MOVES=1: without the first pass's zooms, so polishing directs the camera.
                if env["DEMO_ANIMATOR_NO_MOVES"] != nil { model.shots.removeAll { !$0.isDevice } }
                await wait(1.0)
                func describe() -> String {
                    let f = { (t: Double) in String(format: "%.1f", t) }
                    return "length \(f(model.outputLength))s, clips \(model.clipSegments.map { $0.label ?? f($0.duration) }), "
                        + "moves \(model.shots.map { "\($0.kind)@\(f($0.start))+\(f($0.duration))" }), "
                        + "titles \(model.titles.map { "\($0.text.prefix(12))@\(f($0.start))+\(f($0.duration)) y\(String(format: "%.2f", $0.y)) s\(String(format: "%.3f", $0.size))" }), "
                        + "trim \(f(model.preview.trimStart))-\(f(model.preview.trimEnd))"
                }
                // DEMO_ANIMATOR_BEAT_MUSIC=<file>: that music under the video, its beat found; and how
                // far the cuts, titles and camera moves are from it, before polishing and after.
                func beatReport() -> String {
                    let beats = model.musicBeats, t0 = model.preview.trimStart, content = model.preview.trimEnd - t0
                    func off(_ t: Double) -> String { String(format: "%.2f", beats.map { abs($0 - t) }.min() ?? -1) }
                    let cuts = (model.edits?.starts.dropFirst() ?? []).map { $0 - t0 }.filter { $0 > 0.05 && $0 < content - 0.05 }
                    let on = cuts.filter { c in beats.contains { abs($0 - c) < 0.03 } }.count
                    let music = model.audio.clips.first { $0.lane == .music }
                    return "\(model.beatClip.flatMap { model.beatGrids[$0.url] }.map { String(format: "%.1f BPM", $0.bpm) } ?? "no beat"), "
                        + "music start \(String(format: "%.2f", music?.start ?? 0)) in \(String(format: "%.2f", music?.sourceIn ?? 0)), "
                        + "cuts on the beat \(on)/\(cuts.count), titles off it \(model.titles.map { off($0.start) }), "
                        + "camera moves off it \(model.shots.filter { !$0.isDevice }.map { off($0.start) })"
                }
                if let path = env["DEMO_ANIMATOR_BEAT_MUSIC"] {
                    model.addAudio([URL(fileURLWithPath: path)], lane: .music)
                    for _ in 0..<100 where model.beatClip == nil { await wait(0.1) }
                    print("beat before: \(beatReport())")
                }
                let box = { (b: CGRect) in String(format: "x %.3f–%.3f y %.3f–%.3f", b.minX, b.maxX, b.minY, b.maxY) }
                // The device's outline (its body) at `time`, as a box.
                func outline(at time: Double) -> String {
                    guard let s = model.deviceSamples().first(where: { $0.time >= time }),
                          let x0 = s.body.map(\.x).min(), let x1 = s.body.map(\.x).max(),
                          let y0 = s.body.map(\.y).min(), let y1 = s.body.map(\.y).max() else { return "device not known" }
                    return "device at \(String(format: "%.2f", s.time)) s \(box(CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)))"
                }
                let before = model.snapshot
                print("before polish: \(describe())")
                print("issues before: \(model.reviewIssues().map(\.message))")
                // How close the device comes to the frame's edges while the camera holds still.
                do {
                    let busy = Review.cameraBusy(model.shots, content: model.preview.trimEnd - model.preview.trimStart)
                    let still = model.deviceSamples().filter { s in !busy.contains { $0.contains(s.time) } }
                    let xs = still.flatMap { $0.body.map(\.x) }, ys = still.flatMap { $0.body.map(\.y) }
                    if let x0 = xs.min(), let x1 = xs.max(), let y0 = ys.min(), let y1 = ys.max() {
                        print(String(format: "device reach: x %.3f–%.3f y %.3f–%.3f (%d still moments)", x0, x1, y0, y1, still.count))
                    }
                    // Once the motion has come in.
                    let settled = still.filter { $0.time >= 3 }.flatMap { $0.body.map(\.y) }
                    if let y0 = settled.min(), let y1 = settled.max() { print(String(format: "settled reach: y %.3f–%.3f", y0, y1)) }
                }
                // DEMO_ANIMATOR_HOLD=<seconds>: held at 5 s before polishing, for a capture.
                if let hold = env["DEMO_ANIMATOR_HOLD"].flatMap(Double.init) {
                    model.preview.pause()
                    model.preview.seek(to: model.preview.trimStart + 5)
                    print("hold: \(outline(at: 5)); \(model.titles.map { "\($0.text.prefix(12)) \($0.depth) \(box(Review.bounds($0, aspect: model.aspect)))" })")
                    fflush(stdout)
                    await wait(hold)
                }
                // DEMO_ANIMATOR_SHOW_EXPORT=1: the Export sheet with those issues, held open for a capture.
                if env["DEMO_ANIMATOR_SHOW_EXPORT"] != nil {
                    model.preview.pause()
                    model.showExport = true
                    await wait(3.0)
                    print("sheet open")
                    fflush(stdout)
                    await wait(12.0)
                    NSApp.terminate(nil)
                    return
                }
                let ri = model.reviewInput()
                print("review input: content \(String(format: "%.2f", ri.content)), taps \(ri.taps.map { String(format: "%.2f", $0) }), stills \((ri.stills ?? []).map { String(format: "%.2f-%.2f", $0.lowerBound, $0.upperBound) }), pauses \((model.pauses ?? []).map { String(format: "%.2f-%.2f", $0.start, $0.end) }), source \(String(format: "%.2f", model.sourceDuration))")
                model.polishWholeVideo()
                await wait(0.3)
                while model.polishing { await wait(0.1) }
                await wait(1.0)
                print("polish: \(model.directedSummary ?? "no summary"); undo '\(model.undoTitle)'")
                print("after polish: \(describe())")
                if let directed = model.shots.first(where: { $0.kind == .keyframes }) {
                    print("director zoom: \(directed.keys.map(\.zoom).max() ?? 0)")
                    // Where each tap lands in the frame as it happens (0.5, 0.5: the middle).
                    let t0 = model.preview.trimStart
                    let landed = model.editedTouches.tracks.compactMap { track -> String? in
                        guard let p = track.points.first, let f = model.preview.framePoint(at: Double(p.t) - t0, x: p.x, y: p.y) else { return nil }
                        return String(format: "%.2f s at %.2f, %.2f", Double(p.t) - t0, f.x, f.y)
                    }
                    print("taps in frame: \(landed)")
                }
                print("left: \((model.polishIssues ?? []).map { "[\($0.aspect.rawValue)] \($0.message)" })")
                if env["DEMO_ANIMATOR_BEAT_MUSIC"] != nil { print("beat after: \(beatReport())") }
                // Where the device is, against the last title.
                if let t = model.titles.last {
                    print("device: \(outline(at: t.start + t.duration / 2)); title \(box(Review.bounds(t, aspect: model.aspect)))")
                    // DEMO_ANIMATOR_HOLD_AFTER=<seconds>: polished, held halfway through that title.
                    if let hold = env["DEMO_ANIMATOR_HOLD_AFTER"].flatMap(Double.init) {
                        model.preview.pause()
                        model.preview.seek(to: model.preview.trimStart + t.start + t.duration / 2)
                        print("held after")
                        fflush(stdout)
                        await wait(hold)
                    }
                }
                // DEMO_ANIMATOR_SHARE=<seconds>: the review as Share mode's notice sees it, held on
                // screen that long for a capture.
                if let hold = env["DEMO_ANIMATOR_SHARE"] {
                    model.switchMode(to: .share)
                    await wait(1.5)
                    let shapes = ExportPresetSpec.all.filter { model.batchPresets.contains($0.id) && $0.kind != .png }.map(\.aspect)
                    let issues = await model.fullReview(exportShapes: shapes)
                    print("share: destinations \(shapes.map(\.rawValue)), issues \(issues.map { "[\($0.aspect.rawValue)] \($0.message)" })")
                    fflush(stdout)
                    await wait(Double(hold) ?? 0)
                }
                fflush(stdout)
                model.preview.pause()
                await shot("polish-summary")
                if env["DEMO_ANIMATOR_POLISH_UNDO"] != nil {
                    model.undoFirstPass()
                    await wait(1.5)
                    print("after undo: back to before \(model.snapshot == before); \(describe())")
                    // DEMO_ANIMATOR_HOLD_UNDO=<seconds>: then held in Edit mode, for a capture of
                    // what the inspector shows for a selection Undo took away.
                    if let hold = env["DEMO_ANIMATOR_HOLD_UNDO"].flatMap(Double.init) {
                        model.switchMode(to: .edit)
                        print("held undo: selection \(model.selection.map { "\($0)" } ?? "none"), inspected \(model.inspectedItem?.name ?? "nothing")")
                        fflush(stdout)
                        await wait(hold)
                    }
                    fflush(stdout)
                    NSApp.terminate(nil)
                    return
                }
            }
            // DEMO_ANIMATOR_ACCEPT=1: with every suggested zoom accepted.
            print("moments: \(model.activities.map { String(format: "%.1f %@", $0.start, "\($0.kind)") }), suggested zooms at \(model.zoomSuggestions.map { String(format: "%.1f", $0) })")
            if env["DEMO_ANIMATOR_ACCEPT"] != nil {
                model.acceptAllSuggestions()
                print("accepted: \(model.shots.map { String(format: "%.1f–%.1f", $0.start, $0.start + $0.duration) })")
            }
            model.exportMode = .batch
            // DEMO_ANIMATOR_PRESET=<id>: another export preset (a tall template wants "reels").
            model.batchPresets = [env["DEMO_ANIMATOR_PRESET"] ?? "web-1080"]
            model.exportFolder = URL(fileURLWithPath: folder)
            model.switchMode(to: .share)
            await wait(0.8)
            model.startExport()
            await wait(0.5)
            while case .running = model.exportState { await wait(0.1) }
            print("exported: \(model.exportedFiles.map(\.lastPathComponent))")
            fflush(stdout)
            NSApp.terminate(nil)
            return
        }
        // DEMO_ANIMATOR_FRAMINGS=<video> DEMO_ANIMATOR_OUT=<folder>: the settled frame of every
        // device placement at the current aspect, as PNGs named after the placement.
        if let video = env["DEMO_ANIMATOR_FRAMINGS"], let folder = env["DEMO_ANIMATOR_OUT"] {
            model.open(URL(fileURLWithPath: video))
            while model.preview.duration == 0 || model.detectingTaps { await wait(0.1) }
            if let a = env["DEMO_ANIMATOR_ASPECT"], let aspect = OutputAspect.allCases.first(where: { "\($0)" == a }) { model.aspect = aspect }
            model.preview.pause()
            for placement in Placement.allCases {
                placement.apply(to: &model.style)
                model.preview.seek(to: model.preview.trimStart + 2.5)
                await wait(0.7)
                if let image = model.preview.lastFrameImage(),
                   let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: folder).appendingPathComponent("\(placement.rawValue).png") as CFURL, "public.png" as CFString, 1, nil) {
                    CGImageDestinationAddImage(dest, image, nil)
                    CGImageDestinationFinalize(dest)
                }
                print("framing \(placement.rawValue): size \(model.style.deviceScale)")
            }
            // DEMO_ANIMATOR_SIZES=0.78,0.9: the centred device at each size too.
            for size in (env["DEMO_ANIMATOR_SIZES"] ?? "").split(separator: ",").compactMap({ Float($0) }) {
                Placement.center.apply(to: &model.style)
                model.style.deviceScale = size
                model.preview.seek(to: model.preview.trimStart + 2.5)
                await wait(0.7)
                if let image = model.preview.lastFrameImage(),
                   let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: folder).appendingPathComponent("size-\(size).png") as CFURL, "public.png" as CFString, 1, nil) {
                    CGImageDestinationAddImage(dest, image, nil)
                    CGImageDestinationFinalize(dest)
                }
            }
            fflush(stdout)
            NSApp.terminate(nil)
            return
        }
        // DEMO_ANIMATOR_TEMPLATES=<video> DEMO_ANIMATOR_OUT=<folder>: every template on a freshly
        // opened recording (first pass included): frames near the start, in the middle and before
        // the end as PNGs, and whether one Undo takes the template back.
        if let video = env["DEMO_ANIMATOR_TEMPLATES"], let folder = env["DEMO_ANIMATOR_OUT"] {
            model.open(URL(fileURLWithPath: video))
            while model.preview.duration == 0 || model.detectingTaps { await wait(0.1) }
            if let a = env["DEMO_ANIMATOR_ASPECT"], let aspect = OutputAspect.allCases.first(where: { "\($0)" == a }) { model.aspect = aspect }
            await wait(1.2) // let the first pass settle into its undo step
            model.preview.pause()
            func save(_ name: String) {
                guard let image = model.preview.lastFrameImage(),
                      let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: folder).appendingPathComponent(name + ".png") as CFURL, "public.png" as CFString, 1, nil) else { return }
                CGImageDestinationAddImage(dest, image, nil)
                CGImageDestinationFinalize(dest)
            }
            // Resting the pointer on a card: the canvas shows the template, the project doesn't change,
            // and leaving puts the canvas back.
            if let headline = Template.all.first(where: { $0.name == "Headline" }) {
                let project = model.snapshot
                func centre() async -> Double {
                    model.preview.pause()
                    model.preview.seek(to: model.preview.trimStart + 2.0)
                    await wait(0.6)
                    return model.preview.framePoint(x: 0.5, y: 0.5).map { Double($0.x) } ?? -1
                }
                let rest = await centre()
                model.previewTemplate(headline)
                let shown = await centre()
                save("preview-Headline")
                let untouched = model.snapshot == project
                model.previewTemplate(nil)
                let back = await centre()
                print(String(format: "preview: device centre %.2f -> %.2f while previewing -> %.2f after; project unchanged: %@", rest, shown, back, "\(untouched && model.snapshot == project)"))
            }
            for template in Template.all {
                let before = (model.motion, model.titles.count, model.shots.count, model.style.deviceX, model.cards.intro)
                let was = model.snapshot
                model.apply(template, cardName: "Orbito")
                await wait(1.2)
                let length = model.preview.trimEnd - model.preview.trimStart
                for (label, t) in [("a", 2.2), ("b", length * 0.5), ("c", length - 1.4)] {
                    model.preview.seek(to: model.preview.trimStart + t)
                    await wait(0.8)
                    save("\(template.name)-\(label)")
                }
                // Where the device's centre is across the frame through the whole video (0 left, 1 right).
                var track: [String] = []
                var t = 0.0
                while t <= length + 0.001 {
                    if let p = model.preview.framePoint(at: t, x: 0.5, y: 0.5) { track.append(String(format: "%.1f:%.2f", t, p.x)) } else { track.append(String(format: "%.1f:--", t)) }
                    t += 0.5
                }
                print("  centre across: \(track.joined(separator: " "))")
                print("template \(template.name): motion \(model.motion), device x \(model.style.deviceX) size \(model.style.deviceScale), titles \(model.titles.count), moves \(model.shots.count), exit \(model.exitMove.map { "\($0)" } ?? "none"), cards \(model.cards.intro)")
                // (A template that matches what is already there changes nothing, so there is nothing to undo.)
                guard model.snapshot != was else { print("  changed nothing"); continue }
                model.undo(); await wait(0.9)
                let after = (model.motion, model.titles.count, model.shots.count, model.style.deviceX, model.cards.intro)
                print("  one undo puts it back: \(before == after)")
            }
            fflush(stdout)
            NSApp.terminate(nil)
            return
        }
        // DEMO_ANIMATOR_RECORD=<seconds>: records the first running Simulator for that long, stops,
        // and checks the recording opens, printing the folds a Duo's take came with. Needs a Simulator that is running.
        if let seconds = env["DEMO_ANIMATOR_RECORD"].flatMap(Double.init) {
            model.refreshRecordingSources()
            await wait(2.0)
            print("simulators: \(model.simulators.map(\.name))")
            // DEMO_ANIMATOR_RECORD_DEVICE=<name>: that Simulator, not the first.
            let wanted = env["DEMO_ANIMATOR_RECORD_DEVICE"]
            guard let device = model.simulators.first(where: { wanted == nil || $0.name == wanted }) else { print("record: no Simulator is running"); fflush(stdout); NSApp.terminate(nil); return }
            model.recordSimulator(device)
            for _ in 0..<100 where model.screenRecording == nil && model.recordingStatus.isEmpty { await wait(0.1) }
            print("record: started \(model.screenRecording != nil), status '\(model.recordingStatus)'")
            await wait(seconds)
            let file = model.screenRecording?.url
            model.stopRecording()
            for _ in 0..<150 where model.preview.duration == 0 && model.recordingStatus.isEmpty { await wait(0.1) }
            let size = file.flatMap { try? FileManager.default.attributesOfItem(atPath: $0.path)[.size] as? Int } ?? 0
            print(String(format: "record: stopped; file %@ (%d KB); opened %@ at %.1f s; status '%@'", file?.lastPathComponent ?? "none", size / 1024,
                         "\(model.input?.lastPathComponent == file?.lastPathComponent)", model.preview.duration, model.recordingStatus))
            print("record: folds " + model.foldMarkers.map { String(format: "%.2f:", $0.at) + $0.pose.title + ($0.turned == true ? ":turned" : "") }.joined(separator: ", "))
            if let file { try? FileManager.default.removeItem(at: file) } // a test recording: don't leave it in Movies
            fflush(stdout)
            NSApp.terminate(nil)
            return
        }
        if let video = env["DEMO_ANIMATOR_BATCH"], let folder = env["DEMO_ANIMATOR_OUT"] {
            await appearance(false)
            model.open(URL(fileURLWithPath: video))
            while model.preview.duration == 0 || model.detectingTaps { await wait(0.1) }
            model.motion = .float
            model.preview.setTrim(start: 1, end: 4)
            model.exportMode = .batch
            model.batchPresets = ["web-1080", "reels", "gif", "poster"]
            model.exportFolder = URL(fileURLWithPath: folder)
            model.switchMode(to: .share)
            await wait(0.8)
            model.startExport()
            while true {
                if case .running(let p, _) = model.exportState, p > 0.4 { break }
                if case .done = model.exportState { break }
                await wait(0.02)
            }
            await shot("32-export-batch-progress")
            while case .running = model.exportState { await wait(0.1) }
            await shot("33-export-batch-done")
            print("exported: \(model.exportedFiles.map(\.lastPathComponent))")
            NSApp.terminate(nil)
            return
        }
        // DEMO_ANIMATOR_SKIM=<video>: skim the filmstrip, leave (back to the playhead), skim and commit.
        if let video = env["DEMO_ANIMATOR_SKIM"] {
            await appearance(false)
            model.open(URL(fileURLWithPath: video))
            while model.preview.duration == 0 || model.detectingTaps { await wait(0.1) }
            model.switchMode(to: .edit)
            model.preview.pause()
            model.preview.seek(to: 2)
            await wait(0.5)
            model.skim(to: 9)
            await wait(0.6)
            print(String(format: "skimming: preview %.2f anchor %.2f", model.preview.time, model.skimAnchor ?? -1))
            await shot("46-skim")
            model.skim(to: nil)
            await wait(0.3)
            print(String(format: "left: preview %.2f anchor %@", model.preview.time, model.skimAnchor == nil ? "nil" : "set"))
            model.skim(to: 11)
            model.commitSkim()
            model.skim(to: nil)
            await wait(0.3)
            print(String(format: "committed: preview %.2f", model.preview.time))
            NSApp.terminate(nil)
            return
        }
        // DEMO_ANIMATOR_COMMANDS=<video>: the ⌘K bar open, then running a command from it.
        if let video = env["DEMO_ANIMATOR_COMMANDS"] {
            await appearance(false)
            model.open(URL(fileURLWithPath: video))
            while model.preview.duration == 0 || model.detectingTaps { await wait(0.1) }
            model.switchMode(to: .edit)
            model.preview.pause()
            model.showCommands = true
            await shot("44-commands")
            model.showCommands = false
            let cmds = model.paletteCommands
            print("commands \(cmds.count), enabled \(cmds.filter(\.enabled).count)")
            if let c = cmds.first(where: { $0.title == "Format: 9:16 Vertical" }) { c.run() }
            if let c = cmds.first(where: { $0.title == "Add Title at Playhead" }) { c.run() }
            await wait(0.8)
            print("aspect \(model.aspect.rawValue), titles \(model.titles.count)")
            await appearance(true)
            model.showCommands = true
            await shot("45-commands-dark")
            NSApp.terminate(nil)
            return
        }
        // DEMO_ANIMATOR_AUTODIRECT=<video with taps>: suggested zooms, accepting one, Accept All, undo.
        if let video = env["DEMO_ANIMATOR_AUTODIRECT"] {
            await appearance(false)
            model.open(URL(fileURLWithPath: video))
            while model.preview.duration == 0 || model.detectingTaps { await wait(0.1) }
            model.switchMode(to: .edit)
            model.preview.pause()
            model.preview.seek(to: 1)
            await wait(1.0)
            print("taps \(model.touches.tracks.count), suggestions \(model.zoomSuggestions.map { String(format: "%.2f", $0) })")
            await shot("40-autodirect-suggestions")
            if let first = model.zoomSuggestions.first {
                model.acceptSuggestion(first)
                await wait(0.6)
                print("after accept: shots \(model.shots.count), suggestions \(model.zoomSuggestions.count)")
                await shot("41-autodirect-accepted")
            }
            if model.zoomSuggestions.count > 1 {
                model.dismissSuggestion(model.zoomSuggestions[0])
                print("after dismiss: suggestions \(model.zoomSuggestions.count)")
            }
            model.acceptAllSuggestions()
            await wait(0.6)
            print("after accept all: shots \(model.shots.count), suggestions \(model.zoomSuggestions.count)")
            await shot("42-autodirect-all")
            model.undo()
            await wait(0.6)
            print("after undo: shots \(model.shots.count), suggestions \(model.zoomSuggestions.count)")
            await appearance(true)
            await shot("43-autodirect-dark")
            NSApp.terminate(nil)
            return
        }
        if let video = env["DEMO_ANIMATOR_TIMELINE"] {
            await appearance(false)
            model.open(URL(fileURLWithPath: video))
            while model.preview.duration == 0 || model.detectingTaps { await wait(0.1) }
            model.motion = .float
            model.preview.pause()
            if let music = env["DEMO_ANIMATOR_MUSIC"] { model.audio.music = URL(fileURLWithPath: music) }
            model.preview.seek(to: 1.0); model.addTitle()
            if let i = model.titles.indices.last { model.titles[i].text = "Settings, simplified" }
            model.preview.seek(to: 6.5); model.addShot(.orbit)
            model.preview.seek(to: 11.0); model.addShot(.pushIn)
            model.censors.append(Censor(rect: [0.1, 0.2, 0.5, 0.05], start: 3, end: 7, label: "Area"))
            model.preview.seek(to: 9.0); model.splitAtPlayhead(); await wait(1.2)
            model.preview.seek(to: 12.0)
            model.selectedClip = 0
            model.setClipSpeed(2); await wait(1.5)
            let speeds = model.edits?.segments.map { String(format: "%g", $0.speed) }.joined(separator: ",") ?? "-"
            print("clip speeds after selecting clip 1 with playhead in clip 2: \(speeds) (expect 2,1)")
            model.selectedClip = 0
            model.preview.seek(to: 3.0)
            await wait(1.2)
            await shot("30-timeline")
            // Drag the title bar 100 pt right with real mouse events.
            if let w = mainWindow(), let before = model.titles.first?.start {
                let h = w.contentView?.bounds.height ?? 900
                func mouse(_ type: NSEvent.EventType, _ x: CGFloat) {
                    if let e = NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: h - 780), modifierFlags: [],
                                                  timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                                  context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                        NSApp.postEvent(e, atStart: false)
                    }
                }
                mouse(.leftMouseDown, 515)
                await wait(0.1)
                for k in 1...10 { mouse(.leftMouseDragged, 515 + CGFloat(k) * 10); await wait(0.03) }
                mouse(.leftMouseUp, 615)
                await wait(0.8)
                print(String(format: "title start %.2f -> %.2f s", before, model.titles.first?.start ?? -1))
            }
            await appearance(true)
            await shot("31-timeline-dark")
            NSApp.terminate(nil)
            return
        }
        if let video = env["DEMO_ANIMATOR_KEYS"] {
            await appearance(false)
            model.open(URL(fileURLWithPath: video))
            while model.preview.duration == 0 || model.detectingTaps { await wait(0.1) }
            await wait(0.8)
            model.preview.pause()
            model.preview.seek(to: 2.0)
            mainWindow()?.makeFirstResponder(nil)
            func key(_ code: UInt16, _ chars: String, shift: Bool = false) async {
                guard let w = mainWindow(),
                      let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: shift ? .shift : [],
                                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                               context: nil, characters: chars, charactersIgnoringModifiers: chars,
                                               isARepeat: false, keyCode: code) else { return }
                NSApp.postEvent(e, atStart: false)
                await wait(0.3)
            }
            for _ in 0..<3 { await key(124, String(UnicodeScalar(NSRightArrowFunctionKey)!)) }
            print(String(format: "after 3x right: %.3f (expect 2.100)", model.preview.time))
            await key(124, String(UnicodeScalar(NSRightArrowFunctionKey)!), shift: true)
            print(String(format: "after shift-right: %.3f (expect 3.100)", model.preview.time))
            await key(34, "i")
            print(String(format: "after I: trim starts %.3f", model.preview.trimStart))
            await key(49, " ")
            print("after space: playing \(model.preview.isPlaying)")
            await key(40, "k")
            print("after K: playing \(model.preview.isPlaying)")
            model.preview.setTrim(start: 0, end: model.preview.duration)
            model.aspect = .portrait
            model.showSafeZones = true
            model.motion = .float
            await wait(2.5)
            model.preview.pause()
            model.findPrivateInfo()
            await wait(1.5)
            model.mode = .style
            model.apply(Look.all[4])
            await wait(1.5)
            await shot("28-stage-safezones-activity")
            model.cancelActivity()
            await wait(0.5)
            print("after cancel: scanning \(model.scanningPrivacy), activity \(model.activity == nil ? "none" : "shown")")
            await appearance(true)
            await shot("29-stage-dark")
            NSApp.terminate(nil)
            return
        }
        if let video = env["DEMO_ANIMATOR_UNDO"] {
            model.open(URL(fileURLWithPath: video))
            while model.preview.duration == 0 || model.detectingTaps { await wait(0.1) }
            await wait(1.0)
            func state(_ label: String) {
                print(String(format: "%@: softness %.2f, titles %d, clips %d | menu: '%@' / '%@'", label,
                             model.style.shadowSoftness, model.titles.count, model.clipSegments.count,
                             model.undoTitle, model.redoTitle))
            }
            state("start")
            for i in 1...10 { model.style.shadowSoftness = 0.5 + Float(i) * 0.04; await wait(0.03) }
            await wait(0.8)
            model.addTitle()
            await wait(0.8)
            model.preview.seek(to: 5)
            model.splitAtPlayhead()
            await wait(1.5)
            state("after drag + title + split")
            model.undo(); await wait(1.5); state("undo 1")
            model.undo(); await wait(1.0); state("undo 2")
            model.undo(); await wait(1.0); state("undo 3")
            model.redo(); await wait(1.0); state("redo 1")
            NSApp.terminate(nil)
            return
        }
        if let video = env["DEMO_ANIMATOR_PRIVACY"] {
            await appearance(false)
            model.open(URL(fileURLWithPath: video))
            while model.preview.duration == 0 || model.detectingTaps { await wait(0.1) }
            model.motion = .static
            model.aspect = .portrait
            model.preview.pause()
            model.crop.top = CropSettings.statusBar
            model.findPrivateInfo()
            while model.scanningPrivacy { await wait(0.2) }
            print("privacy: \(model.privacyStatus), \(model.censors.count) regions")
            model.preview.seek(to: 1.0)
            await wait(1.2)
            model.mode = .edit; model.inspectClip()
            await wait(0.4)
            await shot("27-privacy")
            NSApp.terminate(nil)
            return
        }
        if let video = env["DEMO_ANIMATOR_CAMERA"] {
            await appearance(false)
            model.open(URL(fileURLWithPath: video))
            while model.preview.duration == 0 || model.detectingTaps { await wait(0.1) }
            model.motion = .static
            model.preview.pause()
            model.preview.seek(to: 1.0)
            await wait(0.5)
            model.addShot(.orbit)
            model.preview.seek(to: 5.0)
            await wait(0.8)
            model.addShot(.zoomToArea)
            print("drawing: \(model.drawingZoom)")
            await shot("26-zoom-draw")
            let ok = model.finishZoomArea(from: CGPoint(x: 0.43, y: 0.3), to: CGPoint(x: 0.57, y: 0.45))
            if let z = model.shots.last {
                print("zoom added \(ok): rect \(z.rect.map { String(format: "%.2f", $0) }), \(String(format: "%.1f-%.1f s", z.start, z.start + z.duration))")
            }
            model.preview.seek(to: 6.4)
            await wait(1.2)
            model.mode = .edit; model.selectedShot = model.shots.last?.id
            await wait(0.4)
            await shot("25-camera")
            NSApp.terminate(nil)
            return
        }
        if let video = env["DEMO_ANIMATOR_EDITS"] {
            await appearance(false)
            model.open(URL(fileURLWithPath: video))
            while model.preview.duration == 0 || model.detectingTaps { await wait(0.1) }
            model.motion = .float
            model.preview.pause()
            func settle() async { await wait(1.0) }
            print(String(format: "start %.2f s", model.preview.duration))
            model.preview.seek(to: 4.0); model.splitAtPlayhead(); await settle()
            model.preview.seek(to: 8.0); model.splitAtPlayhead(); await settle()
            model.preview.seek(to: 5.0); model.setClipSpeed(2); await settle()
            print(String(format: "after 2x on 4-8: %.2f s (expect 14.17)", model.preview.duration))
            model.preview.seek(to: 8.0); model.freezeAtPlayhead(seconds: 2); await settle()
            print(String(format: "after 2 s freeze: %.2f s (expect 16.17)", model.preview.duration))
            model.preview.setTrim(start: 1.0, end: 3.0)
            model.cutTrimmedRange(); await settle()
            print(String(format: "after cutting 1-3: %.2f s (expect 14.17), %d clips", model.preview.duration, model.clipSegments.count))
            model.preview.seek(to: 7.0)
            await wait(1.2)
            await shot("24-edits")
            NSApp.terminate(nil)
            return
        }
        if let video = env["DEMO_ANIMATOR_TITLES"] {
            await appearance(false)
            model.open(URL(fileURLWithPath: video))
            while model.preview.duration == 0 || model.detectingTaps { await wait(0.1) }
            model.motion = .float
            model.preview.pause()
            model.preview.seek(to: 0)
            model.addTitle()
            if let i = model.titles.indices.last {
                model.titles[i].text = "Settings, simplified"
                model.titles[i].background = .pill
                model.titles[i].animIn = .pop
            }
            model.preview.seek(to: 2.0)
            model.mode = .edit; model.selectedTitle = model.titles.last?.id
            await wait(1.2)
            scrollInspector(to: 0)
            await shot("22-text")
            model.selectedTitle = nil
            model.titles = []
            model.cards.intro = true
            model.cards.name = "Orbito"
            model.cards.tagline = "Screen recordings, made beautiful"
            if let logo = env["DEMO_ANIMATOR_LOGO"] { model.cards.logo = URL(fileURLWithPath: logo) }
            model.preview.seek(to: model.preview.holdTime(.intro))
            await wait(1.2)
            await appearance(true)
            scrollInspector(to: 0)
            await shot("23-intro-card-dark")
            NSApp.terminate(nil)
            return
        }
        if let audioVideo = env["DEMO_ANIMATOR_AUDIO"], let music = env["DEMO_ANIMATOR_MUSIC"] {
            await appearance(false)
            model.open(URL(fileURLWithPath: audioVideo))
            while model.preview.duration == 0 || model.detectingTaps { await wait(0.1) }
            model.motion = .float
            model.audio.music = URL(fileURLWithPath: music)
            await wait(1.5)
            model.mode = .edit; model.select(.music)
            print("preview: recording audio \(model.preview.hasRecordingAudio), music playing \(model.preview.isMusicPlaying), playing \(model.preview.isPlaying)")
            scrollInspectorToBottom()
            await shot("21-audio")
            NSApp.terminate(nil)
            return
        }
        if let tapsVideo = env["DEMO_ANIMATOR_TAPS"] {
            await appearance(false)
            model.open(URL(fileURLWithPath: tapsVideo))
            while model.preview.duration == 0 { await wait(0.1) }
            while model.detectingTaps || model.touches.isEmpty { await wait(0.1) }
            print("taps detected: \(model.touches.tracks.count)")
            model.motion = .float
            model.preview.pause()
            model.preview.seek(to: 5.06)
            await wait(1.0)
            await shot("16-taps")
            // Picking: a click at the preview centre should land near the screen centre.
            let before = model.touches.tracks.count
            model.preview.seek(to: 7.0)
            await wait(0.5)
            model.addTap(previewX: 0.5, previewY: 0.5)
            if let added = model.touches.tracks.first(where: { abs($0.begin - 7.0) < 0.01 }) {
                print(String(format: "manual tap added at (%.2f, %.2f), count %d -> %d",
                             added.points[0].x, added.points[0].y, before, model.touches.tracks.count))
            } else {
                print("manual tap NOT added")
            }
            model.addingTaps = true
            model.preview.seek(to: 7.12)
            await wait(0.8)
            await appearance(true)
            await shot("17-taps-add-dark")
            model.addingTaps = false
            await appearance(false)
            model.style.autoZoom = 0.5
            model.preview.seek(to: 2.35)
            await wait(1.0)
            await shot("19-auto-zoom")
            NSApp.terminate(nil)
            return
        }
        await appearance(false); await shot("01-empty-light")
        await appearance(true); await shot("02-empty-dark")
        guard let input = env["DEMO_ANIMATOR_INPUT"] else { NSApp.terminate(nil); return }
        await appearance(false)
        model.open(URL(fileURLWithPath: input))
        while model.preview.duration == 0 { await wait(0.1) }
        await wait(2.0)
        model.preview.setTrim(start: 1.5, end: 11.0)
        await wait(1.0)
        await shot("03-loaded-light")
        await appearance(true)
        model.motion = .spinReveal
        model.backgroundMode = .blur
        await wait(1.5)
        await shot("04-loaded-dark-blur")
        await appearance(false)
        model.backgroundMode = .auto
        model.motion = .tiltSlide
        model.aspect = .portrait
        await wait(1.0)
        await shot("05-portrait")
        model.aspect = .landscape
        model.motion = .float
        model.style.reflection = 0.6
        await wait(1.5)
        await shot("13-reflection")
        await appearance(true)
        model.style.flat = true
        model.motion = .parallaxTilt
        await wait(1.5)
        await shot("14-flat-dark")
        await appearance(false)
        model.style = defaultStyle
        model.motion = .tiltSlide
        model.quality = .hd1080
        model.exportURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("demo-animator-shot.mp4")
        model.showExport = true
        await wait(0.8)
        await shot("06-export-sheet")
        model.startExport()
        while true {
            if case .running(let p, _) = model.exportState, p > 0.35 { break }
            if case .done = model.exportState { break }
            await wait(0.02)
        }
        await shot("07-export-progress")
        while case .running = model.exportState { await wait(0.1) }
        await shot("08-export-done")
        await appearance(true); await shot("09-export-done-dark")
        try? FileManager.default.removeItem(at: model.exportURL!)
        if let still = env["DEMO_ANIMATOR_STILL"] {
            model.showExport = false
            model.resetExport()
            await appearance(false)
            model.open(URL(fileURLWithPath: still))
            while !model.preview.isStill || model.videoSummary.isEmpty { await wait(0.1) }
            model.motion = .float
            await wait(2.5)
            await shot("10-screenshot-input")
            model.outputKind = .gif
            model.showExport = true
            await shot("11-export-gif")
            model.outputKind = .png
            await shot("12-export-image")
        }
        NSApp.terminate(nil)
    }

    static func scrollInspectorToBottom() { scrollInspector(to: 1) }

    /// Scrolls the inspector (the right-hand scroll view) to a fraction of its length.
    static func scrollInspector(to fraction: Double) {
        guard let window = mainWindow(), let root = window.contentView else { return }
        var views: [NSScrollView] = []
        func collect(_ v: NSView) {
            if let s = v as? NSScrollView { views.append(s) }
            v.subviews.forEach(collect)
        }
        collect(root)
        guard let inspector = views.max(by: { $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX }),
              let doc = inspector.documentView else { return }
        let range = max(0, doc.bounds.height - inspector.contentView.bounds.height)
        let y = doc.isFlipped ? range * fraction : range * (1 - fraction)
        inspector.contentView.scroll(to: NSPoint(x: 0, y: y))
        inspector.reflectScrolledClipView(inspector.contentView)
    }

    static func mainWindow() -> NSWindow? {
        NSApp.windows.first { $0.isVisible && $0.sheetParent == nil && $0.frame.width > 600 }
    }

    /// Captures a window's view hierarchy (and an attached sheet) without screen-recording
    /// permission. The live preview is an IOSurface layer, which view caching skips, so its last
    /// frame is drawn in at the preview's position.
    static func save(_ url: URL, preview: PreviewController) {
        guard let window = mainWindow(), let frameView = window.contentView?.superview else { return }
        let bounds = frameView.bounds
        guard let rep = frameView.bitmapImageRepForCachingDisplay(in: bounds) else { return }
        frameView.cacheDisplay(in: bounds, to: rep)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        if let pv = findView(frameView, where: { String(describing: type(of: $0)).contains("PreviewNSView") }),
           let img = preview.lastFrameImage() {
            let r = frameView.convert(pv.bounds, from: pv)
            let ar = CGFloat(img.width) / CGFloat(img.height)
            var fit = r
            if r.width / r.height > ar { fit.size.width = r.height * ar } else { fit.size.height = r.width / ar }
            fit.origin.x = r.midX - fit.width / 2
            fit.origin.y = r.midY - fit.height / 2
            NSGraphicsContext.current?.cgContext.draw(img, in: fit)
        }
        if let sheet = window.attachedSheet, let sv = sheet.contentView?.superview,
           let srep = sv.bitmapImageRepForCachingDisplay(in: sv.bounds) {
            sv.cacheDisplay(in: sv.bounds, to: srep)
            let origin = NSPoint(x: sheet.frame.minX - window.frame.minX, y: sheet.frame.minY - window.frame.minY)
            // Dim the parent like the sheet's backdrop, then draw the sheet with a soft shadow.
            NSColor.black.withAlphaComponent(0.12).setFill()
            bounds.fill(using: .sourceOver)
            let ctx = NSGraphicsContext.current!.cgContext
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 30, color: NSColor.black.withAlphaComponent(0.35).cgColor)
            srep.draw(in: NSRect(origin: origin, size: sv.bounds.size))
            ctx.restoreGState()
        }
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    static func findView(_ root: NSView, where match: (NSView) -> Bool) -> NSView? {
        if match(root) { return root }
        for sub in root.subviews { if let hit = findView(sub, where: match) { return hit } }
        return nil
    }
}
