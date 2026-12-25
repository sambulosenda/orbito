import AVFoundation
import AnimatorKit
import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension AppModel {
    // MARK: Taps

    var tapTimes: [Double] { editedTouches.tracks.map(\.begin) }

    /// Edited-timeline time of a recording time (for jumping to a tap).
    func editedTime(ofSource t: Double) -> Double? { edits.map { $0.editedTime(ofSource: t) } ?? t }

    // MARK: Edits

    var workingEdits: EditList { edits ?? EditList(duration: sourceDuration) }

    /// Still the same clips (lengths may fill in after loading), so a finished scan applies.
    func sameFootage(_ f: Footage) -> Bool { footage?.clips.map(\.url) == f.clips.map(\.url) }

    // MARK: Clips

    /// Asks for recordings to add after the last clip.
    func chooseClipsToAdd() {
        guard footage != nil else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Self.clipTypes
        panel.allowsMultipleSelection = true
        panel.message = "Choose recordings or screenshots to add after the last clip"
        if panel.runModal() == .OK { addClips(panel.urls) }
    }

    /// Adds recordings after the last clip, each as its own clip on the timeline, in one undo step.
    /// They must share the first clip's shape; otherwise nothing is added and the reason is shown.
    func addClips(_ urls: [URL]) {
        guard let current = footage, !urls.isEmpty else { return }
        Task {
            do {
                let added = try await checkedClips(urls, matching: shapeReference(current))
                guard sameFootage(current) else { return }
                checkpoint()
                var e = workingEdits
                var end = sourceDuration
                for clip in added {
                    e.segments.append(EditSegment(sourceStart: end, sourceEnd: end + clip.duration))
                    end += clip.duration
                }
                footage = Footage((footage?.clips ?? []) + added)
                sourceDuration = end
                pauses = nil
                reload(edits: e)
                // Find taps in the new clips too (unless they were placed by hand or imported).
                if touches.source == .detected || touches.source == .none { detectTaps(amendStep: true) }
            } catch let problem as ClipCheck.Problem {
                if case .differentShape = problem {
                    offerDifferentShapeAsDeviceTrack(urls, problem: problem)
                } else {
                    showClipProblem(problem, count: urls.count)
                }
            } catch {
                showClipProblem(error, count: urls.count)
            }
        }
    }

    /// Device 1 plays `clips` in place of its own (the same recordings, or new movies of them),
    /// inside a step already under way. The cuts stay when the lengths do; otherwise the edit
    /// starts afresh along the new length.
    func replaceFootageClips(_ clips: [FootageClip], keepingEdits: Bool) async {
        let kept = keepingEdits ? workingEdits : nil
        let trim = (start: preview.trimStart, end: preview.trimEnd)
        footage = Footage(clips)
        sourceDuration = Footage(clips).duration
        pauses = nil
        await reload(edits: kept ?? EditList(duration: sourceDuration))?.value
        // (New files to the preview, which starts them untrimmed.)
        if keepingEdits { preview.setTrim(start: trim.start, end: trim.end) } else { preview.setTrim(start: preview.trimStart, end: preview.duration) }
    }

    /// The user's change to a code clip (its controls, in the inspector): its new movie played
    /// wherever it plays, as one undo step named for the clip. False, with nothing changed, when
    /// the clip isn't the one the movie was made from any more.
    func changeCodeClip(_ old: CodeClip, to new: CodeClip, movie: URL) async -> Bool {
        guard stillPlays(old) else { return false }
        let start = beginOneStep()
        await swapCodeClip(old, for: new, movie: movie)
        if let made = endOneStep(from: start) { autoSteps.append((made.from, made.to, "Change \(new.name)")) }
        return true
    }

    /// Adds movies (from `checkedClips`) after Device 1's last clip now, inside a step already
    /// under way.
    func appendClipsNow(_ added: [FootageClip]) async {
        guard let current = footage, !added.isEmpty else { return }
        var e = workingEdits
        var end = sourceDuration
        for clip in added {
            e.segments.append(EditSegment(sourceStart: end, sourceEnd: end + clip.duration))
            end += clip.duration
        }
        footage = Footage(current.clips + added)
        sourceDuration = end
        pauses = nil
        await reload(edits: e)?.value
    }

    /// Number of clips (recordings, or stretches of them) in the project.
    var clipCount: Int { footage?.clips.count ?? 0 }

    /// The clip (recording) under the playhead.
    var recordingAtPlayhead: Int? { recordingIndex(atSource: workingEdits.sourceTime(at: preview.time)) }

    /// The recording a timeline clip (edit segment) belongs to.
    func recording(ofSegment i: Int) -> Int? {
        let e = workingEdits
        guard e.segments.indices.contains(i) else { return nil }
        return recordingIndex(atSource: e.segments[i].sourceStart + 1e-4)
    }

    /// The name to show on timeline clip `i` if a recording starts there (only with several clips).
    func recordingStartingAt(segment i: Int) -> String? {
        guard clipCount > 1, let k = recording(ofSegment: i) else { return nil }
        if i > 0, recording(ofSegment: i - 1) == k { return nil }
        return recordingName(k)
    }

    func recordingName(_ k: Int) -> String {
        guard let clips = footage?.clips, clips.indices.contains(k) else { return "" }
        return clips[k].url.deletingPathExtension().lastPathComponent
    }

    func recordingIndex(atSource t: Double) -> Int? {
        guard let f = footage else { return nil }
        let starts = f.starts
        return starts.indices.last { starts[$0] <= t + 1e-6 }
    }

    /// Rebuilds the clip list as `clips` (`sources[i]`: the old clip new clip i came from, nil if
    /// new) and moves edits, taps and blurs to match. One undo step unless `checkpointFirst` is off.
    func rearrange(_ clips: [FootageClip], sources: [Int?], checkpointFirst: Bool = true,
                           adjust: (inout EditList) -> Void = { _ in }) {
        guard let old = footage else { return }
        let new = Footage(clips)
        let remap = FootageRemap(old: old, new: new, sources: sources)
        if checkpointFirst { checkpoint() }
        var e = remap.edits(workingEdits)
        adjust(&e)
        touches = remap.touches(touches)
        censors = remap.censors(censors)
        hands = remap.hands(hands)
        typing = remap.typing(typing)
        footage = new
        sourceDuration = new.duration
        pauses = nil
        selectedClip = nil
        reload(edits: e)
    }

    func moveRecording(_ k: Int, by delta: Int) {
        guard let clips = footage?.clips, clips.indices.contains(k), clips.indices.contains(k + delta) else { return }
        var order = Array(clips.indices)
        order.swapAt(k, k + delta)
        rearrange(order.map { clips[$0] }, sources: order)
    }

    func removeRecording(_ k: Int) {
        guard let clips = footage?.clips, clips.count > 1, clips.indices.contains(k) else { return }
        let order = clips.indices.filter { $0 != k }
        rearrange(order.map { clips[$0] }, sources: order)
    }

    /// Asks for recordings to put at the playhead (splitting the clip there if it's mid-clip).
    func chooseClipsToInsert() {
        guard footage != nil else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Self.clipTypes
        panel.allowsMultipleSelection = true
        panel.message = "Choose recordings to insert at the playhead"
        if panel.runModal() == .OK { insertClips(panel.urls) }
    }

    func insertClips(_ urls: [URL]) {
        guard let current = footage, !urls.isEmpty else { return }
        let source = workingEdits.sourceTime(at: preview.time)
        Task {
            do {
                let added = try await checkedClips(urls, matching: shapeReference(current))
                guard sameFootage(current), place(added, atSource: source) != nil else { return }
                if touches.source == .detected || touches.source == .none { detectTaps(amendStep: true) }
            } catch let problem as ClipCheck.Problem {
                if case .differentShape = problem {
                    offerDifferentShapeAsDeviceTrack(urls, problem: problem)
                } else {
                    showClipProblem(problem, count: urls.count)
                }
            } catch {
                showClipProblem(error, count: urls.count)
            }
        }
    }

    /// Puts `added` at recording time `source` (splitting the clip there if it's mid-clip), as one
    /// undo step; everything after moves along. Returns where the first added clip now starts.
    func place(_ added: [FootageClip], atSource source: Double) -> Double? {
        guard var clips = footage?.clips, let k = recordingIndex(atSource: source) else { return nil }
        checkpoint()
        let local = source - Footage(clips).starts[k]
        var at = k
        if local > 0.1 && local < clips[k].duration - 0.1 {
            // Split the clip at the playhead; recording time doesn't move, so nothing else changes.
            let c = clips[k]
            clips.replaceSubrange(k...k, with: [
                FootageClip(url: c.url, duration: local, sourceIn: c.sourceIn),
                FootageClip(url: c.url, duration: c.duration - local, sourceIn: c.sourceIn + local),
            ])
            footage = Footage(clips)
            at = k + 1
        } else if local >= clips[k].duration - 0.1 {
            at = k + 1
        }
        let sources: [Int?] = Array(clips.indices[..<at]).map { $0 } + added.map { _ in nil } + Array(clips.indices[at...]).map { $0 }
        let newClips = Array(clips[..<at]) + added + Array(clips[at...])
        rearrange(newClips, sources: sources, checkpointFirst: false)
        return Footage(newClips).starts[at]
    }

    /// A take just recorded, into this project at the playhead (one undo step), with what it
    /// recorded of itself moved to where it lands: a Mac window's clicks and pointer, an agent's
    /// gestures, shortcuts as keycaps. A take of another shape is offered as a device track.
    func insertTake(_ url: URL, touches take: TouchSet?, keys: [Keystroke]) {
        guard let current = footage else { return }
        let source = workingEdits.sourceTime(at: preview.time)
        Task {
            do {
                let added = try await checkedClips([url], matching: shapeReference(current))
                guard sameFootage(current), let start = place(added, atSource: source) else { return }
                let knowsItself = take.map { !$0.tracks.isEmpty || $0.pointer != nil } ?? false
                mergeTake(take, keys: keys, at: start)
                documentLog.info("take placed at \(start) s: \(take?.tracks.count ?? 0) taps, pointer \(take?.pointer != nil), \(keys.count) keys")
                // Its own clicks are its taps; looking for drawn ones would replace them.
                if !knowsItself, touches.source == .detected || touches.source == .none { detectTaps(amendStep: true) }
            } catch let problem as ClipCheck.Problem {
                if case .differentShape = problem {
                    offerDifferentShapeAsDeviceTrack([url], problem: problem)
                } else {
                    showClipProblem(problem, count: 1)
                }
            } catch {
                showClipProblem(error, count: 1)
            }
        }
    }

    // MARK: Moving clips between Device 1 and the device rows

    /// Why video clip `i` can't go to a device row, or nil if it can.
    func cantMoveVideoClipToRow(_ i: Int) -> String? {
        let e = workingEdits
        guard e.segments.indices.contains(i) else { return "There's no such clip." }
        let seg = e.segments[i]
        if seg.freeze { return seg.isGap ? "A gap has nothing to move." : "A held frame can't move to another device." }
        if e.clipCount < 2 { return "It's the only clip of Device 1: split it first." }
        guard let k = recording(ofSegment: i), recordingIndex(atSource: seg.sourceEnd - 1e-4) == k else {
            return "This clip runs across two recordings: split it where they meet first."
        }
        if let k = recording(ofSegment: i), isScreenshot(k) { return "Screenshots stay on Device 1." }
        return nil
    }

    /// Moves video clip `i` onto a device row (nil: a new device of its own) at the same time.
    /// Device 1 is left with a gap there (or ends sooner, for its last clip). Its sound goes along
    /// as a Voice clip; its taps and blurs stay with Device 1's recording, so they're dropped.
    func moveVideoClipToRow(_ i: Int, row: UUID?) {
        if let why = cantMoveVideoClipToRow(i) { notify(why); return }
        guard !refuseLocked(.video), let f = footage, let k = recording(ofSegment: i) else { return }
        let e = workingEdits, seg = e.segments[i], start = e.starts[i]
        let clip = f.clips[k], offset = Footage(f.clips).starts[k]
        let fileStart = seg.sourceStart - offset + clip.sourceIn, fileEnd = seg.sourceEnd - offset + clip.sourceIn
        let leader = row.flatMap { r in extraTracks.first { $0.id == r } ?? extraTracks.first { $0.row == r } }
        if let leader, let hit = extraTracks.first(where: { $0.row == leader.row && $0.start < start + seg.duration - 0.01 && start < $0.start + $0.duration - 0.01 }) {
            notify("\(trackTitle(hit)) plays there at the same time. Choose another track, or a new one.")
            return
        }
        Task {
            var track: DeviceTrack
            if let leader {
                track = DeviceTrack(url: clip.url, duration: seg.duration, start: start)
                track.takeDevice(of: leader)
                track.lane = leader.row
            } else {
                guard let made = try? await makeDeviceTrack(clip.url, index: deviceRows.count) else {
                    notify("Couldn't read \(clip.url.lastPathComponent).")
                    return
                }
                track = made
                track.start = start
                track.duration = seg.duration
            }
            // A clip at another speed keeps it: the track plays its stretch of the file through an edit.
            if abs(seg.speed - 1) > 1e-4 {
                var own = EditList(duration: fileEnd)
                own.segments = [EditSegment(sourceStart: fileStart, sourceEnd: fileEnd, speed: seg.speed)]
                track.edits = own
                track.sourceIn = 0
            } else {
                track.sourceIn = fileStart
            }
            let hasSound = (try? await AVURLAsset(url: clip.url).loadTracks(withMediaType: .audio).isEmpty == false) ?? false
            var left = workingEdits
            guard left.segments.indices.contains(i), left.segments[i].id == seg.id else { return }
            if !left.deleteLeavingGap(segment: i) { left.delete(segment: i) }
            let step = beginOneStep()
            let first = deviceTracks.isEmpty
            extraTracks.append(track)
            if hasSound, audio.recordingVolume > 0 {
                var sound = AudioClip(url: clip.url, lane: .voice, start: start - preview.trimStart)
                sound.sourceIn = fileStart
                sound.duration = seg.duration
                sound.speed = seg.speed
                sound.volume = audio.recordingVolume
                audio.clips.append(sound)
                loadAudioInfo(clip.url)
            }
            if first, leader == nil { applyLayoutWithoutCheckpoint(.sideBySide) }
            selectedClip = nil
            await applyEdits(left)
            endOneStep(from: step)
            selection = .deviceTrack(track.id)
            updateSummary()
        }
    }

    /// Why a device-row clip can't go onto Device 1, or nil.
    func cantMoveDeviceClipToVideo(_ id: UUID) -> String? {
        guard let t = extraTracks.first(where: { $0.id == id }) else { return "There's no such clip." }
        if t.isFaceCam { return "A face cam stays a bubble." }
        if t.url.isStillImage { return "Add a screenshot to Device 1 with Import." }
        if t.edits != nil { return "This clip has cuts of its own: it can't join Device 1's recording as it is." }
        if footage == nil || !canEdit { return "Device 1 shows a screenshot: only recordings take more clips." }
        return nil
    }

    /// Moves a device-row clip onto Device 1 at its time: Device 1's clips from there on move
    /// later to make room. Only a recording of Device 1's shape fits.
    func moveDeviceClipToVideo(_ id: UUID) {
        if let why = cantMoveDeviceClipToVideo(id) { notify(why); return }
        guard !refuseLocked(.video), let t = extraTracks.first(where: { $0.id == id }), let current = footage else { return }
        let source = workingEdits.sourceTime(at: t.start)
        Task {
            do {
                var added = try await checkedClips([t.url], matching: shapeReference(current))
                guard sameFootage(current), !added.isEmpty else { return }
                added[0] = FootageClip(url: t.url, duration: min(t.duration, added[0].duration - t.sourceIn), sourceIn: t.sourceIn)
                let step = beginOneStep()
                removeDeviceTrack(id)
                _ = place(added, atSource: source)
                endOneStep(from: step)
                notify("Moved onto Device 1")
            } catch let problem as ClipCheck.Problem {
                if case .differentShape = problem {
                    notify("That recording is a different shape from Device 1's, so it stays on its own device.")
                } else {
                    showClipProblem(problem, count: 1)
                }
            } catch {
                showClipProblem(error, count: 1)
            }
        }
    }

    /// Adds a take's taps, pointer and keycaps, its times moved on by `start` (recording seconds).
    func mergeTake(_ take: TouchSet?, keys: [Keystroke], at start: Double) {
        if let take, !take.tracks.isEmpty || take.pointer != nil {
            let shift = Float(start)
            var merged = touches
            merged.tracks += take.tracks.map { TouchTrack(points: $0.points.map { TouchPoint(t: $0.t + shift, x: $0.x, y: $0.y) }) }
            merged.tracks.sort { $0.begin < $1.begin }
            if let p = take.pointer?.remapped({ $0 + start }) {
                if var have = merged.pointer {
                    have.path = TouchTrack(points: (have.path.points + p.path.points).sorted { $0.t < $1.t })
                    have.scroll = PointerPath.scrolled([have.scroll, p.scroll].compactMap { $0 })
                    merged.pointer = have
                } else {
                    merged.pointer = p
                }
            }
            if !take.tracks.isEmpty, merged.source == .none { merged.source = take.source }
            touches = merged
        }
        if !keys.isEmpty {
            // Keycaps are titles, in the edited video's time.
            let t0 = preview.trimStart
            let moved = keys.map { Keystroke(t: $0.t + start, keys: $0.keys, until: $0.until.map { $0 + start }) }
            typing.append(TypedText(recorded: moved))
            titles += Keystrokes.titles(moved).map { title in
                var t = title
                t.start = max(0, (workingEdits.editedTime(ofSource: title.start) ?? title.start) - t0)
                return t
            }
        }
    }

    /// Swaps in another recording for clip `k` (a new take, say): edits, taps and blurs keep their
    /// times where they still fit.
    func chooseReplacement(for k: Int) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Self.clipTypes
        panel.message = "Choose the recording to use instead of “\(recordingName(k))”"
        if panel.runModal() == .OK, let url = panel.url { replaceRecording(k, with: url) }
    }

    func replaceRecording(_ k: Int, with url: URL) {
        guard let current = footage, current.clips.indices.contains(k) else { return }
        Task {
            do {
                // Must fit the other clips (a project's only clip can be swapped for anything).
                var others = current
                others.clips.remove(at: k)
                let new = try await checkedClips([url], matching: others.clips.isEmpty ? url : shapeReference(others))
                guard sameFootage(current), var clips = footage?.clips else { return }
                clips[k] = new[0]
                rearrange(clips, sources: Array(clips.indices))
                if touches.source == .detected || touches.source == .none { detectTaps(amendStep: true) }
            } catch {
                showClipProblem(error, count: 1)
            }
        }
    }

    static let clipTypes: [UTType] = [.movie, .mpeg4Movie, .quickTimeMovie, .png, .jpeg, .heic, .image]

    /// The clip new ones must match: the first recording (screenshots are turned to fit it), else the first clip.
    func shapeReference(_ f: Footage) -> URL {
        (f.clips.first { !MediaInput.isImage($0.url) } ?? f.clips[0]).url
    }

    func isScreenshot(_ k: Int) -> Bool {
        guard let clips = footage?.clips, clips.indices.contains(k) else { return false }
        return MediaInput.isImage(clips[k].url)
    }

    func hold(of k: Int) -> Double { footage?.clips.indices.contains(k) == true ? footage!.clips[k].duration : 0 }

    /// How long a screenshot clip stays on screen. Its clip on the timeline grows or shrinks with it.
    func setHold(_ k: Int, seconds: Double) {
        guard isScreenshot(k), var clips = footage?.clips else { return }
        let old = clips[k].duration
        clips[k].duration = min(StillClip.maxHold, max(0.5, seconds))
        let start = Footage(clips).starts[k], now = clips[k].duration
        rearrange(clips, sources: Array(clips.indices)) { e in
            // A clip that showed the whole screenshot keeps showing all of it.
            for i in e.segments.indices where !e.segments[i].freeze
                && abs(e.segments[i].sourceStart - start) < 1e-3 && abs(e.segments[i].sourceEnd - (start + min(old, now))) < 1e-3 {
                e.segments[i].sourceEnd = start + now
            }
        }
    }

    /// Reads each file and checks it can share the device with `reference`.
    func checkedClips(_ urls: [URL], matching reference: URL) async throws -> [FootageClip] {
        let ref = try await ClipCheck.info(reference)
        var out: [FootageClip] = []
        for url in urls {
            let info = try await ClipCheck.info(url)
            try ClipCheck.check(info, against: ref)
            out.append(FootageClip(url: url, duration: info.duration))
        }
        return out
    }

    func showClipProblem(_ error: Error, count: Int) {
        let alert = NSAlert()
        alert.messageText = count == 1 ? "Couldn't use that recording" : "Couldn't use those recordings"
        alert.informativeText = (error as? ClipCheck.Problem)?.description ?? Self.friendly(error)
        alert.runModal()
    }

    // MARK: Pauses


    func findPauses() {
        guard let footage, !preview.isStill, !findingPauses else { return }
        findingPauses = true
        let taps = touches.tracks.map(\.begin)
        Task {
            defer { findingPauses = false }
            let found = (try? await IdleDetection.find(footage, breaks: taps)) ?? []
            guard sameFootage(footage) else { return }
            pauses = found
        }
    }

    /// Finds the pauses if they aren't known yet, and waits for them.
    func ensurePauses() async {
        guard let footage, !preview.isStill, pauses == nil else { return }
        let found = (try? await IdleDetection.find(footage, breaks: touches.tracks.map(\.begin))) ?? []
        guard sameFootage(footage), pauses == nil else { return }
        pauses = found
    }

    /// The recording time trimming would remove, keeping `keep` seconds of each pause
    /// (skipping pauses that have already been cut from the current edits).
    func pauseCuts(keep: Double) -> [Pause] {
        let e = workingEdits
        // A foldable's fold is part of the action, though the screen recorded shows nothing of
        // it (the phone turns, and the cover's recording is another file): it's never cut, nor
        // the moment before it and a beat on the screen it lights.
        let folds = foldMarkers.map { fold -> Pause in
            let at = e.sourceTime(at: fold.at)
            return Pause(start: at - 0.4, end: at + fold.duration + 1.0)
        }
        return IdleDetection.cuts(IdleDetection.cuts(for: pauses ?? [], keep: keep, sourceDuration: sourceDuration), keeping: folds).filter { p in
            e.editedSpans(sourceStart: p.start, sourceEnd: p.end).reduce(0) { $0 + ($1.1 - $1.0) } > 0.05
        }
    }

    /// The edited video's length after trimming.
    func durationAfterTrimmingPauses(keep: Double) -> Double {
        var e = workingEdits
        e.removeSource(pauseCuts(keep: keep))
        return e.duration
    }

    /// The edited timeline ranges trimming would remove (for highlighting).
    func pauseHighlights(keep: Double) -> [ClosedRange<Double>] {
        let e = workingEdits
        return pauseCuts(keep: keep).compactMap { p in
            guard let a = e.editedTime(ofSource: p.start), let b = e.editedTime(ofSource: max(p.start, p.end - 0.001)), b > a else { return nil }
            return a...b
        }
    }

    func trimPauses(keep: Double) {
        let cuts = pauseCuts(keep: keep)
        guard !cuts.isEmpty else { return }
        var e = workingEdits
        e.removeSource(cuts)
        apply(e)
    }

    /// Segments for the timeline: start, length and a badge ("2×", "Freeze").
    /// The edited video's clips, each with its segment's id so views keep track of it across edits.
    var clipSegments: [(id: UUID, start: Double, duration: Double, label: String?)] {
        guard let edits else { return [] }
        return zip(edits.segments, edits.starts).map { s, start in
            let label: String? = s.isGap ? "Gap" : s.freeze ? "Freeze" : s.speed != 1 ? String(format: s.speed < 1 ? "%.2g×" : "%g×", s.speed) : nil
            return (s.id, start, s.duration, label)
        }
    }

    var canEdit: Bool { input != nil && !preview.isStill && sourceDuration > 0 }
    var hasEdits: Bool { edits != nil }
    var canDeleteClip: Bool {
        if let id = editableDeviceTrack { return (extraTracks.first { $0.id == id }?.edits?.segments.count ?? 1) > 1 }
        return (edits?.segments.count ?? 1) > 1
    }

    func apply(_ new: EditList) {
        checkpoint()
        if effectsFollowClips { ripple(from: workingEdits, to: new) }
        reload(edits: new)
    }

    /// `new` as the edit, as the timeline's own edits make it (titles, moves and audio follow
    /// their footage), once the preview has it.
    func applyEdits(_ new: EditList) async {
        checkpoint()
        ripple(from: workingEdits, to: new)
        await reload(edits: new)?.value
    }

    /// Keeps titles, moves and audio with the footage they sit on when clips are cut, moved,
    /// sped up or frozen: each start and end follows its recording moment to where it now plays.
    /// Something whose footage was deleted moves to where the cut is. (Blurs are kept in
    /// recording time already.)
    func ripple(from old: EditList, to new: EditList) {
        guard old != new else { return }
        let t0 = preview.trimStart
        func map(_ out: Double) -> Double {
            guard old.segmentIndex(at: t0 + out) != nil else { return out }
            return max(0, old.moved(t0 + out, to: new) - t0)
        }
        for i in titles.indices {
            let a = max(0, map(titles[i].start)), b = map(titles[i].start + titles[i].duration)
            titles[i].start = a
            titles[i].duration = b - a > 0.3 ? b - a : titles[i].duration
        }
        for i in callouts.indices {
            let a = max(0, map(callouts[i].start)), b = map(callouts[i].end)
            callouts[i].start = a
            callouts[i].duration = b - a > 0.3 ? b - a : callouts[i].duration
        }
        shots = shots.map { $0.rippled(map) }
        for i in audio.clips.indices where audio.clips[i].lane != .music || audio.clips[i].start > 0.01 {
            audio.clips[i].start = max(0, map(audio.clips[i].start))
        }
        // Captions, rotation markers and device tracks are timed from the start of the video
        // (not the trim). A time from the recording's end on (a Sequence device, Device 1's
        // handoff) moves with the end, by however much the recording got longer or shorter.
        let grew = new.duration - old.duration
        func mapAbsolute(_ t: Double) -> Double {
            t >= old.duration - 1e-3 ? t + grew : max(0, map(t - t0) + t0)
        }
        var cues = captions.cues
        for i in cues.indices {
            let a = mapAbsolute(cues[i].start), b = mapAbsolute(cues[i].end)
            if b - a > 0.15 {
                cues[i].words = cues[i].words.map { w in
                    CaptionWord(text: w.text, start: min(max(a, mapAbsolute(w.start)), b), end: min(max(a, mapAbsolute(w.end)), b))
                }
                cues[i].start = a
                cues[i].end = b
            } else {
                // Its speech was cut: it keeps its length where the cut is, as a title does.
                cues[i].retime(start: a, end: a + cues[i].duration)
            }
        }
        if cues != captions.cues { captions.cues = cues }
        var markers = rotationMarkers
        for i in markers.indices { markers[i].at = mapAbsolute(markers[i].at) }
        if markers != rotationMarkers { rotationMarkers = markers }
        var folds = foldMarkers
        for i in folds.indices { folds[i].at = mapAbsolute(folds[i].at) }
        if folds != foldMarkers { foldMarkers = folds }
        var tracks = extraTracks
        for i in tracks.indices {
            // A device's own rotations go with it.
            let shift = mapAbsolute(tracks[i].start) - tracks[i].start
            tracks[i].start += shift
            for k in tracks[i].rotationMarkers.indices { tracks[i].rotationMarkers[k].at += shift }
        }
        if tracks != extraTracks { extraTracks = tracks }
        if let end = primaryVisibleEnd { primaryVisibleEnd = mapAbsolute(end) }
    }

    /// Shows `new` (nil when it's the untouched recording) without recording an undo step.
    /// Returns the task that rebuilds the preview, for a caller that has to wait for it.
    @discardableResult
    func reload(edits new: EditList) -> Task<Void, Never>? {
        let identity = new.isIdentity(sourceDuration: sourceDuration)
        edits = identity ? nil : new
        if let i = selectedClip, (edits?.segments.count ?? 1) <= i { selectedClip = nil }
        guard let footage else { return nil }
        let target = edits
        return Task {
            await preview.load(footage, edits: target)
            foldTrimIntoLastStep()
            preview.setTouches(editedTouches)
            pushCensors()
            pushHands()
            updateSummary()
        }
    }

    func splitAtPlayhead() {
        // A selected audio clip under the playhead splits instead of the video.
        if selectedAudio != nil, splitAudioAtPlayhead() { return }
        // So does a selected device track's recording.
        if let id = editableDeviceTrack {
            editDeviceTrack(id, "Split") { e, t in e.split(at: t) }
            return
        }
        guard canEdit else {
            if splitAudioAtPlayhead() { return }
            notify(preview.isStill ? "A screenshot has nothing to split. Split works on recordings and on audio clips."
                                   : "Open a recording to split it.")
            return
        }
        var e = workingEdits
        if e.split(at: preview.time) { apply(e) } else if !splitAudioAtPlayhead() {
            notify("Move the playhead inside a clip to split it (not on a cut or an end).")
        }
    }

    /// The clip edits act on: the selected one, else the one under the playhead.
    func targetClip(in e: EditList) -> Int? {
        if let i = selectedClip, e.segments.indices.contains(i) { return i }
        return e.segmentIndex(at: preview.time)
    }

    func deleteClipAtPlayhead() {
        if let id = editableDeviceTrack {
            editDeviceTrack(id, "Delete Clip") { e, t in
                guard e.segments.count > 1, let i = e.segmentIndex(at: t) else { return false }
                e.delete(segment: i)
                return true
            }
            return
        }
        checkpoint()
        var e = workingEdits
        if let i = targetClip(in: e), e.segments[i].isGap { deleteGap(i); return }
        guard let i = targetClip(in: e), e.clipCount > 1 else {
            notify("There's only one clip, so there's nothing to delete. Split it first (⌘B), then delete a part.")
            return
        }
        e.delete(segment: i)
        selectedClip = nil
        apply(e)
    }

    // MARK: Gaps

    /// ⌫: deletes the picked clip (else the one under the playhead) but leaves its time as a gap,
    /// where the background shows, so nothing after it moves. On a gap, closes it.
    func deleteClipLeavingGap() {
        if editableDeviceTrack != nil { deleteClipAtPlayhead(); return }
        guard !refuseLocked(.video) else { return }
        var e = workingEdits
        guard let i = targetClip(in: e) else { return }
        if e.segments[i].isGap { deleteGap(i); return }
        guard e.deleteLeavingGap(segment: i) else {
            notify(i == e.segments.count - 1 && e.clipCount > 1
                   ? "Nothing comes after the last clip, so there's no gap to keep: use Ripple Delete (⇧⌫)."
                   : "There's only one clip, so there's nothing to delete. Split it first (⌘B), then delete a part.")
            return
        }
        apply(e)
    }

    /// Removes gap `i`: what follows moves up.
    func deleteGap(_ i: Int) {
        guard !refuseLocked(.video) else { return }
        var e = workingEdits
        guard e.deleteGap(segment: i) else { return }
        selectedClip = nil
        apply(e)
    }

    var hasGaps: Bool { edits?.hasGaps ?? false }

    /// The Position tool's drop: clip `i` moved `d` seconds in time, leaving or closing gaps;
    /// ⇧ (`rippleLater`) takes everything after it along.
    func positionClip(_ i: Int, by d: Double, rippleLater: Bool) {
        guard !refuseLocked(.video) else { return }
        var e = workingEdits
        let moved = e.position(segment: i, by: d, rippleLater: rippleLater)
        guard abs(moved) > 1e-3 else {
            if abs(d) > 0.05 {
                notify(d < 0 ? "There's no gap before this clip to move into." : "The next clip is in the way: ⇧-drag to move it along too.")
            }
            return
        }
        if abs(moved - d) > 0.05 { notify("Moved as far as the gap goes") }
        selectedClip = nil
        apply(e)
    }

    /// Removes every gap on the video track.
    func closeGaps() {
        guard !refuseLocked(.video) else { return }
        var e = workingEdits
        guard e.closeGaps() else { notify("There are no gaps on the video track."); return }
        selectedClip = nil
        apply(e)
        notify("Gaps closed")
    }

    /// Removes the trimmed-in range [in, out) from the middle of the video.
    func cutTrimmedRange() {
        let start = preview.trimStart, end = preview.trimEnd
        guard start > 0.02 || end < preview.duration - 0.02 else {
            notify("Set an In or Out point first (I / O, or drag the trim handles) to cut a range.")
            return
        }
        var e = workingEdits
        e.cut(from: start, to: end)
        checkpoint()
        if effectsFollowClips { ripple(from: workingEdits, to: e) }
        let task = reload(edits: e)
        Task {
            await task?.value
            preview.setTrim(start: 0, end: preview.duration)
        }
    }

    /// The transition into clip `i` (from the clip before it), nil for a plain cut.
    func transition(intoClip i: Int) -> TransitionKind? {
        guard let e = edits, e.segments.indices.contains(i), i > 0 else { return nil }
        return e.segments[i].transition
    }

    /// Sets how the device leaves clip `i - 1` and arrives in clip `i` (nil: a plain cut).
    /// Only the device moves, so the video isn't rebuilt.
    func setTransition(_ kind: TransitionKind?, intoClip i: Int) {
        guard var e = edits, e.segments.indices.contains(i), i > 0 else { NSSound.beep(); return }
        checkpoint()
        e.segments[i].transition = kind
        edits = e
        preview.setEdits(e)
    }

    /// How the device arrives at the start of the video (nil: as the motion preset brings it).
    var entrance: TransitionKind? { edits?.segments.first?.transition }
    /// How the device leaves at the end (nil: it stays).
    var exitMove: TransitionKind? { edits?.exit }

    func setEntrance(_ kind: TransitionKind?) {
        checkpoint()
        var e = workingEdits
        guard !e.segments.isEmpty else { return }
        e.segments[0].transition = kind
        edits = e.isIdentity(sourceDuration: sourceDuration) ? nil : e
        preview.setEdits(edits)
    }

    /// `step: false` when it's part of a larger change that is one undo step already.
    func setExit(_ kind: TransitionKind?, step: Bool = true) {
        if step { checkpoint() }
        var e = workingEdits
        e.exit = kind
        edits = e.isIdentity(sourceDuration: sourceDuration) ? nil : e
        preview.setEdits(edits)
    }

    /// The same transition at every cut.
    func setTransitionAtAllCuts(_ kind: TransitionKind?) {
        guard var e = edits, e.segments.count > 1 else { NSSound.beep(); return }
        checkpoint()
        for i in e.segments.indices.dropFirst() { e.segments[i].transition = kind }
        edits = e
        preview.setEdits(e)
    }

    /// Moves clip `i`'s start (`leading`) or end to edited time `t`, as one undo step. For a
    /// freeze, the end sets how long it holds. Beeps when the clip can't grow that way.
    func trimClip(_ i: Int, leading: Bool, toEdited t: Double) {
        var e = workingEdits
        guard e.segments.indices.contains(i) else { return }
        let seg = e.segments[i], start = e.starts[i], end = start + seg.duration
        if seg.freeze {
            guard !leading else { NSSound.beep(); return }
            checkpoint()
            e.setHold(t - start, segment: i)
            apply(e)
            return
        }
        // Edited seconds on the clip are recording seconds times its speed.
        let changed = leading
            ? e.trim(segment: i, sourceStart: seg.sourceStart + (t - start) * seg.speed, recordingLength: sourceDuration)
            : e.trim(segment: i, sourceEnd: seg.sourceEnd + (t - end) * seg.speed, recordingLength: sourceDuration)
        guard changed else { NSSound.beep(); return }
        checkpoint()
        apply(e)
    }

    /// Slips clip `i`: it shows `seconds` of recording later (earlier when negative), in the same
    /// place for the same time. Nothing else on the timeline moves (the taps go with the footage,
    /// as they're part of it). Beeps when the clip can't slip that way.
    func slipClip(_ i: Int, by seconds: Double) {
        var e = workingEdits
        guard !refuseLocked(.video), e.slip(segment: i, by: seconds, recordingLength: sourceDuration) else { NSSound.beep(); return }
        checkpoint()
        reload(edits: e)
    }

    /// What clip `i` would show (recording seconds, from the clip's recording start) slipped by
    /// `seconds`, as far as it can go; nil when it can't slip that way at all.
    func slipPreview(_ i: Int, by seconds: Double) -> ClosedRange<Double>? {
        var e = workingEdits
        guard e.slip(segment: i, by: seconds, recordingLength: sourceDuration) else { return nil }
        let seg = e.segments[i]
        // In that recording's own seconds (the footage runs several recordings end to end).
        let starts = footage?.starts ?? [0]
        let k = starts.lastIndex { $0 <= seg.sourceStart + 1e-6 } ?? 0
        let base = starts[k] - (footage?.clips.indices.contains(k) == true ? footage!.clips[k].sourceIn : 0)
        return (seg.sourceStart - base)...(seg.sourceEnd - base)
    }

    /// The cut before clip `i` can be moved (both clips are footage, not a held frame).
    func canRoll(before i: Int) -> Bool {
        guard let e = edits, i > 0, e.segments.indices.contains(i) else { return false }
        return !e.segments[i - 1].freeze && !e.segments[i].freeze
    }

    /// Moves the cut before clip `i` to edited time `t`: the clip before it gets longer by as much
    /// as clip `i` gets shorter (or the other way), so nothing after the cut moves, and titles and
    /// moves stay where they are. Beeps when it can't move that way.
    func rollCut(before i: Int, toEdited t: Double) {
        var e = workingEdits
        guard i > 0, e.segments.indices.contains(i), !refuseLocked(.video),
              e.roll(cut: i - 1, by: t - e.starts[i], recordingLength: sourceDuration) else { NSSound.beep(); return }
        checkpoint()
        reload(edits: e)
    }

    /// Moves clip `from` to play before the clip at `to` (`to` = the clip count: last).
    func moveClip(_ from: Int, to: Int) {
        var e = workingEdits
        guard e.segments.indices.contains(from), to != from, to != from + 1 else { return }
        checkpoint()
        e.move(segment: from, to: to)
        selectedClip = e.segments.firstIndex { $0.id == edits?.segments[from].id }
        apply(e)
    }

    func setClipSpeed(_ speed: Double) {
        if let id = editableDeviceTrack {
            editDeviceTrack(id, "Speed") { e, t in
                guard let i = e.segmentIndex(at: t), !e.segments[i].freeze else { return false }
                e.setSpeed(speed, segment: i)
                return true
            }
            return
        }
        checkpoint()
        var e = workingEdits
        guard let i = targetClip(in: e), !e.segments[i].freeze else { NSSound.beep(); return }
        e.setSpeed(speed, segment: i)
        apply(e)
    }

    var speedAtPlayhead: Double? {
        if let id = editableDeviceTrack, let t = extraTracks.first(where: { $0.id == id }) {
            guard let e = t.edits else { return 1 }
            guard let i = e.segmentIndex(at: preview.time - t.start + t.sourceIn) else { return nil }
            return e.segments[i].freeze ? nil : e.segments[i].speed
        }
        guard let e = edits, let i = targetClip(in: e) else { return edits == nil ? 1 : nil }
        return e.segments[i].freeze ? nil : e.segments[i].speed
    }

    func freezeAtPlayhead(seconds: Double) {
        if let id = editableDeviceTrack {
            editDeviceTrack(id, "Freeze Frame") { e, t in e.freeze(at: t, seconds: seconds); return true }
            return
        }
        var e = workingEdits
        e.freeze(at: preview.time, seconds: seconds)
        apply(e)
    }

    /// How long a screenshot project plays. Titles and moves keep their times.
    /// (The screenshot's own length, `primaryDuration`: device tracks can make the scene longer.)
    func setStillLength(_ seconds: Double) {
        guard preview.isStill, let f = footage, f.clips.count == 1, abs(seconds - preview.primaryDuration) > 0.01 else { return }
        checkpoint()
        let url = f.clips[0].url
        preview.stillDuration = seconds
        sourceDuration = seconds
        footage = .single(url, duration: seconds)
        Task {
            await preview.load(.single(url, duration: seconds), edits: nil)
            sourceDuration = preview.primaryDuration
            footage = .single(url, duration: preview.primaryDuration)
        }
    }

    func resetEdits() { apply(EditList(duration: sourceDuration)) }

    /// `amendStep`: the result belongs to the change just made (adding clips), so it joins that
    /// undo step instead of becoming one of its own.
    func detectTaps(amendStep: Bool = false) {
        guard let footage, !preview.isStill else { return }
        // A page Bezelcut drew has no taps to find, and its quiet stretches are meant.
        guard !isDrawn(footage) else { directsAfterScan = false; return }
        detectingTaps = true
        tapStatus = ""
        showTapActivity(("Looking for taps", 0))
        // Only the latest scan reports progress and clears up after itself: one still winding
        // down (for a recording since replaced) must not switch off the scan that followed it.
        tapScan += 1
        let scan = tapScan
        tapTask = Task {
            // The first pass belongs to the scan a new recording opens with, whether or not it got to run.
            defer {
                if scan == tapScan {
                    if detectingTaps { tapActivity = nil; if !scanningPrivacy { activity = nil } }
                    detectingTaps = false
                    directsAfterScan = false
                }
            }
            do {
                // A Mac window's recording knows its clicks: those are the taps. Anything else is
                // looked through for touch indicators recorded into it.
                let recorded = footage.clips.count == 1 ? Self.recordedTouches.removeValue(forKey: footage.clips[0].url) : nil
                // Its shortcuts, as keycaps (a new recording: its times are the video's).
                if footage.clips.count == 1, let keys = Self.recordedKeys.removeValue(forKey: footage.clips[0].url) {
                    titles += Keystrokes.titles(keys)
                    if !keys.isEmpty { typing.append(TypedText(recorded: keys)) }
                }
                let found: TouchSet
                if let recorded {
                    found = recorded
                } else {
                    found = try await TouchDetection.detect(footage) { p in
                        Task { @MainActor in if self.detectingTaps, scan == self.tapScan { self.showTapActivity(("Looking for taps", p)) } }
                    }
                }
                try Task.checkCancellation()
                guard self.sameFootage(footage), scan == tapScan else { return }
                // No touch indicators (a Simulator recording): look for where the screen changes,
                // so there is still something to suggest zooms from.
                if found.isEmpty, touches.isEmpty {
                    let moments = try await ActivityDetection.find(footage) { p in
                        Task { @MainActor in
                            if self.detectingTaps, scan == self.tapScan { self.showTapActivity(("Looking for moments to zoom in on", p)) }
                        }
                    }
                    try Task.checkCancellation()
                    guard self.sameFootage(footage), scan == tapScan else { return }
                    activities = moments
                } else {
                    activities = []
                    sections = []
                }
                if touches.source == .manual || touches.source == .imported, found.isEmpty {
                    tapStatus = "No recorded touch indicators found"
                } else {
                    let firstScan = history.count == 1
                    // Found on the file as recorded: turned as the recording is.
                    touches = CropSettings.turn(found, by: crop.turns)
                    // Recorded clicks drew nothing into the video to paint over.
                    style.hideIndicators = !found.isEmpty && recorded == nil
                    let n = found.tracks.count
                    tapStatus = found.isEmpty ? "" : recorded != nil ? "\(n) click\(n == 1 ? "" : "s") recorded. Ripples added."
                        : "Found \(n) tap\(n == 1 ? "" : "s") in the recording. Ripples added."
                    // Detection on open is part of loading, not a step to undo.
                    if firstScan { resetHistory() } else if amendStep { amendLastStep() }
                    // (Not `firstScan`: the backdrop picked from the video can settle into an undo
                    // step of its own while the scan runs.)
                    if directsAfterScan {
                        directsAfterScan = false
                        showTapActivity(("Directing the video", nil))
                        await directFirstPass(footage)
                    }
                }
            } catch {
                tapStatus = error is CancellationError ? "" : Self.friendly(error)
            }
        }
    }

    /// The first pass over a newly opened recording, so its first export already moves: long
    /// pauses are shortened, the suggested zooms are added and the device leaves at the end.
    /// Together they are one undo step: Undo brings back the plain recording.
    func directFirstPass(_ footage: Footage) async {
        let still = (try? await IdleDetection.find(footage, breaks: touches.tracks.map(\.begin))) ?? []
        // Only on the recording as it was opened: not if it was swapped, cut or given moves meanwhile.
        guard sameFootage(footage), !Task.isCancelled, edits == nil, shots.isEmpty else { return }
        // Whatever settled while scanning (the backdrop picked from the video, a look chosen
        // already) is the plain recording that Undo returns to; nothing below adds a step.
        checkpoint()
        let plain = historyIndex
        pauses = still
        // A second of each pause stays: longer than Trim Pauses keeps by default, since nobody asked.
        // The ending needs room: time for the camera to pull back from a last zoom, a beat on
        // the result, and the device leaving.
        let tail = 2.6
        let cuts = pauseCuts(keep: 1.0).compactMap { cut -> Pause? in
            guard cut.end >= sourceDuration - 0.05 else { return cut }
            let from = cut.start + (tail - 1.0)
            return from < cut.end - 0.1 ? Pause(start: from, end: cut.end) : nil
        }
        // A stretch of empty screen (an app showing nothing while it loads) goes whole: a
        // second of a blank screen is a second of nothing. (Not the opening or the ending.)
        let blank = ((try? await BlankDetection.find(footage)) ?? [])
            .filter { $0.start > 0.2 && $0.end < sourceDuration - 0.3 }
            .map { Pause(start: $0.start, end: $0.end) }
        guard sameFootage(footage), !Task.isCancelled, edits == nil, shots.isEmpty else { return }
        var e = workingEdits
        e.removeSource(cuts + blank)
        // The video ends held on the result, as a viewer last sees what the app did (a device
        // leaving ends on an empty frame; choose that, with an outro card after it, in Edit).
        e.exit = nil
        // The recording starts playing as it opens; a reload pauses it, which here nobody asked for.
        let wasPlaying = preview.isPlaying
        // What's on the timeline already (a foldable's folds, marked as it was recorded) stays
        // with its footage as the pauses close up.
        ripple(from: workingEdits, to: e)
        await reload(edits: e)?.value
        guard sameFootage(footage), !Task.isCancelled else { return }
        if wasPlaying { preview.play() }
        // The camera: the director's shots, framing each control tapped (or where the screen
        // changes); failing that (nothing to follow), the suggested zooms.
        await findTapTargets()
        guard sameFootage(footage), !Task.isCancelled else { return }
        let directed = applyDirector()
        if directed { selectedShot = nil }
        let zooms = directed ? [] : zoomSuggestions
        for t in zooms { addTapZoom(atEdited: t) }
        // No zoom runs into the ending: each is over a second before the device leaves.
        let last = preview.trimEnd - preview.trimStart - 1.0
        for i in shots.indices where shots[i].kind != .keyframes && shots[i].start + shots[i].duration > last {
            shots[i].duration = max(1.2, last - shots[i].start)
        }
        var did: [String] = []
        if !cuts.isEmpty { did.append("shortened \(cuts.count) pause\(cuts.count == 1 ? "" : "s")") }
        if !blank.isEmpty { did.append("cut \(blank.count) blank screen\(blank.count == 1 ? "" : "s")") }
        if directed { did.append("directed the camera") }
        if !zooms.isEmpty { did.append("added \(zooms.count) zoom\(zooms.count == 1 ? "" : "s")") }
        // One step, even if part of it settled into history while the preview was rebuilt.
        if history.count > plain + 1 {
            history.removeSubrange((plain + 1)...)
            historyIndex = plain
        }
        checkpoint()
        if historyIndex == plain + 1 { firstPassStep = (history[plain], history[historyIndex]) }
        guard !did.isEmpty else { return }
        let text = did.joined(separator: " and ")
        directedSummary = text.prefix(1).uppercased() + text.dropFirst()
        directedState = snapshot
        directedSummaryTask?.cancel()
        directedSummaryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(12))
            guard !Task.isCancelled else { return }
            self?.directedSummary = nil
        }
    }

    /// Takes the first pass back (while nothing else has been done since), and hides its summary.
    func undoFirstPass() {
        if snapshot == directedState, canUndo { undo() }
        dismissDirectedSummary()
    }

    func dismissDirectedSummary() {
        directedSummaryTask?.cancel()
        directedSummary = nil
        directedState = nil
        polishIssues = nil
        summaryUndoable = true
        summaryUndoHelp = nil
    }

    /// Shows what an automatic edit did in the toolbar, with its Undo (`undoable`: it changed
    /// something), for `seconds` (nil: until it's dismissed or something else replaces it).
    func showDirectedSummary(_ text: String, for seconds: Double?, undoable: Bool = true, undoHelp: String? = nil) {
        directedSummary = text
        directedState = undoable ? snapshot : nil
        summaryUndoable = undoable
        summaryUndoHelp = undoHelp
        directedSummaryTask?.cancel()
        guard let seconds else { return }
        directedSummaryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.directedSummary = nil
            self?.polishIssues = nil
        }
    }

}
