import AnimatorKit
import AppKit
import SwiftUI

// The two views here follow the playhead, which moves every frame while the video plays. They are
// AppKit views that watch the preview and redraw themselves, not SwiftUI views. A SwiftUI view
// that changes every frame takes the window's whole update pass with it each time (measured:
// about a sixth of the main thread for a line of text, and far more when that text sat among
// views that had to be measured again). Drawn here, a new time costs its own few pixels.

/// Calls `changed` on the main queue whenever anything `read` reads from an observed object changes.
@MainActor
private func watch(_ owner: AnyObject, read: @escaping @MainActor () -> Void, changed: @escaping @MainActor () -> Void) {
    withObservationTracking {
        read()
    } onChange: { [weak owner] in
        DispatchQueue.main.async {
            guard let owner else { return }
            changed()
            watch(owner, read: read, changed: changed)
        }
    }
}

/// The time, and the length after it: "0:06.15 of 0:15.43". As on the timeline's ruler, which has
/// the trimmed ends on it too, or (`output`) of the video as it comes out, as the scrubber has it.
struct TimeReadout: NSViewRepresentable {
    let preview: PreviewController
    var output = false

    func makeNSView(context: Context) -> TimeReadoutView { TimeReadoutView(preview: preview, output: output) }
    func updateNSView(_ view: TimeReadoutView, context: Context) {}
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: TimeReadoutView, context: Context) -> CGSize? { nsView.intrinsicContentSize }
}

final class TimeReadoutView: NSView {
    private let preview: PreviewController
    private let output: Bool
    private var total = ""
    private static let timeFont = NSFont.monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
    private static let totalFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)

    init(preview: PreviewController, output: Bool = false) {
        self.preview = preview
        self.output = output
        super.init(frame: .zero)
        total = formatTime(length)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel("Time")
        watch(self, read: { [weak self] in _ = self?.time; _ = self?.length }, changed: { [weak self] in self?.refresh() })
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    private var length: Double { output ? preview.outputLength : preview.displayLength }
    /// (The playhead can stand past the trim, where Edit left it.)
    private var time: Double { output ? min(preview.outputTime(at: preview.time), length) : preview.displayTime(preview.time) }

    private func refresh() {
        let now = formatTime(length)
        // The length sets the width (the digits are all one width), and changes only with an edit.
        if now != total {
            total = now
            invalidateIntrinsicContentSize()
        }
        needsDisplay = true
    }

    override var intrinsicContentSize: NSSize {
        let a = (total as NSString).size(withAttributes: [.font: Self.timeFont]).width
        let b = ("of \(total)" as NSString).size(withAttributes: [.font: Self.totalFont]).width
        return NSSize(width: max(112, (a + 5 + b).rounded(.up) + 2), height: 22)
    }

    override func draw(_ dirtyRect: NSRect) {
        let now = NSAttributedString(string: formatTime(time), attributes: [.font: Self.timeFont, .foregroundColor: NSColor.labelColor])
        let rest = NSAttributedString(string: "of \(total)", attributes: [.font: Self.totalFont, .foregroundColor: NSColor.secondaryLabelColor])
        // Both on one baseline, the pair centred in the height.
        let baseline = ((bounds.height - now.size().height) / 2 - Self.timeFont.descender).rounded()
        now.draw(at: NSPoint(x: 0, y: baseline + Self.timeFont.descender))
        rest.draw(at: NSPoint(x: now.size().width + 5, y: baseline + Self.totalFont.descender))
    }

    // Asked for when wanted, so VoiceOver costs nothing while the video plays.
    override func accessibilityValue() -> Any? { "\(formatTime(time)) of \(formatTime(length))" }
}

/// The playhead along the output (the trimmed video, with its cards): drag (or click) to look
/// through it.
struct Scrubber: NSViewRepresentable {
    let preview: PreviewController

    func makeNSView(context: Context) -> ScrubberView { ScrubberView(preview: preview) }
    func updateNSView(_ view: ScrubberView, context: Context) {}
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ScrubberView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 200, height: 22)
    }
}

final class ScrubberView: NSView {
    private let preview: PreviewController
    private var resumeAfterDrag = false
    private static let knob: CGFloat = 12

    init(preview: PreviewController) {
        self.preview = preview
        super.init(frame: .zero)
        toolTip = "Drag to look through the video"
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        setAccessibilityLabel("Playhead")
        watch(self, read: { [weak self] in
            _ = self?.preview.time; _ = self?.preview.trimStart; _ = self?.preview.trimEnd; _ = self?.preview.outputLength
        }, changed: { [weak self] in self?.needsDisplay = true })
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    private var length: Double { max(0.01, preview.outputLength) }
    private var fraction: CGFloat { CGFloat(min(1, max(0, preview.outputTime(at: preview.time) / length))) }

    override func draw(_ dirtyRect: NSRect) {
        let x = Self.knob / 2 + fraction * (bounds.width - Self.knob), y = bounds.midY
        // On the dark stage in both appearances: white, as the stage's other controls are.
        NSColor.white.withAlphaComponent(0.2).setFill()
        NSBezierPath(roundedRect: NSRect(x: 0, y: y - 2, width: bounds.width, height: 4), xRadius: 2, yRadius: 2).fill()
        NSColor.white.withAlphaComponent(0.6).setFill()
        NSBezierPath(roundedRect: NSRect(x: 0, y: y - 2, width: x, height: 4), xRadius: 2, yRadius: 2).fill()
        NSColor.white.setFill()
        NSBezierPath(ovalIn: NSRect(x: x - Self.knob / 2, y: y - Self.knob / 2, width: Self.knob, height: Self.knob)).fill()
    }

    private func seek(to event: NSEvent) {
        let x = convert(event.locationInWindow, from: nil).x
        let f = min(1, max(0, (x - Self.knob / 2) / max(1, bounds.width - Self.knob)))
        preview.seek(to: preview.timelineTime(atOutput: Double(f) * length))
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        resumeAfterDrag = preview.isPlaying
        preview.pause()
        seek(to: event)
    }

    override func mouseDragged(with event: NSEvent) { seek(to: event) }

    override func mouseUp(with event: NSEvent) {
        if resumeAfterDrag { preview.play() }
        resumeAfterDrag = false
    }

    override func accessibilityValue() -> Any? { "\(formatTime(preview.outputTime(at: preview.time))) of \(formatTime(preview.outputLength))" }

    private func step(_ seconds: Double) {
        preview.pause()
        let t = min(preview.outputLength, max(0, preview.outputTime(at: preview.time) + seconds))
        preview.seek(to: preview.timelineTime(atOutput: t))
        // Said once for a step someone asked for; not while the video plays.
        NSAccessibility.post(element: self, notification: .valueChanged)
    }

    override func accessibilityPerformIncrement() -> Bool { step(1); return true }
    override func accessibilityPerformDecrement() -> Bool { step(-1); return true }
}
