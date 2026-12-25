import AnimatorKit
import AVFoundation
import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Multi-device, linked groups & mid-clip rotation actions

extension AppModel {
    /// The extra tracks that are devices in the scene (not face cams).
    var deviceTracks: [DeviceTrack] { extraTracks.filter { !$0.isFaceCam } }

    var hasMultipleDevices: Bool { !deviceTracks.isEmpty }

    /// A device track's number as the app shows it (Device 1 is the recording), face cams not counted.
    /// Device 2, 3…: by row (a row's clips are one device).
    func deviceNumber(_ id: UUID) -> Int {
        let row = extraTracks.first { $0.id == id }?.row ?? id
        return (deviceRows.filter { !$0[0].isFaceCam }.firstIndex { $0[0].row == row } ?? 0) + 2
    }

    /// The device tracks' rows, top to bottom, each its clips in time order.
    var deviceRows: [[DeviceTrack]] {
        var order: [UUID] = []
        var rows: [UUID: [DeviceTrack]] = [:]
        for t in extraTracks {
            if rows[t.row] == nil { order.append(t.row) }
            rows[t.row, default: []].append(t)
        }
        return order.map { rows[$0]!.sorted { $0.start < $1.start } }
    }

    /// A row's first clip: it holds the row's name and lock.
    func rowLeader(_ id: UUID) -> DeviceTrack? {
        guard let row = extraTracks.first(where: { $0.id == id })?.row else { return nil }
        return extraTracks.first { $0.id == row } ?? extraTracks.first { $0.row == row }
    }

    func clipsInRow(of id: UUID) -> Int {
        guard let row = extraTracks.first(where: { $0.id == id })?.row else { return 0 }
        return extraTracks.filter { $0.row == row }.count
    }

    var allDevicesLinked: Bool { !deviceTracks.isEmpty && deviceTracks.allSatisfy(\.linked) }

