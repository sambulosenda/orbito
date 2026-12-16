import AVFoundation
import AnimatorBindings
import CoreGraphics
import Foundation
import ImageIO

/// What the user picked for the background. Resolved to renderer settings per video.
public enum BackgroundChoice: Equatable, @unchecked Sendable {
    /// Gradient from the video's own colours (k-means in the Rust core).
    case auto
    case gradient(top: Rgb, bottom: Rgb)
    case solid(Rgb)
    case image(URL)
    case blurredVideo
    /// Nothing behind the device: exports keep alpha (PNG, ProRes 4444).
    case transparent
    /// A video playing (looped) behind the scene.
    case video(URL)

    public var videoURL: URL? { if case .video(let url) = self { return url }; return nil }

    public var name: String {
        switch self {
        case .auto: return "auto"
        case .gradient: return "gradient"
        case .solid: return "solid"
        case .image: return "image"
        case .blurredVideo: return "blur"
        case .transparent: return "transparent"
        case .video: return "video"
        }
    }
}

public struct ResolvedBackground: @unchecked Sendable {
    public var kind: BackgroundKind
    public var top: Rgb
    public var bottom: Rgb

    func apply(to settings: inout RenderSettings) {
        settings.background = kind
        settings.bgTop = top
        settings.bgBottom = bottom
    }
}

public enum BackgroundError: Error, CustomStringConvertible {
    case unreadableImage(URL)
    public var description: String {
        switch self {
        case .unreadableImage(let url): return "could not read background image \(url.path)"
        }
    }
}

public extension Rgb {
    /// Parses "#RRGGBB" or "RRGGBB".
    init?(hex: String) {
        let h = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return nil }
        self.init(r: Float((v >> 16) & 0xff) / 255, g: Float((v >> 8) & 0xff) / 255, b: Float(v & 0xff) / 255)
    }

    /// "#RRGGBB".
    var hexString: String {
        func byte(_ c: Float) -> Int { Int((min(1, max(0, c.isFinite ? c : 0)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(r), byte(g), byte(b))
    }
}

/// Draws `image` into a tightly packed RGBA8 sRGB buffer, scaled so the long edge is at most `maxEdge`.
func rgbaPixels(_ image: CGImage, maxEdge: Int) -> (Data, Int, Int) {
    let scale = min(1.0, Double(maxEdge) / Double(max(image.width, image.height)))
    let w = max(1, Int(Double(image.width) * scale)), h = max(1, Int(Double(image.height) * scale))
    var data = Data(count: w * h * 4)
    data.withUnsafeMutableBytes { buf in
        let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    return (data, w, h)
}

public func paletteColors(_ image: CGImage) -> (Rgb, Rgb) {
    let (px, _, _) = rgbaPixels(image, maxEdge: 96)
    let c = autoBackgroundColors(rgba: px)
    return (c[0], c[1])
}

/// The app's accent in a frame of its recording: the most common strong colour (saturated and
/// bright, as an app's buttons, highlights and charts are), however little of the screen it
/// covers. Nil when the frame has none (a grey or black-and-white screen).
public func accentColor(_ image: CGImage) -> Rgb? {
    let (px, _, _) = rgbaPixels(image, maxEdge: 128)
    var bins = [(weight: Float, r: Float, g: Float, b: Float)](repeating: (0, 0, 0, 0), count: 24)
    var count = 0
    for i in stride(from: 0, to: px.count - 3, by: 4) {
        let a = Float(px[i + 3]) / 255
        guard a > 0.5 else { continue }
        count += 1
        let (r, g, b) = (Float(px[i]) / 255 / a, Float(px[i + 1]) / 255 / a, Float(px[i + 2]) / 255 / a)
        let hi = max(r, g, b), lo = min(r, g, b)
        guard hi > 0.45, hi - lo > 0.3 else { continue }
        let s = (hi - lo) / hi
        guard s > 0.45 else { continue }
        var h: Float
        if hi == r { h = (g - b) / (hi - lo) } else if hi == g { h = 2 + (b - r) / (hi - lo) } else { h = 4 + (r - g) / (hi - lo) }
        h = (h / 6).truncatingRemainder(dividingBy: 1)
        if h < 0 { h += 1 }
        let k = min(23, Int(h * 24)), w = s * hi
        bins[k].weight += w
        bins[k].r += r * w
        bins[k].g += g * w
        bins[k].b += b * w
    }
    // The strongest hue, with its neighbours (a colour's shades straddle a bin's edge).
    guard count > 0, let top = bins.indices.max(by: { bins[$0].weight < bins[$1].weight }) else { return nil }
    let near = [(top + 23) % 24, top, (top + 1) % 24].map { bins[$0] }
    let weight = near.reduce(0) { $0 + $1.weight }
    // At least a few dots' worth: a third of a percent of the frame.
    guard weight > Float(count) * 0.003 else { return nil }
    let sum = near.reduce((Float(0), Float(0), Float(0))) { ($0.0 + $1.r, $0.1 + $1.g, $0.2 + $1.b) }
    return Rgb(r: min(1, sum.0 / weight), g: min(1, sum.1 / weight), b: min(1, sum.2 / weight))
}

public enum BackgroundResolver {
    /// A frame from early in the video (after the intro), right way up, for palette extraction.
    public static func thumbnail(_ asset: AVAsset, duration: Double) async throws -> CGImage {
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 192, height: 192)
        let t = CMTime(seconds: min(1.0, duration * 0.3), preferredTimescale: 600)
        return try await gen.image(at: t).image
    }

    public static func resolve(_ choice: BackgroundChoice, poster: CGImage) throws -> ResolvedBackground {
        switch choice {
        case .gradient(let top, let bottom):
            return ResolvedBackground(kind: .gradient, top: top, bottom: bottom)
        case .solid(let c):
            let dark = Rgb(r: c.r * 0.3, g: c.g * 0.3, b: c.b * 0.3)
            return ResolvedBackground(kind: .solid, top: c, bottom: dark)
        case .image(let url):
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
                throw BackgroundError.unreadableImage(url)
            }
            let (px, w, h) = rgbaPixels(img, maxEdge: 3840)
            let (top, bottom) = paletteColors(img)
            return ResolvedBackground(kind: .image(rgba: px, width: UInt32(w), height: UInt32(h)), top: top, bottom: bottom)
        case .video:
            // The recording's palette tints reflections; the frames come with each render.
            let (top, bottom) = paletteColors(poster)
            return ResolvedBackground(kind: .video, top: top, bottom: bottom)
        case .transparent:
            // The palette still tints the device's reflections.
            let (top, bottom) = paletteColors(poster)
            return ResolvedBackground(kind: .transparent, top: top, bottom: bottom)
        case .auto, .blurredVideo:
            let (top, bottom) = paletteColors(poster)
            return ResolvedBackground(kind: choice == .auto ? .gradient : .blurredVideo, top: top, bottom: bottom)
        }
    }
}
