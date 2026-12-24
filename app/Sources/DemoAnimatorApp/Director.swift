import AnimatorKit
import AppKit

/// A shot an agent's storyboard asks for (apply_board), for the director to frame: the stretch
/// of the recording it shows, the moment in it to land on (a tap), and what to frame: `target`
/// (0...1 of the screen, from its top left) or `point`, close; or the whole device (`wide`).
/// Recording seconds, so it holds when the cut changes around it.
struct PlannedBeat: Equatable {
    var from: Double
    var to: Double
    var at: Double
    var target: CGRect?
    var point: CGPoint?
    var wide = false
    /// `target` is an area the agent chose: the frame is filled with it, as asked (a control
    /// found by its words, or tapped, gets room round it).
    var area = false
    /// A tap the director framed for itself (a shot left to it): where the close-up leaves out
    /// what the tap does, the camera pulls back to show it, as in a video it directs whole.
    var result = false
}

/// The director: one flowing camera move across the whole video, built from where the taps are.
/// The camera arrives at each tapped spot just before the tap, drifts toward the next, and
/// settles back at the end. Without taps it goes to where the screen changes (a recording from
/// the Simulator), and without those it tours the top, middle and bottom of the screen.
extension AppModel {
    /// A spot to visit: when it starts and ends (edited time), and the points to show (x, y in
    /// the displayed video, 0..1): a tap's, a drag's path, or all of a few close together in time.
    private struct Beat {
        var t: Double
        var end: Double
        var points: [(x: Float, y: Float)]
        /// What's to be shown, 0...1 of the screen (the control tapped, or the part that changed),
        /// when it's known: framed whole, around its middle.
        var target: CGRect?
        /// The target is an area the agent chose (PlannedBeat.area).
        var area = false
        /// Where its clip starts (edited time), when it opens one: a storyboard's shot.
        var cut: Double?
        /// A storyboard's tap left to the director (PlannedBeat.result).
        var result = false
        /// When what it frames goes (edited time): a page's section, as the next scroll starts.
        var leave: Double?
        /// Where the shot centres: the target's middle, else the middle of the points.
        var focus: (x: Float, y: Float) {
            target.map { (Float($0.midX), Float($0.midY)) } ?? center
        }

        /// The middle of the points, and how far apart they are each way.
        var center: (x: Float, y: Float) {
            let xs = points.map(\.x), ys = points.map(\.y)
            return (((xs.min() ?? 0.5) + (xs.max() ?? 0.5)) / 2, ((ys.min() ?? 0.5) + (ys.max() ?? 0.5)) / 2)
        }
        var spread: (x: Float, y: Float) {
            let xs = points.map(\.x), ys = points.map(\.y)
            return ((xs.max() ?? 0) - (xs.min() ?? 0), (ys.max() ?? 0) - (ys.min() ?? 0))
        }
    }

    /// Where the camera looks from in a shot: how close, how turned and tilted, and which part of
    /// the device's screen is in the middle (in device heights).
    private struct Framing {
        var zoom: Float
        var yaw: Float
        var pitch: Float
        var panX: Float
        var panY: Float
    }

    /// Spots to visit, one per `spacing` seconds at most. What happens sooner than that after a
    /// spot joins it, to be framed with it, rather than left out of the picture.
    private func directorBeats(spacing: Double) -> [Beat] {
        let t0 = preview.trimStart, t1 = preview.trimEnd
        var out: [Beat] = []
        func add(_ t: Double, end: Double, _ points: [(x: Float, y: Float)], target: CGRect? = nil, area: Bool = false) {
            guard t >= t0 + 0.6, t <= t1 - 0.8, !points.isEmpty else { return }
            if let last = out.last, t - last.t < spacing {
                out[out.count - 1].end = max(last.end, end)
                out[out.count - 1].points += points
                if let target { out[out.count - 1].target = last.target.map { $0.union(target) } ?? target }
            } else {
                out.append(Beat(t: t, end: end, points: points, target: target, area: area))
            }
        }
        // The control each tap is on, where it was read (by when and where the finger lands).
        let e = workingEdits
        func target(at t: Double, _ p: (x: Float, y: Float)) -> CGRect? {
            let source = e.sourceTime(at: t)
            return tapTargets.first { abs($0.sourceTime - source) < 0.25 && hypot($0.point.x - CGFloat(p.x), $0.point.y - CGFloat(p.y)) < 0.06 }?.rect
        }
        for track in editedTouches.tracks.sorted(by: { $0.begin < $1.begin }) {
            guard let first = track.points.first, let last = track.points.last else { continue }
            // A drag's whole path is its own target; a tap's, the control under it.
            add(Double(first.t), end: Double(last.t), track.points.map { ($0.x, $0.y) },
                target: track.isDrag ? nil : target(at: Double(first.t), (first.x, first.y)))
        }
        if out.isEmpty {
            for a in activities.sorted(by: { $0.start < $1.start }) where a.rect.count == 4 {
                // A scroll is framed once it settles, on the section it brings up: closing in as
                // it starts holds a framing the page then slides through, cutting its words off.
                guard let t = editedTime(ofSource: a.kind == .scroll ? a.end + 0.2 : a.start) else { continue }
                // The part of the screen that changed, framed whole (but never a sliver).
                let r = CGRect(x: CGFloat(a.rect[0]), y: CGFloat(a.rect[1]), width: CGFloat(a.rect[2]), height: CGFloat(a.rect[3]))
                // A page a scroll brought up: the part of it with the most to read, the size the
                // closest shot shows whole, so its words fill the frame (not the page's full width
                // with them small in the middle, or a close-up of an empty box).
                if a.kind == .scroll, let section = sections.first(where: { $0.sourceTime == a.start }) {
                    let map = section.map
                    let (close, screen) = directorZoom()
                    let size = CGSize(width: CGFloat(min(1, 0.75 / (close * screen.w))), height: CGFloat(min(1, 0.75 / (close * screen.h))))
                    if let found = map.fullest(size: size, near: CGPoint(x: r.midX, y: r.midY)), found.share >= 0.3 {
                        // A section the video ends on within two seconds has no time for a
                        // close-up and the pull back from it: it's seen whole, as the video ends.
                        guard t <= t1 - 2.2 else { continue }
                        // In as the page stops, which can be well before the scroll's changes end
                        // (see `findSections`): a short stay isn't half over as the camera gets there.
                        // And a scroll eases to its stop: over its last half second the page moves
                        // a twentieth of the screen, which the camera lands through.
                        let t = max(t0 + 0.6, min(t, editedTime(ofSource: section.settled + 0.3) ?? t) - 0.35)
                        add(t, end: t, [(Float(found.rect.midX), Float(found.rect.midY))], target: found.rect, area: true)
                        // Until the page moves on: the framing is of this section, not of whatever
                        // scrolls through it next (an empty box, half a heading).
                        if out.last?.t == t {
                            out[out.count - 1].leave = activities.filter { $0.start > a.end }.map(\.start).min().flatMap { editedTime(ofSource: $0) }
                        }
                        continue
                    }
                }
                add(t, end: t, [(a.rect[0] + a.rect[2] / 2, a.rect[1] + a.rect[3] / 2)],
                    target: r.width > 0.15 && r.height > 0.08 ? r : nil)
            }
        }
        if out.isEmpty {
            // A tour: top, middle, bottom of the screen, spread over the video.
            let len = t1 - t0
            guard len > 3 else { return [] }
            out = [(0.25, Float(0.22)), (0.5, 0.5), (0.75, 0.78)].map { Beat(t: t0 + len * $0.0, end: t0 + len * $0.0, points: [(0.5, $0.1)]) }
        }
        return out
    }