    /// Asks for a video of the presenter and adds it as a face cam: a bubble in the corner, over
    /// everything, from the start of the video, its sound on the Voice row.
    func chooseFaceCam() {
        guard input != nil else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie, .video, .mpeg4Movie, .quickTimeMovie]
        panel.message = "Choose a video of yourself to show as a face cam"
        if panel.runModal() == .OK, let url = panel.url { addFaceCam(url) }
    }

    func addFaceCam(_ url: URL) {
        guard input != nil else { return }
        Task {
            guard let info = try? await ClipCheck.info(url) else {
                notify("Couldn't read \(url.lastPathComponent) as a video.")
                return
            }
            let length = max(0.5, preview.trimEnd - preview.trimStart)
            var track = DeviceTrack(name: "Face Cam", url: url, duration: min(info.duration, length), start: preview.trimStart)
            track.face = FaceCam()
            track.linked = false
            checkpoint()
            extraTracks.append(track)
            // Its sound with it, as a voice: the presenter speaking.
            let sound = (try? await AVURLAsset(url: url).loadTracks(withMediaType: .audio).isEmpty == false) ?? false
            if sound {
                var voice = AudioClip(url: url, lane: .voice, start: 0)
                voice.volume = 1
                voice.duration = track.duration
                audio.clips.append(voice)
                loadAudioInfo(url)
            }
            switchMode(to: .edit)
            selection = .deviceTrack(track.id)
            showInspector = true
        }
    }

    func binding(deviceTrack id: UUID) -> Binding<DeviceTrack>? {
        guard let current = extraTracks.first(where: { $0.id == id }) else { return nil }
        return Binding(
            get: { self.extraTracks.first { $0.id == id } ?? current },
            set: { v in
                if let i = self.extraTracks.firstIndex(where: { $0.id == id }) {
                    self.extraTracks[i] = v
                }
            }
        )
    }

    func binding(rotation id: UUID) -> Binding<DeviceRotation>? {
        guard let current = rotationMarkers.first(where: { $0.id == id }) else { return nil }
        return Binding(
            get: { self.rotationMarkers.first { $0.id == id } ?? current },
            set: { v in
                if let i = self.rotationMarkers.firstIndex(where: { $0.id == id }) {
                    self.rotationMarkers[i] = v
                }
            }
        )
    }

    func binding(fold id: UUID) -> Binding<DeviceFold>? {
        guard let current = foldMarkers.first(where: { $0.id == id }) else { return nil }
        return Binding(
            get: { self.foldMarkers.first { $0.id == id } ?? current },
            set: { v in
                if let i = self.foldMarkers.firstIndex(where: { $0.id == id }) {
                    self.foldMarkers[i] = v
                }
            }
        )
    }

    /// Adds a smooth fold transition keyframe at the playhead for a foldable iPhone Duo.
    /// Automatically toggles between Open and Closed (or steps through poses) for instant results.
    func addFoldMarker(pose: DuoPose? = nil, foldDeg: Float? = nil) {
        guard input != nil, !refuseLocked(.rotation) else { return }
        checkpoint()
        if style.deviceSize != .duo { style.deviceSize = .duo }
        let at = max(0, min(preview.time, preview.duration))
        let prev = foldMarkers.filter { $0.at <= at }.sorted { $0.at < $1.at }.last?.pose ?? style.duoPose
        let targetPose = pose ?? (prev == .closed ? .open : prev == .open ? .closed : .open)
        let marker = DeviceFold(at: at, pose: targetPose, foldDeg: foldDeg ?? targetPose.defaultFoldDeg, duration: 0.75)
        foldMarkers.append(marker)
        foldMarkers.sort { $0.at < $1.at }
        switchMode(to: .edit)
        selection = .fold(marker.id)
        showInspector = true
    }

    /// Adds a lid key at the playhead for a laptop: shut if the lid is open there, open if shut.
    func addLidMarker(degrees: Float? = nil) {
        guard input != nil, !refuseLocked(.rotation) else { return }
        checkpoint()
        let at = max(0, min(preview.time, preview.duration))
        let before = foldMarkers.filter { $0.isLid && $0.at <= at }.sorted { $0.at < $1.at }.last?.foldDeg
        // (With none before it, the lid is open at the playhead unless it's still opening as the laptop enters.)
        let open = before ?? ((style.lidIntro && at - preview.trimStart < 0.3) ? 0 : DeviceFold.lidRestDeg)
        let marker = DeviceFold(lidAt: at, degrees: degrees ?? (open <= 1 ? DeviceFold.lidRestDeg : 0))
        foldMarkers.append(marker)
        foldMarkers.sort { $0.at < $1.at }
        switchMode(to: .edit)
        selection = .fold(marker.id)
        showInspector = true
    }

    func removeFoldMarker(_ id: UUID) {
        guard foldMarkers.contains(where: { $0.id == id }) else { return }
        checkpoint()
        foldMarkers.removeAll { $0.id == id }
        if case .fold(id) = selection { selection = nil }
        alsoSelected.removeAll { $0 == .fold(id) }
    }

    func chooseOuterVideo() {
        guard input != nil else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Self.clipTypes
        panel.message = "Choose an outer cover screen recording or screenshot for iPhone Duo"
        if panel.runModal() == .OK, let url = panel.url {
            checkpoint()
            outerVideo = url
            outerVideoOffset = 0
        }
    }

    func clearOuterVideo() {
        guard outerVideo != nil else { return }
        checkpoint()
        outerVideo = nil
        outerVideoOffset = 0
        if selection == .cover { selection = nil }
        alsoSelected.removeAll { $0 == .cover }
    }

    /// The stretches of the timeline where a foldable's cover screen faces out: where it's shut,
    /// or folded back past halfway (the tent). From the pose it rests in and its folds.
    var coverInView: [ClosedRange<Double>] {
        let end = max(preview.duration, 0.01)
        var out: [ClosedRange<Double>] = []
        var showing = style.duoFoldDeg < 90, from = 0.0
        for fold in liveFolds.sorted(by: { $0.at < $1.at }) where fold.at < end {
            let next = fold.foldDeg < 90
            guard next != showing else { continue }
            // It's in view through the fold away from it, and from the start of the fold to it.
            let at = max(0, next ? fold.at : min(end, fold.at + fold.duration))
            if showing, at > from { out.append(from...at) }
            showing = next
            from = at
        }
        if showing, end > from { out.append(from...end) }
        return out
    }

    func chooseDeviceTrack() {
        guard input != nil else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Self.clipTypes
        panel.allowsMultipleSelection = true
        panel.message = "Choose a recording or screenshot to add as another 3D device"
        if panel.runModal() == .OK {
            addDeviceTracks(panel.urls)
        }
    }

    /// Prompts for a companion phone recording or screenshot and docks it immediately onto the 3D desk
    /// alongside the primary device in the Ecosystem Desk layout.
    func chooseCompanionDeviceForDesk() {
        guard input != nil else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Self.clipTypes
        panel.allowsMultipleSelection = false
        panel.message = "Choose a companion phone recording or screenshot to dock on the 3D desk"
        if panel.runModal() == .OK, let url = panel.url {
            addDeviceTracks([url], layout: .ecosystemDesk)
        }
    }

    func addDeviceTracks(_ urls: [URL], layout preferredLayout: MultiDeviceLayout? = nil) {
        guard input != nil, !urls.isEmpty else { return }
        Task {
            var created: [DeviceTrack] = []
            for url in urls {
                do {
                    created.append(try await makeDeviceTrack(url, index: extraTracks.count + created.count))
                } catch {
                    notify("Couldn't add \(url.lastPathComponent) as a device track.")
                }
            }
            guard !created.isEmpty else { return }
            checkpoint()
            let wasEmpty = deviceTracks.isEmpty
            extraTracks.append(contentsOf: created)
            let layout = preferredLayout ?? (wasEmpty ? .angledPair : activeLayout ?? .angledPair)
            applyLayoutWithoutCheckpoint(layout)
            if let last = created.last {
                switchMode(to: .edit)
                selection = .deviceTrack(last.id)
                showInspector = true
            }
            updateSummary()
        }
    }

    /// A new device for a recording or screenshot: hardware that matches its shape, a finish that
    /// tells it from the others (by `index`), the project's logo and style.
    func makeDeviceTrack(_ url: URL, index: Int) async throws -> DeviceTrack {
        let info = try await ClipCheck.info(url)
        var track = DeviceTrack(url: url, duration: info.duration, start: 0)
        if let loaded = try? await MediaInput.load(url, stillDuration: info.duration),
           let px = try? await loaded.pixelSize() {
            track.mediaAspect = loaded.displayAspect
            track.deviceSize = .hardware(pixels: px)
        }
        let colors = track.deviceSize.hasOwnFinishes ? track.deviceSize.colors : [.black, .silver, .burgundy, .glacier]
        track.deviceColor = colors[index % colors.count]
        track.deviceLogo = style.deviceLogo
        track.flat = style.flat
        return track
    }

    /// Clips to follow a row's last one, on its device (not yet added).
    func makeClips(_ urls: [URL], after id: UUID) async throws -> [DeviceTrack] {
        guard let lead = rowLeader(id), !lead.isFaceCam else { return [] }
        var end = extraTracks.filter { $0.row == lead.row }.map { $0.start + $0.duration }.max() ?? 0
        var made: [DeviceTrack] = []
        for url in urls {
            let info = try await ClipCheck.info(url)
            var t = DeviceTrack(url: url, duration: info.duration, start: end)
            t.takeDevice(of: lead)
            t.lane = lead.row
            made.append(t)
            end += info.duration
        }
        return made
    }

    /// Puts clips made by `makeClips` at the end of their row.
    func insertClips(_ made: [DeviceTrack]) {
        guard let row = made.first?.row else { return }
        let at = (extraTracks.lastIndex { $0.row == row } ?? extraTracks.count - 1) + 1
        extraTracks.insert(contentsOf: made, at: at)
    }

    func applyMultiDeviceLayout(_ layout: MultiDeviceLayout) {
        guard !deviceTracks.isEmpty else { return }
        checkpoint()
        applyLayoutWithoutCheckpoint(layout)
    }

    func applyLayoutWithoutCheckpoint(_ layout: MultiDeviceLayout) {
        var s = style
        var p = primaryPlacement
        // Devices only: a face cam keeps its corner. One per row, as long as the row: the rest of
        // a row follow its first.
        let rows = Dictionary(grouping: deviceTracks, by: \.row)
        func start(_ row: UUID) -> Double { rows[row]?.map(\.start).min() ?? 0 }
        func end(_ row: UUID) -> Double { rows[row]?.map { $0.start + $0.duration }.max() ?? 0 }
        var tracks = deviceTracks.filter { $0.lane == nil }
        for i in tracks.indices { tracks[i].duration = end(tracks[i].id) - start(tracks[i].id) }
        let primaryDur = preview.primaryDuration > 0 ? preview.primaryDuration : preview.duration
        fillAspects(&tracks)
        let visibleEnd = layout.apply(primaryDuration: primaryDur, primaryStyle: &s, primaryPlacement: &p, tracks: &tracks,
                                      frame: frameAspect, primaryAspect: shownAspect)
        style = s
        primaryPlacement = p
        primaryVisibleEnd = visibleEnd
        extraTracks = extraTracks.map { t in
            guard !t.isFaceCam, let lead = tracks.first(where: { $0.id == t.row }) else { return t }
            var t = t
            if t.id == lead.id { let d = t.duration; t = lead; t.duration = d }
            // The row comes and goes as one, its clips as far apart as they were.
            let own = rows[t.row]?.first { $0.id == t.id } ?? t
            t.start = lead.start + own.start - start(t.row)
            t.enter = own.start <= start(t.row) + 1e-6 ? lead.enter : nil
            t.leave = own.start + own.duration >= end(t.row) - 1e-6 ? lead.leave : nil
            return t
        }
        activeLayout = layout
        // The Sequence handoff slides Device 1 out at `primaryVisibleEnd` by itself (see
        // MultiDeviceLayout.handoffTransition); the video's own Leave stays the user's choice.
    }

    /// Asked before the video's shape changes from `old`, to be called after: arranges the devices
    /// again as `layout` has them in the new one. When each shows, how it comes and goes, and any
    /// turn given by hand stay as they are.
    func rearranging(_ layout: MultiDeviceLayout, from old: OutputAspect) -> () -> Void {
        let rows = deviceTracks.filter { $0.lane == nil }
        let (was, visibleEnd, before) = (style, primaryVisibleEnd, extraTracks)
        var (s, p, tracks) = (style, primaryPlacement, rows)
        fillAspects(&tracks)
        layout.apply(primaryDuration: preview.primaryDuration, primaryStyle: &s, primaryPlacement: &p, tracks: &tracks,
                     frame: frameAspect(of: old), primaryAspect: shownAspect)
        let turned = abs(was.deviceYawDeg - s.deviceYawDeg) > 0.1
        return { [self] in
            applyLayoutWithoutCheckpoint(layout)
            var now = style
            now.devicePitchDeg = was.devicePitchDeg
            if turned { now.deviceYawDeg = was.deviceYawDeg }
            if now != style { style = now }
            primaryVisibleEnd = visibleEnd
            extraTracks = extraTracks.map { t in
                var t = t
                if let own = before.first(where: { $0.id == t.id }) { (t.start, t.enter, t.leave) = (own.start, own.enter, own.leave) }
                guard let i = rows.firstIndex(where: { $0.id == t.id }) else { return t }
                (t.linked, t.pitchDeg) = (rows[i].linked, rows[i].pitchDeg)
                if abs(rows[i].yawDeg - tracks[i].yawDeg) > 0.1 { t.yawDeg = rows[i].yawDeg }
                return t
            }
        }
    }

    /// Whether the devices play one after another, as Sequence sets them.
    var playsInSequence: Bool {
        let rows = deviceTracks.filter { $0.lane == nil }
        guard primaryVisibleEnd != nil, !rows.isEmpty else { return false }
        return activeLayout == .sequence || rows.allSatisfy { !$0.linked && $0.start > 0 && $0.posX == 0 && $0.posY == 0 && $0.posZ == 0 }
    }

    /// Has every device there together from the start, after a Sequence.
    func leaveSequence() {
        primaryVisibleEnd = nil
        let first = Dictionary(uniqueKeysWithValues: deviceTracks.filter { $0.lane == nil }.map { ($0.id, $0.start) })
        extraTracks = extraTracks.map { t in
            guard !t.isFaceCam, let start = first[t.row] else { return t }
            var t = t
            t.start = max(0, t.start - start)
            (t.enter, t.leave) = (nil, nil)
            return t
        }
    }

    /// The output's width over its height.
    var frameAspect: Float { frameAspect(of: aspect) }

    private func frameAspect(of shape: OutputAspect) -> Float {
        let size = shape.size(.hd1080, custom: customSize)
        return Float(size.width) / Float(max(1, size.height))
    }

    /// The main recording's width over its height, as cropped.
    var shownAspect: Float? {
        guard input != nil else { return nil }
        let r = crop.rect
        return preview.displayAspect * r[2] / max(r[3], 1e-3)
    }

    /// Tracks from a project saved before they kept their recording's shape take it from the
    /// recording the preview has loaded.
    private func fillAspects(_ tracks: inout [DeviceTrack]) {
        for i in tracks.indices where tracks[i].mediaAspect == nil { tracks[i].mediaAspect = preview.extraMediaAspects[tracks[i].id] }
    }

    /// The layout the devices still stand in, as it arranges them in `shape`: nil once one of
    /// them has been moved or resized by hand (`rearrange` keeps a turn or a time of their own).
    func standingLayout(in shape: OutputAspect) -> MultiDeviceLayout? {
        let rows = deviceTracks.filter { $0.lane == nil }
        guard !rows.isEmpty, input != nil else { return nil }
        // The last one asked for first; it can be another they stand in (after Undo, say).
        return ((activeLayout.map { [$0] } ?? []) + MultiDeviceLayout.allCases).first { layout in
            guard layout != .sequence, layout != .ecosystemDesk || style.stage != .none else { return false }
            var (s, p, tracks) = (style, primaryPlacement, rows)
            fillAspects(&tracks)
            layout.apply(primaryDuration: preview.primaryDuration, primaryStyle: &s, primaryPlacement: &p, tracks: &tracks,
                         frame: frameAspect(of: shape), primaryAspect: shownAspect)
            func near(_ a: [Float], _ b: [Float]) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) < 0.004 } }
            return near([p.posX, p.posY, p.posZ, p.scale], [primaryPlacement.posX, primaryPlacement.posY, primaryPlacement.posZ, primaryPlacement.scale])
                && near([s.deviceX, s.deviceY, s.deviceRollDeg, s.deviceScale], [style.deviceX, style.deviceY, style.deviceRollDeg, style.deviceScale])
                && zip(tracks, rows).allSatisfy { near([$0.posX, $0.posY, $0.posZ, $0.scale, $0.rollDeg], [$1.posX, $1.posY, $1.posZ, $1.scale, $1.rollDeg]) }
        }
    }

    func duplicateDeviceTrack(_ id: UUID) {
        guard var copy = extraTracks.first(where: { $0.id == id }) else { return }
        checkpoint()
        copy.id = UUID()
        copy.lane = nil
        copy.label = nil
        copy.name += " Copy"
        copy.posX = min(1.2, copy.posX + 0.25)
        copy.posZ = max(-1.0, copy.posZ - 0.1)
        extraTracks.append(copy)
        selection = .deviceTrack(copy.id)
        updateSummary()
    }

    func removeDeviceTrack(_ id: UUID) {
        guard let gone = extraTracks.first(where: { $0.id == id }) else { return }
        checkpoint()
        detachFromRow(gone.id)
        extraTracks.removeAll { $0.id == id }
        shots.removeAll { $0.moves(track: id) }
        if case .deviceTrack(id) = selection { selection = nil }
        alsoSelected.removeAll { $0 == .deviceTrack(id) }
        resetPrimaryIfAlone()
        updateSummary()
    }

    /// With the last extra device gone, Device 1 goes back to the centre and stays to the end.
    func resetPrimaryIfAlone() {
        guard deviceTracks.isEmpty else { return }
        primaryPlacement = PrimaryPlacement()
        primaryVisibleEnd = nil
        activeLayout = nil
    }

    func toggleDeviceTrackLinked(_ id: UUID) {
        guard let i = extraTracks.firstIndex(where: { $0.id == id }) else { return }
        checkpoint()
        extraTracks[i].linked.toggle()
    }

    func setAllDevicesLinked(_ linked: Bool) {
        guard !extraTracks.isEmpty else { return }
        checkpoint()
        for i in extraTracks.indices { extraTracks[i].linked = linked }
    }

    func toggleDeviceTrackHidden(_ id: UUID) {
        guard let i = extraTracks.firstIndex(where: { $0.id == id }) else { return }
        checkpoint()
        extraTracks[i].hidden.toggle()
    }

    // MARK: Mid-clip rotation markers

    func addRotationMarker(angleDeg: Float? = nil, rotateContent: Bool = false) {
        guard input != nil, !refuseLocked(.rotation) else { return }
        checkpoint()
        let at = max(0, min(preview.time, preview.duration))
        // Smart default: toggle between 0° and 90° relative to the previous marker.
        let prev = rotationMarkers.filter { $0.at <= at }.sorted { $0.at < $1.at }.last?.angleDeg ?? 0
        let targetAngle = angleDeg ?? (abs(prev) < 1 ? 90 : 0)
        let marker = DeviceRotation(at: at, angleDeg: targetAngle, duration: 0.65, rotateContent: rotateContent)
        rotationMarkers.append(marker)
        rotationMarkers.sort { $0.at < $1.at }
        switchMode(to: .edit)
        selection = .rotation(marker.id)
        showInspector = true
    }

    func removeRotationMarker(_ id: UUID) {
        guard rotationMarkers.contains(where: { $0.id == id }) else { return }
        checkpoint()
        rotationMarkers.removeAll { $0.id == id }
        if case .rotation(id) = selection { selection = nil }
        alsoSelected.removeAll { $0 == .rotation(id) }
    }

    func addExtraTrackRotation(_ trackID: UUID, angleDeg: Float? = nil) {
        guard let i = extraTracks.firstIndex(where: { $0.id == trackID }) else { return }
        checkpoint()
        let at = max(extraTracks[i].start, min(preview.time, extraTracks[i].start + extraTracks[i].duration))
        let prev = extraTracks[i].rotationMarkers.filter { $0.at <= at }.sorted { $0.at < $1.at }.last?.angleDeg ?? 0
        let targetAngle = angleDeg ?? (abs(prev) < 1 ? 90 : 0)
        extraTracks[i].rotationMarkers.append(DeviceRotation(at: at, angleDeg: targetAngle, duration: 0.65))
        extraTracks[i].rotationMarkers.sort { $0.at < $1.at }
    }

    /// When adding a clip whose shape/orientation differs from the primary device, offer to bring it in
    /// as a new 3D device track (either side-by-side or sequenced after the current clip).
    func offerDifferentShapeAsDeviceTrack(_ urls: [URL], problem: ClipCheck.Problem) {
        let alert = NSAlert()
        alert.messageText = "Different device or orientation"
        alert.informativeText = "\(problem.description)\n\nYou can add \(urls.count == 1 ? "it" : "them") on a separate 3D device track — either alongside your current device or playing right after it."
        alert.addButton(withTitle: "Add Side by Side")
        alert.addButton(withTitle: "Add in Sequence")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            addDeviceTracks(urls, layout: .angledPair)
        case .alertSecondButtonReturn:
            addDeviceTracks(urls, layout: .sequence)
        default:
            break
        }
    }
}

