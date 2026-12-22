import AnimatorKit
import Combine
import SwiftUI

/// The bottom panel: tools, transport and zoom on top; then the ruler, the event track (titles,
/// camera moves, blurs), the video with its taps, and the music. Drag the top edge to resize.
/// It takes at most `maxShare` of the column it's in, so the preview keeps its room however many
/// tracks there are: past that, the tracks scroll.
struct TimelinePanel: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    /// The canvas column's height (preview and timeline); 0 before it's measured.
    var available: CGFloat = 0
    static let maxShare: CGFloat = 0.55
    @AppStorage("timelineHeight") private var storedHeight: Double = 360
    @State private var pinchBase: CGFloat = 1
    @State private var resizeOrigin: Double?
    @State private var scrollBox = ScrollViewBox()
    /// ⌥ + scroll over the timeline zooms it.
    @State private var wheelMonitor: Any?
    /// While playing zoomed in, how often to check the playhead is still in view.
    private let follow = Timer.publish(every: 0.12, on: .main, in: .common).autoconnect()

    var body: some View {
        let events = EventTrack.events(model, preview: preview)
        let rows = (events.map(\.row).max() ?? -1) + 1
        let suggest = EventTrack.suggestionsNeedRow(model, events) ? TimelineMetrics.eventRow + TimelineMetrics.eventGap : 0
        let extraDevices = DeviceTracksView.height(model)
        let extraGap = extraDevices > 0 ? TimelineMetrics.trackGap : 0
        let fixed = TimelineMetrics.rulerHeight + EventTrack.height(rows: rows) + suggest + extraDevices + extraGap + AudioTrack.height(model)
            + CoverTrack.height(model)
            + TimelineMetrics.tapStrip(model) + TimelineMetrics.trackGap * 3 + 24 // and room under the last lane
        let naturalMin = TimelineMetrics.headerHeight + fixed + TimelineMetrics.minVideo
        let naturalMax = TimelineMetrics.headerHeight + fixed + TimelineMetrics.maxVideo
        // Never more than its share of the column, nor less than the bar and a couple of rows.
        let floor = TimelineMetrics.gripHeight + TimelineMetrics.headerHeight + TimelineMetrics.rulerHeight + 2 * TimelineMetrics.eventRow + TimelineMetrics.trackGap * 2
        let cap = available > 0 ? max(floor, available * Self.maxShare) : .greatestFiniteMagnitude
        // Only show the drag grip when the timeline is tall enough to resize meaningfully.
        let showGrip = naturalMin > cap || naturalMin > floor + 130
        let gripH: CGFloat = showGrip ? TimelineMetrics.gripHeight : 0
        let chrome = gripH + TimelineMetrics.headerHeight
        let minHeight = naturalMin + gripH
        let maxHeight = naturalMax + gripH
        let hi = min(maxHeight, cap)
        let lo = showGrip ? min(floor + 60, hi) : hi
        let height = showGrip ? min(max(CGFloat(storedHeight), lo), hi) : hi
        // Shorter than every track needs: the video lane at its smallest and the tracks scroll.
        let overflows = height < minHeight - 0.5
        let videoHeight = overflows ? TimelineMetrics.minVideo : min(TimelineMetrics.maxVideo, max(TimelineMetrics.minVideo, height - chrome - fixed))
        let tracksHeight = fixed + videoHeight

        VStack(spacing: 0) {
            if showGrip {
                grip(min: lo, max: hi, current: height)
            }
            TimelineHeader(preview: preview)
                .frame(height: TimelineMetrics.headerHeight)
                .padding(.horizontal, TimelineMetrics.horizontalInset)
                .overlay(alignment: .bottom) { Divider() } // the bar ends here; the ruler starts below
            ScrollView(.vertical, showsIndicators: overflows) {
            HStack(alignment: .top, spacing: 0) {
            TrackLabels(preview: preview, videoHeight: videoHeight)
                .frame(width: TrackLabels.width)
            Rectangle()
                .fill(Color.primary.opacity(0.07))
                .frame(width: 1)
            GeometryReader { geo in
                let width = max(geo.size.width - TimelineMetrics.horizontalInset * 2, 10) * model.timelineZoom
                // The cards take room either side of the scene, at the same seconds-to-points.
                let lead = preview.introLead, tail = preview.outroTail
                let pps = width / CGFloat(max(0.001, max(preview.duration, 0.001) + lead + tail))
                let scale = TimelineScale(duration: preview.duration, width: pps * CGFloat(max(preview.duration, 0.001)),
                                          before: lead, after: tail)
                ScrollView(.horizontal, showsIndicators: model.timelineZoom > 1.01) {
                    TimelineContent(preview: preview, scale: scale, videoHeight: videoHeight)
                        .padding(.leading, TimelineMetrics.horizontalInset + scale.leadingPad)
                        .padding(.trailing, TimelineMetrics.horizontalInset + scale.trailingPad)
                        .background(EnclosingScrollView(box: scrollBox))
                }
                .scrollDisabled(model.timelineZoom <= 1.01)
                // Playing zoomed in: when the playhead nears the right edge (or is out of view), page on
                // so it sits a little in from the left, as Final Cut does.
                .onReceive(follow) { _ in
                    // What's in view, for an agent asking what the user is looking at.
                    if let sv = scrollBox.view {
                        let seen = sv.contentView.bounds, off = scale.leadingPad + TimelineMetrics.horizontalInset
                        model.timelineSeen = (scale.t(seen.minX - off), scale.t(seen.maxX - off))
                    }
                    guard preview.isPlaying, model.timelineZoom > 1.01, let sv = scrollBox.view else { return }
                    let x = scale.x(preview.time) + scale.leadingPad + TimelineMetrics.horizontalInset
                    let seen = sv.contentView.bounds
                    guard x > seen.maxX - seen.width * 0.08 || x < seen.minX else { return }
                    let maxOffset = max(0, width + TimelineMetrics.horizontalInset * 2 - geo.size.width)
                    let target = min(max(0, x - seen.width * 0.1), maxOffset)
                    NSAnimationContext.runAnimationGroup { c in
                        c.duration = 0.25
                        sv.contentView.animator().setBoundsOrigin(NSPoint(x: target, y: seen.origin.y))
                    }
                    sv.reflectScrolledClipView(sv.contentView)
                }
                // An agent taking the user to something (navigate): bring it into view, centred,
                // when it's out of view.
                .onChange(of: model.revealTime) { _, t in
                    guard let t else { return }
                    model.revealTime = nil
                    guard model.timelineZoom > 1.01, let sv = scrollBox.view else { return }
                    let x = scale.x(t) + scale.leadingPad + TimelineMetrics.horizontalInset
                    let seen = sv.contentView.bounds
                    guard x < seen.minX + seen.width * 0.05 || x > seen.maxX - seen.width * 0.05 else { return }
                    let maxOffset = max(0, width + TimelineMetrics.horizontalInset * 2 - geo.size.width)
                    NSAnimationContext.runAnimationGroup { c in
                        c.duration = 0.3
                        sv.contentView.animator().setBoundsOrigin(NSPoint(x: min(max(0, x - seen.width / 2), maxOffset), y: seen.origin.y))
                    }
                    sv.reflectScrolledClipView(sv.contentView)
                }
                // Zoom around the playhead, not the left edge. SwiftUI's scrollTo ignores its anchor
                // on macOS, so set the NSScrollView's offset directly, after the wider layout lands.
                .onChange(of: width) { _, w in
                    let target = scale.x(preview.time) + scale.leadingPad + TimelineMetrics.horizontalInset - geo.size.width / 2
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
            // Its own height: in a scroll view the lanes' GeometryReader is offered none.
            .frame(height: tracksHeight, alignment: .top)
            }
            .scrollDisabled(!overflows)
        }
        .frame(height: height)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
        // Just above the panel's left corner: clear of every track, the ruler and the canvas's toolbar.
        .overlay(alignment: .topLeading) {
            TimelineNoticeView().fixedSize().padding(.leading, TimelineMetrics.horizontalInset)
                .alignmentGuide(.top) { $0[.bottom] + 8 }
        }
        // Floating contextual selection actions above the trailing corner: selecting an item never
        // shifts or collapses the header tools below.
        .overlay(alignment: .topTrailing) {
            SelectionTools().fixedSize().padding(.trailing, TimelineMetrics.horizontalInset)
                .alignmentGuide(.top) { $0[.bottom] + 8 }
        }
        .onChange(of: model.timelineZoom) { _, z in pinchBase = z }
        .onAppear {
            guard wheelMonitor == nil else { return }
            wheelMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [scrollBox] e in
                guard e.modifierFlags.contains(.option), let sv = scrollBox.view, e.window === sv.window,
                      sv.bounds.contains(sv.convert(e.locationInWindow, from: nil)) else { return e }
                let dy = e.hasPreciseScrollingDeltas ? e.scrollingDeltaY : e.scrollingDeltaY * 8
                guard dy != 0 else { return nil }
                model.zoomTimeline(by: exp(dy * 0.01))
                return nil
            }
        }
        .onDisappear {
            if let wheelMonitor { NSEvent.removeMonitor(wheelMonitor) }
            wheelMonitor = nil
        }
    }

    private func grip(min lo: CGFloat, max hi: CGFloat, current: CGFloat) -> some View {
        ZStack {
            Color.clear
            Capsule().fill(.tertiary).frame(width: 36, height: 4)
        }
        .frame(height: TimelineMetrics.gripHeight)
        .contentShape(Rectangle())
        .hoverCursor(.resizeUpDown)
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

/// Names of the tracks, beside them and fixed while the timeline scrolls sideways. Every row is
/// named (a kind's further rows by its icon), and each kind has an eye to switch it off and a
/// lock, always there as Matte's track headers have them: faint until pointed at or in use.
struct TrackLabels: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    let videoHeight: CGFloat
    static let width: CGFloat = 140

    var body: some View {
        let events = EventTrack.events(model, preview: preview)
        let kinds = EventTrack.rowKinds(events)
        let laneTitles = EventTrack.laneTitles(events)
        VStack(alignment: .leading, spacing: 0) {
            AddTrackMenu()
                .frame(height: TimelineMetrics.rulerHeight, alignment: .leading)
                .padding(.bottom, TimelineMetrics.trackGap)
            if kinds.isEmpty {
                LaneLabel(text: "Overlays", symbol: "square.stack")
                    .frame(height: TimelineMetrics.eventRow)
            }
            ForEach(Array(kinds.enumerated()), id: \.offset) { r, kind in
                // The first row of a kind is named and carries its switches; further rows of the
                // same kind (bars that overlap) show its icon, so no row is unnamed.
                let first = r == 0 || kinds[r - 1] != kind
                Group {
                    if let title = laneTitles[r] {
                        // A selected custom move's lanes: named, a step in from their move.
                        LaneLabel(text: title, symbol: "diamond", dimmed: true).padding(.leading, 10)
                    } else {
                        LaneLabel(text: first ? kind.lane : nil, symbol: kind.symbol, lane: first ? TrackLane(kind) : nil, dimmed: model.isOff(TrackLane(kind)))
                    }
                }
                    .frame(height: TimelineMetrics.eventRow)
                    .padding(.bottom, r < kinds.count - 1 ? TimelineMetrics.eventGap : 0)
            }
            if EventTrack.suggestionsNeedRow(model, events) {
                LaneLabel(text: "Camera", symbol: EventKind.camera.symbol)
                    .frame(height: TimelineMetrics.eventRow)
                    .padding(.top, TimelineMetrics.eventGap)
            }
            Color.clear.frame(height: TimelineMetrics.trackGap)
            LaneLabel(text: model.hasMultipleDevices ? "Device 1" : "Video",
                      symbol: model.hasMultipleDevices ? "iphone.gen3" : "film",
                      lane: .video, hasRecordingAudio: preview.hasRecordingAudio)
                .frame(height: videoHeight)
            // The strip of tap markers under the video, named when there are any.
            Group {
                if model.editedTouches.tracks.isEmpty { Color.clear } else { LaneLabel(text: "Taps", symbol: "hand.tap", lane: .taps, dimmed: model.isOff(.taps)) }
            }
            .frame(height: TimelineMetrics.tapStrip(model))
            if CoverTrack.shown(model) {
                Color.clear.frame(height: TimelineMetrics.trackGap)
                LaneLabel(text: "Cover", symbol: CoverTrack.symbol, lane: .cover, dimmed: model.isOff(.cover),
                          highlighted: model.isSelected(.cover)) {
                    if !model.isLocked(.cover) { model.select(.cover) }
                }
                .frame(height: CoverTrack.rowHeight)
            }
            if !model.extraTracks.isEmpty {
                Color.clear.frame(height: TimelineMetrics.trackGap)
                ForEach(Array(model.deviceRows.enumerated()), id: \.element[0].row) { idx, clips in
                    let track = model.rowLeader(clips[0].id) ?? clips[0]
                    LaneLabel(text: model.trackTitle(track),
                              symbol: track.isFaceCam ? "person.crop.circle" : track.linked ? "link" : "iphone.gen3",
                              deviceTrack: track.id, dimmed: track.hidden,
                              highlighted: clips.contains { $0.id == model.selectedDeviceTrack }) {
                        model.select(.deviceTrack(clips[0].id))
                    }
                    .frame(height: DeviceTracksView.rowHeight)
                    .padding(.bottom, idx < model.deviceRows.count - 1 ? TimelineMetrics.eventGap : 0)
                }
            }
            Color.clear.frame(height: TimelineMetrics.trackGap)
            if AudioTrack.lanes(model).isEmpty {
                LaneLabel(text: "Audio", symbol: "waveform")
                    .frame(height: TimelineMetrics.audioHeight)
            }
            ForEach(AudioTrack.lanes(model), id: \.self) { lane in
                // "Sounds": "Sound Effects" doesn't fit beside the eye and the lock.
                LaneLabel(text: lane == .effects ? "Sounds" : lane.title, symbol: lane == .music ? "music.note" : lane == .voice ? "mic" : "speaker.wave.2",
                          lane: TrackLane(lane), dimmed: model.isOff(TrackLane(lane)))
                    .frame(height: TimelineMetrics.audioHeight)
                    .padding(.bottom, TimelineMetrics.eventGap)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 2)
        .padding(.leading, 10)
        .padding(.trailing, 6)
    }
}

/// One row's name, with its eye (off/on) and lock where the row has them.
struct LaneLabel: View {
    @Environment(AppModel.self) private var model
    /// Nil: a further row of a kind already named above, shown by its icon alone.
    let text: String?
    let symbol: String
    var lane: TrackLane?
    var deviceTrack: UUID?
    /// Primary video row with embedded sound: offers a quick mute switch beside its lock.
    var hasRecordingAudio = false
    /// The row is switched off: its name is dimmed, as its items are.
    var dimmed = false
    var highlighted = false
    /// Clicking the name (a device track's selects it).
    var action: (() -> Void)?
    @State private var hovering = false
    @State private var unmutedVolume: Float = 1
    /// A device track's name being typed (double-click or Rename… to start).
    @State private var renaming: String?
    @FocusState private var nameFocused: Bool

    var body: some View {
        HStack(spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(highlighted ? Color.accentColor : .secondary)
                    .frame(width: 16)
                    .opacity(text == nil ? 0.55 : 1)
                if let deviceTrack, renaming != nil {
                    TextField("Name", text: Binding(get: { renaming ?? "" }, set: { renaming = $0 }))
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .focused($nameFocused)
                        .onSubmit { finishRename(deviceTrack) }
                        .onExitCommand { renaming = nil }
                        .onChange(of: nameFocused) { if !nameFocused { finishRename(deviceTrack) } }
                        .onAppear { nameFocused = true }
                } else if let text {
                    Text(text).font(.system(size: 12)).foregroundStyle(highlighted ? .primary : .secondary).lineLimit(1)
                        .help(deviceTrack != nil ? "\(text) · double-click to rename" : text)
                }
            }
            .opacity(dimmed ? 0.45 : 1)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { if deviceTrack != nil { renaming = text ?? "" } }
            .onTapGesture { action?() }
            .contextMenu {
                if let deviceTrack {
                    Button("Rename…") { renaming = text ?? "" }
                    Button("Move Up") { model.moveDeviceTrack(deviceTrack, by: -1) }
                        .disabled(!model.canMoveDeviceTrack(deviceTrack, by: -1))
                    Button("Move Down") { model.moveDeviceTrack(deviceTrack, by: 1) }
                        .disabled(!model.canMoveDeviceTrack(deviceTrack, by: 1))
                    if model.extraTracks.first(where: { $0.id == deviceTrack })?.isFaceCam == false {
                        Button("Add Clip…") { model.chooseClip(after: deviceTrack) }
                    }
                    Divider()
                    Button("Delete Track", role: .destructive) { model.removeDeviceRow(deviceTrack) }
                }
            }
            Spacer(minLength: 2)
            HStack(spacing: 0) {
                if hasRecordingAudio { muteButton.opacity(hovering || isRecordingMuted ? 1 : 0.45) }
                if hasEye { eye.opacity(hovering || isOff ? 1 : 0.45) }
                if hasLock { lock.opacity(hovering || isLocked ? 1 : 0.45) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(text ?? "")
    }

    private var name: String { text ?? lane?.title ?? "this track" }

    private func finishRename(_ id: UUID) {
        guard let r = renaming else { return }
        renaming = nil
        model.renameDeviceTrack(id, to: r)
    }

    private var hasEye: Bool { deviceTrack != nil || (lane?.canSwitchOff ?? false) }
    private var hasLock: Bool { deviceTrack != nil || lane != nil }

    private var isOff: Bool {
        if let deviceTrack { return model.extraTracks.first { $0.id == deviceTrack }?.hidden ?? false }
        return lane.map { model.isOff($0) } ?? false
    }

    private var isLocked: Bool {
        if let deviceTrack { return model.isLocked(deviceTrack: deviceTrack) }
        return lane.map { model.isLocked($0) } ?? false
    }

    private var isRecordingMuted: Bool { model.audio.recordingVolume < 0.01 }

    private var muteButton: some View {
        Button {
            model.checkpoint()
            if isRecordingMuted {
                model.audio.recordingVolume = max(0.2, unmutedVolume)
            } else {
                unmutedVolume = model.audio.recordingVolume
                model.audio.recordingVolume = 0
            }
        } label: {
            Image(systemName: isRecordingMuted ? "speaker.slash.fill" : "speaker.wave.2")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(isRecordingMuted ? Color.accentColor : .secondary)
                .frame(width: 16, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(isRecordingMuted ? "Unmute the recording's sound" : "Mute the recording's sound")
        .accessibilityLabel(isRecordingMuted ? "Unmute recording audio" : "Mute recording audio")
    }

    private var eye: some View {
        Button {
            if let deviceTrack { model.toggleDeviceTrackHidden(deviceTrack) } else if let lane { model.setOff(lane, !isOff) }
        } label: {
            Image(systemName: isOff ? "eye.slash" : "eye")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(isOff ? Color.accentColor : .secondary)
                .frame(width: 16, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(isOff ? "Turn \(name) back on" : "Turn \(name) off: left out of the preview and the export")
        .accessibilityLabel(isOff ? "Turn on \(text ?? "track")" : "Turn off \(text ?? "track")")
    }

    private var lock: some View {
        Button {
            if let deviceTrack { model.setLocked(deviceTrack: deviceTrack, !isLocked) } else if let lane { model.setLocked(lane, !isLocked) }
        } label: {
            Image(systemName: isLocked ? "lock.fill" : "lock.open")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(isLocked ? Color.accentColor : .secondary)
                .frame(width: 16, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(isLocked ? "Unlock \(name)" : "Lock \(name): nothing in it can be selected, moved or changed, on the timeline or the canvas")
        .accessibilityLabel(isLocked ? "Unlock \(text ?? "track")" : "Lock \(text ?? "track")")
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
        let extraDevices = DeviceTracksView.height(model)
        let extraGap = extraDevices > 0 ? gap : 0
        let videoTop = TimelineMetrics.rulerHeight + gap + EventTrack.height(rows: rows) + suggest + gap
        let total = videoTop + videoHeight + TimelineMetrics.tapStrip(model) + CoverTrack.height(model) + extraGap + extraDevices + gap + AudioTrack.height(model)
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
                if CoverTrack.shown(model) {
                    CoverTrack(preview: preview, scale: scale)
                }
                if !model.extraTracks.isEmpty {
                    DeviceTracksView(preview: preview, scale: scale)
                }
                AudioTrack(preview: preview, scale: scale)
            }
            // The intro and outro, left and right of the scene, level with the video.
            CardTiles(preview: preview, scale: scale, height: videoHeight)
                .offset(y: videoTop)
            // Outside In and Out every lane is shaded, so what the export leaves out reads across
            // the whole timeline, not only on the video. Brackets on the ruler set them.
            TrimShade(preview: preview, scale: scale, height: total)
            RulerTrimMarks(preview: preview, scale: scale)
            if !model.notes.notes.isEmpty { NotePins(preview: preview, scale: scale) }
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

/// The add tools and clip tools on the left, transport in the middle, zoom on the right, laid
/// flat on the panel as Matte's are. No glass here: nothing scrolls under this row, so glass
/// would only read as grey pills, and the window's toolbar above is glass already. (Glass is
/// for controls that float over content, like the canvas's.)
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
                tools(labels: 1)
                tools(labels: 0)
            }
            Transport(preview: preview)
                .frame(height: 34)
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
            .frame(height: 34)
    }

    /// 1: the two add menus named, the tools as icons (as Matte's are, each with its tooltip).
    /// 0: icons alone.
    private func tools(labels: Int) -> some View {
        HStack(spacing: 6) {
            AddTools(labels: labels)
            Divider().frame(height: 16)
            ClipTools(labels: 0)
        }
        .frame(height: 34)
    }
}

/// The timeline header's row: the first view at the leading edge, the third at the trailing edge,
/// the second centred between them where there's room. When space tightens, secondary trailing
/// labels compact before primary leading menus ("Overlays", "Animations") drop their names.
struct HeaderLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        return CGSize(width: proposal.width ?? sizes.reduce(0) { $0 + $1.width }, height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let (leading, middle, trailing) = (subviews[0], subviews[1], subviews[2])
        let mid = middle.sizeThatFits(.unspecified)
        let gap: CGFloat = 12
        let room = max(0, bounds.width - mid.width - gap * 2)
        let leadingFull = leading.sizeThatFits(.unspecified).width
        let trailingFull = trailing.sizeThatFits(.unspecified).width

        let leadingOffer: CGFloat
        let trailingOffer: CGFloat
        if leadingFull + trailingFull <= room {
            leadingOffer = leadingFull + 0.5
            trailingOffer = trailingFull + 0.5
        } else {
            // Try keeping primary leading labels ("Overlays", "Animations") while compacting trailing.
            let trailingBudget = max(0, room - leadingFull)
            let trailingFit = trailing.sizeThatFits(ProposedViewSize(width: trailingBudget, height: bounds.height)).width
            if leadingFull + trailingFit <= room + 0.5 {
                leadingOffer = leadingFull + 0.5
                trailingOffer = max(trailingBudget, trailingFit + 0.5)
            } else {
                // Window is genuinely narrow: let leading drop to icons, then fit trailing into the rest.
                let leadingMin = leading.sizeThatFits(ProposedViewSize(width: max(0, room - trailingFit), height: bounds.height)).width
                leadingOffer = leadingMin + 0.5
                let rem = max(0, room - leadingMin)
                let t = trailing.sizeThatFits(ProposedViewSize(width: rem, height: bounds.height)).width
                trailingOffer = max(rem, t + 0.5)
            }
        }

        let leadingWidth = leading.sizeThatFits(ProposedViewSize(width: leadingOffer, height: bounds.height)).width
        let trailingWidth = trailing.sizeThatFits(ProposedViewSize(width: trailingOffer, height: bounds.height)).width
        leading.place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading,
                      proposal: ProposedViewSize(width: leadingOffer, height: bounds.height))
        trailing.place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing,
                       proposal: ProposedViewSize(width: trailingOffer, height: bounds.height))
        // Centred in the header, moved aside only as far as a neighbour needs.
        let lowest = bounds.minX + leadingWidth + gap, highest = max(lowest, bounds.maxX - trailingWidth - gap - mid.width)
        middle.place(at: CGPoint(x: min(max(bounds.midX - mid.width / 2, lowest), highest), y: bounds.midY), anchor: .leading,
                     proposal: ProposedViewSize(mid))
    }
}

/// Icon-only tools, one style: mode, split, speed, plus secondary clip actions grouped under a menu.
struct ClipTools: View {
    @Environment(AppModel.self) private var model
    var labels = 0
    @State private var showingPauses = false
    @AppStorage("pauseKeep") private var pauseKeep = 0.6

    var body: some View {
        HStack(spacing: 2) {
            if !model.preview.isStill { ToolModes() }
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
                        ToolIcon(symbol: "gauge.with.dots.needle.67percent", title: labels > 0 ? "Speed" : nil, name: "Speed")
                    }
                    .menuStyle(.button)
                    .buttonStyle(.borderless)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Speed of the selected clip")
                    .accessibilityLabel("Speed")

                    if labels > 0 {
                        Menu {
                            ForEach([1.0, 2.0, 3.0, 5.0], id: \.self) { s in
                                Button(String(format: "Hold %g s", s)) { model.freezeAtPlayhead(seconds: s) }
                            }
                        } label: {
                            ToolIcon(symbol: "snowflake", title: "Freeze", name: "Freeze frame")
                        }
                        .menuStyle(.button)
                        .buttonStyle(.borderless)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help("Hold the frame at the playhead (⇧⌘F)")
                        .accessibilityLabel("Freeze frame")
                        ToolButton(symbol: "rectangle.badge.minus", title: labels > 1 ? "Delete Clip" : nil, help: "Delete the video clip at the playhead (⌘⌫)") { model.deleteClipAtPlayhead() }
                            .disabled(!model.canDeleteClip)
                        TrimPausesButton()
                            .labelStyle(.titleAndIcon)
                            .buttonStyle(.borderless)
                            .font(.system(size: 12))
                            .padding(.horizontal, 5)
                            .frame(height: 26)
                    } else {
                        // Compact mode keeps secondary clip operations tucked in one menu so the
                        // header stays readable for non-editors and leaves room for Overlays/Animations labels.
                        Menu {
                            Menu("Freeze Frame") {
                                ForEach([1.0, 2.0, 3.0, 5.0], id: \.self) { s in
                                    Button(String(format: "Hold %g s", s)) { model.freezeAtPlayhead(seconds: s) }
                                }
                            }
                            Button("Trim Pauses…") {
                                showingPauses = true
                                if model.pauses == nil { model.findPauses() }
                            }
                            Divider()
                            Button("Delete Clip at Playhead", role: .destructive) { model.deleteClipAtPlayhead() }
                                .disabled(!model.canDeleteClip)
                        } label: {
                            ToolIcon(symbol: "ellipsis.circle", title: nil, name: "More Clip Actions")
                        }
                        .menuStyle(.button)
                        .buttonStyle(.borderless)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help("Freeze frame (⇧⌘F), trim pauses, or delete clip (⌘⌫)")
                        .accessibilityLabel("More clip actions")
                        .popover(isPresented: $showingPauses, arrowEdge: .bottom) {
                            PausePopover(keep: $pauseKeep) { showingPauses = false }
                                .environment(model)
                        }
                        .onChange(of: showingPauses) { _, open in model.pausePreviewKeep = open ? pauseKeep : nil }
                        .onChange(of: pauseKeep) { _, k in if showingPauses { model.pausePreviewKeep = k } }
                    }
                }
                .disabled(!model.canEdit)
            }
        }
        .foregroundStyle(.primary)
    }
}

// What can be added at the playhead, in two short menus by kind, as Matte splits its Overlays
// and Animations. Media (clips, device tracks, audio) comes in through Import; captions tools sit
// in the Captions inspector; layout and linking in the Devices section; paste is ⌘V.
// The same items fill the menu bar's Insert menu (see DemoAnimatorApp), so the two can't differ.

/// Things drawn over the video: titles, captions, blurs, taps; and the cards before and after it.
struct OverlayItems: View {
    let model: AppModel
    var body: some View {
        Button("Title") { model.switchMode(to: .edit); model.addTitle() }
        Button("Picture…") { model.switchMode(to: .edit); model.addPicture() }
        Button("Caption") { model.addCaptionCue() }
        Button("Blur Area") { model.switchMode(to: .edit); model.drawCensor() }
        if Hands.holds(model.style), !model.preview.isStill, model.sourceDuration >= HandClip.shortest {
            Button("Hand") { model.addHandAtPlayhead() }
        }
        Button("Tap") { guard !model.refuseLocked(.taps) else { return }; model.inspectClip(); model.addingTaps = true }
        Button("Face Cam…") { model.chooseFaceCam() }
        Divider()
        ForEach(CardKind.allCases, id: \.self) { kind in
            Button(model.cards.isOn(kind) ? "Edit \(kind.title)" : kind.title) { model.insertCard(kind) }
        }
    }
}

/// How the camera and the device move: zooms, camera and device moves, mid-clip turns.
struct AnimationItems: View {
    let model: AppModel
    var body: some View {
        Button("Zoom Here") { model.switchMode(to: .edit); model.addShot(.zoomToArea) }
        Menu("Camera Move") {
            ForEach(CameraMoveKind.choices.filter { $0.kind != .zoomToArea }, id: \.name) { c in
                Button(c.name) { model.switchMode(to: .edit); model.addShot(c.kind) }
            }
        }
        Button("Device Move") { model.switchMode(to: .edit); model.addDeviceMove() }
        Button("Rotation Marker") { model.addRotationMarker() }
        Button("Duo Fold Keyframe") { model.addFoldMarker() }
    }
}

/// A toolbar menu of one kind of thing to add: its icon (and name, where there's room) with the
/// system's menu chevron, since it opens a menu rather than acting. (A menu button's label keeps
/// one image and its text, so the chevron can't be drawn into the label.)
struct AddKindMenu<Items: View>: View {
    @Environment(AppModel.self) private var model
    let title: String
    let symbol: String
    let help: String
    var named = true
    @ViewBuilder let items: () -> Items

    var body: some View {
        Menu {
            items()
        } label: {
            ToolIcon(symbol: symbol, title: named ? title : nil, name: title)
        }
        .menuStyle(.button)
        .buttonStyle(.borderless)
        .menuIndicator(.visible)
        .fixedSize()
        .disabled(model.input == nil)
        .help(help)
        .accessibilityLabel(title)
    }
}

/// The timeline's add tools: Overlays, Animations, and Director (one move for the whole video).
struct AddTools: View {
    @Environment(AppModel.self) private var model
    /// 1: the two menus named (the way in to adding anything), Director an icon. 0: icons alone.
    var labels = 2

    var body: some View {
        HStack(spacing: 2) {
            AddKindMenu(title: "Overlays", symbol: "rectangle.on.rectangle",
                        help: "Add an overlay at the playhead: a title, caption, blur or tap", named: labels > 0) {
                OverlayItems(model: model)
            }
            AddKindMenu(title: "Animations", symbol: "video",
                        help: "Add an animation at the playhead: a zoom, camera or device move, or a rotation", named: labels > 0) {
                AnimationItems(model: model)
            }
            ToolButton(symbol: "camera.viewfinder", title: nil,
                       help: "Director: one flowing camera move that visits each tap (or the top, middle and bottom of the screen). Replaces the camera moves") {
                model.switchMode(to: .edit); model.directCamera()
            }
            .disabled(model.input == nil)
        }
        .foregroundStyle(.primary)
    }
}

/// Floating contextual pill for timeline selection actions (copy, duplicate, delete, clear).
/// Floats above the trailing edge of the timeline so selecting an item never shifts header controls.
struct SelectionTools: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if model.hasTimelineSelection {
                let n = model.allSelected.count
                HStack(spacing: 2) {
                    if n > 1 {
                        Text("\(n) selected")
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .padding(.leading, 6)
                            .padding(.trailing, 2)
                    }
                    actionButton("doc.on.doc", help: "Copy (⌘C); ⌘V pastes at the playhead") { model.copyTimelineSelection() }
                    actionButton("plus.square.on.square", help: "Duplicate (⌘D)") { model.duplicateTimelineSelection() }
                    actionButton("trash", help: "Delete the selected items (⌫)", destructive: true) { model.deleteAllSelected() }
                    Divider().frame(height: 12).padding(.horizontal, 2)
                    actionButton("xmark", help: "Deselect (Esc)", size: 10) { model.select(nil) }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .floatingGlass(in: Capsule(), interactive: true)
                .materialEdge(Capsule())
                .environment(\.colorScheme, .dark)
                .transition(reduceMotion ? .opacity : .scale(scale: 0.96, anchor: .bottomTrailing).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: model.hasTimelineSelection)
    }

    private func actionButton(_ symbol: String, help: String, size: CGFloat = 12, destructive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(destructive ? Color.red.opacity(0.9) : Color.primary)
                .frame(width: 24, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(TactilePressStyle())
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Subtle physical scale feedback on press for timeline buttons.
struct TactilePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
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
    /// What VoiceOver calls it. A menu's own label gives way to its icon's symbol name once the
    /// toolbar is rebuilt (the speed menu was read as "Gauge With Dots And Needle At 67 Percent").
    var name: String?
    var body: some View {
        let icon = HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 14))
            if let title { Text(title).font(.system(size: 12)) }
        }
        .padding(.horizontal, title == nil ? 0 : 5)
        .frame(minWidth: 30)
        .frame(height: 26)
        .contentShape(Rectangle())
        if let name {
            icon.accessibilityElement(children: .ignore).accessibilityLabel(name)
        } else {
            icon
        }
    }
}

struct ToolButton: View {
    let symbol: String
    var title: String?
    let help: String
    let action: () -> Void
    var body: some View {
        Button(action: action) { ToolIcon(symbol: symbol, title: title) }
            .buttonStyle(TactilePressStyle())
            .help(help)
            .accessibilityLabel(help)
    }
}

/// Back to start, a frame back, play, a frame on, the time, and the preview's speed.
struct Transport: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    let preview: PreviewController
    @State private var hoveringPlay = false
    @State private var hoveringNote = false

    var body: some View {
        HStack(spacing: 8) {
            Button { preview.seek(to: preview.playStart) } label: {
                Image(systemName: "backward.end.fill").font(.system(size: 12))
                    .frame(width: 26, height: 26).contentShape(Rectangle())
            }
            .buttonStyle(TactilePressStyle())
            .help("Back to the start")
            .accessibilityLabel("Back to start")
            Button { model.step(frames: -1) } label: {
                Image(systemName: "backward.frame.fill").font(.system(size: 12))
                    .frame(width: 24, height: 26).contentShape(Rectangle())
            }
            .buttonStyle(TactilePressStyle())
            .help("Previous frame (←, ⇧← a second)")
            .accessibilityLabel("Previous frame")
            Button { preview.togglePlay() } label: {
                Image(systemName: preview.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(.primary.opacity(hoveringPlay ? 0.16 : 0.1)))
                    .contentShape(Circle())
            }
            .buttonStyle(TactilePressStyle())
            .onHover { hoveringPlay = $0 }
            .help(preview.isPlaying ? "Pause (Space)" : "Play (Space)")
            .accessibilityLabel(preview.isPlaying ? "Pause" : "Play")
            .contextMenu { SpeedChoices(preview: preview) }
            Button { model.step(frames: 1) } label: {
                Image(systemName: "forward.frame.fill").font(.system(size: 12))
                    .frame(width: 24, height: 26).contentShape(Rectangle())
            }
            .buttonStyle(TactilePressStyle())
            .help("Next frame (→, ⇧→ a second)")
            .accessibilityLabel("Next frame")
            // In a recessed field, as an editor's timecode is: adaptive to both light and dark.
            TimeReadout(preview: preview)
                .padding(.horizontal, 8)
                .frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(colorScheme == .dark ? Color.black.opacity(0.28) : Color.primary.opacity(0.06)))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
            Menu { SpeedChoices(preview: preview) } label: {
                Text(SpeedChoices.label(preview.playbackRate))
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(preview.playbackRate == 1 ? Color.secondary : Color.accentColor)
                    .accessibilityLabel("Preview speed")
                    .accessibilityValue(SpeedChoices.label(preview.playbackRate))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Preview speed (exports always play at normal speed)")
            .accessibilityLabel("Preview speed")
            // Say what should change, here: calm neutral pill at rest; glows softly while working.
            if let working = model.notes.notes.first(where: { $0.state == .working }) {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text(working.status + "…").font(.system(size: 11, weight: .medium)).lineLimit(1)
                        .frame(maxWidth: 190)
                        .contentTransition(.opacity)
                    Button { model.notes.stop(model: model) } label: {
                        Image(systemName: "stop.fill").font(.system(size: 9))
                            .frame(width: 18, height: 18).contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .help("Stop this note")
                    .accessibilityLabel("Stop")
                }
                .padding(.leading, 9).padding(.trailing, 4)
                .frame(height: 26)
                .background(Capsule().fill(Color.accentColor.opacity(0.22)))
                .overlay(Capsule().strokeBorder(Color.accentColor.opacity(0.35), lineWidth: 1))
                .help("“\(working.text)”")
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Note in progress")
            } else {
                Button { model.openNote() } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "text.bubble.fill").font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                        Text("Note").font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 26)
                    .background(Capsule().fill(Color.primary.opacity(hoveringNote ? 0.13 : 0.08)))
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.1), lineWidth: 1))
                    .contentShape(Capsule())
                }
                .buttonStyle(TactilePressStyle())
                .onHover { hoveringNote = $0 }
                .disabled(model.input == nil)
                .help("Tell Bezelcut what to change here (⇧⌘K)")
                .accessibilityLabel("Give a note")
            }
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
            ModeToggle(on: model.snapping, symbol: "arrow.right.and.line.vertical.and.arrow.left",
                       name: "Snapping", help: "Snapping: drags snap to the playhead, cuts, taps and beats (N)") { model.toggleSnapping() }
            ModeToggle(on: model.effectsFollowClips, symbol: "link",
                       name: "Effects Follow Clips", help: "Effects follow clips: titles, moves, captions and sounds keep to their footage when clips are cut, moved or sped up") {
                model.effectsFollowClips.toggle()
            }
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
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.16), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.3), radius: 1, y: 0.5)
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
            let time = formatTime(preview.displayTime(preview.time))
            content.accessibilityValue(prefix.map { "\($0), \(time)" } ?? "\(time) of \(formatTime(preview.displayLength))")
        }
    }
}

