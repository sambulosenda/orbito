import AnimatorKit
import AppKit

/// Polish Whole Video: a review of the whole edit that fixes what spoils a demo video
/// (stretches where nothing happens, an ending that cuts off, zooms that flash by, titles too
/// brief, too small or too faint to read, words the frame's edge, a social app's buttons or the
/// device cover, cuts through a touch, a device against the frame's edge or turned away from its
/// title, too many typefaces) and lists what it couldn't fix. A video with no camera moves gets the
/// director's, unless its zooms would cover a title. One undo step. The checks and the fixes
/// themselves are in AnimatorKit's Review.swift; the same review shows in Share mode and the
/// Export sheet, and titles and captions follow a new shape on their own.
extension AppModel {
    var canPolish: Bool { input != nil && !polishing && !detectingTaps }

    /// Zooms that leave the device just off the frame's edge (`Review.grazes`), reframed: closer,
    /// so the crop is plainly on purpose, or failing that wider, so it has room. Each keeps its
    /// centre, so it still shows what it was for. How many were.
    private func reframeGrazingZooms() -> Int {
        var fixed = 0
        for id in shots.filter({ $0.kind == .zoomToArea && !$0.isDevice && $0.rect.count == 4 }).map(\.id) {
            guard let i = shots.firstIndex(where: { $0.id == id }) else { continue }
            let s = shots[i], original = s.rect
            let window = (s.start - 0.3)...(s.start + s.duration + 0.3)
            func grazing() -> Bool { !Review.deviceAtEdge(deviceSamples().filter { window.contains($0.time) }).isEmpty }
            guard grazing() else { continue }
            var done = false
            for f: Float in [0.85, 0.72, 1.25, 1.55, 1.9] {
                let w = min(1, original[2] * f), h = min(1, original[3] * f)
                let cx = original[0] + original[2] / 2, cy = original[1] + original[3] / 2
                shots[i].rect = [min(max(cx - w / 2, 0), 1 - w), min(max(cy - h / 2, 0), 1 - h), w, h]
                if !grazing() { done = true; break }
            }
            if done { fixed += 1 } else { shots[i].rect = original }
        }
        return fixed
    }

    /// Polish Whole Video for an agent: waits until it's done. False when it can't run now.
    func polishNow() async -> Bool {
        guard input != nil, !polishing, !detectingTaps else { return false }
        polishing = true
        await polish()
        polishing = false
        return true
    }

    func polishWholeVideo() {
        guard input != nil, !polishing else { return }
        guard !detectingTaps else {
            notify("Still looking for taps. Refine the video once that's done.")
            return
        }
        polishing = true
        Task {
            await polish()
            polishing = false
        }
    }

    private static let polishTitle = "Polishing the video"


