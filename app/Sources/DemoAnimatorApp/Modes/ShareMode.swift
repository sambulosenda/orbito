import AnimatorKit
import AppKit
import SwiftUI

/// Share mode: pick where the video is going. Each destination is a card with its shape, size
/// and an estimate; resting on one shows that shape on the canvas. Export writes them all, one
/// after another, and each card shows its own progress and, when done, a way to find the file.
struct ShareMode: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    @State private var focused: String?

    private var shown: ExportPresetSpec? {
        ExportPresetSpec.all.first { $0.id == focused }
            ?? ExportPresetSpec.all.first { model.batchPresets.contains($0.id) }
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                CanvasView(preview: preview, showsTimeline: false)
                if let spec = shown {
                    HStack(spacing: 8) {
                        Text(spec.name).fontWeight(.semibold)
                        Text(spec.detail).foregroundStyle(.secondary)
                    }
                    .font(.callout)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity)
                    .background(Color(white: 0.13))
                    .environment(\.colorScheme, .dark)
                }
            }
            Divider()
            DestinationPanel(focused: $focused)
                .frame(width: 400)
        }
        .onAppear { model.previewDestination(shown) }
        .onChange(of: shown?.id) { _, _ in model.previewDestination(shown) }
        .onDisappear { model.previewDestination(nil) }
    }
}

private struct DestinationPanel: View {
    @Environment(AppModel.self) private var model
    @Binding var focused: String?

    private var selected: [ExportPresetSpec] { ExportPresetSpec.all.filter { model.batchPresets.contains($0.id) } }
    private var folder: URL { model.exportFolder ?? model.defaultExportURL().deletingLastPathComponent() }
    private var showsSettings: Bool {
        switch model.exportState {
        case .idle, .failed: true
        case .running, .done: false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Where is it going?").font(.title3.weight(.semibold))
                Spacer()
                Text(selected.isEmpty ? "Pick one or more" : "\(selected.count) selected")
                    .font(.callout).foregroundStyle(.secondary)
            }
            .padding([.horizontal, .top], 18)
            .padding(.bottom, 12)

            Text("Export your current edit. Select one or more destinations, then choose where to save the files.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 18)
                .padding(.bottom, 12)

            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(ExportPresetSpec.all) { spec in
                        DestinationCard(spec: spec, focused: focused == spec.id)
                            .onHover { inside in
                                if inside { focused = spec.id } else if focused == spec.id { focused = nil }
                            }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 12)
            }

            VStack(alignment: .leading, spacing: 12) {
                // Where and how long, for the export to come: once it runs or is saved, the
                // footer says what's happening to it instead.
                if showsSettings {
                    Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 10) {
                        GridRow {
                            Text("Save to").foregroundStyle(.secondary)
                            Button {
                                model.chooseExportFolder()
                            } label: {
                                Label(folder.lastPathComponent, systemImage: "folder")
                                    .lineLimit(1).truncationMode(.middle)
                            }
                            .help(folder.path(percentEncoded: false))
                        }
                        GridRow {
                            Text("Length").foregroundStyle(.secondary)
                            Text(formatTime(model.preview.outputLength)).monospacedDigit()
                        }
                    }
                }
                switch model.exportState {
                case .idle: WatermarkNotice()
                case .done: WatermarkNotice(afterExport: true)
                case .running, .failed: EmptyView()
                }
                footer
            }
            .padding(18)
            .background(.bar)
            .overlay(alignment: .top) { Divider() }
        }
    }

    @ViewBuilder private var footer: some View {
        switch model.exportState {
        case .running(let progress, let remaining):
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(model.exportLabel ?? "Exporting")
                    Spacer()
                    Text(remaining.map { "\(Int(progress * 100))% · about \(Int($0.rounded())) s left" } ?? "\(Int(progress * 100))%")
                        .monospacedDigit().foregroundStyle(.secondary)
                }
                .font(.callout)
                ProgressView(value: progress)
                HStack {
                    Button("Stop", role: .cancel) { model.cancelExport() }
                    Spacer()
                    Button("Keep Editing") { model.switchMode(to: .edit) }
                        .help("Export carries on; the toolbar shows progress")
                }
                .controlSize(.large)
            }
        case .done(_, let seconds):
            ExportedFiles(files: model.exportedFiles, seconds: seconds, previewHeight: 170)
                .controlSize(.large)
        case .failed(let message):
            VStack(alignment: .leading, spacing: 10) {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .lineLimit(3)
                HStack {
                    Spacer()
                    Button("Try Again") { model.retryExport() }
                        .buttonStyle(.borderedProminent)
                }
                .controlSize(.large)
            }
        case .idle:
            VStack(spacing: 0) {
                // What the review finds in the shapes picked (a still is a moment, not checked).
                ExportReviewNotice(exportShapes: selected.filter { $0.kind != .png }.map(\.aspect), gap: .bottom) {}
                HStack {
                    Button("Custom Export…") {
                        model.exportMode = .single
                        model.showExport = true
                    }
                    .help("One file with your own codec, resolution and frame rate")
                    Spacer()
                    Button(selected.count == 1 ? "Export 1 File" : "Export \(selected.count) Files") { exportAll() }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                        .disabled(selected.isEmpty)
                }
                .controlSize(.large)
            }
        }
    }

    private func exportAll() {
        model.exportMode = .batch
        model.startExport()
    }
}