    /// A storyboard's shots as the director's beats (and which of them are wide), in the cut as
    /// it now is: a shot whose recording is no longer in the video is left out.
    private func plannedBeats(_ plan: [PlannedBeat]) -> (beats: [Beat], wide: Set<Int>) {
        let t0 = preview.trimStart, t1 = preview.trimEnd
        var beats: [Beat] = [], wide = Set<Int>()
        // Each shot where it plays: footage a board uses twice (the opening again at the end) is
        // framed at the play after the shot before, not back at its first.
        let e = workingEdits
        var last = -Double.infinity
        for p in plan {
            guard let at = e.editedTime(ofSource: p.at, from: last) ?? e.editedTime(ofSource: p.from, from: last) else { continue }
            last = at
            let from = e.editedTimes(ofSource: p.from).last { $0 <= at + 1e-6 } ?? at
            let to = e.editedTime(ofSource: max(p.from, p.to - 0.02), from: at) ?? at
            let t = min(max(at, t0 + 0.6, from), t1 - 0.8)
            guard t >= t0 + 0.6, t > (beats.last?.t ?? -.infinity) + 0.3 else { continue }
            let point = p.point.map { (x: Float($0.x), y: Float($0.y)) }
                ?? p.target.map { (x: Float($0.midX), y: Float($0.midY)) } ?? (x: Float(0.5), y: Float(0.45))
            if p.wide { wide.insert(beats.count) }
            let opens = e.starts.contains { abs($0 - from) < 1e-3 } && from > t0 + 0.05
            // A tap left to the director is over once it's made (so there's the rest of the shot
            // to show what it did); any other shot holds its framing to its end.
            let end = p.result && !p.wide ? min(max(t, to - 0.6), t + 0.4) : max(t, to - 0.6)
            beats.append(Beat(t: t, end: end, points: [point], target: p.wide ? nil : p.target, area: p.area && !p.wide, cut: opens ? from : nil,
                              result: p.result && !p.wide))
        }
        return (beats, wide)
    }

    /// How close the director goes: about twice as close in a wide frame, where the phone is a
    /// narrow part of the picture, but in a tall one only until the screen spans the frame's
    /// width. Any closer there and the picture is all screen, with no phone or backdrop around it,
    /// and white titles disappear into it. With it, the screen's width and height as parts of the
    /// frame's at rest, to frame several points at once.
    private func directorZoom() -> (close: Float, screen: (w: Float, h: Float)) {
        // The screen's width as a part of the frame's, from its height (which a turn of the
        // device barely changes, where its width shrinks).
        let mid = max(0.5, (preview.trimEnd - preview.trimStart) / 2)
        let size = aspect.size(.hd1080)
        let frameTall = CGFloat(size.height) / CGFloat(size.width)
        let screenWide = preview.videoSize.height > 0 ? preview.videoSize.width / preview.videoSize.height : 0.46
        var height: CGFloat = 0.8 // about where the phone usually rests
        if let a = preview.framePoint(at: mid, x: 0.5, y: 0), let b = preview.framePoint(at: mid, x: 0.5, y: 1) {
            height = abs(b.y - a.y)
        }
        let width = height * frameTall * screenWide
        // In a tall frame, closer than the screen edge to edge: a close-up of what's tapped, as
        // Matte's camera makes it. The director's checks keep titles in view and the device's
        // edges cropped on purpose.
        let edgeToEdge = 0.92 / max(width, 0.05)
        // A wide screen (a laptop's, a window, a website) is half a wide frame already: edge to
        // edge is hardly a close-up. Past it, so a section of the page fills the frame and reads.
        var close = frameTall > 1 ? min(2.8, edgeToEdge * 1.45) : screenWide > 1 ? min(3, edgeToEdge * 1.8) : min(2.1, edgeToEdge)
        // A watch's screen is the whole picture, near square: closer than its height filling the
        // frame crops the face itself, top and bottom.
        if style.deviceSize.isWatch { close = min(close, 0.92 / max(height, 0.05)) }
        let most = min(Float(max(1.25, close)), sharpest(screenWidth: width))
        return (most, (Float(width), Float(height)))
    }

    /// A move between shots: quick out, landing soft. Leaving at about 2.3 times its average speed
    /// (it was 3.6, which smeared the picture for five frames at 60 fps); still quick, but text
    /// reads again within two or three frames.
    static let fastOut: [Float] = [0.3, 0.7, 0.3, 1]

