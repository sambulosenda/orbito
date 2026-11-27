import AnimatorKit
import SwiftUI

struct InspectorView: View {
    @Environment(AppModel.self) private var model
    private let preview: PreviewController

    init(preview: PreviewController) { self.preview = preview }

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                InspectorTabs(selection: $model.inspectorTab)
                // The toolbar no longer has an inspector button; this (or ⌥⌘I) puts it away.
                Button { model.showInspector = false } label: {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Close (⌥⌘I)")
                .accessibilityLabel("Close inspector")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            Divider()
            Form {
                if model.input == nil {
                    NeedsVideo(what: model.inspectorTab.needs)
                } else {
                    switch model.inspectorTab {
                    case .text:
                        TextSection(preview: preview)
                        CardsSection()
                    case .camera:
                        CameraSection(preview: preview)
                    case .taps:
                        TapsSection(preview: preview)
                    case .audio:
                        AudioSection(preview: preview)
                    case .blur:
                        PrivacySection(preview: preview)
                    }
                }
            }
            .formStyle(.grouped)
        }
    }
}

/// The inspector's tabs: the system's segmented control, sized by SwiftUI's layout alone.
///
/// As a SwiftUI `Picker` the control kept a natural width of its own, 320 points, which is more
/// than the column gives it (256 of the column's 300). Each change of selection had AppKit
/// widen the inspector to 364 points to fit it, and SwiftUI's next layout put 300 back, so the
/// inspector, and the canvas beside it, jumped between the two as the tabs were clicked. Here
/// the control has no width of its own to insist on.
struct InspectorTabs: NSViewRepresentable {
    @Binding var selection: InspectorTab

    final class Control: NSSegmentedControl {
        override var intrinsicContentSize: NSSize {
            NSSize(width: NSView.noIntrinsicMetric, height: super.intrinsicContentSize.height)
        }
    }

    @MainActor final class Coordinator: NSObject {
        var selection: Binding<InspectorTab>
        init(_ selection: Binding<InspectorTab>) { self.selection = selection }

        @objc func changed(_ sender: NSSegmentedControl) {
            let tabs = InspectorTab.allCases
            if tabs.indices.contains(sender.selectedSegment) { selection.wrappedValue = tabs[sender.selectedSegment] }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator($selection) }

    func makeNSView(context: Context) -> Control {
        let control = Control(labels: InspectorTab.allCases.map(\.rawValue), trackingMode: .selectOne,
                              target: context.coordinator, action: #selector(Coordinator.changed(_:)))
        control.segmentDistribution = .fillEqually
        control.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        control.setContentHuggingPriority(.defaultLow, for: .horizontal)
        control.setAccessibilityLabel("Inspector")
        return control
    }

    func updateNSView(_ control: Control, context: Context) {
        context.coordinator.selection = $selection
        let index = InspectorTab.allCases.firstIndex(of: selection) ?? 0
        if control.selectedSegment != index { control.selectedSegment = index }
    }

    /// As wide as it is given (the segments share it equally), and the control's own height.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Control, context: Context) -> CGSize? {
        let natural = nsView.fittingSize
        return CGSize(width: proposal.width ?? 256, height: natural.height)
    }
}

// MARK: Style sections (shown in Style mode's Fine-tune panel)

struct BackgroundSection: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController

