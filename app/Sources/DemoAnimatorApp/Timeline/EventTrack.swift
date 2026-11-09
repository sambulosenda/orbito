import AnimatorKit
import SwiftUI

enum EventKind {
    case title, camera, device, blur

    /// Dark enough for white 11 pt text to pass 4.5:1 in both appearances.
    var color: Color {
        switch self {
        case .title: return Color(red: 0.145, green: 0.388, blue: 0.851)
        case .camera: return Color(red: 0.486, green: 0.302, blue: 0.859)
        case .device: return Color(red: 0.055, green: 0.475, blue: 0.435)
        case .blur: return Color(red: 0.345, green: 0.345, blue: 0.365)
        }
    }

    var symbol: String {
        switch self {
        case .title: return "textformat"
        case .camera: return "video.fill"
        case .device: return "iphone.gen3"
        case .blur: return "eye.slash.fill"
        }
    }
}

/// One bar on the event track: a title, a camera move, or one stretch of a blur.
struct TimelineEvent: Identifiable {
    let id: String
    let kind: EventKind
    let modelID: UUID
    var start: Double
    var end: Double
    var label: String
    var marks: [Double] = []
    /// False for blurs that cover the whole video or are split by cuts.
    var movable = true
    var row = 0
}

/// Titles, camera moves and blurs on as few rows as they need: a new row only where bars overlap.
struct EventTrack: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let preview: PreviewController
    let scale: TimelineScale

    /// Events with rows assigned, earliest first.
    static func events(_ model: AppModel, preview: PreviewController) -> [TimelineEvent] {
        let t0 = preview.trimStart
        var out: [TimelineEvent] = []
        for title in model.titles {
            let text = title.text.split(separator: "\n").first.map(String.init) ?? ""
            out.append(TimelineEvent(id: "t" + title.id.uuidString, kind: .title, modelID: title.id,
                                     start: t0 + title.start, end: t0 + title.start + title.duration,
                                     label: text.isEmpty ? "Title" : text))
        }
        for shot in model.shots {
            out.append(TimelineEvent(id: "s" + shot.id.uuidString, kind: shot.isDevice ? .device : .camera, modelID: shot.id,
                                     start: t0 + shot.start, end: t0 + shot.start + shot.duration,
                                     label: shot.displayTitle, marks: shot.kind == .keyframes ? shot.keys.map(\.at) : []))
        }
        for censor in model.censors {
            let regions = censorRegions([censor], edits: model.edits)
            for (i, r) in regions.enumerated() {
                out.append(TimelineEvent(id: "c\(censor.id.uuidString)-\(i)", kind: .blur, modelID: censor.id,
                                         start: max(0, r.start), end: min(preview.duration, r.end),
                                         label: "Blur · \(censor.label)",
                                         movable: regions.count == 1 && !censor.wholeVideo))
            }
        }
        out.sort { $0.start < $1.start }
        var rowEnds: [Double] = []
        for i in out.indices {
            if let r = rowEnds.firstIndex(where: { $0 <= out[i].start + 0.01 }) {
                out[i].row = r
                rowEnds[r] = out[i].end
            } else {
                out[i].row = rowEnds.count
                rowEnds.append(out[i].end)
            }
        }
        return out
    }

    static func height(rows: Int) -> CGFloat {
        let n = max(rows, 1)
        return CGFloat(n) * TimelineMetrics.eventRow + CGFloat(n - 1) * TimelineMetrics.eventGap
    }

    var body: some View {
        let events = Self.events(model, preview: preview)
        let rows = (events.map(\.row).max() ?? -1) + 1
        ZStack(alignment: .topLeading) {
            // Clicking empty space deselects, like the stage.
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { model.select(nil) }
            if events.isEmpty {
                Text("Titles, zooms and blurs appear here. Click + on the playhead to add one.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(height: TimelineMetrics.eventRow)
                    .padding(.leading, 4)
            }
            ForEach(events) { event in
                EventPill(event: event, selected: isSelected(event), scale: scale,
                          snap: { snap($0, excluding: event.modelID) },
                          onChange: { s, e in apply(event, start: s, end: e) },
                          onSelect: { select(event) })
                    .offset(y: CGFloat(event.row) * (TimelineMetrics.eventRow + TimelineMetrics.eventGap))
                    .contextMenu { menu(for: event) }
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.9, anchor: .leading).combined(with: .opacity))
            }
        }
        .frame(width: scale.width, height: Self.height(rows: rows), alignment: .topLeading)
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: rows)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: events.map(\.id))
    }

    private func isSelected(_ e: TimelineEvent) -> Bool {
        switch e.kind {
        case .title: return model.selectedTitle == e.modelID
        case .camera, .device: return model.selectedShot == e.modelID
        case .blur: return model.selectedCensor == e.modelID
        }
    }

    private func select(_ e: TimelineEvent) {
        switch e.kind {
        case .title: model.selectedTitle = e.modelID; model.inspectorTab = .text
        case .camera, .device: model.selectedShot = e.modelID; model.inspectorTab = .camera
        case .blur: model.selectedCensor = e.modelID; model.inspectorTab = .blur
        }
    }

    private func apply(_ e: TimelineEvent, start s: Double, end en: Double) {
        let t0 = preview.trimStart
        switch e.kind {
        case .title:
            guard let i = model.titles.firstIndex(where: { $0.id == e.modelID }) else { return }
            model.titles[i].start = max(0, s - t0)
            model.titles[i].duration = max(0.3, en - s)
        case .camera, .device:
            guard let i = model.shots.firstIndex(where: { $0.id == e.modelID }) else { return }
            model.shots[i].start = max(0, s - t0)
            model.shots[i].duration = max(0.8, en - s)
        case .blur:
            guard let i = model.censors.firstIndex(where: { $0.id == e.modelID }) else { return }
            // Censors are kept in recording time; the bar is in edited time.
            let a = model.edits?.sourceTime(at: s) ?? s
            let b = model.edits?.sourceTime(at: en) ?? en
            guard b - a > 0.1 else { return }
            model.censors[i].start = a
            model.censors[i].end = b
        }
    }

    /// Edges a dragged bar snaps to: playhead, cuts, taps, trim, and every other bar.
    private func snap(_ v: Double, excluding id: UUID) -> Double {
        var targets = [0, preview.duration, preview.time, preview.trimStart, preview.trimEnd]
        targets += model.clipSegments.map(\.start)
        targets += model.tapTimes
        for e in Self.events(model, preview: preview) where e.modelID != id {
            targets += [e.start, e.end]
        }
        return scale.snap(v, to: targets)
    }

    @ViewBuilder private func menu(for e: TimelineEvent) -> some View {
        switch e.kind {
        case .title:
            Button("Copy Style") { model.selectedTitle = e.modelID; model.copyStyle() }
            Button("Paste Style") { model.selectedTitle = e.modelID; model.pasteStyle() }
            Button("Paste Style to All Titles") { model.pasteStyle(toAllTitles: true) }
            Divider()
            Button("Delete Title", role: .destructive) { model.removeTitle(e.modelID) }
        case .camera:
            if let shot = model.shots.first(where: { $0.id == e.modelID }), shot.canEditAsKeyframes {
                Button("Edit as Keyframes") { model.editAsKeyframes(e.modelID) }
            }
            Button("Delete Camera Move", role: .destructive) { model.removeShot(e.modelID) }
        case .device:
            Button("Delete Device Move", role: .destructive) { model.removeShot(e.modelID) }
        case .blur:
            Button("Delete Blur", role: .destructive) { model.removeCensor(e.modelID) }
        }
    }
}

