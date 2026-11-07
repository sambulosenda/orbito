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
    @Published var codec: OutputCodec = .hevc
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

    func outputSize() -> (width: Int, height: Int) { aspect.size(quality) }

    /// Rough output size from the encoder bitrate.
    func estimatedBytes() -> Double {
        let (w, h) = outputSize()
        let bpp = codec == .hevc ? 0.08 : 0.14
        let seconds = max(0, preview.trimEnd - preview.trimStart)
        return Double(w * h * fps) * bpp * seconds / 8
    }

    // MARK: Files

    func chooseVideo() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie, .mpeg4Movie, .quickTimeMovie]
        panel.message = "Choose a screen recording"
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
            videoSummary = formatTime(preview.duration) + (s == .zero ? "" : " · \(Int(s.width))×\(Int(s.height))")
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
        return base.appendingPathComponent("\(fileName) \(w)x\(h).mp4")
    }

    func chooseExportURL() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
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
        options.fps = fps
        options.motion = motion
        options.background = background
        options.style = style
        options.start = preview.trimStart
        options.end = preview.trimEnd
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
