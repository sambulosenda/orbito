import AnimatorKit
import SwiftUI

struct ExportSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 4)

            Form {
                Section {
                    Picker("Export as", selection: $model.outputKind) {
                        Text("Video").tag(OutputKind.mp4)
                        Text("GIF").tag(OutputKind.gif)
                        Text("Image").tag(OutputKind.png)
                    }
                    .pickerStyle(.segmented)
                    switch model.outputKind {
                    case .mp4:
                        Picker("Codec", selection: $model.codec) {
                            Text("HEVC (H.265)").tag(OutputCodec.hevc)
                            Text("H.264").tag(OutputCodec.h264)
                        }
                        if model.codec == .hevc && !model.aspect.isAppStore {
                            Toggle("10-bit colour", isOn: $model.tenBit)
                                .help("HEVC Main 10: smoother gradients, slightly larger file")
                        }
                        Picker("Resolution", selection: $model.quality) {
                            Text("4K").tag(OutputPreset.uhd4k)
                            Text("1080p").tag(OutputPreset.hd1080)
                        }
                        .disabled(model.aspect.isAppStore)
                        Picker("Frame rate", selection: $model.fps) {
                            Text("30 fps").tag(30)
                            Text("60 fps").tag(60)
                        }
                        .disabled(model.aspect.isAppStore)
                    case .gif:
                        Picker("Width", selection: $model.gifWidth) {
                            Text("480 px").tag(480)
                            Text("640 px").tag(640)
                            Text("800 px").tag(800)
                            Text("1080 px").tag(1080)
                        }
                        Picker("Frame rate", selection: $model.gifFPS) {
                            Text("15 fps").tag(15)
                            Text("20 fps").tag(20)
                            Text("25 fps").tag(25)
                            Text("30 fps").tag(30)
                        }
                    case .png:
                        Picker("Resolution", selection: $model.quality) {
                            Text("4K").tag(OutputPreset.uhd4k)
                            Text("1080p").tag(OutputPreset.hd1080)
                        }
                        .disabled(model.aspect.isAppStore)
                        Picker("Frame", selection: $model.stillAtPlayhead) {
                            Text("Final pose").tag(false)
                            Text("At playhead (\(formatTime(model.preview.time)))").tag(true)
                        }
                    }
                    Picker("Aspect", selection: $model.aspect) {
                        ForEach(OutputAspect.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                } footer: {
                    if model.outputKind == .mp4 && model.aspect.isAppStore {
                        Text("App Store previews export as H.264 at 30 fps.")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else if model.outputKind == .gif {
                        Text("Dithered, looping, and kept under 15 MB by shrinking if needed.")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .multilineTextAlignment(.leading)
                Section {
                    let (w, h) = model.outputSize()
                    LabeledContent("Size", value: "\(w) × \(h)")
                    if model.outputKind != .png {
                        LabeledContent("Length", value: formatTime(model.preview.trimEnd - model.preview.trimStart))
                    }
                    LabeledContent("Estimated file", value: ByteCountFormatter.string(
                        fromByteCount: Int64(model.estimatedBytes()), countStyle: .file))
                    LabeledContent("Save to") {
                        HStack(spacing: 6) {
                            Text((model.exportURL ?? model.defaultExportURL()).lastPathComponent)
                                .lineLimit(1).truncationMode(.middle)
                                .foregroundStyle(.secondary)
                            Button("Change…") { model.chooseExportURL() }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .frame(height: formHeight)
            .disabled(isRunning)

            status
                .padding(.horizontal, 20)
                .frame(minHeight: 44)

            HStack {
                if case .done(let url, _) = model.exportState {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                }
                Spacer()
                if isRunning {
                    Button("Stop", role: .cancel) { model.cancelExport() }
                } else {
                    Button(isDone ? "Done" : "Cancel", role: .cancel) {
                        model.resetExport()
                        dismiss()
                    }
                    .keyboardShortcut(.cancelAction)
                    if !isDone {
                        Button("Export") { model.startExport() }
                            .keyboardShortcut(.defaultAction)
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
            .padding(20)
        }
        .frame(width: 480)
        .onChange(of: model.aspect) { _, a in
            if a.isAppStore { model.codec = .h264; model.fps = 30 }
        }
    }

    private var formHeight: CGFloat {
        switch model.outputKind {
        case .mp4: return model.aspect.isAppStore ? 410 : (model.codec == .hevc ? 420 : 382)
        case .gif: return 382
        case .png: return 330
        }
    }

    private var isRunning: Bool { if case .running = model.exportState { return true }; return false }
    private var isDone: Bool { if case .done = model.exportState { return true }; return false }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "film.stack")
                .font(.system(size: 28, weight: .regular))
                .foregroundStyle(Color.accentColor)
                .symbolRenderingMode(.hierarchical)
                .frame(width: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.outputKind == .png ? "Export Image" : model.outputKind == .gif ? "Export GIF" : "Export Video").font(.headline)
                Text("\(model.fileName) · \(model.currentPreset.title)")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
        }
    }

    @ViewBuilder
    private var status: some View {
        switch model.exportState {
        case .idle:
            EmptyView()
        case .running(let p, let remaining):
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: p)
                HStack {
                    Text("Exporting… \(Int(p * 100))%")
                    Spacer()
                    if let r = remaining { Text("About \(Int(r.rounded(.up))) s left") }
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }
        case .done(let url, let seconds):
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).font(.title3)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Exported in \(String(format: "%.1f", seconds)) s").font(.callout.weight(.medium))
                    Text(url.lastPathComponent).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
            }
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.callout)
                .foregroundStyle(.red)
        }
    }
}
