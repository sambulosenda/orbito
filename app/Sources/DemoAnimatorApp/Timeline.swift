import AnimatorKit
import SwiftUI

/// The bottom panel: transport and clip actions on top, then the video lane and one lane each
/// for text, camera moves, taps, audio and blurs. Bars drag, resize and snap.
struct TimelinePanel: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    @State private var zoom: CGFloat = 1
    @State private var pinchBase: CGFloat = 1
    @AppStorage("timelineExpanded") private var expanded = true

    static let labelWidth: CGFloat = 76
    static let videoHeight: CGFloat = 44
    static let laneHeight: CGFloat = 20

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
            Divider()
            HStack(alignment: .top, spacing: 0) {
                laneLabels
                    .frame(width: Self.labelWidth)
                GeometryReader { geo in
                    ScrollView(.horizontal, showsIndicators: zoom > 1.01) {
                        TimelineLanes(preview: preview, width: max(geo.size.width - 16, 10) * zoom, expanded: expanded)
                            .padding(.horizontal, 8)
                    }
                    .scrollDisabled(zoom <= 1.01)
                }
                .gesture(MagnifyGesture()
                    .onChanged { v in zoom = min(12, max(1, pinchBase * v.magnification)) }
                    .onEnded { _ in pinchBase = zoom })
            }
            .frame(height: lanesHeight + 14)
            .padding(.vertical, 6)
        }
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    private var lanesHeight: CGFloat {
        Self.videoHeight + (expanded ? CGFloat(Lane.allCases.count) * (Self.laneHeight + 4) : 0)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 12) {
            Button {
                preview.togglePlay()
            } label: {
                Image(systemName: preview.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.borderless)
            .help(preview.isPlaying ? "Pause (Space)" : "Play (Space)")
            .accessibilityLabel(preview.isPlaying ? "Pause" : "Play")

            TimeReadout(preview: preview)

            Divider().frame(height: 18)
            ClipActions()
            AddClipMenu()
            Spacer(minLength: 8)

            HStack(spacing: 4) {
                Image(systemName: "arrow.left.and.right").foregroundStyle(.secondary).accessibilityHidden(true)
                Text(formatTime(preview.trimEnd - preview.trimStart)).font(.system(size: 12).monospacedDigit())
            }
            .help("Length after trimming. Drag the yellow handles, or press I and O at the playhead.")

            Divider().frame(height: 18)
            HStack(spacing: 2) {
                Button { setZoom(zoom / 1.5) } label: { Image(systemName: "minus.magnifyingglass") }
                    .disabled(zoom <= 1.01)
                    .help("Zoom out")
                    .accessibilityLabel("Zoom timeline out")
                Button { setZoom(zoom * 1.5) } label: { Image(systemName: "plus.magnifyingglass") }
                    .disabled(zoom >= 12)
                    .help("Zoom in (or pinch)")
                    .accessibilityLabel("Zoom timeline in")
                Button { expanded.toggle() } label: {
                    Image(systemName: expanded ? "rectangle.compress.vertical" : "rectangle.expand.vertical")
                }
                .help(expanded ? "Hide lanes" : "Show lanes for text, camera, taps, audio and blurs")
                .accessibilityLabel(expanded ? "Hide timeline lanes" : "Show timeline lanes")
            }
            .buttonStyle(.borderless)
        }
    }

    private func setZoom(_ z: CGFloat) {
        zoom = min(12, max(1, z))
        pinchBase = zoom
    }

    private var laneLabels: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Video", systemImage: "film")
                .frame(height: Self.videoHeight, alignment: .center)
            if expanded {
                ForEach(Lane.allCases) { lane in
                    Label(lane.title, systemImage: lane.symbol)
                        .frame(height: Self.laneHeight)
                }
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .labelStyle(.titleAndIcon)
        .padding(.leading, 12)
        .padding(.top, 7)
    }
}

enum Lane: String, CaseIterable, Identifiable {
    case text, camera, taps, audio, privacy
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .text: return "textformat"
        case .camera: return "video"
        case .taps: return "hand.tap"
        case .audio: return "speaker.wave.2"
        case .privacy: return "eye.slash"
        }
    }
    var color: Color {
        switch self {
        case .text: return .blue
        case .camera: return .purple
        case .taps: return .orange
        case .audio: return .green
        case .privacy: return .gray
        }
    }
}

