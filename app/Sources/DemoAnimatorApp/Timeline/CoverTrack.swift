import AnimatorKit
import AVFoundation
import SwiftUI

/// A foldable's cover screen, on its own row under the video: one bar the length of the video,
/// since the cover's recording plays in step with the video's clips. It's lit, with a frame of
/// what the cover shows, where the phone is shut and the cover faces out, and dim where it's
/// open. Clicking selects it; dragging slides its recording against the inner screen's.
struct CoverTrack: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    let scale: TimelineScale

    static let rowHeight: CGFloat = 44
    static let symbol = "rectangle.portrait.inset.filled"
    static let tint = Color(red: 0.32, green: 0.38, blue: 0.52)

    @MainActor static func shown(_ model: AppModel) -> Bool { model.style.deviceSize == .duo && model.outerVideo != nil }
    /// The row and the gap above it.
    @MainActor static func height(_ model: AppModel) -> CGFloat { shown(model) ? rowHeight + TimelineMetrics.trackGap : 0 }

    @State private var frames: [Double: CGImage] = [:]
    @State private var dragOrigin: Double?

    private var selected: Bool { model.isSelected(.cover) }

    var body: some View {
        let h = Self.rowHeight, r = TimelineMetrics.radius
        let off = model.isOff(.cover)
        let w = max(24, scale.x(preview.duration) - scale.x(0))
        let lit = model.coverInView
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Self.tint.opacity(0.2))
                ForEach(Array(lit.enumerated()), id: \.offset) { _, stretch in
                    let x = scale.x(stretch.lowerBound) - scale.x(0)
                    let sw = max(2, scale.x(stretch.upperBound) - scale.x(stretch.lowerBound))
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Self.tint.opacity(off ? 0.22 : 0.6))
                        if let frame = frames[key(stretch.lowerBound)] {
                            Image(decorative: frame, scale: 1)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: min(sw, h * CGFloat(frame.width) / CGFloat(max(1, frame.height))), height: h)
                                .clipped()
                                .opacity(off ? 0.35 : 1)
                        }
                    }
                    .frame(width: sw, height: h)
                    .clipped()
                    .offset(x: x)
                }
                ClipChip(name: "Cover", seconds: lit.reduce(0) { $0 + $1.upperBound - $1.lowerBound }, speed: nil,
                         symbol: Self.symbol, marks: off ? ["eye.slash.fill"] : [], leading: chipLeading(lit))
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .strokeBorder(selected ? Color.accentColor : Color.white.opacity(0.24), lineWidth: selected ? 2 : 1)
            }
            .frame(width: w, height: h)
            .clipShape(RoundedRectangle(cornerRadius: r, style: .continuous))
            .contentShape(Rectangle())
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
        .task(id: FrameRequest(url: model.outerVideo, offset: model.outerVideoOffset, times: wanted(lit))) {
            await loadFrames(lit)
        }
    }

    /// Past the first lit stretch's frame, when the bar starts lit.
    private func chipLeading(_ lit: [ClosedRange<Double>]) -> CGFloat {
        guard let first = lit.first, first.lowerBound < 0.05, let frame = frames[key(first.lowerBound)] else { return 12 }
        let sw = scale.x(first.upperBound) - scale.x(first.lowerBound)
        return min(sw, Self.rowHeight * CGFloat(frame.width) / CGFloat(max(1, frame.height))) + 6
    }

    private struct FrameRequest: Equatable {
        var url: URL?
        var offset: Double
        var times: [Double]
    }

    private func key(_ t: Double) -> Double { (t * 100).rounded() / 100 }

    /// The cover recording's seconds shown at the start of each lit stretch.
    private func wanted(_ lit: [ClosedRange<Double>]) -> [Double] {
        lit.map { key(max(0, model.workingEdits.sourceTime(at: $0.lowerBound) + model.outerVideoOffset)) }
    }

    private func loadFrames(_ lit: [ClosedRange<Double>]) async {
        guard let url = model.outerVideo else { frames = [:]; return }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 240, height: 240)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.2, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.2, preferredTimescale: 600)
        var loaded: [Double: CGImage] = [:]
        for (stretch, source) in zip(lit, wanted(lit)) {
            // A little in, past the fold's own blur of the first frames.
            let at = CMTime(seconds: source + 0.3, preferredTimescale: 600)
            if let image = try? await generator.image(at: at).image { loaded[key(stretch.lowerBound)] = image }
            if Task.isCancelled { return }
        }
        frames = loaded
    }
}
