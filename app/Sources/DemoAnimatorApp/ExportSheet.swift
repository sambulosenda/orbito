import AnimatorKit
import SwiftUI

struct ExportSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 4)

            Picker("Mode", selection: $model.exportMode) {
                Text("One File").tag(AppModel.ExportMode.single)
                Text("Several Formats").tag(AppModel.ExportMode.batch)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 20)
            .padding(.top, 10)

            if model.exportMode == .batch {
                BatchForm()
                    .frame(height: 520)
            } else {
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
                            Text("ProRes 4444 (with alpha)").tag(OutputCodec.prores4444)
                        }
                        if losesTransparency {
                            Text("HEVC and H.264 drop transparency: use ProRes 4444 or PNG.")
                                .font(.callout).foregroundStyle(.secondary)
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
                            Text("At playhead (\(formatTime(model.preview.outputTime(at: model.preview.time))))").tag(true)
                        }
                    }
                    Picker("Aspect", selection: $model.aspect) {
                        ForEach(OutputAspect.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                } footer: {
                    if model.outputKind == .mp4 && model.aspect.isAppStore {
                        Text("App Store previews export as H.264 at 30 fps.")
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if !OutputAspect.appStorePreviewLengths.contains(model.preview.outputLength) {
                            Label("App Store Connect only takes previews 15 to 30 seconds long. This video is \(formatTime(model.preview.outputLength)).",
                                  systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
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
                        LabeledContent("Length", value: formatTime(model.preview.outputLength))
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
            }

            WatermarkNotice()
                .padding(.horizontal, 20)
                .padding(.top, 12)

            ExportReviewNotice { dismiss() }
                .padding(.horizontal, 20)

            if model.isExporting {
                Label("An export is running. You can start the next one when it finishes.", systemImage: "hourglass")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
            }

            HStack {
                Text("Keeps exporting while you edit.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                let count = model.exportMode == .batch ? model.batchPresets.count : 1
                Button(count > 1 ? "Export \(count) Files" : "Export") { model.startExport() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(count == 0 || model.isExporting)
            }
            .padding(20)
        }
        .frame(width: 480)
    }

    private var losesTransparency: Bool { model.backgroundMode == .transparent && model.codec != .prores4444 }

    /// The form doesn't scroll, so its height has to hold every row it shows (a row is about 38 pt).
    private var formHeight: CGFloat {
        switch model.outputKind {
        case .mp4: return (model.aspect.isAppStore ? 410 : (model.codec == .hevc ? 420 : 382)) + (losesTransparency ? 38 : 0)
        case .gif: return 382
        case .png: return 330
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "film.stack")
                .font(.system(size: 28, weight: .regular))
                .foregroundStyle(Color.accentColor)
                .symbolRenderingMode(.hierarchical)
                .frame(width: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.exportMode == .batch ? "Export Several Formats"
                     : model.outputKind == .png ? "Export Image" : model.outputKind == .gif ? "Export GIF" : "Export Video").font(.headline)
                Text("\(model.fileName) · \(model.currentPreset.title)")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
        }
    }
}

/// Pick several ready-made formats; they export one after another into a folder.
struct BatchForm: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            Section {
                ForEach(ExportPresetSpec.all) { spec in
                    Toggle(isOn: Binding(
                        get: { model.batchPresets.contains(spec.id) },
                        set: { on in
                            if on { model.batchPresets.insert(spec.id) } else { model.batchPresets.remove(spec.id) }
                        })) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(spec.name)
                            Text(spec.detail).font(.caption).foregroundStyle(.secondary)
                            if spec.kind == .mp4 && spec.aspect.isAppStore
                                && !OutputAspect.appStorePreviewLengths.contains(model.preview.outputLength) {
                                Label("Needs 15–30 s; this is \(formatTime(model.preview.outputLength))",
                                      systemImage: "exclamationmark.triangle.fill")
                                    .font(.caption).foregroundStyle(.orange)
                            }
                        }
                    }
                }
            } footer: {
                Text("App Store previews use H.264 at 30 fps, as App Store Connect requires.")
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                LabeledContent("Save to") {
                    HStack(spacing: 6) {
                        Text((model.exportFolder ?? model.defaultExportURL().deletingLastPathComponent()).lastPathComponent)
                            .lineLimit(1).truncationMode(.middle)
                            .foregroundStyle(.secondary)
                        Button("Change…") { model.chooseExportFolder() }
                    }
                }
                LabeledContent("Length", value: formatTime(model.preview.outputLength))
            }
        }
        .formStyle(.grouped)
    }
}

/// What the review finds, before the render starts: each a click away (the sheet closes and the
/// playhead goes there), or Polish Whole Video for whatever it can fix.
struct ExportReviewNotice: View {
    @Environment(AppModel.self) private var model
    /// The shapes it's about to be exported in (Share mode's destinations); nil: the sheet's choice.
    var exportShapes: [OutputAspect]? = nil
    /// The side the space between it and its neighbour goes on.
    var gap: Edge.Set = .top
    let close: () -> Void
    @State private var issues: [ReviewIssue] = []

    var body: some View {
        // (A stack, not a Group: an empty Group is no view at all, and its task would never run.)
        VStack(spacing: 0) {
            if !issues.isEmpty {
                // On one line where it fits; the buttons under the words in a narrow panel.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        label
                        Spacer()
                        buttons
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        label
                        HStack(spacing: 8) {
                            Spacer()
                            buttons
                        }
                    }
                }
                .padding(gap, 12)
            }
        }
        // Again when the shape or the formats change, which change what's checked.
        .task(id: "\(model.aspect.rawValue) \(model.exportMode == .batch) \(model.batchPresets.sorted()) \(exportShapes?.map(\.rawValue) ?? [])") {
            issues = await model.fullReview(exportShapes: exportShapes)
        }
    }

    private var label: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text(issues.count == 1 ? "1 thing to check first" : "\(issues.count) things to check first")
                .font(.callout)
        }
    }

    @ViewBuilder private var buttons: some View {
        ReviewIssuesButton(issues: issues, label: "Show…", onShow: close)
        Button("Refine Current Video") {
            close()
            model.switchMode(to: .edit)
            model.polishWholeVideo()
        }
        .disabled(!model.canPolish)
        .help("Fix what can be fixed on its own, as one step you can undo")
    }
}