/// Split, speed, freeze and delete, applied to the selected clip (or the one under the playhead).
struct ClipActions: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 10) {
            Button { model.splitAtPlayhead() } label: { Label("Split", systemImage: "scissors") }
                .help("Split at the playhead (⌘B)")
            Menu {
                ForEach([0.25, 0.5, 1, 1.5, 2, 4], id: \.self) { x in
                    Button {
                        model.setClipSpeed(x)
                    } label: {
                        if model.speedAtPlayhead == x {
                            Label(String(format: "%g×", x), systemImage: "checkmark")
                        } else {
                            Text(String(format: "%g×", x))
                        }
                    }
                }
            } label: {
                Label("Speed", systemImage: "gauge.with.dots.needle.67percent")
            }
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Speed of the selected clip")
            Menu {
                ForEach([1.0, 2.0, 3.0, 5.0], id: \.self) { s in
                    Button(String(format: "Hold %g s", s)) { model.freezeAtPlayhead(seconds: s) }
                }
            } label: {
                Label("Freeze", systemImage: "snowflake")
            }
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Hold the frame at the playhead")
            Button { model.deleteClipAtPlayhead() } label: { Label("Delete", systemImage: "trash") }
                .disabled(!model.canDeleteClip)
                .help("Delete the selected clip (⌘⌫)")
            TrimPausesButton()
        }
        .labelStyle(.titleAndIcon)
        .buttonStyle(.borderless)
        .foregroundStyle(.primary)
        .font(.system(size: 12))
        .disabled(!model.canEdit)
    }
}

// The playhead time changes every frame while playing. Only these small views read it,
// so a frame tick redraws them and not the panels around them.

struct TimeReadout: View {
    let preview: PreviewController

    var body: some View {
        Text("\(formatTime(preview.time)) / \(formatTime(preview.duration))")
            .font(.system(size: 12, weight: .medium).monospacedDigit())
            .accessibilityLabel("Time \(formatTime(preview.time)) of \(formatTime(preview.duration))")
    }
}

struct Playhead: View {
    let preview: PreviewController
    let x: (Double) -> CGFloat

