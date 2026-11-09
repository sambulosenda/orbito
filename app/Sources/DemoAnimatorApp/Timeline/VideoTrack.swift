import AnimatorKit
import SwiftUI

/// The video: a filmstrip at the recording's own shape, clips (click to select), badges,
/// detected taps along the bottom, and trim handles that turn yellow when you reach for them.
struct VideoTrack: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    let scale: TimelineScale
    let height: CGFloat
    @State private var hovering = false
    @State private var trimming: Bool? // true: start handle, false: end handle
    /// A clip edge being dragged: which clip, which edge, and the edited time it's at.
    @State private var edgeDrag: (index: Int, leading: Bool, t: Double)?
    /// A clip being moved: which one, and where the pointer is (track x).
    @State private var moveDrag: (index: Int, x: CGFloat)?
    private let handleWidth: CGFloat = 10

    var body: some View {
        let x0 = scale.x(preview.trimStart), x1 = scale.x(preview.trimEnd)
        let reach = hovering || trimming != nil
        ZStack(alignment: .topLeading) {
            Filmstrip(frames: preview.filmstrip, width: scale.width, height: height)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            // Outside the trim: dimmed.
            Rectangle().fill(.black.opacity(0.55)).frame(width: max(0, x0), height: height)
            Rectangle().fill(.black.opacity(0.55)).frame(width: max(0, scale.width - x1), height: height).offset(x: x1)

            let segs = model.clipSegments
            ForEach(segs.enumerated(), id: \.element.id) { i, seg in
                ClipCell(index: i, label: seg.label, recording: model.recordingStartingAt(segment: i), height: height)
                    .frame(width: max(2, scale.x(seg.start + seg.duration) - scale.x(seg.start)), height: height)
                    .offset(x: scale.x(seg.start))
                    .opacity(moveDrag?.index == i ? 0.45 : 1)
                    .gesture(segs.count > 1 ? moveGesture(i, segs: segs) : nil)
            }
            // Clip edges at the cuts (the video's own ends have the trim handles).
            ForEach(segs.enumerated(), id: \.element.id) { i, seg in
                if i > 0 { clipEdge(i, leading: true, at: seg.start) }
                if i < segs.count - 1 { clipEdge(i, leading: false, at: seg.start + seg.duration) }
            }
            if let d = edgeDrag, segs.indices.contains(d.index) {
                let seg = segs[d.index]
                let a = d.leading ? d.t : seg.start, b = d.leading ? seg.start + seg.duration : d.t
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.yellow, lineWidth: 2.5)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.yellow.opacity(0.12)))
                    .frame(width: max(4, scale.x(b) - scale.x(a)), height: height)
                    .offset(x: scale.x(min(a, b)))
                    .allowsHitTesting(false)
                Text("Clip \(formatTime(max(0, b - a)))")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(.black.opacity(0.8)))
                    .fixedSize()
                    .offset(x: max(0, scale.x(d.t) - 50), y: -26)
                    .allowsHitTesting(false)
            }
            if let m = moveDrag {
                let slot = dropSlot(m.x, segs: segs)
                let x = slot < segs.count ? scale.x(segs[slot].start) : scale.x(segs.last.map { $0.start + $0.duration } ?? 0)
                Capsule().fill(Color.accentColor).frame(width: 4, height: height + 8)
                    .offset(x: x - 2, y: -4)
                    .allowsHitTesting(false)
            }

            PauseHighlights(x: scale.x, height: height)

            if reach {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.yellow, lineWidth: 3)
                    .frame(width: max(handleWidth * 2, x1 - x0), height: height)
                    .offset(x: x0)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
            trimHandle(start: true, reach: reach).offset(x: x0)
            trimHandle(start: false, reach: reach).offset(x: x1 - handleWidth)

            if let start = trimming {
                Text("\(start ? "Start" : "End") \(formatTime(start ? preview.trimStart : preview.trimEnd)) · Length \(formatTime(preview.trimEnd - preview.trimStart))")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(.black.opacity(0.8)))
                    .fixedSize()
                    .offset(x: max(0, (start ? x0 : x1) - 80), y: -26)
                    .allowsHitTesting(false)
            }

            TapMarks(preview: preview, scale: scale, height: height)

            if model.skimAnchor != nil {
                SkimLine(preview: preview, scale: scale, height: height)
            }
        }
        .frame(width: scale.width, height: height + TimelineMetrics.tapOverhang, alignment: .topLeading)
        .coordinateSpace(.named("videoTrack"))
        .onHover { inside in withAnimation(.easeOut(duration: 0.15)) { hovering = inside } }
        // Skim: the preview follows the pointer; the playhead stays until you click.
        .onContinuousHover(coordinateSpace: .local) { phase in
            switch phase {
            case .active(let p) where trimming == nil && !model.canvasDragging:
                model.skim(to: scale.t(p.x))
            default:
                model.skim(to: nil)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Video")
    }

    /// Where a dragged clip would land: before the clip whose middle is right of the pointer.
    private func dropSlot(_ x: CGFloat, segs: [(id: UUID, start: Double, duration: Double, label: String?)]) -> Int {
        let t = scale.t(x)
        return segs.firstIndex { t < $0.start + $0.duration / 2 } ?? segs.count
    }

    private func moveGesture(_ i: Int, segs: [(id: UUID, start: Double, duration: Double, label: String?)]) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .named("videoTrack"))
            .onChanged { v in
                preview.pause()
                moveDrag = (i, v.location.x)
            }
            .onEnded { v in
                let slot = dropSlot(v.location.x, segs: segs)
                moveDrag = nil
                model.moveClip(i, to: slot)
            }
    }

    /// A thin grab area on a clip's edge: drag to lengthen or shorten that clip.
    private func clipEdge(_ i: Int, leading: Bool, at t: Double) -> some View {
        Rectangle()
            .fill(Color.clear)
            .frame(width: 8, height: height)
            .contentShape(Rectangle())
            .offset(x: scale.x(t) - (leading ? 1 : 7))
            .onHover { inside in
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .highPriorityGesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("videoTrack"))
                .onChanged { v in
                    preview.pause()
                    let at = max(0, scale.t(v.location.x))
                    edgeDrag = (i, leading, at)
                    preview.seek(to: at)
                }
                .onEnded { v in
                    let at = max(0, scale.t(v.location.x))
                    edgeDrag = nil
                    model.trimClip(i, leading: leading, toEdited: at)
                })
            .help(leading ? "Drag to change where this clip starts" : "Drag to change where this clip ends")
            .accessibilityLabel(leading ? "Clip start" : "Clip end")
    }

    private func trimHandle(start: Bool, reach: Bool) -> some View {
        UnevenRoundedRectangle(
            topLeadingRadius: start ? 8 : 0, bottomLeadingRadius: start ? 8 : 0,
            bottomTrailingRadius: start ? 0 : 8, topTrailingRadius: start ? 0 : 8)
            .fill(reach ? Color.yellow : Color.white.opacity(0.0))
            .overlay {
                if reach {
                    Image(systemName: start ? "chevron.compact.left" : "chevron.compact.right")
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundStyle(.black.opacity(0.7))
                } else {
                    Capsule().fill(.white.opacity(0.85)).frame(width: 3, height: height * 0.45)
                        .shadow(color: .black.opacity(0.5), radius: 1)
                }
            }
            .frame(width: handleWidth, height: height)
            .contentShape(Rectangle().inset(by: -5))
            .onHover { inside in
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .highPriorityGesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("videoTrack"))
                .onChanged { v in
                    trimming = start
                    preview.pause()
                    let time = scale.t(v.location.x)
                    if start {
                        let (s, _) = preview.setTrim(start: time)
                        preview.seek(to: s)
                    } else {
                        let (_, e) = preview.setTrim(end: time)
                        preview.seek(to: e)
                    }
                }
                .onEnded { _ in trimming = nil })
            .help(start ? "Trim start (I at the playhead)" : "Trim end (O at the playhead)")
            .accessibilityLabel(start ? "Trim start" : "Trim end")
    }
}

