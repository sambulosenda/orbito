import AnimatorBindings
import CoreGraphics
import CoreImage
import CoreVideo
import Foundation
import Observation

/// Renders small stills of the scene with the real engine, for preset thumbnails and hover previews.
/// Views observe only `generation`; the rest is ignored by observation because `image(_:at:)`
/// fills the cache while views draw, and a tracked write there would redraw them again.
@MainActor
@Observable
public final class ThumbnailRenderer {
    public let width: Int
    public let height: Int
    @ObservationIgnored private var renderer: FrameRenderer?
    @ObservationIgnored private var input: CVPixelBuffer?
    @ObservationIgnored private var output: CVPixelBuffer?
    @ObservationIgnored private let ci = CIContext(options: [.cacheIntermediates: false])
    @ObservationIgnored private var cache: [String: CGImage] = [:]
    /// Bumped when the poster or look changes, so views re-request their stills.
    public private(set) var generation = 0

    public init(width: Int = 320, height: Int = 240) {
        self.width = width
        self.height = height
        output = makeIOSurfaceBuffer(width: width, height: height)
    }

    /// Sets the image shown on the phone screen (a video frame, or a placeholder) and the look.
    public func configure(poster: CGImage?, palette: [Rgb], style: Style) {
        use(try? FrameRenderer(settings: settings(poster: poster, palette: palette, style: style)))
    }

    /// The same without holding up the window: for a desk, whose room takes a while to read.
    public func configureAside(poster: CGImage?, palette: [Rgb], style: Style) async {
        let settings = settings(poster: poster, palette: palette, style: style)
        use(await Task.detached(priority: .utility) { try? FrameRenderer(settings: settings) }.value)
    }

    private func use(_ made: FrameRenderer?) {
        renderer = made
        cache.removeAll()
        generation += 1
    }

    private func settings(poster: CGImage?, palette: [Rgb], style: Style) -> RenderSettings {
        let screen = poster ?? Self.placeholderScreen()
        input = makeIOSurfaceBuffer(from: screen)
        DeviceModels.configure()
        var settings = defaultRenderSettings(width: UInt32(width), height: UInt32(height),
                                             screenAspect: Float(screen.width) / Float(screen.height))
        settings.msaa = 4
        if palette.count == 2 {
            settings.bgTop = palette[0]
            settings.bgBottom = palette[1]
        }
        Bezels.prepare(deviceModel: style.deviceModel)
        settings.style = style
        // A picture of the look or the motion: a laptop opening from shut would still be shut in it.
        settings.style.lidIntro = false
        return settings
    }

    public func image(_ preset: MotionPreset, at t: Double, cached: Bool = true) -> CGImage? {
        let key = "\(preset)-\(Int(t * 1000))"
        if cached, let hit = cache[key] { return hit }
        if renderer == nil { configure(poster: nil, palette: [], style: defaultStyle) }
        guard let renderer, let input, let output,
              let inPtr = try? ioSurfacePointer(input), let outPtr = try? ioSurfacePointer(output) else { return nil }
        renderer.setPreset(preset: preset)
        guard (try? renderer.renderFrame(t: t, inputSurface: inPtr, outputSurface: outPtr)) != nil else { return nil }
        let img = ci.createCGImage(CIImage(cvPixelBuffer: output), from: CGRect(x: 0, y: 0, width: width, height: height),
                                   format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        if cached, let img { cache[key] = img }
        return img
    }


    /// A neutral, app-like screen used before a video is loaded.
    public static func placeholderScreen() -> CGImage {
        let w = 390, h = 844
        let wf = CGFloat(w), hf = CGFloat(h)
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 0.97, green: 0.97, blue: 0.98, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        // Title bar and large title.
        ctx.setFillColor(CGColor(srgbRed: 0.11, green: 0.11, blue: 0.13, alpha: 1))
        ctx.fill(CGRect(x: 24, y: hf - 150, width: 180, height: 30))
        // Cards.
        for i in 0..<4 {
            let y = hf - 230 - CGFloat(i) * 150
            ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            ctx.addPath(CGPath(roundedRect: CGRect(x: 16, y: y - 110, width: wf - 32, height: 126),
                               cornerWidth: 16, cornerHeight: 16, transform: nil))
            ctx.fillPath()
            let hue: [(CGFloat, CGFloat, CGFloat)] = [(0.0, 0.48, 1.0), (0.2, 0.78, 0.35), (1.0, 0.58, 0.0), (0.69, 0.32, 0.87)]
            ctx.setFillColor(CGColor(srgbRed: hue[i].0, green: hue[i].1, blue: hue[i].2, alpha: 1))
            ctx.addPath(CGPath(roundedRect: CGRect(x: 32, y: y - 70, width: 56, height: 56), cornerWidth: 12, cornerHeight: 12, transform: nil))
            ctx.fillPath()
            ctx.setFillColor(CGColor(srgbRed: 0.2, green: 0.2, blue: 0.22, alpha: 1))
            ctx.fill(CGRect(x: 104, y: y - 34, width: 160, height: 14))
            ctx.setFillColor(CGColor(srgbRed: 0.75, green: 0.75, blue: 0.78, alpha: 1))
            ctx.fill(CGRect(x: 104, y: y - 62, width: 210, height: 10))
        }
        // Tab bar.
        ctx.setFillColor(CGColor(srgbRed: 0.93, green: 0.93, blue: 0.95, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: 84))
        return ctx.makeImage()!
    }
}
