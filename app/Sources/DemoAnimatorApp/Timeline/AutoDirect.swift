import AnimatorKit
import SwiftUI

/// Auto-direct: a suggested zoom at each tap that doesn't already have a camera move near it.
/// A recording without taps (the Simulator's) gets them where the screen changes instead.
/// Suggestions are faint bars in the camera lane you accept (✓) or dismiss (×); nothing changes
/// until you do.
extension AppModel {
    /// Edited-timeline times of taps worth a zoom, earliest first.
    var zoomSuggestions: [Double] {
        guard canEdit else { return [] }
        let t0 = preview.trimStart, t1 = preview.trimEnd
        let taken = shots.map { (preview.trimStart + $0.start - 0.8, preview.trimStart + $0.start + $0.duration + 0.8) }
        if touches.isEmpty {
            // The most telling moments first (something small changing, then a new screen, then
            // scrolling), each well clear of the ones already chosen, so the camera comes and goes.
            func weight(_ k: Activity.Kind) -> Int { k == .spot ? 0 : k == .screen ? 1 : 2 }
            var picked: [Double] = []
            for a in activities.sorted(by: { (weight($0.kind), $0.start) < (weight($1.kind), $1.start) }) {
                guard let t = editedTime(ofSource: a.start), t >= t0 + 1.2, t <= t1 - 1.0 else { continue }
                if dismissedSuggestions.contains(Self.suggestionKey(t)) { continue }
                if taken.contains(where: { t >= $0.0 && t <= $0.1 }) { continue }
                if picked.contains(where: { abs($0 - t) < 4 }) { continue }
                picked.append(t)
            }
            return picked.sorted()
        }
        var out: [Double] = []
        for track in touches.tracks where !track.isDrag {
            guard let t = editedTime(ofSource: track.begin), t >= t0 + 0.3, t <= t1 - 0.5 else { continue }
            if dismissedSuggestions.contains(Self.suggestionKey(t)) { continue }
            if taken.contains(where: { t >= $0.0 && t <= $0.1 }) { continue }
            if let last = out.last, t - last < 2 { continue } // one per burst of taps
            out.append(t)
        }
        return out
    }

    static func suggestionKey(_ t: Double) -> Int { Int((t * 100).rounded()) }

    func acceptSuggestion(_ t: Double) {
        zoomToTap(atEdited: t)
    }

    func dismissSuggestion(_ t: Double) {
        dismissedSuggestions.insert(Self.suggestionKey(t))
    }

    /// Adds every suggested zoom as one undo step.
    func acceptAllSuggestions() {
        let all = zoomSuggestions
        guard !all.isEmpty else { return }
        checkpoint()
        for t in all { addTapZoom(atEdited: t) }
    }

    func dismissAllSuggestions() {
        for t in zoomSuggestions { dismissedSuggestions.insert(Self.suggestionKey(t)) }
    }
}

/// The suggested zooms, laid over the camera lane (or on a row of their own until there is one).
struct SuggestionTrack: View {
    @Environment(AppModel.self) private var model
    let scale: TimelineScale

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(model.zoomSuggestions, id: \.self) { t in
                SuggestionPill(time: t, scale: scale)
            }
        }
        .frame(width: scale.width, height: TimelineMetrics.eventRow, alignment: .topLeading)
    }
}

private struct SuggestionPill: View {
    @Environment(AppModel.self) private var model
    let time: Double
    let scale: TimelineScale
    @State private var hovering = false

    var body: some View {
        let end = min(scale.duration, time + 1.6)
        let start = max(0, min(time - 0.6, end - 0.8))
        let x = scale.x(start)
        let w = min(max(64, scale.x(end) - x), max(24, scale.width - x))
        let shape = RoundedRectangle(cornerRadius: TimelineMetrics.radius, style: .continuous)
        let tint = EventKind.camera.color
        HStack(spacing: 4) {
            Image(systemName: "sparkles").font(.system(size: 10, weight: .medium))
            if w >= 104 {
                Text(model.touches.isEmpty ? "Zoom in" : "Zoom to tap").font(.system(size: 11.5, weight: .medium)).lineLimit(1)
            }
            Spacer(minLength: 0)
            Button { model.dismissSuggestion(time) } label: {
                Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).frame(width: 16, height: 16)
            }
            .buttonStyle(.plain)
            .help("Dismiss this suggestion")
            .accessibilityLabel("Dismiss suggested zoom at \(formatTime(model.preview.displayTime(time)))")
            Button { model.acceptSuggestion(time) } label: {
                Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 16, height: 16).background(Circle().fill(tint))
            }
            .buttonStyle(TactilePressStyle())
            .help("Add this zoom")
            .accessibilityLabel("Add suggested zoom at \(formatTime(model.preview.displayTime(time)))")
        }
        .foregroundStyle(hovering ? .primary : .secondary)
        .padding(.leading, 7)
        .padding(.trailing, 4)
        .frame(width: w, height: TimelineMetrics.eventRow)
        // A camera bar that isn't there yet: the same hue, fainter, with a broken edge.
        .background(shape.fill(tint.opacity(hovering ? 0.18 : 0.1)))
        .overlay(shape.strokeBorder(tint.opacity(hovering ? 0.8 : 0.55), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
        .contentShape(shape)
        .onHover { hovering = $0 }
        .offset(x: x)
        .help(model.touches.isEmpty ? "Suggested: zoom in where the screen changes at \(formatTime(model.preview.displayTime(time)))"
                                    : "Suggested: zoom in on the tap at \(formatTime(model.preview.displayTime(time)))")
        .accessibilityElement(children: .contain)
    }
}

/// "3 suggested zooms" in the timeline header, with Accept All and Dismiss All.
struct SuggestionChip: View {
    @Environment(AppModel.self) private var model
    /// Just the count beside the sparkle, where the timeline's header is short of room.
    var compact = false

    var body: some View {
        let n = model.zoomSuggestions.count
        if n > 0 {
            let name = n == 1 ? "1 suggested zoom" : "\(n) suggested zooms"
            Menu {
                Button("Accept All") { model.acceptAllSuggestions() }
                Button("Dismiss All") { model.dismissAllSuggestions() }
            } label: {
                Label(compact ? "\(n)" : name, systemImage: "sparkles")
                    .font(.system(size: 12))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.visible)
            .fixedSize()
            .foregroundStyle(.primary)
            .help(model.touches.isEmpty ? "Zooms suggested where the screen changes" : "Zooms suggested at your taps")
            .accessibilityLabel(name)
        }
    }
}
