import CoreGraphics

/// The island a phone's recording shows of its own: a black pill at the top of the screen, where
/// the phone it was recorded on has its front camera. iPhones before the 18 Pro have a wider one
/// than the phone drawn round the recording, which then showed past it: one island inside another.
public enum RecordedIsland {
    /// The island in `frame` (a frame of a phone's portrait recording): its width, height and
    /// middle from the top, each a share of the picture's. nil when there's none to be seen: none
    /// recorded, or one that can't be told from a dark screen round it (and so doesn't show).
    public static func find(in frame: CGImage) -> (width: Float, height: Float, y: Float)? {
        guard frame.height > frame.width, let g = LumaGrid(frame) else { return nil }
        func dark(_ x: Float, _ y: Float) -> Bool { g.brightness(x: x, y: y) < 0.09 }
        // Every island's middle is about here, whichever iPhone's.
        let mid: Float = 0.037
        guard dark(0.5, mid) else { return nil }
        let dx = 1 / Float(g.width), dy = 1 / Float(g.height)
        var left: Float = 0.5, right: Float = 0.5, top = mid, bottom = mid
        while left > 0, dark(left - dx, mid) { left -= dx }
        while right < 1, dark(right + dx, mid) { right += dx }
        while top > 0, dark(0.5, top - dy) { top -= dy }
        while bottom < 0.2, dark(0.5, bottom + dy) { bottom += dy }
        let width = right - left, height = bottom - top
        // A pill in the middle, clear of the top edge: between a fifth and two fifths of the
        // screen across (an iPhone 17 Pro's is 0.31), a few hundredths of it tall.
        guard width >= 0.2, width <= 0.42, abs((left + right) / 2 - 0.5) < 0.02,
              height >= 0.02, height <= 0.07, top > 0.004, width * Float(g.width) > 2 * height * Float(g.height) else { return nil }
        return (width, height, (top + bottom) / 2)
    }
}