    var body: some View {
        @Bindable var model = model
        Section {
            Picker("Style", selection: $model.backgroundMode) {
                ForEach(BackgroundMode.allCases) { Text($0.title).tag($0) }
            }
            switch model.backgroundMode {
            case .auto:
                LabeledContent(preview.isStill ? "From screenshot" : "From video") { PaletteSwatches(colors: preview.palette) }
                if preview.palette.count == 2 {
                    Button("Edit as Gradient") { model.usePaletteAsGradient() }
                        .help("Start a custom gradient from the video's colours")
                }
            case .gradient:
                ColorPicker("Top", selection: $model.color1, supportsOpacity: false)
                ColorPicker("Bottom", selection: $model.color2, supportsOpacity: false)
                if preview.palette.count == 2 {
                    LabeledContent(preview.isStill ? "From screenshot" : "From video") {
                        Button { model.usePaletteAsGradient() } label: { PaletteSwatches(colors: preview.palette) }
                            .buttonStyle(.plain)
                            .help("Use the video's colours")
                    }
                }
            case .solid:
                ColorPicker("Colour", selection: $model.color1, supportsOpacity: false)
            case .image:
                LabeledContent("Image") {
                    Button(model.backgroundImage?.lastPathComponent ?? "Choose…") { model.chooseBackgroundImage() }
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            case .blur:
                Text("The recording itself, blurred and dimmed behind the device.")
                    .font(.callout).foregroundStyle(.secondary)
            case .video:
                LabeledContent("Video") {
                    Button(model.backgroundVideo?.lastPathComponent ?? "Choose…") { model.chooseBackgroundVideo() }
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                ValueSlider("Soften", value: $model.style.bgVideoBlur, in: 0...1, format: .percent)
                    .help("Blurs the background video so the device stays the subject")
                ValueSlider("Darken", value: $model.style.bgVideoDim, in: 0...0.9, format: .percent)
            case .transparent:
                Text("Nothing behind the device: export a PNG or ProRes 4444 video to keep the transparency.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if [.auto, .gradient, .solid].contains(model.backgroundMode) {
                Picker("Pattern", selection: $model.style.pattern) {
                    ForEach(BackgroundPattern.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                if model.style.pattern != .none {
                    ColorPicker("Pattern Colour", selection: Binding(get: { model.color(model.style.patternColor) },
                                                                      set: { model.style.patternColor = model.rgbColor($0) }),
                                supportsOpacity: false)
                    ValueSlider("Opacity", value: $model.style.patternOpacity, in: 0.02...0.6, format: .percent)
                    ValueSlider("Spacing", value: $model.style.patternSize, in: 0.01...0.2, format: .percent)
                    ValueSlider("Weight", value: $model.style.patternWeight, in: 0.05...0.9, format: .percent)
                    ValueSlider("Rotation", value: $model.style.patternRotationDeg, in: -90...90, format: .degrees)
                }
            }
        } header: {
            Label("Background", systemImage: "square.fill.on.square.fill")
        }

    }
}

struct DeviceSection: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController

    var body: some View {
        @Bindable var model = model
        Section {
            DeviceModelPicker(genericName: model.input != nil ? preview.deviceName : nil)
            if model.style.deviceModel.isEmpty {
                if !model.style.flat && !model.style.clay {
                    Picker("Colour", selection: $model.style.deviceColor) {
                        Text("Silver").tag(DeviceColor.silver)
                        Text("Black").tag(DeviceColor.black)
                        Text("Blue").tag(DeviceColor.blue)
                        Text("Orange").tag(DeviceColor.orange)
                    }
                    // The Android phone carries no mark.
                    if model.style.deviceSize != .android || preview.deviceName == "Tablet" {
                        Toggle("Logo", isOn: $model.style.deviceLogo)
                            .help("The Apple logo on the back of the device. It is Apple's trademark: turn it off for a plain back.")
                    }
                }
                Picker("Look", selection: $model.style.flat) {
                    Text("Realistic").tag(false)
                    Text("Flat").tag(true)
                }
                .pickerStyle(.segmented)
                .help("Realistic: metal frame and glass. Flat: a thin matte bezel, like a 2D mockup.")
                ValueSlider("Corner radius", value: $model.style.cornerRadius, in: 0...1, format: .percent)
            }
            if preview.isStill && preview.videoSize.height > 0 && preview.videoSize.width / preview.videoSize.height < 0.42 {
                Toggle("Scroll Long Screenshot", isOn: $model.style.scrollScreen)
                    .help("Shows the top of the screenshot and scrolls down to the bottom over the video")
            }
            Toggle("Clay", isOn: $model.style.clay)
                .help("The whole device in one soft matte colour, like a clay model. The screen still shows your recording.")
            if model.style.clay {
                ColorPicker("Clay Colour", selection: Binding(get: { model.color(model.style.clayColor) },
                                                              set: { model.style.clayColor = model.rgbColor($0) }),
                            supportsOpacity: false)
            }
            ValueSlider("Size", value: $model.style.deviceScale, in: 0.4...1.6, format: .percent)
            DevicePlacementControls()
        } header: {
            Label("Device", systemImage: "iphone")
        }

    }
}

struct ShadowLightSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Section {
            ValueSlider("Softness", value: $model.style.shadowSoftness, in: 0...1, format: .percent)
            ValueSlider("Opacity", value: $model.style.shadowOpacity, in: 0...1, format: .percent)
            ValueSlider("Light angle", value: $model.style.lightAngleDeg, in: -180...180, format: .degrees)
            Picker("Studio", selection: $model.style.studio) {
                ForEach(Studio.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            ValueSlider("Brightness", value: $model.style.envIntensity, in: 0.2...2.5, format: .multiplier)
            ValueSlider("Turn", value: $model.style.envYawDeg, in: -180...180, format: .degrees)
            ValueSlider("Screen light", value: $model.style.screenLight, in: 0...1, format: .percent)
            ValueSlider("Bloom", value: $model.style.bloom, in: 0...1, format: .percent)
            if model.style.bloom > 0 {
                ValueSlider("Threshold", value: $model.style.bloomThreshold, in: 0.5...1.5, format: .multiplier)
                ValueSlider("Spread", value: $model.style.bloomSpread, in: 0...1, format: .percent)
            }
            ValueSlider("Lens blur", value: $model.style.lensBlur, in: 0...1, format: .percent)
            if model.style.lensBlur > 0 {
                ValueSlider("Focus", value: $model.style.focusOffset, in: -1...1, format: .multiplier)
            }
            Toggle("Reflection", isOn: Binding(
                get: { model.style.reflection > 0 },
                set: { model.style.reflection = $0 ? 0.6 : 0 }))
            if model.style.reflection > 0 {
                ValueSlider("Strength", value: $model.style.reflection, in: 0.05...1, format: .percent)
            }
        } header: {
            Label("Shadow & Light", systemImage: "sun.max")
        }

    }
}

struct MotionTuningSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Section {
            ValueSlider("Speed", value: $model.style.motionSpeed, in: 0.5...2, format: .multiplier)
            ValueSlider("Bounciness", value: $model.style.motionBounce, in: 0...1, format: .bounce)
            ValueSlider("Motion blur", value: $model.style.motionBlur, in: 0...1, format: .percent)
            if model.motion != .static {
                Button("Edit as Keyframes") { model.editMotionAsKeyframes() }
                    .help("Turn this motion into device keyframes you can change one by one (it stops following Speed and Bounciness)")
            }
            Picker("Enter", selection: Binding(get: { model.entrance }, set: { model.setEntrance($0) })) {
                Text("With the Motion").tag(TransitionKind?.none)
                ForEach(TransitionKind.allCases, id: \.self) { Text($0.title).tag(TransitionKind?.some($0)) }
            }
            .help("How the device arrives at the start of the video, on top of the motion preset")
            Picker("Leave", selection: Binding(get: { model.exitMove }, set: { model.setExit($0) })) {
                Text("Stay").tag(TransitionKind?.none)
                ForEach(TransitionKind.allCases, id: \.self) { Text($0.title).tag(TransitionKind?.some($0)) }
            }
            .help("How the device leaves at the end of the video")
        } header: {
            Label("Motion", systemImage: "wind")
        } footer: {
            Text(model.currentPreset.summary).font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct ResetStylingSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            Button("Reset All Styling") { model.style = model.restingStyle }
                .frame(maxWidth: .infinity)
        }
    }
}

enum SliderFormat { case percent, degrees, multiplier, bounce, seconds, millimetres, points }

/// A title's size as it is shown everywhere: in points on a 1080p video (the value itself is a
/// fraction of the frame's shorter side).
func titlePoints(_ size: Float) -> String { "\(Int((size * 1080).rounded())) pt" }

struct ValueSlider: View {
    let title: String
    @Binding var value: Float
    let range: ClosedRange<Float>
    let format: SliderFormat

    init(_ title: String, value: Binding<Float>, in range: ClosedRange<Float>, format: SliderFormat) {
        self.title = title
        _value = value
        self.range = range
        self.format = format
    }

    private var text: String {
        switch format {
        case .percent: return "\(Int((value * 100).rounded()))%"
        case .degrees: return "\(Int(value.rounded()))°"
        case .multiplier: return String(format: "%.1f×", value)
        case .seconds: return String(format: "%.1f s", value)
        case .millimetres: return "\(Int(value.rounded())) mm"
        case .points: return titlePoints(value)
        case .bounce:
            return value < 0.2 ? "None" : value < 0.4 ? "Low" : value <= 0.6 ? "Normal" : value < 0.8 ? "High" : "Max"
        }
    }

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                Slider(value: $value, in: range)
                    .controlSize(.small)
                    .accessibilityLabel(title)
                    .accessibilityValue(text)
                Text(text)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 46, alignment: .trailing)
                    .accessibilityHidden(true)
            }
        }
    }
}

