import AnimatorBindings
import AnimatorKit
import AppKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct DemoAnimatorApp: App {
    init() {
        // Launched from SwiftPM without a bundle: make it a regular foreground app with a window.
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    var body: some Scene {
        WindowGroup("Demo Animator") { ContentView().frame(minWidth: 720, minHeight: 600) }
    }
}

@MainActor
final class ExportModel: ObservableObject {
    @Published var input: URL?
    @Published var preset: OutputPreset = .uhd4k
    @Published var codec: OutputCodec = .hevc
    @Published var motion: MotionPreset = .tiltSlide
    @Published var aspect: OutputAspect = .landscape
    @Published var bgKind = "auto"
    @Published var color1 = Color(red: 0.36, green: 0.42, blue: 0.98)
    @Published var color2 = Color(red: 0.09, green: 0.07, blue: 0.25)
    @Published var bgImage: URL?
    @Published var style: Style = defaultStyle
    @Published var trimStart: Double = 0
    @Published var trimEnd: Double? = nil

    var background: BackgroundChoice {
        switch bgKind {
        case "gradient": return .gradient(top: rgb(color1), bottom: rgb(color2))
        case "solid": return .solid(rgb(color1))
        case "image": return bgImage.map { .image($0) } ?? .auto
        case "blur": return .blurredVideo
        default: return .auto
        }
    }

    private func rgb(_ c: Color) -> Rgb {
        let n = NSColor(c).usingColorSpace(.sRGB) ?? .white
        return Rgb(r: Float(n.redComponent), g: Float(n.greenComponent), b: Float(n.blueComponent))
    }

    func pickImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK { bgImage = panel.url }
    }
    @Published var progress = 0.0
    @Published var running = false
    @Published var status = "Pick a screen recording (MOV or MP4)."
    @Published var output: URL?

    func pick() -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie, .mpeg4Movie, .quickTimeMovie]
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return url
    }

    func export() {
        guard let input else { return }
        let out = input.deletingPathExtension()
            .appendingPathExtension("\(aspect.rawValue.replacingOccurrences(of: ":", with: "x"))-\(preset.rawValue)-\(codec.rawValue).demo.mp4")
        var options = ExportOptions()
        options.preset = preset
        options.codec = codec
        options.motion = motion
        options.aspect = aspect
        options.background = background
        options.style = style
        options.start = trimStart
        options.end = trimEnd
        if aspect.isAppStore { // App Store previews: at most 30 fps, H.264
            options.fps = 30
            options.codec = .h264
        }
        running = true
        progress = 0
        output = nil
        status = "Exporting…"
        let start = Date()
        Task {
            do {
                let stats = try await Exporter().export(input: input, output: out, options: options) { p in
                    Task { @MainActor in self.progress = p }
                }
                status = String(format: "Done in %.1f s (%.0f fps). %@", Date().timeIntervalSince(start),
                                Double(stats.frames) / stats.wallSeconds, out.lastPathComponent)
                output = out
            } catch {
                status = "Export failed: \(error)"
            }
            running = false
        }
    }
}

struct StyleSlider: View {
    let label: String
    @Binding var value: Float
    let range: ClosedRange<Float>

    var body: some View {
        HStack {
            Text(label).frame(width: 110, alignment: .leading)
            Slider(value: $value, in: range).frame(width: 150)
            Text(String(format: range.upperBound > 10 ? "%.0f°" : "%.2f", value))
                .font(.system(.caption, design: .monospaced)).frame(width: 40, alignment: .trailing)
        }
    }
}

struct ContentView: View {
    @StateObject private var model = ExportModel()
    @StateObject private var preview = PreviewController()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PreviewView(controller: preview)
                .aspectRatio(CGFloat(preview.width) / CGFloat(preview.height), contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: 520)
                .clipShape(RoundedRectangle(cornerRadius: 8))

            HStack(spacing: 10) {
                Button {
                    preview.togglePlay()
                } label: {
                    Image(systemName: preview.isPlaying ? "pause.fill" : "play.fill").frame(width: 16)
                }
                .keyboardShortcut(.space, modifiers: [])
                .disabled(model.input == nil)
                Slider(value: Binding(get: { preview.time }, set: { preview.pause(); preview.seek(to: $0) }),
                       in: 0...max(preview.duration, 0.01))
                    .disabled(model.input == nil)
                Text(String(format: "%5.2f / %.2f s", preview.time, preview.duration))
                    .font(.system(.caption, design: .monospaced))
                Text(String(format: "%.1f ms", preview.renderMs))
                    .font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                    .help("GPU render time per preview frame")
            }

