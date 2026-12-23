import AnimatorKit
import SwiftUI

enum EventKind {
    case title, callout, caption, camera, device, rotation, fold, hand, typing, blur

    /// The kind's hue. Bars are only tinted with it (a wash and an edge), so the video stays the
    /// brightest thing on the timeline; names are in the text colour.
    var color: Color {
        switch self {
        case .title: return Color(red: 0.30, green: 0.55, blue: 1.0)
        case .callout: return Color(red: 0.25, green: 0.78, blue: 1.0)
        case .caption: return Color(red: 0.96, green: 0.68, blue: 0.22)
        case .camera: return Color(red: 0.62, green: 0.48, blue: 1.0)
        case .device: return Color(red: 0.20, green: 0.72, blue: 0.66)
        case .rotation: return Color(red: 0.93, green: 0.40, blue: 0.64) // not Captions' orange
        case .fold: return Color(red: 0.46, green: 0.58, blue: 0.98)
        case .hand, .typing: return Color(red: 0.92, green: 0.62, blue: 0.48)
        case .blur: return Color(red: 0.60, green: 0.60, blue: 0.64)
        }
    }

    /// Top to bottom on the timeline.
    static let order: [EventKind] = [.title, .callout, .caption, .camera, .device, .rotation, .fold, .hand, .typing, .blur]

    var lane: String {
        switch self {
        case .title: return "Titles"
        case .callout: return "Callouts"
        case .caption: return "Captions"
        case .camera: return "Camera"
        case .device: return "Device"
        case .rotation: return "Rotation"
        case .fold: return "Fold"
        case .hand: return "Hand"
        case .typing: return "Typing"
        case .blur: return "Blur"
        }
    }

    var symbol: String {
        switch self {
        case .title: return "textformat"
        case .callout: return "scope"
        case .caption: return "captions.bubble.fill"
        case .camera: return "video.fill"
        case .device: return "iphone.gen3"
        case .rotation: return "rotate.right"
        case .fold: return "book.pages"
        case .hand: return "hand.raised.fill"
        case .typing: return "keyboard"
        case .blur: return "eye.slash.fill"
        }
    }
}

/// One bar on the event track: a title, a camera move, or one stretch of a blur.
struct KeyMark: Hashable {
    let id: UUID
    let at: Double
    /// False for a keyframe that sets only some values: drawn hollow.
    var whole = true
}

struct TimelineEvent: Identifiable {
    let id: String
    let kind: EventKind
    let modelID: UUID
    var start: Double
    var end: Double
    var label: String
    /// Keyframes of a custom move: id and place in the bar (0...1).
    var marks: [KeyMark] = []
    /// False for blurs that cover the whole video, are split by cuts, or stand for several.
    var movable = true
    /// A blur bar that stands for a run of blurs following one thing as it moves: all of them.
    var members: [UUID] = []
    var row = 0
    /// The bar's own symbol, where it isn't its kind's (a picture among the titles).
    var symbol: String? = nil
    /// A lane under a selected custom move: one group of its values, with their keyframes.
    var lane: KeyLane? = nil
}

/// One group of a custom move's values (rotation, framing, lens), as a lane of the timeline.
struct KeyLane: Equatable {
    let title: String
    /// The `CameraChannel` bits in the group.
    let mask: UInt16
    let color: Color