/// The skimmer: a thin line and the time under the pointer.
private struct SkimLine: View {
    let preview: PreviewController
    let scale: TimelineScale
    let height: CGFloat

    var body: some View {
        let x = scale.x(preview.time)
        ZStack(alignment: .top) {
            Rectangle().fill(Color.orange).frame(width: 1.5, height: height)
            Text(formatTime(preview.time))
                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                .foregroundStyle(.black)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Capsule().fill(Color.orange))
                .fixedSize()
                .offset(y: -16)
        }
        .frame(width: 60, height: height, alignment: .top)
        .offset(x: x - 30)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Frames tiled at the recording's aspect ratio, so phone screens read as phone screens.
struct Filmstrip: View {
    let frames: [CGImage]
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))
            // Until frames arrive, empty tiles at a phone's shape so the track never looks broken.
            let aspect = frames.first.map { CGFloat($0.width) / CGFloat(max($0.height, 1)) } ?? 0.46
            let tile = max(12, (height - 4) * aspect)
            let count = Int(ceil(size.width / (tile + 1)))
            let n = frames.count
            for i in 0..<max(count, 0) {
                let x = CGFloat(i) * (tile + 1)
                let rect = CGRect(x: x, y: 2, width: tile, height: height - 4)
                guard n > 0 else {
                    ctx.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(.white.opacity(0.1)))
                    continue
                }
                let centre = (x + tile / 2) / max(size.width, 1)
                let img = frames[min(n - 1, max(0, Int(centre * CGFloat(n))))]
                ctx.draw(Image(decorative: img, scale: 1), in: rect)
            }
        }
        .frame(width: width, height: height)
        .allowsHitTesting(false)
    }
}

