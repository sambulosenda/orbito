import AnimatorKit
import SwiftUI

/// The bottom of Style mode: templates, motion presets or looks as large cards. Resting the
/// pointer on a card plays it on the real canvas; clicking applies it. With the tray focused, ← → preview the
/// neighbouring card the same way, Return applies it and Esc puts things back.
struct PresetTray: View {
    @Environment(AppModel.self) private var model
    @AppStorage("presetTrayTab") private var tab = "Templates"
    @FocusState private var focused: Bool
    /// The card the arrow keys are previewing (nil: none).
    @State private var browsing: Int?

    /// What's typed in the Motion tab's search field.
    @State private var query = ""

    private var search: String { tab == "Motion" ? query.trimmingCharacters(in: .whitespaces) : "" }

    /// Still first: it's the "no motion" choice. Narrowed to the search, by name or description.
    private var presets: [MotionPresetInfo] {
        let all = motionPresets.filter { $0.preset == .static } + motionPresets.filter { $0.preset != .static }
        guard !search.isEmpty else { return all }
        return all.filter { $0.title.localizedCaseInsensitiveContains(search) || $0.summary.localizedCaseInsensitiveContains(search) }
    }

    private var savedMotions: [SavedMotion] {
        search.isEmpty ? model.presets.motions : model.presets.motions.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker("Presets", selection: $tab) {
                    Text("Templates").tag("Templates")
                    Text("Motion").tag("Motion")
                    Text("Looks").tag("Looks")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                if tab == "Motion" {
                    // There are some forty motions in one row: a way to get to one by name.
                    HStack(spacing: 5) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("Search motions", text: $query)
                            .textFieldStyle(.plain)
                            .accessibilityLabel("Search motions")
                            .onExitCommand { query = "" }
                        if !query.isEmpty {
                            Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                                .buttonStyle(.borderless)
                                .foregroundStyle(.secondary)
                                .help("Show every motion")
                                .accessibilityLabel("Clear search")
                        }
                    }
                    .font(.callout)
                    .padding(.horizontal, 8)
                    .frame(width: 190, height: 24)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.primary.opacity(0.07)))
                }
                Spacer()
                Text(model.input == nil ? "Choose how it looks now: your recording opens with it" : tab == "Templates" ? "A template sets the look, motion, placement and ending together. Rest the pointer on one to preview it."
                                        : "Rest the pointer on a card to preview it on your recording")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if tab == "Templates", model.input != nil {
                    Button("Save as Template…") { model.askToSaveTemplate() }
                        .controlSize(.small)
                        .help("Save this project's whole scene (device, light, background, camera, titles, cards) for any recording")
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    if tab == "Templates" {
                        // Your own first: past some forty others they would never be found.
                        ForEach(model.savedTemplates) { SavedTemplateCard(saved: $0) }
                        if !model.savedTemplates.isEmpty { YoursDivider(title: "Built In") }
                        ForEach(Template.all) { template in
                            TemplateCard(template: template, image: model.templateImages[template.id])
                        }
                        SaveCard(title: "Save Template…", help: "Save this project's whole scene (device, light, background, camera, titles, cards) for any recording") {
                            model.askToSaveTemplate()
                        }
                        .disabled(model.input == nil)
                        .contextMenu { libraryMenu }
                    } else if tab == "Motion" {
                        ForEach(presets) { info in
                            MotionCard(info: info, selected: model.motion == info.preset, thumbs: model.thumbnails)
                        }
                        if presets.isEmpty && savedMotions.isEmpty {
                            Text("No motion is called “\(search)”")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .frame(width: 220, height: 96)
                        }
                        if !savedMotions.isEmpty { YoursDivider() }
                        ForEach(savedMotions) { saved in
                            SavedMotionCard(saved: saved, thumbs: model.thumbnails)
                        }
                        SaveCard(title: "Save Motion…", help: "Save this project's motion (and its moves, if you like) for any project") {
                            model.saveCurrentMotion()
                        }
                        .contextMenu { libraryMenu }
                    } else {
                        ForEach(Look.all) { look in
                            LookCard(look: look, image: model.lookImages[look.id], selected: model.isCurrent(look))
                        }
                        if !model.presets.looks.isEmpty { YoursDivider() }
                        ForEach(model.presets.looks) { saved in
                            LookCard(look: saved.look, image: model.lookImages[saved.look.id], selected: model.isCurrent(saved.look))
                                .contextMenu {
                                    Button("Rename…") { model.rename(look: saved.id) }
                                    Button("Export…") { model.exportPresets(looks: [saved], motions: [], name: saved.name) }
                                    Button("Delete", role: .destructive) { model.delete(look: saved.id) }
                                }
                        }
                        SaveCard(title: "Save Look…", help: "Save this project's device style and background for any project") {
                            model.saveCurrentLook()
                        }
                        .contextMenu { libraryMenu }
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
        // Focusable for ← →; no ring, the highlighted card already shows where the keys go.
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress(.leftArrow) { browse(-1); return .handled }
        .onKeyPress(.rightArrow) { browse(1); return .handled }
        .onKeyPress(.return) { commitBrowse(); return browsing == nil ? .ignored : .handled }
        .onKeyPress(.escape) { endBrowse(); return .handled }
        .onChange(of: focused) { _, f in
            model.trayHasFocus = f
            if !f { endBrowse() }
        }
        .onDisappear { model.trayHasFocus = false }
        .onChange(of: tab) { _, _ in endBrowse() }
        // The cards the arrow keys count along have changed.
        .onChange(of: query) { _, _ in endBrowse() }
    }

    /// Import and export for the whole library (on the Save cards).
    @ViewBuilder private var libraryMenu: some View {
        Button("Import Presets…") { model.importPresets() }
        Button("Export All Presets…") {
            model.exportPresets(looks: model.presets.looks, motions: model.presets.motions, templates: model.savedTemplates, name: "Bezelcut Presets")
        }
        .disabled(model.presets.looks.isEmpty && model.presets.motions.isEmpty && model.savedTemplates.isEmpty)
    }

    private var count: Int { tab == "Motion" ? presets.count : Look.all.count }

    private var chosenIndex: Int {
        tab == "Motion"
            ? presets.firstIndex(where: { $0.preset == model.motion }) ?? 0
            : Look.all.firstIndex(where: { model.isCurrent($0) }) ?? 0
    }

    /// Previews the next card; nothing changes until Return.
    private func browse(_ d: Int) {
        guard tab != "Templates", count > 0 else { return } // templates aren't previewed, only applied
        let i = ((browsing ?? chosenIndex) + d + count) % count
        browsing = i
        if tab == "Motion" { model.previewMotion(presets[i].preset, name: presets[i].title) }
        else { model.previewLook(Look.all[i]) }
    }

    private func commitBrowse() {
        guard let i = browsing, i < count else { return }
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

/// A template: its look and placement as a still, with bars standing in for the headline.
private struct TemplateCard: View {
    @Environment(AppModel.self) private var model
    let template: Template
    let image: CGImage?
    @State private var askingName = false
    @State private var name = ""

    var body: some View {
        Button {
            // Cards need the app's name: ask once, the first time.
            if template.cards, model.cards.name.isEmpty {
                name = ""
                askingName = true
            } else {
                model.apply(template)
            }
        } label: {
            PresetCard(title: template.name, selected: false, image: still)
        }
        .buttonStyle(.plain)
        .modifier(HoverPreview(start: { model.previewTemplate(template) }, stop: { model.previewTemplate(nil) }))
        .alert("What's your app called?", isPresented: $askingName) {
            TextField("App name", text: $name)
            Button("Use Template") { model.apply(template, cardName: name) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The name goes on the cards that open and close the video. Leave it empty for no cards.")
        }
        .help(template.summary)
        .accessibilityLabel("\(template.name) template")
        .accessibilityHint(template.summary)
    }

    @ViewBuilder private var still: some View {
        // A template made for a tall frame is shown as one, standing in the card.
        let shape = template.aspect ?? .landscape
        let frame = shape.isWide() ? CGSize(width: 176, height: 99) : CGSize(width: 56, height: 99)
        ZStack {
            Rectangle().fill(.black.opacity(0.85))
            ZStack {
                if let image {
                    SwiftUI.Image(decorative: image, scale: 2).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Rectangle().fill(.quaternary)
                }
                if template.headline {
                    // Bars where the words go: beside the device, or above it in a tall frame.
                    let at = template.headlinePosition(for: shape)
                    let k: CGFloat = shape.isWide() ? 1 : 0.5
                    VStack(alignment: shape.isWide() ? .leading : .center, spacing: 5 * k) {
                        Capsule().fill(.white.opacity(0.92)).frame(width: 58 * k, height: 7 * k)
                        Capsule().fill(.white.opacity(template.subtitle ? 0.6 : 0.92))
                            .frame(width: (template.subtitle ? 50 : 40) * k, height: (template.subtitle ? 4 : 7) * k)
                    }
                    .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                    .position(x: frame.width * CGFloat(at.x), y: frame.height * CGFloat(at.y))
                }
            }
            .frame(width: frame.width, height: frame.height)
            .clipped()
            if template.cards {
                Label("Intro & outro", systemImage: "rectangle.on.rectangle")
                    .labelStyle(.iconOnly)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(5)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(6)
            }
        }
        .frame(width: 176, height: 99)
    }
}

/// Waits a moment before previewing, so a pointer passing over the tray doesn't flicker.
struct HoverPreview: ViewModifier {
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
struct PresetCard<Image: View>: View {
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
    let thumbs: ThumbnailRenderer
    let info: MotionPresetInfo
    let selected: Bool

    init(info: MotionPresetInfo, selected: Bool, thumbs: ThumbnailRenderer) {
        self.info = info
        self.selected = selected
        self.thumbs = thumbs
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
        .contextMenu {
            if info.preset != .static {
                Button("Edit as Keyframes") {
                    model.applyMotion(info.preset)
                    model.editMotionAsKeyframes()
                }
            }
        }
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

/// Separates the built-in cards from your own.
private struct YoursDivider: View {
    var title = "Yours"

    var body: some View {
        VStack(spacing: 6) {
            Rectangle().fill(Color.primary.opacity(0.15)).frame(width: 1, height: 99)
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 4)
    }
}

/// The last card: saves what the project has now.
private struct SaveCard: View {
    let title: String
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .foregroundStyle(hovering ? Color.accentColor : Color.secondary.opacity(0.5))
                    .overlay { Image(systemName: "plus").font(.system(size: 22, weight: .medium)).foregroundStyle(.secondary) }
                    .frame(width: 176, height: 99)
                    .padding(3)
                Text(title).font(.system(size: 12)).padding(.leading, 5)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

private struct SavedMotionCard: View {
    @Environment(AppModel.self) private var model
    let saved: SavedMotion
    let thumbs: ThumbnailRenderer

    var body: some View {
        let selected = model.isCurrent(saved)
        Button {
            model.apply(saved)
        } label: {
            PresetCard(title: saved.name, selected: selected, image: still)
        }
        .buttonStyle(.plain)
        .modifier(HoverPreview(start: { model.previewMotion(saved.motion, name: saved.name) },
                               stop: { model.previewMotion(nil) }))
        .help(saved.summary)
        .contextMenu {
            Button("Rename…") { model.rename(motion: saved.id) }
            Button("Export…") { model.exportPresets(looks: [], motions: [saved], name: saved.name) }
            Button("Delete", role: .destructive) { model.delete(motion: saved.id) }
        }
        .accessibilityLabel("\(saved.name) motion")
        .accessibilityHint(saved.summary)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder private var still: some View {
        let hero = motionPresets.first { $0.preset == saved.motion }?.heroTime ?? 2
        if let image = thumbs.image(saved.motion, at: hero) {
            SwiftUI.Image(decorative: image, scale: 2).resizable().aspectRatio(contentMode: .fill)
                .id(thumbs.generation)
        } else {
            Rectangle().fill(.quaternary)
        }
    }
}
