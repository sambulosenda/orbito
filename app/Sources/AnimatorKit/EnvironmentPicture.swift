import AnimatorBindings
import CoreGraphics
import Foundation
import ImageIO

/// A picture that lights the device in place of a studio: a panorama (equirectangular, its
/// centre facing the camera) ideally, though any picture gives coloured light and reflections.
/// A `.hdr` keeps its full range; other pictures are read as 8-bit sRGB.
public enum EnvironmentPicture {
    private static let cache = NSCache<NSURL, Decoded>()

    private final class Decoded {
        let width: UInt32, height: UInt32, rgba: Data
        init(width: UInt32, height: UInt32, rgba: Data) { self.width = width; self.height = height; self.rgba = rgba }
    }

    /// Lights `renderer` with the picture at `url`; nil goes back to the style's studio.
    public static func apply(_ url: URL?, to renderer: FrameRenderer) {
        guard let url else {
            try? renderer.setEnvironmentImage(width: 0, height: 0, rgba: Data())
            return
        }
        if url.pathExtension.lowercased() == "hdr", (try? renderer.setEnvironmentHdr(path: url.path)) != nil { return }
        guard let picture = decode(url) else { return }
        try? renderer.setEnvironmentImage(width: picture.width, height: picture.height, rgba: picture.rgba)
    }

    /// The picture as RGBA8 sRGB, at most 2048 pixels wide (an environment is soft; more is waste).
    private static func decode(_ url: URL) -> Decoded? {
        if let hit = cache.object(forKey: url as NSURL) { return hit }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 2048,
              ] as CFDictionary) else { return nil }
        let w = image.width, h = image.height
        guard w > 0, h > 0 else { return nil }
        var data = Data(count: w * h * 4)
        let ok = data.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        let decoded = Decoded(width: UInt32(w), height: UInt32(h), rgba: data)
        cache.setObject(decoded, forKey: url as NSURL)
        return decoded
    }
}