// MARK: - Scene Inspector: Multi-Device Layout & Linked Group controls

struct MultiDeviceSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        InspectorGroupHeader("Multi-Device Scene")
        InspectorSection("Devices & Layout", id: "multidevice") {
            if model.deviceTracks.isEmpty {
                Button {
                    model.chooseDeviceTrack()
                } label: {
                    Label("Add Another Device…", systemImage: "plus.rectangle.on.rectangle")
                }
                .buttonStyle(InspectorPillButtonStyle())
                .help("Composite a second phone, tablet, or landscape clip in the same 3D scene")
            } else {
                // Quick device selector pills.
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("\(model.deviceTracks.filter { $0.lane == nil }.count + 1) devices in scene")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            model.chooseDeviceTrack()
                        } label: {
                            Label("Add", systemImage: "plus")
                                .font(.caption.weight(.medium))
                        }
                        .buttonStyle(.borderless)
                        .help("Add another 3D device track")
                    }
                    HStack(spacing: 4) {
                        Button {
                            model.select(nil)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "iphone.gen3").font(.system(size: 10))
                                Text("Device 1").lineLimit(1)
                            }
                            .font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(model.selectedDeviceTrack == nil ? Color.accentColor.opacity(0.2) : Color.primary.opacity(0.06)))
                            .overlay(Capsule().strokeBorder(model.selectedDeviceTrack == nil ? Color.accentColor : .clear, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        ForEach(Array(model.deviceTracks.enumerated()), id: \.element.id) { idx, track in
                            let on = model.selectedDeviceTrack == track.id
                            Button {
                                model.select(.deviceTrack(track.id))
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: track.linked ? "link" : "iphone.gen3").font(.system(size: 10))
                                    Text("Device \(idx + 2)").lineLimit(1)
                                }
                                .font(.system(size: 11, weight: .medium))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(on ? Color.accentColor.opacity(0.2) : Color.primary.opacity(0.06)))
                                .overlay(Capsule().strokeBorder(on ? Color.accentColor : .clear, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .opacity(track.hidden ? 0.45 : 1)
                        }
                    }
                }

                // 1-click multi-device layouts.
                VStack(alignment: .leading, spacing: 6) {
                    Text("Layout")
                    HStack(spacing: 2) {
                        ForEach(MultiDeviceLayout.allCases) { layout in
                            let on = model.activeLayout == layout
                            Button {
                                model.applyMultiDeviceLayout(layout)
                            } label: {
                                Image(systemName: layout.symbol)
                                    .font(.system(size: 13))
                                    .frame(maxWidth: .infinity, minHeight: 26)
                                    .foregroundStyle(on ? Color.primary : .secondary)
                                    .background(Capsule().fill(on ? Color.primary.opacity(0.14) : .clear))
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .help("\(layout.title): \(layout.help)")
                            .accessibilityLabel(layout.title)
                        }
                    }
                    .padding(2)
                    .background(Capsule().fill(Color.primary.opacity(0.06)))
                }

                Toggle("Link Device Group", isOn: Binding(
                    get: { model.allDevicesLinked },
                    set: { model.setAllDevicesLinked($0) }
                ))
                .help("Linked devices share the motion preset, transitions, and device moves as one rigid 3D group")
            }

            // Mid-clip rotation quick action for primary device.
            HStack {
                Text("Mid-Clip Rotation")
                Spacer()
                Button {
                    model.addRotationMarker()
                } label: {
                    Label("Add at Playhead", systemImage: "rotate.right")
                }
                .controlSize(.small)
                .help("Smoothly rotate the device (e.g. portrait to landscape) at the playhead")
            }
            if !model.rotationMarkers.isEmpty {
                ForEach(model.rotationMarkers) { m in
                    HStack(spacing: 6) {
                        Image(systemName: "rotate.right").font(.caption).foregroundStyle(EventKind.rotation.color)
                        Text(m.label).font(.caption)
                        Spacer()
                        Text(formatTime(m.at)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        Button {
                            model.select(.rotation(m.id))
                        } label: {
                            Image(systemName: "slider.horizontal.3").font(.caption)
                        }
                        .buttonStyle(.borderless)
                        .help("Edit rotation marker")
                        Button {
                            model.removeRotationMarker(m.id)
                        } label: {
                            Image(systemName: "xmark.circle.fill").font(.caption).foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                        .help("Remove rotation marker")
                    }
                }
            }
        }
    }
}