    /// Whether the director can make a close-up at all (the recording big enough to stay sharp).
    /// Measured as `applyDirector` measures it, without the camera's moves: asked after a board
    /// is applied, a close-up playing mid-video made the screen look too big to go closer, and
    /// the board was reported as all wide.
    var directorClosesIn: Bool {
        let had = shots
        shots.removeAll { !$0.isDevice }
        defer { shots = had }
        return directorZoom().close >= 1.25
    }

    /// Where a zoom (content seconds) onto a tap with nothing round it to see beforehand should
    /// start so it doesn't open on an empty patch: about 0.6 s before the tap, or as the pointer
    /// comes into its area if that's sooner (a Mac recording's pointer path). nil when it already starts no earlier.
    func pointerReadyStart(_ s: CameraShot) -> Double? {
        guard s.kind == .zoomToArea, s.rect.count == 4 else { return nil }
        let t0 = preview.trimStart, e = workingEdits, touched = editedTouches
        let area = CGRect(x: CGFloat(s.rect[0]), y: CGFloat(s.rect[1]), width: CGFloat(s.rect[2]), height: CGFloat(s.rect[3]))
        guard let tap = touched.tracks.sorted(by: { $0.begin < $1.begin }).first(where: { track in
            let at = track.begin - t0
            guard at >= s.start, at <= s.start + s.duration, let p = track.points.first,
                  area.contains(CGPoint(x: CGFloat(p.x), y: CGFloat(p.y))) else { return false }
            let source = e.sourceTime(at: track.begin)
            return blankTaps.contains { abs($0 - source) < 0.25 }
        }) else { return nil }
        let at = tap.begin - t0
        // In by the tap, as the director's own close-ups on such taps are (most of the way in
        // within about half a second).
        var want = at - 0.6
        // The last moment before the tap the pointer was outside the area: it comes in then, and
        // the zoom with it, not after it if that's later.
        if let out = touched.pointer?.path.points.last(where: { p in
            Double(p.t) - t0 < at && !area.contains(CGPoint(x: CGFloat(p.x), y: CGFloat(p.y)))
        }) {
            want = min(want, Double(out.t) - t0 - 0.3)
        }
        want = max(0, want)
        return want > s.start + 0.05 ? want : nil
    }

    /// The closest the camera goes and stays sharp: until the screen is a tenth wider in the
    /// video (1080 across) than it was recorded. Past it, a close-up magnifies the recording's
    /// own pixels (a Simulator's 1206 across, a 2.8x close-up with its punch at 3.5x: blurred).
    func sharpest(screenWidth: CGFloat) -> Float {
        let recorded = preview.videoSize.width
        guard recorded > 0, screenWidth > 0 else { return .infinity }
        let across = CGFloat(aspect.size(.hd1080).width) * screenWidth
        // A page or a window is mostly words, large and plain: three times over still reads (as
        // Matte shows them), where a phone's small controls blur. A small window's recording (800
        // across) had no close-ups at all by the phone's rule.
        return Float((recorded > preview.videoSize.height ? 3 : 1.1) * recorded / across)
    }

    /// The screen's height as a share of the device's at `t` (video seconds), from their outlines'
    /// sides. nil when the device isn't in view then.
    private func screenShareOfDevice(at t: Double) -> Float? {
        // A laptop's outline takes in its base: its lid, the device the camera's pans count in,
        // is nearly all screen.
        if style.deviceSize.isLaptop, !style.screenOnly, style.deviceModel.isEmpty { return 0.95 }
        guard let s = preview.deviceSamples(at: [t], aspect: aspect).first else { return nil }
        let side = { (p: [CGPoint]) in hypot(p[3].x - p[0].x, p[3].y - p[0].y) + hypot(p[2].x - p[1].x, p[2].y - p[1].y) }
        let body = side(s.body)
        guard body > 0 else { return nil }
        return Float(min(1, max(0.5, side(s.screen) / body)))
    }

    /// Reads a wide screen (a page, a window) as each scroll settles for where its content is,
    /// so the close-up there frames what's to read and not a margin or an empty box.
    func findSections() async {
        guard let footage, preview.videoSize.width > preview.videoSize.height else {
            sections = []
            return
        }
        let scrolls = activities.filter { $0.kind == .scroll }
        let known = Set(sections.map(\.sourceTime))
        guard Set(scrolls.map(\.start)) != known else { return }
        // The page as the scroll ends, and at moments before that: what "a scroll" takes in can
        // run on after the page has stopped (figures counting up, a video starting), and the
        // close-up is due when the page stops, not when the last of that does.
        let back = [0, 0.3, 0.6, 0.9, 1.2, 1.5, 1.8]
        var found: [(sourceTime: Double, settled: Double, map: Review.DetailMap)] = []
        for a in scrolls {
            let at = back.map { a.end + 0.2 - $0 }.filter { $0 > a.start + 0.3 }
            let times = at.compactMap { editedTime(ofSource: $0) }
            guard times.count == at.count, !times.isEmpty else { continue }
            let frames = await preview.videoFrames(at: times, maxSize: 480)
            guard sameFootage(footage) else { return }
            let maps = frames.map { $0.flatMap(Review.DetailMap.init) }
            guard let last = maps.first ?? nil else { continue }
            var settled = at[0]
            for (t, m) in zip(at, maps).dropFirst() {
                guard let m, m.matches(last) else { break }
                settled = t
            }
            found.append((a.start, settled, last))
        }
        sections = found
    }

