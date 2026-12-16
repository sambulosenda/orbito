import AVFoundation
import AnimatorKit
import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - AppModel caption actions

extension AppModel {
    func binding(caption id: UUID) -> Binding<CaptionCue>? {
        guard let current = captions.cues.first(where: { $0.id == id }) else { return nil }
        return Binding(
            get: { self.captions.cues.first { $0.id == id } ?? current },
            set: { updated in
                if let i = self.captions.cues.firstIndex(where: { $0.id == id }) {
                    var cue = updated
                    let old = self.captions.cues[i]
                    // Moved or lengthened (the Starts and Lasts sliders): the words go with it.
                    if cue.text == old.text, cue.start != old.start || cue.end != old.end {
                        var moved = old
                        moved.retime(start: cue.start, end: cue.end)
                        cue.words = moved.words
                    }
                    // If the text was edited by hand, redistribute word timings evenly across the cue.
                    if cue.text != old.text {
                        let tokens = cue.text.split { $0.isWhitespace }.map(String.init)
                        let span = max(0.1, cue.end - cue.start)
                        cue.words = tokens.enumerated().map { idx, w in
                            CaptionWord(
                                text: w,
                                start: cue.start + span * Double(idx) / Double(max(1, tokens.count)),
                                end: cue.start + span * Double(idx + 1) / Double(max(1, tokens.count))
                            )
                        }
                    }
                    self.captions.cues[i] = cue
                }
            }
        )
    }

    /// Generates timed captions on-device from voice-over clips (if any) or the recording's audio.
    func generateCaptions() {
        guard input != nil, !transcribingCaptions, !refuseLocked(.captions) else { return }
        let voiceClips = audio.clips.filter { $0.lane == .voice }
        let asset = preview.loadedVideoAsset
        guard !voiceClips.isEmpty || (preview.hasRecordingAudio && asset != nil) else {
            captionStatus = "No spoken audio found. Record with audio or add a voice-over clip first."
            notify(captionStatus)
            return
        }
        transcribingCaptions = true
        captionStatus = ""
        activity = ("Generating captions on device", 0.05)
        let maxWords = captions.style.maxWordsPerCue
        let trimStart = preview.trimStart
        captionTask = Task {
            defer {
                if transcribingCaptions {
                    transcribingCaptions = false
                    if !scanningPrivacy && !detectingTaps { activity = nil }
                }
            }
            do {
                var allCues: [CaptionCue] = []
                if !voiceClips.isEmpty {
                    for (idx, clip) in voiceClips.enumerated() {
                        try Task.checkCancellation()
                        // Times in the file, then where they play: from the clip's start, at its speed.
                        let inFile = try await CaptionTranscriber.transcribe(
                            url: clip.url,
                            maxWordsPerCue: maxWords,
                            timeOffset: 0
                        ) { p in
                            Task { @MainActor in
                                guard self.transcribingCaptions else { return }
                                self.activity = ("Generating captions on device", (Double(idx) + p) / Double(voiceClips.count))
                            }
                        }
                        let rate = clip.rate
                        func played(_ t: Double) -> Double { trimStart + clip.start + (t - clip.sourceIn) / rate }
                        allCues += inFile.map { cue in
                            var c = cue
                            c.start = played(cue.start)
                            c.end = played(cue.end)
                            c.words = cue.words.map { w in
                                var w = w
                                w.start = played(w.start)
                                w.end = played(w.end)
                                return w
                            }
                            return c
                        }
                    }
                } else if let asset {
                    allCues = try await CaptionTranscriber.transcribe(asset: asset, maxWordsPerCue: maxWords) { p in
                        Task { @MainActor in
                            guard self.transcribingCaptions else { return }
                            self.activity = ("Generating captions on device", p)
                        }
                    }
                }
                try Task.checkCancellation()
                allCues.sort { $0.start < $1.start }
                if allCues.isEmpty {
                    captionStatus = "No speech was detected in the audio."
                    notify(captionStatus)
                } else {
                    checkpoint()
                    captions.cues = allCues
                    captions.enabled = true
                    captionStatus = "Generated \(allCues.count) caption\(allCues.count == 1 ? "" : "s") on device."
                    switchMode(to: .edit)
                    if let first = allCues.first { selection = .caption(first.id) }
                }
            } catch is CancellationError {
                captionStatus = "Stopped."
            } catch {
                captionStatus = (error as? CaptionError)?.description ?? Self.friendly(error)
                notify(captionStatus)
            }
        }
    }

