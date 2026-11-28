import SwiftUI

/// Maps timeline seconds to points along the (zoomed) timeline width and back.
struct TimelineScale {
    let duration: Double
    let width: CGFloat

    init(duration: Double, width: CGFloat) {
        self.duration = max(duration, 0.001)
        self.width = max(width, 1)
    }

    var pointsPerSecond: CGFloat { width / CGFloat(duration) }
    func x(_ t: Double) -> CGFloat { CGFloat(t / duration) * width }
    func t(_ x: CGFloat) -> Double { Double(min(max(x, 0), width) / width) * duration }
    /// Seconds covered by a horizontal distance in points (signed).
    func seconds(_ dx: CGFloat) -> Double { Double(dx / pointsPerSecond) }

    /// Snaps `v` to the nearest target within `threshold` points.
    func snap(_ v: Double, to targets: [Double], threshold: CGFloat = 8) -> Double {
        let limit = seconds(threshold)
        guard let best = targets.min(by: { abs($0 - v) < abs($1 - v) }), abs(best - v) < limit else { return v }
        return best
    }
}

/// Fixed sizes shared by the timeline's tracks.
enum TimelineMetrics {
    /// Labels in the top 12 pt, ticks and the playhead's head below them.
    static let rulerHeight: CGFloat = 28
    static let headSize: CGFloat = 16
    static let eventRow: CGFloat = 24
    static let eventGap: CGFloat = 4
    static let audioHeight: CGFloat = 24
    static let trackGap: CGFloat = 8
    /// Room under the video for the tap markers, clear of the filmstrip.
    static let tapOverhang: CGFloat = 16

    /// The tap strip under the video: there only when it has taps to show, or one is being added.
    /// (Kept empty, it opened a gap under the video three times the others.)
    @MainActor static func tapStrip(_ model: AppModel) -> CGFloat {
        model.addingTaps || !model.editedTouches.tracks.isEmpty ? tapOverhang : 0
    }
    static let minVideo: CGFloat = 64
    /// One corner radius for every bar, clip and outline on the timeline.
    static let radius: CGFloat = 5
    static let maxVideo: CGFloat = 140
    static let headerHeight: CGFloat = 44
    static let gripHeight: CGFloat = 8
    static let horizontalInset: CGFloat = 14
}
