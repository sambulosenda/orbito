import AnimatorKit
import AppKit

/// Cutting to the music: where its beats fall in the video, and lining the video up with them.
/// The beat of each music file is found once (BeatDetection), when it's added or the project opens.
extension AppModel {
    /// The music the video is cut to: the longest clip on the music lane whose beat is known.
    var beatClip: AudioClip? {
        guard !offLanes.contains(.music) else { return nil }
        return audio.clips.filter { $0.lane == .music && beatGrids[$0.url] != nil }.max { length(of: $0) < length(of: $1) }
    }

    /// The beats (or, with `bars`, the bar lines) of `clip` in video seconds, over the time it
    /// plays (again each time round when it loops).
    func beats(of clip: AudioClip, bars: Bool = false) -> [Double] {
        guard let grid = beatGrids[clip.url] else { return [] }
        return plays(of: clip, bars ? grid.bars : grid.beats).map(\.time)
    }

    /// When each of `list` (seconds of the music's file, in order) is heard in the video, and
    /// which of them it is: over the time `clip` plays, again each time round when it loops.
    private func plays(of clip: AudioClip, _ list: [Double]) -> [(time: Double, index: Int)] {
        let end = clip.start + length(of: clip)
        let file = audioLengths[clip.url] ?? 0
        let lap = clip.loop && file > clip.sourceIn + 0.5 ? (file - clip.sourceIn) / clip.rate : .infinity
        var out: [(Double, Int)] = []
        var from = clip.start
        while from < end {
            for (i, b) in list.enumerated() where b >= clip.sourceIn {
                let t = from + (b - clip.sourceIn) / clip.rate
                if t > end || t > from + lap { break }
                out.append((t, i))
            }
            guard lap.isFinite else { break }
            from += lap
        }
        return out
    }

    /// The music's drops in video seconds: the bar lines where it hits after something quieter
    /// (`BeatGrid.drops`). None without music whose beat is known.
    var musicDrops: [Double] {
        guard let clip = beatClip, let grid = beatGrids[clip.url] else { return [] }
        return plays(of: clip, grid.drops).map(\.time)
    }

    /// The shape of the music the video is cut to, for an agent, in video seconds: its tempo,
    /// bar lines, how loud each bar is (a digit a bar, 0 quiet to 9 the loudest), its drops and
    /// its quiet stretches. nil without music whose beat is known.
    var musicShape: [String: Any]? {
        guard let clip = beatClip, let grid = beatGrids[clip.url] else { return nil }
        let bars = plays(of: clip, grid.bars)
        let end = clip.start + length(of: clip)
        // A quiet stretch as far as it's heard (a loop plays each again).
        let quiet: [[Double]] = plays(of: clip, grid.quiet.map(\.lowerBound)).map { q in
            [q.time, min(end, q.time + (grid.quiet[q.index].upperBound - grid.quiet[q.index].lowerBound) / clip.rate)]
        }
        return [
            "bpm": (grid.bpm * clip.rate * 10).rounded() / 10,
            "bars": bars.map(\.time),
            "bar_energy": bars.map { $0.index < grid.energy.count ? String(grid.energy[$0.index]) : "0" }.joined(),
            "drops": plays(of: clip, grid.drops).map(\.time),
            "quiet": quiet,
        ]
    }

    /// The music's beats in video seconds (none without music whose beat is known).
    var musicBeats: [Double] { beatClip.map { beats(of: $0) } ?? [] }

    /// Finds the beat of a music file, once.
    func loadBeat(_ url: URL) {
        guard beatGrids[url] == nil, !beatsSearched.contains(url) else { return }
        beatsSearched.insert(url)
        Task {
            if let grid = try? await BeatDetection.analyze(url) { beatGrids[url] = grid }
        }
    }

    /// Lines the video up with the music's beat (see `lineUpWithBeat`), as one undo step.
    func snapToBeat() {
        guard beatClip != nil else {
            notify(audio.clips.contains { $0.lane == .music }
                   ? "The music has no steady beat to snap to."
                   : "Add music with a beat first (Add music, a voice-over or a sound, under the video).")
            return
        }
        Task {
            let step = beginOneStep()
            let did = await lineUpWithBeat()
            guard let made = endOneStep(from: step) else {
                notify("Everything is on the beat already.")
                return
            }
            autoSteps.append((made.from, made.to, "Snap to the Beat"))
            showDirectedSummary(Self.sentence(did), for: 12, undoHelp: "Put the cuts, music, titles and camera moves back where they were")
        }
    }

