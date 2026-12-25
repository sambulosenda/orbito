import AnimatorKit
import SwiftUI

/// A foldable's cover screen, on its own row under the video: one bar the length of the video,
/// since the cover's recording plays in step with the video's clips. It's lit where the phone
/// is shut and the cover faces out, and dim where it's open. Clicking selects it; dragging slides
/// its recording against the inner screen's.
struct CoverTrack: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    let scale: TimelineScale

    static let rowHeight = TimelineMetrics.eventRow
    static let symbol = "rectangle.portrait.inset.filled"

    @MainActor static func shown(_ model: AppModel) -> Bool { model.style.deviceSize == .duo && model.outerVideo != nil }
    /// The row and the gap above it.
    @MainActor static func height(_ model: AppModel) -> CGFloat { shown(model) ? rowHeight + TimelineMetrics.trackGap : 0 }

    @State private var dragOrigin: Double?
    @State private var hovering = false

    private var selected: Bool { model.isSelected(.cover) }

    var body: some View {
        let h = Self.rowHeight, r = TimelineMetrics.radius
        let shape = RoundedRectangle(cornerRadius: r, style: .continuous)
        let off = model.isOff(.cover)
        let w = max(24, scale.x(preview.duration) - scale.x(0))
        let lit = model.coverInView
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                shape.fill(Color(nsColor: .windowBackgroundColor))
                shape.fill(VideoTrack.clipTint.opacity(0.14))
                ForEach(Array(lit.enumerated()), id: \.offset) { _, stretch in
                    let x = scale.x(stretch.lowerBound) - scale.x(0)
                    let sw = max(2, scale.x(stretch.upperBound) - scale.x(stretch.lowerBound))
                    Rectangle()
                        .fill(VideoTrack.clipTint.opacity(off ? 0.16 : selected ? 0.5 : hovering ? 0.42 : 0.34))
                        .frame(width: sw, height: h)
                        .offset(x: x)
                }
                ClipChip(name: "Cover", seconds: lit.reduce(0) { $0 + $1.upperBound - $1.lowerBound }, speed: nil,
                         symbol: Self.symbol, marks: off ? ["eye.slash.fill"] : [],
                         leading: 10, trailing: 10, availableWidth: w)
                shape.strokeBorder(selected ? Color.accentColor : VideoTrack.clipTint.opacity(0.65), lineWidth: selected ? 2 : 1)
            }
            .frame(width: w, height: h)
            .clipShape(shape)
            .contentShape(shape)
            .onHover { hovering = $0 }
            .onTapGesture { model.select(.cover) }
            .gesture(DragGesture(minimumDistance: 3)
                .onChanged { v in
                    if dragOrigin == nil {
                        model.checkpoint()
                        preview.pause()
                        model.select(.cover)
                        dragOrigin = model.outerVideoOffset
                    }
                    guard let origin = dragOrigin else { return }
                    // Dragged later, the cover shows what it did earlier.
                    let to = origin - scale.seconds(v.translation.width)
                    model.outerVideoOffset = min(10, max(-10, abs(to) < 0.04 ? 0 : to))
                }
                .onEnded { _ in dragOrigin = nil })
            .contextMenu {
                Button(off ? "Show Cover Recording" : "Hide Cover Recording") { model.setOff(.cover, !off) }
                Button("Replace Cover Recording…") { model.chooseOuterVideo() }
                Divider()
                Button("Remove Cover Recording", role: .destructive) { model.clearOuterVideo() }
            }
            .help("The cover screen's recording, lit where the phone is shut. Drag to slide it against the inner screen's.")
            .accessibilityElement()
            .accessibilityLabel("Cover screen recording")
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            .allowsHitTesting(!model.isLocked(.cover))
        }
        .frame(width: scale.width, height: h, alignment: .topLeading)
    }
}