/// The preview's speeds, for the Play button's right-click and the speed menu.
struct SpeedChoices: View {
    let preview: PreviewController
    static let rates: [Float] = [0.25, 0.5, 1, 1.5, 2]
    static func label(_ r: Float) -> String { r == 1 ? "1×" : String(format: "%g×", r) }

    var body: some View {
        ForEach(Self.rates, id: \.self) { r in
            Toggle(Self.label(r), isOn: Binding(get: { preview.playbackRate == r }, set: { if $0 { preview.playbackRate = r } }))
        }
    }
}

/// Select (V), Blade (B) and Slip (Y): what a click or drag on a video clip does.
struct ToolModes: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 0) {
            mode(.select, "cursorarrow", "Select (V): click to select, drag to move clips")
            mode(.blade, "scissors.badge.ellipsis", "Blade (B): click a clip to cut it there")
            mode(.slip, "arrow.left.and.right.square", "Slip (Y): drag a clip to slide its footage under it")
            mode(.position, "arrow.left.and.right", "Position (P): drag a clip in time, leaving a gap; ⇧ moves the clips after it too")
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.06)))
        .padding(.trailing, 6)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Timeline tool")
    }

    private func mode(_ t: AppModel.TimelineTool, _ symbol: String, _ help: String) -> some View {
        let on = model.timelineTool == t
        // Default Select uses a calm elevated surface; special editing tools (Blade, Slip, Position)
        // light up in the accent colour so an active mode never goes unnoticed.
        let special = on && t != .select
        return Button { model.timelineTool = t } label: {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: on ? .semibold : .regular))
                .foregroundStyle(special ? Color.white : on ? Color.primary : Color.secondary)
                .frame(width: 26, height: 22)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(special ? Color.accentColor : on ? Color.primary.opacity(0.14) : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(TactilePressStyle())
        .help(help)
        .accessibilityLabel(String(help.prefix { $0 != ":" }))
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// An on/off switch in the timeline's bar: calm surface fill when on, muted when off.
struct ModeToggle: View {
    let on: Bool
    let symbol: String
    let name: String
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: on ? .medium : .regular))
                .foregroundStyle(on ? Color.primary : Color.secondary.opacity(hovering ? 0.9 : 0.55))
                .frame(width: 24, height: 24)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.primary.opacity(on ? 0.11 : hovering ? 0.06 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(TactilePressStyle())
        .onHover { hovering = $0 }
        .help(help + (on ? " · On" : " · Off"))
        .accessibilityLabel(name)
        .accessibilityValue(on ? "On" : "Off")
    }
}

/// "+ Track" over the track names: what can be added as a track of its own.
struct AddTrackMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Menu {
            Button("Device Track…") { model.chooseDeviceTrack() }
            Button("Face Cam…") { model.chooseFaceCam() }
            Divider()
            Button("Title at Playhead") { model.addTitle() }
            Button("Music…") { model.chooseMusic() }
        } label: {
            Label("Track", systemImage: "plus")
                .font(.system(size: 12, weight: .medium))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(model.input == nil)
        .help("Add a track: another device, a face cam, a title or music")
        .accessibilityLabel("Add Track")
    }
}