/// Detected and added taps, as dots along the bottom edge of the video. Click one to jump to it.
struct TapMarks: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    let scale: TimelineScale
    let height: CGFloat

    var body: some View {
        ForEach(model.editedTouches.tracks, id: \.begin) { track in
            let a = scale.x(track.begin), b = scale.x(track.end)
            let label = track.isDrag ? "Drag at \(formatTime(track.begin))" : "Tap at \(formatTime(track.begin))"
            let selected = model.selection == .tap(track.begin)
            Capsule()
                .fill(Color.orange)
                .overlay { Capsule().strokeBorder(selected ? .white : .black.opacity(0.35), lineWidth: selected ? 2 : 1) }
                .frame(width: max(10, b - a), height: 10)
                .contentShape(Capsule().inset(by: -4))
                .offset(x: a - 5, y: height - 5)
                .onTapGesture { jump(to: track) }
                .help("\(label). Click to jump there.")
                .accessibilityElement()
                .accessibilityLabel(label)
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Jumps to it and opens the tap settings")
                .accessibilityAction { jump(to: track) }
        }
    }

    private func jump(to track: TouchTrack) {
        model.commitSkim() // or leaving the filmstrip would undo the jump
        preview.pause()
        preview.seek(to: max(0, track.begin - 0.3))
        model.select(.tap(track.begin))
        model.inspectorTab = .taps
    }
}