struct PaletteSwatches: View {
    let colors: [Rgb]

    var body: some View {
        HStack(spacing: 4) {
            if colors.isEmpty {
                Text("—").foregroundStyle(.secondary)
            }
            ForEach(Array(colors.enumerated()), id: \.offset) { _, c in
                Circle()
                    .fill(Color(.sRGB, red: Double(c.r), green: Double(c.g), blue: Double(c.b)))
                    .frame(width: 18, height: 18)
                    .overlay { Circle().strokeBorder(.primary.opacity(0.15)) }
            }
            if colors.count == 2 {
                LinearGradient(colors: colors.map { Color(.sRGB, red: Double($0.r), green: Double($0.g), blue: Double($0.b)) },
                               startPoint: .top, endPoint: .bottom)
                    .frame(width: 34, height: 18)
                    .clipShape(Capsule())
                    .overlay { Capsule().strokeBorder(.primary.opacity(0.15)) }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Colours picked from the video")
    }
}

struct TapsSection: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController

    private var sourceText: String {
        let n = model.touches.tracks.count
        let what = n == 1 ? "1 tap" : "\(n) taps"
        switch model.touches.source {
        case .detected: return "\(what) found"
        case .imported: return "\(what) imported"
        case .manual: return "\(what) added"
        case .none: return "No taps"
        }
    }

    var body: some View {
        @Bindable var model = model
        Section {
            HStack(spacing: 8) {
                if model.detectingTaps {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: model.touches.isEmpty ? "hand.tap" : "hand.tap.fill")
                        .foregroundStyle(model.touches.isEmpty ? Color.secondary : Color.accentColor)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.detectingTaps ? "Looking for taps…" : sourceText)
                    if !model.tapStatus.isEmpty && !model.detectingTaps && !model.touches.isEmpty {
                        Text(model.tapStatus).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Menu {
                    if !preview.isStill {
                        Button("Find Taps in Recording") { model.detectTaps() }
                    }
                    Button("Import Tap Log…") { model.importTapLog() }
                    Divider()
                    Button("Remove All Taps", role: .destructive) { model.clearTaps() }
                        .disabled(model.touches.isEmpty)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Find, import or clear taps")
                .accessibilityLabel("Tap options")
            }

            Toggle(isOn: $model.addingTaps) {
                Label("Click Preview to Add Taps", systemImage: "cursorarrow.click.2")
            }
            .help("Pause where the finger lands, then click that spot on the device")

            if !model.touches.isEmpty {
                ForEach(Array(model.touches.tracks.enumerated()), id: \.element.begin) { i, track in
                    TapRow(index: i, track: track)
                }
            }

            // Ripple and zoom settings only matter once there are taps.
            if !model.touches.isEmpty {
            Toggle("Ripples", isOn: Binding(
                get: { model.style.rippleSize > 0 },
                set: { model.style.rippleSize = $0 ? 0.4 : 0 }))
            if model.style.rippleSize > 0 {
                ValueSlider("Size", value: $model.style.rippleSize, in: 0.1...1, format: .percent)
                Picker("Colour", selection: $model.style.rippleAutoColor) {
                    Text("From Background").tag(true)
                    Text("Custom").tag(false)
                }
                if !model.style.rippleAutoColor {
                    ColorPicker("Custom colour", selection: Binding(
                        get: { model.color(model.style.rippleColor) },
                        set: { model.style.rippleColor = model.rgbColor($0) }), supportsOpacity: false)
                }
            }
            if model.touches.source == .detected {
                Toggle("Remove Recorded Touch Dots", isOn: $model.style.hideIndicators)
                    .help("Paints over the grey touch indicators that were recorded into the video")
            }
            Toggle(isOn: Binding(
                get: { model.style.autoZoom > 0 },
                set: { model.style.autoZoom = $0 ? 0.5 : 0 })) {
                Label("Auto-Zoom to Taps", systemImage: "plus.magnifyingglass")
            }
            .disabled(model.touches.isEmpty)
            .help("The camera pushes in on each tap, holds, then springs back. Works best with calmer presets like Float or Still.")
            if model.style.autoZoom > 0 {
                ValueSlider("Zoom", value: $model.style.autoZoom, in: 0.1...1, format: .percent)
                ValueSlider("Hold", value: $model.style.zoomHold, in: 0.2...3, format: .seconds)
            }
            }
        } header: {
            Label("Taps", systemImage: "hand.tap")
        }
    }
}

struct TapRow: View {
    @Environment(AppModel.self) private var model
    let index: Int
    let track: TouchTrack
    @State private var hovering = false

    private var editedTime: Double? { model.editedTime(ofSource: track.begin) }

    private var isSelected: Bool {
        guard let editedTime, case .tap(let t) = model.selection else { return false }
        return abs(t - editedTime) < 0.02
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: track.isDrag ? "hand.draw" : "hand.point.up.left")
                .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                .frame(width: 16)
                .accessibilityHidden(true)
            Button {
                model.preview.pause()
                if let t = editedTime {
                    model.select(.tap(t))
                    model.preview.seek(to: max(0, t - 0.3))
                }
            } label: {
                Text(formatTime(track.begin))
                    .monospacedDigit()
                    .fontWeight(isSelected ? .semibold : .regular)
            }
            .buttonStyle(.plain)
            .help("Jump to this tap")
            Text(track.isDrag ? "Drag" : "Tap").foregroundStyle(.secondary)
            Spacer()
            if let t = editedTime {
                Button {
                    model.zoomToTap(atEdited: t)
                } label: {
                    Image(systemName: "plus.viewfinder")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(isSelected || hovering ? Color.accentColor : .secondary)
                .opacity(hovering || isSelected ? 1 : 0.45)
                .help("Add a zoom to this tap")
                .accessibilityLabel("Zoom to tap at \(formatTime(track.begin))")
            }
            Button {
                model.removeTap(at: index)
            } label: {
                Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .opacity(hovering || isSelected ? 1 : 0.35)
            .help("Remove this tap")
            .accessibilityLabel("Remove tap at \(formatTime(track.begin))")
        }
        .onHover { hovering = $0 }
        .accessibilityElement(children: .contain)
    }
}

struct AudioSection: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController

    private func binding<T>(_ id: UUID, _ key: WritableKeyPath<AudioClip, T>, _ fallback: T) -> Binding<T> {
        Binding(get: { model.audio.clips.first { $0.id == id }?[keyPath: key] ?? fallback },
                set: { v in if let i = model.audio.clips.firstIndex(where: { $0.id == id }) { model.audio.clips[i][keyPath: key] = v } })
    }

    private func seconds(_ id: UUID, _ key: WritableKeyPath<AudioClip, Double>) -> Binding<Float> {
        let b = binding(id, key, 0)
        return Binding(get: { Float(b.wrappedValue) }, set: { b.wrappedValue = Double($0) })
    }

    var body: some View {
        @Bindable var model = model
        Section {
            if preview.hasRecordingAudio {
                ValueSlider("Recording", value: $model.audio.recordingVolume, in: 0...1, format: .percent)
                    .help("The recording's own sound. 0% mutes it.")
            }
            HStack {
                Button { model.addAudio(lane: .music) } label: { Label("Music…", systemImage: "music.note") }
                Button { model.addAudio(lane: .voice) } label: { Label("Voice…", systemImage: "mic") }
                Button { model.addAudio(lane: .effects) } label: { Label("Sound…", systemImage: "speaker.wave.2") }
            }
            .help("Add a music track, a voice-over or sound effects (at the playhead)")
            ForEach(model.audio.clips) { clip in
                let selected = model.selectedAudio == clip.id
                HStack(spacing: 8) {
                    Image(systemName: clip.lane == .music ? "music.note" : clip.lane == .voice ? "mic" : "speaker.wave.2")
                        .foregroundStyle(selected ? Color.accentColor : .secondary).frame(width: 18)
                    Text(clip.name).lineLimit(1).truncationMode(.middle).fontWeight(selected ? .semibold : .regular)
                    Spacer()
                    Text(formatTime(clip.start)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    Button { model.removeAudio(clip.id) } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.borderless).foregroundStyle(.secondary)
                        .accessibilityLabel("Remove \(clip.name)")
                }
                .contentShape(Rectangle())
                .onTapGesture { model.select(.audio(clip.id)) }
            }
            if let id = model.selectedAudio, let clip = model.audio.clips.first(where: { $0.id == id }) {
                ValueSlider("Volume", value: binding(id, \.volume, 0.8), in: 0...1.5, format: .percent)
                ValueSlider("Starts", value: seconds(id, \.start), in: 0...Float(model.outputLength), format: .seconds)
                ValueSlider("Start in file", value: seconds(id, \.sourceIn), in: 0...Float(max(1, model.audioLengths[clip.url] ?? 60)), format: .seconds)
                    .help("Skip into the file (an intro, say)")
                ValueSlider("Fade in", value: seconds(id, \.fadeIn), in: 0...5, format: .seconds)
                ValueSlider("Fade out", value: seconds(id, \.fadeOut), in: 0...6, format: .seconds)
                Toggle("Loop to the End", isOn: Binding(
                    get: { clip.loop },
                    set: { v in model.updateAudio(id) { $0.loop = v; $0.duration = nil } }))
                if preview.hasRecordingAudio {
                    Toggle("Lower Under Recording Sound", isOn: binding(id, \.duck, false))
                }
                if !model.editedTouches.tracks.isEmpty {
                    Button("Put on Every Tap") { model.placeOnEveryTap(id) }
                        .help("A copy of this sound starting at each tap, on the Sound Effects lane")
                }
            }
        } header: {
            Label("Audio", systemImage: "speaker.wave.2")
        }
    }
}

struct TextSection: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController

    private var selectedIndex: Int? { model.titles.firstIndex { $0.id == model.selectedTitle } }

    var body: some View {
        @Bindable var model = model
        Section {
            ForEach(model.titles) { title in
                TitleRow(title: title, selected: title.id == model.selectedTitle)
            }
            Button {
                model.addTitle()
            } label: {
                Label("Add Title at Playhead", systemImage: "plus")
            }
            .buttonStyle(.borderless)
            if let i = selectedIndex {
                TitleEditor(title: $model.titles[i], length: max(0.5, preview.trimEnd - preview.trimStart))
            }
        } header: {
            Label("Text", systemImage: "textformat")
        }
    }
}

struct TitleRow: View {
    @Environment(AppModel.self) private var model
    let title: Title
    let selected: Bool
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "textformat").foregroundStyle(selected ? Color.accentColor : .secondary)
                .accessibilityHidden(true)
            Text(title.text.split(separator: "\n").first.map(String.init) ?? "")
                .lineLimit(1)
                .fontWeight(selected ? .semibold : .regular)
            Spacer()
            Text(formatTime(title.start)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            Button {
                model.removeTitle(title.id)
            } label: {
                Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .opacity(hovering || selected ? 1 : 0.35)
            .help("Delete this title")
            .accessibilityLabel("Delete title")
        }
        .contentShape(Rectangle())
        .onTapGesture {
            model.selectedTitle = selected ? nil : title.id
            if !selected {
                model.preview.pause()
                model.preview.seek(to: model.preview.trimStart + title.start + min(0.8, title.duration * 0.5))
            }
        }
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Copy Style") { model.selectedTitle = title.id; model.copyStyle() }
            Button("Paste Style") { model.selectedTitle = title.id; model.pasteStyle() }
            Button("Paste Style to All Titles") { model.pasteStyle(toAllTitles: true) }
        }
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

