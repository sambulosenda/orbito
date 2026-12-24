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
                        .disabled(model.aspect.isFixedSize)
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
                        .disabled(model.aspect.isFixedSize)
                        Picker("Frame", selection: $model.stillAtPlayhead) {
                            Text("Final pose").tag(false)
                            Text("At playhead (\(formatTime(model.preview.outputTime(at: model.preview.time))))").tag(true)
                        }
                    }
                    Picker("Aspect", selection: aspectBinding) {
                        ForEach(OutputFormats.video, id: \.0) { Text($0.1).tag($0.0) }
                        Divider()
                        ForEach(OutputFormats.appStore, id: \.0) { Text($0.1).tag($0.0) }
                        Divider()
                        ForEach(OutputFormats.appStoreScreenshots, id: \.0) { Text($0.1).tag($0.0) }
                        Divider()
                        Text("Custom Size…").tag(OutputAspect.custom)
                    }
                    if model.aspect == .custom {
                        CustomSizeFields()
                    }
                    if model.outputKind != .png {
                        Picker("Range", selection: rangeBinding) {
                            Text("Whole Video").tag(false)
                            Text("Custom Range").tag(true)
                        }
                        if model.exportRangeEnabled {
                            rangeControls
                        }
                    }
                } footer: {
                    if model.outputKind == .mp4 && model.aspect.isAppStore {
                        Text("App Store previews export as H.264 at 30 fps.")
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if !OutputAspect.appStorePreviewLengths.contains(model.exportDuration) {
                            Label("App Store Connect only takes previews 15 to 30 seconds long. This video is \(formatTime(model.exportDuration)).",
                                  systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else if model.aspect.isAppStoreScreenshot && model.outputKind != .png {
                        Text("App Store screenshot sizes are best exported as PNG images.")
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
                        LabeledContent("Length", value: formatTime(model.exportDuration))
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

    private var aspectBinding: Binding<OutputAspect> {
        Binding(
            get: { model.aspect },
            set: { a in
                if a == .custom && model.aspect != .custom {
                    let s = model.aspect.size(.hd1080, custom: model.customSize)
                    model.customSize = CustomExportSize(width: s.width, height: s.height)
                }
                model.aspect = a
            }
        )
    }

    private var rangeBinding: Binding<Bool> {
        Binding(
            get: { model.exportRangeEnabled },
            set: { on in
                model.exportRangeEnabled = on
                if on { model.prepareExportRange() }
            }
        )
    }

    private var rangeControls: some View {
        let total = max(0.1, model.preview.outputLength)
        let playhead = min(max(0, model.preview.outputTime(at: model.preview.time)), total)
        let fromBinding = Binding<Double>(
            get: { model.clampedExportRange.lowerBound },
            set: { v in
                let lo = min(max(0, v), max(0, total - 0.1))
                model.exportRangeStart = lo
                if model.exportRangeEnd < lo + 0.1 { model.exportRangeEnd = min(total, lo + 0.1) }
            }
        )
        let toBinding = Binding<Double>(
            get: { model.clampedExportRange.upperBound },
            set: { v in
                let hi = min(max(0.1, v), total)
                model.exportRangeEnd = hi
                if model.exportRangeStart > hi - 0.1 { model.exportRangeStart = max(0, hi - 0.1) }
            }
        )
        return VStack(spacing: 8) {
            HStack(spacing: 6) {
                Text("From").font(.callout).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                TextField("Start", value: fromBinding, format: .number.precision(.fractionLength(0...2)))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 64)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                Text("s").font(.callout).foregroundStyle(.secondary)
                Button("Playhead") {
                    fromBinding.wrappedValue = playhead
                }
                .controlSize(.small)
                .help("Set range start to current playhead (\(formatTime(playhead)))")
            }
            HStack(spacing: 6) {
                Text("To").font(.callout).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                TextField("End", value: toBinding, format: .number.precision(.fractionLength(0...2)))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 64)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                Text("s").font(.callout).foregroundStyle(.secondary)
                Button("Playhead") {
                    toBinding.wrappedValue = playhead
                }
                .controlSize(.small)
                .help("Set range end to current playhead (\(formatTime(playhead)))")
            }
        }
    }

    private var formHeight: CGFloat {
        let extraCustom: CGFloat = model.aspect == .custom ? 38 : 0
        let extraRange: CGFloat = model.outputKind == .png ? 0 : (model.exportRangeEnabled ? 116 : 38)
        let base: CGFloat
        switch model.outputKind {
        case .mp4: base = (model.aspect.isAppStore ? 410 : (model.codec == .hevc ? 420 : 382)) + (losesTransparency ? 38 : 0)
        case .gif: base = 382
        case .png: base = 330
        }
        return min(540, base + extraCustom + extraRange)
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
