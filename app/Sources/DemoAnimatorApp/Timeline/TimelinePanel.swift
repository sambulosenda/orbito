import AnimatorKit
import SwiftUI

/// The bottom panel: tools, transport and zoom on top; then the ruler, the event track (titles,
/// camera moves, blurs), the video with its taps, and the music. Drag the top edge to resize:
/// extra height goes to the filmstrip.
struct TimelinePanel: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    @AppStorage("timelineHeight") private var storedHeight: Double = 236
    @State private var pinchBase: CGFloat = 1
    @State private var resizeOrigin: Double?
    @State private var scrollBox = ScrollViewBox()

    var body: some View {
        let events = EventTrack.events(model, preview: preview)
        let rows = (events.map(\.row).max() ?? -1) + 1
        let suggest = EventTrack.suggestionsNeedRow(model, events) ? TimelineMetrics.eventRow + TimelineMetrics.eventGap : 0
        let fixed = TimelineMetrics.rulerHeight + EventTrack.height(rows: rows) + suggest + AudioTrack.height(model)
            + TimelineMetrics.tapOverhang + TimelineMetrics.trackGap * 3 + 24 // and room under the last lane
        let minHeight = TimelineMetrics.gripHeight + TimelineMetrics.headerHeight + fixed + (preview.isStill ? 40 : TimelineMetrics.minVideo)
        // A screenshot is one picture: its row needs far less room than a recording's filmstrip.
        let maxVideo = preview.isStill ? 48 : TimelineMetrics.maxVideo
        let maxHeight = TimelineMetrics.gripHeight + TimelineMetrics.headerHeight + fixed + maxVideo
        let height = min(max(CGFloat(storedHeight), minHeight), maxHeight)
        let videoHeight = height - TimelineMetrics.gripHeight - TimelineMetrics.headerHeight - fixed

        VStack(spacing: 0) {
            grip(min: minHeight, max: maxHeight, current: height)
            TimelineHeader(preview: preview)
                .frame(height: TimelineMetrics.headerHeight)
                .padding(.horizontal, TimelineMetrics.horizontalInset)
            HStack(alignment: .top, spacing: 0) {
            TrackLabels(preview: preview, videoHeight: videoHeight)
                .frame(width: TrackLabels.width)
            GeometryReader { geo in
                let width = max(geo.size.width - TimelineMetrics.horizontalInset * 2, 10) * model.timelineZoom
                let scale = TimelineScale(duration: preview.duration, width: width)
                ScrollView(.horizontal, showsIndicators: model.timelineZoom > 1.01) {
                    TimelineContent(preview: preview, scale: scale, videoHeight: videoHeight)
                        .padding(.horizontal, TimelineMetrics.horizontalInset)
                        .background(EnclosingScrollView(box: scrollBox))
                }
                .scrollDisabled(model.timelineZoom <= 1.01)
                // Zoom around the playhead, not the left edge. SwiftUI's scrollTo ignores its anchor
                // on macOS, so set the NSScrollView's offset directly, after the wider layout lands.
                .onChange(of: width) { _, w in
                    let target = scale.x(preview.time) + TimelineMetrics.horizontalInset - geo.size.width / 2
                    let maxOffset = max(0, w + TimelineMetrics.horizontalInset * 2 - geo.size.width)
                    DispatchQueue.main.async {
                        guard let sv = scrollBox.view else { return }
                        sv.contentView.scroll(to: NSPoint(x: min(max(0, target), maxOffset), y: sv.contentView.bounds.origin.y))
                        sv.reflectScrolledClipView(sv.contentView)
                    }
                }
            }
            .gesture(MagnifyGesture()
                .onChanged { v in model.timelineZoom = min(12, max(1, pinchBase * v.magnification)) }
                .onEnded { _ in pinchBase = model.timelineZoom })
            }
        }
        .frame(height: height)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
        // Just above the panel's left corner: clear of every track, the ruler and the canvas's toolbar.
        .overlay(alignment: .topLeading) {
            TimelineNoticeView().fixedSize().padding(.leading, TimelineMetrics.horizontalInset)
                .alignmentGuide(.top) { $0[.bottom] + 8 }
        }
        .onChange(of: model.timelineZoom) { _, z in pinchBase = z }
    }

    private func grip(min lo: CGFloat, max hi: CGFloat, current: CGFloat) -> some View {
        ZStack {
            Color.clear
            Capsule().fill(.tertiary).frame(width: 36, height: 4)
        }
        .frame(height: TimelineMetrics.gripHeight)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside { NSCursor.resizeUpDown.push() } else { NSCursor.pop() }
        }
        .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { v in
                let o = resizeOrigin ?? Double(current)
                resizeOrigin = o
                storedHeight = Double(min(max(CGFloat(o) - v.translation.height, lo), hi))
            }
            .onEnded { _ in resizeOrigin = nil })
        .help("Drag to make the timeline taller or shorter")
        .accessibilityElement()
        .accessibilityLabel("Timeline height")
        .accessibilityAdjustableAction { dir in
            storedHeight = Double(min(max(current + (dir == .increment ? 20 : -20), lo), hi))
        }
    }
}