// MARK: - Device Track Inspector (3rd contextual tab)

/// A face cam: where it sits, how big, its shape and ring, and when it's on.
struct FaceCamInspector: View {
    @Environment(AppModel.self) private var model
    @Binding var track: DeviceTrack
    let preview: PreviewController

    private var face: Binding<FaceCam> {
        Binding(get: { track.face ?? FaceCam() }, set: { track.face = $0 })
    }

    var body: some View {
        InspectorSection("Face Cam", id: "faceCam") {
            InspectorPicker("Corner", selection: face.corner) {
                ForEach(FaceCam.Corner.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            ValueSlider("Size", value: face.size, in: FaceCam.sizes, format: .percent, default: FaceCam().size)
            InspectorSegmented("Shape", selection: face.rounded, items: [SegmentItem(false, "Circle"), SegmentItem(true, "Rounded")])
            InspectorColorRow("Ring", selection: Binding(get: { model.color(face.wrappedValue.ring) },
                                                         set: { face.wrappedValue.ring = model.rgbColor($0) }))
            ValueSlider("Starts", value: Binding(get: { Float(track.start - preview.trimStart) },
                                                 set: { track.start = preview.trimStart + max(0, Double($0)) }),
                        in: 0...Float(max(0.5, preview.trimEnd - preview.trimStart)), format: .seconds)
            ValueSlider("Length", value: Binding(get: { Float(track.duration) }, set: { track.duration = max(0.5, Double($0)) }),
                        in: 0.5...Float(max(1, preview.duration)), format: .seconds)
        }
        .help("Your video in a bubble over the frame (the cards too), unmoved by the camera; its sound is on the Voice row")
        InspectorDeleteButton("Remove Face Cam") { model.removeDeviceTrack(track.id) }
    }
}

struct DeviceTrackInspector: View {
    @Environment(AppModel.self) private var model
    @Binding var track: DeviceTrack
    let preview: PreviewController
    @AppStorage("inspector.transition.edge") private var leaving = false

    private func seconds(_ key: WritableKeyPath<DeviceTrack, Double>) -> Binding<Float> {
        Binding(get: { Float(track[keyPath: key]) }, set: { track[keyPath: key] = Double($0) })
    }

    var body: some View {
        if track.isFaceCam {
            FaceCamInspector(track: $track, preview: preview)
        } else {
            deviceBody
        }
    }

    @ViewBuilder private var deviceBody: some View {
        let maxTime = max(1, preview.duration)
        let deviceName = preview.extraDeviceNames[track.id] ?? "Phone"

        InspectorActions {
            Button {
                track.linked.toggle()
            } label: {
                Label(track.linked ? "Linked to Group" : "Unlinked", systemImage: track.linked ? "link" : "link.badge.plus")
            }
            .help("Linked devices move rigidly with Device 1's motion preset and transitions")
            Button {
                track.hidden.toggle()
            } label: {
                Label(track.hidden ? "Show" : "Hide", systemImage: track.hidden ? "eye" : "eye.slash")
            }
            .help("Show or hide this device track")
        }
        .buttonStyle(InspectorPillButtonStyle())

        if model.codeClip(for: track.url) != nil {
            InspectorGroupHeader("Screen")
            CodeClipInspector(url: track.url)
        }

        InspectorGroupHeader("Look")
        InspectorSection("Device", id: "extra.hardware") {
            TextField("Name", text: $track.name)
                .textFieldStyle(.plain)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.06)))
            if track.screenOnly == true {
                // The screen alone: no model to choose.
            } else if deviceName == "Tablet" && !track.deviceSize.isWatch {
                LabeledContent("Model", value: preview.extraTabletName(track.id))
            } else {
                InspectorPicker("Model", selection: Binding(get: { track.deviceSize }, set: { size in
                    track.deviceSize = size
                    track.deviceColor = size.fitting(track.deviceColor)
                })) {
                    if deviceName != "Tablet" {
                        Text("iPhone 18 Pro").tag(DeviceSize.pro)
                        Text("iPhone 18 Pro Max").tag(DeviceSize.proMax)
                        Text("iPhone 17").tag(DeviceSize.iphone17)
                        Text("iPhone Air").tag(DeviceSize.air)
                        Text("iPhone Duo").tag(DeviceSize.duo)
                        Text("Pixel 10 Pro").tag(DeviceSize.android)
                        Text("Pixel 10 Pro XL").tag(DeviceSize.pixelXl)
                        Text("Galaxy S26 Ultra").tag(DeviceSize.galaxy)
                        Text("MacBook Pro 14\" OLED").tag(DeviceSize.laptopOled)
                        Text("MacBook Pro 16\" OLED").tag(DeviceSize.laptop16Oled)
                        Text("MacBook Pro 14\"").tag(DeviceSize.laptop)
                        Text("MacBook Pro 16\"").tag(DeviceSize.laptop16)
                        Text("iMac 24\"").tag(DeviceSize.imac)
                        Text("Studio Display").tag(DeviceSize.monitor)
                        Text("Studio Display XDR").tag(DeviceSize.monitorXdr)
                    }
                    ForEach(DeviceModelPicker.watches, id: \.tag) { Text($0.name).tag($0.size) }
                }
            }
            let screenOnly = track.screenOnly ?? false
            InspectorSegmented("Style", selection: Binding(
                get: { DeviceLookKind.of(flat: track.flat, screenOnly: screenOnly) },
                set: { kind in
                    track.screenOnly = kind == .screen ? true : nil
                    if kind != .screen { track.flat = kind == .flat }
                }), items: DeviceLookKind.items(hasModel: !track.deviceModel.isEmpty))
                .help(DeviceLookKind.help)
            if screenOnly {
                ValueSlider("Corners", value: Binding(get: { track.screenCorner ?? defaultStyle.screenCorner },
                                                      set: { track.screenCorner = $0 }),
                            in: 0...0.12, format: .percent, default: defaultStyle.screenCorner)
                    .help("How round the screen's corners are: square for a web page, rounder for a Mac window")
            }
            if !screenOnly {
            DeviceFinishSwatches(finish: Binding(
                get: {
                    if track.clay { return .clay }
                    if track.flat { return .plain }
                    if track.customFinish == true { return .custom }
                    return .frame(track.deviceSize.fitting(track.deviceColor))
                },
                set: { f in
                    switch f {
                    case .frame(let c): track.clay = false; track.customFinish = nil; track.deviceColor = c
                    case .custom: track.clay = false; track.customFinish = true; if track.customFinishColor == nil { track.customFinishColor = defaultStyle.customFinishColor }
                    case .plain: track.clay = false; track.customFinish = nil
                    case .clay: track.clay = true; track.customFinish = nil
                    }
                }),
                customColor: Binding(
                    get: { model.color(track.customFinishColor ?? defaultStyle.customFinishColor) },
                    set: { track.customFinishColor = model.rgbColor($0); track.customFinish = true; track.clay = false }),
                clayColor: Binding(
                    get: { model.color(track.clayColor) },
                    set: { track.clayColor = model.rgbColor($0); track.clay = true; track.customFinish = nil }),
                flat: track.flat,
                hasFrameColours: true,
                colors: track.deviceSize.colors,
                customRgb: track.customFinishColor ?? defaultStyle.customFinishColor,
                clayRgb: track.clayColor,
                onHover: { f in
                    guard let f else { model.previewDeviceTrack(track.id, nil); return }
                    model.previewDeviceTrack(track.id, name: "Finish") { t in
                        switch f {
                        case .frame(let c): t.clay = false; t.customFinish = nil; t.deviceColor = c
                        case .custom: t.clay = false; t.customFinish = true; if t.customFinishColor == nil { t.customFinishColor = defaultStyle.customFinishColor }
                        case .plain: t.clay = false; t.customFinish = nil
                        case .clay: t.clay = true; t.customFinish = nil
                        }
                    }
                })
            if track.deviceSize == .watchUltra4 && track.deviceModel.isEmpty {
                WatchBandPicker(selection: Binding(
                    get: { track.watchBand ?? .automatic },
                    set: { track.watchBand = $0 == .automatic ? nil : $0 }
                ), clay: track.clay && !track.flat)
            }
            if !track.flat && !track.clay && !track.deviceSize.isWatch {
                Toggle("Logo", isOn: $track.deviceLogo)
            }
            if !track.flat, deviceName != "Tablet", let notchTitle = track.deviceSize.notchLabel {
                Toggle(notchTitle, isOn: Binding(
                    get: { track.hideNotch ?? false },
                    set: { track.hideNotch = $0 ? true : nil }))
            }
            }
        }

