import AVFoundation
import AnimatorKit
import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum BackgroundMode: String, CaseIterable, Identifiable {
    case auto, gradient, solid, image, blur
    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: return "Automatic"
        case .gradient: return "Gradient"
        case .solid: return "Solid Colour"
        case .image: return "Image"
        case .blur: return "Blurred Video"
        }
    }
}

enum ExportState: Equatable {
    case idle
    case running(progress: Double, remaining: Double?)
    case done(URL, seconds: Double)
    case failed(String)
}

/// Everything the window shows and edits. Changes push straight into the live preview.
@MainActor
final class AppModel: ObservableObject {
    let preview = PreviewController()
    let thumbnails = ThumbnailRenderer()

    @Published private(set) var input: URL?
    @Published var motion: MotionPreset = .tiltSlide { didSet { preview.setMotion(motion) } }
    @Published var aspect: OutputAspect = .landscape { didSet { preview.setAspect(aspect) } }
    @Published var backgroundMode: BackgroundMode = .auto { didSet { pushBackground() } }
    @Published var color1 = Color(red: 0.36, green: 0.42, blue: 0.98) { didSet { pushBackground() } }
    @Published var color2 = Color(red: 0.09, green: 0.07, blue: 0.25) { didSet { pushBackground() } }
    @Published var backgroundImage: URL? { didSet { pushBackground() } }
    @Published var style: Style = defaultStyle {
        didSet {
            preview.setStyle(style)
            refreshThumbnails()
        }
    }
    /// "0:15.00 · 1206×2622", set once the video has loaded.
    @Published private(set) var videoSummary = ""
    @Published var showInspector = true
    @Published var showExport = false

    // Export settings.
    @Published var outputKind: OutputKind = .mp4 { didSet { exportURL = nil } }
    @Published var gifFPS = 20
    @Published var gifWidth = 800
    /// PNG: true captures the frame at the playhead instead of the final pose.
    @Published var stillAtPlayhead = false
    @Published var codec: OutputCodec = .hevc
    @Published var tenBit = false
    @Published var quality: OutputPreset = .uhd4k
    @Published var fps = 60
    @Published var exportURL: URL?
    @Published private(set) var exportState: ExportState = .idle
    private var exporter: Exporter?

    init() {
        thumbnails.configure(poster: nil, palette: [], style: style)
    }

    var fileName: String { input?.deletingPathExtension().lastPathComponent ?? "Demo Animator" }
    var currentPreset: MotionPresetInfo { motionPresets.first { $0.preset == motion } ?? motionPresets[0] }

    var background: BackgroundChoice {
        switch backgroundMode {
        case .auto: return .auto
        case .gradient: return .gradient(top: rgb(color1), bottom: rgb(color2))
        case .solid: return .solid(rgb(color1))
        case .image: return backgroundImage.map { .image($0) } ?? .auto
        case .blur: return .blurredVideo
        }
    }

    func outputSize() -> (width: Int, height: Int) {
        if outputKind == .gif {
            let full = aspect.size(.hd1080)
            let w = min(gifWidth, full.width)
            return (w, Int((Double(w) * Double(full.height) / Double(full.width) / 2).rounded()) * 2)
        }
        return aspect.size(quality)
    }

    /// Rough output size from the encoder bitrate.
    func estimatedBytes() -> Double {
        let (w, h) = outputSize()
        let seconds = max(0, preview.trimEnd - preview.trimStart)
        switch outputKind {
        case .png: return Double(w * h) * 1.2
        case .gif: return min(15_000_000, Double(w * h * gifFPS) * seconds * 0.18)
        case .mp4: break
        }
        let bpp = codec == .hevc ? 0.08 : 0.14
        return Double(w * h * fps) * bpp * seconds / 8
    }

    // MARK: Files