    func addCaptionCue() {
        guard input != nil, !refuseLocked(.captions) else { return }
        checkpoint()
        let start = max(0, min(preview.time, max(0, preview.duration - 0.5)))
        let end = min(preview.duration, start + 2.5)
        let text = "Your caption here"
        let words = CaptionSRT.parse("1\n00:00:00,000 --> 00:00:02,500\n\(text)").first?.words.map {
            CaptionWord(text: $0.text, start: start + $0.start, end: start + $0.end)
        } ?? []
        let cue = CaptionCue(start: start, end: max(start + 0.3, end), text: text, words: words)
        captions.enabled = true
        captions.cues.append(cue)
        captions.cues.sort { $0.start < $1.start }
        switchMode(to: .edit)
        selection = .caption(cue.id)
        showInspector = true
    }

    func removeCaptionCue(_ id: UUID) {
        guard captions.cues.contains(where: { $0.id == id }) else { return }
        checkpoint()
        captions.cues.removeAll { $0.id == id }
        if case .caption(id) = selection { selection = nil }
        alsoSelected.removeAll { $0 == .caption(id) }
    }

    func clearCaptions() {
        guard !captions.cues.isEmpty else { return }
        checkpoint()
        captions.cues = []
        if case .caption = selection { selection = nil }
        alsoSelected.removeAll { if case .caption = $0 { return true }; return false }
    }

    func importCaptionsSRT() {
        guard input != nil, !refuseLocked(.captions) else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "srt") ?? .plainText, UTType(filenameExtension: "vtt") ?? .plainText, .plainText]
        panel.message = "Choose an SRT or WebVTT caption file"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let raw = try String(contentsOf: url, encoding: .utf8)
            let parsed = CaptionSRT.parse(raw)
            guard !parsed.isEmpty else {
                notify("No caption cues were found in \(url.lastPathComponent).")
                return
            }
            checkpoint()
            captions.cues = parsed
            captions.enabled = true
            captionStatus = "Imported \(parsed.count) captions from \(url.lastPathComponent)."
            switchMode(to: .edit)
        } catch {
            notify("Couldn't read \(url.lastPathComponent).")
        }
    }

    func exportCaptionsSRT() {
        guard !captions.cues.isEmpty else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "srt") ?? .plainText]
        panel.nameFieldStringValue = fileName + ".srt"
        panel.directoryURL = workingFolder
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try CaptionSRT.format(captions.cues).write(to: url, atomically: true, encoding: .utf8)
            notify("Saved \(url.lastPathComponent).")
        } catch {
            notify("Couldn't save \(url.lastPathComponent).")
        }
    }
}

// MARK: - Canvas Inspector: Captions section

struct CaptionsCanvasSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        InspectorSection("Captions", id: "captions", isOn: $model.captions.enabled) {
            HStack(spacing: 6) {
                Button {
                    model.generateCaptions()
                } label: {
                    if model.transcribingCaptions {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("Transcribing…")
                        }
                    } else {
                        Label("Auto-Generate", systemImage: "waveform.badge.mic")
                    }
                }
                .disabled(model.transcribingCaptions)
                .help("Transcribes spoken audio 100% on-device into word-timed captions")
                Button {
                    model.addCaptionCue()
                } label: {
                    Label("Add", systemImage: "plus")
                }
                .help("Add a caption cue at the playhead")
            }
            .buttonStyle(InspectorPillButtonStyle())

            HStack(spacing: 8) {
                Button("Import SRT…") { model.importCaptionsSRT() }
                    .buttonStyle(.borderless)
                    .font(.caption)
                if !model.captions.cues.isEmpty {
                    Text("·").foregroundStyle(.tertiary)
                    Button("Export SRT…") { model.exportCaptionsSRT() }
                        .buttonStyle(.borderless)
                        .font(.caption)
                    Spacer()
                    Button("Clear", role: .destructive) { model.clearCaptions() }
                        .buttonStyle(.borderless)
                        .font(.caption)
                }
            }
            .foregroundStyle(.secondary)

            if !model.captionStatus.isEmpty {
                Text(model.captionStatus)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if model.captions.cues.isEmpty {
                Text("Transcribed locally on Apple Silicon — nothing leaves your Mac.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !model.captions.cues.isEmpty {
                CaptionStyleControls()
            }
        }
    }
}

