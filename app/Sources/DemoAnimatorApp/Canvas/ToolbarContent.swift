import AnimatorKit
import SwiftUI

/// The floating toolbar's controls for whatever is selected. Each kind shows its everyday
/// settings; ⋯ opens the inspector on the same item for everything else.
struct ToolbarContent: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController

    /// False once the selected item has been deleted (the selection is then stale).
    static func exists(_ s: Selection?, in model: AppModel) -> Bool {
        switch s {
        case .title(let id): return model.titles.contains { $0.id == id }
        case .shot(let id): return model.shots.contains { $0.id == id }
        case .censor(let id): return model.censors.contains { $0.id == id }
        case .tap(let t): return model.tapIndex(atEdited: t) != nil
        case .music: return model.audio.music != nil
        case .audio(let id): return model.audio.clips.contains { $0.id == id }
        case nil: return false
        }
    }

    var body: some View {
        HStack(spacing: 2) {
            switch model.selection {
            case .title(let id): TitleTools(id: id)
            case .shot(let id): ShotTools(id: id)
            case .censor(let id): CensorTools(id: id)
            case .tap(let t): TapTools(time: t)
            case .music: MusicTools()
            case .audio(let id): AudioClipTools(id: id)
            case nil: EmptyView()
            }
            BarDivider()
            BarButton(symbol: "ellipsis", help: "All settings for this, in the inspector") { model.showSelectionInInspector() }
        }
        .font(.system(size: 12))
        .foregroundStyle(.primary)
    }
}

// MARK: Pieces

struct BarDivider: View {
    var body: some View { Rectangle().fill(.white.opacity(0.16)).frame(width: 1, height: 18).padding(.horizontal, 3) }
}

struct BarButton: View {
    let symbol: String
    let help: String
    var role: ButtonRole?
    let action: () -> Void

    var body: some View {
        Button(role: role, action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(BarButtonStyle())
        .help(help)
        .accessibilityLabel(help)
    }
}

/// A label that sits in the bar: icon and short name for the kind being edited.
struct BarTitle: View {
    let symbol: String
    let text: String
    var body: some View {
        Label(text, systemImage: symbol)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.horizontal, 6)
    }
}

/// Plain bar button that highlights on hover and press.
struct BarButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        BarHover(pressed: configuration.isPressed) { configuration.label }
    }
}

private struct BarHover<Content: View>: View {
    let pressed: Bool
    @ViewBuilder let content: Content
    @State private var hovering = false
    var body: some View {
        content
            .background(RoundedRectangle(cornerRadius: 7).fill(.white.opacity(pressed ? 0.2 : hovering ? 0.1 : 0)))
            .onHover { hovering = $0 }
    }
}

/// A bar toggle that reads as on: filled while on, plain while off.
struct BarToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            configuration.label
                .foregroundStyle(configuration.isOn ? Color.white : Color.primary)
                .background(RoundedRectangle(cornerRadius: 7).fill(configuration.isOn ? Color.accentColor.opacity(0.85) : .clear))
        }
        .buttonStyle(BarButtonStyle())
        .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}

/// A menu shown as its current value, like a pop-up button.
struct BarMenu<Items: View>: View {
    let label: String
    let help: String
    @ViewBuilder let items: Items

    var body: some View {
        Menu { items } label: {
            // One Text: macOS rebuilds menu labels and would put a separate image first.
            (Text(label) + Text("  ") + Text(Image(systemName: "chevron.down")).font(.system(size: 8, weight: .bold)))
                .lineLimit(1)
                .padding(.horizontal, 8)
            .frame(height: 28)
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(help)
    }
}

/// A value that opens a small slider when clicked.
struct BarSlider: View {
    let title: String
    @Binding var value: Float
    let range: ClosedRange<Float>
    let format: (Float) -> String
    @State private var open = false