    private func polish() async {
        guard let footage else { return }
        activity = (Self.polishTitle, nil)
        defer { if activity?.title == Self.polishTitle { activity = nil } }
        // Where the screen holds still, once per recording (the first pass has usually found it).
        await ensurePauses()
        guard sameFootage(footage) else { return }

        let step = beginOneStep()
        var did: [String] = []
        // Titles moved off the device, and where in `did` that's said: said only of those the
        // review at the end doesn't still find on it (another shape, or a later step, can put one back).
        var clearedOff = Set<UUID>(), clearedAt = 0

        // Dead air goes first: everything after it is placed on the shorter video.
        if canEdit, !isLocked(.video) {
            let input = reviewInput()
            // An App Store preview can't be shorter than 15 s: cut to a quarter second over it, or
            // rounding leaves it at 14.999 and it isn't exported.
            let budget = aspect.isAppStore ? max(0, input.timing.total - Review.previewLengths.lowerBound - 0.25) : .infinity
            let cuts = Review.deadAirCuts(input, budget: budget)
            let before = workingEdits, t0 = preview.trimStart
            var after = before
            after.removeSource(cuts.flatMap { before.sourceRanges(editedFrom: t0 + $0.lowerBound, to: t0 + $0.upperBound) })
            if after != before {
                let removed = before.duration - after.duration
                // An out point stays on the footage it was on (all the cuts are before it).
                let end = preview.trimEnd < preview.duration - 0.01 ? preview.trimEnd - removed : nil
                ripple(from: before, to: after)
                await reload(edits: after)?.value
                guard sameFootage(footage) else { return }
                if let end { _ = preview.setTrim(end: end) }
                did.append("cut \(Self.seconds(removed)) where nothing happens")
            }
        }

        // A cut that clips a touch (a finger still down as the footage jumps): the touch whole
        // again, from the finger going down to it lifting.
        if canEdit, !isLocked(.video), let fix = Review.fixGestureCuts(reviewInput(), recordingLength: sourceDuration) {
            let before = workingEdits
            let added = fix.edits.duration - before.duration
            let end = preview.trimEnd < preview.duration - 0.01 ? preview.trimEnd + added : nil
            ripple(from: before, to: fix.edits)
            await reload(edits: fix.edits)?.value
            guard sameFootage(footage) else { return }
            if let end { _ = preview.setTrim(end: end) }
            did.append("put back \(Self.count(fix.fixed, "touch")) a cut had clipped")
        }

        // An ending that cuts off: the last frame holds until the last thing lands. Only at the
        // recording's own end; an out point set by hand stays where it is.
        if canEdit, !isLocked(.video), let end = Review.ending(reviewInput()), end.shortfall > 0.05,
           preview.trimEnd >= preview.duration - 0.01 {
            let before = workingEdits
            var after = before
            // At the very end: held a frame early, the last frame of footage played after the hold,
            // so the screen still changed at the end and the ending never counted as long enough.
            after.freeze(at: before.duration, seconds: end.shortfall)
            // Holding the last frame there is (the recording's very end has none to show).
            if let i = after.segments.indices.last, after.segments[i].freeze {
                let last = before.sourceTime(at: max(0, before.duration - 1.0 / 30))
                after.segments[i].sourceStart = last
                after.segments[i].sourceEnd = last
            }
            ripple(from: before, to: after)
            await reload(edits: after)?.value
            guard sameFootage(footage) else { return }
            did.append("held the last frame \(Self.seconds(end.shortfall)) longer")
        }

        // An App Store preview a little short of 15 s (a take a second shorter than the last):
        // its ending held until it's long enough, up to 2.5 s; any shorter is the recording's to fix.
        if canEdit, !isLocked(.video), aspect.isAppStore, preview.trimEnd >= preview.duration - 0.01 {
            let short = Review.previewLengths.lowerBound + 0.25 - reviewInput().timing.total
            if short > 0.02, short <= 2.5 {
                let before = workingEdits
                var after = before
                after.freeze(at: before.duration, seconds: short)
                if let i = after.segments.indices.last, after.segments[i].freeze {
                    let last = before.sourceTime(at: max(0, before.duration - 1.0 / 30))
                    after.segments[i].sourceStart = last
                    after.segments[i].sourceEnd = last
                }
                ripple(from: before, to: after)
                await reload(edits: after)?.value
                guard sameFootage(footage) else { return }
                did.append("held the ending \(Self.seconds(short)) longer, for an App Store preview's 15 s")
            }
        }

        // The camera: the moves there are (the first pass's zooms, say) are kept, and only made
        // long enough to follow; a video without any gets the director's move.
        let content = max(0.1, preview.trimEnd - preview.trimStart)
        // The controls tapped, if not read yet (taps added since the recording opened).
        if !isLocked(.camera), tapTargets.count < touches.tracks.count { await findTapTargets() } else if !isLocked(.camera) { await findSections() }
        if !isLocked(.camera) {
            if !shots.contains(where: { !$0.isDevice }) {
                // Not where its zooms would bring the device over a title that can't be moved
                // clear of it (a headline beside the device, behind it): that layout is meant to
                // hold still.
                let before = (shots, selection)
                let shown = offLanes.contains(.titles) ? [] : titles
                let onDevice = Review.titlesOnDevice(shown, aspect: aspect, content: content, device: deviceSamples())
                if applyDirector() {
                    let device = deviceSamples()
                    let placed = isLocked(.titles) ? shown : Review.fixTitles(shown, aspect: aspect, content: content, device: device).titles
                    if Review.titlesOnDevice(placed, aspect: aspect, content: content, device: device).isSubset(of: onDevice) {
                        did.append("directed the camera")
                    } else {
                        (shots, selection) = before
                    }
                }
            } else if hasUntouchedDirectorMove || hasDirectorMove, let directed = shots.first(where: { !$0.isDevice }),
                      hasUntouchedDirectorMove || directed.duration < content - 0.5
                        || !Review.deviceAtEdge(deviceSamples()).isEmpty
                        || !Review.titlesOnDevice(offLanes.contains(.titles) ? [] : titles, aspect: aspect, content: content, device: deviceSamples()).isEmpty {
                // The director's own move (one over the whole video): untouched since it was made,
                // or gone wrong since (another shape, template or size), or short of a video that
                // has grown (the ending held longer, so a tap near the old end was left out):
                // directed again, as the video now is (its titles, its length), if that leaves
                // nothing more wrong.
                let before = (shots, selection)
                let shown = offLanes.contains(.titles) ? [] : titles
                let onDevice = Review.titlesOnDevice(shown, aspect: aspect, content: content, device: deviceSamples())
                let edges = Review.deviceAtEdge(deviceSamples()).count
                if applyDirector() {
                    let device = deviceSamples()
                    let placed = isLocked(.titles) ? shown : Review.fixTitles(shown, aspect: aspect, content: content, device: device).titles
                    if Review.titlesOnDevice(placed, aspect: aspect, content: content, device: device).isSubset(of: onDevice),
                       Review.deviceAtEdge(device).count <= edges {
                        did.append("directed the camera again for how the video looks now")
                    } else {
                        (shots, selection) = before
                    }
                }
            } else {
                let fix = Review.fixZooms(shots, content: content)
                if fix.lengthened > 0 {
                    shots = fix.shots
                    did.append("lengthened \(Self.count(fix.lengthened, "zoom"))")
                }
            }
            let reframed = reframeGrazingZooms()
            if reframed > 0 { did.append("reframed \(Self.count(reframed, "zoom")) so the device isn't just cut off at the frame's edge") }
        }

        // A device just running off the frame's edge (camera moves included: the zooms and the
        // director have been framed by now, so what's left is the device's own size): a little
        // smaller, as little as clears it.
        if !Review.deviceAtEdge(deviceSamples()).isEmpty, let scale = trialStyle({ s, k in
            s.deviceScale = self.style.deviceScale * [0.96, 0.92, 0.88, 0.85][k]
        }, tries: 4, until: { Review.deviceAtEdge(self.deviceSamples()).isEmpty })?.deviceScale {
            style.deviceScale = scale
            did.append("made the device a little smaller to clear the frame's edge")
        }

        if !isLocked(.titles), !offLanes.contains(.titles) {
            let fix = Review.fixTitles(titles, aspect: aspect, content: content, device: deviceSamples())
            if fix.changed > 0 {
                titles = fix.titles
                if fix.lengthened > 0 { did.append("gave \(Self.count(fix.lengthened, "title")) time to be read") }
                if fix.enlarged > 0 { did.append("made \(Self.count(fix.enlarged, "title")) larger") }
                if fix.moved > 0 { did.append("moved \(Self.count(fix.moved, "title")) clear of the edges") }
                if fix.cleared > 0 { (clearedOff, clearedAt) = (fix.clearedTitles, did.count) }
                if fix.retimed > 0 { did.append("kept \(Self.count(fix.retimed, "title")) from overlapping") }
            }
        }

        // Callouts: each ended just after a tap it would outlive, given time to be read, and its
        // label moved off any title it covers (after the titles have found their places).
        if !isLocked(.titles), !offLanes.contains(.titles), !callouts.isEmpty {
            let fix = Review.fixCallouts(reviewInput())
            if fix.changed > 0 {
                callouts = fix.callouts
                if fix.ended > 0 { did.append("ended \(Self.count(fix.ended, "callout")) as \(fix.ended == 1 ? "its tap happens" : "their taps happen")") }
                if fix.lengthened > 0 { did.append("gave \(Self.count(fix.lengthened, "callout")) time to be read") }
                if fix.moved > 0 { did.append("moved \(Self.count(fix.moved, "callout label")) where \(fix.moved == 1 ? "it has" : "they have") room") }
            }
        }

        // The device turned away from a title beside it: turned toward it (in the look; the
        // motion's own turn stays), by as little as does it, if that puts nothing else wrong.
        if !offLanes.contains(.titles) {
            let shown = titles
            let away = Review.turnedAwayTitles(shown, aspect: aspect, content: content, device: deviceSamples())
            if let side = Set(away.values).first, Set(away.values).count == 1 {
                let device = deviceSamples()
                let onDevice = Review.titlesOnDevice(shown, aspect: aspect, content: content, device: device)
                let edge = Review.deviceAtEdge(device).isEmpty
                if let turned = trialStyle({ s, k in
                    s.deviceYawDeg = self.style.deviceYawDeg + Float(side * 10 * (k + 1))
                }, tries: 3, until: {
                    let d = self.deviceSamples()
                    return Review.turnedAwayTitles(shown, aspect: self.aspect, content: content, device: d).isEmpty
                        && Review.titlesOnDevice(shown, aspect: self.aspect, content: content, device: d).isSubset(of: onDevice)
                        && (!edge || Review.deviceAtEdge(d).isEmpty)
                }) {
                    style.deviceYawDeg = turned.deviceYawDeg
                    did.append("turned the device toward \(away.count == 1 ? "its title" : "its titles")")
                }
            }
        }

        // Two typefaces at most.
        if !isLocked(.titles), !offLanes.contains(.titles),
           let fix = Review.fixTypefaces(titles, captions: offLanes.contains(.captions) ? CaptionTrack() : captions) {
            titles = fix.titles
            did.append("set \(Self.count(fix.changed, "title")) in the video's main typeface")
        }

        // Cut to the music: the cuts, titles and camera moves on its beat.
        if beatClip != nil {
            did += await lineUpWithBeat()
            guard sameFootage(footage) else { return }
        }

        // White words over a white app, say: on a pill of their own (placed again, as the pill
        // makes them a little larger).
        if !isLocked(.titles), !offLanes.contains(.titles) {
            let low = await lowContrastTitles()
            if !low.isEmpty {
                let device = deviceSamples()
                for i in titles.indices where low.contains(titles[i].id) {
                    titles[i] = Review.fitToShape(titles: [Review.backed(titles[i])], captions: CaptionTrack(), aspect: aspect,
                                                  device: device).titles[0]
                }
                did.append("gave \(Self.count(low.count, "title")) a backing so \(low.count == 1 ? "it reads" : "they read") over the screen")
            }
        }

        if !isLocked(.captions), !offLanes.contains(.captions) {
            let fix = Review.fixCaptions(captions, aspect: aspect)
            if fix.enlarged || fix.moved {
                let up = fix.track.style.position.y < captions.style.position.y
                captions = fix.track
                if fix.moved { did.append(up ? "moved the captions up" : "moved the captions down") }
                if fix.enlarged { did.append("made the captions larger") }
            }
        }

        let made = endOneStep(from: step)
        if let made { autoSteps.append((made.from, made.to, "Refine Current Video")) }
        let left = await fullReview()
        let stillOn = Set(left.compactMap { issue -> UUID? in
            if issue.kind == .titleOnDevice, case .title(let id) = issue.target { return id }
            return nil
        })
        // Those brought in front of the device on a backing (hidden behind it only in a close-up)
        // weren't moved off it: said as what happened.
        let cleared = clearedOff.subtracting(stillOn)
        let fronted = cleared.filter { id in titles.contains { $0.id == id && $0.depth == .front && $0.background != .none } }.count
        let off = cleared.count - fronted
        var said: [String] = []
        if off > 0 { said.append("moved \(Self.count(off, "title")) off the device") }
        if fronted > 0 { said.append("brought \(Self.count(fronted, "title")) in front of the device on a backing, as the close-up hid \(fronted == 1 ? "it" : "them")") }
        for (k, line) in said.enumerated() { did.insert(line, at: min(clearedAt + k, did.count)) }
        let text = made != nil ? Self.sentence(did) : "Nothing needed fixing"
        showDirectedSummary(text, for: left.isEmpty ? 12 : nil, undoable: made != nil,
                            undoHelp: "Put the video back as it was before it was polished")
        polishIssues = left
    }