/// A draggable bar: drag the middle to move, the ends to resize. Snaps while dragging.
struct EventPill: View {
    let event: TimelineEvent
    let selected: Bool
    let scale: TimelineScale
    let snap: (Double) -> Double
    let onChange: (Double, Double) -> Void
    let onSelect: () -> Void

    @State private var dragOrigin: (start: Double, end: Double)?
    /// Whether the last drag step landed on a snap target, so the tick plays once per snap.
    @State private var snapped = false
    private let handle: CGFloat = 6

    /// A light tick as an edge snaps to something, like titles snapping on the canvas.
    private func noteSnap(_ raw: Double, _ result: Double) {
        let now = abs(raw - result) > 1e-6
        if now && !snapped { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        snapped = now
    }

    var body: some View {
        let a = scale.x(event.start), b = scale.x(event.end)
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        HStack(spacing: 5) {
            Image(systemName: event.kind.symbol).font(.system(size: 9, weight: .semibold))
            Text(event.label).font(.system(size: 11, weight: .semibold)).lineLimit(1)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 7)
        .frame(width: max(14, b - a), height: TimelineMetrics.eventRow)
        .background(shape.fill(event.kind.color))
        .overlay {
            if !event.marks.isEmpty {
                GeometryReader { g in
                    ForEach(event.marks, id: \.self) { m in
                        Image(systemName: "diamond.fill")
                            .font(.system(size: 7))
                            .foregroundStyle(.white)
                            .position(x: CGFloat(m) * g.size.width, y: g.size.height / 2)
                    }
                }
                .allowsHitTesting(false)
            }
        }
        .overlay { shape.strokeBorder(.white, lineWidth: selected ? 2 : 0) }
        // A ring outside the pill too, so the selection reads at a glance.
        .overlay { if selected { shape.inset(by: -3).strokeBorder(event.kind.color, lineWidth: 1.5) } }
        .shadow(color: .black.opacity(selected || dragOrigin != nil ? 0.3 : 0), radius: 4, y: 2)
        .overlay(alignment: .leading) { if event.movable { edgeHandle(left: true) } }
        .overlay(alignment: .trailing) { if event.movable { edgeHandle(left: false) } }
        .contentShape(shape)
        .offset(x: a)
        .gesture(event.movable ? moveGesture : nil)
        .onTapGesture(perform: onSelect)
        .help(event.movable ? "\(event.label): drag to move, drag an end to change its length" : event.label)
        .accessibilityElement()
        .accessibilityLabel("\(event.label), \(formatTime(event.start)) to \(formatTime(event.end))")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { onSelect() }
        .accessibilityAction(named: "Move Earlier") { nudge(-0.25, resize: false) }
        .accessibilityAction(named: "Move Later") { nudge(0.25, resize: false) }
        .accessibilityAction(named: "Make Longer") { nudge(0.25, resize: true) }
        .accessibilityAction(named: "Make Shorter") { nudge(-0.25, resize: true) }
    }

    private func nudge(_ d: Double, resize: Bool) {
        guard event.movable else { return }
        if resize { onChange(event.start, max(event.start + 0.3, event.end + d)) }
        else { let s = max(0, event.start + d); onChange(s, s + event.end - event.start) }
    }

    private var moveGesture: some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { v in
                let o = dragOrigin ?? (event.start, event.end)
                dragOrigin = o
                let length = o.end - o.start
                let raw = o.start + scale.seconds(v.translation.width)
                var s = snap(raw)
                let e = snap(s + length)
                if abs(e - (s + length)) > 1e-6 { s = e - length }
                noteSnap(raw, s)
                s = min(max(0, s), scale.duration - length)
                onChange(s, s + length)
            }
            .onEnded { _ in dragOrigin = nil; snapped = false }
    }

    private func edgeHandle(left: Bool) -> some View {
        Rectangle()
            .fill(Color.white.opacity(0.001))
            .frame(width: handle)
            .contentShape(Rectangle())
            .onHover { inside in
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { v in
                    let o = dragOrigin ?? (event.start, event.end)
                    dragOrigin = o
                    let dt = scale.seconds(v.translation.width)
                    if left {
                        let raw = o.start + dt, s = snap(raw)
                        noteSnap(raw, s)
                        onChange(max(0, min(s, o.end - 0.3)), o.end)
                    } else {
                        let raw = o.end + dt, e = snap(raw)
                        noteSnap(raw, e)
                        onChange(o.start, min(scale.duration, max(e, o.start + 0.3)))
                    }
                }
                .onEnded { _ in dragOrigin = nil; snapped = false })
    }
}