/// Names of the tracks, beside them and fixed while the timeline scrolls sideways.
struct TrackLabels: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    let videoHeight: CGFloat
    static let width: CGFloat = 96

    var body: some View {
        let events = EventTrack.events(model, preview: preview)
        let kinds = EventTrack.rowKinds(events)
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: TimelineMetrics.rulerHeight + TimelineMetrics.trackGap)
            if kinds.isEmpty {
                label("Overlays", symbol: "square.stack", color: .secondary)
                    .frame(height: TimelineMetrics.eventRow)
            }
            ForEach(Array(kinds.enumerated()), id: \.offset) { r, kind in
                Group {
                    // Name the first row of each kind; extra rows of the same kind stay blank.
                    if r == 0 || kinds[r - 1] != kind {
                        label(kind.lane, symbol: kind.symbol, color: .secondary)
                    } else {
                        Color.clear
                    }
                }
                .frame(height: TimelineMetrics.eventRow)
                .padding(.bottom, r < kinds.count - 1 ? TimelineMetrics.eventGap : 0)
            }
            if EventTrack.suggestionsNeedRow(model, events) {
                label("Camera", symbol: EventKind.camera.symbol, color: .secondary)
                    .frame(height: TimelineMetrics.eventRow)
                    .padding(.top, TimelineMetrics.eventGap)
            }
            Color.clear.frame(height: TimelineMetrics.trackGap)
            label("Video", symbol: "film", color: .secondary)
                .frame(height: videoHeight)
            // The strip of tap markers under the video, named when there are any.
            Group {
                if model.editedTouches.tracks.isEmpty { Color.clear } else { label("Taps", symbol: "hand.tap", color: .secondary) }
            }
            .frame(height: TimelineMetrics.tapOverhang)
            Color.clear.frame(height: TimelineMetrics.trackGap)
            if AudioTrack.lanes(model).isEmpty {
                label("Audio", symbol: "waveform", color: .secondary)
                    .frame(height: TimelineMetrics.audioHeight)
            }
            ForEach(AudioTrack.lanes(model), id: \.self) { lane in
                label(lane.title, symbol: lane == .music ? "music.note" : lane == .voice ? "mic" : "speaker.wave.2", color: .secondary)
                    .frame(height: TimelineMetrics.audioHeight)
                    .padding(.bottom, TimelineMetrics.eventGap)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 2)
        .padding(.leading, 10)
    }

    private func label(_ text: String, symbol: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 11, weight: .medium)).foregroundStyle(color).frame(width: 16)
            Text(text).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Everything on the time axis, stacked, with the playhead across all of it.