    var body: some View {
        Capsule().fill(.white)
            .frame(width: 2)
            .shadow(color: .black.opacity(0.6), radius: 1)
            .offset(x: x(preview.time) - 1)
            .allowsHitTesting(false)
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

/// Everything that sits on the time axis. `width` is the full (zoomed) width in points.
struct TimelineLanes: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    let width: CGFloat
    let expanded: Bool

    private var duration: Double { max(preview.duration, 0.001) }
    private func x(_ t: Double) -> CGFloat { CGFloat(t / duration) * width }
    private func t(_ x: CGFloat) -> Double { Double(min(max(x, 0), width) / max(width, 1)) * duration }

    /// Times a dragged edge snaps to: playhead, cuts, taps, trim and every other bar's edges.
    private func snapTargets(excluding id: UUID?) -> [Double] {
        var out = [0, duration, preview.time, preview.trimStart, preview.trimEnd]
        out += model.clipSegments.map(\.start)
        out += model.tapTimes
        for title in model.titles where title.id != id {
            out += [preview.trimStart + title.start, preview.trimStart + title.start + title.duration]
        }
        for shot in model.shots where shot.id != id {
            out += [preview.trimStart + shot.start, preview.trimStart + shot.start + shot.duration]
        }
        return out
    }

    private func snap(_ v: Double, excluding id: UUID?) -> Double {
        let threshold = Double(6 / max(width, 1)) * duration
        let best = snapTargets(excluding: id).min { abs($0 - v) < abs($1 - v) }
        if let best, abs(best - v) < threshold { return best }
        return v
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 4) {
                VideoLane(preview: preview, width: width, x: x, t: t)
                    .frame(height: TimelinePanel.videoHeight)
                if expanded {
                    textLane
                    cameraLane
                    tapsLane
                    audioLane
                    privacyLane
                }
            }
            // Playhead across every lane.
            Playhead(preview: preview, x: x)
        }
        .frame(width: width, alignment: .leading)
        .padding(.top, 7)
    }

    private func laneBackground(_ lane: Lane) -> some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(Color.primary.opacity(0.05))
            .frame(width: width, height: TimelinePanel.laneHeight)
    }

    private var textLane: some View {
        ZStack(alignment: .leading) {
            laneBackground(.text)
            ForEach(Bindable(model).titles) { $title in
                LaneBar(start: preview.trimStart + title.start, end: preview.trimStart + title.start + title.duration,
                        label: title.text.split(separator: "\n").first.map(String.init) ?? "", color: Lane.text.color,
                        selected: model.selectedTitle == title.id, x: x, t: t,
                        snap: { snap($0, excluding: title.id) },
                        onChange: { s, e in
                            title.start = max(0, s - preview.trimStart)
                            title.duration = max(0.3, e - s)
                        },
                        onSelect: {
                            model.selectedTitle = title.id
                            model.inspectorTab = .overlays
                        })
                    .contextMenu {
                        Button("Copy Style") { model.selectedTitle = title.id; model.copyStyle() }
                        Button("Paste Style") { model.selectedTitle = title.id; model.pasteStyle() }
                        Button("Paste Style to All Titles") { model.pasteStyle(toAllTitles: true) }
                        Divider()
                        Button("Delete Title", role: .destructive) { model.removeTitle(title.id) }
                    }
            }
        }
        .frame(width: width, height: TimelinePanel.laneHeight, alignment: .leading)
        .clipped()
    }

    private var cameraLane: some View {
        ZStack(alignment: .leading) {
            laneBackground(.camera)
            ForEach(Bindable(model).shots) { $shot in
                LaneBar(start: preview.trimStart + shot.start, end: preview.trimStart + shot.start + shot.duration,
                        label: shot.kind.title, color: Lane.camera.color,
                        selected: model.selectedShot == shot.id, x: x, t: t,
                        snap: { snap($0, excluding: shot.id) },
                        onChange: { s, e in
                            shot.start = max(0, s - preview.trimStart)
                            shot.duration = max(0.8, e - s)
                        },
                        onSelect: {
                            model.selectedShot = shot.id
                            model.inspectorTab = .motion
                        },
                        marks: shot.kind == .keyframes ? shot.keys.map(\.at) : [])
                    .contextMenu {
                        if shot.canEditAsKeyframes {
                            Button("Edit as Keyframes") { model.editAsKeyframes(shot.id) }
                        }
                        Button("Delete Camera Move", role: .destructive) { model.removeShot(shot.id) }
                    }
            }
        }
        .frame(width: width, height: TimelinePanel.laneHeight, alignment: .leading)
        .clipped()
    }

    private var tapsLane: some View {
        ZStack(alignment: .leading) {
            laneBackground(.taps)
            ForEach(Array(model.editedTouches.tracks.enumerated()), id: \.offset) { _, track in
                let a = x(track.begin), b = x(track.end)
                Capsule()
                    .fill(Lane.taps.color)
                    .frame(width: max(8, b - a), height: 8)
                    .offset(x: a - 4)
                    .onTapGesture { jump(to: track) }
                    .help(track.isDrag ? "Drag at \(formatTime(track.begin))" : "Tap at \(formatTime(track.begin))")
                    .accessibilityElement()
                    .accessibilityLabel(track.isDrag ? "Drag at \(formatTime(track.begin))" : "Tap at \(formatTime(track.begin))")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint("Jumps to it and opens the tap settings")
                    .accessibilityAction { jump(to: track) }
            }
        }
        .frame(width: width, height: TimelinePanel.laneHeight, alignment: .leading)
        .clipped()
    }

    private func jump(to track: TouchTrack) {
        preview.pause()
        preview.seek(to: max(0, track.begin - 0.3))
        model.inspectorTab = .overlays
    }

    private var audioLane: some View {
        ZStack(alignment: .leading) {
            laneBackground(.audio)
            if let music = model.audio.music {
                let fadeIn = x(model.audio.musicFadeIn), fadeOut = x(model.audio.musicFadeOut)
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(LinearGradient(stops: [
                        .init(color: Lane.audio.color.opacity(0.25), location: 0),
                        .init(color: Lane.audio.color.opacity(0.8), location: min(0.5, fadeIn / max(width, 1))),
                        .init(color: Lane.audio.color.opacity(0.8), location: max(0.5, 1 - fadeOut / max(width, 1))),
                        .init(color: Lane.audio.color.opacity(0.25), location: 1),
                    ], startPoint: .leading, endPoint: .trailing))
                    .overlay(alignment: .leading) {
                        Label(music.deletingPathExtension().lastPathComponent, systemImage: "music.note")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white)
                            .padding(.leading, 6)
                            .lineLimit(1)
                    }
                    .frame(width: x(preview.trimEnd) - x(preview.trimStart), height: TimelinePanel.laneHeight - 4)
                    .offset(x: x(preview.trimStart))
                    .onTapGesture { model.inspectorTab = .audio }
                    .help("Music. Volume and fades are in the Audio tab.")
            } else if preview.hasRecordingAudio {
                Text("Recording sound").font(.system(size: 10)).foregroundStyle(.secondary).padding(.leading, 6)
            } else {
                Button("Add Music…") { model.chooseMusic() }
                    .buttonStyle(.borderless)
                    .font(.system(size: 10))
                    .padding(.leading, 6)
            }
        }
        .frame(width: width, height: TimelinePanel.laneHeight, alignment: .leading)
        .clipped()
    }

    private var privacyLane: some View {
        ZStack(alignment: .leading) {
            laneBackground(.privacy)
            let regions = censorRegions(model.censors, edits: model.edits)
            ForEach(Array(regions.enumerated()), id: \.offset) { _, r in
                let a = x(max(0, r.start)), b = x(min(duration, r.end))
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(Lane.privacy.color.opacity(0.55))
                    .frame(width: max(3, b - a), height: TimelinePanel.laneHeight - 8)
                    .offset(x: a)
                    .allowsHitTesting(false)
            }
        }
        .frame(height: TimelinePanel.laneHeight)
        .contentShape(Rectangle())
        .onTapGesture { model.inspectorTab = .privacy }
        .help("Blurred areas. Edit them in the Privacy tab.")
    }
}