    static func lanes(device: Bool) -> [KeyLane] {
        ChannelSpec.rows(device: device).map { row in
            KeyLane(title: row.title, mask: row.specs.reduce(0) { $0 | $1.channel.bit }, color: row.specs[0].color)
        }
    }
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
            let label = title.image.map { $0.deletingPathExtension().lastPathComponent } ?? (text.isEmpty ? "Title" : text)
            out.append(TimelineEvent(id: "t" + title.id.uuidString, kind: .title, modelID: title.id,
                                     start: t0 + title.start, end: t0 + title.start + title.duration,
                                     label: label, symbol: title.isPicture ? "photo" : nil))
        }
        for c in model.callouts {
            out.append(TimelineEvent(id: "co" + c.id.uuidString, kind: .callout, modelID: c.id,
                                     start: t0 + c.start, end: t0 + c.end,
                                     label: c.hasLabel ? c.text : "Outline"))
        }
        for cue in model.captions.cues {
            let text = cue.text.split(separator: "\n").first.map(String.init) ?? ""
            out.append(TimelineEvent(id: "cap" + cue.id.uuidString, kind: .caption, modelID: cue.id,
                                     start: cue.start, end: cue.end,
                                     label: text.isEmpty ? "Caption" : text))
        }
        for shot in model.shots {
            out.append(TimelineEvent(id: "s" + shot.id.uuidString, kind: shot.isDevice ? .device : .camera, modelID: shot.id,
                                     start: t0 + shot.start, end: t0 + shot.start + shot.duration,
                                     label: model.deviceMoveTitle(shot), marks: shot.kind == .keyframes ? shot.keys.map { KeyMark(id: $0.id, at: $0.at, whole: $0.isWhole) } : []))
        }
        // Mid-clip turns: a bar for the turn, in a lane of their own rather than a badge over the filmstrip.
        for m in model.rotationMarkers {
            out.append(TimelineEvent(id: "r" + m.id.uuidString, kind: .rotation, modelID: m.id,
                                     start: m.at, end: m.at + m.duration, label: "\(Int(m.angleDeg.rounded()))°"))
        }
        for m in model.foldMarkers {
            out.append(TimelineEvent(id: "f" + m.id.uuidString, kind: .fold, modelID: m.id,
                                     start: m.at, end: m.at + m.duration, label: m.pose.title, symbol: m.pose.symbol))
        }
        if model.style.hand != 0, Hands.holds(model.style) { out += Self.handBars(model.hands, edits: model.edits, duration: preview.duration) }
        if model.style.hand != 0, Hands.opensLid(model.style) { out += Self.typingBars(model.typing, edits: model.edits, duration: preview.duration) }
        out += blurBars(model.censors, edits: model.edits, duration: preview.duration)
        out.sort { $0.start < $1.start }
        // Each kind on its own rows (titles, camera, device, blurs), and a kind takes another row
        // only where its own bars overlap.
        var base = 0
        for kind in EventKind.order {
            var rowEnds: [Double] = []
            for i in out.indices where out[i].kind == kind {
                if let r = rowEnds.firstIndex(where: { $0 <= out[i].start + 0.01 }) {
                    out[i].row = base + r
                    rowEnds[r] = out[i].end
                } else {
                    out[i].row = base + rowEnds.count
                    rowEnds.append(out[i].end)
                }
            }
            base += rowEnds.count
        }
        return withKeyLanes(out, model)
    }

    /// The selected custom move's lanes, in rows of their own right under it (everything below
    /// moves down to make room).
    private static func withKeyLanes(_ events: [TimelineEvent], _ model: AppModel) -> [TimelineEvent] {
        guard model.showKeyLanes, let id = model.selectedShot, model.allSelected.count <= 1,
              let shot = model.shots.first(where: { $0.id == id }), shot.kind == .keyframes,
              let parent = events.first(where: { $0.modelID == id && ($0.kind == .camera || $0.kind == .device) }) else { return events }
        let lanes = KeyLane.lanes(device: shot.isDevice)
        var out = events
        for i in out.indices where out[i].row > parent.row { out[i].row += lanes.count }
        for (n, lane) in lanes.enumerated() {
            let marks = shot.keys.filter { $0.keyed & lane.mask != 0 }
                .map { KeyMark(id: $0.id, at: $0.at, whole: $0.keyed & lane.mask == lane.mask) }
            out.append(TimelineEvent(id: parent.id + "-lane\(n)", kind: parent.kind, modelID: id, start: parent.start, end: parent.end,
                                     label: lane.title, marks: marks, movable: false, row: parent.row + 1 + n, lane: lane))
        }
        return out
    }

    /// The names of the rows that are a custom move's lanes.
    static func laneTitles(_ events: [TimelineEvent]) -> [Int: String] {
        Dictionary(events.compactMap { e in e.lane.map { (e.row, $0.title) } }, uniquingKeysWith: { a, _ in a })
    }

    /// Blur bars. The scan makes a new blur each time what it found moves (an email address in
    /// a list that scrolls is a dozen blurs, end to end), and a bar for each filled the timeline
    /// with slivers too short to name. A run of them over the same kind of thing, each starting
    /// where the last ended and near where it was, is one bar: click it and the run is selected.
    /// Blurs drawn by hand are never joined: two of them in a row are two decisions.
    /// A bar for each time a hand is in the picture for; a time split by a cut shows as its
    /// pieces, which can't be dragged (as a blur's can't).
    static func handBars(_ hands: [HandClip], edits: EditList?, duration: Double) -> [TimelineEvent] {
        hands.flatMap { clip -> [TimelineEvent] in
            let spans = handSpans([clip], edits: edits)
            return spans.enumerated().compactMap { i, span in
                let (start, end) = (max(0, span.start), min(duration, span.end))
                guard end > start else { return nil }
                return TimelineEvent(id: "h\(clip.id.uuidString)-\(i)", kind: .hand, modelID: clip.id, start: start, end: end,
                                     label: "Hand", movable: spans.count == 1)
            }
        }
    }

    /// A bar for each text the hands type. What was typed in a recording stays where it was, and
    /// one a cut goes through can't be dragged.
    static func typingBars(_ typing: [TypedText], edits: EditList?, duration: Double) -> [TimelineEvent] {
        typing.compactMap { typed in
            let keys = Typing.keys([typed], edits: edits)
            guard let first = keys.first?.t, let last = keys.last?.t, first < duration else { return nil }
            let from = typed.start, to = typed.end + TypedText.settle
            let a = edits.map { $0.editedTime(ofSource: from) } ?? from, b = edits.map { $0.editedTime(ofSource: to) } ?? to
            let whole = typed.recorded == nil && keys.count == typed.text.count
            let words = typed.text.split(whereSeparator: \.isNewline).first.map(String.init) ?? "Typing"
            guard whole, let a, let b, b > a, b <= duration else {
                return TimelineEvent(id: "y\(typed.id.uuidString)", kind: .typing, modelID: typed.id, start: first,
                                     end: min(duration, last + TypedText.settle), label: words, movable: whole && a != nil)
            }
            return TimelineEvent(id: "y\(typed.id.uuidString)", kind: .typing, modelID: typed.id, start: a, end: b, label: words)
        }
    }

    static func blurBars(_ censors: [Censor], edits: EditList?, duration: Double) -> [TimelineEvent] {
        struct Piece { let censor: Censor; let start: Double; let end: Double; let index: Int; let alone: Bool }
        var pieces: [Piece] = []
        for censor in censors {
            let regions = censorRegions([censor], edits: edits)
            for (i, r) in regions.enumerated() {
                pieces.append(Piece(censor: censor, start: max(0, r.start), end: min(duration, r.end), index: i,
                                    alone: regions.count == 1 && !censor.wholeVideo))
            }
        }
        pieces.sort { $0.start < $1.start }
        var bars: [TimelineEvent] = []
        var lastY: [Float] = []
        for p in pieces {
            let y = p.censor.rect[1]
            let joins = p.censor.label != "Area" && !p.censor.wholeVideo
            // A moment's extra find in the middle of a run (the scan catching the same thing
            // mid-scroll) belongs to it; anything longer beside a run is a second thing.
            let sliver = p.end - p.start < 0.5
            let run = !joins ? nil : bars.indices.filter { i in
                !bars[i].members.isEmpty && bars[i].label == "Blur · \(p.censor.label)"
                    && (abs(bars[i].end - p.start) <= 0.12 || (sliver && p.start < bars[i].end)) && abs(lastY[i] - y) <= 0.25
            }.min { abs(lastY[$0] - y) < abs(lastY[$1] - y) }
            if let i = run {
                bars[i].end = max(bars[i].end, p.end)
                if !bars[i].members.contains(p.censor.id) { bars[i].members.append(p.censor.id) }
                bars[i].movable = false
                lastY[i] = y
            } else {
                bars.append(TimelineEvent(id: "c\(p.censor.id.uuidString)-\(p.index)", kind: .blur, modelID: p.censor.id,
                                          start: p.start, end: p.end, label: "Blur · \(p.censor.label)",
                                          movable: p.alone, members: joins ? [p.censor.id] : []))
                lastY.append(y)
            }
        }
        return bars
    }

    /// The rows' kinds, top to bottom (a kind with overlapping bars has several rows).
    static func rowKinds(_ events: [TimelineEvent]) -> [EventKind] {
        let rows = (events.map(\.row).max() ?? -1) + 1
        return (0..<rows).map { r in events.first { $0.row == r }?.kind ?? .title }
    }

    /// The camera lane's row, if there is one. Suggested zooms sit in it.
    static func cameraRow(_ events: [TimelineEvent]) -> Int? {
        events.first { $0.kind == .camera }?.row
    }

    /// Suggested zooms need a row of their own only while there's no camera lane yet.
    static func suggestionsNeedRow(_ model: AppModel, _ events: [TimelineEvent]) -> Bool {
        !model.zoomSuggestions.isEmpty && cameraRow(events) == nil
    }

    static func height(rows: Int) -> CGFloat {
        let n = max(rows, 1)
        return CGFloat(n) * TimelineMetrics.eventRow + CGFloat(n - 1) * TimelineMetrics.eventGap
    }

    /// Where each selected bar started when a group drag began (event id: start, end).
    @State private var groupOrigins: [String: (Double, Double)]?
    /// The drag box while selecting by dragging over empty space.
    @State private var marquee: CGRect?
    @State private var marqueeBase: [Selection] = []

    private static let rowStep = TimelineMetrics.eventRow + TimelineMetrics.eventGap

    var body: some View {
        let events = Self.events(model, preview: preview)
        let rows = (events.map(\.row).max() ?? -1) + 1
        ZStack(alignment: .topLeading) {
            // A faint lane per row, as Audio and the device tracks have, so the rows read as one grid.
            ForEach(0..<max(rows, 1), id: \.self) { row in
                RoundedRectangle(cornerRadius: TimelineMetrics.radius, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
                    .frame(width: scale.width, height: TimelineMetrics.eventRow)
                    .offset(y: CGFloat(row) * Self.rowStep)
                    .allowsHitTesting(false)
            }
            // Click empty space to deselect; drag over it to select every bar the box touches.
            Color.clear
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("eventTrack"))
                    .onChanged { v in
                        guard hypot(v.translation.width, v.translation.height) > 3 else { return }
                        if marquee == nil {
                            marqueeBase = NSEvent.modifierFlags.contains(.shift) ? model.allSelected : []
                        }
                        let r = CGRect(x: min(v.startLocation.x, v.location.x), y: min(v.startLocation.y, v.location.y),
                                       width: abs(v.translation.width), height: abs(v.translation.height))
                        marquee = r
                        let hit = events.filter { e in
                            !model.isLocked(TrackLane(e.kind)) && CGRect(x: scale.x(e.start), y: CGFloat(e.row) * Self.rowStep,
                                   width: max(14, scale.x(e.end) - scale.x(e.start)), height: TimelineMetrics.eventRow)
                                .intersects(r)
                        }.flatMap(selections(for:))
                        var group = marqueeBase
                        for s in hit where !group.contains(s) { group.append(s) }
                        model.setSelection(group)
                    }
                    .onEnded { _ in
                        if marquee == nil { model.select(nil) }
                        marquee = nil
                    })
            if events.isEmpty {
                // Quiet interactive prompt matching empty Audio below.
                Menu {
                    OverlayItems(model: model)
                    Divider()
                    AnimationItems(model: model)
                } label: {
                    Label("Add a title, zoom, blur or move", systemImage: "plus")
                        .font(.system(size: 11))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .foregroundStyle(.secondary)
                .padding(.leading, 6)
                .frame(height: TimelineMetrics.eventRow, alignment: .leading)
                .disabled(model.input == nil)
                .help("Add an overlay or animation at the playhead (or ⌘V to paste)")
            }
            ForEach(events.filter { $0.lane != nil }) { event in
                if let lane = event.lane {
                    KeyLaneRow(event: event, lane: lane, scale: scale, snap: { snap($0, excluding: event.modelID) })
                        .offset(x: scale.x(event.start), y: CGFloat(event.row) * Self.rowStep)
                        .allowsHitTesting(!model.isLocked(TrackLane(event.kind)))
                        .transition(.opacity)
                }
            }
            ForEach(events.filter { $0.lane == nil }) { event in
                EventPill(event: event, selected: isSelected(event), scale: scale,
                          selectedKey: model.selectedKeyframe,
                          snap: { snap($0, excluding: event.modelID) },
                          onMoveBegan: { beginGroupMove(event, events) },
                          onChange: { s, e, moving in apply(event, start: s, end: e, moving: moving) },
                          onEnded: { groupOrigins = nil; audioOrigins = [:] },
                          onSelect: { select(event) },
                          keys: keyActions(for: event))
                    .offset(y: CGFloat(event.row) * Self.rowStep)
                    .contextMenu { menu(for: event) }
                    // Switched off: dimmed, as it's left out of the video. Locked: not to be clicked,
                    // dragged or right-clicked until the row is unlocked.
                    .opacity(model.isOff(TrackLane(event.kind)) ? 0.4 : 1)
                    .allowsHitTesting(!model.isLocked(TrackLane(event.kind)))
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.9, anchor: .leading).combined(with: .opacity))
            }
            if let marquee {
                Rectangle()
                    .fill(Color.accentColor.opacity(0.12))
                    .overlay(Rectangle().strokeBorder(Color.accentColor, lineWidth: 1))
                    .frame(width: marquee.width, height: marquee.height)
                    .offset(x: marquee.minX, y: marquee.minY)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: scale.width, height: Self.height(rows: rows), alignment: .topLeading)
        .coordinateSpace(.named("eventTrack"))
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: rows)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: events.map(\.id))
    }

    private func selection(for e: TimelineEvent) -> Selection { Self.selection(for: e) }

    static func selection(for e: TimelineEvent) -> Selection {
        switch e.kind {
        case .title: return .title(e.modelID)
        case .callout: return .callout(e.modelID)
        case .caption: return .caption(e.modelID)
        case .camera, .device: return .shot(e.modelID)
        case .rotation: return .rotation(e.modelID)
        case .fold: return .fold(e.modelID)
        case .hand: return .hand(e.modelID)
        case .typing: return .typing(e.modelID)
        case .blur: return .censor(e.modelID)
        }
    }

    /// Everything a bar stands for: itself, or every blur of a run.
    private func selections(for e: TimelineEvent) -> [Selection] {
        e.members.count > 1 ? e.members.map { .censor($0) } : [selection(for: e)]
    }

    private func isSelected(_ e: TimelineEvent) -> Bool {
        selections(for: e).contains { model.isSelected($0) }
    }

    /// Click selects just this bar; shift- or ⌘-click adds it to (or takes it out of) the selection.
    private func select(_ e: TimelineEvent) {
        let mine = selections(for: e)
        if !NSEvent.modifierFlags.intersection([.shift, .command]).isEmpty {
            if mine.count > 1 {
                let rest = model.allSelected.filter { !mine.contains($0) }
                model.setSelection(isSelected(e) ? rest : rest + mine)
            } else {
                model.toggleInSelection(mine[0])
            }
        } else if mine.count > 1 {
            model.setSelection(mine)
        } else {
            model.select(mine[0])
        }
    }

    /// Dragging a bar that's part of a group moves the whole group.
    private func beginGroupMove(_ e: TimelineEvent, _ events: [TimelineEvent]) {
        let sel = selection(for: e)
        guard model.isSelected(sel), model.allSelected.count > 1 else {
            if !model.isSelected(sel) { model.select(sel) }
            groupOrigins = nil
            return
        }
        var o: [String: (Double, Double)] = [:]
        for ev in events where ev.movable && model.isSelected(selection(for: ev)) { o[ev.id] = (ev.start, ev.end) }
        groupOrigins = o
    }

    private func apply(_ e: TimelineEvent, start s: Double, end en: Double, moving: Bool) {
        guard moving, let origins = groupOrigins, let mine = origins[e.id] else {
            apply(e, start: s, end: en)
            return
        }
        // Keep the whole group inside the video.
        let lo = origins.values.map(\.0).min() ?? 0, hi = origins.values.map(\.1).max() ?? 0
        let d = min(max(s - mine.0, -lo), scale.duration - hi)
        for ev in Self.events(model, preview: preview) {
            guard let o = origins[ev.id] else { continue }
            apply(ev, start: o.0 + d, end: o.1 + d)
        }
        // Audio clips in the selection move along too.
        for case .audio(let id) in model.allSelected {
            guard let i = model.audio.clips.firstIndex(where: { $0.id == id }) else { continue }
            if audioOrigins[id] == nil { audioOrigins[id] = model.audio.clips[i].start }
            model.audio.clips[i].start = max(0, (audioOrigins[id] ?? 0) + d)
        }
    }

    @State private var audioOrigins: [UUID: Double] = [:]

    /// Keyframe diamonds on a custom move: select, drag along the bar, add (⌥-click), delete.
    private func keyActions(for e: TimelineEvent) -> KeyActions? {
        guard e.kind == .camera || e.kind == .device, !e.marks.isEmpty else { return nil }
        let id = e.modelID
        return KeyActions(
            select: { key in
                model.select(.shot(id))
                model.selectedKeyframe = key
                model.showInspector = true
                if let shot = model.shots.first(where: { $0.id == id }), let k = shot.keys.first(where: { $0.id == key }) {
                    model.preview.seek(to: model.preview.trimStart + shot.start + k.at * shot.duration)
                }
            },
            move: { key, at in
                guard let i = model.shots.firstIndex(where: { $0.id == id }),
                      let j = model.shots[i].keys.firstIndex(where: { $0.id == key }) else { return }
                model.shots[i].keys[j].at = min(1, max(0, at))
                model.shots[i].settle()
                let shot = model.shots[i]
                model.preview.seek(to: model.preview.trimStart + shot.start + shot.keys[j].at * shot.duration)
            },
            add: { at in
                guard let i = model.shots.firstIndex(where: { $0.id == id }) else { return }
                model.checkpoint()
                let j = model.shots[i].keyframe(at: min(1, max(0, at)), snap: 0.02)
                let key = model.shots[i].keys[j].id
                model.select(.shot(id))
                model.selectedKeyframe = key
                model.showInspector = true
            },
            delete: { key in
                guard let i = model.shots.firstIndex(where: { $0.id == id }) else { return }
                guard model.shots[i].keys.count > 2 else {
                    model.notify("A move needs at least 2 keyframes. Delete the whole move instead.")
                    return
                }
                model.checkpoint()
                model.shots[i].removeKey(key)
                if model.selectedKeyframe == key { model.selectedKeyframe = nil }
            })
    }

    private func apply(_ e: TimelineEvent, start s: Double, end en: Double) {
        Self.setSpan(e, start: s, end: en, model: model, preview: preview)
    }

    /// Puts the thing a bar stands for at `s`...`en` (timeline seconds).
    static func setSpan(_ e: TimelineEvent, start s: Double, end en: Double, model: AppModel, preview: PreviewController) {
        let t0 = preview.trimStart
        switch e.kind {
        case .title:
            guard let i = model.titles.firstIndex(where: { $0.id == e.modelID }) else { return }
            model.titles[i].start = max(0, s - t0)
            model.titles[i].duration = max(0.3, en - s)
        case .callout:
            guard let i = model.callouts.firstIndex(where: { $0.id == e.modelID }) else { return }
            model.callouts[i].start = max(0, s - t0)
            model.callouts[i].duration = max(0.3, en - s)
        case .caption:
            guard let i = model.captions.cues.firstIndex(where: { $0.id == e.modelID }) else { return }
            let oldStart = model.captions.cues[i].start
            let oldEnd = model.captions.cues[i].end
            let newStart = max(0, s)
            let newEnd = max(newStart + 0.15, en)
            model.captions.cues[i].start = newStart
            model.captions.cues[i].end = newEnd
            if !model.captions.cues[i].words.isEmpty {
                // By the cue's own length: a plain move shifts the words, a resize stretches them.
                let scaleFactor = (newEnd - newStart) / max(0.1, oldEnd - oldStart)
                model.captions.cues[i].words = model.captions.cues[i].words.map { w in
                    CaptionWord(
                        text: w.text,
                        start: newStart + (w.start - oldStart) * scaleFactor,
                        end: newStart + (w.end - oldStart) * scaleFactor
                    )
                }
            }
        case .camera, .device:
            guard let i = model.shots.firstIndex(where: { $0.id == e.modelID }) else { return }
            model.shots[i].start = max(0, s - t0)
            model.shots[i].duration = max(0.8, en - s)
        case .rotation:
            guard let i = model.rotationMarkers.firstIndex(where: { $0.id == e.modelID }) else { return }
            // The bar is the turn: where it starts, and how long it takes (the inspector's Turn speed).
            model.rotationMarkers[i].at = max(0, s)
            model.rotationMarkers[i].duration = min(2, max(0.15, en - s))
        case .fold:
            guard let i = model.foldMarkers.firstIndex(where: { $0.id == e.modelID }) else { return }
            model.foldMarkers[i].at = max(0, s)
            model.foldMarkers[i].duration = min(2.5, max(0.2, en - s))
        case .hand:
            guard let i = model.hands.firstIndex(where: { $0.id == e.modelID }) else { return }
            // Kept in recording time, as a blur is; long enough for the hand to come in and leave.
            let a = model.edits?.sourceTime(at: s) ?? s
            let b = model.edits?.sourceTime(at: en) ?? en
            guard b - a >= HandClip.shortest else { return }
            model.hands[i].start = a
            model.hands[i].end = b
        case .typing:
            guard let i = model.typing.firstIndex(where: { $0.id == e.modelID }) else { return }
            // In recording time, as the hand's. Drawn out or pushed in, it is typed slower or faster.
            let a = model.edits?.sourceTime(at: s) ?? s
            let b = model.edits?.sourceTime(at: en) ?? en
            model.typing[i].span(from: a, to: b, resized: abs((en - s) - (e.end - e.start)) > 0.02)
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

    /// Right-click acts on the group if the bar is in it, else on just this bar.
    private func selectForMenu(_ e: TimelineEvent) {
        guard !isSelected(e) else { return }
        let mine = selections(for: e)
        if mine.count > 1 { model.setSelection(mine) } else { model.select(mine[0]) }
    }

    /// Edges a dragged bar snaps to: playhead, cuts, taps, trim, the music's beats, and every other bar.
    private func snap(_ v: Double, excluding id: UUID) -> Double {
        var targets = [0, preview.duration, preview.time, preview.trimStart, preview.trimEnd]
        targets += model.clipSegments.map(\.start)
        targets += model.tapTimes
        targets += model.musicBeats.map { $0 + preview.trimStart }
        for e in Self.events(model, preview: preview) where e.modelID != id {
            targets += [e.start, e.end]
        }
        return scale.snap(v, to: targets)
    }

    @ViewBuilder private func menu(for e: TimelineEvent) -> some View {
        let n = isSelected(e) ? model.allSelected.count : selections(for: e).count
        // A turn or a callout isn't something the timeline's clipboard carries: no Copy or
        // Duplicate for it.
        if e.kind != .rotation && e.kind != .fold && e.kind != .callout && e.kind != .typing {
            Button(n > 1 ? "Copy \(n) Items" : "Copy") { selectForMenu(e); model.copyTimelineSelection() }
            Button(n > 1 ? "Duplicate \(n) Items" : "Duplicate") { selectForMenu(e); model.duplicateTimelineSelection() }
        }
        if n > 1 {
            Button("Delete \(n) Items", role: .destructive) { selectForMenu(e); model.deleteAllSelected() }
        }
        Divider()
        switch e.kind {
        case .title:
            Button("Copy Style") { model.selectedTitle = e.modelID; model.copyStyle() }
            Button("Paste Style") { model.selectedTitle = e.modelID; model.pasteStyle() }
            Button("Paste Style to All Titles") { model.pasteStyle(toAllTitles: true) }
            Divider()
            Button("Delete Title", role: .destructive) { model.removeTitle(e.modelID) }
        case .callout:
            ForEach(CalloutStyle.allCases, id: \.self) { style in
                Button(style.name) {
                    guard let i = model.callouts.firstIndex(where: { $0.id == e.modelID }), model.callouts[i].style != style else { return }
                    model.checkpoint()
                    model.callouts[i].style = style
                }
            }
            Divider()
            Button("Delete Callout", role: .destructive) { model.deleteCallout(e.modelID) }
        case .caption:
            Button("Delete Caption", role: .destructive) { model.removeCaptionCue(e.modelID) }
        case .camera:
            if let shot = model.shots.first(where: { $0.id == e.modelID }), shot.canEditAsKeyframes {
                Button("Edit as Keyframes") { model.editAsKeyframes(e.modelID) }
            }
            Button("Delete Camera Move", role: .destructive) { model.removeShot(e.modelID) }
        case .device:
            Button("Delete Device Move", role: .destructive) { model.removeShot(e.modelID) }
        case .rotation:
            ForEach([(Float(0), "Portrait (0°)"), (90, "Landscape Right (90°)"), (-90, "Landscape Left (−90°)"), (180, "Upside Down (180°)")], id: \.0) { deg, name in
                Button(name) {
                    guard let i = model.rotationMarkers.firstIndex(where: { $0.id == e.modelID }) else { return }
                    model.checkpoint()
                    model.rotationMarkers[i].angleDeg = deg
                }
            }
            Divider()
            Button("Delete Rotation", role: .destructive) { model.removeRotationMarker(e.modelID) }
        case .fold:
            ForEach(DuoPose.allCases) { pose in
                Button("\(pose.title) (\(Int(pose.defaultFoldDeg))°)") {
                    guard let i = model.foldMarkers.firstIndex(where: { $0.id == e.modelID }) else { return }
                    model.checkpoint()
                    model.foldMarkers[i].pose = pose
                    model.foldMarkers[i].foldDeg = pose.defaultFoldDeg
                }
            }
            Divider()
            Button("Delete Fold Keyframe", role: .destructive) { model.removeFoldMarker(e.modelID) }
        case .hand:
            Button("Delete Hand Time", role: .destructive) { model.removeHand(e.modelID) }
        case .typing:
            Button("Delete Typing", role: .destructive) { model.removeTyping(e.modelID) }
        case .blur:
            if e.members.count <= 1 {
                Button("Delete Blur", role: .destructive) { model.removeCensor(e.modelID) }
            }
        }
    }
}

/// What a bar's keyframe diamonds do.
/// A lane under a selected custom move: the keyframes of one group of its values. Drag a
/// diamond to move just those values in time (they split off from the rest of their keyframe,
/// and join another dropped onto); click to go to it; right-click to remove them.
struct KeyLaneRow: View {
    @Environment(AppModel.self) private var model
    let event: TimelineEvent
    let lane: KeyLane
    let scale: TimelineScale
    let snap: (Double) -> Double
    /// The keyframe holding the dragged values now (it changes when they split off), where the
    /// drag started, and whether it has moved.
    @State private var drag: (id: UUID, at: Double, moved: Bool)?

    private var shotIndex: Int? { model.shots.firstIndex { $0.id == event.modelID } }

    var body: some View {
        let width = max(14, scale.x(event.end) - scale.x(event.start))
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: TimelineMetrics.radius, style: .continuous)
                .fill(lane.color.opacity(0.1))
                .frame(width: width, height: TimelineMetrics.eventRow - 8)
                .allowsHitTesting(false)
            ForEach(event.marks, id: \.id) { m in diamond(m, width: width) }
        }
        .frame(width: width, height: TimelineMetrics.eventRow, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(lane.title) keyframes")
    }

    private func diamond(_ m: KeyMark, width: CGFloat) -> some View {
        let isSel = m.id == model.selectedKeyframe
        let inset = min(7, width * 0.25)
        let x = min(max(CGFloat(m.at) * width, inset), width - inset)
        return Image(systemName: m.whole ? "diamond.fill" : "diamond.lefthalf.filled")
            .font(.system(size: isSel ? 10 : 8))
            .foregroundStyle(lane.color)
            .overlay { if isSel { Image(systemName: "diamond").font(.system(size: 13, weight: .bold)).foregroundStyle(.white) } }
            .frame(width: 14, height: TimelineMetrics.eventRow)
            .contentShape(Rectangle())
            .offset(x: x - 7)
            .hoverCursor(.pointingHand)
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .onChanged { v in
                    guard let s = shotIndex else { return }
                    var d = drag ?? (m.id, m.at, false)
                    if !d.moved, abs(v.translation.width) > 2 {
                        d.moved = true
                        model.checkpoint()
                        model.preview.pause()
                    }
                    if d.moved {
                        let length = event.end - event.start
                        let t = snap(event.start + (d.at + Double(v.translation.width / width)) * length)
                        d.id = model.shots[s].moveChannels(lane.mask, ofKey: d.id, to: (t - event.start) / max(length, 1e-6))
                        model.selectedKeyframe = d.id
                        seek(to: d.id)
                    }
                    drag = d
                }
                .onEnded { _ in
                    if let d = drag, let s = shotIndex {
                        if d.moved {
                            let frame = (1.0 / 30) / max(model.shots[s].duration, 0.01)
                            model.selectedKeyframe = model.shots[s].mergeKey(d.id, snap: frame)
                        } else {
                            model.selectedKeyframe = m.id
                            model.showInspector = true
                            seek(to: m.id)
                        }
                    }
                    drag = nil
                })
            .contextMenu {
                Button("Remove \(lane.title) Keyframe", role: .destructive) {
                    guard let s = shotIndex else { return }
                    model.checkpoint()
                    if !model.shots[s].clear(lane.mask, ofKey: m.id) {
                        model.notify("These values need a keyframe somewhere in the move.")
                    }
                }
            }
            .help("\(lane.title) keyframe: click to go to it, drag to move just these values in time, right-click to remove")
            .accessibilityLabel("\(lane.title) keyframe")
    }

    private func seek(to key: UUID) {
        guard let s = shotIndex, let k = model.shots[s].keys.first(where: { $0.id == key }) else { return }
        model.preview.seek(to: model.preview.trimStart + model.shots[s].start + k.at * model.shots[s].duration)
    }
}