    /// Reads the screen at each tap for the control under the finger (TapTargets), on this Mac.
    func findTapTargets() async {
        await findSections()
        guard let footage else { return }
        var times: [Double] = [], points: [CGPoint] = [], sources: [Double] = []
        for track in touches.tracks {
            guard let p = track.points.first, let at = editedTime(ofSource: max(0, track.begin - 0.05)) else { continue }
            times.append(at)
            points.append(CGPoint(x: CGFloat(p.x), y: CGFloat(p.y)))
            sources.append(track.begin)
        }
        guard !times.isEmpty else {
            tapTargets = []
            tapOutcomes = []
            blankTaps = []
            return
        }
        let frames = await preview.videoFrames(at: times, maxSize: 1100)
        guard sameFootage(footage) else { return }
        let known = knownControls
        let found: [TapTarget] = await Task.detached(priority: .userInitiated) {
            zip(frames.indices, frames).compactMap { i, frame in
                // A tap Bezelcut made itself: the control it read off the app, not one guessed from
                // the picture (whose words, read back off small type, come out wrong). A name
                // that's no good for a callout leaves it without one: words read off the picture
                // there may be something else's (a street name on the map under a button).
                if let sure = TapTargets.known(at: points[i], among: known) {
                    return TapTarget(sourceTime: sources[i], point: points[i], rect: sure.rect, text: TapTargets.calloutName(sure.label))
                }
                guard let frame, let hit = TapTargets.locate(in: frame, at: points[i]) else { return nil }
                return TapTarget(sourceTime: sources[i], point: points[i], rect: hit.rect, text: hit.text)
            }
        }.value
        // What a close-up on each tap shows just before it: about that much of the screen.
        let wide = preview.videoSize.width > preview.videoSize.height
        let blank: [Double] = await Task.detached(priority: .userInitiated) {
            zip(frames.indices, frames).compactMap { i, frame in
                guard let frame else { return nil }
                let w: CGFloat = wide ? 0.4 : 0.8, h: CGFloat = wide ? 0.35 : 0.3
                let view = CGRect(x: min(max(0, points[i].x - w / 2), 1 - w), y: min(max(0, points[i].y - h / 2), 1 - h), width: w, height: h)
                return Review.detail(frame, in: view) < Review.emptyDetail ? sources[i] : nil
            }
        }.value
        guard sameFootage(footage) else { return }
        // What each tap changed: the screen a little after it (until the next tap), against it
        // just before.
        let begins = sources.sorted()
        var outcomes: [TapOutcome] = []
        for i in sources.indices {
            let next = begins.first { $0 > sources[i] + 0.05 } ?? .infinity
            let after = [0.6, 1.5, 3.0].map { sources[i] + $0 }.filter { $0 < next - 0.1 }.compactMap { editedTime(ofSource: $0) }
            guard !after.isEmpty else { continue }
            let pictures = await preview.videoFrames(at: [times[i]] + after, maxSize: 240)
            guard sameFootage(footage) else { return }
            guard let before = pictures.first ?? nil,
                  let changed = TapOutcomes.changed(from: before, to: pictures.dropFirst().compactMap { $0 }) else { continue }
            outcomes.append(TapOutcome(sourceTime: sources[i], rect: changed.rect, share: changed.share))
        }
        tapTargets = found
        tapOutcomes = outcomes
        blankTaps = blank
    }

    /// The director's move as it made it, untouched since: Polish makes it again for the video as
    /// it has become (other titles, another length), which no hand-made change is lost by.
    var hasUntouchedDirectorMove: Bool {
        guard let made = lastDirected, let now = shots.first(where: { $0.id == made.id }) else { return false }
        return now == made && hasDirectorMove
    }

    /// The camera's moves are the director's own: one custom move over the whole video.
    var hasDirectorMove: Bool {
        let camera = shots.filter { !$0.isDevice }
        let content = max(0.1, preview.trimEnd - preview.trimStart)
        guard camera.count == 1, let move = camera.first else { return false }
        return move.kind == .keyframes && move.start < 0.05 && move.duration > 0.7 * content
    }

    /// Replaces the camera moves (not device moves) with one directed move. One undo step.
    func directCamera() {
        guard !refuseLocked(.camera) else { return }
        checkpoint()
        if !applyDirector() { NSSound.beep() }
    }

