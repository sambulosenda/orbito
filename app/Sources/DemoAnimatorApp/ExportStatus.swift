import AVFoundation
import AVKit
import AppKit
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

/// Export progress in the toolbar while you keep editing, then a popover with the result:
/// a looping preview, Share, drag-out and Show in Finder.
struct ExportStatusItem: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Group {
            switch model.exportState {
            case .idle:
                EmptyView()
            case .running(let progress, let remaining):
                HStack(spacing: 8) {
                    ProgressView(value: progress)
                        .frame(width: 80)
                    Text(runningLabel(progress, remaining))
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Button {
                        model.cancelExport()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("Stop exporting")
                    .accessibilityLabel("Stop exporting")
                }
                .padding(.horizontal, 10)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Exporting, \(Int(progress * 100)) percent")
            case .done:
                Button {
                    model.showExportResult.toggle()
                } label: {
                    Label(model.exportedFiles.count > 1 ? "Exported \(model.exportedFiles.count)" : "Exported",
                          systemImage: "checkmark.circle.fill")
                        .labelStyle(.titleAndIcon)
                        .foregroundStyle(.green)
                }
                .help("Show the exported files")
            case .failed:
                Button {
                    model.showExportResult.toggle()
                } label: {
                    Label("Export Failed", systemImage: "exclamationmark.triangle.fill")
                        .labelStyle(.titleAndIcon)
                        .foregroundStyle(.orange)
                }
                .help("Show what went wrong")
            }
        }
        .popover(isPresented: $model.showExportResult, arrowEdge: .bottom) {
            ExportResultView()
                .environment(model)
        }
    }

    private func runningLabel(_ p: Double, _ remaining: Double?) -> String {
        let what = model.exportLabel ?? "Exporting"
        if let r = remaining { return "\(what) · \(Int(r.rounded(.up))) s left" }
        return "\(what) · \(Int(p * 100))%"
    }
}

/// The finished export: what was made, a preview to check it, and the next step.
struct ExportResultView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch model.exportState {
            case .done(_, let seconds):
                ExportedFiles(files: model.exportedFiles, seconds: seconds)
            case .failed(let message):
                failed(message)
            default:
                EmptyView()
            }
        }
        .padding(16)
        .frame(width: 340)
    }

    @ViewBuilder
    private func failed(_ message: String) -> some View {
        Label("The export didn't finish", systemImage: "exclamationmark.triangle.fill")
            .font(.headline)
            .foregroundStyle(.orange)
        Text(message)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        HStack {
            Spacer()
            Button("Close") { model.resetExport() }
            Button("Try Again…") {
                model.resetExport()
                model.showExport = true
            }
            .keyboardShortcut(.defaultAction)
        }
    }
}

/// What an export made, in the toolbar's popover and in Share's panel: a preview playing the
/// file the pointer is on, each file with its size to drag into Mail, Messages or a browser (or
/// double-click to open), then Share and Show in Finder.
struct ExportedFiles: View {
    @Environment(AppModel.self) private var model
    let files: [URL]
    let seconds: Double
    var previewHeight: CGFloat = 190
    /// The file the pointer last rested on (nil: the first).
    @State private var hovered: URL?

    var body: some View {
        let shown = hovered.flatMap { files.contains($0) ? $0 : nil } ?? files.first
        VStack(alignment: .leading, spacing: 12) {
            if let shown {
                FilePreview(url: shown)
                    .id(shown)
                    .frame(height: previewHeight)
                    .frame(maxWidth: .infinity)
                    .background(Color.black, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .onDrag { NSItemProvider(contentsOf: shown) ?? NSItemProvider() }
                    .help("Drag the file into Mail, Messages or a browser")
                    .accessibilityLabel("Preview of \(shown.lastPathComponent)")
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    Text(files.count == 1 ? "Exported" : "Exported \(files.count) files")
                }
                .font(.headline)
                if let folder = files.first?.deletingLastPathComponent() {
                    Text("In \(folder.lastPathComponent) · took \(String(format: "%.1f", seconds)) s")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .help(folder.path(percentEncoded: false))
                }
            }
            VStack(spacing: 2) {
                ForEach(files, id: \.self) { url in
                    row(url, previewed: files.count > 1 && url == shown)
                }
            }
            HStack {
                ShareLink(items: files) {
                    Label("Share…", systemImage: "square.and.arrow.up")
                }
                .help("AirDrop, Messages, Mail and more")
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(files) }
                Spacer()
                Button("Done") { model.resetExport() }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func row(_ url: URL, previewed: Bool) -> some View {
        HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false)))
                .resizable()
                .frame(width: 16, height: 16)
                .accessibilityHidden(true)
            Text(url.lastPathComponent)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 8)
            if let bytes = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                Text(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(previewed ? Color.primary.opacity(0.08) : .clear))
        .contentShape(Rectangle())
        .onHover { if $0 { hovered = url } }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(url) }
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .help("Drag into Mail, Messages or a browser; double-click to open")
    }
}

/// A silent, looping preview of an exported video, GIF or image.
struct FilePreview: NSViewRepresentable {
    let url: URL

    final class Coordinator {
        var looper: AVPlayerLooper?
        var player: AVQueuePlayer?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        if UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true {
            let view = AVPlayerView()
            view.controlsStyle = .none
            view.videoGravity = .resizeAspect
            let player = AVQueuePlayer()
            player.isMuted = true
            context.coordinator.looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
            context.coordinator.player = player
            view.player = player
            // With Reduce Motion the preview stays on its first frame.
            if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { player.play() }
            return view
        }
        let view = NSImageView()
        view.image = NSImage(contentsOf: url)
        view.imageScaling = .scaleProportionallyUpOrDown
        view.animates = true   // GIFs play
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.player?.pause()
        coordinator.looper = nil
    }
}

/// Tells you when an export finishes while you're in another app.
@MainActor
enum ExportNotifier {
    /// Notifications need an app bundle; the bare SwiftPM binary has none.
    private static var center: UNUserNotificationCenter? {
        Bundle.main.bundleIdentifier == nil ? nil : UNUserNotificationCenter.current()
    }

    static func prepare() {
        center?.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func finished(files: [URL]) {
        notify(title: files.count > 1 ? "Exported \(files.count) files" : "Export finished",
               body: files.count > 1 ? files.map(\.lastPathComponent).joined(separator: ", ")
                                     : files.first?.lastPathComponent ?? "")
    }

    static func failed(_ message: String) {
        notify(title: "Export didn't finish", body: message)
    }

    private static func notify(title: String, body: String) {
        guard !NSApp.isActive else { return }
        NSApp.requestUserAttention(.informationalRequest)
        guard let center else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }
}
