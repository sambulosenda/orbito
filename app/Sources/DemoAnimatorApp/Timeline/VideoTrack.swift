import AnimatorKit
import SwiftUI

/// The video: a filmstrip, clips (click to select), badges, tap markers in their own strip
/// underneath, and trim handles that turn yellow while you drag them.
struct VideoTrack: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    let scale: TimelineScale
    let height: CGFloat
    @State private var trimming: Bool? // true: start handle, false: end handle
    /// A clip edge being dragged: which clip, which edge, and the edited time it's at.
    @State private var edgeDrag: (index: Int, leading: Bool, t: Double)?
    /// A clip being moved: which one, and where the pointer is (track x).
    /// While a clip's edge is dragged: where it snapped (for the guide line), and the playhead
    /// before the drag (the drag moves the playhead with it, so that's what to snap to).
    @State private var edgeSnapAt: Double?
    /// The Position tool: the clip being dragged in time, and how far.
    @State private var posDrag: (index: Int, dx: CGFloat)?
    @State private var dragPlayhead: Double?
    /// A clip being dragged to a new place: which, where the pointer is, and where on the clip it was grabbed.
    @State private var moveDrag: (index: Int, x: CGFloat, grab: CGFloat)?
    /// A clip being slipped (⌥-drag): which one, and how far the pointer has gone (track x).
    @State private var slipDrag: (index: Int, dx: CGFloat)?
    /// A cut being rolled (⌥-drag on it): the clip after it, and the edited time it's at.
    @State private var rollDrag: (index: Int, t: Double)?
    private let handleWidth: CGFloat = 10

    var body: some View {
        let x0 = scale.x(preview.trimStart), x1 = scale.x(preview.trimEnd)
        let reach = trimming != nil
        let r = TimelineMetrics.radius
        ZStack(alignment: .topLeading) {
            Group {
                if preview.isStill {
                    StillStrip(image: preview.filmstrip.first ?? preview.poster, seconds: preview.primaryDuration,
                               width: scale.width, height: height)
                } else {
                    Filmstrip(frames: preview.filmstrip, width: scale.width, height: height)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: r, style: .continuous))
            .overlay(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: r, style: .continuous).strokeBorder(Color.primary.opacity(0.18), lineWidth: 1)
                    .frame(width: scale.width, height: height)
                    .allowsHitTesting(false)
            }

            // Outside the trim: dimmed (on top of the shade over every lane, TrimShade).
            Rectangle().fill(.black.opacity(0.35)).frame(width: max(0, x0), height: height)
            Rectangle().fill(.black.opacity(0.35)).frame(width: max(0, scale.width - x1), height: height).offset(x: x1)

            let segs = model.clipSegments
            if segs.isEmpty && !preview.isStill {
                // Unsplit recording: clicking selects clip 0 (for Crop, Auto-Blur, Sound & Taps)
                // and commits the skimmed frame; right-click offers clip tools.
                Rectangle()
                    .fill(Color.clear)
                    .frame(width: scale.width, height: height)
                    .contentShape(Rectangle())
                    .overlay {
                        if model.selectedClip == 0 {
                            RoundedRectangle(cornerRadius: r, style: .continuous)
                                .strokeBorder(Color.accentColor, lineWidth: 2)
                                .background(RoundedRectangle(cornerRadius: r, style: .continuous).fill(Color.accentColor.opacity(0.12)))
                        }
                    }
                    .onTapGesture {
                        model.commitSkim()
                        guard !model.refuseLocked(.video) else { return }
                        model.selectedClip = model.selectedClip == 0 ? nil : 0
                    }
                    .overlay(alignment: .topLeading) {
                        ClipChip(name: model.input?.deletingPathExtension().lastPathComponent, seconds: preview.primaryDuration, speed: nil)
                    }
                    .accessibilityElement()
                    .accessibilityLabel("Video clip")
                    .accessibilityHint("Shows crop, privacy, sound and tap settings in the inspector")
                    .accessibilityAddTraits(model.selectedClip == 0 ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { model.selectedClip = model.selectedClip == 0 ? nil : 0 }
                    .contextMenu {
                        Button("Split at Playhead (⌘B)") { model.splitAtPlayhead() }
                        Button("Add Rotation Marker at Playhead") { model.addRotationMarker() }
                        if model.style.deviceSize == .duo {
                            Button("Add Duo Fold Keyframe at Playhead") { model.addFoldMarker() }
                        }
                        Menu("Speed") {
                            ForEach([0.25, 0.5, 1, 1.5, 2, 4], id: \.self) { s in
                                Button(String(format: "%g×", s)) { model.setClipSpeed(s) }
                            }
                        }
                        Menu("Freeze Frame") {
                            ForEach([1.0, 2.0, 3.0, 5.0], id: \.self) { s in
                                Button(String(format: "Hold %g s", s)) { model.freezeAtPlayhead(seconds: s) }
                            }
                        }
                    }
            }
            if let a = edgeSnapAt {
                Color.yellow.frame(width: 1, height: height + 12)
                    .offset(x: scale.x(a) - 0.5, y: -6)
                    .allowsHitTesting(false)
            }
            let live = moveDrag.map { liveLayout(segs, drag: $0) }
            if let m = moveDrag, let live {
                // Where it will land: the gap the other clips open for it.
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                    .background(RoundedRectangle(cornerRadius: r, style: .continuous).fill(Color.accentColor.opacity(0.12)))
                    .frame(width: max(2, width(of: m.index, segs)), height: height)
                    .offset(x: live.gap)
                    .animation(.spring(response: 0.28, dampingFraction: 0.85), value: live.gap)
                    .allowsHitTesting(false)
            }
            ForEach(Array(segs.enumerated()), id: \.element.id) { i, seg in
                let lifted = moveDrag?.index == i
                ClipCell(index: i, label: seg.label, recording: model.recordingStartingAt(segment: i), seconds: seg.duration,
                         split: segs.count > 1, height: height)
                    .frame(width: max(2, width(of: i, segs)), height: height)
                    .scaleEffect(lifted ? 1.06 : 1)
                    .shadow(color: .black.opacity(lifted ? 0.5 : 0), radius: lifted ? 10 : 0, y: lifted ? 5 : 0)
                    .offset(x: lifted ? (moveDrag.map { $0.x - $0.grab } ?? 0) : (live?.xs[i] ?? scale.x(seg.start)),
                            y: lifted ? -4 : 0)
                    .zIndex(lifted ? 2 : 0)
                    // The others slide aside with a spring; the lifted one sticks to the pointer.
                    .animation(lifted ? nil : .spring(response: 0.28, dampingFraction: 0.85), value: live?.xs[i])
                    .animation(.spring(response: 0.2, dampingFraction: 0.8), value: lifted)
                    .offset(x: posDrag?.index == i ? posDrag?.dx ?? 0 : 0)
                    .gesture(!model.isLocked(.video) && seg.label != "Gap" && (segs.count > 1 || model.timelineTool == .position)
                             ? moveGesture(i, segs: segs) : nil)
            }
            // Clip edges at the cuts (plus the trailing edge of a final freeze frame).
            ForEach(Array(segs.enumerated()), id: \.element.id) { i, seg in
                if !model.isLocked(.video) {
                    if i > 0 { clipEdge(i, leading: true, at: seg.start) }
                    if i < segs.count - 1 || seg.label == "Freeze" { clipEdge(i, leading: false, at: seg.start + seg.duration) }
                }
            }
            if let d = edgeDrag, segs.indices.contains(d.index) {
                let seg = segs[d.index]
                let a = d.leading ? d.t : seg.start, b = d.leading ? seg.start + seg.duration : d.t
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .strokeBorder(Color.yellow, lineWidth: 2)
                    .background(RoundedRectangle(cornerRadius: r, style: .continuous).fill(Color.yellow.opacity(0.12)))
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
            if let sd = slipDrag, segs.indices.contains(sd.index), let shows = model.slipPreview(sd.index, by: slipSeconds(sd.index, dx: sd.dx)) {
                let seg = segs[sd.index]
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .strokeBorder(Color.yellow, lineWidth: 2)
                    .background(RoundedRectangle(cornerRadius: r, style: .continuous).fill(Color.yellow.opacity(0.12)))
                    .frame(width: max(4, scale.x(seg.start + seg.duration) - scale.x(seg.start)), height: height)
                    .offset(x: scale.x(seg.start))
                    .allowsHitTesting(false)
                Text("Shows \(formatTime(shows.lowerBound))–\(formatTime(shows.upperBound)) of the recording")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(.black.opacity(0.8)))
                    .fixedSize()
                    .offset(x: max(0, scale.x(seg.start)), y: -26)
                    .allowsHitTesting(false)
            }
            if let rd = rollDrag {
                Capsule().fill(Color.yellow).frame(width: 4, height: height + 8)
                    .offset(x: scale.x(rd.t) - 2, y: -4)
                    .allowsHitTesting(false)
                Text("Cut at \(formatTime(max(0, rd.t - preview.trimStart)))")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(.black.opacity(0.8)))
                    .fixedSize()
                    .offset(x: max(0, scale.x(rd.t) - 40), y: -26)
                    .allowsHitTesting(false)
            }

            PauseHighlights(x: scale.x, height: height)

            if reach {
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .strokeBorder(Color.yellow, lineWidth: 2)
                    .frame(width: max(handleWidth * 2, x1 - x0), height: height)
                    .offset(x: x0)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
            // Locked: the trim stays where it is (I and O still set it at the playhead).
            if !model.isLocked(.video) {
                trimHandle(start: true, reach: reach).offset(x: x0)
                trimHandle(start: false, reach: reach).offset(x: x1 - handleWidth)
            }

            if let start = trimming {
                Text("\(start ? "Start" : "End") \(formatTime(preview.displayTime(start ? preview.trimStart : preview.trimEnd))) · Length \(formatTime(preview.trimEnd - preview.trimStart))")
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

            // Blade (B): a cut line follows the pointer; click cuts the clip there.
            if model.timelineTool == .blade && !preview.isStill && !model.isLocked(.video) {
                BladeLayer(scale: scale, height: height) { t in model.blade(at: t) }
            }

            if model.skimAnchor != nil {
                SkimLine(preview: preview, scale: scale, height: height)
            }
        }
        .frame(width: scale.width, height: height + TimelineMetrics.tapStrip(model), alignment: .topLeading)
        .coordinateSpace(.named("videoTrack"))
        // Skim: the preview follows the pointer; the playhead stays until you click.
        .onContinuousHover(coordinateSpace: .local) { phase in
            switch phase {
            case .active(let p) where trimming == nil && moveDrag == nil && edgeDrag == nil && slipDrag == nil && rollDrag == nil && !model.canvasDragging:
                model.skim(to: scale.t(p.x))
            default:
                model.skim(to: nil)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Video")
    }

    private func width(of k: Int, _ segs: [(id: UUID, start: Double, duration: Double, label: String?)]) -> CGFloat {
        scale.x(segs[k].start + segs[k].duration) - scale.x(segs[k].start)
    }

    /// Where each clip sits while one is dragged: the others close up behind it and open a gap
    /// (`gap`, its left edge) where it would land.
    private func liveLayout(_ segs: [(id: UUID, start: Double, duration: Double, label: String?)],
                            drag m: (index: Int, x: CGFloat, grab: CGFloat)) -> (xs: [CGFloat], gap: CGFloat) {
        let slot = dropSlot(m.x, segs: segs)
        var x = scale.x(segs.first?.start ?? 0)
        var xs = segs.map { scale.x($0.start) }
        var gap: CGFloat?
        for k in segs.indices where k != m.index {
            if gap == nil, k >= slot {
                gap = x
                x += width(of: m.index, segs)
            }
            xs[k] = x
            x += width(of: k, segs)
        }
        return (xs, gap ?? x)
    }

    /// Where a dragged clip would land: before the clip whose middle is right of the pointer.
    private func dropSlot(_ x: CGFloat, segs: [(id: UUID, start: Double, duration: Double, label: String?)]) -> Int {
        let t = scale.t(x)
        return segs.firstIndex { t < $0.start + $0.duration / 2 } ?? segs.count
    }

    /// Drag to move the clip; ⌥-drag to slip it (the footage moves under it, as if pulled).
    private func moveGesture(_ i: Int, segs: [(id: UUID, start: Double, duration: Double, label: String?)]) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .named("videoTrack"))
            .onChanged { v in
                preview.pause()
                if model.timelineTool == .position || posDrag != nil {
                    posDrag = (i, v.translation.width)
                    return
                }
                if slipDrag != nil || (moveDrag == nil && (NSEvent.modifierFlags.contains(.option) || model.timelineTool == .slip) && segs[i].label != "Freeze") {
                    slipDrag = (i, v.translation.width)
                } else {
                    moveDrag = (i, v.location.x, moveDrag?.grab ?? (v.startLocation.x - scale.x(segs[i].start)))
                }
            }
            .onEnded { v in
                if let p = posDrag {
                    posDrag = nil
                    model.positionClip(i, by: scale.t(p.dx) - scale.t(0), rippleLater: NSEvent.modifierFlags.contains(.shift))
                    return
                }
                if let s = slipDrag {
                    slipDrag = nil
                    model.slipClip(i, by: slipSeconds(i, dx: s.dx))
                } else {
                    let slot = dropSlot(v.location.x, segs: segs)
                    moveDrag = nil
                    model.moveClip(i, to: slot)
                }
            }
    }

    /// Where a dragged clip edge (at `original`) goes: onto the playhead, another cut, a tap, the
    /// trim, a title or zoom's edge, or the music's beat, when one is within a few points.
    private func snapEdge(_ t: Double, moving original: Double) -> Double {
        var targets = [0, preview.duration, dragPlayhead ?? preview.time, preview.trimStart, preview.trimEnd]
        targets += model.clipSegments.flatMap { [$0.start, $0.start + $0.duration] }.filter { abs($0 - original) > 1e-3 }
        targets += model.tapTimes
        targets += model.musicBeats.map { $0 + preview.trimStart }
        targets += EventTrack.events(model, preview: preview).flatMap { [$0.start, $0.end] }
        return scale.snap(t, to: targets)
    }

    /// Recording seconds a slip of `dx` (track points) means: pulled right, the clip shows earlier footage.
    private func slipSeconds(_ i: Int, dx: CGFloat) -> Double {
        let speed = model.edits.map { $0.segments.indices.contains(i) ? $0.segments[i].speed : 1 } ?? 1
        return -(scale.t(dx) - scale.t(0)) * speed
    }

    /// A thin grab area on a clip's edge: drag to lengthen or shorten that clip.
    private func clipEdge(_ i: Int, leading: Bool, at t: Double) -> some View {
        Rectangle()
            .fill(Color.clear)
            .frame(width: 8, height: height)
            .contentShape(Rectangle())
            .offset(x: scale.x(t) - (leading ? 1 : 7))
            .hoverCursor(.resizeLeftRight)
            .highPriorityGesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("videoTrack"))
                .onChanged { v in
                    if edgeDrag == nil && rollDrag == nil { dragPlayhead = preview.time }
                    preview.pause()
                    let raw = max(0, scale.t(v.location.x))
                    let at = snapEdge(raw, moving: t)
                    let snapped = abs(at - raw) > 1e-6
                    if snapped, edgeSnapAt != at { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
                    edgeSnapAt = snapped ? at : nil
                    // ⌥-drag at a cut between two clips moves the cut itself (a roll).
                    let after = leading ? i : i + 1
                    if rollDrag != nil || (edgeDrag == nil && NSEvent.modifierFlags.contains(.option) && model.canRoll(before: after)) {
                        rollDrag = (after, at)
                    } else {
                        edgeDrag = (i, leading, at)
                    }
                    preview.seek(to: at)
                }
                .onEnded { v in
                    let at = snapEdge(max(0, scale.t(v.location.x)), moving: t)
                    edgeSnapAt = nil
                    dragPlayhead = nil
                    if let r = rollDrag {
                        rollDrag = nil
                        model.rollCut(before: r.index, toEdited: at)
                    } else {
                        edgeDrag = nil
                        model.trimClip(i, leading: leading, toEdited: at)
                    }
                })
            .help(leading ? "Drag to change where this clip starts. ⌥-drag to move the cut, keeping the video's length"
                          : "Drag to change where this clip ends. ⌥-drag to move the cut, keeping the video's length")
            .accessibilityLabel(leading ? "Clip start" : "Clip end")
    }

    private func trimHandle(start: Bool, reach: Bool) -> some View {
        UnevenRoundedRectangle(
            topLeadingRadius: start ? TimelineMetrics.radius : 0, bottomLeadingRadius: start ? TimelineMetrics.radius : 0,
            bottomTrailingRadius: start ? 0 : TimelineMetrics.radius, topTrailingRadius: start ? 0 : TimelineMetrics.radius)
            // At rest, a dark tab with a white grip, so it reads as a handle over light frames as
            // well as dark ones (a bare white grip vanished over a white screen); yellow while trimming.
            .fill(reach ? Color.yellow : Color.black.opacity(0.55))
            .overlay {
                if reach {
                    Image(systemName: start ? "chevron.compact.left" : "chevron.compact.right")
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundStyle(.black.opacity(0.7))
                } else {
                    Capsule().fill(.white.opacity(0.9)).frame(width: 2.5, height: height * 0.4)
                }
            }
            .frame(width: handleWidth, height: height)
            .contentShape(Rectangle().inset(by: -5))
            .hoverCursor(.resizeLeftRight)
            .highPriorityGesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("videoTrack"))
                .onChanged { v in
                    // The drag is one step of its own, apart from whatever was changed just before it.
                    if trimming == nil { model.checkpoint() }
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
            Rectangle().fill(Color.white.opacity(0.7)).frame(width: 1, height: height)
                .shadow(color: .black.opacity(0.6), radius: 1)
            Text(formatTime(preview.displayTime(preview.time)))
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.black)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Capsule().fill(Color.white))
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
/// A screenshot on the timeline: the picture once, then its name and how long it shows.
struct StillStrip: View {
    @Environment(AppModel.self) private var model
    let image: CGImage?
    let seconds: Double
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        HStack(spacing: 10) {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(height: height - 6)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
            }
            Label("Screenshot", systemImage: "photo").font(.system(size: 11, weight: .semibold))
            Menu {
                ForEach([3.0, 4, 5, 6, 8, 10, 12, 15, 20, 30], id: \.self) { s in
                    Toggle("\(Int(s)) seconds", isOn: Binding(get: { abs(seconds - s) < 0.01 }, set: { _ in model.setStillLength(s) }))
                }
            } label: {
                Text("Shows for \(Int(seconds.rounded())) s")
                    .font(.system(size: 11))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("How long the screenshot plays")
            Spacer(minLength: 0)
        }
        .padding(.leading, 3)
        .frame(width: width, height: height, alignment: .leading)
        .background(Color.primary.opacity(0.07))
        .contentShape(Rectangle())
        .overlay {
            if model.selectedClip == 0 {
                RoundedRectangle(cornerRadius: TimelineMetrics.radius, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: 2)
                    .background(RoundedRectangle(cornerRadius: TimelineMetrics.radius, style: .continuous).fill(Color.accentColor.opacity(0.12)))
            }
        }
        .onTapGesture {
            model.selectedClip = model.selectedClip == 0 ? nil : 0
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Screenshot")
        .accessibilityAction { model.selectedClip = model.selectedClip == 0 ? nil : 0 }
    }
}

