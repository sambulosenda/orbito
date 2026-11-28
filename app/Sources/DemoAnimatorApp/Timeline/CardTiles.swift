import AnimatorKit
import SwiftUI

/// The intro and outro on the video's row: a tile in each card's colours before the scene and
/// after it, as long as the card plays, and a fade over the video where a card's dissolve plays
/// over it. Click a tile to edit the card; drag its outer edge to make it longer or shorter.
struct CardTiles: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    let scale: TimelineScale
    let height: CGFloat

    var body: some View {
        let timing = preview.cardTiming
        let colours = tileColours
        ZStack(alignment: .topLeading) {
            if timing.intro > 0 {
                // Its exit, over the start of the video.
                dissolve(from: preview.trimStart, to: preview.trimStart + min(CardTiming.introOverlap, timing.content),
                         colours: colours, fadingIn: false)
                CardTile(kind: .intro, preview: preview, scale: scale, height: height, colours: colours)
                    .frame(width: max(6, CGFloat(timing.lead) * scale.pointsPerSecond - 2), height: height)
                    .offset(x: scale.x(-timing.lead))
            }
            if timing.outro > 0 {
                dissolve(from: preview.trimEnd - (timing.contentEnd - timing.outroStart), to: preview.trimEnd,
                         colours: colours, fadingIn: true)
                CardTile(kind: .outro, preview: preview, scale: scale, height: height, colours: colours)
                    .frame(width: max(6, CGFloat(timing.tail) * scale.pointsPerSecond - 2), height: height)
                    .offset(x: scale.x(preview.duration) + 2)
            }
        }
    }

    private var tileColours: (Color, Color) {
        let c = model.cards.colors ?? (preview.palette.count == 2 ? (preview.palette[0], preview.palette[1]) : nil)
            ?? (Rgb(r: 0.36, g: 0.42, b: 0.98), Rgb(r: 0.09, g: 0.07, b: 0.25))
        return (model.color(c.0), model.color(c.1))
    }

    /// A card's colour fading over the video where its dissolve plays.
    private func dissolve(from a: Double, to b: Double, colours: (Color, Color), fadingIn: Bool) -> some View {
        LinearGradient(colors: fadingIn ? [colours.0.opacity(0), colours.0.opacity(0.75)] : [colours.0.opacity(0.75), colours.0.opacity(0)],
                       startPoint: .leading, endPoint: .trailing)
            .frame(width: max(0, scale.x(b) - scale.x(a)), height: height)
            .clipShape(RoundedRectangle(cornerRadius: TimelineMetrics.radius, style: .continuous))
            .offset(x: scale.x(a))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct CardTile: View {
    @Environment(AppModel.self) private var model
    let kind: CardKind
    let preview: PreviewController
    let scale: TimelineScale
    let height: CGFloat
    let colours: (Color, Color)
    /// While the outer edge is dragged: the length it started at, and the timeline's scale then
    /// (the timeline fits itself to the new length as it changes).
    @State private var dragFrom: (length: Double, pointsPerSecond: CGFloat)?

    var body: some View {
        let r = TimelineMetrics.radius
        let selected = model.selection == .card(kind)
        let words = model.cards.words(kind)
        let name = words.name.trimmingCharacters(in: .whitespaces).isEmpty ? kind.title : words.name
        RoundedRectangle(cornerRadius: r, style: .continuous)
            .fill(LinearGradient(colors: [colours.0, colours.1], startPoint: .top, endPoint: .bottom))
            .overlay {
                // The card's words, as it shows them, while there's room.
                VStack(spacing: 2) {
                    Text(name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    if !words.line.isEmpty {
                        Text(words.line).font(.system(size: 10)).opacity(0.8).lineLimit(1)
                    }
                }
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.35), radius: 1, y: 1)
                .padding(.horizontal, 6)
                .padding(.top, 14)
                .allowsHitTesting(false)
            }
            .overlay(alignment: .topLeading) {
                ClipChip(name: kind.shortTitle, seconds: model.cards.length(kind), speed: nil, symbol: kind.symbol, leading: 4)
            }
            .overlay {
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.18), lineWidth: selected ? 2 : 1)
            }
            .overlay(alignment: kind == .intro ? .leading : .trailing) { edgeHandle }
            .contentShape(RoundedRectangle(cornerRadius: r, style: .continuous))
            .onTapGesture { model.selectCard(kind) }
            .contextMenu {
                Button("Edit \(kind.title)") { model.selectCard(kind) }
                Button("Remove \(kind.title)") { model.setCard(kind, on: false) }
            }
            .help("\(kind.title): click to edit it, drag its \(kind == .intro ? "left" : "right") edge to change its length")
            .accessibilityElement()
            .accessibilityLabel("\(kind.title), \(name)")
            .accessibilityValue(String(format: "%.1f seconds", model.cards.length(kind)))
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { model.selectCard(kind) }
    }

    /// The outer edge: the intro grows to the left, the outro to the right.
    private var edgeHandle: some View {
        Rectangle()
            .fill(Color.clear)
            .frame(width: 8, height: height)
            .contentShape(Rectangle())
            .hoverCursor(.resizeLeftRight)
            .highPriorityGesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { v in
                    if dragFrom == nil {
                        model.checkpoint()
                        dragFrom = (model.cards.length(kind), scale.pointsPerSecond)
                        preview.pause()
                    }
                    guard let from = dragFrom else { return }
                    let seconds = Double(v.translation.width / from.pointsPerSecond)
                    let length = from.length + (kind == .intro ? -seconds : seconds)
                    let clamped = min(max(length, CardSettings.lengths.lowerBound), CardSettings.lengths.upperBound)
                    let rounded = (clamped * 10).rounded() / 10
                    if kind == .intro { model.cards.duration = rounded } else { model.cards.outroDuration = rounded }
                }
                .onEnded { _ in
                    dragFrom = nil
                    model.showCard(kind)
                })
            .help("Drag to make the \(kind.shortTitle.lowercased()) longer or shorter")
            .accessibilityHidden(true)
    }
}