struct TitleEditor: View {
    @Environment(AppModel.self) private var model
    @Binding var title: Title
    let length: Double
    @FocusState private var textFocused: Bool

    private func color(_ key: WritableKeyPath<Title, Rgb>) -> Binding<Color> {
        Binding(get: { model.color(title[keyPath: key]) }, set: { title[keyPath: key] = model.rgbColor($0) })
    }

    private func seconds(_ key: WritableKeyPath<Title, Double>) -> Binding<Float> {
        Binding(get: { Float(title[keyPath: key]) }, set: { title[keyPath: key] = Double($0) })
    }

    private var position: Binding<String> {
        Binding(get: {
            switch title.y {
            case 0.07...0.16: return "top"
            case 0.49...0.51: return "middle"
            case 0.86...0.88: return "bottom"
            default: return "custom"
            }
        }, set: {
            switch $0 {
            case "top": title.y = 0.1
            case "middle": title.y = 0.5
            case "bottom": title.y = 0.87
            default: break
            }
            if $0 != "custom" { title.x = 0.5 }
        })
    }

    var body: some View {
        TextField("Text", text: $title.text, axis: .vertical)
            .lineLimit(1...4)
            .textFieldStyle(.roundedBorder)
            .focused($textFocused)
            .onAppear {
                if model.editingTitle == title.id { textFocused = true }
            }
            .onChange(of: model.editingTitle) { _, id in
                if id == title.id { textFocused = true }
            }
            .onChange(of: textFocused) { _, focused in
                if !focused && model.editingTitle == title.id { model.editingTitle = nil }
            }
            .onExitCommand { textFocused = false; model.editingTitle = nil }
        LabeledContent("Style") {
            Menu(TitlePreset.matching(title)?.name ?? "Custom") {
                ForEach(TitlePreset.all, id: \.name) { preset in
                    Button {
                        preset.apply(&title)
                    } label: {
                        if TitlePreset.matching(title)?.name == preset.name {
                            Label(preset.name, systemImage: "checkmark")
                        } else {
                            Text(preset.name)
                        }
                    }
                }
            }
            .fixedSize()
        }
        Picker("Font", selection: $title.font) {
            ForEach(TitleRenderer.fontChoices, id: \.self) { Text($0).tag($0) }
        }
        Picker("Weight", selection: $title.weight) {
            ForEach(TitleWeight.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
        }
        Picker("Alignment", selection: $title.align) {
            Image(systemName: "text.alignleft").tag(TitleAlign.left)
            Image(systemName: "text.aligncenter").tag(TitleAlign.center)
            Image(systemName: "text.alignright").tag(TitleAlign.right)
        }
        .pickerStyle(.segmented)
        ValueSlider("Size", value: $title.size, in: 0.03...0.16, format: .points)
            .help("Text size, in points on a 1080p video")
        swatchRow("Colour", selection: $title.color)
        Picker("Background", selection: $title.background) {
            Text("None").tag(TitleBackground.none)
            Text("Pill").tag(TitleBackground.pill)
            Text("Box").tag(TitleBackground.box)
        }
        .pickerStyle(.segmented)
        if title.background != .none {
            swatchRow("Background colour", selection: $title.backgroundColor)
        }
        Toggle("Outline", isOn: $title.stroke)
        if title.stroke {
            swatchRow("Outline colour", selection: $title.strokeColor)
        }
        Toggle("Shadow", isOn: $title.shadow)
        Picker("Position", selection: position) {
            Text("Top").tag("top")
            Text("Middle").tag("middle")
            Text("Bottom").tag("bottom")
            Text("Custom").tag("custom")
        }
        if let band = model.coveredBand(of: title) {
            CoveredTitleWarning(band: band) { model.moveClear(title.id) }
        }
        ValueSlider("Across", value: $title.x, in: 0...1, format: .percent)
        ValueSlider("Down", value: $title.y, in: 0...1, format: .percent)
        Picker("Layer", selection: $title.depth) {
            Text("In Front").tag(LayerDepth.front)
            Text("Behind Device").tag(LayerDepth.back)
            Text("In 3D Scene").tag(LayerDepth.scene)
        }
        .help("In 3D Scene: the title sits beside the device and moves with the camera")
        ValueSlider("Starts", value: seconds(\.start), in: 0...Float(length), format: .seconds)
        ValueSlider("Lasts", value: seconds(\.duration), in: 0.5...max(0.6, Float(length)), format: .seconds)
        TextAnimPicker(label: "Enters", selection: $title.animIn)
        TextAnimPicker(label: "Leaves", selection: $title.animOut)
    }

    /// Quick swatches (white, black, palette from the video) alongside the full colour picker.
    private func swatchRow(_ label: String, selection: Binding<Rgb>) -> some View {
        let video = model.preview.palette
        let swatches = [Rgb(r: 1, g: 1, b: 1), Rgb(r: 0, g: 0, b: 0)] + video
        return LabeledContent(label) {
            HStack(spacing: 6) {
                ForEach(Array(swatches.enumerated()), id: \.offset) { idx, c in
                    let on = abs(c.r - selection.wrappedValue.r) + abs(c.g - selection.wrappedValue.g) + abs(c.b - selection.wrappedValue.b) < 0.02
                    Button {
                        selection.wrappedValue = c
                    } label: {
                        Circle()
                            .fill(model.color(c))
                            .overlay(Circle().strokeBorder(on ? Color.accentColor : Color.secondary.opacity(0.4), lineWidth: on ? 2 : 1))
                            .frame(width: 17, height: 17)
                    }
                    .buttonStyle(.plain)
                    .help(idx == 0 ? "White" : idx == 1 ? "Black" : "From the video")
                    .accessibilityLabel(idx == 0 ? "White" : idx == 1 ? "Black" : "Video palette colour \(idx - 1)")
                }
                ColorPicker("", selection: Binding(get: { model.color(selection.wrappedValue) },
                                                   set: { selection.wrappedValue = model.rgbColor($0) }),
                            supportsOpacity: false)
                    .labelsHidden()
                    .help("Any colour")
            }
        }
    }
}

/// Shown under a title's position when a vertical video's title sits where social apps draw
/// their own interface.
struct CoveredTitleWarning: View {
    @Environment(AppModel.self) private var model
    let band: AppModel.CoveredBand
    let moveClear: () -> Void

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 6) {
            Label(band.explanation, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("Move Clear", action: moveClear)
                    .help("Moves the title just inside the part of the video that stays visible")
                Toggle("Show Zones", isOn: $model.showSafeZones)
                    .toggleStyle(.button)
                    .help("Shows on the canvas where the apps' own interface goes (View > Show Social Safe Zones)")
            }
            .controlSize(.small)
        }
    }
}

