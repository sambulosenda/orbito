import CoreGraphics
import Foundation

/// What a tap did: the part of the screen that changed after it, found by comparing the screen
/// just before the tap with it a little after. The director looks there once the tap is made:
/// a camera left close on a button shows the button, while what it did (a route drawn on the
/// map above it, a new screen) happens out of frame.
public struct TapOutcome: Sendable, Equatable {
    /// When the tap begins, in seconds of the recording.
    public var sourceTime: Double
    /// The part of the screen that changed, 0...1 from its top left.
    public var rect: CGRect
    /// How much of the screen changed, 0...1.
    public var share: Double

    public init(sourceTime: Double, rect: CGRect, share: Double) {
        self.sourceTime = sourceTime
        self.rect = rect
        self.share = share
    }
}

public enum TapOutcomes {
    static let columns = 36, rows = 54

    /// What changed between the screen `before` a tap and each picture of it `after`: all of it
    /// together. nil when next to nothing did (a hundredth of the screen).
    public static func changed(from before: CGImage, to after: [CGImage]) -> (rect: CGRect, share: Double)? {
        guard let a = levels(before) else { return nil }
        var moved = [Bool](repeating: false, count: columns * rows)
        for picture in after {
            guard let b = levels(picture) else { continue }
            for i in moved.indices where abs(a[i] - b[i]) > 0.08 { moved[i] = true }
        }
        return changed(moved)
    }

    /// The box round the cells that changed (a row or column with a stray cell or two aside:
    /// a clock ticking over isn't what the tap did), and their share of the screen.
    static func changed(_ moved: [Bool]) -> (rect: CGRect, share: Double)? {
        let count = moved.filter { $0 }.count
        guard Double(count) / Double(moved.count) >= 0.01 else { return nil }
        var perRow = [Int](repeating: 0, count: rows), perColumn = [Int](repeating: 0, count: columns)
        for y in 0..<rows { for x in 0..<columns where moved[y * columns + x] { perRow[y] += 1; perColumn[x] += 1 } }
        // Rows and columns with enough changed to count: 3% of the changed cells, at least 2.
        let least = max(2, count * 3 / 100)
        guard let y0 = perRow.firstIndex(where: { $0 >= least }), let y1 = perRow.lastIndex(where: { $0 >= least }),
              let x0 = perColumn.firstIndex(where: { $0 >= least }), let x1 = perColumn.lastIndex(where: { $0 >= least }) else { return nil }
        let rect = CGRect(x: CGFloat(x0) / CGFloat(columns), y: CGFloat(y0) / CGFloat(rows),
                          width: CGFloat(x1 - x0 + 1) / CGFloat(columns), height: CGFloat(y1 - y0 + 1) / CGFloat(rows))
        return (rect, Double(count) / Double(moved.count))
    }

    /// Whether a close-up showing `view` of the screen leaves out what a tap changed: a third
    /// or more of the part that changed is outside it.
    public static func leavesOut(_ changed: CGRect, view: CGRect) -> Bool {
        let area = changed.width * changed.height
        guard area > 0 else { return false }
        let seen = changed.intersection(view)
        let inside = seen.isNull ? 0 : seen.width * seen.height
        return (area - inside) / area >= 1.0 / 3
    }

    private static func levels(_ image: CGImage) -> [Double]? {
        guard let grid = LumaGrid(image) else { return nil }
        var out = [Double](repeating: 0, count: columns * rows)
        for y in 0..<rows {
            for x in 0..<columns {
                out[y * columns + x] = grid.luminance(x: (Float(x) + 0.5) / Float(columns), y: (Float(y) + 0.5) / Float(rows))
            }
        }
        return out
    }
}
