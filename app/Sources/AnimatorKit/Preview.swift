import AVFoundation
import AnimatorBindings
import AppKit
import CoreImage
import QuartzCore
import SwiftUI

/// Live preview: AVPlayer supplies frames, the Rust core renders them with the same
/// `renderFrame(t:)` the exporter uses, and the result (an IOSurface) is shown in a CALayer.
@MainActor
public final class PreviewController: ObservableObject {
    @Published public private(set) var duration: Double = 0
    @Published public private(set) var isPlaying = false
    /// Current preview time in seconds. Updated every frame while playing.
    @Published public var time: Double = 0
    /// Trim in and out points (seconds of the input). Playback loops between them.
    @Published public private(set) var trimStart: Double = 0
    @Published public private(set) var trimEnd: Double = 0
    @Published public private(set) var renderMs: Double = 0
    @Published public private(set) var error: String?
    /// Gradient colours picked from the video (shown as swatches; used by the auto background).
    @Published public private(set) var palette: [Rgb] = []
    /// Evenly spaced frames for the timeline.
    @Published public private(set) var filmstrip: [CGImage] = []
    /// A frame from the video, right way up, for preset thumbnails.
    @Published public private(set) var poster: CGImage?
    /// Display size of the input video.
    @Published public private(set) var videoSize: CGSize = .zero
    public private(set) var framesRendered = 0
    private var lastOutput: CVPixelBuffer?

    @Published public private(set) var width: Int
    @Published public private(set) var height: Int
    let layer = CALayer()

    private var player: AVPlayer?
    private var videoOutput: AVPlayerItemVideoOutput?
    private var info: VideoInfo?
    private var renderer: FrameRenderer?
    private var motion: MotionPreset = .tiltSlide
    private var style: Style = defaultStyle
    private var backgroundChoice: BackgroundChoice = .auto
    private var background: ResolvedBackground?
    private var asset: AVAsset?
    private var outputPool: CVPixelBufferPool?
    private var lastInput: CVPixelBuffer?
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

    public func load(_ url: URL) async {
        pause()
        error = nil
        let asset = AVURLAsset(url: url)
        do {
            guard let track = try await asset.loadTracks(withMediaType: .video).first else {
                error = "no video track"
                return
            }
            let info = try await VideoInfo.load(track)
            self.asset = asset
            self.background = try await BackgroundResolver.resolve(backgroundChoice, asset: asset, duration: info.duration)
            let poster = try await BackgroundResolver.thumbnail(asset, duration: info.duration)
            self.poster = poster
            let (top, bottom) = paletteColors(poster)
            self.palette = [top, bottom]
            if let track = try await asset.loadTracks(withMediaType: .video).first {
                let (size, transform) = try await track.load(.naturalSize, .preferredTransform)
                let shown = size.applying(transform)
                self.videoSize = CGSize(width: abs(shown.width), height: abs(shown.height))
            }
            self.filmstrip = []
            Task { self.filmstrip = await Self.makeFilmstrip(asset, duration: info.duration) }
            let item = AVPlayerItem(asset: asset)
            let output = AVPlayerItemVideoOutput(pixelBufferAttributes: ioSurfaceBGRAAttributes)
            item.add(output)
            if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
            endObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.loopToStart() }
            }
            self.info = info
            self.videoOutput = output
            self.player = AVPlayer(playerItem: item)
            self.duration = info.duration
            self.trimStart = 0
            self.trimEnd = info.duration
            self.lastInput = nil
            self.time = 0
            try makeRenderer()
            play()
        } catch {
            self.error = "\(error)"
        }
    }

    public func setBackground(_ choice: BackgroundChoice) async {
        backgroundChoice = choice
        guard let asset, let info else { return }
        do {
            background = try await BackgroundResolver.resolve(choice, asset: asset, duration: info.duration)
            try makeRenderer()
            renderCurrent()
        } catch {
            self.error = "\(error)"
        }
    }

    public func setMotion(_ preset: MotionPreset) {
        motion = preset
        renderer?.setPreset(preset: preset)
        renderCurrent()
    }

    /// Live style change: no renderer rebuild, so sliders stay smooth.
    public func setStyle(_ newStyle: Style) {
        style = newStyle
        renderer?.setStyle(style: newStyle)
        renderCurrent()
    }

    private func makeRenderer() throws {
        guard let info else { return }
        var settings = defaultRenderSettings(width: UInt32(width), height: UInt32(height), screenAspect: info.displayAspect)
        settings.inputQuarterTurns = info.quarterTurns
        settings.preset = motion
        background?.apply(to: &settings)
        settings.style = style
        renderer = try FrameRenderer(settings: settings)
    }

    public func play() {
        guard let player else { return }
        if time >= trimEnd - 0.05 || time < trimStart { seek(to: trimStart) }
        player.play()
        isPlaying = true
    }

    public func pause() {
        player?.pause()
        isPlaying = false
    }

    public func togglePlay() { isPlaying ? pause() : play() }

    public func seek(to seconds: Double) {
        time = max(0, min(seconds, duration))
        player?.seek(to: CMTime(seconds: time, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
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
        if time < s || time > e { seek(to: s) }
        return (s, e)
    }

    private func loopToStart() {
        seek(to: trimStart)
        if isPlaying { player?.play() }
    }

    /// Called once per display refresh.
    func tick() {
        guard let player, let item = player.currentItem else { return }
        if isPlaying {
            time = item.currentTime().seconds
            if time >= trimEnd { loopToStart() }
        }
        renderCurrent()
    }

    private func renderCurrent() {
        guard let renderer, let videoOutput, let pool = outputPool, let item = player?.currentItem else { return }
        let itemTime = item.currentTime()
        if videoOutput.hasNewPixelBuffer(forItemTime: itemTime),
           let pb = videoOutput.copyPixelBuffer(forItemTime: itemTime, itemTimeForDisplay: nil) {
            lastInput = pb
        }
        guard let input = lastInput else { return }
        var out: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out) == kCVReturnSuccess, let out else { return }
        let start = CACurrentMediaTime()
        do {
            try renderer.renderFrame(t: max(0, time - trimStart), inputSurface: ioSurfacePointer(input), outputSurface: ioSurfacePointer(out))
        } catch {
            self.error = "\(error)"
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
    static func makeFilmstrip(_ asset: AVAsset, duration: Double, count: Int = 14) async -> [CGImage] {
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 120, height: 120)
        gen.requestedTimeToleranceBefore = CMTime(seconds: 0.2, preferredTimescale: 600)
        gen.requestedTimeToleranceAfter = CMTime(seconds: 0.2, preferredTimescale: 600)
        var out: [CGImage] = []
        for i in 0..<count {
            let t = CMTime(seconds: duration * (Double(i) + 0.5) / Double(count), preferredTimescale: 600)
            if let img = try? await gen.image(at: t).image { out.append(img) }
        }
        return out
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

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        link?.invalidate()
        link = nil
        guard window != nil else { return }
        let link = displayLink(target: self, selector: #selector(step))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func step(_ link: CADisplayLink) {
        MainActor.assumeIsolated { controller?.tick() }
    }
}

public struct PreviewView: NSViewRepresentable {
    @ObservedObject var controller: PreviewController

    public init(controller: PreviewController) { self.controller = controller }

    public func makeNSView(context: Context) -> NSView {
        let view = PreviewNSView(frame: .zero)
        view.controller = controller
        controller.layer.frame = view.bounds
        controller.layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        view.layer?.addSublayer(controller.layer)
        return view
    }

    public func updateNSView(_ nsView: NSView, context: Context) {}
}
