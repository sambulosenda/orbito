import AnimatorBindings
import AppKit

/// The mark an export carries when the app hasn't been paid for: "Made with Orbito" in a small
/// dark pill, in front of everything, for the whole of the video. It is drawn by the export
/// only (`ExportOptions.watermark`); the preview never shows it.
public enum Watermark {
    public static let text = "Made with Orbito"

    /// The title the mark is drawn as, sized for a frame of `frame` pixels. Small, but never
    /// so small that a GIF's few hundred pixels make it unreadable.
    static func title(frame: CGSize) -> Title {
        let short = max(1, min(frame.width, frame.height))
        var t = Title()
        t.text = text
        t.weight = .semibold
        t.size = Float(max(0.026, 13 / short))
        t.color = Rgb(r: 1, g: 1, b: 1)
        t.background = .pill
        t.backgroundColor = Rgb(r: 0, g: 0, b: 0)
        t.shadow = false
        t.stroke = false
        return t
    }

    /// Where the mark's centre goes, 0..1 of the frame. In the bottom right corner, except in
    /// a tall frame: the apps that play those full screen draw captions over the bottom fifth
    /// and buttons down the right, so there it sits at the left edge, just above the captions.
    static func centre(frame: CGSize) -> (x: Float, y: Float) {
        let box = TitleRenderer.box(title(frame: frame), frame: frame)
        let margin = 0.028 * min(frame.width, frame.height)
        if frame.height > frame.width * 1.5 {
            return (Float(margin / frame.width + box.width / 2), Float(1 - 0.2 - margin / frame.height - box.height / 2))
        }
        return (Float(1 - margin / frame.width - box.width / 2), Float(1 - margin / frame.height - box.height / 2))
    }

    /// The mark as layers for the renderer, to go after (in front of) every other layer.
    /// `length` is the output's length in seconds.
    public static func layers(frame: CGSize, length: Double) -> [OverlayLayer] {
        guard frame.width > 0, frame.height > 0 else { return [] }
        let (x, y) = centre(frame: frame)
        // Past the end: a layer is gone at its last moment, and the last frame needs it too.
        return TitleRenderer.textLayers(title(frame: frame), frame: frame, x: x, y: y, start: 0, end: length + 10,
                                        animIn: .none, animOut: .none, durIn: 0, durOut: 0, depth: .front, opacity: 0.78)
    }
}
