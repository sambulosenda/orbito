import CoreGraphics
import Foundation

// MARK: - Close-ups on nothing

extension Review {
    /// A close-up: a moment the camera is in so close that part of the device's screen is out
    /// of the frame, and the part of the screen in view then (0...1 of the screen, from its top
    /// left). Video seconds, as the device samples are.
    public struct CloseUpView: Equatable, Sendable {
        public var time: Double
        public var view: CGRect
    }

    /// The moments of `samples` that are close-ups, and what of the screen each shows. A screen
    /// mostly in the frame (three quarters of it or more) isn't one.
    public static func closeUpViews(_ samples: [DeviceSample]) -> [CloseUpView] {
        let n = 16
        return samples.compactMap { s in
            guard s.screen.count == 4, let map = SquareToQuad(s.screen) else { return nil }
            var seen = 0
            var box = CGRect.null
            for j in 0..<n {
                for i in 0..<n {
                    let u = (Double(i) + 0.5) / Double(n), v = (Double(j) + 0.5) / Double(n)
                    guard let p = map.point(u, v), (0...1).contains(p.x), (0...1).contains(p.y) else { continue }
                    seen += 1
                    box = box.union(CGRect(x: u - 0.5 / Double(n), y: v - 0.5 / Double(n), width: 1 / Double(n), height: 1 / Double(n)))
                }
            }
            guard seen >= n * n / 16, Double(seen) < 0.75 * Double(n * n) else { return nil }
            return CloseUpView(time: s.time, view: box.intersection(CGRect(x: 0, y: 0, width: 1, height: 1)))
        }
    }

    /// How much of `view` (0...1 of the picture, from its top left) has something in it: the
    /// share of its 6×6 cells with an edge (neighbouring points whose brightness differs
    /// sharply). Text, controls and pictures spread edges over most cells; a flat or smoothly
    /// shaded box has none, and its border touches only a strip.
    public static func detail(_ image: CGImage, in view: CGRect) -> Double {
        guard let pixels = LumaGrid(image) else { return 1 }
        let n = 24, cells = 6, per = n / cells
        var g = [[Double]](repeating: [Double](repeating: 0, count: n), count: n)
        for j in 0..<n {
            for i in 0..<n {
                let x = view.minX + view.width * (CGFloat(i) + 0.5) / CGFloat(n)
                let y = view.minY + view.height * (CGFloat(j) + 0.5) / CGFloat(n)
                g[j][i] = pixels.brightness(x: Float(x), y: Float(y))
            }
        }
        var edge = [[Bool]](repeating: [Bool](repeating: false, count: n), count: n)
        for j in 0..<n {
            for i in 0..<n {
                if i + 1 < n, abs(g[j][i + 1] - g[j][i]) > 0.06 { edge[j][i] = true; edge[j][i + 1] = true }
                if j + 1 < n, abs(g[j + 1][i] - g[j][i]) > 0.06 { edge[j][i] = true; edge[j + 1][i] = true }
            }
        }
        var busy = 0
        for cj in 0..<cells {
            for ci in 0..<cells where (0..<per).contains(where: { y in (0..<per).contains { x in edge[cj * per + y][ci * per + x] } }) {
                busy += 1
            }
        }
        return Double(busy) / Double(cells * cells)
    }

    /// Where a picture has something in it: a grid of cells, each marked when it holds an edge
    /// (see `detail`). Kept for a settled page, so a close-up of any size can be aimed at the
    /// part of it with the most to read, never at a flat box or a margin.
    public struct DetailMap: Equatable, Sendable {
        public static let columns = 48, rows = 30
        /// Row by row from the top left, `columns` to a row.
        public var busy: [Bool]

        public init?(_ image: CGImage) {
            guard let pixels = LumaGrid(image) else { return nil }
            let c = Self.columns, r = Self.rows, per = 3
            let w = c * per, h = r * per
            var g = [Double](repeating: 0, count: w * h)
            for j in 0..<h {
                for i in 0..<w {
                    g[j * w + i] = pixels.brightness(x: (Float(i) + 0.5) / Float(w), y: (Float(j) + 0.5) / Float(h))
                }
            }
            var out = [Bool](repeating: false, count: c * r)
            for j in 0..<h {
                for i in 0..<w {
                    let here = g[j * w + i]
                    if (i + 1 < w && abs(g[j * w + i + 1] - here) > 0.06) || (j + 1 < h && abs(g[(j + 1) * w + i] - here) > 0.06) {
                        out[(j / per) * c + i / per] = true
                    }
                }
            }
            busy = out
        }

        public init(busy: [Bool]) { self.busy = busy }

        /// The same page, where it was: nine cells in ten as they are in `other` (a figure
        /// counting up changes a few; a page still scrolling, most of them).
        public func matches(_ other: DetailMap) -> Bool {
            guard busy.count == other.busy.count, !busy.isEmpty else { return false }
            return Double(zip(busy, other.busy).filter { $0 == $1 }.count) >= 0.9 * Double(busy.count)
        }