/// Frames as wide tiles: a tall phone screen is cropped to its top part, so each tile is big
/// enough to recognise instead of a sliver.
struct Filmstrip: View {
    let frames: [CGImage]
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))
            let aspect = frames.first.map { CGFloat($0.width) / CGFloat(max($0.height, 1)) } ?? 0.46
            // At least nearly square; wider recordings keep their own shape.
            let tile = max(12, height * aspect, min(height * 1.1, 80))
            let count = Int(ceil(size.width / (tile + 1)))
            let n = frames.count
            for i in 0..<max(count, 0) {
                let x = CGFloat(i) * (tile + 1)
                let rect = CGRect(x: x, y: 0, width: tile, height: height)
                guard n > 0 else {
                    // Until frames arrive, empty tiles so the track never looks broken.
                    ctx.fill(Path(rect), with: .color(.white.opacity(0.1)))
                    continue
                }
                let centre = (x + tile / 2) / max(size.width, 1)
                let img = frames[min(n - 1, max(0, Int(centre * CGFloat(n))))]
                // Fill the tile's width, from the top of the frame, and cut off what hangs below.
                var cell = ctx
                cell.clip(to: Path(rect))
                cell.draw(Image(decorative: img, scale: 1), in: CGRect(x: x, y: 0, width: tile, height: max(height, tile / aspect)))
            }
        }
        .frame(width: width, height: height)
        .allowsHitTesting(false)
    }
}

