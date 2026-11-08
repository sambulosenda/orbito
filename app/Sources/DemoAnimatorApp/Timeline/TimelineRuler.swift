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
        return steps.first { CGFloat($0) * scale.pointsPerSecond >= 52 } ?? 300
    }

    var body: some View {
        let step = labelStep
        let minor = step / 2
        Canvas { ctx, size in
            let count = Int(scale.duration / minor) + 1
            for i in 0...count {
                let t = Double(i) * minor
                guard t <= scale.duration + 0.0001 else { break }
                let x = scale.x(t)
                let major = i % 2 == 0
                let h: CGFloat = major ? 7 : 4
                ctx.fill(Path(CGRect(x: x, y: size.height - h, width: 1, height: h)), with: .color(.secondary.opacity(0.55)))
                if major {
                    let label = Text(rulerLabel(t, step: step)).font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary)
                    ctx.draw(label, at: CGPoint(x: x + 3, y: 1), anchor: .topLeading)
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

/// The playhead: an accent line across every track, with a head in the ruler. Drag the head to
/// scrub; click it for things to add at the playhead. Only this view reads `time`, so a playing
/// frame redraws it and nothing else.
struct TimelinePlayhead: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    let scale: TimelineScale
    let height: CGFloat
    @State private var showingAdd = false

    var body: some View {
        // While skimming, the playhead stays where it was; the preview shows the skimmed frame.
        let x = scale.x(model.skimAnchor ?? preview.time)
        let head = TimelineMetrics.headSize
        let headTop = TimelineMetrics.rulerHeight - head
        ZStack(alignment: .top) {
            Rectangle()
                .fill(Color.accentColor)
                .frame(width: 2, height: max(0, height - TimelineMetrics.rulerHeight + 2))
                .offset(y: TimelineMetrics.rulerHeight - 2)
                .allowsHitTesting(false)
            Image(systemName: "plus")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: head, height: head)
                .background(Circle().fill(Color.accentColor))
                .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                .contentShape(Circle().inset(by: -4))
                .padding(.top, headTop) // below the labels; the padding itself doesn't take clicks
                .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .named("timelineContent"))
                    .onChanged { v in
                        preview.pause()
                        preview.seek(to: scale.t(v.location.x))
                    })
                .onTapGesture { showingAdd = true } // not toggle: a menu closed some other way leaves it stale
                .popover(isPresented: $showingAdd, arrowEdge: .top) {
                    AddAtPlayheadMenu(time: preview.time) { showingAdd = false }
                        .environment(model)
                }
                .help("Drag to scrub. Click to add a title, zoom, blur, tap or freeze here.")
                .accessibilityElement()
                .accessibilityLabel("Playhead")
                .accessibilityValue(formatTime(preview.time))
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Adds something at the playhead")
                .accessibilityAction { showingAdd = true }
        }
        .frame(width: 20, height: height, alignment: .top)
        .offset(x: x - 10)
    }
}

/// What the playhead's "+" adds, each at the playhead.
struct AddAtPlayheadMenu: View {
    @Environment(AppModel.self) private var model
    let time: Double
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Add at \(formatTime(time))")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.bottom, 2)
            item("Title", symbol: "textformat", color: EventKind.title.color) { model.addTitle(); model.inspectorTab = .text }
            item("Zoom Here", symbol: "plus.viewfinder", color: EventKind.camera.color) { model.addShot(.zoomToArea) }
                .disabled(!model.canEdit && model.input == nil)
            item("Blur Area", symbol: "eye.slash", color: EventKind.blur.color) { model.drawCensor() }
            item("Tap", symbol: "hand.tap", color: .orange) { model.addingTaps = true; model.inspectorTab = .taps }
            item("Freeze Frame", symbol: "snowflake", color: .cyan) { model.freezeAtPlayhead(seconds: 2) }
                .disabled(!model.canEdit)
        }
        .padding(6)
        .frame(width: 200)
    }

    private func item(_ title: String, symbol: String, color: Color, action: @escaping () -> Void) -> some View {
        Button {
            done()
            action()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol).foregroundStyle(color).frame(width: 18)
                Text(title)
                Spacer()
            }
            .contentShape(Rectangle())
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
        }
        .buttonStyle(MenuRowButtonStyle())
    }
}

/// A plain row that highlights on hover, like a menu item.
struct MenuRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        HoverRow(pressed: configuration.isPressed) { configuration.label }
    }
}

private struct HoverRow<Content: View>: View {
    let pressed: Bool
    @ViewBuilder let content: Content
    @State private var hovering = false

    var body: some View {
        content
            .background(RoundedRectangle(cornerRadius: 5).fill(hovering || pressed ? Color.accentColor.opacity(0.18) : .clear))
            .onHover { hovering = $0 }
    }
}