        /// The window of `size` (0...1 of the picture each way) with the most in it, and the
        /// share of its cells that have something. Between windows as full, the one nearest
        /// `near` (a tenth of the picture away costs as much as 3% of the cells).
        public func fullest(size: CGSize, near: CGPoint) -> (rect: CGRect, share: Double)? {
            let c = Self.columns, r = Self.rows
            guard busy.count == c * r else { return nil }
            let w = min(c, max(2, Int((size.width * CGFloat(c)).rounded()))), h = min(r, max(2, Int((size.height * CGFloat(r)).rounded())))
            var sum = [Int](repeating: 0, count: (c + 1) * (r + 1))
            for j in 0..<r {
                for i in 0..<c {
                    sum[(j + 1) * (c + 1) + i + 1] = (busy[j * c + i] ? 1 : 0) + sum[j * (c + 1) + i + 1] + sum[(j + 1) * (c + 1) + i] - sum[j * (c + 1) + i]
                }
            }
            var best: (score: Double, rect: CGRect, share: Double)?
            for j in 0...(r - h) {
                for i in 0...(c - w) {
                    let n = sum[(j + h) * (c + 1) + i + w] - sum[j * (c + 1) + i + w] - sum[(j + h) * (c + 1) + i] + sum[j * (c + 1) + i]
                    let share = Double(n) / Double(w * h)
                    let rect = CGRect(x: CGFloat(i) / CGFloat(c), y: CGFloat(j) / CGFloat(r), width: CGFloat(w) / CGFloat(c), height: CGFloat(h) / CGFloat(r))
                    let score = share - 0.3 * Double(hypot(rect.midX - near.x, rect.midY - near.y))
                    if best.map({ score > $0.score }) ?? true { best = (score, rect, share) }
                }
            }
            return best.map { ($0.rect, $0.share) }
        }
    }

    /// Below this, a close-up shows nothing (calibrated on recordings: an empty video box 0, its
    /// border and the margin past it 0.33 at most; text, cards, controls and screenshots 0.42 and
    /// up; a lone target on a plain canvas 0.1-0.2, a tap's close-up, which isn't checked).
    public static let emptyDetail = 0.25
    /// The least an empty close-up lasts to count: two of the review's samples (a quarter second
    /// apart) in a row, so one stray frame isn't reported.
    public static let emptyCloseUpSeconds = 0.45

    /// Close-ups that show an empty part of the screen for half a second or more: a flat box, a
    /// blank canvas. `views` from `closeUpViews`, each with what the recording shows then
    /// (`frames`). A close-up on a tap isn't one: the tap is what it's about.
    /// `pointer`: a Mac recording's pointer (content seconds to 0..1 of the screen), which the
    /// recording leaves out: a view it's in isn't empty, and one it isn't in is, near a click or not
    /// (the camera in before the pointer gets there).
    public static func emptyCloseUps(_ views: [CloseUpView], frames: [CGImage?], taps: [Double], shots: [CameraShot],
                                     aspect: OutputAspect, pointer: ((Double) -> CGPoint?)? = nil) -> [ReviewIssue] {
        let empty = zip(views, frames).compactMap { v, f -> Double? in
            guard let f else { return nil }
            if let p = pointer?(v.time), v.view.contains(p) { return nil }
            return detail(f, in: v.view) < emptyDetail ? v.time : nil
        }
        var runs: [ClosedRange<Double>] = []
        for t in empty {
            if let last = runs.last, t - last.upperBound < 0.3 { runs[runs.count - 1] = last.lowerBound...t } else { runs.append(t...t) }
        }
        return runs.compactMap { r in
            let a = r.lowerBound, b = r.upperBound + 0.25
            // A close-up on a tap is about the tap; with the pointer known, only once it's there.
            let onTap = pointer == nil ? taps.contains { $0 > a - 0.3 && $0 < b + 0.3 } : taps.contains { $0 > a - 0.05 && $0 < b - 0.05 }
            guard b - a >= Self.emptyCloseUpSeconds, !onTap else { return nil }
            let shot = shots.first { !$0.isDevice && $0.start <= b && $0.start + $0.duration >= a }
            return ReviewIssue(kind: .closeUpEmpty, start: a, end: b, target: shot.map { .shot($0.id) }, aspect: aspect,
                               message: String(format: "The close-up from %.1f s to %.1f s shows an empty part of the screen. ", a, b)
                                   + "Frame something with content, start the shot when it's there, or go wide.")
        }
    }
}

/// The projection of the unit square onto a quadrilateral (corners going round from its top
/// left): where a point of the device's screen lands in the frame, its perspective included.
struct SquareToQuad {
    let a, b, c, d, e, f, g, h: Double

    init?(_ q: [CGPoint]) {
        guard q.count == 4 else { return nil }
        let (x0, y0, x1, y1) = (Double(q[0].x), Double(q[0].y), Double(q[1].x), Double(q[1].y))
        let (x2, y2, x3, y3) = (Double(q[2].x), Double(q[2].y), Double(q[3].x), Double(q[3].y))
        let dx3 = x0 - x1 + x2 - x3, dy3 = y0 - y1 + y2 - y3
        if abs(dx3) < 1e-9 && abs(dy3) < 1e-9 {
            (a, b, c, d, e, f, g, h) = (x1 - x0, x3 - x0, x0, y1 - y0, y3 - y0, y0, 0, 0)
        } else {
            let dx1 = x1 - x2, dx2 = x3 - x2, dy1 = y1 - y2, dy2 = y3 - y2
            let den = dx1 * dy2 - dx2 * dy1
            guard abs(den) > 1e-12 else { return nil }
            let gg = (dx3 * dy2 - dx2 * dy3) / den, hh = (dx1 * dy3 - dx3 * dy1) / den
            (a, b, c) = (x1 - x0 + gg * x1, x3 - x0 + hh * x3, x0)
            (d, e, f) = (y1 - y0 + gg * y1, y3 - y0 + hh * y3, y0)
            (g, h) = (gg, hh)
        }
    }

    /// Screen point (u, v) in the frame; nil behind the camera.
    func point(_ u: Double, _ v: Double) -> CGPoint? {
        let w = g * u + h * v + 1
        guard w > 1e-9 else { return nil }
        return CGPoint(x: (a * u + b * v + c) / w, y: (d * u + e * v + f) / w)
    }
}