        InspectorGroupHeader("Transform")
        InspectorSection("Size & Position", id: "extra.transform") {
            ValueSlider("Size", value: $track.scale, in: 0.35...1.6, format: .percent, default: 0.9, ends: ("iphone", "iphone"))
            let frame = model.aspect.size(.hd1080, custom: model.customSize)
            PositionControl(title: "Position", x: $track.posX, y: $track.posY, z: $track.posZ,
                            xRange: -1.4...1.4, yRange: -1...1, zRange: -1...0.8,
                            aspect: CGFloat(frame.width) / CGFloat(max(1, frame.height)), centre: (0, 0),
                            defaults: (0.34, 0, 0)) {
                track.posX = 0.34; track.posY = 0; track.posZ = 0
            }
            RotationControl(title: "Rotation", pitch: $track.pitchDeg, yaw: $track.yawDeg, roll: $track.rollDeg,
                            pitchRange: -40...40, yawRange: -60...60, rollRange: -45...45) {
                track.pitchDeg = 0; track.yawDeg = -16; track.rollDeg = 0
            }
        }

        InspectorGroupHeader("Animation")
        InspectorSection("Timing", id: "extra.timing") {
            InspectorPair {
                ValueSlider("Starts", value: seconds(\.start), in: 0...Float(maxTime), format: .seconds)
                ValueSlider("Lasts", value: seconds(\.duration), in: 0.2...Float(max(maxTime, preview.extraMediaDurations[track.id] ?? 10)), format: .seconds)
            }
            Toggle("Move With Device 1", isOn: $track.linked)
                .help("When linked, moves together with Device 1. Turn off for an independent entrance, motion preset, and exit.")
        }
        if !track.linked {
            InspectorSection("Motion", id: "extra.motion") {
                InspectorPicker("Preset", selection: $track.motion) {
                    ForEach(motionPresets) { info in
                        Text(info.title).tag(info.preset)
                    }
                }
                InspectorPair {
                    ValueSlider("Speed", value: $track.motionSpeed, in: 0.5...2, format: .multiplier, default: 1)
                    ValueSlider("Bounce", value: $track.motionBounce, in: 0...1, format: .bounce, default: 0.5)
                }
            }
            InspectorSection("Transition", id: "extra.transition") {
                InspectorSegmented(nil, selection: $leaving, items: [SegmentItem(false, "In"), SegmentItem(true, "Out")])
                TransitionTiles(selection: leaving ? $track.leave : $track.enter, noneTitle: "None", onHover: { kind in
                    guard let kind else { model.previewDeviceTrack(track.id, nil); return }
                    model.previewDeviceTrack(track.id, name: kind?.title ?? "None", play: leaving ? .leaving : .arriving) { t in
                        if leaving { t.leave = kind } else { t.enter = kind }
                    }
                })
            }
        }