struct KeyActions {
    let select: (UUID) -> Void
    let move: (UUID, Double) -> Void
    let add: (Double) -> Void
    let delete: (UUID) -> Void
}

/// A draggable bar: drag the middle to move, the ends to resize. Snaps while dragging. A custom
/// move's keyframes are diamonds you can click, drag, ⌥-click to add, or right-click to delete.
struct EventPill: View {
    @Environment(AppModel.self) private var model
    let event: TimelineEvent
    let selected: Bool
    let scale: TimelineScale
    let selectedKey: UUID?
    let snap: (Double) -> Double
    let onMoveBegan: () -> Void
    /// New start and end, and whether the bar is being moved (not resized).
    let onChange: (Double, Double, Bool) -> Void
    let onEnded: () -> Void
    let onSelect: () -> Void
    let keys: KeyActions?

    @State private var dragOrigin: (start: Double, end: Double)?
    /// Whether the last drag step landed on a snap target, so the tick plays once per snap.
    @State private var snapped = false
    /// The time an edge has snapped to, for the guide line.
    @State private var snapAt: Double?
    /// Where this drag's undo step began: the whole drag is one step, however long it pauses.
    @State private var oneStep: Int?
    @State private var hovering = false
    /// The keyframe being dragged and where it started (0...1).
    @State private var keyDrag: (id: UUID, at: Double, moved: Bool)?
    private let handle: CGFloat = 6