/// One clip of the edited video: click to select; right-click for actions.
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
            .overlay {
                if model.selectedClip == index {
                    // Accent, not white: recordings of light screens would hide a white outline.
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(Color.accentColor, lineWidth: 3)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.accentColor.opacity(0.12)))
                        .padding(1.5)
                }
            }
            .overlay(alignment: .leading) {
                if index > 0 {
                    Rectangle().fill(Color(nsColor: .windowBackgroundColor)).frame(width: 2)
                }
            }
            .overlay(alignment: .topLeading) { badges }
            .onTapGesture {
                model.commitSkim() // the clicked frame becomes the playhead
                model.selectedClip = model.selectedClip == index ? nil : index
            }
            .overlay(alignment: .leading) {
                if index > 0, let kind = model.transition(intoClip: index) {
                    Image(systemName: kind.symbol)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(Color.accentColor))
                        .offset(x: -8)
                        .help("Transition: \(kind.title)")
                }
            }
            .contextMenu {
                if index > 0 {
                    Menu("Transition In") {
                        Picker("Transition In", selection: Binding(
                            get: { model.transition(intoClip: index) },
                            set: { model.setTransition($0, intoClip: index) })) {
                            Text("Cut").tag(TransitionKind?.none)
                            ForEach(TransitionKind.allCases, id: \.self) { k in
                                Label(k.title, systemImage: k.symbol).tag(TransitionKind?.some(k))
                            }
                        }
                        .pickerStyle(.inline)
                        Divider()
                        Button("Use at Every Cut") { model.setTransitionAtAllCuts(model.transition(intoClip: index)) }
                    }
                }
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

    @ViewBuilder private var badges: some View {
        if let label {
            Text(label)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background { Capsule().fill(label == "Freeze" ? Color.cyan.opacity(0.85) : Color.black.opacity(0.75)) }
                .padding(5)
                .allowsHitTesting(false)
        }
        if let recording {
            Text(recording)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background { Capsule().fill(.black.opacity(0.65)) }
                .padding(5)
                .frame(maxHeight: .infinity, alignment: .bottomLeading)
                .allowsHitTesting(false)
        }
    }
}

/// Music with its fades, or a way to add some.
struct AudioTrack: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    let scale: TimelineScale

    var body: some View {
        let h = TimelineMetrics.audioHeight
        ZStack(alignment: .leading) {
            if let music = model.audio.music {
                let fadeIn = scale.x(model.audio.musicFadeIn), fadeOut = scale.x(model.audio.musicFadeOut)
                let w = max(20, scale.x(preview.trimEnd) - scale.x(preview.trimStart))
                let green = Color(red: 0.141, green: 0.541, blue: 0.239)
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(LinearGradient(stops: [
                        .init(color: green.opacity(0.35), location: 0),
                        .init(color: green, location: min(0.5, fadeIn / w)),
                        .init(color: green, location: max(0.5, 1 - fadeOut / w)),
                        .init(color: green.opacity(0.35), location: 1),
                    ], startPoint: .leading, endPoint: .trailing))
                    .overlay(alignment: .leading) {
                        Label("\(music.deletingPathExtension().lastPathComponent) · \(Int(model.audio.musicVolume * 100))%", systemImage: "music.note")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .padding(.leading, 8)
                    }
                    .frame(width: w, height: h)
                    .offset(x: scale.x(preview.trimStart))
                    .overlay { RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.white, lineWidth: model.selection == .music ? 2 : 0) }
                    .onTapGesture { model.select(.music); model.inspectorTab = .audio }
                    .help("Music. Volume and fades are in the Audio tab.")
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { model.select(.music); model.inspectorTab = .audio }
            } else {
                HStack(spacing: 10) {
                    Button { model.chooseMusic() } label: {
                        Label("Add Music…", systemImage: "music.note")
                            .font(.system(size: 11))
                            .padding(.horizontal, 10)
                            .frame(height: h - 4)
                            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(.secondary.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [4, 3])) }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Text(preview.hasRecordingAudio ? "Plays the recording's own sound" : "The recording has no sound")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: scale.width, height: h, alignment: .leading)
    }
}

extension TransitionKind: CaseIterable {
    public static var allCases: [TransitionKind] { [.slide, .flip, .tumble, .drop, .push] }

    var title: String {
        switch self {
        case .slide: "Slide"
        case .flip: "Flip"
        case .tumble: "Tumble"
        case .drop: "Drop"
        case .push: "Push Through"
        }
    }

    var symbol: String {
        switch self {
        case .slide: "arrow.left.and.right"
        case .flip: "arrow.left.arrow.right.circle"
        case .tumble: "arrow.up.arrow.down.circle"
        case .drop: "arrow.down.to.line"
        case .push: "arrow.up.left.and.arrow.down.right"
        }
    }
}