        InspectorSection("Mid-Clip Rotations", id: "extra.rotations", collapsed: track.rotationMarkers.isEmpty) {
            Button {
                model.addExtraTrackRotation(track.id)
            } label: {
                Label("Add Rotation at Playhead", systemImage: "rotate.right")
            }
            .buttonStyle(InspectorPillButtonStyle())
            ForEach($track.rotationMarkers) { $m in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(formatTime(m.at)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        Spacer()
                        Picker("", selection: $m.angleDeg) {
                            Text("0°").tag(Float(0))
                            Text("90°").tag(Float(90))
                            Text("−90°").tag(Float(-90))
                            Text("180°").tag(Float(180))
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 150)
                        Button {
                            track.rotationMarkers.removeAll { $0.id == m.id }
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                    }
                    Toggle("Rotate Video Content", isOn: $m.rotateContent)
                        .font(.caption)
                }
            }
        }

        InspectorSection("Crop", id: "extra.crop", collapsed: true) {
            Toggle("Hide Status Bar", isOn: Binding(
                get: { track.crop.top >= CropSettings.statusBar - 0.001 },
                set: { track.crop.top = $0 ? CropSettings.statusBar : 0 }))
            Toggle("Hide Home Indicator", isOn: Binding(
                get: { track.crop.bottom >= CropSettings.homeIndicator - 0.001 },
                set: { track.crop.bottom = $0 ? CropSettings.homeIndicator : 0 }))
        }

        HStack(spacing: 8) {
            Button("Duplicate Device") { model.duplicateDeviceTrack(track.id) }
                .buttonStyle(InspectorPillButtonStyle())
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)

        InspectorDeleteButton("Delete Device Track") {
            model.removeDeviceTrack(track.id)
        }
    }
}

// MARK: - Rotation Marker Inspector (3rd contextual tab)

struct RotationInspector: View {
    @Environment(AppModel.self) private var model
    @Binding var marker: DeviceRotation
    let maxDuration: Double

    var body: some View {
        InspectorSection("Mid-Clip Rotation", id: "rotation") {
            InspectorSegmented("Orientation", selection: $marker.angleDeg, items: [
                SegmentItem(Float(0), "0°"),
                SegmentItem(Float(90), "90°"),
                SegmentItem(Float(-90), "−90°"),
                SegmentItem(Float(180), "180°"),
            ])
            ValueSlider("At", value: Binding(
                get: { Float(marker.at) },
                set: { marker.at = Double($0) }
            ), in: 0...Float(max(0.2, maxDuration)), format: .seconds)
            ValueSlider("Turn speed", value: Binding(
                get: { Float(marker.duration) },
                set: { marker.duration = Double($0) }
            ), in: 0.15...2.0, format: .seconds)
            Toggle("Rotate Video Content", isOn: $marker.rotateContent)
                .help("Counter-rotates the video texture once past halfway so upright footage stays upright inside the turned frame")
        }
        InspectorDeleteButton("Delete Rotation Marker") {
            model.removeRotationMarker(marker.id)
        }
    }
}

// MARK: - Fold Marker Inspector (iPhone Duo)

/// A foldable's cover screen recording, chosen on its row of the timeline.
struct CoverInspector: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        InspectorSection("Cover Screen", id: "cover") {
            HStack(spacing: 6) {
                Text("Recording")
                Spacer()
                Text(model.outerVideo?.lastPathComponent ?? "")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Button { model.chooseOuterVideo() } label: { Image(systemName: "arrow.triangle.2.circlepath").font(.caption) }
                    .buttonStyle(.borderless)
                    .help("Replace the cover screen's recording")
                    .accessibilityLabel("Replace Cover Recording")
            }
            ValueSlider("Sync", value: Binding(
                get: { Float(model.outerVideoOffset) },
                set: { model.outerVideoOffset = Double($0) }
            ), in: -10...10, format: .seconds, default: 0)
                .help("Shift the cover's recording earlier or later against the inner screen's. Dragging its bar on the timeline does the same.")
            Text("It plays in step with the video's clips, and shows where the phone is shut.")
                .font(.caption).foregroundStyle(.secondary)
        }
        InspectorDeleteButton("Remove Cover Recording") { model.clearOuterVideo() }
    }
}

struct FoldInspector: View {
    @Environment(AppModel.self) private var model
    @Binding var marker: DeviceFold
    let maxDuration: Double

    var body: some View {
        if marker.isLid { lid } else { fold }
    }

    @ViewBuilder private var lid: some View {
        InspectorSection("Laptop Lid", id: "fold") {
            ValueSlider("Lid angle", value: $marker.foldDeg, in: 0...DeviceFold.lidMaxDeg, format: .degrees, default: DeviceFold.lidRestDeg)
                .help("How far the lid is open from here on: 0° shut, 92° as it rests, up to 135° leaning back")
            HStack {
                Button("Shut") { marker.foldDeg = 0 }
                Button("Open") { marker.foldDeg = DeviceFold.lidRestDeg }
            }
            .controlSize(.small)
            ValueSlider("At", value: Binding(
                get: { Float(marker.at) },
                set: { marker.at = Double($0) }
            ), in: 0...Float(max(0.2, maxDuration)), format: .seconds)
            ValueSlider("Takes", value: Binding(
                get: { Float(marker.duration) },
                set: { marker.duration = Double($0) }
            ), in: 0.2...5, format: .seconds, default: 1.2)
                .help("How long the lid takes to get there: about 1 s is brisk, 2.5 s a slow reveal")
        }
        InspectorDeleteButton("Delete Lid Keyframe") {
            model.removeFoldMarker(marker.id)
        }
    }

    @ViewBuilder private var fold: some View {
        InspectorSection("iPhone Duo Fold", id: "fold") {
            InspectorSegmented("Pose", selection: Binding(
                get: { marker.pose },
                set: { pose in
                    marker.pose = pose
                    marker.foldDeg = pose.defaultFoldDeg
                }), items: DuoPose.allCases.map { SegmentItem($0, $0.title) })
            ValueSlider("Fold angle", value: $marker.foldDeg, in: 0...180, format: .degrees, default: marker.pose.defaultFoldDeg)
                .help("Hinge opening angle: 0° closed (outer display), 180° flat open (inner display)")
            ValueSlider("At", value: Binding(
                get: { Float(marker.at) },
                set: { marker.at = Double($0) }
            ), in: 0...Float(max(0.2, maxDuration)), format: .seconds)
            ValueSlider("Fold speed", value: Binding(
                get: { Float(marker.duration) },
                set: { marker.duration = Double($0) }
            ), in: 0.2...2.5, format: .seconds)
        }
        InspectorDeleteButton("Delete Fold Keyframe") {
            model.removeFoldMarker(marker.id)
        }
    }
}

extension AppModel {
    /// A move's name on the timeline: "Device 2 Move" for another device's move.
    func deviceMoveTitle(_ shot: CameraShot) -> String {
        guard let id = shot.deviceTrack, let track = extraTracks.first(where: { $0.id == id }) else { return shot.displayTitle }
        return trackTitle(track) + " Move"
    }

    /// A track's name on the timeline: the one it was given, else "Device 2" or "Face Cam".
    func trackTitle(_ track: DeviceTrack) -> String {
        let track = rowLeader(track.id) ?? track
        if let l = track.label?.trimmingCharacters(in: .whitespaces), !l.isEmpty { return l }
        return track.isFaceCam ? "Face Cam" : "Device \(deviceNumber(track.id))"
    }

    func renameDeviceTrack(_ id: UUID, to name: String) {
        guard let lead = rowLeader(id), let i = extraTracks.firstIndex(where: { $0.id == lead.id }) else { return }
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let new: String? = n.isEmpty ? nil : String(n.prefix(40))
        guard extraTracks[i].label != new else { return }
        checkpoint()
        extraTracks[i].label = new
    }

    /// Moves a device track up (-1) or down (+1) among the others: its place on the timeline
    /// and its number.
    func moveDeviceTrack(_ id: UUID, by step: Int) {
        var rows = deviceRows
        guard let row = extraTracks.first(where: { $0.id == id })?.row,
              let i = rows.firstIndex(where: { $0[0].row == row }), rows.indices.contains(i + step) else { return }
        checkpoint()
        rows.swapAt(i, i + step)
        extraTracks = rows.flatMap { $0 }
    }

