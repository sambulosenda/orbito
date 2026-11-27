import AVFoundation
import AnimatorBindings
import AppKit
import CoreImage
import QuartzCore
import SwiftUI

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
    /// Evenly spaced frames for the timeline.
    public private(set) var filmstrip: [CGImage] = []
    /// A frame from the video, right way up, for preset thumbnails.
    public private(set) var poster: CGImage?
    /// Display size of the input video.
    public private(set) var videoSize: CGSize = .zero
    @ObservationIgnored public private(set) var framesRendered = 0
    @ObservationIgnored private var lastOutput: CVPixelBuffer?

    public private(set) var width: Int
    public private(set) var height: Int
    let layer = CALayer()

    private var player: AVPlayer?
    private var videoOutput: AVPlayerItemVideoOutput?
    private var media: MediaInput?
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
    private var shots: [CameraShot] = []
    /// The edit being shown (for its transitions at cuts).
    private var edits: EditList?
    private var crop = CropSettings()
    private var censors: [CensorRegion] = []
    private var cards = CardSettings()
    private var musicPlayer: AVPlayer?
    private var musicRebuild: Task<Void, Never>?
    /// The loaded video has a sound track.
    public private(set) var hasRecordingAudio = false
    private var backgroundChoice: BackgroundChoice = .auto
    /// Frames of a video background, looped from the trim start (as exported).
    @ObservationIgnored private var backgroundVideo: LoopingFrameSource?
    private var background: ResolvedBackground?
    private var outputPool: CVPixelBufferPool?
    @ObservationIgnored private var lastInput: CVPixelBuffer?
    private var endObserver: NSObjectProtocol?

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

    /// Resizes the preview to the export aspect, with a long edge of at most 1280 px.
    public func setAspect(_ aspect: OutputAspect) {
        let full = aspect.size(.hd1080)
        let scale = min(1.0, 1280.0 / Double(max(full.width, full.height)))
        let w = Int((Double(full.width) * scale / 2).rounded()) * 2
        let h = Int((Double(full.height) * scale / 2).rounded()) * 2
        guard w != width || h != height else { return }
        width = w
        height = h
        makePool()
        try? makeRenderer()
        renderCurrent()
    }

    /// Whether the loaded input is a still screenshot (animated by the presets).
    public var isStill: Bool { media?.isStill ?? false }
    /// "Phone" or "Tablet", from the input's aspect ratio.
    public var deviceName: String { media?.deviceName ?? "Phone" }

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
        let media: MediaInput
        do {
            media = try await MediaInput.load(footage, stillDuration: stillDuration, edits: edits)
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
            self.player = nil
            self.videoOutput = nil
            switch media.kind {
            case .still(let image):
                self.filmstrip = [image]
                self.lastInput = makeIOSurfaceBuffer(from: image)
            case .video(let asset, let track):
                let (size, transform) = try await track.load(.naturalSize, .preferredTransform)
                let shown = size.applying(transform)
                self.videoSize = CGSize(width: abs(shown.width), height: abs(shown.height))
                // After an edit, keep the old frames on screen until the new ones are ready.
                if resume == nil { self.filmstrip = [] }
                Task { self.filmstrip = await Self.makeFilmstrip(asset, duration: media.duration) }
                let item = AVPlayerItem(asset: asset)
                let output = AVPlayerItemVideoOutput(pixelBufferAttributes: ioSurfaceBGRAAttributes)
                item.add(output)
                endObserver = NotificationCenter.default.addObserver(
                    forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated { self?.loopToStart() }
                }
                self.videoOutput = output
                self.player = AVPlayer(playerItem: item)
                self.lastInput = nil
            }
            if case .video(let asset, _) = media.kind {
                self.hasRecordingAudio = !((try? await asset.loadTracks(withMediaType: .audio)) ?? []).isEmpty
            } else {
                self.hasRecordingAudio = false
            }
            self.player?.volume = audio.recordingVolume
            self.duration = media.duration
            self.trimStart = 0
            self.trimEnd = media.duration
            if resume != nil {
                // An end trimmed to the very end stays at the (new) end.
                let start = min(oldTrim.start, media.duration)
                let end = oldTrim.end >= oldTrim.duration - 0.01 ? media.duration : min(oldTrim.end, media.duration)
                if end - start > 0.1 { trimStart = start; trimEnd = end }
            }
            self.time = 0
            try makeRenderer()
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
        self.crop = crop
        try? makeRenderer()
        renderCurrent()
    }

    public func setCensors(_ regions: [CensorRegion]) {
        censors = regions
        renderer?.setCensors(regions: regions)
        renderCurrent()
    }

    /// Takes a changed edit whose footage is unchanged (transitions only): no reload.
    public func setEdits(_ edits: EditList?) {
        self.edits = edits
        pushTransitions()
        renderCurrent()
    }

    private func pushShots() {
        renderer?.setCameraMoves(moves: shots.filter { !$0.isDevice }.map(\.move))
        renderer?.setDeviceMoves(moves: shots.filter(\.isDevice).map(\.move))
    }

    private func pushTransitions() {
        renderer?.setTransitions(transitions: edits?.deviceTransitions(from: trimStart, to: trimEnd) ?? [])
    }

    public func setCameraShots(_ shots: [CameraShot]) {
        self.shots = shots
        pushShots()
        renderCurrent()
    }

    public func setTitles(_ titles: [Title], cards: CardSettings) {
        let delayChanged = cards.motionDelay != self.cards.motionDelay
        self.titles = titles
        self.cards = cards
        if delayChanged {
            var s = style
            s.motionDelay = cards.motionDelay
            renderer?.setStyle(style: s)
        }
        pushOverlays()
        renderCurrent()
    }

    private func pushOverlays() {
        guard let renderer else { return }
        let palette = background.map { ($0.top, $0.bottom) }
        renderer.setOverlays(layers: TitleRenderer.layers(
            titles: titles, cards: cards, frame: CGSize(width: width, height: height),
            length: max(0.1, trimEnd - trimStart), palette: palette))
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
            guard let mix = try? await AudioMixBuilder.build(recording: recording, start: trimStart,
                                                             seconds: max(0.1, trimEnd - trimStart),
                                                             settings: audio, includeRecording: false),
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
        musicPlayer.seek(to: CMTime(seconds: max(0, time - trimStart), preferredTimescale: 600),
                         toleranceBefore: .zero, toleranceAfter: .zero)
        if isPlaying { musicPlayer.play() } else { musicPlayer.pause() }
    }

    public func setTouches(_ set: TouchSet) {
        touches = set
        pushTouches()
        renderCurrent()
    }

    private func pushTouches() {
        renderer?.setTouches(tracks: touches.tracks, offset: trimStart, indicatorRadius: touches.indicatorRadius)
    }

    /// The point on the device screen under a point of the preview (x, y in 0..1), as normalized
    /// video coordinates, at the current time.
    public func screenPoint(x: Double, y: Double) -> (x: Float, y: Float)? {
        guard let p = renderer?.screenPoint(t: max(0, time - trimStart), x: Float(x), y: Float(y)), p.count == 2 else { return nil }
        return (p[0], p[1])
    }

    /// Where a point of the device screen (normalized video coordinates) appears in the preview
    /// (0..1), at the current time.
    /// Where a point of the device's screen (0...1) lands in the frame (0...1) at `t` output
    /// seconds from the trim start, whatever the playhead shows.
    public func framePoint(at t: Double, x: Float, y: Float) -> CGPoint? {
        guard let p = renderer?.framePoint(t: max(0, t), x: x, y: y), p.count == 2 else { return nil }
        return CGPoint(x: CGFloat(p[0]), y: CGFloat(p[1]))
    }

    public func framePoint(x: Float, y: Float) -> CGPoint? {
        guard let p = renderer?.framePoint(t: max(0, time - trimStart), x: x, y: y), p.count == 2 else { return nil }
        return CGPoint(x: CGFloat(p[0]), y: CGFloat(p[1]))
    }

    /// The motion preset as an editable device move (see `FrameRenderer.bakeMotion`): Smooth
    /// keyframes from the start of the video that hold the settled pose. Nil without a renderer.
    public func bakeMotion(length: Double) -> CameraShot? {
        guard let m = renderer?.bakeMotion(length: length), let first = m.keys.first, let last = m.keys.last else { return nil }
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

    /// Live style change: no renderer rebuild, so sliders stay smooth.
    public func setStyle(_ newStyle: Style) {
        style = newStyle
        var s = newStyle
        s.motionDelay = cards.motionDelay
        renderer?.setStyle(style: s)
        renderCurrent()
    }

    private func makeRenderer() throws {
        guard let media else { return }
        DeviceModels.configure()
        var settings = defaultRenderSettings(width: UInt32(width), height: UInt32(height), screenAspect: media.displayAspect)
        settings.inputQuarterTurns = media.quarterTurns
        settings.apply(crop: crop, displayAspect: media.displayAspect)
        settings.preset = motion
        background?.apply(to: &settings)
        settings.style = style
        settings.style.motionDelay = cards.motionDelay
        settings.applyScroll(isStill: media.isStill, displayAspect: media.displayAspect, length: media.duration)
        renderer = try FrameRenderer(settings: settings)
        pushTouches()
        pushOverlays()
        pushShots()
        pushTransitions()
        renderer?.setCensors(regions: censors)
    }

    public func play() {
        guard media != nil else { return }
        if time >= trimEnd - 0.05 || time < trimStart { seek(to: trimStart) }
        if let player { player.play() } else { startStillClock() }
        isPlaying = true
        syncMusic()
    }

    public func pause() {
        player?.pause()
        stillClockStart = nil
        isPlaying = false
        musicPlayer?.pause()
    }

    private func startStillClock() {
        stillClockStart = CACurrentMediaTime()
        stillClockOrigin = time
    }

    public func togglePlay() { isPlaying ? pause() : play() }

    /// The system's Reduce Motion setting. When on, nothing starts playing by itself: a fresh
    /// load or a new preset shows the settled pose instead.
    public var reduceMotion = false

    /// Pauses on a frame where the device sits settled (and after any intro card).
    public func showSettled() {
        pause()
        let settled = motionPresets.first { $0.preset == motion }?.settledTime ?? 2.5
        seek(to: min(trimEnd, trimStart + Double(style.motionDelay) + settled))
    }

    public func seek(to seconds: Double) {
        time = max(0, min(seconds, duration))
        if stillClockStart != nil { startStillClock() }
        player?.seek(to: CMTime(seconds: time, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        if !isPlaying {
            // This moment now, with the frame in hand (the camera, titles and taps follow the
            // time); then again once the recording's frame for it has been decoded.
            renderCurrent()
            fetchPausedFrame()
        }
        syncMusic()
    }

    private var frameGenerator: AVAssetImageGenerator?
    private var pausedFetch = 0

    /// The player's video output does not hand over frames for seeks made while paused, so when
    /// scrubbing decode the frame at the playhead directly. Only the latest request is applied.
    private func fetchPausedFrame() {
        guard case .video(let asset, _)? = media?.kind else { return }
        if frameGenerator?.asset !== asset {
            let gen = AVAssetImageGenerator(asset: asset)
            gen.appliesPreferredTrackTransform = false // the renderer applies the rotation itself
            gen.requestedTimeToleranceBefore = .zero
            gen.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 60)
            frameGenerator = gen
        }
        guard let gen = frameGenerator else { return }
        pausedFetch += 1
        let request = pausedFetch
        let t = CMTime(seconds: time, preferredTimescale: 600)
        Task {
            guard let image = try? await gen.image(at: t).image,
                  request == self.pausedFetch, !self.isPlaying,
                  let pb = makeIOSurfaceBuffer(from: image) else { return }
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
        pushTouches()
        pushTransitions()
        if cards.outro { pushOverlays() }
        scheduleMusicRebuild(delay: 0.3)
        if time < s || time > e { seek(to: s) } else { renderCurrent() }
        return (s, e)
    }

    private func loopToStart() {
        seek(to: trimStart)
        if isPlaying { player?.play() }
    }

    /// Called once per display refresh. Draws only while the video plays. Paused, the picture
    /// changes when something sets it (a seek, a style, a title, the trim), and each of those
    /// draws for itself; drawing every refresh regardless kept the GPU and a quarter of a
    /// processor core busy on a picture that wasn't changing.
    func tick() {
        guard media != nil, isPlaying else { return }
        if let item = player?.currentItem {
            time = item.currentTime().seconds
        } else if let start = stillClockStart {
            time = stillClockOrigin + (CACurrentMediaTime() - start)
        }
        if time >= trimEnd { loopToStart() }
        renderCurrent()
    }

    private func renderCurrent() {
        guard let renderer, let pool = outputPool else { return }
        if let videoOutput, let item = player?.currentItem {
            let itemTime = item.currentTime()
            if isPlaying, videoOutput.hasNewPixelBuffer(forItemTime: itemTime),
               let pb = videoOutput.copyPixelBuffer(forItemTime: itemTime, itemTimeForDisplay: nil) {
                lastInput = pb
            }
        }
        guard let input = lastInput else { return }
        var out: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out) == kCVReturnSuccess, let out else { return }
        let start = CACurrentMediaTime()
        do {
            // Motion blur as exported (60 fps shutter), with fewer sub-frames to keep playback smooth.
            let t = max(0, time - trimStart)
            let bg = try backgroundVideo.map { try $0.frame(at: t) }
            try renderer.renderFrameWithBackground(t: t, frameDuration: 1.0 / 60, maxSamples: 6,
                                                   inputSurface: ioSurfacePointer(input),
                                                   backgroundSurface: try bg.map(ioSurfacePointer) ?? 0,
                                                   outputSurface: ioSurfacePointer(out))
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
    static func makeFilmstrip(_ asset: AVAsset, duration: Double, count: Int? = nil) async -> [CGImage] {
        // About two frames a second, so a zoomed timeline still shows distinct frames.
        let count = count ?? min(60, max(14, Int(duration * 2)))
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 120, height: 120)
        gen.requestedTimeToleranceBefore = CMTime(seconds: 0.2, preferredTimescale: 600)
        gen.requestedTimeToleranceAfter = CMTime(seconds: 0.2, preferredTimescale: 600)
        let times = (0..<count).map { CMTime(seconds: duration * (Double($0) + 0.5) / Double(count), preferredTimescale: 600) }
        // One batch request: the generator decodes in order instead of seeking per frame.
        func key(_ t: CMTime) -> Int { Int((t.seconds * 1000).rounded()) }
        var byTime: [Int: CGImage] = [:]
        for await result in gen.images(for: times) {
            if let img = try? result.image { byTime[key(result.requestedTime)] = img }
        }
        return times.compactMap { byTime[key($0)] }
    }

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
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        link?.invalidate()
        link = nil
        guard window != nil else { return }
        // The controller has one render layer. SwiftUI can make a second view that never reaches
        // a window; taking the layer here (not in makeNSView) leaves it with the one on screen.
        if let layer = controller?.layer, layer.superlayer !== self.layer {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.removeFromSuperlayer()
            layer.frame = bounds
            self.layer?.addSublayer(layer)
            CATransaction.commit()
        }
        let link = displayLink(target: self, selector: #selector(step))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func step(_ link: CADisplayLink) {
        MainActor.assumeIsolated { controller?.tick() }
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
