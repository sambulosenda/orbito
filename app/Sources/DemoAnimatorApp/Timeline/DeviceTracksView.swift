import AnimatorKit
import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Extra 3D device tracks stacked directly under the primary video track on the timeline.
/// Each track has its own filmstrip bar that can be clicked to select, dragged horizontally to
/// shift when it appears, or trimmed at either edge.
struct DeviceTracksView: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    let scale: TimelineScale

    static let rowHeight: CGFloat = 44

    static func height(_ model: AppModel) -> CGFloat {
        let n = model.deviceRows.count
        guard n > 0 else { return 0 }
        return CGFloat(n) * rowHeight + CGFloat(n - 1) * TimelineMetrics.eventGap
    }

    var body: some View {
        if !model.extraTracks.isEmpty {
            VStack(alignment: .leading, spacing: TimelineMetrics.eventGap) {
                ForEach(model.deviceRows, id: \.[0].row) { clips in
                    DeviceRow(clips: clips, preview: preview, scale: scale)
                        // The row of the clip in hand draws over the others, so it shows as it's dragged across them.
                        .zIndex(clips.contains { model.isSelected(.deviceTrack($0.id)) } ? 1 : 0)
                }
            }
            .frame(width: scale.width, alignment: .topLeading)
        }
    }
}

/// One device's row: its clips, one after another, on a lane.
private struct DeviceRow: View {
    let clips: [DeviceTrack]
    let preview: PreviewController
    let scale: TimelineScale

    var body: some View {
        let h = DeviceTracksView.rowHeight
        ZStack(alignment: .topLeading) {
            // Subtle lane backdrop so timing shifts read clearly across the timeline.
            RoundedRectangle(cornerRadius: TimelineMetrics.radius, style: .continuous)
                .fill(Color.primary.opacity(0.04))
                .frame(width: scale.width, height: h)
            ForEach(Array(clips.enumerated()), id: \.element.id) { i, clip in
                DeviceTrackRow(track: clip,
                               prevEnd: i > 0 ? clips[i - 1].start + clips[i - 1].duration : nil,
                               nextStart: i + 1 < clips.count ? clips[i + 1].start : nil,
                               preview: preview, scale: scale)
            }
        }
        .frame(width: scale.width, height: h, alignment: .topLeading)
        .coordinateSpace(.named("deviceTrackRow"))
    }
}

private struct DeviceTrackRow: View {
    @Environment(AppModel.self) private var model
    let track: DeviceTrack
    /// Where the clip before it on the row ends and the one after starts: it stays between them.
    let prevEnd: Double?
    let nextStart: Double?
    let preview: PreviewController
    let scale: TimelineScale

    @State private var moveOrigin: Double?
    /// How far the clip is dragged up or down: a row's height or more moves it to that row.
    @State private var dragY: CGFloat = 0
    @State private var trimEdge: (leading: Bool, start: Double, duration: Double, sourceIn: Double)?

    /// A screenshot has no frames to trim into: its leading edge only changes when it appears.
    private var isStill: Bool {
        UTType(filenameExtension: track.url.pathExtension)?.conforms(to: .image) ?? false
    }

    private var selected: Bool { model.isSelected(.deviceTrack(track.id)) }
    /// A device track's bar colour: a quiet slate, apart from the bars of moves and overlays.
    static let tint = Color(red: 0.32, green: 0.38, blue: 0.52)
    private var height: CGFloat { DeviceTracksView.rowHeight }