    func canMoveDeviceTrack(_ id: UUID, by step: Int) -> Bool {
        guard let row = extraTracks.first(where: { $0.id == id })?.row,
              let i = deviceRows.firstIndex(where: { $0[0].row == row }) else { return false }
        return deviceRows.indices.contains(i + step)
    }

    /// Asks for recordings or screenshots to play on this row's device after its last clip.
    func chooseClip(after id: UUID) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Self.clipTypes
        panel.allowsMultipleSelection = true
        panel.message = "Choose recordings or screenshots to play on this device after its last clip"
        if panel.runModal() == .OK { addClips(panel.urls, after: id) }
    }

    /// Adds clips to the end of a row: the same device, playing them one after another.
    func addClips(_ urls: [URL], after id: UUID) {
        guard let lead = rowLeader(id), !lead.isFaceCam, !urls.isEmpty else { return }
        Task {
            let made: [DeviceTrack]
            do { made = try await makeClips(urls, after: id) } catch {
                notify("Couldn't add those files to \(trackTitle(lead)): \(error.localizedDescription)")
                return
            }
            guard !made.isEmpty else { return }
            checkpoint()
            insertClips(made)
            selection = .deviceTrack(made[made.count - 1].id)
            updateSummary()
        }
    }

    // MARK: Row editing: gaps, ripple, insert, moving between rows

    /// Takes a clip out of its row's lead: if it led the row, the next clip takes the row over,
    /// with its name and lock. The clip itself is left as it was.
    private func detachFromRow(_ id: UUID) {
        guard let gone = extraTracks.first(where: { $0.id == id }), gone.lane == nil,
              let next = extraTracks.filter({ $0.lane == id }).min(by: { $0.start < $1.start }) else { return }
        for i in extraTracks.indices where extraTracks[i].lane == id {
            extraTracks[i].lane = extraTracks[i].id == next.id ? nil : next.id
            if extraTracks[i].id == next.id { extraTracks[i].label = gone.label }
        }
        if lockedDeviceTracks.remove(id) != nil { lockedDeviceTracks.insert(next.id) }
    }

    /// Rows a clip can move to: every other device's row (face cams aren't devices).
    func rowsToMoveTo(_ id: UUID) -> [(id: UUID, title: String)] {
        guard let clip = extraTracks.first(where: { $0.id == id }), !clip.isFaceCam else { return [] }
        return deviceRows.filter { !$0[0].isFaceCam && $0[0].row != clip.row }.map { row in
            (row[0].row, "Device \(deviceNumber(row[0].id)): \(trackTitle(rowLeader(row[0].id) ?? row[0]))")
        }
    }

    /// Moves a clip onto another device's row, where it takes on that device's look and place. It
    /// keeps its time; refused when a clip there plays at the same time.
    func moveDeviceClip(_ id: UUID, toRow row: UUID) {
        guard let clip = extraTracks.first(where: { $0.id == id }), !clip.isFaceCam, clip.row != row,
              let leader = extraTracks.first(where: { $0.id == row }) ?? extraTracks.first(where: { $0.row == row }),
              !leader.isFaceCam, !isLocked(deviceTrack: id), !isLocked(deviceTrack: leader.id) else { return }
        let end = clip.start + clip.duration
        if let hit = extraTracks.first(where: { $0.row == row && $0.start < end - 0.01 && clip.start < $0.start + $0.duration - 0.01 }) {
            notify("\(trackTitle(hit)) plays there at the same time. Move the clip in time first, or onto a new track.")
            return
        }
        checkpoint()
        detachFromRow(id)
        guard let i = extraTracks.firstIndex(where: { $0.id == id }) else { return }
        var c = extraTracks.remove(at: i)
        c.takeDevice(of: leader)
        c.lane = leader.row
        c.label = nil
        let at = (extraTracks.lastIndex { $0.row == leader.row } ?? extraTracks.count - 1) + 1
        extraTracks.insert(c, at: at)
        selection = .deviceTrack(id)
        updateSummary()
    }

    /// Moves a clip off its row onto a new device of its own, below the others.
    func moveDeviceClipToNewTrack(_ id: UUID) {
        guard let clip = extraTracks.first(where: { $0.id == id }), !clip.isFaceCam, !isLocked(deviceTrack: id) else { return }
        guard clipsInRow(of: id) > 1 else { notify("This clip is on a track of its own already."); return }
        checkpoint()
        detachFromRow(id)
        guard let i = extraTracks.firstIndex(where: { $0.id == id }) else { return }
        var c = extraTracks.remove(at: i)
        c.lane = nil
        c.label = nil
        // Beside where its row's device stood, so the two don't sit on top of each other.
        c.posX = min(1.2, c.posX + 0.25)
        c.posZ = max(-1.0, c.posZ - 0.1)
        extraTracks.append(c)
        selection = .deviceTrack(id)
        updateSummary()
    }

    /// Moves row clips (and their device moves) by `d` seconds.
    private func shiftRowClips(_ ids: Set<UUID>, by d: Double) {
        guard abs(d) > 1e-9, !ids.isEmpty else { return }
        for i in extraTracks.indices where ids.contains(extraTracks[i].id) { extraTracks[i].start = max(0, extraTracks[i].start + d) }
        for i in shots.indices {
            if let t = shots[i].deviceTrack, shots[i].isDevice, ids.contains(t) { shots[i].start += d }
        }
    }

    /// Clips of `row` that start at or after `t`, other than `except`.
    private func rowClips(_ row: UUID, from t: Double, except: UUID? = nil) -> Set<UUID> {
        Set(extraTracks.filter { $0.row == row && $0.id != except && $0.start >= t - 1e-4 }.map(\.id))
    }

    /// Whether a row has empty time between its clips.
    func rowHasGaps(_ id: UUID) -> Bool {
        guard let row = extraTracks.first(where: { $0.id == id })?.row else { return false }
        let clips = extraTracks.filter { $0.row == row }.sorted { $0.start < $1.start }
        return zip(clips, clips.dropFirst()).contains { $1.start - ($0.start + $0.duration) > 0.01 }
    }

    /// Deletes a row clip and moves the ones after it up by its length (the row closes up).
    func rippleDeleteDeviceClip(_ id: UUID) {
        guard let gone = extraTracks.first(where: { $0.id == id }), !isLocked(deviceTrack: id) else { return }
        guard clipsInRow(of: id) > 1 else { removeDeviceTrack(id); return }
        let later = rowClips(gone.row, from: gone.start + gone.duration, except: id)
        removeDeviceTrack(id) // checkpoints; hands the row on if it led it
        shiftRowClips(later, by: -gone.duration)
    }

    /// Plays a row's clips back to back from its first, with no empty time between.
    func closeGapsInRow(_ id: UUID) {
        guard let row = extraTracks.first(where: { $0.id == id })?.row, rowHasGaps(id) else {
            notify("There are no gaps on this device track.")
            return
        }
        checkpoint()
        let clips = extraTracks.filter { $0.row == row }.sorted { $0.start < $1.start }
        var end = clips[0].start + clips[0].duration
        for c in clips.dropFirst() {
            shiftRowClips([c.id], by: end - c.start)
            end += c.duration
        }
        notify("Gaps closed")
    }

    /// Adds recordings to a row at the playhead; with `moveLater`, the clips from there on move
    /// later to make room, else the new ones fill what space there is.
    func insertClipsAtPlayhead(_ urls: [URL], row id: UUID, moveLater: Bool = true) {
        guard let lead = rowLeader(id), !lead.isFaceCam, !urls.isEmpty else { return }
        let at = preview.time
        Task {
            let made: [DeviceTrack]
            do { made = try await makeClips(urls, after: id) } catch {
                notify("Couldn't add those files to \(trackTitle(lead)): \(error.localizedDescription)")
                return
            }
            guard !made.isEmpty else { return }
            checkpoint()
            // The clip under the playhead (if any) gets cut there, its rest moving with the others.
            if let under = extraTracks.first(where: { $0.row == lead.row && $0.start < at - 0.05 && $0.start + $0.duration > at + 0.05 }) {
                splitDeviceClip(under.id, at: at, checkpointFirst: false)
            }
            let length = made.reduce(0) { $0 + $1.duration }
            if moveLater { shiftRowClips(rowClips(lead.row, from: at), by: length) }
            var t = at
            let placed = made.map { c -> DeviceTrack in var c = c; c.start = t; t += c.duration; return c }
            extraTracks.append(contentsOf: placed)
            selection = .deviceTrack(placed[placed.count - 1].id)
            updateSummary()
        }
    }

    func chooseClipsToInsert(row id: UUID) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Self.clipTypes
        panel.allowsMultipleSelection = true
        panel.message = "Choose recordings or screenshots to play on this device from the playhead"
        if panel.runModal() == .OK { insertClipsAtPlayhead(panel.urls, row: id) }
    }

    /// Cuts a row clip in two at `t` (timeline seconds): the second part is a clip of its own on
    /// the same row, playing on from where the first stops.
    @discardableResult
    func splitDeviceClip(_ id: UUID, at t: Double, checkpointFirst: Bool = true) -> UUID? {
        guard let i = extraTracks.firstIndex(where: { $0.id == id }), !isLocked(deviceTrack: id) else { return nil }
        let c = extraTracks[i]
        guard t > c.start + 0.05, t < c.start + c.duration - 0.05, !c.isFaceCam else { return nil }
        if checkpointFirst { checkpoint() }
        var b = c
        b.id = UUID()
        b.lane = c.row
        b.label = nil
        b.start = t
        b.duration = c.start + c.duration - t
        if !c.url.isStillImage { b.sourceIn = c.sourceIn + (t - c.start) }
        extraTracks[i].duration = t - c.start
        extraTracks.insert(b, at: i + 1)
        // Device moves after the cut belong to the second part.
        for k in shots.indices where shots[k].moves(track: id) && shots[k].start + preview.trimStart >= t - 1e-4 {
            shots[k].deviceTrack = b.id
        }
        return b.id
    }

    /// ⇧⌘B: a cut at the playhead on every track: the video and each device clip under it.
    func splitAllTracks() {
        let t = preview.time
        guard canSplitAllTracks(at: t) else { notify("Nothing to split at the playhead: move it over a clip."); return }
        Task {
            let step = beginOneStep()
            await splitAllTracks(at: t)
            endOneStep(from: step)
        }
    }

    /// Whether a cut at `t` (timeline seconds) would land inside any clip.
    func canSplitAllTracks(at t: Double) -> Bool {
        let rows = extraTracks.filter { !$0.isFaceCam && $0.start < t - 0.05 && $0.start + $0.duration > t + 0.05 && !isLocked(deviceTrack: $0.id) }
        return !rows.isEmpty || videoCutPossible(at: t)
    }

    private func videoCutPossible(at t: Double) -> Bool {
        canEdit && !isLocked(.video) && (edits?.segmentIndex(at: t)).map { i in
            let e = workingEdits, s = e.starts[i]
            return t > s + 0.05 && t < s + e.segments[i].duration - 0.05 && !e.segments[i].isGap
        } == true
    }

    /// The cuts themselves, without an undo step of their own.
    func splitAllTracks(at t: Double) async {
        let rows = extraTracks.filter { !$0.isFaceCam && $0.start < t - 0.05 && $0.start + $0.duration > t + 0.05 && !isLocked(deviceTrack: $0.id) }
        for r in rows { splitDeviceClip(r.id, at: t, checkpointFirst: false) }
        if videoCutPossible(at: t) { var e = workingEdits; if e.split(at: t) { await applyEdits(e) } }
    }

    /// Deletes a whole row: the device and every clip on it.
    func removeDeviceRow(_ id: UUID) {
        guard let row = extraTracks.first(where: { $0.id == id })?.row else { return }
        let ids = Set(extraTracks.filter { $0.row == row }.map(\.id))
        checkpoint()
        extraTracks.removeAll { ids.contains($0.id) }
        shots.removeAll { s in s.deviceTrack.map { ids.contains($0) } ?? false }
        if case .deviceTrack(let s) = selection, ids.contains(s) { selection = nil }
        alsoSelected.removeAll { if case .deviceTrack(let s) = $0 { return ids.contains(s) }; return false }
        lockedDeviceTracks.subtract(ids)
        resetPrimaryIfAlone()
        updateSummary()
    }

    /// Where the device a move belongs to is on the canvas (x, y: 0...1 of its screen).
    func devicePoint(for shot: CameraShot?, x: Float, y: Float) -> CGPoint? {
        if let id = shot?.deviceTrack { return preview.extraFramePoint(trackID: id, x: x, y: y) }
        return preview.framePoint(x: x, y: y)
    }
}