    /// A light tick as an edge snaps to something, like titles snapping on the canvas.
    private func noteSnap(_ raw: Double, _ result: Double) {
        let now = abs(raw - result) > 1e-6
        if now && !snapped { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        snapped = now
    }

    var body: some View {
        let a = scale.x(event.start), b = scale.x(event.end)
        let width = max(14, b - a)
        let shape = RoundedRectangle(cornerRadius: TimelineMetrics.radius, style: .continuous)
        HStack(spacing: 5) {
            Image(systemName: event.symbol ?? event.kind.symbol).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
            // The lane and the icon already say Blur: the bar names what is blurred. A bar too
            // short for a word shows the icon alone instead of a clipped one (at 48 pt it showed
            // one letter and an ellipsis); the whole text is in its tooltip.
            if width >= 72 {
                Text(event.kind == .blur ? event.label.replacingOccurrences(of: "Blur · ", with: "") : event.label)
                    .font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.85)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 7)
        .offset(y: keys != nil && selected ? -3 : 0)
        .frame(width: width, height: TimelineMetrics.eventRow)
        // A wash of the kind's colour with an edge of it. Selected: the accent outline, as
        // everywhere else on the timeline. Lifted only while it's dragged.
        .background(shape.fill(event.kind.color.opacity(selected ? 0.5 : hovering ? 0.34 : 0.26)))
        .background(shape.fill(Color(nsColor: .windowBackgroundColor)))
        .overlay { shape.strokeBorder(selected ? Color.accentColor : event.kind.color.opacity(0.6), lineWidth: selected ? 2 : 1) }
        .shadow(color: .black.opacity(dragOrigin != nil ? 0.3 : 0), radius: 4, y: 2)
        .overlay(alignment: .leading) { if event.movable { edgeHandle(left: true) } }
        .overlay(alignment: .trailing) { if event.movable { edgeHandle(left: false) } }
        .contentShape(shape)
        .onHover { hovering = $0 }
        .gesture(event.movable ? moveGesture : nil)
        .gesture(SpatialTapGesture().onEnded { v in
            // ⌥-click on a custom move adds a keyframe there.
            if let keys, NSEvent.modifierFlags.contains(.option) {
                keys.add(Double(v.location.x / width))
            } else {
                onSelect()
            }
        })
        .overlay(alignment: .leading) {
            if keys != nil {
                ZStack(alignment: .leading) {
                    ForEach(event.marks, id: \.id) { m in diamond(m, width: width) }
                }
                .frame(width: width, height: TimelineMetrics.eventRow, alignment: .leading)
            }
        }
        // While dragging: the dragged keyframe's time, or the bar's span, plus a snap guide line.
        .overlay(alignment: .topLeading) { dragTimeOverlay(width: width) }
        .overlay(alignment: .topLeading) {
            if let snapAt {
                Color.yellow.frame(width: 1, height: 1200)
                    .offset(x: scale.x(snapAt) - a - 0.5, y: -600)
                    .allowsHitTesting(false)
            }
        }
        .offset(x: a)
        .zIndex(dragOrigin != nil ? 1 : 0)
        .help(help)
        .accessibilityElement()
        .accessibilityLabel("\(event.label), \(formatTime(scale.display(event.start))) to \(formatTime(scale.display(event.end)))")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { onSelect() }
        .accessibilityAction(named: "Move Earlier") { nudge(-0.25, resize: false) }
        .accessibilityAction(named: "Move Later") { nudge(0.25, resize: false) }
        .accessibilityAction(named: "Make Longer") { nudge(0.25, resize: true) }
        .accessibilityAction(named: "Make Shorter") { nudge(-0.25, resize: true) }
    }

    private var help: String {
        if keys != nil {
            return "\(event.label): drag to move, drag an end to change its length. Click a ◆ keyframe to edit it, drag it to retime, ⌥-click the bar to add one."
        }
        return event.movable ? "\(event.label): drag to move, drag an end to change its length. Shift-click to select more." : event.label
    }

    @ViewBuilder
    private func dragTimeOverlay(width: CGFloat) -> some View {
        if let kd = keyDrag, kd.moved, let mark = event.marks.first(where: { $0.id == kd.id }) {
            let kt = event.start + mark.at * (event.end - event.start)
            Text(formatTime(scale.display(kt)))
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.white)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Capsule().fill(.black.opacity(0.8)))
                .fixedSize()
                .offset(x: max(0, CGFloat(mark.at) * width - 22), y: -20)
                .allowsHitTesting(false)
        } else if dragOrigin != nil {
            Text("\(formatTime(scale.display(event.start))) – \(formatTime(scale.display(event.end)))")
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.white)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Capsule().fill(.black.opacity(0.8)))
                .fixedSize()
                .offset(y: -20)
                .allowsHitTesting(false)
        }
    }

    private var minLength: Double {
        event.kind == .camera || event.kind == .device ? 0.8 : event.kind == .rotation ? 0.15 : 0.3
    }

    private func diamond(_ m: KeyMark, width: CGFloat) -> some View {
        let isSel = m.id == selectedKey && selected
        // Inset from the outer resize strips so keyframe diamonds at 0 and 1 don't block resizing.
        let inset = min(9, width * 0.25)
        let x = min(max(CGFloat(m.at) * width, inset), width - inset)
        return Image(systemName: m.whole ? "diamond.fill" : "diamond")
            .fontWeight(m.whole ? .regular : .heavy)
            // Small dots until the bar is selected, so twenty of them don't crowd its name; along the
            // foot of the bar, clear of its border (lower, they read as clipped by the edge).
            .font(.system(size: (isSel ? 9 : selected ? 6 : 5) + (m.whole ? 0 : 1)))
            .foregroundStyle(isSel ? Color.accentColor : Color.primary.opacity(selected ? 0.9 : 0.75))
            .frame(width: 12, height: 10)
            .contentShape(Rectangle())
            .frame(height: TimelineMetrics.eventRow, alignment: .bottom)
            .offset(x: x - 6, y: -1)
            .hoverCursor(.pointingHand)
            .highPriorityGesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .onChanged { v in
                    let o = keyDrag ?? (m.id, m.at, false)
                    let moved = o.moved || abs(v.translation.width) > 2
                    if moved, oneStep == nil { oneStep = model.beginOneStep() }
                    keyDrag = (m.id, o.at, moved)
                    guard moved, let keys else { return }
                    let length = event.end - event.start
                    let raw = event.start + (o.at + Double(v.translation.width / width)) * length
                    let t = snap(raw)
                    noteSnap(raw, t)
                    snapAt = abs(raw - t) > 1e-6 ? t : nil
                    keys.move(m.id, (t - event.start) / max(length, 1e-6))
                }
                .onEnded { _ in
                    if keyDrag?.moved != true { keys?.select(m.id) }
                    keyDrag = nil
                    if let start = oneStep { model.endOneStep(from: start); oneStep = nil }
                    snapped = false; snapAt = nil
                })
            .contextMenu {
                Button("Edit Keyframe") { keys?.select(m.id) }
                Button("Delete Keyframe", role: .destructive) { keys?.delete(m.id) }
            }
            .help(m.whole ? "Keyframe: click to edit, drag to retime, right-click to delete"
                  : "Keyframe that sets some values: click to edit, drag to retime, right-click to delete")
    }

    private func nudge(_ d: Double, resize: Bool) {
        guard event.movable else { return }
        if resize { onChange(event.start, max(event.start + minLength, event.end + d), false) }
        else { let s = max(0, event.start + d); onChange(s, s + event.end - event.start, true) }
    }

    private var moveGesture: some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { v in
                if dragOrigin == nil { oneStep = model.beginOneStep(); onMoveBegan() }
                let o = dragOrigin ?? (event.start, event.end)
                dragOrigin = o
                let length = o.end - o.start
                let raw = o.start + scale.seconds(v.translation.width)
                var s = snap(raw)
                let startSnapped = abs(s - raw) > 1e-6
                let e = snap(s + length)
                let endSnapped = abs(e - (s + length)) > 1e-6
                if endSnapped { s = e - length }
                noteSnap(raw, s)
                s = min(max(0, s), scale.duration - length)
                snapAt = endSnapped ? s + length : startSnapped ? s : nil
                onChange(s, s + length, true)
            }
            .onEnded { _ in
                dragOrigin = nil; snapped = false; snapAt = nil; onEnded()
                if let start = oneStep { model.endOneStep(from: start); oneStep = nil }
            }
    }

    private func edgeHandle(left: Bool) -> some View {
        Rectangle()
            .fill(Color.white.opacity(0.001))
            .frame(width: handle)
            .contentShape(Rectangle())
            .hoverCursor(.resizeLeftRight)
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { v in
                    if dragOrigin == nil { oneStep = model.beginOneStep() }
                    let o = dragOrigin ?? (event.start, event.end)
                    dragOrigin = o
                    let dt = scale.seconds(v.translation.width)
                    if left {
                        let raw = o.start + dt, s = snap(raw)
                        noteSnap(raw, s)
                        snapAt = abs(raw - s) > 1e-6 ? s : nil
                        onChange(max(0, min(s, o.end - minLength)), o.end, false)
                    } else {
                        let raw = o.end + dt, e = snap(raw)
                        noteSnap(raw, e)
                        snapAt = abs(raw - e) > 1e-6 ? e : nil
                        onChange(o.start, min(scale.duration, max(e, o.start + minLength)), false)
                    }
                }
                .onEnded { _ in
                dragOrigin = nil; snapped = false; snapAt = nil; onEnded()
                if let start = oneStep { model.endOneStep(from: start); oneStep = nil }
            })
    }
}
