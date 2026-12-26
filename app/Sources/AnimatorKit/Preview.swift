import AVFoundation
import AnimatorBindings
import AppKit
import CoreImage
import os
import QuartzCore
import SwiftUI

private let previewLog = Logger(subsystem: "com.sambulosenda.orbito", category: "preview")

/// Live preview: AVPlayer supplies frames, the Rust core renders them with the same
/// `renderFrame(t:)` the exporter uses, and the result (an IOSurface) is shown in a CALayer.
@MainActor
@Observable
public final class PreviewController {
    public private(set) var duration: Double = 0
    public private(set) var isPlaying = false
    /// Current preview time in seconds. Updated every frame while playing.
    public var time: Double = 0
    /// Trim in and out points (seconds of the input). Playback loops between them.
    public private(set) var trimStart: Double = 0
    public private(set) var trimEnd: Double = 0
    /// Smoothed render time. Not observed: it changes every frame and nothing on screen reads it.
    @ObservationIgnored public private(set) var renderMs: Double = 0
    public private(set) var error: String?
    /// Gradient colours picked from the video (shown as swatches; used by the auto background).
    public private(set) var palette: [Rgb] = []
    /// A frame from the video, right way up, for preset thumbnails.
    public private(set) var poster: CGImage?
    /// Display size of the input video.
    public private(set) var videoSize: CGSize = .zero
    @ObservationIgnored public private(set) var framesRendered = 0
    @ObservationIgnored private var lastOutput: CVPixelBuffer?

    public private(set) var width: Int
    public private(set) var height: Int
    /// The long edge the preview is drawn at now, and the one that suits the stage (see `settleSize`).
    @ObservationIgnored private var longEdge = 1280
    @ObservationIgnored private var stageEdge = 1280
    @ObservationIgnored private var sharpen: Task<Void, Never>?
    @ObservationIgnored private var aspect = OutputAspect.landscape
    @ObservationIgnored private var customSize = CustomExportSize()
    let layer = CALayer()

    private var player: AVPlayer?
    private var videoOutput: AVPlayerItemVideoOutput?
    private var media: MediaInput?
    /// `media` before the crop's turn.
    private var unturned: MediaInput?
    /// For stills there is no player: playback runs on this clock.
    @ObservationIgnored private var stillClockStart: CFTimeInterval?
    @ObservationIgnored private var stillClockOrigin: Double = 0
    private var renderer: FrameRenderer?
    private var motion: MotionPreset = .tiltSlide
    private var style: Style = defaultStyle
    private var touches = TouchSet()
    private var loadedFootage: Footage?
    private var audio = AudioSettings()
    private var titles: [Title] = []
    private var callouts: [Callout] = []
    private var captions = CaptionTrack()
    private var shots: [CameraShot] = []
    /// The edit being shown (for its transitions at cuts).
    private var edits: EditList?
    private var crop = CropSettings()
    private var censors: [CensorRegion] = []
    private var screenChrome = ScreenChrome()
    private var handSpans: [HandSpan] = []
    private var typing: [TypedKey] = []
    private var cards = CardSettings()
    private var musicPlayer: AVPlayer?
    private var musicRebuild: Task<Void, Never>?
    /// The loaded video has a sound track.
    public private(set) var hasRecordingAudio = false
    /// Peak levels of the loaded recording's audio (40 per edited second), for the video bar's waveform.
    public private(set) var recordingAudioPeaks: [Float] = []
    /// True once `recordingAudioPeaks` contains audible sound (suppresses flat silent tracks).
    public private(set) var hasAudibleRecordingAudio = false
    @ObservationIgnored private var waveformTask: Task<Void, Never>?
    private var backgroundChoice: BackgroundChoice = .auto
    /// Frames of a video background, looped from the trim start (as exported).
    @ObservationIgnored private var backgroundVideo: LoopingFrameSource?
    private var background: ResolvedBackground?
    private var outputPool: CVPixelBufferPool?
    @ObservationIgnored private var lastInput: CVPixelBuffer?
    private var endObserver: NSObjectProtocol?

    // MARK: Multi-device & mid-clip rotation
    /// Duration of the primary recording/still alone (before extra device tracks extend the timeline).
    public private(set) var primaryDuration: Double = 0
    /// "Phone" or "Tablet" for each loaded extra device track.
    public private(set) var extraDeviceNames: [UUID: String] = [:]
    /// Media lengths of loaded extra device tracks.
    public private(set) var extraMediaDurations: [UUID: Double] = [:]
    /// Each extra device's recording's width over its height, once loaded.
    public var extraMediaAspects: [UUID: Float] { extraStates.mapValues(\.media.displayAspect) }
    /// World-space offset & scale of the primary device in multi-device scenes.
    private var primaryPlacement = PrimaryPlacement()
    /// Mid-clip rotation markers on the primary device.
    private var primaryRotations: [DeviceRotation] = []
    /// Timeline fold keyframes on a foldable iPhone Duo primary device.
    private var primaryFolds: [DeviceFold] = []
    /// Optional paired outer cover screen video/image for a foldable iPhone Duo.
    @ObservationIgnored private var outerScreen: OuterScreenSource?
    private var outerVideoOffset: Double = 0
    /// Optional time after which the primary device is hidden (for sequential device handoffs).
    private var primaryVisibleEnd: Double?
    /// Active extra device tracks in layer order.
    private var extraTracks: [DeviceTrack] = []
    /// Live decoded media & playback state for each extra device track, keyed by track id.
    @ObservationIgnored private var extraStates: [UUID: ExtraTrackState] = [:]
    /// Monotonic clock used when playback extends past the primary clip's duration.
    @ObservationIgnored private var sceneClockStart: CFTimeInterval?
    @ObservationIgnored private var sceneClockOrigin: Double = 0

    @MainActor
    private final class ExtraTrackState {
        let url: URL
        /// The edit the media was loaded with: a different one reloads it.
        var edits: EditList?
        let media: MediaInput
        var player: AVPlayer?
        var videoOutput: AVPlayerItemVideoOutput?
        var frameFetcher: PausedFrameFetcher?
        var lastInput: CVPixelBuffer?

        init(url: URL, media: MediaInput) {
            self.url = url
            self.media = media
            switch media.kind {
            case .still(let image):
                self.lastInput = makeIOSurfaceBuffer(from: image)
            case .video(let asset, _):
                let item = AVPlayerItem(asset: asset)
                let output = AVPlayerItemVideoOutput(pixelBufferAttributes: ioSurfaceBGRAAttributes)
                item.add(output)
                self.videoOutput = output
                let p = AVPlayer(playerItem: item)
                p.isMuted = true
                self.player = p
                self.lastInput = makeIOSurfaceBuffer(from: media.poster)
            }
        }
    }

    public init(width: Int = 1280, height: Int = 720) {
        self.width = width
        self.height = height
        layer.contentsGravity = .resizeAspect
        layer.backgroundColor = NSColor.black.cgColor
        makePool()
    }

    private func makePool() {
        var pool: CVPixelBufferPool?
        var attrs = ioSurfaceBGRAAttributes
        attrs[kCVPixelBufferWidthKey as String] = width
        attrs[kCVPixelBufferHeightKey as String] = height
        CVPixelBufferPoolCreate(nil, [kCVPixelBufferPoolMinimumBufferCountKey as String: 3] as CFDictionary,
                                attrs as CFDictionary, &pool)
        outputPool = pool
    }

    /// Resizes the preview to the export aspect, with a long edge of at most `longEdge` px.
    public func setAspect(_ aspect: OutputAspect, customSize: CustomExportSize? = nil) {
        self.aspect = aspect
        if let customSize { self.customSize = customSize.clamped }
        resize()
    }

    /// The stage's long edge on screen, in device pixels. A paused preview is drawn at the smallest
    /// of 1280, 1920 and 2560 px that covers it: a 1280 px picture stretched over a larger stage
    /// broke a device's thin rim into dashes.
    func setStagePixels(_ pixels: CGFloat) {
        // A stage up to 15% over a step keeps it: stretched that little, nothing shows.
        let edge = [1280, 1920, 2560].first { CGFloat($0) * 1.15 >= pixels } ?? 2560
        guard edge != stageEdge else { return }
        stageEdge = edge
        settleSize()
    }

