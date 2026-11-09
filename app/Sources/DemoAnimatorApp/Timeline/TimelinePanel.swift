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
        let rows = (EventTrack.events(model, preview: preview).map(\.row).max() ?? -1) + 1
        let suggest = model.zoomSuggestions.isEmpty ? 0 : TimelineMetrics.eventRow + TimelineMetrics.eventGap
        let fixed = TimelineMetrics.rulerHeight + EventTrack.height(rows: rows) + suggest + AudioTrack.height(model)
            + TimelineMetrics.tapOverhang + TimelineMetrics.trackGap * 3 + 12
        let minHeight = TimelineMetrics.gripHeight + TimelineMetrics.headerHeight + fixed + TimelineMetrics.minVideo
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
        // Over the ruler, just under the tools, so it never covers the canvas or its toolbar.
        .overlay(alignment: .top) { TimelineNoticeView().offset(y: TimelineMetrics.gripHeight + TimelineMetrics.headerHeight + 2) }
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
    static let width: CGFloat = 80

    var body: some View {
        let events = EventTrack.events(model, preview: preview)
        let kinds = EventTrack.rowKinds(events)
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: TimelineMetrics.rulerHeight + TimelineMetrics.trackGap)
            if kinds.isEmpty {
                label("Overlays", symbol: "plus.square.dashed", color: .secondary)
                    .frame(height: TimelineMetrics.eventRow)
            }
            ForEach(Array(kinds.enumerated()), id: \.offset) { r, kind in
                Group {
                    // Name the first row of each kind; extra rows of the same kind stay blank.
                    if r == 0 || kinds[r - 1] != kind {
                        label(kind.lane, symbol: kind.symbol, color: kind.color)
                    } else {
                        Color.clear
                    }
                }
                .frame(height: TimelineMetrics.eventRow)
                .padding(.bottom, r < kinds.count - 1 ? TimelineMetrics.eventGap : 0)
            }
            if !model.zoomSuggestions.isEmpty {
                label("Suggested", symbol: "sparkles", color: .secondary)
                    .frame(height: TimelineMetrics.eventRow)
                    .padding(.top, TimelineMetrics.eventGap)
            }
            Color.clear.frame(height: TimelineMetrics.trackGap)
            label("Video", symbol: "film", color: .primary)
                .frame(height: videoHeight)
            Color.clear.frame(height: TimelineMetrics.tapOverhang + TimelineMetrics.trackGap)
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
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 9, weight: .semibold)).foregroundStyle(color)
            Text(text).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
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
        let rows = (EventTrack.events(model, preview: preview).map(\.row).max() ?? -1) + 1
        let hasSuggestions = !model.zoomSuggestions.isEmpty
        let suggest = hasSuggestions ? TimelineMetrics.eventRow + TimelineMetrics.eventGap : 0
        let total = TimelineMetrics.rulerHeight + gap + EventTrack.height(rows: rows) + suggest + gap
            + videoHeight + TimelineMetrics.tapOverhang + gap + AudioTrack.height(model)
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: gap) {
                TimelineRuler(preview: preview, scale: scale)
                VStack(alignment: .leading, spacing: TimelineMetrics.eventGap) {
                    EventTrack(preview: preview, scale: scale)
                    if hasSuggestions { SuggestionTrack(scale: scale) }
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

/// Clip tools on the left, transport in the middle, zoom and Add Clip on the right.
struct TimelineHeader: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                AddMenu()
                Divider().frame(height: 16)
                ClipTools()
                SelectionTools()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Transport(preview: preview)
            ZoomControls()
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

/// Icon-only tools, one style: split, speed, freeze, delete, pauses.
struct ClipTools: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 2) {
            // Split stays clickable: on a screenshot it explains why it can't, and it splits audio.
            ToolButton(symbol: "scissors", help: "Split at the playhead (⌘B): a clip, or the selected audio clip") { model.splitAtPlayhead() }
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
                ToolIcon(symbol: "gauge.with.dots.needle.67percent")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Speed of the selected clip")
            .accessibilityLabel("Speed")
            Menu {
                ForEach([1.0, 2.0, 3.0, 5.0], id: \.self) { s in
                    Button(String(format: "Hold %g s", s)) { model.freezeAtPlayhead(seconds: s) }
                }
            } label: {
                ToolIcon(symbol: "snowflake")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Hold the frame at the playhead (⇧⌘F)")
            .accessibilityLabel("Freeze frame")
            ToolButton(symbol: "film.stack", help: "Delete the video clip at the playhead (⌘⌫)") { model.deleteClipAtPlayhead() }
                .disabled(!model.canDeleteClip)
            TrimPausesButton()
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .font(.system(size: 14))
                .frame(width: 30, height: 26)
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
                Text(n == 1 ? "1 selected" : "\(n) selected")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .padding(.leading, 10)
                    .padding(.trailing, 2)
                ToolButton(symbol: "doc.on.doc", help: "Copy (⌘C); ⌘V pastes at the playhead") { model.copyTimelineSelection() }
                ToolButton(symbol: "plus.square.on.square", help: "Duplicate (⌘D)") { model.duplicateTimelineSelection() }
                ToolButton(symbol: "xmark.bin", help: "Delete the selected items (⌫)") { model.deleteAllSelected() }
                ToolButton(symbol: "xmark", help: "Deselect (Esc)") { model.select(nil) }
                    .font(.system(size: 10))
            }
            .foregroundStyle(.primary)
            .background(Capsule().fill(Color.accentColor.opacity(0.12)))
            .padding(.leading, 6)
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
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 14))
            .frame(width: 30, height: 26)
            .contentShape(Rectangle())
    }
}

