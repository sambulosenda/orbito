import AnimatorKit
import SwiftUI

/// Seconds along the top of the timeline, from 0 where the video starts (the intro's start, when
/// there's one) and across the cards either side of the scene. Click or drag on it to move the
/// playhead.
struct TimelineRuler: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    let scale: TimelineScale

    /// Labelled step: the smallest that leaves room for a label. Tenths ("0:00.5") are wider
    /// than whole seconds, and the first label sits from the left edge rather than centred on its
    /// tick, so they need more room or the first two run together.
    private var labelStep: Double {
        let steps: [Double] = [0.5, 1, 2, 5, 10, 15, 30, 60, 120]
        return steps.first { CGFloat($0) * scale.pointsPerSecond >= ($0 < 1 ? 76 : 58) } ?? 300
    }

    var body: some View {
        let step = labelStep
        // Small ticks at round times between the labels.
        let parts: Int = [0.5: 5, 5: 5, 10: 5, 15: 3, 30: 6, 60: 6, 300: 5][step] ?? 4
        let minor = step / Double(parts)
        // Drawn over the scene's width and out over the cards' (an overlay, so the cards' room
        // doesn't change the layout). Times are as shown: from the start of the output.
        let pps = scale.pointsPerSecond
        let span = scale.upper - scale.lower
        Color.clear
            .frame(width: scale.width, height: TimelineMetrics.rulerHeight)
            .overlay(alignment: .topLeading) {
                Canvas { ctx, size in
                    let count = Int(span / minor) + 1
                    for i in 0...count {
                        let t = Double(i) * minor
                        guard t <= span + 0.0001 else { break }
                        let x = CGFloat(t) * pps
                        let major = i % parts == 0
                        // Short ticks only, no rules: each label sits centred over its own tick.
                        let h: CGFloat = major ? 6 : 3
                        ctx.fill(Path(CGRect(x: x, y: size.height - h - 2, width: 1, height: h)), with: .color(.secondary.opacity(major ? 0.6 : 0.3)))
                        if major {
                            let label = Text(rulerLabel(t, step: step)).font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
                            let anchor: UnitPoint = x < 14 ? .topLeading : x > size.width - 14 ? .topTrailing : .top
                            // The first and last labels stand clear of the In and Out brackets at the ends.
                            let at = x < 14 ? x + 10 : x > size.width - 14 ? x - 10 : x
                            ctx.draw(label, at: CGPoint(x: at, y: 1), anchor: anchor)
                        }
                    }
                }
                .frame(width: scale.width + scale.leadingPad + scale.trailingPad, height: TimelineMetrics.rulerHeight)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                    preview.pause()
                    preview.seek(to: scale.t(v.location.x - scale.leadingPad))
                })
                .offset(x: -scale.leadingPad)
            }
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

/// The playhead: a crisp hairline in the text colour across every track, with a draggable head in
/// the ruler. Only this view reads `time`, so a playing frame redraws it and nothing else.
struct TimelinePlayhead: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    let scale: TimelineScale
    let height: CGFloat
    @State private var hoveringHead = false

    var body: some View {
        // While skimming, the playhead stays where it was; the preview shows the skimmed frame.
        let x = scale.x(model.skimAnchor ?? preview.time)
        let head = TimelineMetrics.headSize
        let headTop = TimelineMetrics.rulerHeight - head
        ZStack(alignment: .top) {
            Rectangle()
                .fill(Color.primary)
                .frame(width: 1.5, height: max(0, height - TimelineMetrics.rulerHeight + 1))
                .shadow(color: .black.opacity(0.22), radius: 1)
                .offset(y: TimelineMetrics.rulerHeight - 1)
                .allowsHitTesting(false)
            PlayheadHead()
                .fill(Color.primary)
                .frame(width: 11, height: head)
                .scaleEffect(hoveringHead ? 1.08 : 1, anchor: .bottom)
                .shadow(color: .black.opacity(0.28), radius: 1.5, y: 1)
                .animation(.easeOut(duration: 0.12), value: hoveringHead)
                .contentShape(Rectangle().inset(by: -4))
                .padding(.top, headTop) // below the labels; the padding itself doesn't take clicks
                .onHover { hoveringHead = $0 }
                .hoverCursor(.resizeLeftRight)
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("timelineContent"))
                    .onChanged { v in
                        preview.pause()
                        preview.seek(to: scale.t(v.location.x))
                    })
                .help("Drag to scrub")
                .accessibilityElement()
                .accessibilityLabel("Playhead")
                .accessibilityValue(formatTime(preview.displayTime(preview.time)))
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