/// Detected and added taps, as markers in a thin strip under the video. Click one to jump to it.
struct TapMarks: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    let scale: TimelineScale
    let height: CGFloat

    var body: some View {
        ForEach(model.editedTouches.tracks, id: \.begin) { track in
            let a = scale.x(track.begin), b = scale.x(track.end)
            let label = track.isDrag ? "Drag at \(formatTime(preview.displayTime(track.begin)))" : "Tap at \(formatTime(preview.displayTime(track.begin)))"
            let selected = model.selection == .tap(track.begin)
            Capsule()
                .fill(Color.orange)
                .overlay { Capsule().strokeBorder(.white.opacity(selected ? 1 : 0), lineWidth: 1.5) }
                .frame(width: max(8, b - a), height: 8)
                .contentShape(Capsule().inset(by: -3))
                .offset(x: a - 4, y: height + 4)
                .onTapGesture { jump(to: track) }
                .help("\(label). Click to jump there.")
                .accessibilityElement()
                .accessibilityLabel(label)
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Jumps to it and opens the tap settings")
                .accessibilityAction { jump(to: track) }
        }
        // Switched off (Hide Taps): dimmed, as they're left out of the video. Locked: not clickable.
        .opacity(model.isOff(.taps) ? 0.4 : 1)
        .allowsHitTesting(!model.isLocked(.taps))
    }

    private func jump(to track: TouchTrack) {
        model.commitSkim() // or leaving the filmstrip would undo the jump
        preview.pause()
        preview.seek(to: max(0, track.begin - 0.3))
        model.select(.tap(track.begin))
    }
}