/// A draggable bar: drag the middle to move, the ends to resize. Snaps while dragging.
struct LaneBar: View {
    let start: Double
    let end: Double
    let label: String
    let color: Color
    let selected: Bool
    let x: (Double) -> CGFloat
    let t: (CGFloat) -> Double
    let snap: (Double) -> Double
    let onChange: (Double, Double) -> Void
    let onSelect: () -> Void
    /// Keyframe positions, 0...1 along the bar (custom camera moves).
    var marks: [Double] = []

    @State private var dragOrigin: (start: Double, end: Double)?
    private let handle: CGFloat = 6

    var body: some View {
        let a = x(start), b = x(end)
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(color.opacity(selected ? 0.95 : 0.7))
            .overlay { RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(.white.opacity(selected ? 0.95 : 0.25), lineWidth: selected ? 1.5 : 0.5) }
            .overlay(alignment: .leading) {
                Text(label)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.horizontal, 6)
            }
            .overlay(alignment: .leading) { edgeHandle(left: true) }
            .overlay(alignment: .trailing) { edgeHandle(left: false) }
            .overlay(alignment: .leading) {
                GeometryReader { g in
                    ForEach(Array(marks.enumerated()), id: \.offset) { _, m in
                        Image(systemName: "diamond.fill")
                            .font(.system(size: 7))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.4), radius: 1)
                            .position(x: CGFloat(m) * g.size.width, y: g.size.height / 2)
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .frame(width: max(10, b - a), height: TimelinePanel.laneHeight - 2)
            .offset(x: a)
            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .onChanged { v in
                    let o = dragOrigin ?? (start, end)
                    dragOrigin = o
                    let dt = t(abs(v.translation.width)) * (v.translation.width < 0 ? -1 : 1)
                    let length = o.end - o.start
                    var s = snap(o.start + dt)
                    // Snap the end too, whichever is closer.
                    let e = snap(s + length)
                    if abs(e - (s + length)) > 1e-6 { s = e - length }
                    onChange(max(0, s), max(0, s) + length)
                }
                .onEnded { _ in dragOrigin = nil })
            .onTapGesture(perform: onSelect)
            .accessibilityElement()
            .accessibilityLabel("\(label), \(formatTime(start)) to \(formatTime(end))")
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { onSelect() }
            // Without a mouse: move and resize in quarter seconds.
            .accessibilityAction(named: "Move Earlier") { onChange(max(0, start - 0.25), max(0, start - 0.25) + (end - start)) }
            .accessibilityAction(named: "Move Later") { onChange(start + 0.25, end + 0.25) }
            .accessibilityAction(named: "Make Longer") { onChange(start, end + 0.25) }
            .accessibilityAction(named: "Make Shorter") { onChange(start, max(start + 0.3, end - 0.25)) }
    }

    private func edgeHandle(left: Bool) -> some View {
        Rectangle()
            .fill(Color.white.opacity(selected ? 0.5 : 0.001))
            .frame(width: handle)
            .contentShape(Rectangle())
            .onHover { inside in
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { v in
                    let o = dragOrigin ?? (start, end)
                    dragOrigin = o
                    let dt = t(abs(v.translation.width)) * (v.translation.width < 0 ? -1 : 1)
                    if left {
                        onChange(min(snap(o.start + dt), o.end - 0.3), o.end)
                    } else {
                        onChange(o.start, max(snap(o.end + dt), o.start + 0.3))
                    }
                }
                .onEnded { _ in dragOrigin = nil })
    }
}