private struct DestinationCard: View {
    @Environment(AppModel.self) private var model
    let spec: ExportPresetSpec
    let focused: Bool

    private var on: Bool { model.batchPresets.contains(spec.id) }

    /// Where this destination is in a running or finished batch.
    private enum Status { case none, queued, running(Double), saved, failed }
    private var status: Status {
        guard let i = model.exportJobIDs.firstIndex(of: spec.id) else { return .none }
        if case .idle = model.exportState { return .none }
        if model.exportFailedIDs.contains(spec.id) { return .failed }
        switch model.exportState {
        case .running:
            if i < model.exportJobIndex { return .saved }
            if i == model.exportJobIndex { return .running(model.exportJobProgress) }
            return .queued
        case .done: return .saved
        case .failed: return i < model.exportJobIndex ? .saved : .failed
        case .idle: return .none
        }
    }

    var body: some View {
        Button {
            guard !model.isExporting else { return }
            if on { model.batchPresets.remove(spec.id) } else { model.batchPresets.insert(spec.id) }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    ShapeIcon(aspect: spec.aspect, kind: spec.kind)
                    Spacer()
                    Image(systemName: on ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 16))
                        .foregroundStyle(on ? Color.accentColor : Color.secondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(spec.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(spec.detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                statusLine
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(on ? Color.accentColor.opacity(0.1) : Color.primary.opacity(focused ? 0.07 : 0.04)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(on ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: on ? 1.5 : 1))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(spec.name), \(spec.detail)\(wrongLength ? ", needs 15 to 30 seconds" : "")")
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    /// An App Store preview that this video is the wrong length for: App Store Connect takes 15 to 30 seconds only.
    private var wrongLength: Bool {
        spec.kind == .mp4 && spec.aspect.isAppStore && !OutputAspect.appStorePreviewLengths.contains(model.preview.outputLength)
    }

    @ViewBuilder private var statusLine: some View {
        switch status {
        case .none:
            if wrongLength {
                // App Store Connect refuses a preview outside 15–30 s; say so before it's exported.
                Label("Needs 15–30 s", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11)).foregroundStyle(.orange)
                    .help("App Store Connect only takes previews 15 to 30 seconds long. This video is \(formatTime(model.preview.outputLength)).")
            } else {
                Text("About \(ByteCountFormatter.string(fromByteCount: Int64(model.estimatedBytes(for: spec)), countStyle: .file))")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        case .queued:
            Label("Waiting", systemImage: "clock").font(.system(size: 11)).foregroundStyle(.secondary)
        case .running(let p):
            ProgressView(value: p).controlSize(.small)
        case .saved:
            Label("Saved", systemImage: "checkmark.circle.fill").font(.system(size: 11, weight: .medium)).foregroundStyle(.green)
                .symbolEffect(.bounce, options: .nonRepeating, value: model.exportJobIndex)
        case .failed:
            Label("Not exported", systemImage: "exclamationmark.triangle.fill").font(.system(size: 11)).foregroundStyle(.orange)
        }
    }
}

/// The destination's frame as an outlined shape (filled for an image, a GIF badge for GIFs).
private struct ShapeIcon: View {
    let aspect: OutputAspect
    let kind: OutputKind

    var body: some View {
        let size = aspect.size(.hd1080)
        let r = CGFloat(size.width) / CGFloat(size.height)
        let w: CGFloat = r >= 1 ? 34 : 34 * r, h: CGFloat = r >= 1 ? 34 / r : 34
        ZStack {
            RoundedRectangle(cornerRadius: 3).strokeBorder(.secondary, lineWidth: 1.5)
            Image(systemName: kind == .png ? "photo" : kind == .gif ? "infinity" : "play.fill")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.secondary)
        }
        .frame(width: w, height: h)
        .frame(width: 36, height: 36, alignment: .leading)
    }
}
