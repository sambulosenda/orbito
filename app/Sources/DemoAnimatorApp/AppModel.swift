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
    @Published var audio = AudioSettings() { didSet { preview.setAudio(audio) } }
    @Published var titles: [Title] = [] { didSet { pushTitles() } }
    @Published var cards = CardSettings() { didSet { pushTitles() } }
    @Published var selectedTitle: UUID?
    @Published var shots: [CameraShot] = [] { didSet { preview.setCameraShots(shots) } }
    @Published var selectedShot: UUID?
    /// While on, dragging on the preview draws the area for a Zoom to Area move.
    @Published var drawingZoom = false
    /// While on, dragging on the preview draws an area to blur.
    @Published var drawingCensor = false
    @Published var crop = CropSettings() { didSet { preview.setCrop(crop) } }
    /// Blurred areas, in recording time.
    @Published var censors: [Censor] = [] { didSet { pushCensors() } }
    @Published var selectedCensor: UUID?
    @Published private(set) var scanningPrivacy = false
    @Published private(set) var privacyStatus = ""
    /// When redrawing, the zoom move to update (nil: add a new one).
    var redrawShot: UUID?
    /// Touches in recording time; shown on the edited timeline via `editedTouches`.
    @Published private(set) var touches = TouchSet() { didSet { preview.setTouches(editedTouches) } }
    /// Cuts, speed changes and freezes (nil: the recording as is).
    @Published private(set) var edits: EditList?
    private var sourceDuration: Double = 0
    var editedTouches: TouchSet { edits.map { $0.remap(touches) } ?? touches }
    @Published private(set) var detectingTaps = false
    @Published private(set) var tapStatus = ""
    /// While on, clicking the preview adds a tap at the playhead.
    @Published var addingTaps = false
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
        touches = TouchSet()
        edits = nil
        censors = []
        privacyStatus = ""
        addingTaps = false
        Task {
            await preview.load(url)
            sourceDuration = preview.duration
            if !preview.isStill { detectTaps() }
            updateSummary()
            refreshThumbnails()
        }
    }

    // MARK: Taps

    var tapTimes: [Double] { editedTouches.tracks.map(\.begin) }

    /// Edited-timeline time of a recording time (for jumping to a tap).
    func editedTime(ofSource t: Double) -> Double? { edits.map { $0.editedTime(ofSource: t) } ?? t }

    // MARK: Edits

    private var workingEdits: EditList { edits ?? EditList(duration: sourceDuration) }

    /// Segments for the timeline: start, length and a badge ("2×", "Freeze").
    var clipSegments: [(start: Double, duration: Double, label: String?)] {
        guard let edits else { return [] }
        return zip(edits.segments, edits.starts).map { s, start in
            let label: String? = s.freeze ? "Freeze" : s.speed != 1 ? String(format: s.speed < 1 ? "%.2g×" : "%g×", s.speed) : nil
            return (start, s.duration, label)
        }
    }

    var canEdit: Bool { input != nil && !preview.isStill && sourceDuration > 0 }
    var hasEdits: Bool { edits != nil }
    var canDeleteClip: Bool { (edits?.segments.count ?? 1) > 1 }

    private func apply(_ new: EditList) {
        let identity = new.isIdentity(sourceDuration: sourceDuration)
        edits = identity ? nil : new
        guard let input else { return }
        let target = edits
        Task {
            await preview.load(input, edits: target)
            preview.setTouches(editedTouches)
            pushCensors()
            updateSummary()
        }
    }

    func splitAtPlayhead() {
        var e = workingEdits
        if e.split(at: preview.time) { apply(e) } else { NSSound.beep() }
    }

    func deleteClipAtPlayhead() {
        var e = workingEdits
        guard let i = e.segmentIndex(at: preview.time), e.segments.count > 1 else { NSSound.beep(); return }
        e.delete(segment: i)
        apply(e)
    }

    /// Removes the trimmed-in range [in, out) from the middle of the video.
    func cutTrimmedRange() {
        var e = workingEdits
        e.cut(from: preview.trimStart, to: preview.trimEnd)
        apply(e)
    }

    func setClipSpeed(_ speed: Double) {
        var e = workingEdits
        guard let i = e.segmentIndex(at: preview.time), !e.segments[i].freeze else { NSSound.beep(); return }
        e.setSpeed(speed, segment: i)
        apply(e)
    }

    var speedAtPlayhead: Double? {
        guard let e = edits, let i = e.segmentIndex(at: preview.time) else { return edits == nil ? 1 : nil }
        return e.segments[i].freeze ? nil : e.segments[i].speed
    }

    func freezeAtPlayhead(seconds: Double) {
        var e = workingEdits
        e.freeze(at: preview.time, seconds: seconds)
        apply(e)
    }

    func resetEdits() { apply(EditList(duration: sourceDuration)) }

    func detectTaps() {
        guard let input, !preview.isStill else { return }
        detectingTaps = true
        tapStatus = "Looking for taps…"
        Task {
            do {
                let found = try await TouchDetection.detect(input)
                guard self.input == input else { return }
                if touches.source == .manual || touches.source == .imported, found.isEmpty {
                    tapStatus = "No recorded touch indicators found"
                } else {
                    touches = found
                    style.hideIndicators = !found.isEmpty
                    tapStatus = found.isEmpty ? "No recorded touch indicators found" : ""
                }
            } catch {
                tapStatus = "Tap detection failed: \(error)"
            }
            detectingTaps = false
        }
    }

    func importTapLog() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.message = "Choose a JSON tap log: [{\"t\": 1.2, \"x\": 0.5, \"y\": 0.4, \"phase\": \"began\"}, …]"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            touches = try TouchImport.load(url, videoSize: preview.videoSize)
            style.hideIndicators = false
            tapStatus = ""
        } catch {
            tapStatus = "\(error)"
        }
    }

    /// Adds a tap where the preview was clicked (x, y in 0..1 of the preview), at the playhead.
    func addTap(previewX: Double, previewY: Double) {
        guard let p = preview.screenPoint(x: previewX, y: previewY) else {
            NSSound.beep()
            return
        }
        var set = touches
        let sourceTime = edits?.sourceTime(at: preview.time) ?? preview.time
        set.tracks.append(TouchSet.tap(at: sourceTime, x: p.x, y: p.y))
        set.tracks.sort { $0.begin < $1.begin }
        if set.source == .none { set.source = .manual }
        touches = set
    }

    func removeTap(at index: Int) {
        var set = touches
        guard set.tracks.indices.contains(index) else { return }
        set.tracks.remove(at: index)
        if set.tracks.isEmpty { set = TouchSet() }
        touches = set
    }

    func clearTaps() { touches = TouchSet() }

    // MARK: Camera moves

    func addShot(_ kind: CameraMoveKind) {
        if kind == .zoomToArea {
            redrawShot = nil
            drawingZoom = true
            addingTaps = false
            return
        }
        var s = CameraShot(kind: kind, start: max(0, preview.time - preview.trimStart))
        s.duration = min(3.5, max(1, preview.trimEnd - preview.trimStart - s.start))
        shots.append(s)
        selectedShot = s.id
    }

    func redrawZoom(_ id: UUID) {
        redrawShot = id
        drawingZoom = true
        addingTaps = false
    }

    /// Finishes drawing: corners are 0..1 of the preview. Returns false if the drag missed the screen.
    @discardableResult
    func finishZoomArea(from a: CGPoint, to b: CGPoint) -> Bool {
        if drawingCensor { return finishCensorArea(from: a, to: b) }
        drawingZoom = false
        guard abs(a.x - b.x) > 0.01, abs(a.y - b.y) > 0.01,
              let p = preview.screenPoint(x: min(a.x, b.x), y: min(a.y, b.y)),
              let q = preview.screenPoint(x: max(a.x, b.x), y: max(a.y, b.y)) else {
            NSSound.beep()
            return false
        }
        let rect = [min(p.x, q.x), min(p.y, q.y), abs(q.x - p.x), abs(q.y - p.y)]
        if let id = redrawShot, let i = shots.firstIndex(where: { $0.id == id }) {
            shots[i].rect = rect
        } else {
            var s = CameraShot(kind: .zoomToArea, start: max(0, preview.time - preview.trimStart))
            s.duration = min(3, max(1, preview.trimEnd - preview.trimStart - s.start))
            s.rect = rect
            shots.append(s)
            selectedShot = s.id
        }
        redrawShot = nil
        return true
    }

    // MARK: Privacy

    private func pushCensors() { preview.setCensors(censorRegions(censors, edits: edits)) }

    func drawCensor() {
        drawingCensor = true
        drawingZoom = false
        addingTaps = false
    }

    @discardableResult
    func finishCensorArea(from a: CGPoint, to b: CGPoint) -> Bool {
        drawingCensor = false
        guard abs(a.x - b.x) > 0.005, abs(a.y - b.y) > 0.005,
              let p = preview.screenPoint(x: min(a.x, b.x), y: min(a.y, b.y)),
              let q = preview.screenPoint(x: max(a.x, b.x), y: max(a.y, b.y)) else {
            NSSound.beep()
            return false
        }
        let rect = [min(p.x, q.x), min(p.y, q.y), abs(q.x - p.x), abs(q.y - p.y)]
        let t = edits?.sourceTime(at: preview.time) ?? preview.time
        let c = Censor(rect: rect, start: t, end: t + 3, label: "Area", wholeVideo: true)
        censors.append(c)
        selectedCensor = c.id
        return true
    }

    func findPrivateInfo() {
        guard let input else { return }
        scanningPrivacy = true
        privacyStatus = "Reading the screen…"
        Task {
            do {
                let found = try await PrivacyScan.scan(input)
                guard self.input == input else { return }
                censors.removeAll { $0.label != "Area" }
                censors += found
                let kinds = Set(found.map(\.label)).sorted().joined(separator: ", ")
                privacyStatus = found.isEmpty ? "Nothing private found" : "Blurred \(kinds.lowercased())"
            } catch {
                privacyStatus = "Couldn't read the screen: \(error)"
            }
            scanningPrivacy = false
        }
    }

    func removeCensor(_ id: UUID) {
        censors.removeAll { $0.id == id }
        if selectedCensor == id { selectedCensor = nil }
    }

    func removeShot(_ id: UUID) {
        shots.removeAll { $0.id == id }
        if selectedShot == id { selectedShot = nil }
    }

    /// Spans on the timeline (edited time).
    var shotSpans: [(start: Double, end: Double, selected: Bool)] {
        shots.map { (preview.trimStart + $0.start, preview.trimStart + $0.start + $0.duration, $0.id == selectedShot) }
    }

    private func pushTitles() { preview.setTitles(titles, cards: cards) }

    /// Adds a title at the playhead and selects it.
    func addTitle() {
        var t = Title()
        t.start = max(0, preview.time - preview.trimStart)
        t.duration = min(3, max(1, preview.trimEnd - preview.trimStart - t.start))
        titles.append(t)
        selectedTitle = t.id
    }

    func removeTitle(_ id: UUID) {
        titles.removeAll { $0.id == id }
        if selectedTitle == id { selectedTitle = nil }
    }

    func chooseLogo() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.message = "Choose a logo or app icon"
        if panel.runModal() == .OK, let url = panel.url { cards.logo = url }
    }

    func chooseMusic() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio, .mp3, .mpeg4Audio, .wav, .aiff]
        panel.message = "Choose a music track"
        if panel.runModal() == .OK, let url = panel.url { audio.music = url }
    }

    private func updateSummary() {
        let s = preview.videoSize
        let size = s == .zero ? "" : " · \(Int(s.width))×\(Int(s.height))"
        let length = preview.isStill ? "Screenshot" : formatTime(preview.duration) + (edits == nil ? "" : " edited")
        videoSummary = length + size + " · " + preview.deviceName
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
        options.touches = editedTouches
        options.edits = edits
        options.audio = audio
        options.titles = titles
        options.cameraShots = shots
        options.crop = crop
        options.censors = censorRegions(censors, edits: edits)
        options.cards = cards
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

    func rgbColor(_ c: Color) -> Rgb { rgb(c) }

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