struct ToolButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    var body: some View {
        Button(action: action) { ToolIcon(symbol: symbol) }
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
                    .frame(width: 32, height: 32)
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

/// Reads `time`, so only this small view redraws every frame.
struct TimeReadout: View {
    let preview: PreviewController

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(formatTime(preview.time))
                .font(.system(size: 15, weight: .semibold).monospacedDigit())
            Text("of \(formatTime(preview.duration))")
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .frame(minWidth: 120, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Time \(formatTime(preview.time)) of \(formatTime(preview.duration))")
    }
}

struct ZoomControls: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 6) {
            SuggestionChip()
                .padding(.trailing, 6)
            Button { model.zoomTimeline(by: 1 / 1.5) } label: { Image(systemName: "minus.magnifyingglass") }
                .disabled(model.timelineZoom <= 1.01)
                .help("Zoom out (⌘−)")
                .accessibilityLabel("Zoom timeline out")
            ViewThatFits(in: .horizontal) {
                Slider(value: $model.timelineZoom, in: 1...12)
                    .controlSize(.small)
                    .frame(width: 80)
                    // The system track is nearly invisible on the dark bar: draw a clearer one under it.
                    .background(Capsule().fill(Color.primary.opacity(0.25)).frame(height: 3))
                Color.clear.frame(width: 0)
            }
            .accessibilityLabel("Timeline zoom")
            Button { model.zoomTimeline(by: 1.5) } label: { Image(systemName: "plus.magnifyingglass") }
                .disabled(model.timelineZoom >= 12)
                .help("Zoom in (⌘=, or pinch)")
                .accessibilityLabel("Zoom timeline in")
            Button("Fit") { model.timelineZoom = 1 }
                .controlSize(.small)
                .disabled(model.timelineZoom <= 1.01)
                .help("Fit the whole video (⌘0)")
            Divider().frame(height: 16).padding(.horizontal, 4)
            AddClipMenu()
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
    }
}

/// Add recordings or screenshots, at the end or at the playhead.
struct AddClipMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Menu {
            Button("Add at End…") { model.chooseClipsToAdd() }
            Button("Insert at Playhead…") { model.chooseClipsToInsert() }
        } label: {
            ToolIcon(symbol: "plus.rectangle.on.rectangle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(.primary)
        .disabled(model.input == nil)
        .help("Add recordings or screenshots at the end (⇧⌘O) or at the playhead (⌥⇧⌘O)")
        .accessibilityLabel("Add clip")
    }
}

/// Accessibility value with the playhead time, read in its own modifier so only it tracks `time`.
struct PlayheadAccessibilityValue: ViewModifier {
    let preview: PreviewController
    var prefix: String?

    func body(content: Content) -> some View {
        let time = formatTime(preview.time)
        content.accessibilityValue(prefix.map { "\($0), \(time)" } ?? "\(time) of \(formatTime(preview.duration))")
    }
}