            HStack(spacing: 10) {
                Text("Trim").frame(width: 34, alignment: .leading)
                Button("Set In") { applyTrim(preview.setTrim(start: preview.time)) }
                    .keyboardShortcut("i", modifiers: [])
                Text(String(format: "%.2f s", preview.trimStart)).font(.system(.caption, design: .monospaced))
                Text("→")
                Text(String(format: "%.2f s", preview.trimEnd)).font(.system(.caption, design: .monospaced))
                Button("Set Out") { applyTrim(preview.setTrim(end: preview.time)) }
                    .keyboardShortcut("o", modifiers: [])
                Button("Clear") { applyTrim(preview.setTrim(start: 0, end: preview.duration)) }
                Spacer()
                Text(String(format: "Length %.2f s", preview.trimEnd - preview.trimStart))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .disabled(model.input == nil)

            Divider()

            HStack {
                Button("Choose Video…") {
                    if let url = model.pick() { open(url) }
                }
                .disabled(model.running)
                Text(model.input?.lastPathComponent ?? "No file").foregroundStyle(.secondary).lineLimit(1)
            }
            HStack {
                Picker("Motion", selection: $model.motion) {
                    ForEach(motionPresets, id: \.name) { Text($0.name).tag($0.preset) }
                }
                .frame(maxWidth: 260)
                .onChange(of: model.motion) { _, new in preview.setMotion(new) }
                Picker("Aspect", selection: $model.aspect) {
                    ForEach(OutputAspect.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .frame(maxWidth: 260)
                .onChange(of: model.aspect) { _, new in preview.setAspect(new) }
            }
            HStack {
                Picker("Background", selection: $model.bgKind) {
                    Text("Auto (from video)").tag("auto")
                    Text("Gradient").tag("gradient")
                    Text("Solid").tag("solid")
                    Text("Image").tag("image")
                    Text("Blurred video").tag("blur")
                }
                .frame(maxWidth: 260)
                if model.bgKind == "gradient" || model.bgKind == "solid" {
                    ColorPicker("", selection: $model.color1).labelsHidden()
                }
                if model.bgKind == "gradient" {
                    ColorPicker("", selection: $model.color2).labelsHidden()
                }
                if model.bgKind == "image" {
                    Button(model.bgImage?.lastPathComponent ?? "Choose Image…") { model.pickImage() }
                }
            }
            .onChange(of: model.background) { _, new in Task { await preview.setBackground(new) } }
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
                GridRow {
                    StyleSlider(label: "Corners", value: $model.style.cornerRadius, range: 0...1)
                    StyleSlider(label: "Device size", value: $model.style.deviceScale, range: 0.4...0.95)
                }
                GridRow {
                    StyleSlider(label: "Shadow softness", value: $model.style.shadowSoftness, range: 0...1)
                    StyleSlider(label: "Shadow opacity", value: $model.style.shadowOpacity, range: 0...1)
                }
                GridRow {
                    StyleSlider(label: "Light angle", value: $model.style.lightAngleDeg, range: -180...180)
                    Button("Reset style") { model.style = defaultStyle }
                }
            }
            .onChange(of: model.style) { _, new in preview.setStyle(new) }
            HStack {
                Picker("Resolution", selection: $model.preset) {
                    ForEach(OutputPreset.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .frame(maxWidth: 220)
                Picker("Codec", selection: $model.codec) {
                    ForEach(OutputCodec.allCases, id: \.self) { Text($0.rawValue.uppercased()).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 200)
            }
            ProgressView(value: model.progress)
            HStack {
                Text(preview.error ?? model.status).font(.callout).textSelection(.enabled)
                Spacer()
                if let out = model.output {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([out]) }
                }
                Button("Export") { model.export() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.input == nil || model.running)
            }
        }
        .padding(16)
        .onAppear {
            if let m = ProcessInfo.processInfo.environment["DEMO_ANIMATOR_PRESET"],
               let found = motionPresets.first(where: { $0.name == m }) {
                model.motion = found.preset
                preview.setMotion(found.preset)
            }
            if let t = ProcessInfo.processInfo.environment["DEMO_ANIMATOR_TRIM"] {
                // "start,end" in seconds; applied once the video has loaded.
                let parts = t.split(separator: ",").compactMap { Double($0) }
                if parts.count == 2 {
                    Task {
                        while preview.duration == 0 { try? await Task.sleep(for: .milliseconds(50)) }
                        applyTrim(preview.setTrim(start: parts[0], end: parts[1]))
                    }
                }
            }
            if let c = ProcessInfo.processInfo.environment["DEMO_ANIMATOR_CORNER"], let v = Float(c) {
                model.style.cornerRadius = v
            }
            if let b = ProcessInfo.processInfo.environment["DEMO_ANIMATOR_BG"] {
                model.bgKind = b
            }
            if let a = ProcessInfo.processInfo.environment["DEMO_ANIMATOR_ASPECT"], let found = OutputAspect(rawValue: a) {
                model.aspect = found
                preview.setAspect(found)
            }
        }
        .task {
            // Optional file path argument, handy for testing: DemoAnimatorApp clip.mp4
            if let path = CommandLine.arguments.dropFirst().first(where: { !$0.hasPrefix("-") }) {
                open(URL(fileURLWithPath: path))
            }
            // Debug: DEMO_ANIMATOR_SNAPSHOT=/path/prefix saves preview frames and logs playback rate.
            if let prefix = ProcessInfo.processInfo.environment["DEMO_ANIMATOR_SNAPSHOT"] {
                try? await Task.sleep(for: .seconds(3))
                let f0 = preview.framesRendered, t0 = preview.time
                try? preview.writeSnapshot(to: URL(fileURLWithPath: prefix + "-a.png"))
                try? await Task.sleep(for: .seconds(2))
                try? preview.writeSnapshot(to: URL(fileURLWithPath: prefix + "-b.png"))
                print(String(format: "preview: %.0f frames/s, time %.2f -> %.2f s, render %.2f ms, playing %@, error %@",
                             Double(preview.framesRendered - f0) / 2, t0, preview.time, preview.renderMs,
                             preview.isPlaying ? "yes" : "no", preview.error ?? "none"))
                fflush(stdout)
            }
        }
    }

    private func applyTrim(_ trim: (Double, Double)) {
        model.trimStart = trim.0
        model.trimEnd = trim.1 >= preview.duration - 0.001 ? nil : trim.1
    }

    private func open(_ url: URL) {
        model.trimStart = 0
        model.trimEnd = nil
        model.input = url
        model.status = url.lastPathComponent
        Task { await preview.load(url) }
    }
}