struct CaptionStyleControls: View {
    @Environment(AppModel.self) private var model
    @State private var showPresets = false

    var body: some View {
        @Bindable var model = model
        let style = model.captions.style
        Button {
            showPresets.toggle()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "square.grid.2x2")
                Text("Caption Presets")
                Spacer(minLength: 4)
                Text(CaptionPresetGrid.currentName(model)).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(InspectorPillButtonStyle(alignment: .leading))
        .help("A whole caption look in one click: font, colours, background and the spoken-word highlight")
        .popover(isPresented: $showPresets, arrowEdge: .leading) { CaptionPresetGrid().environment(model) }

        InspectorPicker("Position", selection: $model.captions.style.position) {
            ForEach(CaptionPosition.allCases) { Text($0.title).tag($0) }
        }
        ValueSlider("Size", value: $model.captions.style.size, in: 0.025...0.085, format: .points)
        SwatchRow("Text", selection: $model.captions.style.textColor)
        Toggle("Uppercase", isOn: $model.captions.style.uppercase)
        Toggle("Highlight Active Word", isOn: $model.captions.style.highlightWords)
            .help("Highlights each spoken word at its exact timestamp")
        if style.highlightWords {
            SwatchRow("Highlight", selection: $model.captions.style.highlightColor)
            Toggle("Box the Spoken Word", isOn: $model.captions.style.highlightBox)
                .help("The spoken word sits on a box of its own, karaoke style")
            if style.highlightBox {
                SwatchRow("Word Box", spoken: "Spoken word box colour", selection: $model.captions.style.highlightBoxColor)
            }
        }
        Toggle("Outline", isOn: $model.captions.style.stroke)
        if style.stroke {
            SwatchRow("Outline", spoken: "Outline colour", selection: $model.captions.style.strokeColor)
        }
        Toggle("Shadow", isOn: $model.captions.style.shadow)
        Toggle("Glow", isOn: $model.captions.style.glow)
        if style.glow {
            SwatchRow("Glow", spoken: "Glow colour", selection: $model.captions.style.glowColor)
        }

        InspectorSegmented(nil, selection: $model.captions.style.background, items: [
            SegmentItem(TitleBackground.none, "None"), SegmentItem(TitleBackground.pill, "Pill"),
            SegmentItem(TitleBackground.box, "Box"), SegmentItem(TitleBackground.lines, "Lines"),
        ])
        .help("Lines: a box hugging each line, the social-caption look")
        if style.background != .none {
            InspectorSegmented(nil, selection: $model.captions.style.backgroundGradient,
                               items: [SegmentItem(false, "Solid"), SegmentItem(true, "Gradient")])
            SwatchRow(style.backgroundGradient ? "From" : "Fill",
                      spoken: style.backgroundGradient ? "Caption background gradient start colour" : "Caption background colour",
                      selection: $model.captions.style.backgroundColor)
            if style.backgroundGradient {
                SwatchRow("To", spoken: "Caption background gradient end colour", selection: $model.captions.style.backgroundColor2)
            }
            ValueSlider("Opacity", value: $model.captions.style.backgroundOpacity, in: 0...1, format: .percent, default: 0.78)
            if style.background != .pill {
                ValueSlider("Corners", value: $model.captions.style.backgroundCorner, in: 0...1, format: .percent, default: 0.25)
            }
            ValueSlider("Border", value: $model.captions.style.backgroundBorder, in: 0...0.2, format: .percent, default: 0)
            if style.backgroundBorder > 0 {
                SwatchRow("Border", spoken: "Caption background border colour", selection: $model.captions.style.backgroundBorderColor)
            }
        }
    }
}