struct CardsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Section {
            Toggle("Intro Card", isOn: $model.cards.intro)
                .help("A title card that opens the video, then fades to the device")
            Toggle("Outro Card", isOn: $model.cards.outro)
                .help("A closing card that fades in over the end")
            if model.cards.intro || model.cards.outro {
                TextField("Name", text: $model.cards.name, prompt: Text("App Name"))
                    .textFieldStyle(.roundedBorder)
                TextField("Tagline", text: $model.cards.tagline, prompt: Text("Optional"))
                    .textFieldStyle(.roundedBorder)
                LabeledContent("Logo") {
                    if let logo = model.cards.logo {
                        HStack(spacing: 6) {
                            Text(logo.lastPathComponent).lineLimit(1).truncationMode(.middle)
                            Button {
                                model.cards.logo = nil
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Remove logo")
                        }
                    } else {
                        Button("Choose…") { model.chooseLogo() }
                    }
                }
                Picker("Layout", selection: $model.cards.layout) {
                    ForEach(CardLayout.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .help("Where the logo sits next to the name and tagline")
                Picker("Logo", selection: $model.cards.logoAnim) {
                    ForEach([("Pop", TextAnim.pop), ("Rise", .rise), ("Fade", .fade), ("Orbit", .orbit),
                             ("Swoop", .swoop), ("Zoom", .zoom), ("Twist", .swing)], id: \.0) { Text($0.0).tag($0.1) }
                }
                .help("How the logo arrives")
                TextAnimPicker(label: "Text", selection: $model.cards.textAnim)
                    .help("How the name and tagline arrive")
                ValueSlider("Length", value: Binding(get: { Float(model.cards.duration) },
                                                    set: { model.cards.duration = Double($0) }),
                            in: 1.5...5, format: .seconds)
            }
        } header: {
            Label("Intro & Outro", systemImage: "rectangle.on.rectangle")
        }
    }
}

struct CameraSection: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController

    var body: some View {
        @Bindable var model = model
        Section {
            ForEach(model.shots) { shot in
                ShotRow(shot: shot, selected: shot.id == model.selectedShot)
            }
            Menu {
                ForEach(CameraMoveKind.choices, id: \.name) { c in
                    Button {
                        model.addShot(c.kind)
                    } label: {
                        Label(c.kind == .zoomToArea ? "Zoom to Area…" : c.name, systemImage: c.symbol)
                    }
                }
                Divider()
                Button {
                    model.addDeviceMove()
                } label: {
                    Label("Device Move", systemImage: "iphone.gen3")
                }
                Divider()
                Button {
                    model.directCamera()
                } label: {
                    Label("Direct the Whole Video", systemImage: "film.stack")
                }
                .help("One flowing camera move that visits each tap (or the top, middle and bottom of the screen). Replaces the camera moves")
            } label: {
                Label("Add Move at Playhead", systemImage: "plus")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            if let i = model.shots.firstIndex(where: { $0.id == model.selectedShot }) {
                ShotEditor(shot: $model.shots[i], length: max(0.5, preview.trimEnd - preview.trimStart))
            }
        } header: {
            Label("Camera", systemImage: "video")
        }
    }
}

struct ShotRow: View {
    @Environment(AppModel.self) private var model
    let shot: CameraShot
    let selected: Bool
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: shot.displaySymbol)
                .foregroundStyle(selected ? Color.purple : .secondary)
                .frame(width: 18)
                .accessibilityHidden(true)
            Text(shot.displayTitle).fontWeight(selected ? .semibold : .regular)
            Spacer()
            Text("\(formatTime(shot.start)) – \(formatTime(shot.start + shot.duration))")
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            Button {
                model.removeShot(shot.id)
            } label: {
                Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .opacity(hovering || selected ? 1 : 0.35)
            .help("Delete this move")
            .accessibilityLabel("Delete \(shot.displayTitle)")
        }
        .contentShape(Rectangle())
        .onTapGesture {
            model.selectedShot = selected ? nil : shot.id
            if !selected {
                model.preview.pause()
                model.preview.seek(to: model.preview.trimStart + shot.start + shot.duration / 2)
            }
        }
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

struct ShotEditor: View {
    @Environment(AppModel.self) private var model
    @Binding var shot: CameraShot
    let length: Double

    private func seconds(_ key: WritableKeyPath<CameraShot, Double>) -> Binding<Float> {
        Binding(get: { Float(shot[keyPath: key]) }, set: { shot[keyPath: key] = Double($0) })
    }