struct TimelineContent: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    let scale: TimelineScale
    let videoHeight: CGFloat

    var body: some View {
        let gap = TimelineMetrics.trackGap
        let events = EventTrack.events(model, preview: preview)
        let rows = (events.map(\.row).max() ?? -1) + 1
        let ownRow = EventTrack.suggestionsNeedRow(model, events)
        let suggest = ownRow ? TimelineMetrics.eventRow + TimelineMetrics.eventGap : 0
        let total = TimelineMetrics.rulerHeight + gap + EventTrack.height(rows: rows) + suggest + gap
            + videoHeight + TimelineMetrics.tapOverhang + gap + AudioTrack.height(model)
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: gap) {
                TimelineRuler(preview: preview, scale: scale)
                VStack(alignment: .leading, spacing: TimelineMetrics.eventGap) {
                    EventTrack(preview: preview, scale: scale)
                        // Suggested zooms sit in the camera lane, where accepting one puts its move.
                        .overlay(alignment: .topLeading) {
                            if let r = EventTrack.cameraRow(events), !model.zoomSuggestions.isEmpty {
                                SuggestionTrack(scale: scale)
                                    .offset(y: CGFloat(r) * (TimelineMetrics.eventRow + TimelineMetrics.eventGap))
                            }
                        }
                    if ownRow { SuggestionTrack(scale: scale) }
                }
                VideoTrack(preview: preview, scale: scale, height: videoHeight)
                AudioTrack(preview: preview, scale: scale)
            }
            TimelinePlayhead(preview: preview, scale: scale, height: total)
        }
        .frame(width: scale.width, height: total, alignment: .topLeading)
        .coordinateSpace(.named("timelineContent"))
        .padding(.top, 2)
    }
}

/// Holds the AppKit scroll view behind the timeline's SwiftUI ScrollView.
final class ScrollViewBox {
    weak var view: NSScrollView?
}

/// Finds the NSScrollView this view sits in, so the timeline can set its offset exactly.
struct EnclosingScrollView: NSViewRepresentable {
    let box: ScrollViewBox

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        guard box.view == nil else { return }
        DispatchQueue.main.async { box.view = view.enclosingScrollView }
    }
}

/// Add and the clip tools on the left, transport in the middle, zoom on the right: three groups
/// on glass, like the window's toolbar and the canvas's.
struct TimelineHeader: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController

    var body: some View {
        // Tools at the left, zoom at the right, the transport between. In a narrow window with
        // the inspector open the tools drop their names first, then the zoom group its words and
        // its slider, rather than the row running off both edges. The transport stays outside
        // both choices: its time changes every frame, and anything measured as a candidate here
        // would be measured again each time it did.
        HeaderLayout {
            ViewThatFits(in: .horizontal) {
                tools(labels: 2)
                tools(labels: 1)
                tools(labels: 0)
            }
            Transport(preview: preview)
                .padding(.leading, 4).padding(.trailing, 10)
                .frame(height: 34)
                .floatingGlass(in: Capsule())
            ViewThatFits(in: .horizontal) {
                zoom(compact: 0)
                zoom(compact: 1)
                zoom(compact: 2)
            }
        }
    }

    /// `compact` 1: the suggestions as a count, no Fit button. 2: also no zoom slider.
    private func zoom(compact: Int) -> some View {
        ZoomControls(compact: compact)
            .padding(.horizontal, 10)
            .frame(height: 34)
            .floatingGlass(in: Capsule())
    }

    /// 2: every tool named. 1: Split, Speed and Freeze named. 0: icons alone.
    private func tools(labels: Int) -> some View {
        HStack(spacing: 6) {
            AddMenu()
            Divider().frame(height: 16)
            ClipTools(labels: labels)
            SelectionTools()
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .floatingGlass(in: Capsule())
    }
}