/// Every caption look as a thumbnail; hovering one shows it on the canvas, clicking applies it.
struct CaptionPresetGrid: View {
    @Environment(AppModel.self) private var model
    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 180), spacing: 8)]

    /// The preset (or saved look) the captions are in, or Custom.
    @MainActor static func currentName(_ model: AppModel) -> String {
        let look = model.captions.style.look
        if let p = CaptionPreset.allCases.first(where: { var s = CaptionStyle(); $0.apply(to: &s); return s.look == look }) { return p.title }
        return model.presets.captionLooks?.first { $0.style == look }?.name ?? "Custom"
    }

    var body: some View {
        let look = model.captions.style.look
        let saved = model.presets.captionLooks ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Captions").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                    ForEach(CaptionPreset.allCases) { preset in
                        let style: CaptionStyle = { var s = CaptionStyle(); preset.apply(to: &s); return s }()
                        CaptionTile(name: preset.title, help: preset.summary, style: style, selected: style.look == look) {
                            model.applyCaptionLook(preset: preset)
                        }
                        .onHover { model.previewCaptionLook(preset: $0 ? preset : nil) }
                    }
                }
                if !saved.isEmpty {
                    Text("Yours").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                        ForEach(saved) { item in
                            CaptionTile(name: item.name, help: item.name, style: item.style, selected: item.style == look) {
                                model.applyCaptionLook(saved: item)
                            }
                            .onHover { model.previewCaptionLook(saved: $0 ? item : nil) }
                            .contextMenu {
                                Button("Rename…") { model.rename(captionLook: item.id) }
                                Button("Delete…", role: .destructive) { model.delete(captionLook: item.id) }
                            }
                        }
                    }
                }
                Divider()
                Button {
                    model.saveCaptionLook()
                } label: {
                    Label("Save Style as Preset…", systemImage: "plus")
                }
                .buttonStyle(.borderless)
                .help("Keeps these captions' look to use in any project")
            }
            .padding(12)
        }
        .frame(width: 360, height: 460)
        .onDisappear { model.endCaptionPreview() }
    }
}

private struct CaptionTile: View {
    let name: String
    let help: String
    let style: CaptionStyle
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(red: 0.11, green: 0.115, blue: 0.15))
                    if let image = Self.image(style) {
                        Image(decorative: image, scale: 1)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .frame(maxWidth: min(CGFloat(image.width) / 2, 140), maxHeight: min(CGFloat(image.height) / 2, 50))
                    }
                }
                .frame(height: 62)
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: selected ? 2 : 1))
                Text(name).font(.caption2).lineLimit(1).foregroundStyle(selected ? .primary : .secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(name)
        .accessibilityHint(help)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    @MainActor private static var cache: [Data: CGImage] = [:]

    /// "Say it like this", the second word spoken, at a size that reads on the tile.
    @MainActor static func image(_ style: CaptionStyle) -> CGImage? {
        var s = style.look
        s.size = 0.05 * (s.size / 0.05).squareRoot()
        let key = (try? JSONEncoder().encode(s)) ?? Data()
        if let hit = cache[key] { return hit }
        let image = CaptionRenderer.image(style: s, words: ["Say", "it", "like", "this"], highlight: s.highlightWords ? 1 : nil,
                                          shortSide: 520, maxWidth: 280)
        cache[key] = image
        return image
    }
}

// MARK: - Caption Cue Inspector (3rd contextual tab)

struct CaptionCueInspector: View {
    @Environment(AppModel.self) private var model
    @Binding var cue: CaptionCue
    let maxDuration: Double

    var body: some View {
        InspectorSection("Caption", id: "caption.cue") {
            TextField("Text", text: $cue.text, axis: .vertical)
                .lineLimit(2...4)
                .textFieldStyle(.roundedBorder)
            // Shown as the timeline shows it: past an intro card the video starts later.
            let lead = model.preview.introLead
            ValueSlider("Starts", value: Binding(
                get: { Float(cue.start + lead) },
                set: {
                    let len = cue.duration
                    let s = min(max(0, Double($0) - lead), max(0, maxDuration - 0.1))
                    cue.start = s
                    cue.end = min(maxDuration, s + len)
                }
            ), in: Float(lead)...Float(lead + max(0.2, maxDuration)), format: .seconds)
            ValueSlider("Lasts", value: Binding(
                get: { Float(cue.duration) },
                set: { cue.end = min(maxDuration, cue.start + max(0.15, Double($0))) }
            ), in: 0.15...Float(max(0.5, min(12, maxDuration))), format: .seconds)
        }
        InspectorGroupHeader("All Captions")
        InspectorSection("Style", id: "caption.style") {
            CaptionStyleControls()
        }
        InspectorDeleteButton(model.deleteLabel(singular: "Caption", plural: "Captions")) {
            model.deleteAllSelected()
        }
    }
}