/// One clip of the edited video: click to select; right-click for actions.
struct ClipCell: View {
    @Environment(AppModel.self) private var model
    let index: Int
    let label: String?
    /// The recording's name, when this clip is where a recording starts (and there are several).
    let recording: String?
    /// How long the clip plays (edited seconds), and whether the video is in several clips.
    let seconds: Double
    let split: Bool
    let height: CGFloat

    var body: some View {
        if label == "Gap" { gap } else { clip }
    }

    /// A gap: the frames under it never show (the device is out of the frame), so it covers them.
    private var gap: some View {
        GapFill()
            .overlay {
                if model.selectedClip == index {
                    RoundedRectangle(cornerRadius: TimelineMetrics.radius, style: .continuous)
                        .strokeBorder(Color.accentColor, lineWidth: 2)
                }
            }
            .overlay(alignment: .topLeading) {
                ClipChip(name: "Gap", seconds: seconds, speed: nil, symbol: "square.dashed")
            }
            .contentShape(Rectangle())
            .onTapGesture {
                model.commitSkim()
                guard !model.refuseLocked(.video) else { return }
                model.selectedClip = index
            }
            .contextMenu {
                Button("Delete Gap") { model.deleteGap(index) }
                Button("Close Gaps in Track") { model.closeGaps() }
            }
            .help("A gap: the background shows, with the device out of the frame. ⌫ closes it")
            .accessibilityElement()
            .accessibilityLabel(String(format: "Gap, %.1f seconds", seconds))
            .accessibilityAction(named: "Delete Gap") { model.deleteGap(index) }
            .accessibilityAddTraits(model.selectedClip == index ? [.isButton, .isSelected] : .isButton)
    }