/// The timeline header's row: the first view at the leading edge, the third at the trailing edge,
/// the second centred between them where there's room. The third keeps its widest form while the
/// first can still make room by taking a narrower one; only then does the third narrow.
struct HeaderLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        return CGSize(width: proposal.width ?? sizes.reduce(0) { $0 + $1.width }, height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let (leading, middle, trailing) = (subviews[0], subviews[1], subviews[2])
        let mid = middle.sizeThatFits(.unspecified)
        let gap: CGFloat = 8 // at least this much between neighbours
        let room = max(0, bounds.width - mid.width - gap * 2)
        var trailingWidth = trailing.sizeThatFits(.unspecified).width
        var leadingOffer = max(0, room - trailingWidth)
        let leadingWidth = leading.sizeThatFits(ProposedViewSize(width: leadingOffer, height: bounds.height)).width
        if leadingWidth > leadingOffer {
            // The leading group is as narrow as it gets: the trailing one fits into what's left.
            leadingOffer = leadingWidth + 0.5
            let offer = max(0, room - leadingWidth)
            trailingWidth = trailing.sizeThatFits(ProposedViewSize(width: offer, height: bounds.height)).width
            trailing.place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing,
                           proposal: ProposedViewSize(width: max(offer, trailingWidth), height: bounds.height))
        } else {
            trailing.place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing,
                           proposal: ProposedViewSize(width: trailingWidth + 0.5, height: bounds.height))
        }
        leading.place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading,
                      proposal: ProposedViewSize(width: leadingOffer, height: bounds.height))
        // Centred in the header, moved aside only as far as a neighbour needs.
        let lowest = bounds.minX + leadingWidth + gap, highest = max(lowest, bounds.maxX - trailingWidth - gap - mid.width)
        middle.place(at: CGPoint(x: min(max(bounds.midX - mid.width / 2, lowest), highest), y: bounds.midY), anchor: .leading,
                     proposal: ProposedViewSize(mid))
    }
}

/// Icon-only tools, one style: split, speed, freeze, delete, pauses.
struct ClipTools: View {
    @Environment(AppModel.self) private var model
    var labels = 0

    var body: some View {
        HStack(spacing: 2) {
            // Split stays clickable: on a screenshot it explains why it can't, and it splits audio.
            ToolButton(symbol: "scissors", title: labels > 0 ? "Split" : nil, help: "Split at the playhead (⌘B): a clip, or the selected audio clip") { model.splitAtPlayhead() }
            // Speed, freeze, delete clip and pauses only mean something for recordings.
            if !model.preview.isStill {
            Group {
            Menu {
                ForEach([0.25, 0.5, 1, 1.5, 2, 4], id: \.self) { x in
                    Toggle(String(format: "%g×", x), isOn: Binding(
                        get: { model.speedAtPlayhead == x },
                        set: { _ in model.setClipSpeed(x) }))
                }
            } label: {
                ToolIcon(symbol: "gauge.with.dots.needle.67percent", title: labels > 0 ? "Speed" : nil)
            }
            .menuStyle(.button)
            .buttonStyle(.borderless)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Speed of the selected clip")
            .accessibilityLabel("Speed")
            Menu {
                ForEach([1.0, 2.0, 3.0, 5.0], id: \.self) { s in
                    Button(String(format: "Hold %g s", s)) { model.freezeAtPlayhead(seconds: s) }
                }
            } label: {
                ToolIcon(symbol: "snowflake", title: labels > 0 ? "Freeze" : nil)
            }
            .menuStyle(.button)
            .buttonStyle(.borderless)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Hold the frame at the playhead (⇧⌘F)")
            .accessibilityLabel("Freeze frame")
            ToolButton(symbol: "rectangle.badge.minus", title: labels > 1 ? "Delete Clip" : nil, help: "Delete the video clip at the playhead (⌘⌫)") { model.deleteClipAtPlayhead() }
                .disabled(!model.canDeleteClip)
            if labels > 1 {
                TrimPausesButton()
                    .labelStyle(.titleAndIcon)
                    .buttonStyle(.borderless)
                    .font(.system(size: 12))
                    .padding(.horizontal, 5)
                    .frame(height: 26)
            } else {
                TrimPausesButton()
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .font(.system(size: 14))
                    .frame(width: 30, height: 26)
            }
            }
            .disabled(!model.canEdit)
            }
        }
        .foregroundStyle(.primary)
    }
}