    // MARK: A new shape

    /// The shape was just changed (by hand, a template or the Export sheet; not by Undo or a
    /// project opening): once that has settled into its own step, titles and captions follow.
    func shapeChanged() {
        shapeFitTask?.cancel()
        shapeFitTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            self?.fitTextToShape()
        }
    }

    /// Moves titles and captions into the part of the frame that shows in the current shape, as
    /// a step of its own with a summary and an Undo.
    func fitTextToShape() {
        guard input != nil else { return }
        let titlesFree = !isLocked(.titles) && !offLanes.contains(.titles)
        let captionsFree = !isLocked(.captions) && !offLanes.contains(.captions)
        let fit = Review.fitToShape(titles: titlesFree ? titles : [], captions: captionsFree ? captions : CaptionTrack(),
                                    aspect: aspect, device: deviceSamples())
        guard fit.changed else { return }
        let step = beginOneStep()
        if titlesFree { titles = fit.titles }
        if captionsFree, fit.movedCaptions { captions = fit.captions }
        let shape = aspect.isAppStore ? "the App Store shape" : aspect.rawValue
        if let made = endOneStep(from: step) { autoSteps.append((made.from, made.to, "Fit Text to \(shape)")) }
        let what = [fit.movedTitles > 0 ? Self.count(fit.movedTitles, "title") : nil, fit.movedCaptions ? "the captions" : nil]
            .compactMap { $0 }.joined(separator: " and ")
        polishIssues = nil
        showDirectedSummary("Moved \(what) clear of the edges for \(shape)", for: 12,
                            undoHelp: "Put the titles and captions back where they were")
    }

    // MARK: What the review looks at

    /// The project as the review sees it: video seconds from the trim's start, as titles use.
    /// `exportShapes`: the shapes it's about to be exported in (Share mode's destinations); nil
    /// for the Export sheet's choice.
    func reviewInput(exportShapes: [OutputAspect]? = nil) -> ReviewInput {
        let t0 = preview.trimStart, t1 = preview.trimEnd
        let content = max(0.1, t1 - t0)
        var i = ReviewInput(aspect: aspect, timing: preview.cardTiming)
        i.outroOverApp = cards.background == .product && preview.cardTiming.outro > 0
        // The other shapes are checked only when the video is exported in several.
        if let exportShapes {
            i.otherAspects = exportShapes
            i.canvasExported = exportShapes.contains(aspect)
        } else if exportMode == .batch {
            i.otherAspects = ExportPresetSpec.all.filter { batchPresets.contains($0.id) && $0.kind != .png }.map(\.aspect)
        }
        for shape in Set((i.canvasExported ? [aspect] : []) + i.otherAspects) { i.device[shape] = deviceSamples(in: shape) }
        i.titles = offLanes.contains(.titles) ? [] : titles
        i.callouts = liveCallouts
        let crop = self.crop.rect.map { CGFloat($0) }
        i.screen = CGRect(x: crop[0], y: crop[1], width: crop[2], height: crop[3])
        i.screenAspect = CGFloat(preview.displayAspect) * crop[2] / crop[3]
        i.captions = offLanes.contains(.captions) ? CaptionTrack() : captions
        i.trimStart = t0
        i.shots = shots.filter { $0.isDevice ? !offLanes.contains(.device) : !offLanes.contains(.camera) }
        i.taps = editedTouches.tracks.map { $0.begin - t0 }.filter { $0 > -1 && $0 < content + 1 }
        i.gestures = touches.tracks.map { $0.begin...max($0.begin, $0.end) }
        i.edits = workingEdits
        i.folds = foldMarkers.map { ($0.at - t0)...($0.at - t0 + $0.duration) }
        i.moments = activities.compactMap { a in
            guard let s = editedTime(ofSource: a.start), let e = editedTime(ofSource: a.end) else { return nil }
            return (s - t0)...(max(s, e) - t0)
        }
        if !preview.isStill, let pauses {
            let e = workingEdits
            // A held frame is as still as a pause.
            let held = zip(e.segments, e.starts).filter { $0.0.freeze }.map { ($0.1, $0.1 + $0.0.duration) }
            i.stills = (pauses.flatMap { e.editedSpans(sourceStart: $0.start, sourceEnd: $0.end) } + held).compactMap { span in
                let a = max(0, span.0 - t0), b = min(content, span.1 - t0)
                return b > a ? a...b : nil
            }
        }
        i.sounds = audio.clips.filter { clip in
            switch clip.lane {
            case .music: return false
            case .voice: return !offLanes.contains(.voice)
            case .effects: return !offLanes.contains(.effects)
            }
        }.map { $0.start...($0.start + length(of: $0)) }
        i.entrance = motion != .static || preview.cardTiming.lead > 0
        i.exit = edits?.exit != nil
        i.endIsOpen = t1 >= preview.duration - 0.01
        return i
    }

    /// What's wrong with the video now, in the order it happens (without contrast, which takes
    /// looking at frames: see `fullReview`).
    func reviewIssues(exportShapes: [OutputAspect]? = nil) -> [ReviewIssue] { Review.check(reviewInput(exportShapes: exportShapes)) }

    /// Everything, contrast included.
    func fullReview(exportShapes: [OutputAspect]? = nil) async -> [ReviewIssue] {
        let low = await lowContrastTitles()
        let issues = reviewIssues(exportShapes: exportShapes)
            + titles.filter { low.contains($0.id) }.map { Review.lowContrastIssue($0, aspect: aspect) }
            + (await emptyCloseUps())
        return issues.sorted { ($0.start, $0.kind.rawValue) < ($1.start, $1.kind.rawValue) }
    }

    /// Where the device sits in a frame of `shape` (the project's own when nil), every quarter
    /// second of the video but its entrance and its exit, the camera's moves included: what
    /// titles are checked against, and placed clear of.
    func deviceSamples(in shape: OutputAspect? = nil) -> [DeviceSample] {
        let times = Review.deviceTimes(content: max(0.1, preview.trimEnd - preview.trimStart),
                                       entrance: motion != .static || preview.cardTiming.lead > 0, exit: edits?.exit != nil)
        return preview.deviceSamples(at: times, aspect: shape ?? aspect)
    }

    /// Tries `tries` changes to the style on the preview alone (`change` makes the k-th from the
    /// style as it is), and returns the first after which `until` holds; the preview is back as
    /// it was either way. Nothing is changed in the project.
    private func trialStyle(_ change: (inout Style, Int) -> Void, tries: Int, until done: () -> Bool) -> Style? {
        defer { preview.setStyle(style) }
        for k in 0..<tries {
            var s = style
            change(&s, k)
            preview.setStyle(s)
            if done() { return s }
        }
        return nil
    }

    // MARK: Contrast

    /// Titles over the device's screen whose letters are close in colour to what the screen shows
    /// there (white words over a white app, say). Each is looked at just after it arrives, in its
    /// middle and just before it leaves; points across its letters are followed onto the screen
    /// (through the camera's moves) and read from the recording at that moment.
    func lowContrastTitles() async -> [UUID] {
        let t0 = preview.trimStart
        let probes = Review.contrastProbes(offLanes.contains(.titles) ? [] : titles, content: max(0.1, preview.trimEnd - t0))
        guard !probes.isEmpty else { return [] }
        let frames = await preview.videoFrames(at: probes.map { t0 + $0.t })
        return Review.lowContrastTitles(probes, frames: frames, aspect: aspect) { t, x, y in
            preview.screenPoint(at: t, x: x, y: y).map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) }
        }
    }

    /// Close-ups that show an empty part of the screen (a flat box, a blank canvas), read from
    /// the recording at each moment the camera is in close.
    func emptyCloseUps() async -> [ReviewIssue] {
        let t0 = preview.trimStart
        let views = Review.closeUpViews(deviceSamples())
        guard !views.isEmpty else { return [] }
        let frames = await preview.videoFrames(at: views.map { t0 + $0.time })
        let taps = editedTouches.tracks.map { $0.begin - t0 }
        let pointer = editedTouches.pointer
        return Review.emptyCloseUps(views, frames: frames, taps: taps, shots: shots, aspect: aspect,
                                    pointer: pointer.map { p in { p.position(at: t0 + $0) } })
    }

    /// Goes to where an issue is, and selects what it's about.
    func show(_ issue: ReviewIssue) {
        switchMode(to: .edit)
        preview.pause()
        let t = preview.trimStart + issue.start
        preview.seek(to: min(max(t + 0.05, preview.trimStart), preview.trimEnd))
        switch issue.target {
        case .title(let id) where titles.contains(where: { $0.id == id }): select(.title(id))
        case .shot(let id) where shots.contains(where: { $0.id == id }): select(.shot(id))
        case .callout(let id) where callouts.contains(where: { $0.id == id }): select(.callout(id))
        case .captions:
            let now = preview.time
            if let cue = captions.cues.min(by: { abs($0.start - now) < abs($1.start - now) }) { select(.caption(cue.id)) }
        default: break
        }
    }

    // MARK: Wording

    static func seconds(_ s: Double) -> String { String(format: s < 9.95 ? "%.1f s" : "%.0f s", s) }

    static func count(_ n: Int, _ thing: String) -> String { "\(n) \(thing)\(n == 1 ? "" : "s")" }

    /// "Cut 3.2 s where nothing happens, directed the camera and made 1 title larger".
    static func sentence(_ parts: [String]) -> String {
        guard let last = parts.last else { return "" }
        let text = parts.count == 1 ? last : parts.dropLast().joined(separator: ", ") + " and " + last
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}