    var body: some View {
        Button { open.toggle() } label: {
            Text("\(title) \(format(value))")
                .monospacedDigit()
                .padding(.horizontal, 8)
                .frame(height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(BarButtonStyle())
        .popover(isPresented: $open, arrowEdge: .bottom) {
            HStack(spacing: 10) {
                Text(title).foregroundStyle(.secondary)
                Slider(value: $value, in: range).frame(width: 180)
                Text(format(value)).monospacedDigit().frame(width: 44, alignment: .trailing)
            }
            .padding(12)
        }
        .help(title)
        .accessibilityLabel(title)
        .accessibilityValue(format(value))
    }
}

private func percent(_ v: Float) -> String { "\(Int((v * 100).rounded()))%" }
private func secs(_ v: Float) -> String { String(format: "%.1f s", v) }

// MARK: Kinds

private struct TitleTools: View {
    @Environment(AppModel.self) private var model
    let id: UUID

    var body: some View {
        @Bindable var model = model
        if let i = model.titles.firstIndex(where: { $0.id == id }) {
            let title = $model.titles[i]
            BarButton(symbol: "character.cursor.ibeam", help: "Edit text (or double-click the title)") { model.editingTitle = id }
            BarDivider()
            BarMenu(label: title.wrappedValue.font, help: "Font") {
                Picker("Font", selection: title.font) {
                    ForEach(TitleRenderer.fontChoices, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            BarDivider()
            Toggle(isOn: Binding(
                get: { title.wrappedValue.weight == .bold || title.wrappedValue.weight == .heavy },
                set: { title.wrappedValue.weight = $0 ? .bold : .regular })) {
                Image(systemName: "bold").frame(width: 28, height: 28)
            }
            .toggleStyle(BarToggleStyle())
            .help("Bold")
            .accessibilityLabel("Bold")
            BarButton(symbol: "minus", help: "Smaller") { title.wrappedValue.size = max(0.03, title.wrappedValue.size - 0.01) }
            Text("\(Int((title.wrappedValue.size * 100).rounded()))")
                .monospacedDigit()
                .frame(minWidth: 18)
                .accessibilityLabel("Size \(Int((title.wrappedValue.size * 100).rounded())) percent")
            BarButton(symbol: "plus", help: "Larger") { title.wrappedValue.size = min(0.16, title.wrappedValue.size + 0.01) }
            ColorPicker("Colour", selection: Binding(
                get: { model.color(title.wrappedValue.color) },
                set: { title.wrappedValue.color = model.rgbColor($0) }), supportsOpacity: false)
                .labelsHidden()
                .frame(width: 34)
                .help("Colour")
            BarDivider()
            BarMenu(label: TextAnim.choices.first { $0.1 == title.wrappedValue.animIn }?.0 ?? "Enter", help: "How it appears") {
                TextAnimPicker(label: "Enters", selection: title.animIn)
                    .pickerStyle(.inline)
                    .labelsHidden()
            }
            BarButton(symbol: "trash", help: "Delete title (⌫)", role: .destructive) { model.deleteSelection() }
        }
    }
}

private struct ShotTools: View {
    @Environment(AppModel.self) private var model
    let id: UUID

    var body: some View {
        @Bindable var model = model
        if let i = model.shots.firstIndex(where: { $0.id == id }) {
            let shot = $model.shots[i]
            let kind = shot.wrappedValue.kind
            BarMenu(label: kind.title, help: "Kind of camera move") {
                Picker("Move", selection: shot.kind) {
                    ForEach(CameraMoveKind.choices.filter { $0.kind != .keyframes || kind == .keyframes }, id: \.name) {
                        Label($0.name, systemImage: $0.symbol).tag($0.kind)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            BarDivider()
            switch kind {
            case .zoomToArea:
                BarButton(symbol: "viewfinder", help: "Redraw the area") { model.redrawZoom(id) }
            case .keyframes:
                BarTitle(symbol: "diamond", text: "\(shot.wrappedValue.keys.count) keyframes")
            default:
                BarSlider(title: "Amount", value: shot.amount, range: 0...1, format: percent)
                if shot.wrappedValue.canEditAsKeyframes {
                    BarButton(symbol: "point.topleft.down.to.point.bottomright.curvepath", help: "Edit as keyframes") {
                        model.editAsKeyframes(id)
                    }
                }
            }
            BarButton(symbol: "trash", help: "Delete camera move (⌫)", role: .destructive) { model.deleteSelection() }
        }
    }
}

private struct CensorTools: View {
    @Environment(AppModel.self) private var model
    let id: UUID

    var body: some View {
        @Bindable var model = model
        if let i = model.censors.firstIndex(where: { $0.id == id }) {
            let censor = $model.censors[i]
            BarTitle(symbol: "eye.slash", text: censor.wrappedValue.label == "Area" ? "Blur" : "Blur · \(censor.wrappedValue.label)")
            BarDivider()
            Toggle(isOn: censor.wholeVideo) {
                Text("Whole video").padding(.horizontal, 8).frame(height: 28)
            }
            .toggleStyle(BarToggleStyle())
                .help("Blur this area for the whole video, not just while it's on screen")
            BarButton(symbol: "trash", help: "Delete blur (⌫)", role: .destructive) { model.deleteSelection() }
        }
    }
}

private struct TapTools: View {
    @Environment(AppModel.self) private var model
    let time: Double

    var body: some View {
        @Bindable var model = model
        BarTitle(symbol: "hand.tap", text: "Tap at \(formatTime(time))")
        BarDivider()
        Toggle(isOn: Binding(
            get: { model.style.rippleSize > 0 },
            set: { model.style.rippleSize = $0 ? 0.4 : 0 })) {
            Text("Ripples").padding(.horizontal, 8).frame(height: 28)
        }
        .toggleStyle(BarToggleStyle())
        .help("Ripples on all taps")
        if model.style.rippleSize > 0 {
            BarSlider(title: "Size", value: $model.style.rippleSize, range: 0.1...1, format: percent)
                .help("Ripple size for all taps")
        }
        BarDivider()
        Button { model.zoomToTap(atEdited: time) } label: {
            Label("Zoom Here", systemImage: "plus.viewfinder").padding(.horizontal, 6).frame(height: 28)
        }
        .buttonStyle(BarButtonStyle())
        .help("Add a zoom to this tap, about 2 seconds around it")
        BarButton(symbol: "trash", help: "Delete tap (⌫)", role: .destructive) { model.deleteSelection() }
    }
}

private struct MusicTools: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        BarTitle(symbol: "music.note", text: model.audio.music?.deletingPathExtension().lastPathComponent ?? "Music")
        BarDivider()
        BarSlider(title: "Volume", value: $model.audio.musicVolume, range: 0...1, format: percent)
        BarSlider(title: "Fade in", value: Binding(get: { Float(model.audio.musicFadeIn) }, set: { model.audio.musicFadeIn = Double($0) }),
                  range: 0...5, format: secs)
        BarSlider(title: "Fade out", value: Binding(get: { Float(model.audio.musicFadeOut) }, set: { model.audio.musicFadeOut = Double($0) }),
                  range: 0...5, format: secs)
        BarButton(symbol: "arrow.triangle.2.circlepath", help: "Replace music…") { model.chooseMusic() }
        BarButton(symbol: "trash", help: "Remove music (⌫)", role: .destructive) { model.deleteSelection() }
    }
}

/// A selected audio clip: its name, volume and fades.
private struct AudioClipTools: View {
    @Environment(AppModel.self) private var model
    let id: UUID

    private func value(_ get: @escaping (AudioClip) -> Float, _ set: @escaping (inout AudioClip, Float) -> Void) -> Binding<Float> {
        Binding(get: { model.audio.clips.first { $0.id == id }.map(get) ?? 0 },
                set: { v in if let i = model.audio.clips.firstIndex(where: { $0.id == id }) { set(&model.audio.clips[i], v) } })
    }

    var body: some View {
        if let clip = model.audio.clips.first(where: { $0.id == id }) {
            BarTitle(symbol: clip.lane == .music ? "music.note" : clip.lane == .voice ? "mic" : "speaker.wave.2", text: clip.name)
            BarDivider()
            BarSlider(title: "Volume", value: value({ $0.volume }, { $0.volume = $1 }), range: 0...1.5, format: percent)
            BarSlider(title: "Fade in", value: value({ Float($0.fadeIn) }, { $0.fadeIn = Double($1) }), range: 0...5, format: secs)
            BarSlider(title: "Fade out", value: value({ Float($0.fadeOut) }, { $0.fadeOut = Double($1) }), range: 0...5, format: secs)
            BarButton(symbol: "trash", help: "Remove (⌫)", role: .destructive) { model.deleteSelection() }
        }
    }
}