/// Add anything at the playhead: titles, moves, blurs, audio, clips, or what you copied.
struct AddMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Menu {
            Section("At the playhead") {
                Button("Title") { model.switchMode(to: .edit); model.addTitle(); model.inspectorTab = .text }
                Button("Zoom Here") { model.switchMode(to: .edit); model.addShot(.zoomToArea) }
                Menu("Camera Move") {
                    ForEach(CameraMoveKind.choices.filter { $0.kind != .zoomToArea }, id: \.name) { c in
                        Button(c.name) { model.switchMode(to: .edit); model.addShot(c.kind) }
                    }
                }
                Button("Device Move") { model.switchMode(to: .edit); model.addDeviceMove() }
                Button("Blur Area") { model.switchMode(to: .edit); model.drawCensor() }
                Button("Tap") { model.switchMode(to: .edit); model.addingTaps = true; model.inspectorTab = .taps }
            }
            Section("Audio") {
                Button("Music…") { model.addAudio(lane: .music) }
                Button("Voice-over…") { model.addAudio(lane: .voice) }
                Button("Sound…") { model.addAudio(lane: .effects) }
            }
            Section("Clips") {
                Button("Recording or Screenshot at End…") { model.switchMode(to: .edit); model.chooseClipsToAdd() }
                Button("Recording or Screenshot at Playhead…") { model.switchMode(to: .edit); model.chooseClipsToInsert() }
            }
            if model.canPasteTimeline {
                Divider()
                Button("Paste at Playhead (⌘V)") { model.pasteTimeline() }
            }
        } label: {
            Label("Add", systemImage: "plus")
                .font(.system(size: 12, weight: .semibold))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .disabled(model.input == nil)
        .help("Add a title, move, blur, audio or clip at the playhead")
    }
}

/// What's selected on the timeline, with copy, duplicate and delete. Hidden when nothing is.
struct SelectionTools: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.hasTimelineSelection {
            let n = model.allSelected.count
            HStack(spacing: 0) {
                Divider().frame(height: 16).padding(.horizontal, 4)
                if n > 1 {
                    Text("\(n) selected")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .padding(.trailing, 2)
                }
                ToolButton(symbol: "doc.on.doc", help: "Copy (⌘C); ⌘V pastes at the playhead") { model.copyTimelineSelection() }
                ToolButton(symbol: "plus.square.on.square", help: "Duplicate (⌘D)") { model.duplicateTimelineSelection() }
                ToolButton(symbol: "trash", help: "Delete the selected items (⌫)") { model.deleteAllSelected() }
                ToolButton(symbol: "xmark", help: "Deselect (Esc)") { model.select(nil) }
                    .font(.system(size: 10))
            }
            .foregroundStyle(.primary)
            .fixedSize()
            .transition(.opacity)
        }
    }
}

/// A short message above the timeline when something can't be done.
struct TimelineNoticeView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            if let text = model.timelineNotice {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill").foregroundStyle(.secondary)
                    Text(text).font(.system(size: 12))
                    Button { model.timelineNotice = nil } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)) }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Dismiss")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.separator))
                .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .animation(.snappy(duration: 0.2), value: model.timelineNotice)
    }
}

struct ToolIcon: View {
    let symbol: String
    var title: String?
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 14))
            if let title { Text(title).font(.system(size: 12)) }
        }
        .padding(.horizontal, title == nil ? 0 : 5)
        .frame(minWidth: 30)
        .frame(height: 26)
        .contentShape(Rectangle())
    }
}

struct ToolButton: View {
    let symbol: String
    var title: String?
    let help: String
    let action: () -> Void
    var body: some View {
        Button(action: action) { ToolIcon(symbol: symbol, title: title) }
            .buttonStyle(.borderless)
            .help(help)
            .accessibilityLabel(help)
    }
}

/// Back to start, play, and the time.
struct Transport: View {
    let preview: PreviewController

