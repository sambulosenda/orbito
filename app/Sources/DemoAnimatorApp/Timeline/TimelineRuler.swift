import AnimatorKit
import SwiftUI

/// Seconds along the top of the timeline. Click or drag on it to move the playhead.
struct TimelineRuler: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    let scale: TimelineScale

    /// Labelled step: the smallest that leaves room for a label.
    private var labelStep: Double {
        let steps: [Double] = [0.5, 1, 2, 5, 10, 15, 30, 60, 120]
        return steps.first { CGFloat($0) * scale.pointsPerSecond >= 58 } ?? 300
    }

    var body: some View {
        let step = labelStep
        // Small ticks at round times between the labels.
        let parts: Int = [0.5: 5, 5: 5, 10: 5, 15: 3, 30: 6, 60: 6, 300: 5][step] ?? 4
        let minor = step / Double(parts)
        Canvas { ctx, size in
            let count = Int(scale.duration / minor) + 1
            for i in 0...count {
                let t = Double(i) * minor
                guard t <= scale.duration + 0.0001 else { break }
                let x = scale.x(t)
                let major = i % parts == 0
                // Short ticks only, no rules: each label sits centred over its own tick.
                let h: CGFloat = major ? 6 : 3
                ctx.fill(Path(CGRect(x: x, y: size.height - h - 2, width: 1, height: h)), with: .color(.secondary.opacity(major ? 0.6 : 0.3)))
                if major {
                    let label = Text(rulerLabel(t, step: step)).font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
                    let anchor: UnitPoint = x < 14 ? .topLeading : x > size.width - 14 ? .topTrailing : .top
                    ctx.draw(label, at: CGPoint(x: x, y: 1), anchor: anchor)
                }
            }
        }
        .frame(width: scale.width, height: TimelineMetrics.rulerHeight)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { v in
            preview.pause()
            preview.seek(to: scale.t(v.location.x))
        })
        .accessibilityElement()
        .accessibilityLabel("Timeline ruler")
        .modifier(PlayheadAccessibilityValue(preview: preview))
        .accessibilityAdjustableAction { dir in model.step(frames: dir == .increment ? 30 : -30) }
    }

    private func rulerLabel(_ t: Double, step: Double) -> String {
        let m = Int(t) / 60, s = t - Double(m * 60)
        return step < 1 ? String(format: "%d:%04.1f", m, s) : String(format: "%d:%02d", m, Int(s.rounded()))
    }
}

/// The playhead: a line in the text colour (the accent is kept for selection) across every track, with a head in the ruler you drag to scrub.
/// Only this view reads `time`, so a playing frame redraws it and nothing else.
struct TimelinePlayhead: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    let scale: TimelineScale
    let height: CGFloat

    var body: some View {
        // While skimming, the playhead stays where it was; the preview shows the skimmed frame.
        let x = scale.x(model.skimAnchor ?? preview.time)
        let head = TimelineMetrics.headSize
        let headTop = TimelineMetrics.rulerHeight - head
        ZStack(alignment: .top) {
            Rectangle()
                .fill(Color.primary)
                .frame(width: 1.5, height: max(0, height - TimelineMetrics.rulerHeight + 2))
                .shadow(color: .black.opacity(0.5), radius: 1) // or it's lost on a white screen's frames
                .offset(y: TimelineMetrics.rulerHeight - 2)
                .allowsHitTesting(false)
            PlayheadHead()
                .fill(Color.primary)
                .frame(width: 11, height: head)
                .shadow(color: .black.opacity(0.3), radius: 1, y: 1)
                .contentShape(Rectangle().inset(by: -4))
                .padding(.top, headTop) // below the labels; the padding itself doesn't take clicks
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("timelineContent"))
                    .onChanged { v in
                        preview.pause()
                        preview.seek(to: scale.t(v.location.x))
                    })
                .help("Drag to scrub")
                .accessibilityElement()
                .accessibilityLabel("Playhead")
                .accessibilityValue(formatTime(preview.time))
        }
        .frame(width: 20, height: height, alignment: .top)
        .offset(x: x - 10)
    }
}

/// The playhead's head: a rounded tab that comes to a point on the line.
struct PlayheadHead: Shape {
    func path(in r: CGRect) -> Path {
        let tip = r.height * 0.36, c: CGFloat = 2.5
        var p = Path()
        p.move(to: CGPoint(x: r.minX + c, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - c, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + c), control: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - tip))
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - tip))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + c))
        p.addQuadCurve(to: CGPoint(x: r.minX + c, y: r.minY), control: CGPoint(x: r.minX, y: r.minY))
        p.closeSubpath()
        return p
    }
}