    func chooseVideo() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie, .mpeg4Movie, .quickTimeMovie, .png, .jpeg, .heic, .image]
        panel.message = "Choose a screen recording or a screenshot"
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }

    func chooseBackgroundImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK, let url = panel.url {
            backgroundImage = url
            backgroundMode = .image
        }
    }

    func open(_ url: URL) {
        input = url
        exportURL = nil
        exportState = .idle
        NSDocumentController.shared.noteNewRecentDocumentURL(url)
        videoSummary = ""
        Task {
            await preview.load(url)
            let s = preview.videoSize
            let size = s == .zero ? "" : " · \(Int(s.width))×\(Int(s.height))"
            videoSummary = (preview.isStill ? "Screenshot" : formatTime(preview.duration)) + size + " · " + preview.deviceName
            refreshThumbnails()
        }
    }

    func usePaletteAsGradient() {
        guard preview.palette.count == 2 else { return }
        color1 = color(preview.palette[0])
        color2 = color(preview.palette[1])
        backgroundMode = .gradient
    }

    private func pushBackground() {
        let choice = background
        Task { await preview.setBackground(choice) }
    }

    private var thumbnailTask: Task<Void, Never>?
    private func refreshThumbnails() {
        thumbnailTask?.cancel()
        thumbnailTask = Task {
            try? await Task.sleep(for: .milliseconds(150)) // coalesce slider drags
            guard !Task.isCancelled else { return }
            thumbnails.configure(poster: preview.poster, palette: preview.palette, style: style)
        }
    }

    // MARK: Export

    func defaultExportURL() -> URL {
        let base = input?.deletingLastPathComponent() ?? FileManager.default.homeDirectoryForCurrentUser
        let (w, h) = outputSize()
        return base.appendingPathComponent("\(fileName) \(w)x\(h).\(outputKind.rawValue)")
    }

    func chooseExportURL() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [outputKind == .gif ? .gif : outputKind == .png ? .png : .mpeg4Movie]
        panel.nameFieldStringValue = (exportURL ?? defaultExportURL()).lastPathComponent
        panel.directoryURL = (exportURL ?? defaultExportURL()).deletingLastPathComponent()
        if panel.runModal() == .OK, let url = panel.url { exportURL = url }
    }

    func startExport() {
        guard let input else { return }
        let out = exportURL ?? defaultExportURL()
        var options = ExportOptions()
        options.preset = quality
        options.aspect = aspect
        options.codec = codec
        options.tenBit = tenBit
        options.fps = fps
        options.motion = motion
        options.background = background
        options.style = style
        options.start = preview.trimStart
        options.end = preview.trimEnd
        options.kind = outputKind
        options.gifFPS = gifFPS
        options.gifWidth = gifWidth
        if stillAtPlayhead { options.stillTime = max(0, preview.time - preview.trimStart) }
        if preview.isStill { options.stillDuration = preview.duration }
        let exporter = Exporter()
        self.exporter = exporter
        exportState = .running(progress: 0, remaining: nil)
        preview.pause()
        let started = Date()
        Task {
            do {
                let stats = try await exporter.export(input: input, output: out, options: options) { p in
                    Task { @MainActor in
                        guard case .running = self.exportState else { return }
                        let elapsed = Date().timeIntervalSince(started)
                        let remaining = p > 0.05 ? elapsed / p * (1 - p) : nil
                        self.exportState = .running(progress: p, remaining: remaining)
                    }
                }
                exportState = .done(out, seconds: stats.wallSeconds)
            } catch ExportError.cancelled {
                exportState = .idle
            } catch {
                exportState = .failed("\(error)")
            }
            self.exporter = nil
        }
    }

    func cancelExport() { exporter?.cancel() }
    func resetExport() { exportState = .idle }

    // MARK: Colour helpers

    private func rgb(_ c: Color) -> Rgb {
        let n = NSColor(c).usingColorSpace(.sRGB) ?? .white
        return Rgb(r: Float(n.redComponent), g: Float(n.greenComponent), b: Float(n.blueComponent))
    }

    func color(_ c: Rgb) -> Color {
        Color(.sRGB, red: Double(c.r), green: Double(c.g), blue: Double(c.b))
    }
}

func formatTime(_ t: Double) -> String {
    let t = max(0, t)
    let m = Int(t) / 60
    return String(format: "%d:%05.2f", m, t - Double(m * 60))
}