    /// The music moved by less than a beat so the most cuts land on its beats (by where it
    /// starts, or from where in the file); each cut still off the beat moved onto the nearest
    /// one (a roll, so the video keeps its length), where the footage either side allows and it
    /// cuts through no touch; then titles started on the nearest beat and camera moves on one
    /// close by (they go with what they show, so no further than `cameraReach`). No undo step of
    /// its own (Polish makes it part of its own). What it did, in words.
    @discardableResult
    func lineUpWithBeat() async -> [String] {
        guard var clip = beatClip, let grid = beatGrids[clip.url],
              let index = audio.clips.firstIndex(where: { $0.id == clip.id }) else { return [] }
        var did: [String] = []
        let beat = grid.beat / clip.rate
        let t0 = preview.trimStart, content = max(0.1, preview.trimEnd - t0)
        let cuts = (edits?.starts.dropFirst() ?? []).map { $0 - t0 }.filter { $0 > 0.05 && $0 < content - 0.05 }

        // The music: the shift (under half a beat either way) that puts the most cuts on a beat.
        if !cuts.isEmpty, !isLocked(.music) {
            let beats = beats(of: clip)
            func onBeat(_ s: Double) -> Int { cuts.filter { c in beats.contains { abs($0 + s - c) < 0.03 } }.count }
            let now = onBeat(0)
            var best = (shift: 0.0, count: now)
            for k in -50...50 {
                let s = Double(k) / 100 * beat
                let n = onBeat(s)
                if n > best.count || (n == best.count && abs(s) < abs(best.shift)) { best = (s, n) }
            }
            if best.count > now, abs(best.shift) > 0.005 {
                let s = best.shift
                // Later: from earlier in the file where there's room, else starting later.
                // Earlier: starting earlier where there's room, else from later in the file.
                if s > 0 {
                    if clip.sourceIn >= s * clip.rate { clip.sourceIn -= s * clip.rate } else { clip.start += s }
                } else {
                    if clip.start >= -s { clip.start += s } else { clip.sourceIn += -s * clip.rate }
                }
                audio.clips[index] = clip
                did.append("moved the music \(Self.seconds(abs(s))) so \(best.count) of \(cuts.count) cuts land on the beat")
            }
        }

        let beats = beats(of: clip)
        func nearest(_ t: Double) -> Double? { beats.min { abs($0 - t) < abs($1 - t) } }

        // The cuts still off the beat: rolled onto it.
        if canEdit, !isLocked(.video), var e = edits {
            var rolled = 0
            for k in 0..<max(0, e.segments.count - 1) {
                let cut = e.starts[k + 1] - t0
                guard cut > 0.05, cut < content - 0.05, let b = nearest(cut), abs(b - cut) > 0.01, abs(b - cut) <= beat / 2 else { continue }
                var trial = e
                guard trial.roll(cut: k, by: b - cut, recordingLength: sourceDuration),
                      abs(trial.starts[k + 1] - t0 - b) < 0.01 else { continue }
                var before = reviewInput(), after = before
                before.edits = e
                after.edits = trial
                guard Review.touchesCut(after) <= Review.touchesCut(before) else { continue }
                e = trial
                rolled += 1
            }
            if rolled > 0 {
                await reload(edits: e)?.value
                did.append("moved \(Self.count(rolled, "cut")) onto the beat")
            }
        }
        if !isLocked(.titles), !offLanes.contains(.titles) {
            var moved = 0
            for i in titles.indices where titles[i].start < content {
                guard let b = nearest(titles[i].start), abs(b - titles[i].start) > 0.01, abs(b - titles[i].start) <= beat / 2,
                      b >= 0, b < content - 0.5 else { continue }
                titles[i].start = b
                moved += 1
            }
            if moved > 0 { did.append("started \(Self.count(moved, "title")) on the beat") }
        }
        if !isLocked(.camera), !offLanes.contains(.camera) {
            var moved = 0
            for i in shots.indices where !shots[i].isDevice && shots[i].start > 0.05 && shots[i].start < content {
                guard let b = nearest(shots[i].start), abs(b - shots[i].start) > 0.01, abs(b - shots[i].start) <= Self.cameraReach,
                      b > 0 else { continue }
                shots[i].start = b
                moved += 1
            }
            if moved > 0 { did.append("started \(Self.count(moved, "camera move")) on the beat") }
        }
        return did
    }

    /// How far a camera move goes to start on the beat: it frames what happens then.
    static let cameraReach = 0.2
}