/// The shade over every lane before In and after Out.
struct TrimShade: View {
    let preview: PreviewController
    let scale: TimelineScale
    let height: CGFloat

    var body: some View {
        let x0 = scale.x(preview.trimStart), x1 = scale.x(preview.trimEnd)
        let top = TimelineMetrics.rulerHeight
        ZStack(alignment: .topLeading) {
            Rectangle().fill(.black.opacity(0.28)).frame(width: max(0, x0), height: max(0, height - top))
            Rectangle().fill(.black.opacity(0.28)).frame(width: max(0, scale.width - x1), height: max(0, height - top)).offset(x: x1)
        }
        .offset(y: top)
        .allowsHitTesting(false)
    }
}

/// In and Out as brackets on the ruler, each dragged to set it (as the video's trim handles do,
/// and I and O at the playhead). Yellow, the trim's colour while it's being dragged.
struct RulerTrimMarks: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    let scale: TimelineScale
    @State private var dragging: Bool? // true: In, false: Out

    var body: some View {
        let x0 = scale.x(preview.trimStart), x1 = scale.x(preview.trimEnd)
        ZStack(alignment: .topLeading) {
            mark(start: true).offset(x: x0)
            mark(start: false).offset(x: x1 - 8)
        }
        .frame(width: scale.width, height: TimelineMetrics.rulerHeight, alignment: .topLeading)
        // A locked video keeps its trim (I and O still set it at the playhead).
        .allowsHitTesting(!model.isLocked(.video))
    }

    private func mark(start: Bool) -> some View {
        TrimBracket(start: start)
            .fill(Color.yellow.opacity(dragging == start ? 1 : 0.85))
            .shadow(color: .black.opacity(0.45), radius: 0.6) // a dark edge, or yellow is lost on a light ruler
            .frame(width: 8, height: TimelineMetrics.rulerHeight - 6)
            .padding(.top, 3)
            .contentShape(Rectangle().inset(by: -4))
            .hoverCursor(.resizeLeftRight)
            .highPriorityGesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("timelineContent"))
                .onChanged { v in
                    if dragging == nil { model.checkpoint() } // one undo step for the drag
                    dragging = start
                    preview.pause()
                    let t = scale.t(v.location.x)
                    if start {
                        let (s, _) = preview.setTrim(start: t)
                        preview.seek(to: s)
                    } else {
                        let (_, e) = preview.setTrim(end: t)
                        preview.seek(to: e)
                    }
                }
                .onEnded { _ in dragging = nil })
            .help(start ? "In: drag to set where the export starts (I at the playhead)" : "Out: drag to set where the export ends (O at the playhead)")
            .accessibilityElement()
            .accessibilityLabel(start ? "In point" : "Out point")
            .accessibilityValue(formatTime(start ? preview.trimStart : preview.trimEnd))
    }
}

/// A bracket: a bar down the ruler with a foot at the bottom pointing into the kept range.
struct TrimBracket: Shape {
    let start: Bool
    func path(in r: CGRect) -> Path {
        var p = Path()
        let bar: CGFloat = 2.5, foot: CGFloat = 3
        let x = start ? r.minX : r.maxX - bar
        p.addRoundedRect(in: CGRect(x: x, y: r.minY, width: bar, height: r.height), cornerSize: CGSize(width: 1, height: 1))
        let fx = start ? r.minX : r.minX
        p.addRoundedRect(in: CGRect(x: fx, y: r.maxY - foot, width: r.width, height: foot), cornerSize: CGSize(width: 1, height: 1))
        return p
    }
}