    /// The directed move, in place of the camera moves, without an undo step of its own (Polish
    /// Whole Video makes it part of its own). False if there's nothing to direct. `plan`: an
    /// agent's storyboard to frame; without one, a storyboard's move still in place is made again
    /// from its own shots (another shape, a template, Polish), and anything else from the taps.
    @discardableResult
    func applyDirector(plan given: [PlannedBeat]? = nil) -> Bool {
        let plan = given ?? boardPlan.flatMap { b in shots.contains { $0.id == b.shot } ? b.beats : nil }
        // Measured without the moves it replaces (a page's sections are sized by how close the
        // camera can go, so before the beats are found).
        let had = shots
        shots.removeAll { !$0.isDevice }
        var (beats, wide) = plan.map(plannedBeats) ?? (directorBeats(spacing: 1.4), [])
        // Beside a headline a wide device (or a group) has its own half of the frame and no more:
        // any closer and it's over the words. What happens while they're up is seen whole.
        if plan == nil, groupIsWide, self.aspect.isWide(custom: customSize), abs(style.deviceX) > 0.05, !offLanes.contains(.titles) {
            let words = titles.filter { !$0.isPicture && $0.depth == .back }
            beats.removeAll { b in
                let at = b.t - preview.trimStart
                return words.contains { at > $0.start - 0.5 && at < $0.start + $0.duration - 0.25 }
            }
        }
        // A hand on the laptop's trackpad or keys is off the picture in a close-up of the screen, just as
        // it clicks: every shot has the whole laptop instead, from over the deck, a little closer
        // for each click. (A storyboard's shots are framed as its author asked.)
        let onPad = plan == nil && handIsOnDeck && motion != .frontOn
        if onPad { wide = Set(beats.indices) }
        let looksDown = style.cameraPitchDeg >= Hands.leastPitch
        guard !beats.isEmpty else {
            shots = had
            return false
        }
        let (close, onScreen) = directorZoom()
        let sharp = sharpest(screenWidth: CGFloat(onScreen.w))
        let t0 = preview.trimStart
        let start = 0.0, end = max(1, preview.trimEnd - t0)
        let aspect = preview.videoSize.height > 0 ? Float(preview.videoSize.width / preview.videoSize.height) : 0.46
        // Pan is in device heights: the screen's share of the device's height, as it stands
        // (about 94% on a phone; all of it for a window or a screen on its own).
        let screenH = screenShareOfDevice(at: (start + end) / 2) ?? 0.94
        // Shots, as Matte's camera makes them (and a camera operator would): the camera holds a
        // framing, moves fast and lands soft on the next a moment before the tap, drifts slowly
        // sideways while it plays (never creeping in), and between taps far apart pulls out to a
        // wide shot, so close-ups and wide shots alternate. Each shot turns well to one side, the
        // next to the other: a new angle, never the same framing nudged.
        // A headline behind the device stays sharp: the lens blur a close-up brings would blur
        // it with the background.
        let behind = titles.filter { !$0.isPicture && $0.depth == .back }
        func headlineBehind(_ t: Double) -> Bool { behind.contains { t >= $0.start - 0.3 && t <= $0.start + $0.duration + 0.3 } }
        func key(_ t: Double, _ f: Framing, ease: CameraEasing) -> CameraKeyframe {
            var k = CameraKeyframe(at: min(1, max(0, (t - start) / (end - start))))
            k.zoom = f.zoom
            k.yaw = f.yaw
            k.pitch = f.pitch
            k.panX = f.panX
            k.panY = f.panY
            k.blur = f.zoom > 1.05 && !onPad && !headlineBehind(t) ? 0.35 : 0
            // (unless the scene's own camera looks down at the deck already)
            if onPad, !looksDown {
                k.pitch += Hands.deskPitch - 5 - style.cameraPitchDeg
                k.zoom /= Hands.deskDistance
                k.panY += Hands.deskPan
            }
            k.easing = ease
            if ease == .custom { k.curve = Self.fastOut }
            return k
        }
        // How close each beat goes: as close as shows all of it, what's spread across the screen
        // at most 60% of the frame each way (a drag's whole path, or two taps close together); a
        // push of less than a quarter isn't worth making, so such a beat is a new angle instead.
        let wideScreen = preview.videoSize.width > preview.videoSize.height
        // What a beat frames. On a wide screen (a window, a page) with something small under the
        // pointer (a dot, a button), with what's round it: at least 40% of the screen across and
        // 35% down, not a frame of empty canvas.
        func target(_ b: Beat) -> CGRect? {
            guard let r = b.target else { return nil }
            return wideScreen && !b.area ? r.insetBy(dx: -max(0, (0.4 - r.width) / 2), dy: -max(0, (0.35 - r.height) / 2)) : r
        }
        // The closest each beat may go: its target filling the frame, whole. Closer, to put the
        // device's edge well past the frame's, would crop what it frames.
        let most: [Float] = beats.map { b in
            guard let r = target(b) else { return .infinity }
            return min(1 / (Float(r.width) * onScreen.w), 1 / (Float(r.height) * onScreen.h), max(1, sharp))
        }
        var zooms = beats.map { b -> Float in
            var fitW = b.spread.x > 0.01 ? 0.6 / (b.spread.x * onScreen.w) : .infinity
            var fitH = b.spread.y > 0.01 ? 0.6 / (b.spread.y * onScreen.h) : .infinity
            // A known target fills about three quarters of the frame, whole; an area the agent
            // chose nearly all of it (what they framed is the shot).
            if let r = target(b) {
                let fill: Float = b.area ? 0.9 : 0.75
                fitW = min(fitW, fill / (Float(r.width) * onScreen.w))
                fitH = min(fitH, fill / (Float(r.height) * onScreen.h))
            }
            let z = max(1, min(close, fitW, fitH))
            // A tap on nothing (no control read under it, nothing round it to see) that changes
            // nothing there either: no close-up of an empty patch of screen.
            // (On a wide screen, a window's or a page's, the click comes with a pointer: it and
            // its click are what the close-up shows, the camera arriving as it does.)
            if z >= 1.25, b.target == nil, plan == nil, !wideScreen {
                let source = workingEdits.sourceTime(at: b.t)
                if blankTaps.contains(where: { abs($0 - source) < 0.25 }) {
                    let c = b.focus
                    let w = CGFloat(min(1, 1 / (z * onScreen.w))), h = CGFloat(min(1, 1 / (z * onScreen.h)))
                    let view = CGRect(x: min(max(0, CGFloat(c.x) - w / 2), 1 - w), y: min(max(0, CGFloat(c.y) - h / 2), 1 - h), width: w, height: h)
                    let did = tapOutcomes.first { abs($0.sourceTime - source) < 0.25 }
                    if did.map({ TapOutcomes.leavesOut($0.rect, view: view) }) ?? true { return 1 }
                }
            }
            return z < 1.25 ? 1 : z
        }
        // The storyboard's wide shots: the whole device, from a new angle.
        for i in wide { zooms[i] = 1 }
        // Where each beat's spot is in the frame, as the device stands (moves aside: no camera
        // moves now): the camera aims there, wherever the layout puts the device (to one side
        // beside a headline, say), not at the middle of the frame. Pan is in device heights.
        let frameSize = self.aspect.size(.hd1080)
        let frameWide = Float(frameSize.width) / Float(max(1, frameSize.height))
        let deviceTall = max(0.05, onScreen.h / screenH)
        // The layout moves the device aside by shifting the whole picture (`deviceX`, `deviceY`:
        // fractions of the frame), and that shift stays through a keyframed close-up while the
        // zoom magnifies everything round the aim: aiming at the spot's place in the frame, shift
        // and all, put it off centre by the shift times (zoom - 1), more the closer the shot (a
        // window beside a headline: close-ups on its clicks landed on its edge and the background).
        let aims: [(x: Float, y: Float)] = beats.indices.map { i in
            // A watch's close-up is its whole face: aimed at a spot on it, the face's far edge
            // leaves the frame.
            let c = style.deviceSize.isWatch ? (x: Float(0.5), y: Float(0.5)) : beats[i].focus
            if let f = preview.framePoint(at: beats[i].t - t0, x: c.x, y: c.y), f.x.isFinite, f.y.isFinite {
                let held = 1 - 1 / max(1, zooms[i])
                let x = Float(f.x) - 0.5 - style.deviceX * held, y = Float(f.y) - 0.5 - style.deviceY * held
                return (x * frameWide / deviceTall, y / deviceTall)
            }
            return ((c.x - 0.5) * screenH * aspect, (c.y - 0.5) * screenH)
        }
        // Turned 22-28 degrees, to alternating sides; tilted a little, differently each time.
        var sides: [Float] = beats.indices.map { $0 % 2 == 0 ? 1 : -1 }
        // Less when the layout already turns the device (toward a headline beside it): the two
        // add up, and a screen turned much past 40 degrees can't be read.
        let ownTurn = abs(style.deviceYawDeg)
        // And a wide screen (a page, a window) turned as far as a phone loses its far side and
        // crops its near edge in a close-up: nearer face-on, as a reader holds a page.
        let turnScale = max(0.35, 1 - ownTurn / 40) * (wideScreen ? 0.5 : 1)
        var turns: [Float] = beats.indices.map { (22 + Float(($0 * 5) % 7)) * turnScale }
        // A page or a window tilted as far reads as text leaning away: half as much.
        let tilts: [Float] = beats.indices.map { [6, 9, 4, 8][$0 % 4] * (wideScreen ? 0.5 : 1) }
        // A close-up faces the camera nearly flat, so what it frames reads (Matte's do): the turn
        // and tilt are the wide shots', and fade as the camera closes in, to a fifth of them at
        // 1.3x and closer.
        func flat(_ zoom: Float) -> Float { 1 - 0.8 * min(1, max(0, (zoom - 1) / 0.3)) }
        // On the music's beat, when there's music with one: each shot lands on the beat nearest
        // where it would (never after its tap).
        let grid = musicBeats.map { $0 }
        let barLines = beatClip.map { self.beats(of: $0, bars: true) } ?? []
        let drops = musicDrops
        func onBeat(_ t: Double, before tap: Double) -> Double {
            guard let b = grid.filter({ $0 <= tap - 0.15 && abs($0 - t) <= 0.3 }).min(by: { abs($0 - t) < abs($1 - t) }) else { return t }
            return b
        }
        // A beat on a tap with nothing round it to see beforehand (`blankTaps`).
        let edits = workingEdits
        func blank(_ b: Beat) -> Bool {
            let source = edits.sourceTime(at: b.t)
            return blankTaps.contains { abs($0 - source) < 0.25 }
        }
        // A close-up that leaves out what its tap does (the button's in frame; the route it draws
        // on the map isn't): once the tap's made the camera pulls back to show it. Only where
        // there's time to before the next shot; in a storyboard, only on a tap whose framing was
        // left to the director (a shot framed by name or area is its author's).
        func showsResult(_ i: Int) -> Bool {
            guard plan == nil || beats[i].result, zooms[i] > 1 else { return false }
            let b = beats[i]
            let room = (i + 1 < beats.count ? beats[i + 1].t : preview.trimEnd - 0.4) - b.end
            guard room >= 2.2 else { return false }
            let from = edits.sourceTime(at: b.t), to = edits.sourceTime(at: b.end)
            let c = b.focus
            let w = CGFloat(min(1, 1 / (zooms[i] * onScreen.w))), h = CGFloat(min(1, 1 / (zooms[i] * onScreen.h)))
            let view = CGRect(x: min(max(0, CGFloat(c.x) - w / 2), 1 - w), y: min(max(0, CGFloat(c.y) - h / 2), 1 - h), width: w, height: h)
            // A new screen (half of it or so changed) is always shown whole: a close-up only ever
            // has a corner of it.
            return tapOutcomes.contains { $0.sourceTime > from - 0.25 && $0.sourceTime < to + 0.25
                && ($0.rect.width * $0.rect.height >= 0.4 || TapOutcomes.leavesOut($0.rect, view: view)) }
        }
        // When each line of words comes on: a close-up still held then would cover one beside the
        // device (the headline back for the ending), so the camera is whole again as it arrives.
        let arrivals = (offLanes.contains(.titles) ? [] : titles).filter { !$0.isPicture }.map(\.start)
        func move() -> CameraShot {
            let first = sides.first ?? 1
            let hero = Framing(zoom: 1, yaw: 14 * first * turnScale, pitch: 6, panX: 0, panY: 0)
            var keys = [key(start, hero, ease: .linear)]
            var now = hero, at = start
            var jumps = 0
            // Move to `f`, landing at `t`: hold (drifting) where it is until the move starts.
            func cut(to f: Framing, at t: Double, takes: Double) {
                let leave = max(at + 0.05, t - takes)
                if leave > at + 0.1 {
                    // A slow sideways drift while it holds.
                    var drift = now
                    drift.yaw += (now.yaw >= 0 ? 2 : -2) * flat(now.zoom)
                    keys.append(key(leave, drift, ease: .custom))
                } else {
                    keys[keys.count - 1].easing = .custom
                    keys[keys.count - 1].curve = Self.fastOut
                }
                keys.append(key(t, f, ease: .linear))
                now = f
                at = t
            }
            for (i, b) in beats.enumerated() {
                let tap = b.t - t0
                // A long way from the last shot: out to a wide one first, so the next close-up reads.
                if i > 0, zooms[i] > 1, now.zoom > 1.05, tap - at > 3.2 {
                    let wide = Framing(zoom: 1, yaw: -14 * sides[i] * turnScale, pitch: 5, panX: 0, panY: 0)
                    cut(to: wide, at: at + (tap - at) / 2, takes: 0.7)
                }
                let shot = Framing(zoom: onPad ? 1.08 : zooms[i], yaw: turns[i] * sides[i] * flat(zooms[i]), pitch: tilts[i] * flat(zooms[i]),
                                   panX: zooms[i] > 1 ? aims[i].x : 0, panY: zooms[i] > 1 ? aims[i].y : 0)
                // Into a close-up from a wide framing, every other time: a cut on the action, the
                // framing changing on the tap itself, as an editor would cut, instead of a move.
                let jump = zooms[i] >= 1.35 && now.zoom <= 1.1
                if jump { jumps += 1 }
                if zooms[i] <= 1, now.zoom > 1.1, let c = b.cut.map({ $0 - t0 }), c > at + 0.1, c <= tap + 0.01 {
                    // Out of a close-up into a wide shot that opens a clip: on the cut, with the
                    // footage. A move across it would show the new clip's first moments close.
                    cut(to: shot, at: c, takes: 1.0 / 60)
                } else if jump, jumps % 2 == 1, tap - 0.12 > at + 0.3 {
                    cut(to: shot, at: tap - 0.12, takes: 1.0 / 60)
                } else if zooms[i] > 1, blank(b) {
                    // Nothing there until the tap (a blank canvas, the pointer still on its way):
                    // the camera arrives with it, not ahead of it to hold on an empty frame.
                    cut(to: shot, at: max(at + 0.3, tap - 0.12), takes: 0.6)
                } else {
                    var land = onBeat(max(at + 0.3, tap - 0.45), before: tap)
                    // A headline behind the device still up as the camera would start in: it
                    // waits for it to go, landing by just after the tap, rather than the close-up
                    // hiding it (and being pulled back wide for that).
                    if zooms[i] > 1, let gone = behind.filter({ $0.start < land && $0.start + $0.duration > land - 0.6 })
                        .map({ $0.start + $0.duration }).max(), gone + 0.6 <= tap + 0.35 {
                        land = max(land, gone + 0.6)
                    }
                    cut(to: shot, at: land, takes: zooms[i] > 1 ? 0.6 : 0.8)
                }
                // A punch inside a held close-up: a quarter closer in a fifth of a second, fast out,
                // then holding there. On the music's drop when one comes while it holds (where the
                // music hits hardest), else on the first bar line; without music, on the last tap
                // (the payoff) itself.
                // Up to the next clip's cut where a wide shot opens it (see above).
                let cutAhead = i + 1 < beats.count && zooms[i + 1] <= 1 ? beats[i + 1].cut.map { $0 - t0 - 0.15 } : nil
                let result = showsResult(i)
                let nextTap = i + 1 < beats.count ? beats[i + 1].t - t0 : end
                let words = zooms[i] > 1 ? arrivals.filter { $0 > tap + 0.8 && $0 < nextTap - 0.5 && $0 < end - 0.8 }.min() : nil
                let holdEnd = min(end - 1.5, b.end - t0 + (result ? 0.3 : 0.6), cutAhead ?? .infinity, words.map { $0 - 0.6 } ?? .infinity)
                if zooms[i] > 1, !result {
                    let punchAt = barLines.isEmpty
                        ? (i == beats.count - 1 ? tap : nil)
                        : drops.first { $0 > at + 0.3 && $0 < holdEnd - 0.5 } ?? barLines.first { $0 > at + 0.3 && $0 < holdEnd - 0.5 }
                    if let p = punchAt, p > at + 0.15, p + 0.2 < holdEnd - 0.2 {
                        keys.append(key(p, now, ease: .custom))
                        keys[keys.count - 1].curve = [0.2, 0.9, 0.3, 1]
                        var punched = now
                        punched.zoom = min(punched.zoom * 1.25, max(punched.zoom, sharp))
                        // Past a watch's close-up its face crops (see directorZoom).
                        if style.deviceSize.isWatch { punched.zoom = min(punched.zoom, max(now.zoom, close)) }
                        keys.append(key(p + 0.2, punched, ease: .linear))
                        now = punched
                        at = p + 0.2
                    }
                }
                // Held through what happens, then on.
                let held = holdEnd
                if held > at + 0.2 {
                    var drift = now
                    drift.yaw += (now.yaw >= 0 ? 3 : -3) * flat(now.zoom)
                    drift.panX += (now.yaw >= 0 ? -0.01 : 0.01) * flat(now.zoom)
                    keys.append(key(held, drift, ease: .linear))
                    now = drift
                    at = held
                }
                if result {
                    // Back to the whole screen, from the other side, as what the tap did appears.
                    let whole = Framing(zoom: 1, yaw: -14 * sides[i] * turnScale, pitch: 5, panX: 0, panY: 0)
                    cut(to: whole, at: at + 0.6, takes: 0.6)
                } else if let words, words > at {
                    // Words coming on while it holds: whole again as they arrive, not covering them
                    // (or backed off to wide for the whole shot, as the check below would have it).
                    let whole = Framing(zoom: 1, yaw: -14 * sides[i] * turnScale, pitch: 5, panX: 0, panY: 0)
                    cut(to: whole, at: max(at + 0.5, words), takes: 0.6)
                } else if zooms[i] > 1, let gone = b.leave.map({ $0 - t0 }), gone > at, gone < end - 1.5 {
                    // A page's section, as the page scrolls on: out to the whole screen while it
                    // moves, holding on the section until then.
                    let whole = Framing(zoom: 1, yaw: -14 * sides[i] * turnScale, pitch: 5, panX: 0, panY: 0)
                    cut(to: whole, at: gone + 0.75, takes: 0.6)
                }
            }
            // The ending: back to a whole view of the device from the other side, settled.
            let last = Framing(zoom: 1, yaw: -12 * (sides.last ?? 1) * turnScale, pitch: 5, panX: 0, panY: 0)
            // (Whole by 0.8 s before the end: an end card over the product starts arriving 0.6 s
            // before it, and over a close-up still pulling back it sat on the screen's words.)
            if end - at > 0.9 { cut(to: last, at: max(at + 0.6, end - 0.8), takes: 0.8) }
            keys.append(key(end, now, ease: .linear))
            // Keep keys in order and apart (beats can crowd the end).
            keys.sort { $0.at < $1.at }
            // (A cut's two keys are a frame apart: half a frame is the least that keeps them both.)
            let gap = (1.0 / 120) / max(0.1, end - start)
            var spaced: [CameraKeyframe] = []
            for k in keys where spaced.last.map({ k.at - $0.at > gap }) ?? true { spaced.append(k) }
            var shot = CameraShot(kind: .keyframes, start: start, duration: end - start)
            shot.keys = spaced
            shot.blend = 0.6
            // Front On keeps the device square to the camera: close-ups come straight in.
            return motion == .frontOn ? shot.straightened : shot
        }

        // Each close framing looked at as it plays. Where the device would graze the frame's edge
        // (in a tall frame the closest framing puts the screen edge to edge), that beat first goes
        // closer, so the crop is plainly on purpose, and failing that pulls back until it has room;
        // where it would cover a title, it pulls back. Both as the review counts them: grazing for
        // 0.75 s or more (passing through it between two framings is a move, not a mistake), a
        // title covered for half a second or more.
        let others = shots
        let shown = offLanes.contains(.titles) ? [] : titles
        let base = zooms
        var pushes = Array(repeating: 0, count: beats.count)
        var flipped = Array(repeating: false, count: beats.count)
        // Where the device is at the edge with every shot wide (a laptop's base at the bottom of
        // the frame, as the layout stands it): not a close-up's to put right by backing off, which
        // never clears it and took the close-ups before and after such a stretch out to wide.
        zooms = zooms.map { _ in 1 }
        shots = others + [move()]
        let wideGraze = Review.deviceAtEdge(deviceSamples())
        zooms = base
        var shot = move()
        for _ in 0..<14 {
            shots = others + [shot]
            let samples = deviceSamples().sorted { $0.time < $1.time }
            let grazing = Review.deviceAtEdge(samples.filter { s in
                guard wideGraze.contains(where: { $0.contains(s.time) }) else { return true }
                let p = s.screen
                let tall = (hypot(p[3].x - p[0].x, p[3].y - p[0].y) + hypot(p[2].x - p[1].x, p[2].y - p[1].y)) / 2
                return Float(tall) > 1.15 * onScreen.h
            })
            var hidden: [ClosedRange<Double>] = []
            var covered: ClosedRange<Double>?
            for s in samples {
                if shown.contains(where: { Review.blocks(s, $0, aspect: self.aspect) }) {
                    covered = covered.map { $0.lowerBound...s.time } ?? s.time...s.time
                } else {
                    if let c = covered, Review.lasts(c) >= Review.hiddenTitleSeconds { hidden.append(c) }
                    covered = nil
                }
            }
            if let c = covered, Review.lasts(c) >= Review.hiddenTitleSeconds { hidden.append(c) }
            // A title beside the device that a shot turns the device away from: that shot turns the
            // other way, toward it.
            // A screen turned so far it can't be read (past about 40 degrees, from how much
            // narrower it looks than it is), for half a second or more: that shot turns less.
            let screenWide = preview.videoSize.height > 0 ? Float(preview.videoSize.width / preview.videoSize.height) : 0.46
            var edgeOn: [ClosedRange<Double>] = []
            var run: ClosedRange<Double>?
            for s in samples {
                let p = s.screen
                let w = (hypot(p[1].x - p[0].x, p[1].y - p[0].y) + hypot(p[2].x - p[3].x, p[2].y - p[3].y)) / 2
                let h = (hypot(p[3].x - p[0].x, p[3].y - p[0].y) + hypot(p[2].x - p[1].x, p[2].y - p[1].y)) / 2
                let frameRatio = CGFloat(frameWide)
                let looks = h > 0 ? Float(w * frameRatio / h) / screenWide : 1
                if looks < cos(40 * .pi / 180) {
                    run = run.map { $0.lowerBound...s.time } ?? s.time...s.time
                } else {
                    if let r = run, r.upperBound - r.lowerBound >= 0.5 { edgeOn.append(r) }
                    run = nil
                }
            }
            if let r = run, r.upperBound - r.lowerBound >= 0.5 { edgeOn.append(r) }
            let away = Review.turnedAwayTitles(shown, aspect: self.aspect, content: end, device: samples)
            let turnedFrom = shown.filter { away[$0.id] != nil }.map { $0.start...($0.start + $0.duration) }
            var changed = false
            for (i, b) in beats.enumerated() {
                // From the move into this framing to where the next one lands (not past it: what
                // goes wrong in the next shot is the next shot's to put right).
                let next = i + 1 < beats.count ? beats[i + 1].t - t0 - 0.45 : .infinity
                let from = max(start, b.t - t0 - 0.35 - 0.6), to = max(b.t - t0, min(b.end - t0 + 0.6 + 0.6, next))
                // Each stretch is this shot's to put right only if it begins with this shot (its move
                // in under way, about 1.1 s before its tap, until the next shot's): one the shot
                // before began, running on into this one, is that shot's.
                let own = (from: i == 0 ? -Double.infinity : b.t - t0 - 1.1,
                           to: i + 1 < beats.count ? beats[i + 1].t - t0 - 1.1 : .infinity)
                func hits(_ r: [ClosedRange<Double>]) -> Bool {
                    r.contains { $0.upperBound >= from && $0.lowerBound <= to && $0.lowerBound >= own.from && $0.lowerBound < own.to }
                }
                if !flipped[i], hits(turnedFrom) {
                    sides[i] = -sides[i]
                    flipped[i] = true
                    changed = true
                }
                if hits(edgeOn), turns[i] > 4 {
                    turns[i] *= 0.6
                    changed = true
                }
                // A storyboard's wide shot stays wide: at the edge, it turns less.
                if wide.contains(i) {
                    if hits(grazing), turns[i] > 4 {
                        turns[i] *= 0.6
                        changed = true
                    }
                    continue
                }
                if hits(hidden), zooms[i] > 1 {
                    zooms[i] = max(1, zooms[i] * 0.92)
                    pushes[i] = 99
                    changed = true
                } else if hits(grazing) {
                    if pushes[i] < 3, zooms[i] < most[i] - 0.02 {
                        zooms[i] = min(base[i] * 1.5, most[i], zooms[i] * 1.12)
                        pushes[i] += 1
                        changed = true
                    } else if zooms[i] > 1 {
                        // Closer didn't do it: back from where it started, until it has room.
                        zooms[i] = max(1, (pushes[i] < 4 ? base[i] : zooms[i]) * 0.92)
                        pushes[i] = 4
                        changed = true
                    } else if turns[i] > 4 {
                        // As wide as it goes and still at the edge (a wide screen, turned, its near
                        // side grown past the frame): it turns less.
                        turns[i] *= 0.6
                        changed = true
                    }
                }
            }
            guard changed else { break }
            shot = move()
        }
        shots = others + [shot]
        selectedShot = shot.id
        lastDirected = shot
        boardPlan = plan.map { (shot.id, $0) }
        return true
    }
}