    var body: some View {
        HStack(spacing: 8) {
            Button { preview.seek(to: preview.trimStart) } label: {
                Image(systemName: "backward.end.fill").font(.system(size: 12))
                    .frame(width: 26, height: 26).contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .help("Back to the start")
            .accessibilityLabel("Back to start")
            Button { preview.togglePlay() } label: {
                Image(systemName: preview.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(.primary.opacity(0.1)))
                    .contentShape(Circle())
            }
            .buttonStyle(.borderless)
            .help(preview.isPlaying ? "Pause (Space)" : "Play (Space)")
            .accessibilityLabel(preview.isPlaying ? "Pause" : "Play")
            TimeReadout(preview: preview)
        }
        .foregroundStyle(.primary)
    }
}

struct ZoomControls: View {
    @Environment(AppModel.self) private var model
    /// 1: the suggestions as a count, no Fit button. 2: also no slider (the two buttons still zoom).
    var compact = 0

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 6) {
            SuggestionChip(compact: compact > 0)
                .padding(.trailing, compact > 0 ? 0 : 6)
            Button { model.zoomTimeline(by: 1 / 1.5) } label: { Image(systemName: "minus.magnifyingglass").frame(width: 24, height: 24).contentShape(Rectangle()) }
                .disabled(model.timelineZoom <= 1.01)
                .help("Zoom out (⌘−)")
                .accessibilityLabel("Zoom timeline out")
            if compact < 2 { ZoomSlider(value: $model.timelineZoom) }
            Button { model.zoomTimeline(by: 1.5) } label: { Image(systemName: "plus.magnifyingglass").frame(width: 24, height: 24).contentShape(Rectangle()) }
                .disabled(model.timelineZoom >= 12)
                .help("Zoom in (⌘=, or pinch)")
                .accessibilityLabel("Zoom timeline in")
            if compact < 1 {
                Button("Fit") { model.timelineZoom = 1 }
                    .controlSize(.small)
                    .disabled(model.timelineZoom <= 1.01)
                    .help("Fit the whole video (⌘0)")
            }
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
    }
}

/// The zoom slider, drawn here: the system one's track all but disappears on dark glass.
struct ZoomSlider: View {
    @Binding var value: CGFloat
    private let width: CGFloat = 84
    private let knob: CGFloat = 12

    var body: some View {
        let f = min(1, max(0, (value - 1) / 11))
        ZStack(alignment: .leading) {
            Capsule().fill(Color.primary.opacity(0.2)).frame(height: 4)
            Capsule().fill(Color.primary.opacity(0.6)).frame(width: knob / 2 + f * (width - knob), height: 4)
            Circle().fill(.white)
                .shadow(color: .black.opacity(0.35), radius: 1, y: 0.5)
                .frame(width: knob, height: knob)
                .offset(x: f * (width - knob))
        }
        .frame(width: width, height: 22)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { v in
            value = 1 + 11 * min(1, max(0, (v.location.x - knob / 2) / (width - knob)))
        })
        .help("Zoom the timeline")
        .accessibilityElement()
        .accessibilityLabel("Timeline zoom")
        .accessibilityValue("\(Int((value * 100).rounded())) percent")
        .accessibilityAdjustableAction { dir in value = min(12, max(1, value * (dir == .increment ? 1.5 : 1 / 1.5))) }
    }
}

/// Accessibility value with the playhead time, read in its own modifier so only it tracks `time`.
struct PlayheadAccessibilityValue: ViewModifier {
    let preview: PreviewController
    var prefix: String?

    func body(content: Content) -> some View {
        // While the video plays the value says so, without the time: a value that changed every
        // frame had the window updated every frame for whatever was listening (measured: about
        // an eighth of the main thread). Paused, it gives the time.
        if preview.isPlaying {
            content.accessibilityValue(prefix.map { "\($0), playing" } ?? "Playing")
        } else {
            let time = formatTime(preview.time)
            content.accessibilityValue(prefix.map { "\($0), \(time)" } ?? "\(time) of \(formatTime(preview.duration))")
        }
    }
}
