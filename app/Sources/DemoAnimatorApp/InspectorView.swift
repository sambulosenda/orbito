import AnimatorKit
import SwiftUI

struct InspectorView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var preview: PreviewController

    init(preview: PreviewController) { _preview = ObservedObject(wrappedValue: preview) }

    var body: some View {
        Form {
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
                }
            } header: {
                Label("Background", systemImage: "square.fill.on.square.fill")
            }

            Section {
                if model.input != nil {
                    LabeledContent("Model", value: "\(preview.deviceName) (automatic)")
                }
                Picker("Look", selection: $model.style.flat) {
                    Text("Realistic").tag(false)
                    Text("Flat").tag(true)
                }
                .pickerStyle(.segmented)
                .help("Realistic: metal frame and glass. Flat: a thin matte bezel, like a 2D mockup.")
                ValueSlider("Corner radius", value: $model.style.cornerRadius, in: 0...1, format: .percent)
                ValueSlider("Size", value: $model.style.deviceScale, in: 0.4...0.95, format: .percent)
            } header: {
                Label("Device", systemImage: "iphone")
            }

            Section {
                ValueSlider("Softness", value: $model.style.shadowSoftness, in: 0...1, format: .percent)
                ValueSlider("Opacity", value: $model.style.shadowOpacity, in: 0...1, format: .percent)
                ValueSlider("Light angle", value: $model.style.lightAngleDeg, in: -180...180, format: .degrees)
                Toggle("Reflection", isOn: Binding(
                    get: { model.style.reflection > 0 },
                    set: { model.style.reflection = $0 ? 0.6 : 0 }))
                if model.style.reflection > 0 {
                    ValueSlider("Strength", value: $model.style.reflection, in: 0.05...1, format: .percent)
                }
            } header: {
                Label("Shadow & Light", systemImage: "sun.max")
            }

            if model.input != nil {
                TapsSection(preview: preview)
            }
            if model.input != nil {
                AudioSection(preview: preview)
            }

            Section {
                LabeledContent("Preset") {
                    Picker("Preset", selection: $model.motion) {
                        ForEach(motionPresets) { Label($0.title, systemImage: $0.symbol).tag($0.preset) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                Text(model.currentPreset.summary)
                    .font(.callout).foregroundStyle(.secondary)
                ValueSlider("Speed", value: $model.style.motionSpeed, in: 0.5...2, format: .multiplier)
                ValueSlider("Bounciness", value: $model.style.motionBounce, in: 0...1, format: .bounce)
                if model.input != nil {
                LabeledContent("Trim") {
                    Text("\(formatTime(preview.trimStart)) – \(formatTime(preview.trimEnd))")
                        .monospacedDigit()
                }
                }
            } header: {
                Label("Motion", systemImage: "wind")
            }

            Section {
                Button("Reset All Styling") { model.style = defaultStyle }
                    .frame(maxWidth: .infinity)
            }
        }
        .formStyle(.grouped)
    }
}

enum SliderFormat { case percent, degrees, multiplier, bounce, seconds }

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
                Text("—").foregroundStyle(.tertiary)
            }
            ForEach(Array(colors.enumerated()), id: \.offset) { _, c in
                Circle()
                    .fill(Color(.sRGB, red: Double(c.r), green: Double(c.g), blue: Double(c.b)))
                    .frame(width: 18, height: 18)
                    .overlay(Circle().strokeBorder(.primary.opacity(0.15)))
            }
            if colors.count == 2 {
                LinearGradient(colors: colors.map { Color(.sRGB, red: Double($0.r), green: Double($0.g), blue: Double($0.b)) },
                               startPoint: .top, endPoint: .bottom)
                    .frame(width: 34, height: 18)
                    .clipShape(Capsule())
                    .overlay(Capsule().strokeBorder(.primary.opacity(0.15)))
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Colours picked from the video")
    }
}

struct TapsSection: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var preview: PreviewController

    private var sourceText: String {
        let n = model.touches.tracks.count
        let what = n == 1 ? "1 tap" : "\(n) taps"
        switch model.touches.source {
        case .detected: return "\(what) found"
        case .imported: return "\(what) imported"
        case .manual: return "\(what) added"
        case .none: return "No taps yet"
        }
    }

    var body: some View {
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
                    if !model.tapStatus.isEmpty && !model.detectingTaps {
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
                ForEach(Array(model.touches.tracks.enumerated()), id: \.offset) { i, track in
                    TapRow(index: i, track: track)
                }
            }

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
        } header: {
            Label("Taps", systemImage: "hand.tap")
        }
    }
}

struct TapRow: View {
    @EnvironmentObject private var model: AppModel
    let index: Int
    let track: TouchTrack
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: track.isDrag ? "hand.draw" : "hand.point.up.left")
                .foregroundStyle(.secondary)
                .frame(width: 16)
                .accessibilityHidden(true)
            Button {
                model.preview.pause()
                model.preview.seek(to: max(0, track.begin - 0.3))
            } label: {
                Text(formatTime(track.begin)).monospacedDigit()
            }
            .buttonStyle(.plain)
            .help("Jump to this tap")
            Text(track.isDrag ? "Drag" : "Tap").foregroundStyle(.secondary)
            Spacer()
            Text("\(Int((track.points[0].x * 100).rounded()))%, \(Int((track.points[0].y * 100).rounded()))%")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.tertiary)
            Button {
                model.removeTap(at: index)
            } label: {
                Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .opacity(hovering ? 1 : 0.35)
            .help("Remove this tap")
            .accessibilityLabel("Remove tap at \(formatTime(track.begin))")
        }
        .onHover { hovering = $0 }
        .accessibilityElement(children: .contain)
    }
}

struct AudioSection: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var preview: PreviewController

    private func seconds(_ key: WritableKeyPath<AudioSettings, Double>) -> Binding<Float> {
        Binding(get: { Float(model.audio[keyPath: key]) }, set: { model.audio[keyPath: key] = Double($0) })
    }

    var body: some View {
        Section {
            if preview.hasRecordingAudio {
                ValueSlider("Recording", value: $model.audio.recordingVolume, in: 0...1, format: .percent)
                    .help("The recording's own sound. 0% mutes it.")
            }
            LabeledContent("Music") {
                if let url = model.audio.music {
                    HStack(spacing: 6) {
                        Image(systemName: "music.note").foregroundStyle(.secondary).accessibilityHidden(true)
                        Text(url.deletingPathExtension().lastPathComponent)
                            .lineLimit(1).truncationMode(.middle)
                        Button {
                            model.audio.music = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .help("Remove music")
                        .accessibilityLabel("Remove music")
                    }
                } else {
                    Button("Choose…") { model.chooseMusic() }
                }
            }
            if model.audio.music != nil {
                ValueSlider("Volume", value: $model.audio.musicVolume, in: 0...1, format: .percent)
                ValueSlider("Fade in", value: seconds(\.musicFadeIn), in: 0...4, format: .seconds)
                ValueSlider("Fade out", value: seconds(\.musicFadeOut), in: 0...6, format: .seconds)
                ValueSlider("Start at", value: seconds(\.musicOffset), in: 0...90, format: .seconds)
                    .help("Skip into the song")
                if preview.hasRecordingAudio && model.audio.recordingVolume > 0 {
                    Toggle("Lower Music Under Recording Sound", isOn: $model.audio.duck)
                }
            }
        } header: {
            Label("Audio", systemImage: "speaker.wave.2")
        }
    }
}