    var body: some View {
        let x0 = scale.x(track.start)
        let w = max(24, scale.x(track.start + track.duration) - x0)
        let r = TimelineMetrics.radius
        let poster = preview.extraPosters[track.id] ?? preview.extraFilmstrips[track.id]?.first
        // The poster at the bar's height, as wide as its shape makes it (never more than half the bar).
        let posterWidth: CGFloat = poster.map { min(w * 0.5, height * CGFloat($0.width) / CGFloat(max(1, $0.height))) } ?? 0

        ZStack(alignment: .topLeading) {
            Color.clear.frame(width: scale.width, height: height).allowsHitTesting(false)

            ZStack(alignment: .topLeading) {
                // A solid bar with the recording's first frame at its start: calmer than a second
                // wall of frames under Device 1's, and the chip says what it is.
                ZStack(alignment: .leading) {
                    Rectangle().fill(Self.tint.opacity(track.hidden ? 0.22 : 0.55))
                    if let poster {
                        Image(decorative: poster, scale: 1)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: posterWidth, height: height)
                            .clipped()
                            .opacity(track.hidden ? 0.35 : 1)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: r, style: .continuous))

                // Its name, length and state in the same chip as a video clip's.
                ClipChip(name: track.name, seconds: track.duration, speed: nil,
                         symbol: track.isFaceCam ? "person.crop.circle" : track.linked ? "link" : "iphone.gen3",
                         symbolTint: track.linked ? Color.accentColor : .white,
                         marks: (track.rotationMarkers.isEmpty ? [] : ["rotate.right"]) + (track.hidden ? ["eye.slash.fill"] : []),
                         leading: posterWidth + 6)

                // Its own cuts (split, deleted, sped-up or frozen parts).
                ForEach(model.deviceTrackCuts(track), id: \.self) { t in
                    Rectangle().fill(Color.black.opacity(0.7))
                        .frame(width: 2, height: height)
                        .offset(x: scale.x(t) - x0 - 1)
                        .allowsHitTesting(false)
                }

                // Border & selection highlight.
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .strokeBorder(selected ? Color.accentColor : Color.white.opacity(0.24), lineWidth: selected ? 2 : 1)

                // Trim handles on leading and trailing edges.
                edgeHandle(leading: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                edgeHandle(leading: false)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(width: w, height: height)
            // Hit area and gestures go on the bar before it's offset: a content shape added after
            // .offset stays at the unshifted frame, so clicks would land on the empty lane at 0.
            .contentShape(Rectangle())
            .onTapGesture {
                model.select(.deviceTrack(track.id))
            }
            .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .named("deviceTrackRow"))
                .onChanged { v in
                    if moveOrigin == nil {
                        model.checkpoint()
                        preview.pause()
                        model.select(.deviceTrack(track.id))
                        moveOrigin = track.start
                    }
                    guard let origin = moveOrigin, let i = model.extraTracks.firstIndex(where: { $0.id == track.id }) else { return }
                    let raw = max(0, origin + scale.seconds(v.translation.width))
                    let snapped = scale.snap(raw, to: [0, preview.time, preview.trimStart, preview.primaryDuration]
                        + [prevEnd, nextStart.map { $0 - track.duration }].compactMap { $0 })
                    let hi = nextStart.map { $0 - track.duration } ?? .infinity
                    model.extraTracks[i].start = max(prevEnd ?? 0, min(hi, snapped))
                    dragY = track.isFaceCam ? 0 : v.translation.height
                }
                .onEnded { v in
                    moveOrigin = nil
                    dragY = 0
                    dropOnRow(by: v.translation.height)
                })
            .contextMenu {
                Button(track.linked ? "Unlink from Device Group" : "Link to Device Group") {
                    model.toggleDeviceTrackLinked(track.id)
                }
                Button(track.hidden ? "Show Device Track" : "Hide Device Track") {
                    model.toggleDeviceTrackHidden(track.id)
                }
                Button("Add Rotation Marker at Playhead") {
                    model.addExtraTrackRotation(track.id)
                }
                if !track.isFaceCam {
                    Button("Add Clip After…") { model.chooseClip(after: track.id) }
                }
                Divider()
                Button("Duplicate Device Track") {
                    model.duplicateDeviceTrack(track.id)
                }
                if !track.isFaceCam {
                    Menu("Move to Track") {
                        ForEach(model.rowsToMoveTo(track.id), id: \.id) { row in
                            Button(row.title) { model.moveDeviceClip(track.id, toRow: row.id) }
                        }
                        Button("Device 1") { model.moveDeviceClipToVideo(track.id) }
                            .disabled(model.cantMoveDeviceClipToVideo(track.id) != nil)
                        if model.clipsInRow(of: track.id) > 1 {
                            Divider()
                            Button("New Track") { model.moveDeviceClipToNewTrack(track.id) }
                        }
                    }

                    Button("Insert Clip at Playhead…") { model.chooseClipsToInsert(row: track.id) }
                    Button("Split Clip at Playhead") { model.splitDeviceClip(track.id, at: preview.time) }
                        .disabled(preview.time <= track.start + 0.05 || preview.time >= track.start + track.duration - 0.05)
                }
                if model.clipsInRow(of: track.id) > 1 {
                    Button("Delete, Leaving a Gap  (⌫)", role: .destructive) { model.removeDeviceTrack(track.id) }
                    Button("Ripple Delete  (⇧⌫)", role: .destructive) { model.rippleDeleteDeviceClip(track.id) }
                    if model.rowHasGaps(track.id) { Button("Close Gaps in Track") { model.closeGapsInRow(track.id) } }
                } else {
                    Button("Delete Device Track", role: .destructive) { model.removeDeviceTrack(track.id) }
                }
            }
            .offset(x: x0, y: dragY)
            .shadow(color: .black.opacity(abs(dragY) > 4 ? 0.45 : 0), radius: 8, y: 4)
            // Locked: not to be selected, moved, trimmed or right-clicked until unlocked.
            .allowsHitTesting(!model.isLocked(deviceTrack: track.id))
        }
        .frame(width: scale.width, height: height, alignment: .topLeading)
    }

    /// Dropped a row or more up or down: onto that device's row; below the last, a new track.
    private func dropOnRow(by dy: CGFloat) {
        guard !track.isFaceCam else { return }
        let pitch = DeviceTracksView.rowHeight + TimelineMetrics.eventGap
        let steps = Int((dy / pitch).rounded())
        guard steps != 0 else { return }
        let rows = model.deviceRows.map { $0[0].row }
        guard let here = rows.firstIndex(of: track.row) else { return }
        let to = here + steps
        if to >= rows.count {
            model.moveDeviceClipToNewTrack(track.id)
        } else if to >= 0, !(model.extraTracks.first { $0.row == rows[to] }?.isFaceCam ?? true) {
            model.moveDeviceClip(track.id, toRow: rows[to])
        }
    }

    private func edgeHandle(leading: Bool) -> some View {
        Rectangle()
            .fill(Color.clear)
            .frame(width: 8, height: height)
            .contentShape(Rectangle())
            .hoverCursor(.resizeLeftRight)
            .highPriorityGesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("deviceTrackRow"))
                .onChanged { v in
                    if trimEdge == nil {
                        model.checkpoint()
                        preview.pause()
                        model.select(.deviceTrack(track.id))
                        trimEdge = (leading, track.start, track.duration, track.sourceIn)
                    }
                    guard let o = trimEdge, let i = model.extraTracks.firstIndex(where: { $0.id == track.id }) else { return }
                    let dt = scale.seconds(v.translation.width)
                    if o.leading {
                        // A recording's leading edge trims into it (as an audio clip's does), so it
                        // can't reach back before the file's first frame.
                        let earliest = min(o.start - (prevEnd ?? 0), isStill ? o.start : min(o.start, o.sourceIn))
                        let delta = min(o.duration - 0.25, max(-earliest, dt))
                        model.extraTracks[i].start = o.start + delta
                        model.extraTracks[i].duration = max(0.25, o.duration - delta)
                        if !isStill { model.extraTracks[i].sourceIn = max(0, o.sourceIn + delta) }
                    } else {
                        let room = nextStart.map { $0 - o.start } ?? .infinity
                        let maxDur = min(room, max(preview.duration, preview.extraMediaDurations[track.id] ?? 60))
                        model.extraTracks[i].duration = min(maxDur, max(0.25, o.duration + dt))
                    }
                }
                .onEnded { _ in trimEdge = nil })
    }
}
