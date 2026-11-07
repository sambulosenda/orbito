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
        WindowGroup("Demo Animator") { ExportView().frame(minWidth: 460, minHeight: 260) }
            .windowResizability(.contentSize)
    }
}

@MainActor
final class ExportModel: ObservableObject {
    @Published var input: URL?
    @Published var preset: OutputPreset = .uhd4k
    @Published var codec: OutputCodec = .hevc
    @Published var progress = 0.0
    @Published var running = false
    @Published var status = "Pick a screen recording (MOV or MP4)."
    @Published var output: URL?

    func pick() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie, .mpeg4Movie, .quickTimeMovie]
        if panel.runModal() == .OK, let url = panel.url {
            input = url
            status = url.lastPathComponent
        }
    }

    func export() {
        guard let input else { return }
        let out = input.deletingPathExtension()
            .appendingPathExtension("\(preset.rawValue)-\(codec.rawValue).demo.mp4")
        var options = ExportOptions()
        options.preset = preset
        options.codec = codec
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

struct ExportView: View {
    @StateObject private var model = ExportModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button("Choose Video…") { model.pick() }.disabled(model.running)
                Text(model.input?.lastPathComponent ?? "No file").foregroundStyle(.secondary).lineLimit(1)
            }
            Picker("Resolution", selection: $model.preset) {
                ForEach(OutputPreset.allCases, id: \.self) { Text($0.rawValue + " · 60 fps").tag($0) }
            }
            Picker("Codec", selection: $model.codec) {
                ForEach(OutputCodec.allCases, id: \.self) { Text($0.rawValue.uppercased()).tag($0) }
            }
            .pickerStyle(.segmented)
            ProgressView(value: model.progress)
            Text(model.status).font(.callout).textSelection(.enabled)
            HStack {
                Spacer()
                if let out = model.output {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([out]) }
                }
                Button("Export") { model.export() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.input == nil || model.running)
            }
        }
        .padding(20)
    }
}