    /// Playing, the preview is drawn at 1280 px, which holds 60 fps; larger costs frames (1920 px
    /// fell to the 40s in a fold, 2560 px to 30). Paused, it sharpens to the stage's size, once
    /// the pause has lasted: a renderer is remade for each size, too much for a pause that a
    /// seek or the next play follows at once.
    private func settleSize() {
        sharpen?.cancel()
        sharpen = nil
        if isPlaying {
            setLongEdge(1280)
        } else if stageEdge != longEdge {
            sharpen = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled, let self, !self.isPlaying else { return }
                self.setLongEdge(self.stageEdge)
            }
        }
    }

    private func setLongEdge(_ edge: Int) {
        guard edge != longEdge else { return }
        longEdge = edge
        resize()
    }

    private func resize() {
        let full = aspect.size(.hd1080, custom: customSize)
        // (Up to 1280 px an aspect smaller than that is drawn at its own size, as before.)
        let scale = min(1.0, 1280.0 / Double(max(full.width, full.height))) * Double(longEdge) / 1280
        let w = Int((Double(full.width) * scale / 2).rounded()) * 2
        let h = Int((Double(full.height) * scale / 2).rounded()) * 2
        guard w != width || h != height else { return }
        width = w
        height = h
        makePool()
        try? makeRenderer()
        renderCurrent()
    }

    // MARK: Cards on the timeline
    //
    // `time` is on the scene's timeline: 0 is the start of the (edited) recording. The intro card
    // plays before it, at times below 0 (from -introLead), and the outro after the scene's end
    // (to duration + outroTail). Playback runs intro, then the trimmed video, then outro. The
    // renderer works in output seconds, where the video starts `introLead` in.

    /// Where the cards put the video in the output.
    public var cardTiming: CardTiming { cards.timing(content: max(0.1, trimEnd - trimStart)) }
    /// Seconds of intro before the video starts (0 without an intro card).
    public var introLead: Double { cardTiming.lead }
    /// Seconds of outro after the video ends (0 without an outro card).
    public var outroTail: Double { cardTiming.tail }
    /// The whole output: intro, trimmed video and outro.
    public var outputLength: Double { cardTiming.total }
    /// The timeline's ends, cards included.
    public var timelineStart: Double { -introLead }
    public var timelineEnd: Double { duration + outroTail }
    /// Where playback starts and loops.
    public var playStart: Double { introLead > 0 ? -introLead : trimStart }
    public var playEnd: Double { outroTail > 0 ? duration + outroTail : trimEnd }
    /// A timeline time as shown on the ruler, which starts at 0 with the intro.
    public func displayTime(_ t: Double) -> Double { t + introLead }
    public var displayLength: Double { duration + introLead + outroTail }

    /// Which card the playhead is in, if any.
    public func card(at t: Double) -> CardKind? {
        if introLead > 0 && t < 0 { return .intro }
        if outroTail > 0 && t > duration { return .outro }
        return nil
    }

    /// Output seconds shown at timeline time `t`. Outside the trim, the video's nearest end.
    public func outputTime(at t: Double) -> Double {
        let lead = introLead, length = max(0.1, trimEnd - trimStart)
        if lead > 0 && t < 0 { return max(0, t + lead) }
        if outroTail > 0 && t > duration { return lead + length + min(t - duration, outroTail) }
        return lead + min(max(t - trimStart, 0), outroTail > 0 ? length : .infinity)
    }

    /// Timeline time of output second `t`.
    public func timelineTime(atOutput t: Double) -> Double {
        let lead = introLead, length = max(0.1, trimEnd - trimStart)
        if lead > 0 && t < lead { return t - lead }
        if outroTail > 0 && t > lead + length { return duration + t - lead - length }
        return trimStart + t - lead
    }

    /// The timeline time where a card stands complete (see `CardTiming.holdTime`).
    public func holdTime(_ kind: CardKind) -> Double { timelineTime(atOutput: cardTiming.holdTime(kind)) }

    /// Recording time whose frame shows at timeline time `t`: the trim's ends in the cards.
    private func videoTime(at t: Double) -> Double {
        let v = card(at: t) == .intro ? trimStart : card(at: t) == .outro ? trimEnd : t
        return max(0, min(v, primaryDuration))
    }

    /// The scene time where output time 0 falls: a scene time minus this is its output time.
    private var origin: Double { trimStart - introLead }

    /// Whether the loaded input is a still screenshot (animated by the presets).
    public var isStill: Bool { media?.isStill ?? false }
    /// The recording's shape as shown (width / height), before a crop; a phone's before one loads.
    public var displayAspect: Float { media?.displayAspect ?? 0.46 }
    /// The loaded (and edited) video asset, for on-device speech transcription.
    public var loadedVideoAsset: AVAsset? {
        if case .video(let asset, _)? = media?.kind { return asset }
        return nil
    }
    /// "Phone" or "Tablet", from the input's aspect ratio.
    public var deviceName: String { media?.deviceName ?? "Phone" }
    /// The iPad Pro a tablet-shaped recording plays on ("iPad Pro 11\"" or "iPad Pro 13\"").
    public var tabletName: String { media?.tabletName ?? "iPad Pro" }
    /// The same, for an extra device track.
    public func extraTabletName(_ id: UUID) -> String { extraStates[id]?.media.tabletName ?? "iPad Pro" }

    /// Loads a recording (as edited, when `edits` is given). Keeps the playhead when reloading
    /// the same file after an edit.
    /// How long a screenshot plays (seconds), used the next time one loads.
    public var stillDuration = MediaInput.defaultStillDuration

    @discardableResult
    public func load(_ url: URL, edits: EditList? = nil) async -> Bool {
        await load(Footage.single(url), edits: edits)
    }

    /// Turns a failure into the sentence shown over the canvas (the app supplies plain wording).
    public var describeError: (Error) -> String = { "\($0)" }

    /// Loads the project's clips, joined back to back (as edited, when `edits` is given).
    /// False when the clips themselves couldn't be read (`error` then says why, and what was
    /// loaded before stays).
    @discardableResult
    public func load(_ footage: Footage, edits: EditList? = nil) async -> Bool {
        // Same files from the same points = a reload after an edit: keep the playhead and the trim.
        // Durations are left out because a file is first loaded before its duration is known.
        let sameSource = loadedFootage.map { old in
            old.clips.map(\.url) == footage.clips.map(\.url) && old.clips.map(\.sourceIn) == footage.clips.map(\.sourceIn)
        } ?? false
        let resume = sameSource ? min(time, edits?.duration ?? time) : nil
        let oldTrim = (start: trimStart, end: trimEnd, duration: duration)
        pause()
        error = nil
        let began = CACurrentMediaTime()
        let media: MediaInput
        do {
            let loaded = try await MediaInput.load(footage, stillDuration: stillDuration, edits: edits)
            unturned = loaded
            media = loaded.turned(crop.turns)
            previewLog.info("load: \(footage.clips.count) clips joined in \(Int((CACurrentMediaTime() - began) * 1000)) ms")
        } catch {
            self.error = describeError(error)
            return false
        }
        do {
            loadedFootage = footage
            self.edits = edits
            self.media = media
            let (top, bottom) = paletteColors(media.poster)
            do {
                self.background = try BackgroundResolver.resolve(backgroundChoice, poster: media.poster)
            } catch {
                // A background picture that has gone: the clips still load, on the recording's
                // own colours, and the message over the canvas says what to put right.
                self.error = describeError(error)
                self.background = try BackgroundResolver.resolve(.gradient(top: top, bottom: bottom), poster: media.poster)
            }
            self.poster = media.poster
            self.palette = [top, bottom]
            self.videoSize = CGSize(width: media.poster.width, height: media.poster.height)
            if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
            waveformTask?.cancel()
            waveformTask = nil
            self.player = nil
            self.videoOutput = nil
            switch media.kind {
            case .still(let image):
                self.recordingAudioPeaks = []
                self.hasAudibleRecordingAudio = false
                self.lastInput = makeIOSurfaceBuffer(from: image)
            case .video(let asset, let track):
                let (size, transform, fps) = try await track.load(.naturalSize, .preferredTransform, .nominalFrameRate)
                self.frameRate = fps > 1 ? Double(fps) : 30
                let shown = size.applying(transform)
                self.videoSize = media.extraTurns % 2 == 1 ? CGSize(width: abs(shown.height), height: abs(shown.width))
                    : CGSize(width: abs(shown.width), height: abs(shown.height))
                if resume == nil {
                    self.recordingAudioPeaks = []
                    self.hasAudibleRecordingAudio = false
                }
                let item = AVPlayerItem(asset: asset)
                let output = AVPlayerItemVideoOutput(pixelBufferAttributes: ioSurfaceBGRAAttributes)
                item.add(output)
                endObserver = NotificationCenter.default.addObserver(
                    forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated { self?.primaryDidEnd() }
                }
                self.videoOutput = output
                self.player = AVPlayer(playerItem: item)
                self.lastInput = nil
            }
            if case .video(let asset, _) = media.kind {
                self.hasRecordingAudio = !((try? await asset.loadTracks(withMediaType: .audio)) ?? []).isEmpty
                if self.hasRecordingAudio {
                    waveformTask = Task { [weak self] in
                        let peaks = await AudioWaveform.peaks(asset)
                        guard !Task.isCancelled, let self else { return }
                        self.recordingAudioPeaks = peaks
                        self.hasAudibleRecordingAudio = peaks.contains { $0 > 0.005 }
                    }
                } else {
                    self.recordingAudioPeaks = []
                    self.hasAudibleRecordingAudio = false
                }
            } else {
                self.hasRecordingAudio = false
            }
            self.player?.volume = audio.recordingVolume
            self.primaryDuration = media.duration
            let extraEnd = extraTracks.filter { !$0.hidden }.map { $0.start + $0.duration }.max() ?? 0
            self.duration = max(media.duration, extraEnd)
            self.trimStart = 0
            self.trimEnd = self.duration
            if resume != nil {
                // An end trimmed to the very end stays at the (new) end.
                let start = min(oldTrim.start, self.duration)
                let end = oldTrim.end >= oldTrim.duration - 0.01 ? self.duration : min(oldTrim.end, self.duration)
                if end - start > 0.1 { trimStart = start; trimEnd = end }
            }
            self.time = 0
            try makeRenderer()
            previewLog.info("load: ready in \(Int((CACurrentMediaTime() - began) * 1000)) ms, \(Int(self.videoSize.width))×\(Int(self.videoSize.height))")
            scheduleMusicRebuild(delay: 0)
            if let resume {
                seek(to: resume)
            } else if reduceMotion {
                showSettled()
            } else {
                play()
            }
        } catch {
            // The clips are in; something around them isn't (a background picture that has
            // gone, say). The message shows over the canvas, where it can be put right.
            self.error = describeError(error)
        }
        return true
    }

    public func setBackground(_ choice: BackgroundChoice) async {
        backgroundChoice = choice
        var problem: String?
        if let url = choice.videoURL {
            backgroundVideo = try? await LoopingFrameSource.open(url)
            if backgroundVideo == nil { problem = "Couldn't read the background video \(url.lastPathComponent)" }
        } else {
            backgroundVideo = nil
        }
        guard let media else { if let problem { self.error = problem }; return }
        do {
            background = try BackgroundResolver.resolve(choice, poster: media.poster)
            try makeRenderer()
            renderCurrent()
            // A background that works takes away the message about one that didn't.
            self.error = problem
        } catch {
            self.error = describeError(error)
        }
    }

    public func setCrop(_ crop: CropSettings) {
        guard crop != self.crop else { return }
        let turned = crop.turns != self.crop.turns
        self.crop = crop
        if turned, let unturned, let old = media {
            // Footage recorded sideways, turned: the picture and everything about its shape.
            let new = unturned.turned(crop.turns)
            media = new
            poster = new.poster
            if (new.extraTurns + old.extraTurns) % 2 == 1 { videoSize = CGSize(width: videoSize.height, height: videoSize.width) }
        }
        try? makeRenderer()
        renderCurrent()
    }

    public func setHandSpans(_ spans: [HandSpan]) {
        handSpans = spans
        renderer?.setHandSpans(spans: spans)
        renderCurrent()
    }

    /// What the hands type on a laptop, on the edited timeline (see `Typing.keys`).
    public func setTyping(_ keys: [TypedKey]) {
        guard keys != typing else { return }
        typing = keys
        renderer?.setTyping(keys: keys)
        renderCurrent()
    }

    /// Under an outro, and past its own end, the recording stands on a frame.
    private func pushCensors() {
        renderer?.setCensors(regions: censors.held(to: min(trimEnd, primaryDuration) - DeviceTrack.lastFrame))
    }

    public func setCensors(_ regions: [CensorRegion]) {
        censors = regions
        pushCensors()
        renderCurrent()
    }

    /// Takes a changed edit whose footage is unchanged (transitions only): no reload.
    public func setEdits(_ edits: EditList?) {
        self.edits = edits
        pushTransitions()
        renderCurrent()
    }

    /// Whether the device stands on a desk (a see-through background has none).
    private var onDesk: Bool { style.stage != .none && backgroundChoice != .transparent }

    private func pushShots() {
        let lead = introLead
        func moves(_ device: Bool) -> [CameraMove] {
            shots.filter { device ? $0.movesMainDevice : !$0.isDevice }.map { var s = $0; s.start += lead; return s.move }
        }
        renderer?.setCameraMoves(moves: moves(false))
        renderer?.setDeviceMoves(moves: moves(true))
        // Other devices' own moves travel with their layers.
        if shots.contains(where: { $0.isDevice && $0.deviceTrack != nil }) || extraHadMoves {
            extraHadMoves = shots.contains { $0.isDevice && $0.deviceTrack != nil }
            pushExtraDevices()
        }
        // An outro over the app lowers the device under its words (on a desk, the camera rises).
        let onDesk = self.onDesk
        // Where the device stands under the card at the end (its own moves and the camera's on, the
        // camera settled there), for how far to drop it.
        let standing = renderer.flatMap { renderer in
            cards.productStanding(timing: cardTiming, tall: height > width * 6 / 5, deviceSide: style.deviceX, onDesk: onDesk) { trial in
                var trial = trial
                trial.start += lead
                if onDesk { renderer.setCameraMoves(moves: moves(false) + [trial.move]) } else { renderer.setDeviceMoves(moves: moves(true) + [trial.move]) }
                return CardSettings.bodyExtent(renderer.deviceOutlines(times: [cardTiming.total - 0.05], aspect: Float(width) / Float(height)))?.top
            }
        }
        let ending = cards.productEnding(timing: cardTiming, tall: height > width * 6 / 5, deviceSide: style.deviceX, onDesk: onDesk,
                                         device: standing, frame: CGSize(width: width, height: height)).map { s -> CameraMove in
            var s = s
            s.start += lead
            return s.move
        }
        let last = ending.map { [$0] } ?? []
        renderer?.setCameraMoves(moves: moves(false) + (onDesk ? last : []))
        renderer?.setDeviceMoves(moves: moves(true) + (onDesk ? [] : last))
    }

    private func pushTransitions() {
        var list = edits?.deviceTransitions(from: trimStart, to: trimEnd, lead: introLead) ?? []
        if var handoff = MultiDeviceLayout.handoffTransition(primaryVisibleEnd: primaryVisibleEnd,
                                                             trimStart: trimStart, trimEnd: trimEnd) {
            handoff.at += introLead
            list.append(handoff)
        }
        renderer?.setTransitions(transitions: list)
        let hidden = edits?.hiddenRanges(trimStart: trimStart, lead: introLead) ?? (starts: [], ends: [])
        renderer?.setPrimaryHidden(starts: hidden.starts, ends: hidden.ends)
    }

    public func setCameraShots(_ shots: [CameraShot]) {
        self.shots = shots
        pushShots()
        renderCurrent()
    }

    /// The callouts pointing at controls on the screen.
    public func setCallouts(_ callouts: [Callout]) {
        guard callouts != self.callouts else { return }
        self.callouts = callouts
        pushOverlays()
        renderCurrent()
    }

    public func setTitles(_ titles: [Title], cards: CardSettings) {
        let oldTiming = cardTiming
        let oldCards = self.cards
        self.titles = titles
        self.cards = cards
        // A card on the scene's background keeps the device out of the frame while it's up.
        if cards.onScene(.intro) != oldCards.onScene(.intro) || cards.onScene(.outro) != oldCards.onScene(.outro) {
            pushPrimaryVisibleEnd()
        }
        if cards.background != oldCards.background || cards.outro != oldCards.outro {
            pushShots()
            if !extraTracks.isEmpty { pushExtraDevices() }
        }
        if cardTiming != oldTiming {
            // The video moved in the output, or the output got longer or shorter: everything
            // timed from the video's start moves with it, and the playhead stays in range.
            renderer?.setStyle(style: rendered(style))
            pushTimed()
            scheduleMusicRebuild(delay: 0.25)
            // In a card that went away or got shorter: to the nearest end of what's left.
            let lost = time < 0 ? (card(at: time) == nil || time < timelineStart)
                : time > duration ? (card(at: time) == nil || time > timelineEnd) : false
            if lost {
                seek(to: time < 0 ? playStart : outroTail > 0 ? timelineEnd : trimEnd)
                return
            }
        } else {
            pushOverlays()
        }
        renderCurrent()
    }

    /// Everything on the renderer that is timed from the video's start.
    private func pushTimed() {
        pushTouches()
        pushShots()
        pushTransitions()
        pushRotations()
        pushFolds()
        pushOuterScreenInfo()
        pushPrimaryVisibleEnd()
        pushExtraDevices()
        pushOverlays()
    }

    public func setCaptions(_ track: CaptionTrack) {
        captions = track
        pushOverlays()
        renderCurrent()
    }

    private func pushOverlays() {
        guard let renderer else { return }
        let palette = background.map { ($0.top, $0.bottom) }
        let frame = CGSize(width: width, height: height)
        let timing = cardTiming
        var layers = TitleRenderer.titleLayers(titles, frame: frame, lead: timing.lead)
        layers += captionLayers(frame: frame, palette: palette).placed(in: timing)
        let screen = crop.rect.map { CGFloat($0) }
        layers += CalloutRenderer.layers(callouts, frame: frame, lead: timing.lead,
                                         screen: CGRect(x: screen[0], y: screen[1], width: screen[2], height: screen[3]),
                                         screenAspect: CGFloat(media?.displayAspect ?? 0.46) * screen[2] / screen[3],
                                         firstIndex: layers.count)
        renderer.setHighlights(highlights: CalloutRenderer.highlights(callouts, lead: timing.lead,
                                                                      screen: CGRect(x: screen[0], y: screen[1], width: screen[2], height: screen[3]),
                                                                      screenAspect: CGFloat(media?.displayAspect ?? 0.46) * screen[2] / screen[3]))
        // Last, so they cover the titles and captions under them.
        layers += TitleRenderer.cardLayers(cards, frame: frame, timing: timing, palette: palette, deviceSide: style.deviceX,
                                            desk: onDesk ? style.stage : .none)
        renderer.setOverlays(layers: layers)
    }

    /// Caption pictures by cue, timed from the start of the video. Drawing them is slow (with
    /// highlighted words, one picture per word), and this runs on every title drag, trim change
    /// and keystroke, so only a cue that changed is drawn again; the rest are re-timed to the trim.
    /// (The palette isn't part of the key: captions are drawn in their style's own colours.)
    @ObservationIgnored private var captionCache: (style: CaptionStyle, size: CGSize,
                                                   cues: [UUID: (cue: CaptionCue, layers: [OverlayLayer])])?

    private func captionLayers(frame: CGSize, palette: (Rgb, Rgb)?) -> [OverlayLayer] {
        guard captions.enabled, !captions.isEmpty else { return [] }
        if captionCache?.style != captions.style || captionCache?.size != frame {
            captionCache = (captions.style, frame, [:])
        }
        var kept: [UUID: (cue: CaptionCue, layers: [OverlayLayer])] = [:]
        var out: [OverlayLayer] = []
        for cue in captions.cues {
            let layers: [OverlayLayer]
            if let hit = captionCache?.cues[cue.id], hit.cue == cue {
                layers = hit.layers
            } else {
                let one = CaptionTrack(enabled: true, cues: [cue], style: captions.style)
                layers = CaptionRenderer.layers(track: one, frame: frame, trimStart: 0, palette: palette)
            }
            kept[cue.id] = (cue, layers)
            out += CaptionRenderer.retimed(layers, trimStart: trimStart)
        }
        captionCache?.cues = kept
        return out
    }

    public func setAudio(_ settings: AudioSettings) {
        let musicChanged = settings != audio
        audio = settings
        player?.volume = settings.recordingVolume
        if musicChanged { scheduleMusicRebuild(delay: 0.25) }
    }

    /// Rebuilds the preview's music (the same mix as the export, minus the recording, which the
    /// main player already plays). Debounced, since trim and sliders change it continuously.
    private func scheduleMusicRebuild(delay: Double) {
        musicRebuild?.cancel()
        musicRebuild = Task {
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard !Task.isCancelled else { return }
            musicPlayer?.pause()
            musicPlayer = nil
            guard !audio.allClips.isEmpty, let media else { return }
            var recording: AVAsset?
            if case .video(let asset, _) = media.kind { recording = asset }
            let timing = cardTiming
            guard let mix = try? await AudioMixBuilder.build(recording: recording, start: trimStart,
                                                             seconds: max(0.1, trimEnd - trimStart),
                                                             settings: audio, includeRecording: false,
                                                             lead: timing.lead, tail: timing.tail),
                  !Task.isCancelled else { return }
            let item = AVPlayerItem(asset: mix.composition)
            item.audioMix = mix.mix
            musicPlayer = AVPlayer(playerItem: item)
            syncMusic()
        }
    }

    /// Debug: whether the preview's music player is running.
    public var isMusicPlaying: Bool { (musicPlayer?.rate ?? 0) > 0 }

    private func syncMusic() {
        guard let musicPlayer else { return }
        musicPlayer.seek(to: CMTime(seconds: outputTime(at: time), preferredTimescale: 600),
                         toleranceBefore: .zero, toleranceAfter: .zero)
        if isPlaying { musicPlayer.play() } else { musicPlayer.pause() }
    }

    public func setTouches(_ set: TouchSet) {
        touches = set
        pushTouches()
        renderCurrent()
    }

    private func pushTouches() {
        renderer?.setTouches(tracks: touches.tracks, offset: origin, indicatorRadius: touches.indicatorRadius)
        renderer?.setPointer(path: touches.pointer?.path, height: touches.pointer?.drawnHeight ?? 0)
        renderer?.setScroll(track: touches.pointer?.scroll)
    }

    /// The point on the device screen under a point of the preview (x, y in 0..1), as normalized
    /// video coordinates, at the current time.
    public func screenPoint(x: Double, y: Double) -> (x: Float, y: Float)? {
        guard let p = renderer?.screenPoint(t: outputTime(at: time), x: Float(x), y: Float(y)), p.count == 2 else { return nil }
        return (p[0], p[1])
    }

    /// Where a point of the device screen (normalized video coordinates) appears in the preview
    /// (0..1), at the current time.
    /// Where a point of the device's screen (0...1) lands in the frame (0...1) at `t` output
    /// seconds from the trim start, whatever the playhead shows.
    public func framePoint(at t: Double, x: Float, y: Float) -> CGPoint? {
        guard let p = renderer?.framePoint(t: max(0, t + introLead), x: x, y: y), p.count == 2 else { return nil }
        return CGPoint(x: CGFloat(p[0]), y: CGFloat(p[1]))
    }

    /// The point on the device's screen (normalized video coordinates) under frame position
    /// (x, y) (0...1) at `t` output seconds from the trim start, whatever the playhead shows;
    /// nil where the screen isn't.
    public func screenPoint(at t: Double, x: Float, y: Float) -> (x: Float, y: Float)? {
        guard let p = renderer?.screenPoint(t: max(0, t + introLead), x: x, y: y), p.count == 2 else { return nil }
        return (p[0], p[1])
    }

    /// Small pictures of what's on the device's screen at edited-timeline times `times` (the
    /// recording as edited; a screenshot's picture for every time). nil where one couldn't be made.
    public func videoFrames(at times: [Double], maxSize: CGFloat = 240) async -> [CGImage?] {
        switch media?.kind {
        case .still(let image)?:
            let turned = CropSettings.turn(image, by: media?.extraTurns ?? 0)
            return times.map { _ in turned }
        case .video(let asset, _)?:
            let gen = AVAssetImageGenerator(asset: asset)
            gen.appliesPreferredTrackTransform = true
            gen.maximumSize = CGSize(width: maxSize, height: maxSize)
            gen.requestedTimeToleranceBefore = CMTime(seconds: 0.05, preferredTimescale: 600)
            gen.requestedTimeToleranceAfter = CMTime(seconds: 0.05, preferredTimescale: 600)
            let end = max(0, duration - 0.05)
            func key(_ t: CMTime) -> Int { Int((t.seconds * 1000).rounded()) }
            let requests = times.map { CMTime(seconds: min(max(0, $0), end), preferredTimescale: 600) }
            var byTime: [Int: CGImage] = [:]
            for await result in gen.images(for: requests) {
                if let img = try? result.image { byTime[key(result.requestedTime)] = img }
            }
            let turns = media?.extraTurns ?? 0
            return requests.map { byTime[key($0)].map { CropSettings.turn($0, by: turns) } }
        case nil:
            return times.map { _ in nil }
        }
    }

    /// The lens blur Focus that makes what is at frame position (x, y) (0...1) sharp at the
    /// playhead: the nearest device there. Nil where no device is.
    public func focusAt(x: Float, y: Float) -> Float? {
        renderer?.focusAt(t: outputTime(at: time), x: x, y: y)
    }

    public func framePoint(x: Float, y: Float) -> CGPoint? {
        guard let p = renderer?.framePoint(t: outputTime(at: time), x: x, y: y), p.count == 2 else { return nil }
        return CGPoint(x: CGFloat(p[0]), y: CGFloat(p[1]))
    }

    /// Where the device sits at each of `times` (output seconds from the trim start) in a frame of
    /// `aspect`, whichever shape the preview shows: its screen's corners and its body's. Times
    /// it isn't shown at are left out.
    public func deviceSamples(at times: [Double], aspect: OutputAspect) -> [DeviceSample] {
        guard let renderer, !times.isEmpty else { return [] }
        let size = aspect.size(.hd1080)
        let n = renderer.deviceOutlines(times: times.map { max(0, $0 + introLead) }, aspect: Float(size.width) / Float(size.height))
        guard n.count == times.count * 16 else { return [] }
        var out: [DeviceSample] = []
        for (i, t) in times.enumerated() {
            var p: [CGPoint] = []
            for k in 0..<8 {
                let x = CGFloat(n[i * 16 + k * 2]), y = CGFloat(n[i * 16 + k * 2 + 1])
                if x.isFinite && y.isFinite { p.append(CGPoint(x: x, y: y)) }
            }
            if p.count == 8 { out.append(DeviceSample(time: t, screen: Array(p[0..<4]), body: Array(p[4..<8]))) }
        }
        return out
    }

    /// Projects a point on extra device track `trackID`'s screen (0..1) into preview coords (0..1).
    public func extraFramePoint(trackID: UUID, x: Float, y: Float) -> CGPoint? {
        guard let idx = visibleExtraIndex(of: trackID),
              let p = renderer?.extraFramePoint(deviceIndex: UInt32(idx), t: outputTime(at: time), x: x, y: y),
              p.count == 2 else { return nil }
        return CGPoint(x: CGFloat(p[0]), y: CGFloat(p[1]))
    }

    /// Hit-tests preview position `(x, y)` (0..1) onto extra device track `trackID`'s screen.
    public func extraScreenPoint(trackID: UUID, x: Double, y: Double) -> (x: Float, y: Float)? {
        guard let idx = visibleExtraIndex(of: trackID),
              let p = renderer?.extraScreenPoint(deviceIndex: UInt32(idx), t: outputTime(at: time), x: Float(x), y: Float(y)),
              p.count == 2 else { return nil }
        return (p[0], p[1])
    }

    private func visibleExtraIndex(of id: UUID) -> Int? {
        extraTracks.filter { !$0.hidden && extraStates[$0.id] != nil }.firstIndex { $0.id == id }
    }

    public func setPrimaryPlacement(_ placement: PrimaryPlacement) {
        primaryPlacement = placement
        renderer?.setPrimaryPlacement(posX: placement.posX, posY: placement.posY, posZ: placement.posZ, scale: placement.scale)
        if cards.background == .product, cards.shows(.outro) { pushShots() }
        deskChanged?()
        renderCurrent()
    }

    public func setPrimaryRotations(_ markers: [DeviceRotation]) {
        primaryRotations = markers
        pushRotations()
        renderCurrent()
    }

    public func setPrimaryFolds(_ markers: [DeviceFold]) {
        primaryFolds = markers
        pushFolds()
        renderCurrent()
    }

    public func setOuterVideo(_ url: URL?, offset: Double = 0) {
        outerVideoOffset = offset
        guard let url else {
            outerScreen = nil
            renderCurrent()
            return
        }
        if outerScreen?.url == url {
            renderCurrent()
            return
        }
        Task {
            do {
                let src = try await OuterScreenSource.open(url)
                self.outerScreen = src
                self.pushOuterScreenInfo()
                self.renderCurrent()
            } catch {
                self.outerScreen = nil
                self.error = "Couldn't read outer screen \(url.lastPathComponent)"
            }
        }
    }

    public func setPrimaryVisibleEnd(_ end: Double?) {
        primaryVisibleEnd = end
        pushPrimaryVisibleEnd()
        pushTransitions() // the Sequence handoff slide sits at this time
        renderCurrent()
    }

    private func pushRotations() {
        renderer?.setRotationMarkers(markers: primaryRotations.map { $0.marker(trimStart: origin) })
    }

    private func pushFolds() {
        renderer?.setFoldMarkers(markers: primaryFolds.playing(on: style.deviceSize).map { $0.marker(trimStart: origin) })
    }

    private func pushOuterScreenInfo() {
        if let src = outerScreen {
            renderer?.setOuterScreenInfo(screenAspect: src.displayAspect, inputQuarterTurns: src.quarterTurns)
        }
    }

    private func pushPrimaryVisibleEnd() {
        let shown = CardTiming.deviceShown(cards: cards, timing: cardTiming, end: primaryVisibleEnd.map { $0 - origin })
        renderer?.setPrimaryVisibleStart(start: shown.start)
        renderer?.setPrimaryVisibleEnd(end: shown.end)
    }

    /// Whether the extra devices were last sent moves of their own (so removing the last one resends).
    @ObservationIgnored private var extraHadMoves = false

    private func pushExtraDevices() {
        let lead = introLead
        let configs: [DeviceLayerConfig] = extraTracks.compactMap { track in
            guard !track.hidden, let state = extraStates[track.id] else { return nil }
            return track.layerConfig(media: state.media, trimStart: origin, baseStyle: style,
                                     frameAspect: Float(width) / Float(max(1, height)),
                                     moves: shots.filter { $0.moves(track: track.id) }.map { var s = $0; s.start += lead; return s.move },
                                     rowStart: track.rowStart(in: extraTracks),
                                     held: deskHold > 0 ? (trimEnd, trimEnd + deskHold) : nil)
        }
        renderer?.setExtraDevices(devices: configs)
        deskChanged?()
    }

    /// Updates the project's extra device tracks. Existing tracks whose URL hasn't changed keep their
    /// decoded media & AVPlayer without reloading, so dragging/styling stays at 60 fps.
    public func setExtraTracks(_ tracks: [DeviceTrack]) {
        extraTracks = tracks
        // Drop states for removed tracks.
        let keepIDs = Set(tracks.map(\.id))
        for (id, st) in extraStates where !keepIDs.contains(id) {
            st.player?.pause()
            extraStates.removeValue(forKey: id)
            extraDeviceNames.removeValue(forKey: id)
            extraMediaDurations.removeValue(forKey: id)
        }
        // Update total scene duration when extra tracks extend past the primary recording.
        updateSceneDuration()
        // Load any new or changed track URLs asynchronously.
        let toLoad = tracks.filter { t in extraStates[t.id].map { $0.url != t.url || $0.edits != t.edits } ?? true }
        pushExtraDevices()
        renderCurrent()
        for track in toLoad {
            let id = track.id, url = track.url, dur = track.duration, edits = track.edits
            Task {
                guard let loaded = try? await MediaInput.load(url, stillDuration: dur, edits: edits) else { return }
                guard self.extraTracks.contains(where: { $0.id == id && $0.url == url && $0.edits == edits }) else { return }
                self.extraStates[id]?.player?.pause()
                let state = ExtraTrackState(url: url, media: loaded)
                state.edits = edits
                self.extraStates[id] = state
                self.extraDeviceNames[id] = loaded.deviceName
                self.extraMediaDurations[id] = loaded.duration
                self.updateSceneDuration()
                self.pushExtraDevices()
                self.syncExtraPlayers(to: self.time)
                self.renderCurrent()
            }
        }
    }

    private func updateSceneDuration() {
        guard media != nil else { return }
        let oldDuration = duration
        let extraEnd = extraTracks.filter { !$0.hidden }.map { $0.start + $0.duration }.max() ?? 0
        let newDuration = max(primaryDuration, extraEnd)
        guard abs(newDuration - oldDuration) > 0.01 else { return }
        let wasAtEnd = trimEnd >= oldDuration - 0.02
        let oldTrim = (trimStart, trimEnd)
        duration = newDuration
        if wasAtEnd || trimEnd > newDuration { trimEnd = newDuration }
        if trimStart > trimEnd - 0.1 { trimStart = max(0, trimEnd - 0.1) }
        // A trim moved by the scene's length changes what hangs off it, as setTrim does: the
        // exit at the end, the music's length, the outro card, and everything timed from the start.
        if oldTrim != (trimStart, trimEnd) { pushTrimDependents() }
    }

    private func syncExtraPlayers(to sceneTime: Double) {
        for track in extraTracks {
            guard let state = extraStates[track.id] else { continue }
            guard let p = state.player else { continue }
            let local = max(0, min(sceneTime - track.start + track.sourceIn, state.media.duration))
            p.seek(to: CMTime(seconds: local, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            let active = !track.hidden && sceneTime >= track.start - 0.02 && sceneTime <= track.start + track.duration + 0.02
            if isPlaying && active { p.play() } else { p.pause() }
        }
    }

    /// How long the other devices stay past the video's end, under an outro over the app on a desk.
    private var deskHold: Double { cardTiming.deskHold(cards: cards, onDesk: onDesk) }

    /// The moment another device shows: the playhead's, or the video's last while it's held.
    private func extraTime(_ track: DeviceTrack) -> Double {
        deskHold > 0 && track.stays(at: trimEnd) ? min(time, track.heldTime(trimEnd)) : time
    }

    private func fetchExtraPausedFrames() {
        for track in extraTracks where !track.hidden {
            let time = extraTime(track)
            guard let state = extraStates[track.id],
                  case .video(let asset, _) = state.media.kind else { continue }
            // Just short of the end, as for the main recording (fetchPausedFrame).
            let local = max(0, min(time - track.start + track.sourceIn, state.media.duration - 1.0 / 120))
            if state.frameFetcher == nil { state.frameFetcher = PausedFrameFetcher(asset: asset) }
            guard let fetcher = state.frameFetcher else { continue }
            let t = CMTime(seconds: local, preferredTimescale: 600)
            fetcher.fetch(t) { [weak self, weak state] image in
                guard let self, let state, !self.isPlaying, let pb = makeIOSurfaceBuffer(from: image) else { return }
                state.lastInput = pb
                self.renderCurrent()
            }
        }
    }

    /// The motion preset as an editable device move (see `FrameRenderer.bakeMotion`): Smooth
    /// keyframes from the start of the video that hold the settled pose. Nil without a renderer.
    public func bakeMotion(length: Double) -> CameraShot? {
        // From the video's start: device moves are timed from there, and the intro's wait is
        // added to them as to the preset (baked with the wait, they'd wait twice).
        var undelayed = style
        undelayed.motionDelay = 0
        renderer?.setStyle(style: undelayed)
        let baked = renderer?.bakeMotion(length: length)
        renderer?.setStyle(style: rendered(style))
        guard let m = baked, let first = m.keys.first, let last = m.keys.last else { return nil }
        let duration = max(last.t - first.t, 0.1)
        var shot = CameraShot(kind: .keyframes, start: first.t, duration: duration)
        shot.target = .device
        shot.hold = true
        shot.blend = 0
        shot.keys = m.keys.map { k in
            var key = CameraKeyframe(at: (k.t - first.t) / duration)
            key.yaw = k.yawDeg; key.pitch = k.pitchDeg; key.roll = k.rollDeg
            key.zoom = k.zoom; key.panX = k.panX; key.panY = k.panY; key.lens = k.lensMm
            // A stretch the engine fitted a curve to comes back as Custom with that curve.
            key.easing = k.ease == .custom ? .custom : .smooth
            if k.ease == .custom { key.curve = [k.x1, k.y1, k.x2, k.y2] }
            return key
        }
        return shot
    }

    public func setMotion(_ preset: MotionPreset) {
        motion = preset
        renderer?.setPreset(preset: preset)
        renderCurrent()
    }

    /// Told whenever what stands on the desk may have changed, for `missingRoom`.
    @ObservationIgnored public var deskChanged: (() -> Void)?

    /// The photoreal room the desk should be in, when it isn't on this Mac.
    public var missingRoom: String? { style.stage == .none ? nil : renderer?.missingRoom() }

    /// Puts the desk in its room, once that has been downloaded.
    public func roomArrived() {
        renderer?.refreshRoom()
        renderCurrent()
    }

    /// Live style change: no renderer rebuild, so sliders stay smooth.
    public func setStyle(_ newStyle: Style) {
        let rippleChanged = newStyle.rippleSize != style.rippleSize
            || newStyle.rippleColor != style.rippleColor
            || newStyle.rippleAutoColor != style.rippleAutoColor
            || newStyle.rippleShape != style.rippleShape || newStyle.rippleOpacity != style.rippleOpacity
            || newStyle.hideIndicators != style.hideIndicators
        // An outro over the app places its words by where the device rests.
        let sideChanged = cards.background == .product && cards.outro && newStyle.deviceX != style.deviceX
        // A desk changes how that outro makes room, what stays under it, and the wall cards' words are on.
        let deskMoved = newStyle.stage != style.stage && cards.background != .colours && (cards.intro || cards.outro)
        // A laptop plays its lid keys, a foldable its folds.
        let foldsChanged = newStyle.deviceSize.isLaptop != style.deviceSize.isLaptop
        style = newStyle
        renderer?.setStyle(style: rendered(newStyle))
        deskChanged?()
        if foldsChanged { pushFolds() }
        if rippleChanged && !extraTracks.isEmpty { pushExtraDevices() }
        if sideChanged || deskMoved {
            pushOverlays()
            pushShots()
        }
        if deskMoved && !extraTracks.isEmpty { pushExtraDevices() }
        renderCurrent()
    }

    /// A picture lighting the device in place of the studio (see `EnvironmentPicture`).
    public private(set) var environment: URL?

    public func setEnvironment(_ url: URL?) {
        guard url != environment else { return }
        environment = url
        if let renderer { EnvironmentPicture.apply(url, to: renderer) }
        renderCurrent()
    }

    public func setScreenChrome(_ chrome: ScreenChrome) {
        guard chrome != screenChrome else { return }
        screenChrome = chrome
        pushScreenChrome()
        renderCurrent()
    }

    private func pushScreenChrome() {
        guard let renderer, let media else { return }
        if let rendered = ChromeRenderer.render(screenChrome, screenAspect: media.displayAspect, poster: media.poster) {
            renderer.setScreenChrome(width: rendered.width, height: rendered.height, rgba: rendered.rgba, contentRect: rendered.contentRect)
        } else {
            renderer.setScreenChrome(width: 0, height: 0, rgba: Data(), contentRect: [0, 0, 1, 1])
        }
    }

    private func makeRenderer() throws {
        guard let media else { return }
        DeviceModels.configure()
        var settings = defaultRenderSettings(width: UInt32(width), height: UInt32(height), screenAspect: media.displayAspect)
        settings.inputQuarterTurns = media.quarterTurns
        settings.apply(crop: crop, displayAspect: media.displayAspect)
        settings.preset = motion
        background?.apply(to: &settings)
        settings.style = rendered(style)
        settings.applyScroll(isStill: media.isStill, displayAspect: media.displayAspect, length: media.duration)
        renderer = try FrameRenderer(settings: settings)
        pushTouches()
        pushOverlays()
        // Before the shots: how much room an outro over the app makes goes by where the device stands.
        renderer?.setPrimaryPlacement(posX: primaryPlacement.posX, posY: primaryPlacement.posY,
                                      posZ: primaryPlacement.posZ, scale: primaryPlacement.scale)
        pushShots()
        pushTransitions()
        pushRotations()
        pushFolds()
        pushOuterScreenInfo()
        pushPrimaryVisibleEnd()
        pushExtraDevices()
        pushCensors()
        pushScreenChrome()
        renderer?.setHandSpans(spans: handSpans)
        renderer?.setTyping(keys: typing)
        if let renderer, environment != nil { EnvironmentPicture.apply(environment, to: renderer) }
    }

    /// How fast the preview plays (0.5 = half speed). Only the preview: exports play at 1.
    /// The recording's frame rate, for stepping one frame at a time.
    public private(set) var frameRate: Double = 30

    public var playbackRate: Float = 1 {
        didSet {
            guard playbackRate != oldValue else { return }
            // Restart the clocks from where the playhead is, at the new speed.
            if isPlaying { pause(); play() }
        }
    }

    private func applyRate() {
        player?.defaultRate = playbackRate
        musicPlayer?.defaultRate = playbackRate
        for st in extraStates.values { st.player?.defaultRate = playbackRate }
    }

    /// Seconds of video since a clock started `start`, at the playback speed.
    private func elapsed(since start: CFTimeInterval) -> Double {
        (CACurrentMediaTime() - start) * Double(playbackRate)
    }

    public func play() {
        guard media != nil else { return }
        applyRate()
        // From the start at the end, or outside what plays (footage the trim leaves out).
        if time >= playEnd - 0.05 || !isPlayable(time) { seek(to: playStart) }
        isPlaying = true
        settleSize()
        startClocks()
        syncExtraPlayers(to: time)
        syncMusic()
    }

    /// In a card or the trimmed video. With an outro, the end of the video too: playing on from
    /// there goes into it.
    private func isPlayable(_ t: Double) -> Bool {
        switch card(at: t) {
        case .intro: return t >= timelineStart
        case .outro: return t <= timelineEnd
        case nil: return t >= trimStart && (t < trimEnd || outroTail > 0 && t <= duration)
        }
    }

    /// Starts what moves the playhead on from `time`: the recording's player inside the scene;
    /// the scene clock in a card, in a scene that runs on past the recording (device tracks),
    /// or for a screenshot.
    private func startClocks() {
        let inScene = card(at: time) == nil
        if !inScene || duration > primaryDuration + 0.02 || player == nil {
            sceneClockStart = CACurrentMediaTime()
            sceneClockOrigin = time
            if let player {
                if inScene && time < primaryDuration - 0.02 { player.play() } else { player.pause() }
            }
        } else {
            sceneClockStart = nil
            player?.play()
        }
    }

    public func pause() {
        player?.pause()
        stillClockStart = nil
        sceneClockStart = nil
        isPlaying = false
        for st in extraStates.values { st.player?.pause() }
        musicPlayer?.pause()
        settleSize()
    }

    private func startStillClock() {
        stillClockStart = CACurrentMediaTime()
        stillClockOrigin = time
    }

    public func togglePlay() { isPlaying ? pause() : play() }

    /// The system's Reduce Motion setting. When on, nothing starts playing by itself: a fresh
    /// load or a new preset shows the settled pose instead.
    public var reduceMotion = false

    /// Pauses on a frame where the device sits settled (after any intro card: the motion starts
    /// with the video).
    public func showSettled() {
        pause()
        let settled = motionPresets.first { $0.preset == motion }?.settledTime ?? 2.5
        seek(to: min(trimEnd, trimStart + settled))
    }

    public func seek(to seconds: Double) {
        time = max(timelineStart, min(seconds, timelineEnd))
        if stillClockStart != nil { startStillClock() }
        player?.seek(to: CMTime(seconds: videoTime(at: time), preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        // Playing on past the recording's end stopped its player: a seek back into it starts it
        // again. Into a card, the scene clock takes over.
        if isPlaying { startClocks() }
        syncExtraPlayers(to: time)
        if !isPlaying {
            // This moment now, with the frame in hand (the camera, titles and taps follow the
            // time); then again once the recording's frame for it has been decoded.
            renderCurrent()
            fetchPausedFrame()
            fetchExtraPausedFrames()
        }
        syncMusic()
    }

    private var frameFetcher: PausedFrameFetcher?

    /// The player's video output does not hand over frames for seeks made while paused, so when
    /// scrubbing decode the frame at the playhead directly. Only the newest request is decoded.
    private func fetchPausedFrame() {
        guard case .video(let asset, _)? = media?.kind else { return }
        if frameFetcher?.generator.asset !== asset { frameFetcher = PausedFrameFetcher(asset: asset) }
        guard let fetcher = frameFetcher else { return }
        // Past the recording's end (device tracks run on), its last frame, as export holds it:
        // asked for a later time, an edited recording gives a black frame and a plain one none.
        let t = CMTime(seconds: min(videoTime(at: time), max(0, primaryDuration - 1.0 / 120)), preferredTimescale: 600)
        fetcher.fetch(t) { [weak self] image in
            guard let self, !self.isPlaying, let pb = makeIOSurfaceBuffer(from: image) else { return }
            self.lastInput = pb
            self.renderCurrent()
        }
    }

    /// Sets the trim; nil leaves that end unchanged. Returns the applied (start, end).
    @discardableResult
    public func setTrim(start: Double? = nil, end: Double? = nil) -> (Double, Double) {
        var s = start ?? trimStart, e = end ?? trimEnd
        s = max(0, min(s, duration))
        e = max(0, min(e, duration))
        if e < s + 0.1 { if start != nil { s = max(0, e - 0.1) } else { e = min(duration, s + 0.1) } }
        trimStart = s
        trimEnd = e
        pushTrimDependents()
        if time < s || time > e { seek(to: s) } else { renderCurrent() }
        return (s, e)
    }

    /// The style as the renderer takes it: the motion waits for the intro card, and the
    /// background's motion loops over the whole video (so a looping video has no seam).
    private func rendered(_ s: Style) -> Style {
        Bezels.prepare(deviceModel: s.deviceModel)
        var s = s
        s.motionDelay = cards.motionDelay
        s.bgLoop = Float(cardTiming.total)
        if scenePlayback != nil {
            // As exported: the scene is the picture, with no lens, glow or vignette over it.
            s.lensBlur = 0
            s.bloom = 0
            s.vignette = 0
        }
        return s
    }

    /// The pre-rendered scene the recordings play in (nil: the 3D devices), as `ExportOptions.scene`.
    public private(set) var scene: SceneOptions?
    @ObservationIgnored private var scenePlayback: ScenePlayback?

    public func setScene(_ options: SceneOptions?) async {
        guard options != scene else { return }
        var problem: String?
        if options?.pack != scene?.pack {
            scenePlayback = nil
            if let options {
                do {
                    scenePlayback = try await ScenePlayback.open(try ScenePack.load(options.pack))
                } catch {
                    problem = describeError(error)
                }
            }
        }
        scene = options
        renderer?.setStyle(style: rendered(style))
        renderCurrent()
        if let problem { self.error = problem }
    }

    /// Everything timed from the trim, after it changes.
    private func pushTrimDependents() {
        // The video's length is the background's loop.
        if style.bgMotion != .none { renderer?.setStyle(style: rendered(style)) }
        pushTouches()
        pushTransitions()
        pushRotations()
        pushFolds()
        pushOuterScreenInfo()
        pushPrimaryVisibleEnd()
        pushCensors()
        pushExtraDevices()
        // An outro over the app makes its room where the video now ends.
        if cards.background == .product, cards.shows(.outro) { pushShots() }
        // The outro's place and the captions' follow the trim (titles are timed from it already).
        if cards.shows(.outro) || !captions.isEmpty { pushOverlays() }
        scheduleMusicRebuild(delay: 0.3)
    }

    /// The recording reached its last frame. With device tracks running on past it, the scene
    /// clock carries playback to the trim end (where tick() loops); only a scene that ends with
    /// the recording loops here.
    private func primaryDidEnd() {
        guard isPlaying, trimEnd > primaryDuration + 0.02 else {
            // The video ends with the recording: on into the outro, or round again.
            if isPlaying && outroTail > 0 && card(at: time) == nil { seek(to: duration + 0.001) } else { loopToStart() }
            return
        }
        if sceneClockStart == nil {
            sceneClockStart = CACurrentMediaTime()
            sceneClockOrigin = time
        }
    }

    /// Back to the start (of the intro, if there is one). Playing, it plays on from there.
    private func loopToStart() {
        seek(to: playStart)
    }

    /// Called once per display refresh. Draws only while the video plays. Paused, the picture
    /// changes when something sets it (a seek, a style, a title, the trim), and each of those
    /// draws for itself; drawing every refresh regardless kept the GPU and a quarter of a
    /// processor core busy on a picture that wasn't changing.
    func tick() {
        guard media != nil, isPlaying else { return }
        if let start = sceneClockStart {
            time = sceneClockOrigin + elapsed(since: start)
            // Keep extra track AVPlayers running when the playhead enters their span.
            for track in extraTracks where !track.hidden {
                guard let st = extraStates[track.id], let p = st.player else { continue }
                let active = time >= track.start && time <= track.start + track.duration
                if active && p.rate == 0 {
                    let local = max(0, min(time - track.start + track.sourceIn, st.media.duration))
                    p.seek(to: CMTime(seconds: local, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
                    p.play()
                } else if !active && p.rate > 0 {
                    p.pause()
                }
            }
        } else if let item = player?.currentItem {
            time = item.currentTime().seconds
            for track in extraTracks where !track.hidden {
                guard let st = extraStates[track.id], let p = st.player else { continue }
                let active = time >= track.start && time <= track.start + track.duration
                if active && p.rate == 0 {
                    let local = max(0, min(time - track.start + track.sourceIn, st.media.duration))
                    p.seek(to: CMTime(seconds: local, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
                    p.play()
                } else if !active && p.rate > 0 {
                    p.pause()
                }
            }
        } else if let start = stillClockStart {
            time = stillClockOrigin + elapsed(since: start)
        }
        // The intro hands over to the video, the video to the outro, and the end goes round again.
        if introLead > 0, sceneClockStart != nil, sceneClockOrigin < 0, time >= 0 {
            seek(to: trimStart + time)
        } else if outroTail > 0, card(at: time) == nil, time >= trimEnd {
            seek(to: duration + 0.001 + (time - trimEnd))
        } else if time >= playEnd {
            loopToStart()
        }
        renderCurrent()
    }

    private func renderCurrent() {
        guard let renderer, let pool = outputPool else { return }
        if let videoOutput, let item = player?.currentItem {
            let itemTime = item.currentTime()
            if isPlaying, videoOutput.hasNewPixelBuffer(forItemTime: itemTime),
               let pb = videoOutput.copyPixelBuffer(forItemTime: itemTime, itemTimeForDisplay: nil) {
                lastInput = pb
                frameFetcher?.invalidate()
            }
        }
        guard let input = lastInput else { return }
        // Pull latest frames from active extra device players.
        let visibleExtras = extraTracks.filter { !$0.hidden && extraStates[$0.id] != nil }
        var extraBuffers: [CVPixelBuffer?] = []
        if !visibleExtras.isEmpty {
            extraBuffers = visibleExtras.map { track in
                guard let st = extraStates[track.id] else { return nil }
                let time = extraTime(track)
                // Held, it keeps the frame it has: its player may run on.
                if time == self.time, let out = st.videoOutput, let item = st.player?.currentItem {
                    let it = item.currentTime()
                    if isPlaying, out.hasNewPixelBuffer(forItemTime: it),
                       let pb = out.copyPixelBuffer(forItemTime: it, itemTimeForDisplay: nil) {
                        st.lastInput = pb
                        st.frameFetcher?.invalidate()
                    }
                }
                guard time >= track.start - 0.02, time <= track.start + track.duration + 0.02 else { return nil }
                return st.lastInput
            }
        }
        var out: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out) == kCVReturnSuccess, let out else { return }
        let start = CACurrentMediaTime()
        do {
            // Motion blur as exported (60 fps shutter), with fewer sub-frames to keep playback smooth.
            let t = outputTime(at: time)
            let bg = try backgroundVideo.map { try $0.frame(at: t) }
            let bgPtr = try bg.map(ioSurfacePointer) ?? 0
            // The cover screen's recording isn't cut with the video: it's read at the recording's
            // own time for this moment, so it stays in step past a cut, a freeze or a speed change.
            let outerPb = try outerScreen.map { try $0.frame(at: max(0, (edits?.sourceTime(at: time) ?? time) + outerVideoOffset)) }
            let outerPtr = try outerPb.map(ioSurfacePointer) ?? 0
            if let scenePlayback, let media {
                var sources: [(track: DeviceTrack, source: ScenePlayback.Source)] = []
                for (i, track) in visibleExtras.enumerated() {
                    guard let st = extraStates[track.id] else { continue }
                    sources.append((track, .init(media: st.media, crop: track.crop, buffer: extraBuffers[i])))
                }
                try scenePlayback.draw(renderer, t: t, main: .init(media: media, crop: crop, buffer: input), extras: sources,
                                       options: scene, output: out)
            } else if visibleExtras.isEmpty && outerPtr == 0 {
                try renderer.renderFrameWithBackground(t: t, frameDuration: 1.0 / 60, maxSamples: 6,
                                                       inputSurface: ioSurfacePointer(input),
                                                       backgroundSurface: bgPtr,
                                                       outputSurface: ioSurfacePointer(out))
            } else {
                let extraPtrs: [UInt64] = try extraBuffers.map { pb in
                    guard let pb else { return 0 }
                    return try ioSurfacePointer(pb)
                }
                try renderer.renderFrameMultiDuo(t: t, frameDuration: 1.0 / 60, maxSamples: 6,
                                                 inputSurface: ioSurfacePointer(input),
                                                 outerSurface: outerPtr,
                                                 extraSurfaces: extraPtrs,
                                                 backgroundSurface: bgPtr,
                                                 outputSurface: ioSurfacePointer(out))
            }
        } catch {
            self.error = describeError(error)
            return
        }
        framesRendered += 1
        lastOutput = out
        renderMs = renderMs * 0.9 + (CACurrentMediaTime() - start) * 1000 * 0.1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = CVPixelBufferGetIOSurface(out)?.takeUnretainedValue()
        CATransaction.commit()
    }
}

extension PreviewController {
    /// The most recent preview frame as an image (debug snapshots).
    public func lastFrameImage() -> CGImage? {
        guard let pb = lastOutput else { return nil }
        return CIContext().createCGImage(CIImage(cvPixelBuffer: pb), from: CGRect(x: 0, y: 0, width: width, height: height))
    }

    /// Debug: writes the most recent preview frame as a PNG.
    public func writeSnapshot(to url: URL) throws {
        guard let pb = lastOutput else { throw ExportError.pixelBuffer("no preview frame yet") }
        let image = CIImage(cvPixelBuffer: pb)
        let ctx = CIContext()
        try ctx.writePNGRepresentation(of: image, to: url, format: .RGBA8,
                                       colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
    }
}

final class PreviewNSView: NSView {
    weak var controller: PreviewController?
    private var link: CADisplayLink?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }

    // Pin the render layer to the view on every layout. Autoresizing applies size changes as
    // deltas, so a resize landing mid-animation (changing format) left it offset for good.
    override func layout() {
        super.layout()
        guard let layer = controller?.layer, layer.superlayer === self.layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.frame = bounds
        CATransaction.commit()
        reportStagePixels()
    }

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        reportStagePixels()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        reportStagePixels()
    }

    /// Tells the controller how large the picture is on screen, so it's drawn sharp enough for it.
    /// Not while a window edge is being dragged: a new size remakes the renderer.
    private func reportStagePixels() {
        guard let window, !inLiveResize, controller?.layer.superlayer === layer else { return }
        controller?.setStagePixels(max(bounds.width, bounds.height) * window.backingScaleFactor)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        link?.invalidate()
        link = nil
        guard window != nil else { return }
        // The controller has one render layer. SwiftUI can make a second view that never reaches
        // a window; taking the layer here (not in makeNSView) leaves it with the one on screen.
        if let layer = controller?.layer, layer.superlayer !== self.layer { adopt(layer) }
        let link = displayLink(target: self, selector: #selector(step))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private func adopt(_ layer: CALayer) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.removeFromSuperlayer()
        layer.frame = bounds
        self.layer?.addSublayer(layer)
        CATransaction.commit()
        reportStagePixels()
    }

    @objc private func step(_ link: CADisplayLink) {
        MainActor.assumeIsolated {
            guard let controller else { return }
            // SwiftUI replaces this view now and then (on play and pause, say), and for a moment
            // two can be in the window. The one holding the layer draws; if that one has left the
            // window, the layer went with it and the stage was empty: take it back.
            if controller.layer.superlayer !== self.layer {
                guard (controller.layer.superlayer?.delegate as? NSView)?.window == nil else { return }
                adopt(controller.layer)
            }
            controller.tick()
        }
    }
}

public struct PreviewView: NSViewRepresentable {
    let controller: PreviewController

    public init(controller: PreviewController) { self.controller = controller }

    public func makeNSView(context: Context) -> NSView {
        let view = PreviewNSView(frame: .zero)
        view.controller = controller // takes the render layer when it reaches a window
        return view
    }

    public func updateNSView(_ nsView: NSView, context: Context) {}
}


/// Decodes paused frames one at a time, newest first. Every seek asked for a frame and the
/// generator works through its requests in order, so a drag (dozens of seeks a second, most
/// to the same moment) left the preview tens of seconds behind on large recordings.
@MainActor
final class PausedFrameFetcher {
    let generator: AVAssetImageGenerator
    private var busy = false
    private var wanted: CMTime?
    /// The time of the frame last handed over: asking for it again does nothing.
    private var shown: CMTime?

    init(asset: AVAsset) {
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = false // the renderer applies the rotation itself
        gen.requestedTimeToleranceBefore = .zero
        gen.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 60)
        generator = gen
    }

    /// Forgets the frame shown (it was replaced, say by playback), so the next ask decodes.
    func invalidate() { shown = nil }

    /// Asks for the frame at `t`; `deliver` gets it unless a newer ask came in meanwhile.
    func fetch(_ t: CMTime, deliver: @escaping @MainActor (CGImage) -> Void) {
        if !busy, t == shown { return }
        wanted = t
        guard !busy else { return }
        run(deliver)
    }

    private func run(_ deliver: @escaping @MainActor (CGImage) -> Void) {
        guard let t = wanted else { return }
        wanted = nil
        busy = true
        let asked = CACurrentMediaTime()
        let gen = generator
        Task { @MainActor in
            let image = try? await gen.image(at: t).image
            let ms = Int((CACurrentMediaTime() - asked) * 1000)
            if ms > 150 { previewLog.info("paused frame at \(t.seconds) s took \(ms) ms") }
            busy = false
            if let next = wanted, next != t {
                run(deliver) // overtaken: skip this one, decode the newest
            } else {
                wanted = nil
                if let image { shown = t; deliver(image) }
            }
        }
    }
}
