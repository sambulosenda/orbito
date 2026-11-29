import AnimatorBindings
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Pictures on the video (a logo, a sticker, a screenshot): titles that show a picture in place
/// of words (`Title.image`), drawn into overlay layers at the size they show, with the title's
/// shadow, and placed, timed and animated as titles are. Layers are rebuilt on every drag and
/// keystroke, so each picture is decoded once per size it's drawn at.
extension TitleRenderer {
    /// The kinds of picture that can be shown (what ImageIO reads, without SVG or PDF).
    public static let pictureTypes: [UTType] = [.png, .jpeg, .heic, .heif, .tiff, .gif, .webP, .bmp]

    private final class Drawn {
        let data: Data, width: Int, height: Int
        /// Height on screen as a fraction of the frame height.
        let size: Float
        init(data: Data, width: Int, height: Int, size: Float) {
            self.data = data; self.width = width; self.height = height; self.size = size
        }
    }

    private final class Shape {
        let aspect: Double
        init(_ aspect: Double) { self.aspect = aspect }
    }

    private static let drawn: NSCache<NSString, Drawn> = {
        let cache = NSCache<NSString, Drawn>()
        cache.totalCostLimit = 384 << 20
        return cache
    }()

    private static let shapes = NSCache<NSString, Shape>()

    /// Changes when the file does, so a picture replaced on disk is read again.
    private static func version(_ url: URL) -> String {
        let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        return "\(url.path)|\(date?.timeIntervalSince1970 ?? 0)"
    }

    /// Width over height of the picture as it shows (turned the way its EXIF orientation says),
    /// or nil when it can't be read.
    public static func pictureAspect(_ url: URL) -> Double? {
        let key = version(url) as NSString
        if let hit = shapes.object(forKey: key) { return hit.aspect }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Double, let h = props[kCGImagePropertyPixelHeight] as? Double,
              w > 0, h > 0 else { return nil }
        let orientation = props[kCGImagePropertyOrientation] as? Int ?? 1
        let aspect = (5...8).contains(orientation) ? h / w : w / h
        shapes.setObject(Shape(aspect), forKey: key)
        return aspect
    }

    static func pictureLayers(_ t: Title, frame: CGSize, start: Double, end: Double) -> [OverlayLayer] {
        guard end > start, let url = t.image, let pic = picturePixels(t, url: url, frame: frame) else { return [] }
        // Letters can't stagger in a picture: their nearest whole-picture move instead.
        return [OverlayLayer(rgba: pic.data, width: UInt32(pic.width), height: UInt32(pic.height),
                             x: t.x, y: t.y, size: pic.size, start: start, end: end,
                             animIn: t.animIn.wholeEquivalent, animOut: t.animOut.wholeEquivalent,
                             durIn: 0.6, durOut: 0.45, depth: t.depth, pieces: [], rotationDeg: t.rotation)]
    }

    /// The picture at its size in a frame of `frame` pixels, with room around it for its shadow.
    /// A square picture with no see-through corners is an app icon as exported: it gets the
    /// icon's rounded corners, as a card's logo does.
    private static func picturePixels(_ t: Title, url: URL, frame: CGSize) -> Drawn? {
        guard frame.width > 0, frame.height > 0, let aspect = pictureAspect(url), aspect.isFinite, aspect > 0 else { return nil }
        let onScreen = CGFloat(t.size) * min(frame.width, frame.height)
        // Drawn no larger than a texture can be; the renderer stretches it to its size on screen.
        let largest: CGFloat = 8192
        let h = max(2, min(onScreen, largest / max(1, CGFloat(aspect)), largest * 0.8))
        let w = max(2, h * CGFloat(aspect))
        let blur = t.shadow ? h * 0.035 * CGFloat(t.shadowBlur) : 0
        let offset = CGSize(width: h * 0.25 * CGFloat(t.shadowX), height: -h * (0.015 + 0.25 * CGFloat(t.shadowY)))
        let margin = t.shadow ? ceil(blur * 2 + max(abs(offset.width), abs(offset.height))) + 2 : 2
        let pw = Int(ceil(w + 2 * margin)), ph = Int(ceil(h + 2 * margin))
        guard pw > 0, ph > 0, pw <= 16384, ph <= 16384 else { return nil }

        let key = [version(url), "\(pw)x\(ph)", "\(t.shadow)", "\(t.shadowBlur)", "\(t.shadowStrength)",
                   "\(t.shadowX)", "\(t.shadowY)", "\(t.shadowColor.r),\(t.shadowColor.g),\(t.shadowColor.b)"]
            .joined(separator: "|") as NSString
        let size = Float((CGFloat(ph) * onScreen / h) / frame.height)
        if let hit = drawn.object(forKey: key) {
            return Drawn(data: hit.data, width: hit.width, height: hit.height, size: size)
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: Int(ceil(max(w, h))),
              ] as CFDictionary) else { return nil }
        let icon = abs(aspect - 1) < 0.08 && !hasClearCorners(image)
        var data = Data(count: pw * ph * 4)
        let ok = data.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: pw * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .high
            let rect = CGRect(x: margin, y: margin, width: w, height: h)
            if t.shadow {
                let c = t.shadowColor
                ctx.setShadow(offset: offset, blur: blur,
                              color: CGColor(srgbRed: CGFloat(c.r), green: CGFloat(c.g), blue: CGFloat(c.b),
                                             alpha: min(1, 0.4 * CGFloat(t.shadowStrength))))
            }
            if icon {
                let path = CGPath(roundedRect: rect, cornerWidth: h * 0.225, cornerHeight: h * 0.225, transform: nil)
                ctx.addPath(path)
                ctx.setFillColor(CGColor(gray: 1, alpha: 1))
                ctx.fillPath()
                ctx.setShadow(offset: .zero, blur: 0, color: nil)
                ctx.addPath(path)
                ctx.clip()
                ctx.draw(image, in: rect)
            } else if t.shadow {
                // The shadow of the picture as a whole, not of each see-through part over another.
                ctx.beginTransparencyLayer(auxiliaryInfo: nil)
                ctx.draw(image, in: rect)
                ctx.endTransparencyLayer()
            } else {
                ctx.draw(image, in: rect)
            }
            return true
        }
        guard ok else { return nil }
        drawn.setObject(Drawn(data: data, width: pw, height: ph, size: size), forKey: key, cost: data.count)
        return Drawn(data: data, width: pw, height: ph, size: size)
    }
}
