import AnimatorKit
import SwiftUI

/// The bottom of Style mode: motion presets or looks as large cards. Resting the pointer on a
/// card plays it on the real canvas; clicking applies it. With the tray focused, ← → preview the
/// neighbouring card the same way, Return applies it and Esc puts things back.
struct PresetTray: View {
    @Environment(AppModel.self) private var model
    @AppStorage("presetTrayTab") private var tab = "Motion"
    @FocusState private var focused: Bool
    /// The card the arrow keys are previewing (nil: none).
    @State private var browsing: Int?

    /// Still first: it's the "no motion" choice.
    private var presets: [MotionPresetInfo] {
        motionPresets.filter { $0.preset == .static } + motionPresets.filter { $0.preset != .static }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker("Presets", selection: $tab) {
                    Text("Motion").tag("Motion")
                    Text("Looks").tag("Looks")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer()
                Text("Rest the pointer on a card to preview it on your recording")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    if tab == "Motion" {
                        ForEach(presets) { info in
                            MotionCard(info: info, selected: model.motion == info.preset, thumbs: model.thumbnails)
                        }
                    } else {
                        ForEach(Look.all) { look in
                            LookCard(look: look, image: model.lookImages[look.name], selected: model.isCurrent(look))
                        }
                    }
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 2)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .frame(height: 190)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
        // Focusable with its ring showing, so it's clear when the arrow keys are going here.
        .focusable()
        .focused($focused)
        .onKeyPress(.leftArrow) { browse(-1); return .handled }
        .onKeyPress(.rightArrow) { browse(1); return .handled }
        .onKeyPress(.return) { commitBrowse(); return browsing == nil ? .ignored : .handled }
        .onKeyPress(.escape) { endBrowse(); return .handled }
        .onChange(of: focused) { _, f in if !f { endBrowse() } }
        .onChange(of: tab) { _, _ in endBrowse() }
    }

    private var count: Int { tab == "Motion" ? presets.count : Look.all.count }

    private var chosenIndex: Int {
        tab == "Motion"
            ? presets.firstIndex(where: { $0.preset == model.motion }) ?? 0
            : Look.all.firstIndex(where: { model.isCurrent($0) }) ?? 0
    }

    /// Previews the next card; nothing changes until Return.
    private func browse(_ d: Int) {
        let i = ((browsing ?? chosenIndex) + d + count) % count
        browsing = i
        if tab == "Motion" { model.previewMotion(presets[i].preset, name: presets[i].title) }
        else { model.previewLook(Look.all[i]) }
    }

    private func commitBrowse() {
        guard let i = browsing else { return }
        browsing = nil
        if tab == "Motion" { model.applyMotion(presets[i].preset) }
        else { model.apply(Look.all[i]); model.previewLook(nil) }
    }

    private func endBrowse() {
        guard browsing != nil else { return }
        browsing = nil
        model.previewMotion(nil)
        model.previewLook(nil)
    }
}

/// Waits a moment before previewing, so a pointer passing over the tray doesn't flicker.
private struct HoverPreview: ViewModifier {
    let start: () -> Void
    let stop: () -> Void
    @State private var pending: Task<Void, Never>?
    @State private var active = false

    func body(content: Content) -> some View {
        content.onHover { inside in
            pending?.cancel()
            if inside {
                pending = Task {
                    try? await Task.sleep(for: .milliseconds(120))
                    guard !Task.isCancelled else { return }
                    active = true
                    start()
                }
            } else if active {
                active = false
                stop()
            }
        }
    }
}

/// The card frame shared by motion and look cards: one accent ring when chosen, a lift on hover.
private struct PresetCard<Image: View>: View {
    let title: String
    let selected: Bool
    let image: Image
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            image
                .frame(width: 176, height: 99)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                }
                .padding(3)
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.accentColor, lineWidth: selected ? 2.5 : 0)
                }
                .shadow(color: .black.opacity(hovering ? 0.25 : 0), radius: 8, y: 4)
                .scaleEffect(hovering ? 1.03 : 1)
                .animation(.snappy(duration: 0.18), value: hovering)
            Text(title)
                .font(.system(size: 12, weight: selected ? .semibold : .regular))
                .foregroundStyle(.primary)
                .padding(.leading, 5)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}

private struct MotionCard: View {
    @Environment(AppModel.self) private var model
    @ObservedObject var thumbs: ThumbnailRenderer
    let info: MotionPresetInfo
    let selected: Bool

    init(info: MotionPresetInfo, selected: Bool, thumbs: ThumbnailRenderer) {
        self.info = info
        self.selected = selected
        _thumbs = ObservedObject(wrappedValue: thumbs)
    }

    var body: some View {
        Button {
            model.applyMotion(info.preset)
        } label: {
            PresetCard(title: info.title, selected: selected, image: still)
        }
        .buttonStyle(.plain)
        .modifier(HoverPreview(start: { model.previewMotion(info.preset, name: info.title) },
                               stop: { model.previewMotion(nil) }))
        .help(info.summary)
        .accessibilityLabel("\(info.title) motion")
        .accessibilityHint(info.summary)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder private var still: some View {
        if let image = thumbs.image(info.preset, at: info.heroTime) {
            SwiftUI.Image(decorative: image, scale: 2).resizable().aspectRatio(contentMode: .fill)
                .id(thumbs.generation)
        } else {
            Rectangle().fill(.quaternary)
        }
    }
}

private struct LookCard: View {
    @Environment(AppModel.self) private var model
    let look: Look
    let image: CGImage?
    let selected: Bool

    var body: some View {
        Button {
            model.apply(look)
        } label: {
            PresetCard(title: look.name, selected: selected, image: still)
        }
        .buttonStyle(.plain)
        .modifier(HoverPreview(start: { model.previewLook(look) }, stop: { model.previewLook(nil) }))
        .help(look.summary)
        .accessibilityLabel("\(look.name) look")
        .accessibilityHint(look.summary)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder private var still: some View {
        if let image {
            SwiftUI.Image(decorative: image, scale: 2).resizable().aspectRatio(contentMode: .fill)
        } else {
            Rectangle().fill(.quaternary)
        }
    }
}