// MARK: Editing a device track's recording

extension AppModel {
    /// The selected device track, when it's a recording the clip tools can edit (not a screenshot).
    var editableDeviceTrack: UUID? {
        guard let id = selectedDeviceTrack, let t = extraTracks.first(where: { $0.id == id }),
              !t.url.isStillImage else { return nil }
        return id
    }

    /// Changes a device track's own edit at the playhead. `change` gets the edit (made from the
    /// whole recording the first time) and the playhead in the track's edited seconds; false: nothing
    /// to do there. The track keeps its start; its length follows what's left (or what a freeze adds).
    func editDeviceTrack(_ id: UUID, _ name: String, _ change: (inout EditList, Double) -> Bool) {
        guard !refuseLocked(.video), !isLocked(deviceTrack: id) else { return }
        switch editedDeviceTrack(id, at: preview.time, name, change) {
        case .failure(let why): notify(why.message)
        case .success(let track):
            checkpoint()
            preview.pause()
            if let i = extraTracks.firstIndex(where: { $0.id == id }) { extraTracks[i] = track }
        }
    }

    struct DeviceEditRefusal: Error { let message: String }

    /// The device track with its edit changed at `t` (the timeline's seconds, as the playhead's),
    /// or why it can't be: nothing is changed here.
    func editedDeviceTrack(_ id: UUID, at t: Double, _ name: String,
                           _ change: (inout EditList, Double) -> Bool) -> Result<DeviceTrack, DeviceEditRefusal> {
        guard var track = extraTracks.first(where: { $0.id == id }) else { return .failure(.init(message: "There's no such device track.")) }
        guard !track.url.isStillImage else { return .failure(.init(message: "\(trackTitle(track)) shows a screenshot: only recordings can be cut.")) }
        guard t >= track.start, t <= track.start + track.duration else {
            return .failure(.init(message: "Move the playhead over \(trackTitle(track))'s clip to \(name.lowercased()) it."))
        }
        guard let length = track.edits?.duration ?? preview.extraMediaDurations[id], length > 0 else {
            return .failure(.init(message: "\(trackTitle(track))'s recording is still loading: try again in a moment."))
        }
        var e = track.edits ?? EditList(duration: length)
        let before = e.duration
        guard change(&e, t - track.start + track.sourceIn), e != track.edits else {
            return .failure(.init(message: "\(name): nothing to change there on \(trackTitle(track)) (it needs a clip under it, away from a cut)."))
        }
        let grew = e.duration - before
        track.edits = e
        track.duration = max(0.25, min(e.duration - track.sourceIn, track.duration + max(0, grew)))
        return .success(track)
    }

    /// A device track's cuts, in timeline seconds, for its bar.
    func deviceTrackCuts(_ track: DeviceTrack) -> [Double] {
        guard let e = track.edits else { return [] }
        return e.starts.dropFirst().map { track.start + $0 - track.sourceIn }
            .filter { $0 > track.start + 0.01 && $0 < track.start + track.duration - 0.01 }
    }
}

extension URL {
    var isStillImage: Bool { UTType(filenameExtension: pathExtension)?.conforms(to: .image) ?? false }
}