    private var clip: some View {
        Rectangle()
            .fill(Color.clear)
            .contentShape(Rectangle())
            .overlay {
                if model.selectedClip == index {
                    // Accent, not white: recordings of light screens would hide a white outline.
                    RoundedRectangle(cornerRadius: TimelineMetrics.radius, style: .continuous)
                        .strokeBorder(Color.accentColor, lineWidth: 2)
                        .background(RoundedRectangle(cornerRadius: TimelineMetrics.radius, style: .continuous).fill(Color.accentColor.opacity(0.12)))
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
                guard !model.refuseLocked(.video) else { return }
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
                if label != "Freeze" {
                    // The clip stays where it is and as long; the moment of the recording it shows moves.
                    Menu("Slip") {
                        ForEach([-1.0, -0.25, 0.25, 1.0], id: \.self) { d in
                            Button(d < 0 ? String(format: "Show %g s Earlier", -d) : String(format: "Show %g s Later", d)) {
                                model.slipClip(index, by: d)
                            }
                            .disabled(model.slipPreview(index, by: d) == nil)
                        }
                    }
                    .help("Show an earlier or later moment of the recording in this clip, without moving anything (⌥-drag the clip)")
                }
                Menu("Move to Track") {
                    ForEach(model.deviceRows.filter { !$0[0].isFaceCam }, id: \.[0].row) { row in
                        Button("Device \(model.deviceNumber(row[0].id)): \(model.trackTitle(model.rowLeader(row[0].id) ?? row[0]))") {
                            model.moveVideoClipToRow(index, row: row[0].row)
                        }
                    }
                    Divider()
                    Button("New Track") { model.moveVideoClipToRow(index, row: nil) }
                }
                .disabled(model.cantMoveVideoClipToRow(index) != nil)
                .help(model.cantMoveVideoClipToRow(index) ?? "Play this clip on another device, at the same time; Device 1 leaves a gap")
                Button("Delete, Leaving a Gap  (⌫)", role: .destructive) {
                    model.selectedClip = index
                    model.deleteClipLeavingGap()
                }
                .disabled(!model.canDeleteClip)
                Button("Ripple Delete  (⇧⌫)", role: .destructive) {
                    model.selectedClip = index
                    model.deleteClipAtPlayhead()
                }
                .disabled(!model.canDeleteClip)
                if model.hasGaps { Button("Close Gaps in Track") { model.closeGaps() } }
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
            .accessibilityAction { model.selectedClip = index }
            .accessibilityLabel("Clip \(index + 1)\(recording.map { ", " + $0 } ?? "")\(label.map { ", " + $0 } ?? "")")
            .accessibilityAddTraits(model.selectedClip == index ? [.isButton, .isSelected] : .isButton)
    }

    /// One chip: what the clip is, how long it plays and its speed, instead of badges over its frames.
    private var badges: some View {
        ClipChip(name: recording ?? (split ? "Clip \(index + 1)" : model.input?.deletingPathExtension().lastPathComponent),
                 seconds: seconds, speed: label)
    }
}

/// Diagonal hatching on the track's own colour: empty time.
struct GapFill: View {
    var body: some View {
        RoundedRectangle(cornerRadius: TimelineMetrics.radius, style: .continuous)
            .fill(Color(nsColor: .controlBackgroundColor))
            .overlay {
                Canvas { ctx, size in
                    var p = Path()
                    var x = -size.height
                    while x < size.width {
                        p.move(to: CGPoint(x: x, y: size.height))
                        p.addLine(to: CGPoint(x: x + size.height, y: 0))
                        x += 8
                    }
                    ctx.stroke(p, with: .color(.secondary.opacity(0.35)), lineWidth: 1)
                }
                .clipShape(RoundedRectangle(cornerRadius: TimelineMetrics.radius, style: .continuous))
            }
            .overlay {
                RoundedRectangle(cornerRadius: TimelineMetrics.radius, style: .continuous)
                    .strokeBorder(Color.secondary.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
    }
}

/// A clip's name, length and speed (or Freeze) in one pill at its top-left corner. In a short
/// clip it gives up the name, then the length, rather than spilling over the next clip.
struct ClipChip: View {
    let name: String?
    let seconds: Double
    let speed: String?
    /// The icon before the name, and its colour (a device track's link shows in the accent).
    var symbol = "film"
    var symbolTint: Color = .white
    /// Small icons after the rest (a device track's rotations, or that it's hidden).
    var marks: [String] = []
    /// Room on the left: the trim handle and a transition's badge on a clip, a poster on a device track.
    var leading: CGFloat = 12

    var body: some View {
        ViewThatFits(in: .horizontal) {
            pill(name: name, length: true)
            pill(name: nil, length: true)
            pill(name: nil, length: false)
            Color.clear.frame(width: 0, height: 0)
        }
        .padding(.leading, leading)
        .padding(.trailing, 4)
        .padding(.top, 4)
        .allowsHitTesting(false)
    }

    @ViewBuilder private func pill(name: String?, length: Bool) -> some View {
        if name == nil && !length && speed == nil {
            Color.clear.frame(width: 0, height: 0)
        } else {
            HStack(spacing: 5) {
                if let name {
                    Image(systemName: symbol).font(.system(size: 9, weight: .semibold)).foregroundStyle(symbolTint)
                    Text(name).lineLimit(1)
                }
                if length { Text(Self.length(seconds)).monospacedDigit().foregroundStyle(.white.opacity(0.7)) }
                if let speed { Text(speed).fontWeight(.semibold).foregroundStyle(.yellow) }
                ForEach(marks, id: \.self) { m in
                    Image(systemName: m).font(.system(size: 9, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
                }
            }
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(.black.opacity(0.72)))
            .fixedSize()
        }
    }

    static func length(_ s: Double) -> String {
        s < 60 ? String(format: "%.1fs", s) : formatTime(s)
    }
}

/// A lane per kind of audio, or one empty lane with a way to add some.
struct AudioTrack: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    let scale: TimelineScale

    /// Lanes that have clips, in order.
    static func lanes(_ model: AppModel) -> [AudioLane] {
        AudioLane.allCases.filter { lane in model.audio.clips.contains { $0.lane == lane } }
    }

    /// Height of the lanes (one empty lane when there's no audio yet).
    static func height(_ model: AppModel) -> CGFloat {
        let n = CGFloat(max(lanes(model).count, 1))
        return n * TimelineMetrics.audioHeight + (n - 1) * TimelineMetrics.eventGap
    }

    var body: some View {
        let h = TimelineMetrics.audioHeight
        VStack(alignment: .leading, spacing: TimelineMetrics.eventGap) {
            ForEach(Self.lanes(model), id: \.self) { lane in
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: TimelineMetrics.radius, style: .continuous).fill(Color.primary.opacity(0.04)).frame(width: scale.width, height: h)
                    ForEach(model.audio.clips.filter { $0.lane == lane }) { clip in
                        AudioClipBar(clip: clip, preview: preview, scale: scale)
                    }
                    .opacity(model.isOff(TrackLane(lane)) ? 0.4 : 1)
                    .allowsHitTesting(!model.isLocked(TrackLane(lane)))
                }
                .frame(width: scale.width, height: h, alignment: .topLeading)
            }
            if Self.lanes(model).isEmpty {
                // No audio yet: one quiet lane that says how to add some.
                Menu {
                    Button("Music…") { model.addAudio(lane: .music) }
                    Button("Voice-over…") { model.addAudio(lane: .voice) }
                    Button("Sound…") { model.addAudio(lane: .effects) }
                } label: {
                    Label("Add music, a voice-over or a sound", systemImage: "plus")
                        .font(.system(size: 11))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .foregroundStyle(.secondary)
                .padding(.leading, 4)
                .frame(width: scale.width, height: h, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: TimelineMetrics.radius, style: .continuous).fill(Color.primary.opacity(0.04)))
                .disabled(model.input == nil)
                .help("Music plays under the whole video; a voice-over or a sound starts at the playhead")
            }
        }
        .frame(width: scale.width, alignment: .leading)
    }
}

/// One audio clip: its waveform and fades. Drag to move; drag an edge to trim; right-click for more.
private struct AudioClipBar: View {
    @Environment(AppModel.self) private var model
    let clip: AudioClip
    let preview: PreviewController
    let scale: TimelineScale
    /// Live drag: how far the start or edges have moved (seconds), applied on release.
    @State private var dragMove: Double?
    @State private var dragLead: Double?
    @State private var dragTail: Double?

    private var colour: Color {
        // One green for all audio: the lane's label says which kind it is.
        Color(red: 0.25, green: 0.72, blue: 0.42)
    }

    var body: some View {
        let h = TimelineMetrics.audioHeight
        let len = model.length(of: clip)
        let shownLen = max(0.05, len - (dragLead ?? 0) + (dragTail ?? 0))
        let start = clip.start + (dragMove ?? 0) + (dragLead ?? 0)
        let width = max(6, scale.x(shownLen))
        let selected = model.isSelected(.audio(clip.id))
        ZStack(alignment: .leading) {
            // Tinted like the bars above: a wash of green, the waveform in it.
            RoundedRectangle(cornerRadius: TimelineMetrics.radius, style: .continuous).fill(Color(nsColor: .windowBackgroundColor))
            RoundedRectangle(cornerRadius: TimelineMetrics.radius, style: .continuous).fill(colour.opacity(selected ? 0.36 : 0.22))
            Waveform(peaks: model.audioPeaks[clip.url] ?? [], from: clip.sourceIn + (dragLead ?? 0) * clip.rate, seconds: shownLen * clip.rate,
                     loop: clip.loop, fileLength: model.audioLengths[clip.url] ?? 0)
                .foregroundStyle(colour.opacity(0.7))
                .padding(.vertical, 3)
            // The music's beat: a tick on every beat, a taller one where each bar starts.
            if clip.lane == .music, dragMove == nil, dragLead == nil, dragTail == nil, model.beatGrids[clip.url] != nil {
                let beats = model.beats(of: clip), bars = Set(model.beats(of: clip, bars: true).map { Int(($0 * 1000).rounded()) })
                Canvas { ctx, size in
                    for t in beats {
                        let x = scale.x(t - clip.start)
                        let bar = bars.contains(Int((t * 1000).rounded()))
                        let h = bar ? size.height : size.height * 0.35
                        ctx.fill(Path(CGRect(x: x - 0.5, y: size.height - h, width: 1, height: h)),
                                 with: .color(.primary.opacity(bar ? 0.45 : 0.25)))
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            // Fades as darkened ramps at the ends.
            if clip.fadeIn > 0 {
                LinearGradient(colors: [.black.opacity(0.3), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: min(width, scale.x(clip.fadeIn)))
            }
            if clip.fadeOut > 0 {
                LinearGradient(colors: [.clear, .black.opacity(0.3)], startPoint: .leading, endPoint: .trailing)
                    .frame(width: min(width, scale.x(clip.fadeOut)))
                    .offset(x: width - min(width, scale.x(clip.fadeOut)))
            }
            // As on the other bars: too short for a word, the waveform alone (the name's in the tooltip).
            if width >= 72 {
                Text(clip.name + (clip.loop ? " ↻" : ""))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .padding(.leading, 7)
            }
        }
        .frame(width: width, height: h)
        .clipShape(RoundedRectangle(cornerRadius: TimelineMetrics.radius, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: TimelineMetrics.radius, style: .continuous).strokeBorder(selected ? Color.accentColor : colour.opacity(0.6), lineWidth: selected ? 2 : 1) }
        .overlay(alignment: .leading) { edge(leading: true) }
        .overlay(alignment: .trailing) { edge(leading: false) }
        .offset(x: scale.x(preview.trimStart + start))
        .onTapGesture {
            if !NSEvent.modifierFlags.intersection([.shift, .command]).isEmpty {
                model.toggleInSelection(.audio(clip.id))
            } else {
                model.select(.audio(clip.id))
            }
        }
        .gesture(DragGesture(minimumDistance: 4)
            .onChanged { v in dragMove = snappedMove(v.translation.width) }
            .onEnded { v in
                let d = snappedMove(v.translation.width)
                dragMove = nil
                model.updateAudio(clip.id) { $0.start += d }
            })
        .contextMenu {
            Toggle("Loop to the End", isOn: Binding(get: { clip.loop }, set: { v in model.updateAudio(clip.id) { $0.loop = v; $0.duration = nil } }))
            if preview.hasRecordingAudio {
                Toggle("Lower Under Recording Sound", isOn: Binding(get: { clip.duck }, set: { v in model.updateAudio(clip.id) { $0.duck = v } }))
            }
            Menu("Move to Lane") {
                ForEach(AudioLane.allCases, id: \.self) { lane in
                    Button(lane.title) { model.updateAudio(clip.id) { $0.lane = lane } }.disabled(lane == clip.lane)
                }
            }
            Button("Split at Playhead") {
                model.selectedAudio = clip.id
                if !model.splitAudioAtPlayhead(only: clip.id) {
                    model.notify("Move the playhead onto “\(clip.name)” to split it.")
                }
            }
            Button("Put on Every Tap") { model.placeOnEveryTap(clip.id) }
                .disabled(model.editedTouches.tracks.isEmpty)
            Divider()
            Button("Copy") { model.select(.audio(clip.id)); model.copyTimelineSelection() }
            Button("Duplicate") { model.select(.audio(clip.id)); model.duplicateTimelineSelection() }
            Button("Delete", role: .destructive) { model.removeAudio(clip.id) }
        }
        .help("\(clip.name): drag to move, drag an edge to trim, right-click for more")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(clip.lane.title): \(clip.name)")
        .accessibilityAddTraits(.isButton)
    }

    /// How far a drag moves the clip, with its start snapping to the playhead and the taps.
    private func snappedMove(_ dx: CGFloat) -> Double {
        let t0 = preview.trimStart
        let raw = clip.start + scale.seconds(dx)
        let targets = [0, preview.time - t0] + model.tapTimes.map { $0 - t0 }
        let upper = max(0, model.outputLength - 0.1)
        let target = min(upper, max(0, scale.snap(raw, to: targets)))
        return target - clip.start
    }

    /// Maximum length this clip can extend to without running past a non-looping audio file.
    private var maxTrimLength: Double {
        guard !clip.loop, let fileLen = model.audioLengths[clip.url], fileLen > 0 else { return .infinity }
        return max(0.1, (fileLen - clip.sourceIn) / clip.rate)
    }

    /// A grab strip on an edge: the start trims into the file; the end sets the clip's length.
    private func edge(leading: Bool) -> some View {
        Rectangle().fill(Color.white.opacity(0.001)).frame(width: 7)
            .hoverCursor(.resizeLeftRight)
            .highPriorityGesture(DragGesture(minimumDistance: 1)
                .onChanged { v in
                    let len = model.length(of: clip)
                    let d = scale.seconds(v.translation.width)
                    if leading {
                        dragLead = max(-min(clip.start, clip.sourceIn / clip.rate), min(d, len - 0.1))
                    } else {
                        let clampedLen = min(maxTrimLength, max(0.1, len + d))
                        dragTail = clampedLen - len
                    }
                }
                .onEnded { v in
                    let d = scale.seconds(v.translation.width)
                    let len = model.length(of: clip)
                    let limit = maxTrimLength
                    dragLead = nil
                    dragTail = nil
                    model.updateAudio(clip.id) { c in
                        if leading {
                            let dd = max(-min(c.start, c.sourceIn / c.rate), min(d, len - 0.1))
                            c.start += dd
                            c.sourceIn += dd * c.rate
                            c.duration = len - dd
                        } else {
                            c.duration = min(limit, max(0.1, len + d))
                        }
                    }
                })
    }
}

/// An audio file's peaks over a span of it (repeating when it loops), as a mirrored waveform.
private struct Waveform: View {
    let peaks: [Float]
    let from: Double
    let seconds: Double
    let loop: Bool
    let fileLength: Double
    let perSecond: Double = 40

    var body: some View {
        Canvas { ctx, size in
            guard !peaks.isEmpty, seconds > 0, size.width > 1 else { return }
            let mid = size.height / 2
            var path = Path()
            let step: CGFloat = 2
            var x: CGFloat = 0
            while x < size.width {
                var t = from + Double(x / size.width) * seconds
                if loop, fileLength > 0.1, t >= fileLength { t = from + (t - from).truncatingRemainder(dividingBy: max(0.1, fileLength - from)) }
                let i = Int(t * perSecond)
                let v = i >= 0 && i < peaks.count ? CGFloat(peaks[i]) : 0
                let hh = max(0.5, v * mid)
                path.addRect(CGRect(x: x, y: mid - hh, width: step - 0.5, height: hh * 2))
                x += step
            }
            ctx.fill(path, with: .foreground)
        }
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

/// The Blade tool over the video: a red line where the cut would go, a click makes it.
private struct BladeLayer: View {
    let scale: TimelineScale
    let height: CGFloat
    let cut: (Double) -> Void
    @State private var x: CGFloat?

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
                .frame(width: scale.width, height: height)
                .contentShape(Rectangle())
                .onContinuousHover(coordinateSpace: .local) { phase in
                    switch phase {
                    case .active(let p): x = p.x; NSCursor.crosshair.set()
                    case .ended: x = nil; NSCursor.arrow.set()
                    }
                }
                .onTapGesture(coordinateSpace: .local) { p in cut(scale.t(p.x)) }
                .help("Click to cut the clip here (B or Esc to stop)")
                .accessibilityLabel("Blade")
            if let x {
                Rectangle().fill(Color.red).frame(width: 2, height: height + 8)
                    .offset(x: x - 1, y: -4)
                    .allowsHitTesting(false)
            }
        }
    }
}