/// The video lane: filmstrip, clips (selectable), badges, trim handles; drag to scrub.
struct VideoLane: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    let width: CGFloat
    let x: (Double) -> CGFloat
    let t: (CGFloat) -> Double
    private let height = TimelinePanel.videoHeight
    private let handleWidth: CGFloat = 10

    var body: some View {
        let x0 = x(preview.trimStart), x1 = x(preview.trimEnd)
        ZStack(alignment: .topLeading) {
            HStack(spacing: 0) {
                let n = max(preview.filmstrip.count, 1)
                let tiles = max(1, Int(width / 40))
                ForEach(0..<tiles, id: \.self) { i in
                    let img = preview.filmstrip.isEmpty ? nil : preview.filmstrip[min(n - 1, i * n / tiles)]
                    Group {
                        if let img {
                            Image(decorative: img, scale: 1).resizable().aspectRatio(contentMode: .fill)
                        } else {
                            Color.primary.opacity(0.08)
                        }
                    }
                    .frame(width: width / CGFloat(tiles), height: height)
                    .clipped()
                }
            }
            .frame(width: width, height: height, alignment: .leading)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

            // Outside the trim: dimmed.
            Rectangle().fill(.black.opacity(0.5)).frame(width: max(0, x0), height: height)
            Rectangle().fill(.black.opacity(0.5)).frame(width: max(0, width - x1), height: height).offset(x: x1)

            // Clips: boundaries, badges, selection.
            ForEach(Array(model.clipSegments.enumerated()), id: \.offset) { i, seg in
                ClipCell(index: i, label: seg.label, recording: model.recordingStartingAt(segment: i), height: height)
                    .frame(width: max(2, x(seg.start + seg.duration) - x(seg.start)), height: height)
                    .offset(x: x(seg.start))
            }

            PauseHighlights(x: x, height: height)

            // Trim frame and handles.
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color.yellow, lineWidth: 3)
                .frame(width: max(handleWidth * 2, x1 - x0), height: height)
                .offset(x: x0)
                .allowsHitTesting(false)
            trimHandle(start: true).offset(x: x0)
            trimHandle(start: false).offset(x: x1 - handleWidth)
        }
        .frame(width: width, height: height, alignment: .leading)
        .coordinateSpace(.named("videoLane"))
        .contentShape(Rectangle())
        .simultaneousGesture(DragGesture(minimumDistance: 3).onChanged { v in
            preview.pause()
            preview.seek(to: t(v.location.x))
        })
        .accessibilityElement()
        .accessibilityLabel("Video timeline")
        .modifier(PlayheadAccessibilityValue(preview: preview))
        .accessibilityAdjustableAction { dir in
            model.step(frames: dir == .increment ? 30 : -30)
        }
    }

    private func trimHandle(start: Bool) -> some View {
        UnevenRoundedRectangle(
            topLeadingRadius: start ? 6 : 0, bottomLeadingRadius: start ? 6 : 0,
            bottomTrailingRadius: start ? 0 : 6, topTrailingRadius: start ? 0 : 6)
            .fill(Color.yellow)
            .frame(width: handleWidth, height: height)
            .overlay {
                Image(systemName: start ? "chevron.compact.left" : "chevron.compact.right")
                    .font(.system(size: 11, weight: .heavy))
                    .foregroundStyle(.black.opacity(0.7))
            }
            .contentShape(Rectangle().inset(by: -6))
            .onHover { inside in
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .highPriorityGesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("videoLane"))
                .onChanged { v in
                    preview.pause()
                    let time = t(v.location.x)
                    if start {
                        let (s, _) = preview.setTrim(start: time)
                        preview.seek(to: s)
                    } else {
                        let (_, e) = preview.setTrim(end: time)
                        preview.seek(to: e)
                    }
                })
            .accessibilityLabel(start ? "Trim start" : "Trim end")
    }
}

