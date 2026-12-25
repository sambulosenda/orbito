import AVFoundation
import AnimatorKit
import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension AppModel {
    // MARK: Undo

    /// Everything the user edits: one value, so undo is a matter of keeping old ones.
    struct Snapshot: Equatable {
        var clips: [FootageClip]
        var motion: MotionPreset
        var aspect: OutputAspect
        var customSize = CustomExportSize()
        var backgroundMode: BackgroundMode
        var color1: Color
        var color2: Color
        var backgroundImage: URL?
        var backgroundVideo: URL?
        var style: Style
        var audio: AudioSettings
        var titles: [Title]
        var cards: CardSettings
        var shots: [CameraShot]
        var crop: CropSettings
        var censors: [Censor]
        var hands: [HandClip] = []
        var typing: [TypedText] = []
        var touches: TouchSet
        var edits: EditList?
        var trim = Trim()
        var stillDuration: Double?
        var extraTracks: [DeviceTrack] = []
        var primaryPlacement = PrimaryPlacement()
        var primaryVisibleEnd: Double? = nil
        var rotationMarkers: [DeviceRotation] = []
        var foldMarkers: [DeviceFold] = []
        var outerVideo: URL? = nil
        var outerVideoOffset: Double = 0
        var captions = CaptionTrack()
        var offLanes: Set<TrackLane> = []
        var environmentImage: URL? = nil
        var screenChrome = ScreenChrome()
        var callouts: [Callout] = []
        var scene: SceneChoice? = nil
    }

    /// The in and out points, in seconds of the edited video. They are kept by the preview,
    /// which everything reads them from; this is how they get into Undo and into "edited".
    struct Trim: Equatable {
        var start: Double = 0
        /// Nil: the video's end, wherever an edit puts that.
        var end: Double?

        static func == (a: Trim, b: Trim) -> Bool {
            guard abs(a.start - b.start) < 0.005 else { return false }
            switch (a.end, b.end) {
            case (nil, nil): return true
            case let (x?, y?): return abs(x - y) < 0.005
            default: return false
            }
        }
    }

    var trim: Trim { trim(start: preview.trimStart, end: preview.trimEnd) }

    func trim(start: Double, end: Double) -> Trim {
        Trim(start: start, end: end >= preview.duration - 0.01 ? nil : end)
    }

    var snapshot: Snapshot {
        Snapshot(clips: footage?.clips ?? [], motion: motion, aspect: aspect, customSize: customSize, backgroundMode: backgroundMode, color1: color1, color2: color2,
                 backgroundImage: backgroundImage, backgroundVideo: backgroundVideo, style: style, audio: audio, titles: titles, cards: cards,
                 shots: shots, crop: crop, censors: censors, hands: hands, typing: typing, touches: touches, edits: edits, trim: trim,
                 stillDuration: preview.isStill ? preview.stillDuration : nil,
                 extraTracks: extraTracks, primaryPlacement: primaryPlacement, primaryVisibleEnd: primaryVisibleEnd,
                 rotationMarkers: rotationMarkers, foldMarkers: foldMarkers, outerVideo: outerVideo, outerVideoOffset: outerVideoOffset,
                 captions: captions, offLanes: offLanes,
                 environmentImage: environmentImage, screenChrome: screenChrome, callouts: callouts, scene: scene)
    }

    /// Moves the in or out point as one step of its own (I, O and Clear Trim).
    func setTrim(start: Double? = nil, end: Double? = nil) {
        checkpoint()
        preview.setTrim(start: start, end: end)
    }


    /// Starts tracking changes; called once the model exists.
    func startUndo() {
        history = [snapshot]
        historyIndex = 0
        watchSnapshot()
    }

    /// Re-arms on every change to anything in the snapshot. Changes settle for a moment
    /// before they become a step, so a slider drag is one undo.
    func watchSnapshot() {
        withObservationTracking { _ = snapshot } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                checkpointTask?.cancel()
                checkpointTask = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(450))
                    guard !Task.isCancelled else { return }
                    self?.checkpoint()
                }
                watchSnapshot()
            }
        }
    }

    /// Folds the current state into the latest undo step, if that step already holds the
    /// current clips (otherwise the pending checkpoint will record everything together).
    func amendLastStep() {
        guard historyIndex > 0, history.indices.contains(historyIndex), history[historyIndex].clips == footage?.clips else { return }
        history[historyIndex] = snapshot
    }

    func resetHistory() {
        history = [snapshot]
        historyIndex = 0
        revision += 1
    }

    /// An edit can move the trim (the video is now shorter than where it ended). That belongs
    /// to the edit's own step, which may have been recorded before the video was rebuilt.
    func foldTrimIntoLastStep() {
        guard !restoring, history.indices.contains(historyIndex) else { return }
        var last = history[historyIndex]
        guard last.trim != trim else { return }
        last.trim = trim
        guard last == snapshot else { return }
        history[historyIndex] = last
        documentChanged()
    }

    func checkpoint() {
        guard !restoring, !history.isEmpty else { return }
        let now = snapshot
        guard now != history[historyIndex] else { return }
        history.removeSubrange((historyIndex + 1)...)
        history.append(now)
        if history.count > 200 { history.removeFirst(history.count - 200) }
        historyIndex = history.count - 1
        revision += 1
        documentChanged()
    }

    /// Starts a change made in several parts (some of them settling into history while the
    /// preview is rebuilt) that is to be one undo step. Returns where it starts, for `endOneStep`.
    func beginOneStep() -> Int {
        checkpoint()
        return historyIndex
    }

    /// Folds everything since `beginOneStep` into one step. Returns it (before and after), or
    /// nil if nothing changed.
    @discardableResult
    func endOneStep(from start: Int) -> (from: Snapshot, to: Snapshot)? {
        guard history.indices.contains(start) else { return nil }
        if history.count > start + 1 {
            history.removeSubrange((start + 1)...)
            historyIndex = start
        }
        checkpoint()
        return historyIndex == start + 1 ? (history[start], history[historyIndex]) : nil
    }

    /// What a style change was about, for the Undo item: the inspector's section names.
    static func styleStepName(_ a: Style, _ b: Style) -> String {
        let size = a.deviceScale != b.deviceScale
        let place = a.deviceX != b.deviceX || a.deviceY != b.deviceY
        let turn = a.deviceYawDeg != b.deviceYawDeg || a.devicePitchDeg != b.devicePitchDeg || a.deviceRollDeg != b.deviceRollDeg
        let groups: [(Bool, String)] = [
            (a.deviceModel != b.deviceModel || a.deviceSize != b.deviceSize, "Device Model"),
            (a.flat != b.flat || a.screenOnly != b.screenOnly, "Device Style"),
            (a.lidIntro != b.lidIntro, "Lid Opening"),
            (a.keyLight != b.keyLight || a.keyLightAuto != b.keyLightAuto, "Keyboard Light"),
            (a.watchBand != b.watchBand, "Watch Strap"),
            (a.deviceColor != b.deviceColor || a.clay != b.clay || a.clayColor != b.clayColor || a.customFinish != b.customFinish || a.customFinishColor != b.customFinishColor || a.deviceLogo != b.deviceLogo, "Device Finish"),
            (a.hideNotch != b.hideNotch, "Notch"),
            (a.gradeExposure != b.gradeExposure || a.gradeContrast != b.gradeContrast || a.gradeSaturation != b.gradeSaturation, "Colour"),
            (a.cornerRadius != b.cornerRadius || a.screenCorner != b.screenCorner, "Corner Radius"),
            (size || place || turn, [size, place, turn].filter { $0 }.count > 1 ? "Placement"
                : size ? "Device Size" : place ? "Device Position" : "Device Rotation"),
            (a.shadowSoftness != b.shadowSoftness || a.shadowOpacity != b.shadowOpacity || a.lightAngleDeg != b.lightAngleDeg
                || a.shadowBelow != b.shadowBelow || a.shadowDistance != b.shadowDistance || a.shadowTinted != b.shadowTinted
                || a.shadowTint != b.shadowTint, "Shadow"),
            (a.lights != b.lights || a.roomLight != b.roomLight, "Lights"),
            (a.realShadows != b.realShadows, "Real Shadows"),
            (a.glow != b.glow || a.glowColor != b.glowColor, "Glow"),
            (a.cameraYawDeg != b.cameraYawDeg || a.cameraPitchDeg != b.cameraPitchDeg || a.cameraPanX != b.cameraPanX
                || a.cameraPanY != b.cameraPanY || a.cameraDistance != b.cameraDistance || a.cameraLens != b.cameraLens, "Camera"),
            (a.studio != b.studio || a.envIntensity != b.envIntensity || a.envYawDeg != b.envYawDeg || a.envPitchDeg != b.envPitchDeg
                || a.envContrast != b.envContrast || a.envBackground != b.envBackground || a.screenLight != b.screenLight, "Studio Light"),
            (a.pattern != b.pattern || a.patternColor != b.patternColor || a.patternOpacity != b.patternOpacity
                || a.patternSize != b.patternSize || a.patternWeight != b.patternWeight || a.patternRotationDeg != b.patternRotationDeg, "Pattern"),
            (a.bgVideoBlur != b.bgVideoBlur || a.bgVideoDim != b.bgVideoDim
                || a.bgImageBlur != b.bgImageBlur || a.bgImageDim != b.bgImageDim
                || a.bgGradient != b.bgGradient || a.bgGradientAngleDeg != b.bgGradientAngleDeg
                || a.bgBlend != b.bgBlend || a.bgBlendColor != b.bgBlendColor || a.bgBlendOpacity != b.bgBlendOpacity
                || a.bgEven != b.bgEven, "Background"),
            (a.bgMotion != b.bgMotion || a.bgMotionSpeed != b.bgMotionSpeed || a.bgMotionAmount != b.bgMotionAmount, "Background Motion"),
            (a.bgParallax != b.bgParallax, "Background Depth"),
            (a.bgGrain != b.bgGrain || a.grainWholeFrame != b.grainWholeFrame, "Grain"),
            (a.vignette != b.vignette || a.vignetteSoftness != b.vignetteSoftness, "Vignette"),
            (a.hand != b.hand || a.handLeft != b.handLeft || a.handPointer != b.handPointer || a.handThumb != b.handThumb
                || a.handHold != b.handHold || a.handBoth != b.handBoth || a.handTouchScreen != b.handTouchScreen, "Hand"),
            (a.motionSpeed != b.motionSpeed || a.motionBounce != b.motionBounce || a.motionDelay != b.motionDelay, "Motion"),
            (a.motionBlur != b.motionBlur || a.lensBlur != b.lensBlur || a.focusOffset != b.focusOffset || a.bloom != b.bloom
                || a.bloomThreshold != b.bloomThreshold || a.bloomSpread != b.bloomSpread || a.reflection != b.reflection, "Effects"),
            (a.rippleSize != b.rippleSize || a.rippleColor != b.rippleColor || a.rippleAutoColor != b.rippleAutoColor
                || a.rippleShape != b.rippleShape || a.rippleOpacity != b.rippleOpacity
                || a.autoZoom != b.autoZoom || a.zoomHold != b.zoomHold || a.hideIndicators != b.hideIndicators, "Tap Effects"),
            (a.scrollScreen != b.scrollScreen || a.scrollTravel != b.scrollTravel || a.scrollStart != b.scrollStart
                || a.scrollDuration != b.scrollDuration, "Screenshot Scroll"),
        ]
        let changed = groups.filter(\.0).map(\.1)
        if changed.count == 1 { return changed[0] }
        return changed.count > 2 ? "Look" : "Style Change"
    }

    var canUndo: Bool { historyIndex > 0 || (!history.isEmpty && snapshot != history[historyIndex]) }
    var canRedo: Bool { historyIndex < history.count - 1 }

    /// What the step changed, for "Undo Split" style menu titles.
    func stepName(from a: Snapshot, to b: Snapshot) -> String {
        // The first pass cuts, adds zooms and sets an ending in one step: named as a whole, not
        // after its largest part.
        if let pass = firstPassStep, a == pass.from, b == pass.to { return "Automatic Edit" }
        if let step = autoSteps.last(where: { $0.from == a && $0.to == b }) { return step.name }
        if a.edits != b.edits {
            let sa = a.edits?.segments ?? [], sb = b.edits?.segments ?? []
            let freezes = { (x: [EditSegment]) in x.filter(\.freeze).count }
            if b.edits == nil { return "Reset Edits" }
            if freezes(sb) != freezes(sa) { return "Freeze Frame" }
            if sb.count > max(1, sa.count) { return "Split" }
            if sb.count < sa.count { return "Delete Clip" }
            if a.edits?.exit != b.edits?.exit || zip(sa, sb).contains(where: { $0.transition != $1.transition }) { return "Transition" }
            if sa.map(\.id) != sb.map(\.id) { return "Reorder Clips" }
            if zip(sa, sb).contains(where: { abs($0.speed - $1.speed) > 1e-4 }) { return "Speed Change" }
            return "Clip Trim"
        }
        if a.stillDuration != b.stillDuration { return "Screenshot Length" }
        if a.extraTracks != b.extraTracks || a.primaryPlacement != b.primaryPlacement || a.primaryVisibleEnd != b.primaryVisibleEnd {
            let faces = { (s: Snapshot) in s.extraTracks.filter(\.isFaceCam).count }
            if faces(a) != faces(b) { return faces(a) < faces(b) ? "Add Face Cam" : "Delete Face Cam" }
            if a.extraTracks.count < b.extraTracks.count { return "Add Device Track" }
            if a.extraTracks.count > b.extraTracks.count { return "Delete Device Track" }
            let changed = b.extraTracks.filter { t in !a.extraTracks.contains(t) }
            return !changed.isEmpty && changed.allSatisfy(\.isFaceCam) ? "Face Cam Change" : "Device Track Change"
        }
        if a.rotationMarkers != b.rotationMarkers {
            return a.rotationMarkers.count < b.rotationMarkers.count ? "Add Rotation" : a.rotationMarkers.count > b.rotationMarkers.count ? "Delete Rotation" : "Rotation Change"
        }
        if a.foldMarkers != b.foldMarkers {
            return a.foldMarkers.count < b.foldMarkers.count ? "Add Fold" : a.foldMarkers.count > b.foldMarkers.count ? "Delete Fold" : "Fold Change"
        }
        if a.outerVideo != b.outerVideo || abs(a.outerVideoOffset - b.outerVideoOffset) > 0.005 {
            return b.outerVideo == nil ? "Clear Outer Screen" : "Outer Screen Change"
        }
        if a.offLanes != b.offLanes {
            return a.offLanes.count < b.offLanes.count ? "Turn Off Track" : "Turn On Track"
        }
        if a.captions != b.captions {
            return a.captions.cues.count < b.captions.cues.count ? "Add Captions" : a.captions.cues.count > b.captions.cues.count ? "Delete Captions" : "Caption Change"
        }
        if a.clips != b.clips { return "Clips Change" }
        if a.trim != b.trim { return "Trim" }
        if a.callouts != b.callouts {
            return a.callouts.count < b.callouts.count ? "Add Callout" : a.callouts.count > b.callouts.count ? "Delete Callout" : "Callout Change"
        }
        if a.titles != b.titles {
            // Named for what was added, removed or changed: a picture or words.
            let changed = a.titles.count < b.titles.count ? b.titles.last
                : a.titles.count > b.titles.count ? a.titles.first { t in !b.titles.contains { $0.id == t.id } }
                : zip(a.titles, b.titles).first { $0 != $1 }?.1
            let kind = changed?.isPicture == true ? "Picture" : "Title"
            return a.titles.count < b.titles.count ? "Add \(kind)" : a.titles.count > b.titles.count ? "Delete \(kind)" : "\(kind) Change"
        }
        if a.shots != b.shots {
            // A keyframe more in the camera's custom moves (Scene › Camera › Add Keyframe, or the keyframe editor).
            let keys = { (s: [CameraShot]) in s.filter { !$0.isDevice && $0.kind == .keyframes }.map(\.keys.count).reduce(0, +) }
            if a.shots.count <= b.shots.count, keys(b.shots) > keys(a.shots) { return "Add Camera Keyframe" }
            // The same moves with other keyframe values: a keyframe changed (Add Keyframe on one).
            let moves = { (s: [CameraShot]) in s.map { [$0.id.uuidString, "\($0.kind)"] } }
            if moves(a.shots) == moves(b.shots), keys(a.shots) == keys(b.shots), keys(a.shots) > 0,
               zip(a.shots, b.shots).allSatisfy({ $0.keys != $1.keys || $0 == $1 }) { return "Camera Keyframe Change" }
            return a.shots.count < b.shots.count ? "Add Camera Move" : a.shots.count > b.shots.count ? "Delete Camera Move" : "Camera Move Change"
        }
        if a.censors != b.censors { return "Blur" }
        if a.typing != b.typing { return a.typing.count < b.typing.count ? "Add Typing" : a.typing.count > b.typing.count ? "Delete Typing" : "Typing Change" }
        if a.hands != b.hands { return a.hands.count < b.hands.count ? "Add Hand" : a.hands.count > b.hands.count ? "Delete Hand" : "Hand Change" }
        if a.crop != b.crop { return "Crop" }
        if a.touches != b.touches { return "Taps" }
        if a.cards != b.cards { return "Intro & Outro" }
        if a.audio != b.audio { return "Audio Change" }
        if a.motion != b.motion { return "Motion Preset" }
        if a.aspect != b.aspect || a.customSize != b.customSize { return "Format" }
        if a.environmentImage != b.environmentImage { return "Studio Light" }
        if a.screenChrome != b.screenChrome { return "Screen UI" }
        if a.scene != b.scene { return "Rendered Scene" }
        if a.style != b.style { return Self.styleStepName(a.style, b.style) }
        return "Background Change"
    }

    var undoTitle: String {
        guard canUndo else { return "Undo" }
        let current = snapshot
        let base = current != history[historyIndex] ? history[historyIndex] : history[max(0, historyIndex - 1)]
        let target = current != history[historyIndex] ? current : history[historyIndex]
        return "Undo " + stepName(from: base, to: target)
    }

    var redoTitle: String {
        canRedo ? "Redo " + stepName(from: history[historyIndex], to: history[historyIndex + 1]) : "Redo"
    }

    func undo() {
        checkpoint()
        guard historyIndex > 0 else { return }
        historyIndex -= 1
        revision += 1
        restore(history[historyIndex])
        documentChanged()
    }

    func redo() {
        checkpoint()
        guard canRedo else { return }
        historyIndex += 1
        revision += 1
        restore(history[historyIndex])
        documentChanged()
    }

    // MARK: Agents' steps


    enum AgentStepError: Error {
        /// The step Undo (or Redo) would take is the user's, which an agent leaves alone.
        case userEditedSince(String)
        case nothingToUndo
        case nothingToRedo
    }

    /// Makes what `change` does one undo step, named "<agent>: <name>". With `group`, it joins the
    /// agent's last step when that was made in the same group and nothing changed since (several
    /// calls, one step: "<agent>: <group>"). False when nothing changed. A change that fails is
    /// taken back whole.
    func agentStep(_ name: String, agent: String, group: String? = nil, _ change: () async throws -> Void) async throws -> Bool {
        checkpoint()
        let first = historyIndex
        var start = historyIndex
        var joined = false
        if let group, historyIndex > 0, let last = agentSteps.last, last.group == group,
           last.from == history[historyIndex - 1], last.to == history[historyIndex], snapshot == history[historyIndex] {
            start = historyIndex - 1
            joined = true
        }
        let before = snapshot
        do {
            try await change()
        } catch {
            // Back to how it was, with no step for the part that was done.
            if history.count > first + 1 { history.removeSubrange((first + 1)...) }
            historyIndex = first
            revision += 1
            if snapshot != history[first] { restore(history[first]) }
            throw error
        }
        guard snapshot != before, let made = endOneStep(from: start) else { return false }
        if joined {
            agentSteps.removeLast()
            autoSteps.removeAll { $0.to == before }
        }
        agentSteps.append((made.from, made.to, group))
        if agentSteps.count > 200 { agentSteps.removeFirst(agentSteps.count - 200) }
        autoSteps.append((made.from, made.to, "\(agent): \(joined ? group ?? name : name)"))
        return true
    }

    /// Ends the agents' current group: the next step is its own, even if it names the same group.
    /// (Each note is one step; an agent that reuses the last note's group must not join it.)
    func sealAgentGroup() {
        guard let last = agentSteps.last else { return }
        agentSteps[agentSteps.count - 1] = (last.from, last.to, nil)
    }

    /// Takes back the agents' last step. Refuses when the step Undo would take is the user's.
    /// What was undone, as the Undo item named it.
    func agentUndo() throws -> String {
        checkpoint()
        guard historyIndex > 0 else { throw AgentStepError.nothingToUndo }
        let from = history[historyIndex - 1], to = history[historyIndex]
        guard agentSteps.contains(where: { $0.from == from && $0.to == to }) else { throw AgentStepError.userEditedSince(String(undoTitle.dropFirst("Undo ".count))) }
        let title = undoTitle
        undo()
        return title
    }

    /// Where the project stands now, as an agent sees it at the end of a call (see `userSteps`).
    func agentMark() -> Snapshot {
        checkpoint()
        return history[historyIndex]
    }

    /// The steps someone other than an agent made since `mark`, by name ("Undo <step>" for ones
    /// undone); nil when the history no longer reaches back to it.
    func userSteps(since mark: Snapshot) -> [String]? {
        checkpoint()
        guard history.indices.contains(historyIndex) else { return nil }
        if mark == history[historyIndex] { return [] }
        guard let i = history.lastIndex(of: mark) else { return nil }
        func agents(_ k: Int) -> Bool { agentSteps.contains { $0.from == history[k - 1] && $0.to == history[k] } }
        if i < historyIndex {
            return (i + 1...historyIndex).filter { !agents($0) }.map { stepName(from: history[$0 - 1], to: history[$0]) }
        }
        return (historyIndex + 1...i).reversed().map { "Undo " + stepName(from: history[$0 - 1], to: history[$0]) }
    }

    /// Makes again the agents' step last undone. Refuses when the step Redo would make is the user's.
    func agentRedo() throws -> String {
        checkpoint()
        guard canRedo else { throw AgentStepError.nothingToRedo }
        let from = history[historyIndex], to = history[historyIndex + 1]
        guard agentSteps.contains(where: { $0.from == from && $0.to == to }) else { throw AgentStepError.userEditedSince(String(redoTitle.dropFirst("Redo ".count))) }
        let title = redoTitle
        redo()
        return title
    }

    func restore(_ s: Snapshot) {
        restoring = true
        restoreCount += 1
        let this = restoreCount
        motion = s.motion
        customSize = s.customSize
        aspect = s.aspect
        backgroundMode = s.backgroundMode
        color1 = s.color1
        color2 = s.color2
        backgroundImage = s.backgroundImage
        backgroundVideo = s.backgroundVideo
        environmentImage = s.environmentImage
        screenChrome = s.screenChrome
        scene = s.scene
        style = s.style
        // Undone, the last template has nothing on the device to take off again.
        if let last = lastTemplate, (style.hand, style.handPointer) != (last.after.hand, last.after.handPointer) || style.clay != last.after.clay {
            (lastTemplate, undoneTemplate) = (nil, last)
        } else if lastTemplate == nil, let undone = undoneTemplate, style == undone.after {
            lastTemplate = undone
        }
        audio = s.audio
        titles = s.titles
        callouts = s.callouts
        cards = s.cards
        shots = s.shots
        crop = s.crop
        censors = s.censors
        hands = s.hands
        typing = s.typing
        touches = s.touches
        extraTracks = s.extraTracks
        primaryPlacement = s.primaryPlacement
        primaryVisibleEnd = s.primaryVisibleEnd
        rotationMarkers = s.rotationMarkers
        foldMarkers = s.foldMarkers
        outerVideo = s.outerVideo
        outerVideoOffset = s.outerVideoOffset
        captions = s.captions
        offLanes = s.offLanes
        let clipsChanged = !s.clips.isEmpty && s.clips != footage?.clips
        let stillChanged = s.stillDuration != nil && abs((s.stillDuration ?? 0) - preview.stillDuration) > 0.01
        if let d = s.stillDuration { preview.stillDuration = d }
        if clipsChanged {
            footage = Footage(s.clips)
            sourceDuration = Footage(s.clips).duration
            pauses = nil
        } else if stillChanged, let d = s.stillDuration, let url = footage?.clips.first?.url {
            footage = .single(url, duration: d)
            sourceDuration = d
        }
        // The titles, moves and sounds above are already where they were with these edits, so
        // the edits are shown as they are (not applied, which would move all of those again).
        let reloading = s.edits != edits || clipsChanged || stillChanged ? reload(edits: s.edits ?? EditList(duration: sourceDuration)) : nil
        let finish = {
            guard this == self.restoreCount else { return }
            if self.trim != s.trim { self.preview.setTrim(start: s.trim.start, end: s.trim.end ?? self.preview.duration) }
            self.checkpointTask?.cancel()
            self.restoring = false
        }
        // The trim goes back once the video it is measured along is back: rebuilding the
        // video carries the trim of the moment over to it.
        if let reloading { Task { await reloading.value; finish() } } else { finish() }
    }

    /// A saved project, by its name (`.demoanimator` is what they were called before).
    nonisolated static func isProject(_ url: URL) -> Bool { ["orbito", "demoanimator"].contains(url.pathExtension.lowercased()) }

    /// Opens a recording, a screenshot or a project. A recording or screenshot fills this window
    /// when it's empty; anything else opens in a window of its own (or brings forward the one
    /// it's already open in), so nothing here is replaced. The screenshot harness has one window
    /// and loads everything into it.
    func open(_ url: URL) {
        if Self.harness {
            if Self.isProject(url) { openProject(url) } else { loadMedia(url) }
        } else if input == nil, !Self.isProject(url) {
            loadMedia(url)
        } else {
            ProjectDocumentController.current.openFile(url)
        }
    }

    /// Makes a recording or screenshot this window's project, starting it afresh.
    func loadMedia(_ url: URL) {
        // A file that has gone (an old entry in Open Recent, a recording since moved) opens
        // nothing: what's in the window stays as it is.
        guard FileManager.default.fileExists(atPath: url.path) else {
            forgetRecent(url)
            couldntOpen(url, because: "The file isn't there any more. It may have been moved, renamed or deleted.")
            return
        }
        documentLog.info("load media \(url.lastPathComponent, privacy: .public)")
        // Scans of the recording being replaced stop here.
        cancelActivity()
        (lastTemplate, undoneTemplate) = (nil, nil)
        hasRecoveredChanges = false
        projectURL = nil
        savedSnapshot = nil
        mode = .style // a new recording starts by picking its look
        dismissedSuggestions = []
        directsAfterScan = directsOnOpen ?? (UserDefaults.standard.object(forKey: Self.firstPassSetting) as? Bool ?? true)
        dismissDirectedSummary()
        firstPassStep = nil
        autoSteps = []
        footage = .single(url)
        exportURL = nil
        if !isExporting { exportState = .idle }
        videoSummary = ""
        touches = TouchSet()
        activities = []
        sections = []
        pauses = nil
        edits = nil
        censors = []
        hands = []
        typing = []
        // What was made for the last recording doesn't follow to this one: its titles, camera
        // and device moves, sounds, cards and crop. (The look, motion and format carry over.)
        titles = []
        callouts = []
        captions = CaptionTrack()
        captionStatus = ""
        shots = []
        audio = AudioSettings()
        cards = CardSettings()
        crop = CropSettings()
        extraTracks = []
        primaryPlacement = PrimaryPlacement()
        primaryVisibleEnd = nil
        rotationMarkers = []
        foldMarkers = []
        outerVideo = nil
        outerVideoOffset = 0
        activeLayout = nil
        offLanes = []
        lockedLanes = []
        lockedDeviceTracks = []
        clearSelections()
        tapStatus = ""
        privacyStatus = ""
        addingTaps = false
        preview.stillDuration = MediaInput.defaultStillDuration
        Task {
            // A file that can't be read (not a video or picture, or damaged) leaves the empty
            // window with the reason, not an editor around nothing.
            guard await preview.load(url) else {
                guard input == url else { return }
                footage = nil
                resetHistory()
                couldntOpen(url, because: "It isn't a video or picture Bezelcut can read, or the file is damaged. Try a MOV or MP4 screen recording, or a PNG, JPEG or HEIC screenshot.")
                return
            }
            guard input == url else { return }
            noteRecent(url)
            sourceDuration = preview.primaryDuration
            footage = .single(url, duration: preview.primaryDuration)
            // A new recording starts on the phone it was made on (before history, so it's the
            // starting point, not a step to undo). The Model picker changes it from there.
            style.deviceSize = .matching(pixels: preview.videoSize)
            if DeviceSize.isDuoOuter(pixels: preview.videoSize) {
                style.duoPose = .closed
                style.duoFoldDeg = 0
            } else if DeviceSize.isDuoInner(pixels: preview.videoSize) {
                style.duoPose = .open
                style.duoFoldDeg = 180
            }
            if let pairedOuter = Self.recordedDuoOuter.removeValue(forKey: url) {
                style.deviceSize = .duo
                outerVideo = pairedOuter
            }
            if var recordedFolds = Self.recordedDuoFolds.removeValue(forKey: url), !recordedFolds.isEmpty {
                style.deviceSize = .duo
                // A fold at the very start is the pose the take began in (closed, then unfolded).
                if let first = recordedFolds.first, first.at <= 0 {
                    style.duoPose = first.pose
                    style.duoFoldDeg = first.foldDeg
                    recordedFolds.removeFirst()
                }
                foldMarkers = recordedFolds
            }
            // A whole computer screen (a Mac app full screen, a website) plays on a laptop; a
            // window (one recorded in Bezelcut, or one at a size no display has) floats as itself,
            // which reads larger and truer than a window shown as a laptop's whole screen; a
            // phone or tablet plays on its device.
            let size = preview.videoSize
            let window = Self.recordedWindows.contains(url)
                || (DeviceSize.isComputerScreen(pixels: size) && !DeviceSize.isWholeScreen(pixels: size))
            if DeviceSize.isComputerScreen(pixels: size) { style.deviceSize = DeviceSize.laptop(pixels: size) }
            style.screenOnly = window
            pickBezel()
            // The look taken from the window in front was made for another kind of recording (a
            // phone's, and this a website): its shape and where the device stood don't suit this
            // one (a 16:9 page opened in 9:16), so those start afresh; the look stays.
            if let was = lookFromComputer, was != DeviceSize.isComputerScreen(pixels: size) {
                aspect = .landscape
                Placement.center.apply(to: &style, resting: Self.restingScale(for: .landscape))
                style.deviceScale = Self.restingScale(for: .landscape)
            }
            lookFromComputer = nil
            documentLog.info("device for \(Int(self.preview.videoSize.width))×\(Int(self.preview.videoSize.height)): \(self.style.screenOnly ? "screen only" : "device", privacy: .public)")
            resetHistory()
            if !preview.isStill { detectTaps() }
            findRecordedIsland()
            updateSummary()
            refreshThumbnails()
            document?.projectLoaded()
        }
    }

    /// The Flat look shows the recording in an installed device picture (Settings › Device
    /// Frames) of its kind, held its way round, keeping the device and colour picked before where
    /// they fit. With none of its kind it's the drawn flat device. A model file is left alone.
    func pickBezel() {
        guard style.flat, !style.screenOnly, input != nil else { return }
        let current = Bezels.bezelID(deviceModel: style.deviceModel).flatMap { Bezels.bezel(id: $0) }
        guard current != nil || style.deviceModel.isEmpty else { return }
        let picked = Bezels.pick(forScreen: preview.videoSize, among: Bezels.devices(), current: current,
                                 size: style.deviceSize, color: style.deviceSize.fitting(style.deviceColor).title)
        let id = picked.map(Bezels.modelID) ?? ""
        if style.deviceModel != id { style.deviceModel = id }
    }

    /// The island the recording shows of its own (an earlier iPhone's is wider than the one drawn
    /// round it), for the phone's island to cover: looked for in three frames, kept when two agree.
    /// Whatever the look came with (another recording's) is replaced, also by none.
    func findRecordedIsland() {
        guard let footage else { return }
        let size = preview.videoSize, length = preview.duration
        let phone = size.height > 0 && (0.43...0.49).contains(size.width / size.height)
        Task {
            var found: (width: Float, height: Float, y: Float)?
            if phone {
                let frames = await preview.videoFrames(at: [0.1, 0.5, 0.9].map { $0 * length }, maxSize: 800)
                let seen = frames.compactMap { $0.flatMap(RecordedIsland.find) }.sorted { $0.width < $1.width }
                if seen.count >= 2 { found = seen[seen.count / 2] }
            }
            guard sameFootage(footage) else { return }
            let island = found ?? (0, 0, 0)
            if style.islandWidth != island.width || style.islandHeight != island.height || style.islandY != island.y {
                (style.islandWidth, style.islandHeight, style.islandY) = island
            }
        }
    }

    /// A new window starts with the look, motion and format of `other` (the window that was in
    /// front), as a second recording opened in one window always did. `lookFromComputer`: what
    /// `other` played (a computer's screen or a phone's), until this window's recording loads.
    func takeLook(from other: AppModel) {
        lookFromComputer = other.input == nil ? nil : DeviceSize.isComputerScreen(pixels: other.preview.videoSize)
        motion = other.motion
        customSize = other.customSize
        aspect = other.aspect
        backgroundMode = other.backgroundMode
        color1 = other.color1
        color2 = other.color2
        backgroundImage = other.backgroundImage
        backgroundVideo = other.backgroundVideo
        style = other.style
        environmentImage = other.environmentImage
        screenChrome = other.screenChrome
        scene = other.scene
    }

}