    var body: some View {
        if !shot.isDevice {
            Picker("Move", selection: $shot.kind) {
                ForEach(CameraMoveKind.choices.filter { $0.kind != .keyframes || shot.kind == .keyframes }, id: \.name) {
                    Label($0.name, systemImage: $0.symbol).tag($0.kind)
                }
            }
        }
        ValueSlider("Starts", value: seconds(\.start), in: 0...Float(length), format: .seconds)
        ValueSlider("Lasts", value: seconds(\.duration), in: 1...max(1.1, Float(length)), format: .seconds)
        if shot.kind == .keyframes {
            KeyframeEditor(shot: $shot)
        } else if shot.kind == .zoomToArea {
            LabeledContent("Area") {
                HStack(spacing: 6) {
                    Button("Edit on Canvas") {
                        // Just before the zoom, the area shows at its real size on the device.
                        model.preview.pause()
                        model.preview.seek(to: model.preview.trimStart + shot.start)
                    }
                    .help("Shows the area on the device: drag it, or drag a corner to resize")
                    Button("Redraw…") { model.redrawZoom(shot.id) }
                }
            }
        } else {
            ValueSlider("Amount", value: $shot.amount, in: 0...1, format: .percent)
            if shot.canEditAsKeyframes {
                LabeledContent("Shape") {
                    Button("Edit as Keyframes") { model.editAsKeyframes(shot.id) }
                        .help("Turns this move into a custom move with the same shape, so you can reshape it")
                }
            }
        }
    }
}

struct PrivacySection: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController

    private func edge(_ key: WritableKeyPath<CropSettings, Float>) -> Binding<Float> {
        Binding(get: { model.crop[keyPath: key] }, set: { model.crop[keyPath: key] = $0 })
    }

    var body: some View {
        @Bindable var model = model
        Section {
            Toggle("Hide Status Bar", isOn: Binding(
                get: { model.crop.top >= CropSettings.statusBar - 0.001 },
                set: { model.crop.top = $0 ? CropSettings.statusBar : 0 }))
                .help("Crops the clock, signal and battery off the top of the recording")
            Toggle("Hide Home Indicator", isOn: Binding(
                get: { model.crop.bottom >= CropSettings.homeIndicator - 0.001 },
                set: { model.crop.bottom = $0 ? CropSettings.homeIndicator : 0 }))
            DisclosureGroup("Crop Edges") {
                ValueSlider("Top", value: edge(\.top), in: 0...0.4, format: .percent)
                ValueSlider("Bottom", value: edge(\.bottom), in: 0...0.4, format: .percent)
                ValueSlider("Left", value: edge(\.left), in: 0...0.4, format: .percent)
                ValueSlider("Right", value: edge(\.right), in: 0...0.4, format: .percent)
            }

            HStack(spacing: 8) {
                Button {
                    model.findPrivateInfo()
                } label: {
                    Label("Find Private Info", systemImage: "text.viewfinder")
                }
                .buttonStyle(.borderless)
                .disabled(model.scanningPrivacy)
                .help("Reads the recording on this Mac and blurs emails, phone numbers, card and bank account numbers and API keys")
                Spacer()
                if model.scanningPrivacy { ProgressView().controlSize(.small) }
            }
            Button {
                model.drawCensor()
            } label: {
                Label("Blur an Area…", systemImage: "eye.slash")
            }
            .buttonStyle(.borderless)
            .help("Drag over anything else to hide")
            if !model.privacyStatus.isEmpty {
                Text(model.privacyStatus).font(.caption).foregroundStyle(.secondary)
            }
            let found = Dictionary(grouping: model.censors.filter { $0.label != "Area" }, by: \.label)
            ForEach(found.keys.sorted(), id: \.self) { label in
                FoundRow(label: label, count: found[label]?.count ?? 0)
            }
            ForEach(model.censors.filter { $0.label == "Area" }) { c in
                CensorRow(censor: c, selected: c.id == model.selectedCensor)
            }
            if let i = model.censors.firstIndex(where: { $0.id == model.selectedCensor }), !preview.isStill {
                Toggle("Whole Video", isOn: $model.censors[i].wholeVideo)
                if !model.censors[i].wholeVideo {
                    // A blur's times are in the recording's seconds, before cuts and speed changes.
                    let maxStart = max(0.0, model.sourceDuration - 0.2)
                    ValueSlider("Starts", value: Binding(get: { Float(model.censors[i].start) },
                                                         set: {
                                                             let len = max(0.2, model.censors[i].end - model.censors[i].start)
                                                             let s = min(max(0, Double($0)), maxStart)
                                                             model.censors[i].start = s
                                                             model.censors[i].end = min(model.sourceDuration, max(s + 0.2, s + len))
                                                         }),
                                in: 0...Float(max(0.2, maxStart)), format: .seconds)
                    let maxLen = max(0.2, model.sourceDuration - model.censors[i].start)
                    ValueSlider("Lasts", value: Binding(get: { Float(max(0.2, model.censors[i].end - model.censors[i].start)) },
                                                        set: { model.censors[i].end = min(model.sourceDuration, model.censors[i].start + max(0.2, Double($0))) }),
                                in: 0.2...Float(max(0.4, maxLen)), format: .seconds)
                }
            }
        } header: {
            Label("Privacy", systemImage: "hand.raised")
        }
    }
}

/// Everything of one kind the scan found (an email seen in many frames is many regions).
struct FoundRow: View {
    @Environment(AppModel.self) private var model
    let label: String
    let count: Int

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: ["Email": "envelope", "Phone": "phone", "Card": "creditcard", "IBAN": "building.columns"][label] ?? "key")
                .foregroundStyle(.secondary).frame(width: 18).accessibilityHidden(true)
            Text(["Key": "API Keys", "Card": "Card Numbers", "IBAN": "Bank Accounts"][label] ?? label + "s")
            Spacer()
            Text(count == 1 ? "1 place" : "\(count) places").font(.caption).foregroundStyle(.secondary)
            Button {
                model.censors.removeAll { $0.label == label }
            } label: {
                Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .help("Stop blurring these")
            .accessibilityLabel("Stop blurring \(label)")
        }
        .accessibilityElement(children: .combine)
    }
}

struct CensorRow: View {
    @Environment(AppModel.self) private var model
    let censor: Censor
    let selected: Bool
    @State private var hovering = false