/// Add recordings or screenshots, at the end or at the playhead. Works for screenshot projects
/// too, where the clip actions are off.
struct AddClipMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Menu {
            Button("Add at End…") { model.chooseClipsToAdd() }
            Button("Insert at Playhead…") { model.chooseClipsToInsert() }
        } label: {
            Label("Add Clip", systemImage: "plus.rectangle.on.rectangle")
        }
        .menuIndicator(.hidden)
        // Same look as the clip actions beside it.
        .labelStyle(.titleAndIcon)
        .buttonStyle(.borderless)
        .foregroundStyle(.primary)
        .fixedSize()
        .font(.system(size: 12))
        .disabled(model.input == nil)
        .help("Add recordings or screenshots at the end (⇧⌘O) or at the playhead (⌥⇧⌘O)")
    }
}

/// One clip of the edited video in the video lane: click to select; right-click for actions.
struct ClipCell: View {
    @Environment(AppModel.self) private var model
    let index: Int
    let label: String?
    /// The recording's name, when this clip is where a recording starts (and there are several).
    let recording: String?
    let height: CGFloat

    var body: some View {
        Rectangle()
            .fill(Color.clear)
            .contentShape(Rectangle())
            .overlay { selection }
            .overlay(alignment: .leading) { divider }
            .overlay(alignment: .topLeading) { badge }
            .onTapGesture { model.selectedClip = model.selectedClip == index ? nil : index }
            .contextMenu {
                Menu("Speed") {
                    ForEach([0.25, 0.5, 1, 1.5, 2, 4], id: \.self) { s in
                        Button(String(format: "%g×", s)) {
                            model.selectedClip = index
                            model.setClipSpeed(s)
                        }
                    }
                }
                Button("Delete Clip", role: .destructive) {
                    model.selectedClip = index
                    model.deleteClipAtPlayhead()
                }
                .disabled(!model.canDeleteClip)
                if let k = model.recording(ofSegment: index) {
                    Divider()
                    Section("Recording: \(model.recordingName(k))") {
                        Button("Move Recording Earlier") { model.moveRecording(k, by: -1) }
                            .disabled(k == 0)
                        Button("Move Recording Later") { model.moveRecording(k, by: 1) }
                            .disabled(k >= model.clipCount - 1)
                        if model.isScreenshot(k) {
                            Menu("Hold For") {
                                ForEach([2.0, 3.0, 5.0, 8.0], id: \.self) { s in
                                    Toggle(String(format: "%g s", s), isOn: Binding(
                                        get: { abs(model.hold(of: k) - s) < 0.01 },
                                        set: { _ in model.setHold(k, seconds: s) }))
                                }
                            }
                        }
                        Button("Replace Recording…") { model.chooseReplacement(for: k) }
                        Button("Remove Recording", role: .destructive) { model.removeRecording(k) }
                            .disabled(model.clipCount < 2)
                    }
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Clip \(index + 1)\(recording.map { ", " + $0 } ?? "")\(label.map { ", " + $0 } ?? "")")
            .accessibilityAddTraits(model.selectedClip == index ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder private var selection: some View {
        if model.selectedClip == index {
            // Inset so it shows inside the yellow trim frame.
            RoundedRectangle(cornerRadius: 4)
                .fill(Color.accentColor.opacity(0.18))
                .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(Color.accentColor, lineWidth: 2.5) }
                .padding(4)
        }
    }

    @ViewBuilder private var divider: some View {
        if index > 0 {
            Rectangle().fill(.white).frame(width: 2).shadow(color: .black.opacity(0.6), radius: 1)
        }
    }

    @ViewBuilder private var badge: some View {
        if let recording {
            Text(recording)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background { Capsule().fill(.black.opacity(0.6)) }
                .padding(4)
                .frame(maxHeight: .infinity, alignment: .bottomLeading)
                .allowsHitTesting(false)
        }
        if let label {
            Text(label)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background { Capsule().fill(label == "Freeze" ? Color.cyan.opacity(0.9) : Color.orange.opacity(0.9)) }
                .padding(4)
        }
    }
}