    private var symbol: String {
        switch censor.label {
        case "Email": return "envelope"
        case "Phone": return "phone"
        case "Key": return "key"
        default: return "eye.slash"
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(selected ? Color.accentColor : .secondary).frame(width: 18)
                .accessibilityHidden(true)
            Text(censor.label == "Area" ? "Blurred Area" : censor.label)
            Spacer()
            Text(censor.wholeVideo ? "Whole video" : "\(formatTime(censor.start)) – \(formatTime(censor.end))")
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            Button {
                model.removeCensor(censor.id)
            } label: {
                Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .opacity(hovering || selected ? 1 : 0.35)
            .help("Stop blurring this")
            .accessibilityLabel("Remove blur")
        }
        .contentShape(Rectangle())
        .onTapGesture { model.selectedCensor = selected ? nil : censor.id }
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Edit mode's inspector, named like the timeline's tracks.
enum InspectorTab: String, CaseIterable, Identifiable {
    case text = "Text", camera = "Camera", taps = "Taps", audio = "Audio", blur = "Blur"
    var id: String { rawValue }
    /// What the tab adds, for the empty state.
    var needs: String {
        switch self {
        case .text: return "titles and cards"
        case .camera: return "camera moves"
        case .taps: return "taps"
        case .audio: return "sound and music"
        case .blur: return "crop and blur"
        }
    }
}

struct NeedsVideo: View {
    let what: String
    var body: some View {
        Section {
            Text("Open a recording to add \(what).")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 12)
        }
    }
}

/// Named looks: background, device and light set together, shown as engine-rendered thumbnails.
struct LooksSection: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        Section {
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(Look.all) { look in
                    Button {
                        model.apply(look)
                    } label: {
                        LookTile(look: look, image: model.lookImages[look.id], selected: model.isCurrent(look))
                    }
                    .buttonStyle(.plain)
                    .help(look.summary)
                }
            }
            .padding(.vertical, 4)
        } header: {
            Label("Looks", systemImage: "sparkles")
        } footer: {
            Text("A starting point. Fine-tune it below.").font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct LookTile: View {
    let look: Look
    let image: CGImage?
    let selected: Bool
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 4) {
            Group {
                if let image {
                    Image(decorative: image, scale: 2).resizable().aspectRatio(3.0 / 2.0, contentMode: .fill)
                } else {
                    Rectangle().fill(.quaternary).aspectRatio(3.0 / 2.0, contentMode: .fit)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(hovering ? 0.3 : 0.1), lineWidth: selected ? 2.5 : 1)
            }
            Text(look.name)
                .font(.system(size: 11, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.accentColor : .primary)
                .lineLimit(1)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(look.name) look")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Generic phone (shaped to the recording) or an installed device model, and its colour.
private struct DeviceModelPicker: View {
    @Environment(AppModel.self) private var model
    /// What the recording's shape says the device is ("Phone" or "Tablet"), when there's one.
    let genericName: String?

    /// The built-in phones, by the tag the picker uses for them.
    private static let phones: [(tag: String, name: String, size: DeviceSize)] =
        [("pro", "iPhone 17 Pro", .pro), ("pro-max", "iPhone 17 Pro Max", .proMax), ("android", "Android Phone", .android)]

    var body: some View {
        @Bindable var model = model
        let families = DeviceModels.installed
        let current = DeviceModels.parse(model.style.deviceModel)
        let tablet = genericName == "Tablet"
        // A tablet-shaped recording has one built-in device; a phone-shaped one has the two phones.
        if tablet && families.isEmpty {
            LabeledContent("Model", value: "iPad Pro")
        } else {
            Picker("Model", selection: Binding(
                get: {
                    if let current { return "file:" + current.family.id }
                    return tablet ? "tablet" : (Self.phones.first { $0.size == model.style.deviceSize }?.tag ?? "pro")
                },
                set: { tag in
                    if let phone = Self.phones.first(where: { $0.tag == tag }) {
                        model.style.deviceModel = ""
                        model.style.deviceSize = phone.size
                    } else if let family = families.first(where: { "file:" + $0.id == tag }) {
                        model.style.deviceModel = DeviceModels.id(family: family.id, color: family.colors[0].id)
                    } else {
                        model.style.deviceModel = ""
                    }
                })) {
                if tablet {
                    Text("iPad Pro").tag("tablet")
                } else {
                    ForEach(Self.phones, id: \.tag) { Text($0.name).tag($0.tag) }
                }
                if !families.isEmpty {
                    Divider()
                    ForEach(families) { Text($0.name).tag("file:" + $0.id) }
                }
            }
            .help("The built-in devices take the recording's shape. A model file crops the recording to its screen.")
            if let current, current.family.colors.count > 1 {
                Picker("Colour", selection: Binding(
                    get: { current.color },
                    set: { model.style.deviceModel = DeviceModels.id(family: current.family.id, color: $0) })) {
                    ForEach(current.family.colors, id: \.id) { Text($0.name).tag($0.id) }
                }
            }
        }
    }
}

extension Studio: CaseIterable {
    public static var allCases: [Studio] { [.soft, .strips, .ring, .rim, .bright] }
    var title: String {
        switch self {
        case .soft: "Soft"
        case .strips: "Strip lights"
        case .ring: "Ring"
        case .rim: "Rim (dark)"
        case .bright: "Bright"
        }
    }
}

/// Text animations in sections: the whole text, then letters, words and lines.
struct TextAnimPicker: View {
    let label: String
    @Binding var selection: TextAnim

    var body: some View {
        Picker(label, selection: $selection) {
            Text("None").tag(TextAnim.none)
            ForEach(TextAnim.groups, id: \.0) { group in
                Section(group.0) {
                    ForEach(group.1, id: \.0) { Text($0.0).tag($0.1) }
                }
            }
        }
    }
}

extension BackgroundPattern: CaseIterable {
    public static var allCases: [BackgroundPattern] { [.none, .dots, .grid, .lines, .checks, .diagonal, .waves] }
    var title: String {
        switch self {
        case .none: "None"
        case .dots: "Dots"
        case .grid: "Grid"
        case .lines: "Lines"
        case .checks: "Checks"
        case .diagonal: "Diagonal Stripes"
        case .waves: "Waves"
        }
    }
}
