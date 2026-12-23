import AnimatorKit
import SwiftUI

// MARK: - The inspector

/// The sidebar beside the canvas, the same in Style and Edit. Two tabs hold what applies to
/// the whole video (Canvas; Scene & Lighting), and a third holds the selection's settings and
/// opens by itself when something is picked; with nothing picked it holds the recording's
/// (the device: look, place, shadow, transitions; crop, privacy, taps). The
/// timeline is the list of things in the video; the inspector never lists them again.
struct InspectorView: View {
    @Environment(AppModel.self) private var model
    private let preview: PreviewController

    init(preview: PreviewController) { self.preview = preview }

    var body: some View {
        @Bindable var model = model
        // The third tab is the selection; with nothing selected, it's the recording itself (the
        // device and what's in it), so the device's settings are always a click away.
        let item = model.inspectedItem ?? (model.input != nil ? InspectedItem.video : nil)
        let tab: InspectorTab = model.inspectorTab == .item && item == nil ? .canvas : model.inspectorTab
        VStack(spacing: 0) {
            InspectorTabBar(selection: $model.inspectorTab, shown: tab, item: item, working: model.notes.working)
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 6)
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if model.input == nil {
                        // The look, background and format a recording opens with.
                        CanvasPage(preview: preview)
                    } else {
                        switch tab {
                        case .canvas: CanvasPage(preview: preview)
                        case .scene: ScenePage(preview: preview)
                        case .item: ItemPage(preview: preview)
                        case .notes: NotesPage(preview: preview)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 16)
            }
            // A new tab or a new selection starts at the top.
            .id(tab == .item ? item?.key ?? "item" : "\(tab)")
            // The note in hand (just given, or its pin clicked) is brought into view.
            // And kept in view as its reply grows (the line, then the pictures).
            .onChange(of: model.notes.notes.last.map { "\($0.state) \($0.takes.count) \($0.takes.last?.image != nil) \($0.before != nil)" }) { _, _ in
                guard tab == .notes, let id = model.notes.notes.last?.id else { return }
                withAnimation(.snappy(duration: 0.25)) { proxy.scrollTo(id, anchor: .bottom) }
            }
            .onChange(of: model.notes.showing) { _, id in
                guard tab == .notes, let id else { return }
                withAnimation(.snappy(duration: 0.25)) { proxy.scrollTo(id, anchor: .bottom) }
            }
            }
            // Its next steps all need a recording.
            // Under the Notes tab, where the next note is written; under the others, their next steps.
            if model.input != nil {
                if tab == .notes { NoteComposer(preview: preview) } else { InspectorFooter() }
            }
        }
        .toggleStyle(InspectorToggleStyle())
        .labeledContentStyle(InspectorLabeledContentStyle())
    }
}

/// The inspector's tabs. The third is whatever is selected.
enum InspectorTab: Hashable {
    case canvas, scene, item
    /// The notes given on the cut, and what each did.
    case notes
}

/// The selected thing, as the third tab shows it.
struct InspectedItem: Equatable {
    /// Changes when a different thing is selected.
    let key: String
    let symbol: String
    let name: String

    /// The recording, when nothing in particular is selected.
    static let video = InspectedItem(key: "video", symbol: "film", name: "Video")
}

extension AppModel {
    /// What the third tab is about: the selection, else the clip picked in the timeline.
    var inspectedItem: InspectedItem? {
        switch selection {
        case .title(let id):
            guard let title = titles.first(where: { $0.id == id }) else { return nil }
            return title.isPicture ? InspectedItem(key: "title.\(id)", symbol: "photo", name: "Picture")
                : InspectedItem(key: "title.\(id)", symbol: "textformat", name: "Title")
        case .shot(let id):
            guard let shot = shots.first(where: { $0.id == id }) else { return nil }
            return shot.isDevice
                ? InspectedItem(key: "shot.\(id)", symbol: "iphone.gen3", name: "Device Move")
                : InspectedItem(key: "shot.\(id)", symbol: "point.topleft.down.to.point.bottomright.curvepath", name: "Camera Move")
        case .censor(let id):
            guard censors.contains(where: { $0.id == id }) else { return nil }
            return InspectedItem(key: "censor.\(id)", symbol: "eye.slash", name: "Blur")
        case .hand(let id):
            guard hands.contains(where: { $0.id == id }) else { return nil }
            return InspectedItem(key: "hand.\(id)", symbol: "hand.raised", name: "Hand")
        case .typing(let id):
            guard typing.contains(where: { $0.id == id }) else { return nil }
            return InspectedItem(key: "typing.\(id)", symbol: "keyboard", name: "Typing")
        case .tap(let t):
            guard tapIndex(atEdited: t) != nil else { return nil }
            return InspectedItem(key: "tap.\(t)", symbol: "hand.tap", name: "Tap")
        case .audio(let id):
            guard audio.clips.contains(where: { $0.id == id }) else { return nil }
            return InspectedItem(key: "audio.\(id)", symbol: "waveform", name: "Audio")
        case .music:
            guard audio.music != nil else { return nil }
            return InspectedItem(key: "music", symbol: "waveform", name: "Music")
        case .deviceTrack(let id):
            guard let track = extraTracks.first(where: { $0.id == id }) else { return nil }
            return InspectedItem(key: "deviceTrack.\(id)", symbol: track.isFaceCam ? "person.crop.circle" : track.linked ? "link" : "iphone.gen3", name: track.name)
        case .rotation(let id):
            guard rotationMarkers.contains(where: { $0.id == id }) else { return nil }
            return InspectedItem(key: "rotation.\(id)", symbol: "rotate.right", name: "Rotation")
        case .fold(let id):
            guard foldMarkers.contains(where: { $0.id == id }) else { return nil }
            return InspectedItem(key: "fold.\(id)", symbol: "book.pages", name: "Fold")
        case .cover:
            guard outerVideo != nil else { return nil }
            return InspectedItem(key: "cover", symbol: CoverTrack.symbol, name: "Cover Screen")
        case .callout(let id):
            guard callouts.contains(where: { $0.id == id }) else { return nil }
            return InspectedItem(key: "callout.\(id)", symbol: "scope", name: "Callout")
        case .caption(let id):
            guard captions.cues.contains(where: { $0.id == id }) else { return nil }
            return InspectedItem(key: "caption.\(id)", symbol: "captions.bubble", name: "Caption")
        case .card(let kind):
            guard cards.isOn(kind) else { return nil }
            return InspectedItem(key: "card.\(kind.rawValue)", symbol: kind.symbol, name: kind.title)
        case nil:
            guard let i = selectedClip else { return nil }
            return InspectedItem(key: "clip.\(i)", symbol: "film", name: "Video")
        }
    }

    // Bindings to one item by id: still safe to read for a moment after the item is deleted,
    // where an index into the array would not be.

    func binding(title id: UUID) -> Binding<Title>? {
        guard let current = titles.first(where: { $0.id == id }) else { return nil }
        return Binding(get: { self.titles.first { $0.id == id } ?? current },
                       set: { v in if let i = self.titles.firstIndex(where: { $0.id == id }) { self.titles[i] = v } })
    }

    func binding(shot id: UUID) -> Binding<CameraShot>? {
        guard let current = shots.first(where: { $0.id == id }) else { return nil }
        return Binding(get: { self.shots.first { $0.id == id } ?? current },
                       set: { v in if let i = self.shots.firstIndex(where: { $0.id == id }) { self.shots[i] = v } })
    }

    func binding(censor id: UUID) -> Binding<Censor>? {
        guard let current = censors.first(where: { $0.id == id }) else { return nil }
        return Binding(get: { self.censors.first { $0.id == id } ?? current },
                       set: { v in if let i = self.censors.firstIndex(where: { $0.id == id }) { self.censors[i] = v } })
    }
}

/// Icon tabs on one track: Canvas, Scene, and the selection's own (the video when nothing is).
struct InspectorTabBar: View {
    @Binding var selection: InspectorTab
    /// The tab on screen (the selection's tab falls back to Canvas when nothing is selected).
    let shown: InspectorTab
    let item: InspectedItem?
    /// A note is being worked on.
    var working = false

    var body: some View {
        HStack(spacing: 2) {
            segment(.canvas, symbol: "square.on.square", name: "Canvas")
            segment(.scene, symbol: "globe", name: "Scene & Lighting")
            if let item {
                segment(.item, symbol: item.symbol, name: item.name)
                segment(.notes, symbol: working ? "ellipsis.bubble" : "text.bubble", name: "Notes")
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.primary.opacity(0.06)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Inspector")
    }

    private func segment(_ tab: InspectorTab, symbol: String, name: String) -> some View {
        let on = shown == tab
        return Button {
            selection = tab
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(maxWidth: .infinity, minHeight: 26)
                .foregroundStyle(on ? Color.primary : Color.secondary)
                .background(Capsule().fill(on ? Color.primary.opacity(0.13) : Color.clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

/// Pinned under the settings: the next step in Style, the looks in Edit.
struct InspectorFooter: View {
    @Environment(AppModel.self) private var model
    @State private var showLooks = false

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            VStack(spacing: 8) {
                if model.mode == .style {
                    Button {
                        model.switchMode(to: .edit)
                    } label: {
                        Text("Edit Timing & Titles").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.return, modifiers: [.command])
                    .disabled(model.input == nil)
                    .help("Add titles, zooms and blurs on the timeline (⌘2)")
                } else {
                    Button {
                        showLooks.toggle()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "square.grid.2x2")
                            Text("Looks")
                            Spacer(minLength: 4)
                            Text("⌘L").foregroundStyle(.tertiary)
                        }
                    }
                    .buttonStyle(InspectorPillButtonStyle(alignment: .leading))
                    .accessibilityLabel("Looks")
                    .keyboardShortcut("l", modifiers: .command)
                    .disabled(model.input == nil)
                    .help("Background, device and light set together (⌘L)")
                    .popover(isPresented: $showLooks, arrowEdge: .leading) { LooksPopover() }
                }
            }
            .padding(12)
        }
    }
}

// MARK: - Building blocks

/// Small grey capitals over a group of sections (CONTENT, APPEARANCE…).
struct InspectorGroupHeader: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title.uppercased())
            .font(.system(size: 11, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(.tertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A bold title that folds its settings away (the chevron, or a click on the title), with an
/// optional switch beside it for a feature that is on or off. The folded state is remembered.
struct InspectorSection<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title: String
    let isOn: Binding<Bool>?
    @AppStorage private var collapsed: Bool
    private let content: Content

    init(_ title: String, id: String? = nil, isOn: Binding<Bool>? = nil, collapsed: Bool = false,
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.isOn = isOn
        _collapsed = AppStorage(wrappedValue: collapsed, "inspector.collapsed." + (id ?? title))
        self.content = content()
    }

    private var open: Bool { !collapsed && (isOn?.wrappedValue ?? true) }

    private var sectionAnimation: Animation? { reduceMotion ? nil : .snappy(duration: 0.2) }

    /// Opens a section whose feature is off by turning it on.
    private func toggleOpen() {
        withAnimation(sectionAnimation) {
            if let isOn, !isOn.wrappedValue {
                isOn.wrappedValue = true
                collapsed = false
            } else {
                collapsed.toggle()
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if let isOn {
                    Toggle(title, isOn: Binding(
                        get: { isOn.wrappedValue },
                        set: { next in
                            withAnimation(sectionAnimation) {
                                isOn.wrappedValue = next
                                if next { collapsed = false }
                            }
                        }
                    ))
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .controlSize(.small)
                }
                Button(action: toggleOpen) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .rotationEffect(.degrees(open ? 90 : 0))
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tertiary)
                .accessibilityLabel(open ? "Hide \(title) settings" : "Show \(title) settings")
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: toggleOpen)
            if open {
                VStack(alignment: .leading, spacing: 12) { content }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Divider() }
    }
}

/// A section that is only a switch (a title's shadow, say).
struct InspectorSwitchSection: View {
    let title: String
    @Binding var isOn: Bool

    init(_ title: String, isOn: Binding<Bool>) {
        self.title = title
        _isOn = isOn
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: 13, weight: .semibold)).accessibilityHidden(true)
            Spacer(minLength: 8)
            Toggle(title, isOn: $isOn).toggleStyle(.switch).labelsHidden().controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Divider() }
    }
}

/// A label on the left, its control on the right.
struct InspectorRow<Content: View>: View {
    let title: String
    private let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(title).lineLimit(1).accessibilityHidden(true)
            Spacer(minLength: 8)
            content
        }
        .frame(minHeight: 22)
    }
}

/// A pop-up menu in a row.
struct InspectorPicker<Value: Hashable, Content: View>: View {
    let title: String
    @Binding var selection: Value
    private let content: Content

    init(_ title: String, selection: Binding<Value>, @ViewBuilder content: () -> Content) {
        self.title = title
        _selection = selection
        self.content = content()
    }

    var body: some View {
        InspectorRow(title) {
            Picker(title, selection: $selection) { content }
                .labelsHidden()
                .frame(maxWidth: 150, alignment: .trailing)
        }
    }
}

/// A colour well in a row.
struct InspectorColorRow: View {
    let title: String
    let spoken: String?
    let selection: Binding<Color>

    init(_ title: String, spoken: String? = nil, selection: Binding<Color>) {
        self.title = title
        self.spoken = spoken
        self.selection = selection
    }

    var body: some View {
        InspectorRow(title) {
            ColorWell(title: title, color: selection, spoken: spoken)
        }
    }
}

struct SegmentItem<Value: Hashable> {
    let value: Value
    let title: String
    var symbol: String?
    /// Turns the symbol (degrees, clockwise): one phone drawn four ways for orientation.
    var turn: Double

    init(_ value: Value, _ title: String, symbol: String? = nil, turn: Double = 0) {
        self.value = value
        self.title = title
        self.symbol = symbol
        self.turn = turn
    }
}

/// A few choices side by side, the label above them. Drawn here rather than by AppKit, so it
/// never asks for more width than the column has.
struct InspectorSegmented<Value: Hashable>: View {
    let title: String?
    @Binding var selection: Value
    let items: [SegmentItem<Value>]

    init(_ title: String?, selection: Binding<Value>, items: [SegmentItem<Value>]) {
        self.title = title
        _selection = selection
        self.items = items
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title { Text(title).accessibilityHidden(true) }
            HStack(spacing: 2) {
                ForEach(items.indices, id: \.self) { i in
                    segment(items[i])
                }
            }
            .padding(2)
            .background(Capsule().fill(Color.primary.opacity(0.06)))
            .accessibilityElement(children: .contain)
            .accessibilityLabel(title ?? "")
        }
    }

    private func segment(_ item: SegmentItem<Value>) -> some View {
        let on = item.value == selection
        return Button {
            selection = item.value
        } label: {
            Group {
                if let symbol = item.symbol {
                    Image(systemName: symbol).rotationEffect(.degrees(item.turn))
                } else {
                    Text(item.title).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .font(.system(size: 12, weight: on ? .semibold : .regular))
            .frame(maxWidth: .infinity, minHeight: 24)
            .foregroundStyle(on ? Color.primary : Color.secondary)
            .background(Capsule().fill(on ? Color.primary.opacity(0.14) : Color.clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(item.title)
        .accessibilityLabel(item.title)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

/// A wide, quiet button: actions on the selection, and the footer's.
struct InspectorPillButtonStyle: ButtonStyle {
    var alignment: Alignment = .center

    func makeBody(configuration: Configuration) -> some View {
        PillBody(configuration: configuration, alignment: alignment)
    }

    private struct PillBody: View {
        let configuration: Configuration
        let alignment: Alignment
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 30, alignment: alignment)
                .background(Capsule().fill(Color.primary.opacity(configuration.isPressed ? 0.16 : 0.08)))
                .contentShape(Capsule())
                .opacity(isEnabled ? 1 : 0.45)
        }
    }
}

/// Red, at the end of the selection's settings.
struct InspectorDeleteButton: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(role: .destructive, action: action) {
            Label(title, systemImage: "trash")
        }
        .buttonStyle(.plain)
        .foregroundStyle(.red)
        .font(.system(size: 13, weight: .medium))
        .padding(.horizontal, 16)
        .padding(.top, 16)
    }
}

/// Every toggle in the inspector: its label on the left, a switch on the right.
struct InspectorToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.label.lineLimit(1).accessibilityHidden(true)
            Spacer(minLength: 8)
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
        }
        .frame(minHeight: 22)
    }
}

/// Every LabeledContent in the inspector: label left, content right.
struct InspectorLabeledContentStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.label.lineLimit(1)
            Spacer(minLength: 8)
            configuration.content.foregroundStyle(.secondary)
        }
        .frame(minHeight: 22)
    }
}

enum SliderFormat { case percent, degrees, multiplier, bounce, seconds, millimetres, points, stops }

/// A title's size as it is shown everywhere: in points on a 1080p video (the value itself is a
/// fraction of the frame's shorter side).
func titlePoints(_ size: Float) -> String { "\(Int((size * 1080).rounded())) pt" }

struct NeedsVideo: View {
    var body: some View {
        Text("Open a recording to style and edit it.")
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, 24)
    }
}

/// White, black and the video's colours, then any colour.
struct SwatchRow: View {
    @Environment(AppModel.self) private var model
    let title: String
    /// What VoiceOver calls the row, when the title alone is ambiguous.
    let spoken: String
    @Binding var selection: Rgb

    init(_ title: String, spoken: String? = nil, selection: Binding<Rgb>) {
        self.title = title
        self.spoken = spoken ?? title
        _selection = selection
    }

    var body: some View {
        let title = spoken
        let swatches = [Rgb(r: 1, g: 1, b: 1), Rgb(r: 0, g: 0, b: 0)] + model.preview.palette
        VStack(alignment: .leading, spacing: 8) {
            Text(self.title).accessibilityHidden(true)
            HStack(spacing: 8) {
                ForEach(Array(swatches.enumerated()), id: \.offset) { idx, c in
                    SwatchChip(color: model.color(c),
                               name: idx == 0 ? "\(title): white" : idx == 1 ? "\(title): black" : "\(title): from the video",
                               size: 20, selected: c.near(selection)) { selection = c }
                }
                ColorWell(title: title, color: Binding(get: { model.color(selection) },
                                                       set: { selection = model.rgbColor($0) }), look: .chip)
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(title)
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

// MARK: - Canvas tab

struct CanvasPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let preview: PreviewController

    var body: some View {
        InspectorSection("Canvas") {
            InspectorPicker("Aspect Ratio", selection: aspect) {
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
        }
        BackgroundSection(preview: preview)
        CardsSection()
        CaptionsCanvasSection()
        BrandKitSection()
    }

    private var aspect: Binding<OutputAspect> {
        Binding(get: { model.aspect }, set: { a in
            if a == .custom && model.aspect != .custom {
                let s = model.aspect.size(.hd1080, custom: model.customSize)
                model.customSize = CustomExportSize(width: s.width, height: s.height)
            }
            withAnimation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.86)) { model.aspect = a }
        })
    }
}

/// Inline custom pixel width × height inputs with a quick orientation swap button.
struct CustomSizeFields: View {
    @Environment(AppModel.self) private var model

    private var widthBinding: Binding<Int> {
        Binding(
            get: { model.customSize.width },
            set: { model.customSize = CustomExportSize(width: $0, height: model.customSize.height) }
        )
    }

    private var heightBinding: Binding<Int> {
        Binding(
            get: { model.customSize.height },
            set: { model.customSize = CustomExportSize(width: model.customSize.width, height: $0) }
        )
    }

    var body: some View {
        HStack(spacing: 6) {
            Text("Size").font(.callout).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            TextField("W", value: widthBinding, format: .number.grouping(.never))
                .textFieldStyle(.roundedBorder)
                .frame(width: 62)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
            Text("×").foregroundStyle(.secondary)
            TextField("H", value: heightBinding, format: .number.grouping(.never))
                .textFieldStyle(.roundedBorder)
                .frame(width: 62)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
            Button {
                model.customSize = CustomExportSize(width: model.customSize.height, height: model.customSize.width)
            } label: {
                Image(systemName: "arrow.left.arrow.right")
            }
            .buttonStyle(.borderless)
            .help("Swap width and height")
            .accessibilityLabel("Swap width and height")
        }
    }
}

// MARK: - Selection tab

struct ItemPage: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController

    var body: some View {
        let length = max(0.5, preview.trimEnd - preview.trimStart)
        // What was selected can be gone (taken back by Undo, replaced by the director's move):
        // the recording's page then, as the tab already says.
        if model.selection != nil, model.inspectedItem == nil {
            VideoPage(index: nil, preview: preview)
        } else {
            selected(length: length)
        }
    }

    @ViewBuilder private func selected(length: Double) -> some View {
        switch model.selection {
        case .title(let id):
            if let title = model.binding(title: id) {
                if title.wrappedValue.isPicture {
                    PictureInspector(title: title, length: length)
                } else {
                    TitleInspector(title: title, length: length)
                }
            }
        case .shot(let id):
            if let shot = model.binding(shot: id) { ShotInspector(shot: shot, length: length) }
        case .censor(let id):
            if let censor = model.binding(censor: id) { CensorInspector(censor: censor, preview: preview) }
        case .hand(let id):
            HandClipInspector(id: id)
        case .typing(let id):
            TypingInspector(id: id)
        case .tap(let t):
            TapInspector(time: t)
        case .audio(let id):
            AudioClipInspector(id: id, preview: preview)
        case .music:
            MusicInspector()
        case .deviceTrack(let id):
            if let track = model.binding(deviceTrack: id) { DeviceTrackInspector(track: track, preview: preview) }
        case .rotation(let id):
            if let marker = model.binding(rotation: id) { RotationInspector(marker: marker, maxDuration: preview.duration) }
        case .fold(let id):
            if let marker = model.binding(fold: id) { FoldInspector(marker: marker, maxDuration: preview.duration) }
        case .cover:
            CoverInspector()
        case .caption(let id):
            if let cue = model.binding(caption: id) { CaptionCueInspector(cue: cue, maxDuration: preview.duration) }
        case .card(let kind):
            CardInspector(kind: kind)
        case .callout(let id):
            if let callout = model.binding(callout: id) { CalloutInspector(callout: callout, length: length) }
        case nil:
            VideoPage(index: model.selectedClip, preview: preview)
        }
    }
}

/// Quick actions on the selection, under the tabs.
struct InspectorActions<Content: View>: View {
    private let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        HStack(spacing: 8) { content }
            .padding(.horizontal, 14)
            .padding(.top, 6)
            .padding(.bottom, 12)
            .overlay(alignment: .bottom) { Divider() }
    }
}

struct TitleInspector: View {
    @Environment(AppModel.self) private var model
    @Binding var title: Title
    let length: Double
    @FocusState private var textFocused: Bool
    @State private var showPresets = false

    private func seconds(_ key: WritableKeyPath<Title, Double>) -> Binding<Float> {
        Binding(get: { Float(title[keyPath: key]) }, set: { title[keyPath: key] = Double($0) })
    }

    /// The start as the timeline shows it: past an intro card the video starts later, and so this.
    private var shownStart: Binding<Float> {
        let lead = model.preview.introLead
        return Binding(get: { Float(title.start + lead) }, set: { title.start = Double($0) - lead })
    }
    private var shownStarts: ClosedRange<Float> {
        let lead = Float(model.preview.introLead)
        return lead...lead + Float(length)
    }

    private var place: Binding<String> {
        Binding(get: {
            guard abs(title.x - 0.5) < 0.01 else { return "custom" }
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
            default: return
            }
            title.x = 0.5
        })
    }

    var body: some View {
        let frame = model.aspect.size(.hd1080, custom: model.customSize)
        InspectorActions {
            Button {
                showPresets.toggle()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "square.grid.2x2")
                    Text("Text Presets")
                    Spacer(minLength: 4)
                    Text(model.allTextPresets.first { $0.style.matches(title) }?.name ?? "Custom").foregroundStyle(.secondary)
                }
            }
            .buttonStyle(InspectorPillButtonStyle(alignment: .leading))
            .help("A whole look in one click: font, colour, background and animation")
            .popover(isPresented: $showPresets, arrowEdge: .leading) { TitlePresetGrid(title: $title).environment(model) }
        }

        InspectorGroupHeader("Content")
        InspectorSection("Text") {
            TextField("Text", text: $title.text, axis: .vertical)
                .lineLimit(3...6)
                .textFieldStyle(.plain)
                .accessibilityLabel("Title text")
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(textFocused ? Color.accentColor.opacity(0.8) : Color.primary.opacity(0.08), lineWidth: 1))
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
            InspectorPair {
                ValueSlider("Starts", value: shownStart, in: shownStarts, format: .seconds)
                ValueSlider("Lasts", value: seconds(\.duration), in: 0.5...max(0.6, Float(length)), format: .seconds, default: 3)
            }
        }

        InspectorGroupHeader("Transform")
        InspectorSection("Size & Position", id: "title.transform") {
            InspectorSegmented("Layering", selection: $title.depth, items: [
                SegmentItem(LayerDepth.scene, "3D"), SegmentItem(LayerDepth.front, "Front"), SegmentItem(LayerDepth.back, "Back"),
            ])
            .help("Front: over the device. Back: behind it. 3D: beside the device in the scene, moving with the camera")
            InspectorSegmented("Place", selection: place, items: [
                SegmentItem("top", "Top", symbol: "align.vertical.top"),
                SegmentItem("middle", "Middle", symbol: "align.vertical.center"),
                SegmentItem("bottom", "Bottom", symbol: "align.vertical.bottom"),
            ])
            PositionControl(title: "Position", x: $title.x, y: $title.y, xRange: 0...1, yRange: 0...1,
                            aspect: CGFloat(frame.width) / CGFloat(max(1, frame.height)), centre: (0.5, 0.5),
                            defaults: (0.5, 0.13, 0)) {
                title.x = 0.5
                title.y = 0.13
            }
            .help("Or drag the title on the canvas")
            HStack(spacing: 8) {
                Text("Rotation").accessibilityHidden(true)
                Spacer(minLength: 8)
                IconField(symbol: "rotate.right", name: "Title rotation", value: $title.rotation,
                          range: -180...180, format: .degrees, resetTo: 0)
                    .frame(width: 92)
            }
            if let band = model.coveredBand(of: title) {
                CoveredTitleWarning(band: band) { model.moveClear(title.id) }
            }
            if let at = model.titleOverZoomedScreen(title) {
                TitleOverScreenWarning(at: at) { title.background = .pill }
            }
        }

        InspectorGroupHeader("Animation")
        InspectorSection("Animation", id: "Animation") {
            TextAnimField(label: "In", selection: $title.animIn) { anim in
                model.previewTitleAnim(anim, title: title.id, leaving: false, name: anim?.title)
            }
            TextAnimField(label: "Out", selection: $title.animOut) { anim in
                model.previewTitleAnim(anim, title: title.id, leaving: true, name: anim?.title)
            }
        }

        InspectorGroupHeader("Appearance")
        InspectorSection("Font") {
            FontPicker(family: $title.font)
                .frame(maxWidth: .infinity)
            HStack(spacing: 8) {
                Text("Weight").accessibilityHidden(true)
                Spacer(minLength: 4)
                Picker("Weight", selection: $title.weight) {
                    ForEach(TitleWeight.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                StyleToggle(symbol: "bold", name: "Bold", isOn: Binding(
                    get: { title.weight == .bold || title.weight == .heavy },
                    set: { title.weight = $0 ? .bold : .regular }))
                StyleToggle(symbol: "italic", name: "Italic", isOn: $title.italic)
                StyleToggle(symbol: "capslock", name: "All capitals", isOn: $title.uppercase)
            }
            ValueSlider("Size", value: $title.size, in: 0.03...0.16, format: .points, default: 0.075)
                .help("Text size, in points on a 1080p video")
            HStack(spacing: 8) {
                InspectorSegmented(nil, selection: $title.align, items: [
                    SegmentItem(TitleAlign.left, "Left", symbol: "text.alignleft"),
                    SegmentItem(TitleAlign.center, "Centre", symbol: "text.aligncenter"),
                    SegmentItem(TitleAlign.right, "Right", symbol: "text.alignright"),
                ])
                .frame(width: 118)
                IconField(symbol: "textformat.characters", name: "Letter spacing", value: $title.tracking,
                          range: -0.1...0.5, format: .percent, resetTo: 0)
                IconField(symbol: "arrow.up.and.down.text.horizontal", name: "Line height", value: $title.lineHeight,
                          range: 0.6...1.8, format: .multiplier, resetTo: 0.95)
            }
        }
        InspectorSection("Colour", id: "title.colour") {
            InspectorSegmented(nil, selection: $title.gradient, items: [SegmentItem(false, "Solid"), SegmentItem(true, "Gradient")])
            SwatchRow(title.gradient ? "From" : "Colour", spoken: title.gradient ? "Text gradient start colour" : "Text colour",
                      selection: $title.color)
            if title.gradient {
                SwatchRow("To", spoken: "Text gradient end colour", selection: $title.color2)
                GradientAngleRow(name: "Text gradient direction", angle: $title.gradientAngle, resetTo: 180)
            }
        }
        InspectorSection("Stroke", id: "title.outline", isOn: $title.stroke) {
            ValueSlider("Width", value: $title.strokeWidth, in: 0.02...0.3, format: .percent, default: 0.14)
            SwatchRow("Colour", spoken: "Stroke colour", selection: $title.strokeColor)
        }
        InspectorSection("Shadow", id: "title.shadow", isOn: $title.shadow) {
            HStack(alignment: .center, spacing: 14) {
                VStack(spacing: 12) {
                    ValueSlider("Strength", value: $title.shadowStrength, in: 0...2.2, format: .percent, default: 1)
                    ValueSlider("Blur", value: $title.shadowBlur, in: 0...3, format: .multiplier, default: 1)
                    InspectorColorRow("Colour", spoken: "Shadow colour", selection: Binding(get: { model.color(title.shadowColor) },
                                                                  set: { title.shadowColor = model.rgbColor($0) }))
                }
                XYPad(title: "Shadow offset", x: $title.shadowX, y: $title.shadowY, xRange: -0.3...0.3, yRange: -0.3...0.3,
                      aspect: 1, centre: (0, 0))
                    .frame(width: 92)
            }
        }
        InspectorSection("Background", id: "title.background", isOn: Binding(
            get: { title.background != .none },
            set: { title.background = $0 ? .pill : .none })) {
            InspectorSegmented(nil, selection: $title.background, items: [
                SegmentItem(TitleBackground.pill, "Pill"), SegmentItem(TitleBackground.box, "Box"),
                SegmentItem(TitleBackground.lines, "Lines"),
            ])
            .help("Lines: a box hugging each line, the social-caption look")
            InspectorSegmented(nil, selection: $title.backgroundGradient, items: [SegmentItem(false, "Solid"), SegmentItem(true, "Gradient")])
            SwatchRow(title.backgroundGradient ? "From" : "Colour", spoken: title.backgroundGradient ? "Background gradient start colour" : "Background colour",
                      selection: $title.backgroundColor)
            if title.backgroundGradient {
                SwatchRow("To", spoken: "Background gradient end colour", selection: $title.backgroundColor2)
                GradientAngleRow(name: "Background gradient direction", angle: $title.backgroundGradientAngle, resetTo: 90)
            }
            ValueSlider("Opacity", value: $title.backgroundOpacity, in: 0...1, format: .percent, default: 1)
                .help("0%: only the border shows")
            if title.background != .pill {
                ValueSlider("Corners", value: $title.backgroundCorner, in: 0...1, format: .percent, default: 0.28)
                    .help("Corner radius, as a share of the font size")
            }
            ValueSlider("Border", value: $title.backgroundBorder, in: 0...0.2, format: .percent, default: 0)
                .help("A line just inside the edge, as a share of the font size")
            if title.backgroundBorder > 0 {
                SwatchRow("Border", spoken: "Background border colour", selection: $title.backgroundBorderColor)
            }
        }
        InspectorDeleteButton(model.deleteLabel(singular: "Title", plural: "Titles")) {
            model.deleteAllSelected()
        }
    }
}

/// A gradient's direction: a few quick arrows and the angle itself.
struct GradientAngleRow: View {
    let name: String
    @Binding var angle: Float
    let resetTo: Float

    var body: some View {
        HStack(spacing: 6) {
            Text("Direction").accessibilityHidden(true)
            Spacer(minLength: 4)
            ForEach([(Float(180), "arrow.down"), (90, "arrow.right"), (135, "arrow.down.right"), (45, "arrow.up.right")], id: \.0) { a, symbol in
                StyleToggle(symbol: symbol, name: "\(Int(a))°", isOn: Binding(get: { angle == a }, set: { if $0 { angle = a } }))
            }
            IconField(symbol: "angle", name: name, value: $angle, range: -360...360, format: .degrees, resetTo: resetTo)
                .frame(width: 76)
        }
    }
}

/// A small on/off button with a symbol (bold, italic).
struct StyleToggle: View {
    let symbol: String
    let name: String
    @Binding var isOn: Bool

    var body: some View {
        Button { isOn.toggle() } label: {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 28, height: 24)
                .foregroundStyle(isOn ? Color.primary : Color.secondary)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(isOn ? 0.16 : 0.06)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}

/// A boxed value with a symbol for what it is (letter spacing, line height).
struct IconField: View {
    let symbol: String
    let name: String
    @Binding var value: Float
    let range: ClosedRange<Float>
    let format: SliderFormat
    var resetTo: Float?

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 10)).foregroundStyle(.tertiary).accessibilityHidden(true)
            ScrubValue(title: name, value: $value, range: range, format: format, look: .box, resetTo: resetTo)
        }
        .help(name)
    }
}

/// The text presets as a grid of thumbnails beside the Text Presets button: Bezelcut's,
/// grouped, then yours. Click one to give the title its look; the words, place and timing stay.
struct TitlePresetGrid: View {
    @Environment(AppModel.self) private var model
    @Binding var title: Title

    private let columns = [GridItem(.adaptive(minimum: 104, maximum: 120), spacing: 8)]

    var body: some View {
        let all = model.allTextPresets
        let current = all.first { $0.style.matches(title) }?.id
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(TextPreset.Group.allCases, id: \.self) { group in
                    let items = all.filter { $0.group == group }
                    if !items.isEmpty {
                        Text(group.name).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                            ForEach(items) { preset in
                                PresetTile(preset: preset, selected: preset.id == current) {
                                    model.endTextPresetPreview()
                                    model.applyTextPreset(preset, to: [title.id])
                                }
                                .onHover { inside in
                                    model.previewTextPreset(inside ? preset : nil, title: title.id)
                                }
                                .contextMenu {
                                    if preset.group == .yours {
                                        Button("Rename…") { model.rename(textPreset: preset.id) }
                                        Button("Delete…", role: .destructive) { model.delete(textPreset: preset.id) }
                                    }
                                    Button("Apply to All Titles") {
                                        model.applyTextPreset(preset, to: Set(model.titles.map(\.id)))
                                    }
                                }
                            }
                        }
                    }
                }
                Divider()
                Button {
                    model.saveTextPreset(from: title)
                } label: {
                    Label("Save Style as Preset…", systemImage: "plus")
                }
                .buttonStyle(.borderless)
                .help("Keep this title's look to use in any project")
            }
            .padding(12)
        }
        .frame(width: 400, height: 460)
        .onDisappear { model.previewTextPreset(nil, title: title.id) }
    }
}

/// One preset: the look drawn on a small card, with its name under it.
private struct PresetTile: View {
    let preset: TextPreset
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Self.backdrop(preset))
                    if let image = Self.image(preset) {
                        // At their own sizes against each other (2 px a point), shrunk only to fit.
                        Image(decorative: image, scale: 1)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .frame(maxWidth: min(CGFloat(image.width) / 2, 92), maxHeight: min(CGFloat(image.height) / 2, 50))
                    }
                }
                .frame(height: 58)
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: selected ? 2 : 1))
                Text(preset.name).font(.caption2).lineLimit(1).foregroundStyle(selected ? .primary : .secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(preset.summary.isEmpty ? preset.name : preset.summary)
        .accessibilityLabel(preset.name)
        .accessibilityHint(preset.summary)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    /// Dark words with no box of their own show on a light card; everything else on a dark one.
    static func backdrop(_ p: TextPreset) -> Color {
        let c = p.style.color
        let dark = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b < 0.35
        return dark && p.style.background == .none ? Color(white: 0.9) : Color(red: 0.11, green: 0.115, blue: 0.15)
    }

    @MainActor private static var cache: [String: CGImage] = [:]

    @MainActor static func image(_ p: TextPreset) -> CGImage? {
        let key = p.id + String(describing: p.style.hashValueKey)
        if let hit = cache[key] { return hit }
        var t = Title()
        p.style.apply(to: &t)
        t.text = p.sample
        // Bigger presets show bigger, but the range is squeezed (square root about a headline's
        // size) so a small label still reads on its tile.
        t.size = 0.075 * (t.size / 0.075).squareRoot()
        let image = TitleRenderer.image(t, shortSide: 480, maxWidth: 400)
        cache[key] = image
        return image
    }
}

private extension TitleStyle {
    /// Changes when the look does (for the thumbnail cache).
    var hashValueKey: Int { (try? JSONEncoder().encode(self)).map { $0.hashValue } ?? 0 }
}

/// Shown under a title's position when a zoom brings the phone's screen in behind the words,
/// where they may not read. Offers a background; never adds one by itself.
struct TitleOverScreenWarning: View {
    @Environment(AppModel.self) private var model
    /// When it first happens, in output seconds.
    let at: Double
    let addBackground: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("A zoom puts the phone's screen behind this title at \(formatTime(at + model.preview.introLead)), where the words may be hard to read.",
                  systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("Add Background", action: addBackground)
                    .help("A pill behind the words")
                Button("Show") {
                    model.preview.pause()
                    model.preview.seek(to: model.preview.trimStart + at)
                }
                .help("Moves the playhead to that moment")
            }
            .controlSize(.small)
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

struct ShotInspector: View {
    @Environment(AppModel.self) private var model
    @Binding var shot: CameraShot
    let length: Double

    private func seconds(_ key: WritableKeyPath<CameraShot, Double>) -> Binding<Float> {
        Binding(get: { Float(shot[keyPath: key]) }, set: { shot[keyPath: key] = Double($0) })
    }

    /// The start as the timeline shows it: past an intro card the video starts later, and so this.
    private var shownStart: Binding<Float> {
        let lead = model.preview.introLead
        return Binding(get: { Float(shot.start + lead) }, set: { shot.start = Double($0) - lead })
    }
    private var shownStarts: ClosedRange<Float> {
        let lead = Float(model.preview.introLead)
        return lead...lead + Float(length)
    }

    var body: some View {
        InspectorSection(shot.isDevice ? "Device Move" : "Camera Move", id: "shot") {
            if !shot.isDevice {
                InspectorPicker("Move", selection: $shot.kind) {
                    ForEach(CameraMoveKind.choices.filter { $0.kind != .keyframes || shot.kind == .keyframes }, id: \.name) {
                        Label($0.name, systemImage: $0.symbol).tag($0.kind)
                    }
                }
            }
            InspectorPair {
                ValueSlider("Starts", value: shownStart, in: shownStarts, format: .seconds)
                ValueSlider("Lasts", value: seconds(\.duration), in: 1...max(1.1, Float(length)), format: .seconds)
            }
            if shot.kind == .zoomToArea {
                HStack(spacing: 8) {
                    Button("Edit on Canvas") {
                        // Just before the zoom, the area shows at its real size on the device.
                        model.preview.pause()
                        model.preview.seek(to: model.preview.trimStart + shot.start)
                    }
                    .help("Shows the area on the device: drag it, or drag a corner to resize")
                    Button("Redraw…") { model.redrawZoom(shot.id) }
                }
                .buttonStyle(InspectorPillButtonStyle())
            } else if shot.kind != .keyframes {
                ValueSlider("Amount", value: $shot.amount, in: 0...1, format: .percent)
                if shot.canEditAsKeyframes {
                    Button("Edit as Keyframes") { model.editAsKeyframes(shot.id) }
                        .buttonStyle(InspectorPillButtonStyle())
                        .help("Turns this move into a custom move with the same shape, so you can reshape it")
                }
            }
        }
        if shot.kind == .keyframes {
            InspectorSection("Keyframes") {
                KeyframeEditor(shot: $shot)
            }
        }
        InspectorDeleteButton(model.deleteLabel(
            singular: shot.isDevice ? "Device Move" : "Camera Move",
            plural: shot.isDevice ? "Device Moves" : "Camera Moves"
        )) { model.deleteAllSelected() }
    }
}

struct CensorInspector: View {
    @Environment(AppModel.self) private var model
    @Binding var censor: Censor
    let preview: PreviewController

    var body: some View {
        InspectorSection("Blur", id: "censor") {
            LabeledContent("Hides", value: censor.label == "Area" ? "An area you drew" : censor.label)
            if !preview.isStill {
                Toggle("Whole Video", isOn: $censor.wholeVideo)
                if !censor.wholeVideo {
                    // A blur's times are in the recording's seconds, before cuts and speed changes.
                    let maxStart = max(0.0, model.sourceDuration - 0.2)
                    ValueSlider("Starts", value: Binding(get: { Float(censor.start) },
                                                         set: {
                                                             let len = max(0.2, censor.end - censor.start)
                                                             let s = min(max(0, Double($0)), maxStart)
                                                             censor.start = s
                                                             censor.end = min(model.sourceDuration, max(s + 0.2, s + len))
                                                         }),
                                in: 0...Float(max(0.2, maxStart)), format: .seconds)
                    let maxLen = max(0.2, model.sourceDuration - censor.start)
                    ValueSlider("Lasts", value: Binding(get: { Float(max(0.2, censor.end - censor.start)) },
                                                        set: { censor.end = min(model.sourceDuration, censor.start + max(0.2, Double($0))) }),
                                in: 0.2...Float(max(0.4, maxLen)), format: .seconds)
                }
            }
        }
        InspectorDeleteButton(model.deleteLabel(singular: "Blur", plural: "Blurs")) {
            model.deleteAllSelected()
        }
    }
}

struct TapInspector: View {
    @Environment(AppModel.self) private var model
    /// When the tap starts on the edited timeline.
    let time: Double

    var body: some View {
        if let i = model.tapIndex(atEdited: time) {
            let track = model.touches.tracks[i]
            InspectorSection(track.isDrag ? "Drag" : "Tap", id: "tap") {
                LabeledContent("At", value: formatTime(max(0, time - model.preview.trimStart)))
                Button {
                    model.zoomToTap(atEdited: time)
                } label: {
                    Label("Zoom to This Tap", systemImage: "plus.viewfinder")
                }
                .buttonStyle(InspectorPillButtonStyle())
                .help("Adds a camera zoom framing this tap")
                if !track.isDrag {
                    Button {
                        Task { await model.addCallout(forTapAtEdited: time) }
                    } label: {
                        Label("Add Callout", systemImage: "text.badge.plus")
                    }
                    .buttonStyle(InspectorPillButtonStyle())
                    .help("Rings the control this tap hit and names it beside the device, leading up to the tap")
                }
            }
            InspectorGroupHeader("All Taps")
            TapEffectsSections()
            InspectorDeleteButton(model.deleteLabel(
                singular: track.isDrag ? "Drag" : "Tap",
                plural: "Taps"
            )) { model.deleteAllSelected() }
        }
    }
}

/// How every tap shows: ripples, zooms, and the recorded touch dots.
struct TapEffectsSections: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        if model.touches.pointer != nil {
            InspectorSection("Pointer", isOn: Binding(get: { (model.touches.pointer?.scale ?? 0) > 0 },
                                                      set: { model.setPointerScale($0 ? PointerPath.defaultScale : 0) })) {
                ValueSlider("Size", value: Binding(get: { model.touches.pointer?.scale ?? 0 }, set: { model.setPointerScale($0) }),
                            in: 0.5...3, format: .multiplier, default: PointerPath.defaultScale)
            }
            .help("The Mac's pointer, drawn by Bezelcut along the path it took while recording: smoothed, larger, and fading away when it's still")
        }
        if !model.touches.isEmpty {
            ripplesAndZooms
            CalloutsSection()
        }
    }

    @ViewBuilder private var ripplesAndZooms: some View {
        @Bindable var model = model
        InspectorSection("Ripples", isOn: Binding(get: { model.style.rippleSize > 0 },
                                                  set: { model.style.rippleSize = $0 ? 0.4 : 0 })) {
            InspectorPicker("Shape", selection: $model.style.rippleShape) {
                Text("Ripple").tag(UInt32(0))
                Text("Dot").tag(UInt32(1))
                Text("Ring").tag(UInt32(2))
            }
            ValueSlider("Size", value: $model.style.rippleSize, in: 0.1...1, format: .percent)
            ValueSlider("Opacity", value: $model.style.rippleOpacity, in: 0.1...1, format: .percent)
            InspectorPicker("Colour", selection: $model.style.rippleAutoColor) {
                Text("From Background").tag(true)
                Text("Custom").tag(false)
            }
            if !model.style.rippleAutoColor {
                InspectorColorRow("Custom colour", selection: Binding(
                    get: { model.color(model.style.rippleColor) },
                    set: { model.style.rippleColor = model.rgbColor($0) }))
            }
        }
        InspectorSection("Auto-Zoom", isOn: Binding(get: { model.style.autoZoom > 0 },
                                                     set: { model.style.autoZoom = $0 ? 0.5 : 0 })) {
            ValueSlider("Zoom", value: $model.style.autoZoom, in: 0.1...1, format: .percent)
            ValueSlider("Hold", value: $model.style.zoomHold, in: 0.2...3, format: .seconds)
        }
        .help("The camera pushes in on each tap, holds, then springs back. Works best with calmer presets like Float or Still.")
        if model.touches.source == .detected {
            InspectorSwitchSection("Hide Recorded Touch Dots", isOn: $model.style.hideIndicators)
                .help("Paints over the grey touch indicators that were recorded into the video")
        }
    }
}

struct AudioClipInspector: View {
    @Environment(AppModel.self) private var model
    let id: UUID
    let preview: PreviewController

    private func binding<T>(_ key: WritableKeyPath<AudioClip, T>, _ fallback: T) -> Binding<T> {
        Binding(get: { model.audio.clips.first { $0.id == id }?[keyPath: key] ?? fallback },
                set: { v in if let i = model.audio.clips.firstIndex(where: { $0.id == id }) { model.audio.clips[i][keyPath: key] = v } })
    }

    private func seconds(_ key: WritableKeyPath<AudioClip, Double>) -> Binding<Float> {
        let b = binding(key, 0)
        return Binding(get: { Float(b.wrappedValue) }, set: { b.wrappedValue = Double($0) })
    }

    var body: some View {
        if let clip = model.audio.clips.first(where: { $0.id == id }) {
            InspectorSection("Audio", id: "audio") {
                LabeledContent("File") { Text(clip.name).lineLimit(1).truncationMode(.middle) }
                Toggle("Mute", isOn: Binding(get: { clip.volume == 0 },
                                             set: { m in model.updateAudio(id) { $0.volume = m ? 0 : 0.8 } }))
                ValueSlider("Volume", value: binding(\.volume, 0.8), in: 0...1.5, format: .percent, default: 0.8)
                ValueSlider("Speed", value: Binding(get: { Float(clip.rate) },
                                                    set: { v in model.updateAudio(id) { $0.speed = Double(v) } }),
                            in: 0.5...2, format: .multiplier, default: 1)
                    .help("Faster or slower, at the same pitch")
                Toggle("Loop to the End", isOn: Binding(
                    get: { clip.loop },
                    set: { v in model.updateAudio(id) { $0.loop = v; $0.duration = nil } }))
                if preview.hasRecordingAudio {
                    Toggle("Lower Under Recording Sound", isOn: binding(\.duck, false))
                }
            }
            InspectorSection("Timing", id: "audio.timing") {
                InspectorPair {
                    ValueSlider("Starts", value: seconds(\.start), in: 0...Float(model.outputLength), format: .seconds)
                    ValueSlider("From", value: seconds(\.sourceIn), in: 0...Float(max(1, model.audioLengths[clip.url] ?? 60)), format: .seconds, default: 0)
                        .help("Where in the file it starts playing (to skip an intro, say)")
                }
            }
            InspectorSection("Fade", id: "audio.fade") {
                InspectorPair {
                    ValueSlider("In", value: seconds(\.fadeIn), in: 0...5, format: .seconds)
                    ValueSlider("Out", value: seconds(\.fadeOut), in: 0...6, format: .seconds)
                }
            }
            if !model.editedTouches.tracks.isEmpty {
                Button("Put on Every Tap") { model.placeOnEveryTap(id) }
                    .buttonStyle(InspectorPillButtonStyle())
                    .help("A copy of this sound starting at each tap, on the Sound Effects lane")
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
            }
            InspectorDeleteButton(model.deleteLabel(singular: "Audio Clip", plural: "Audio Clips")) {
                model.deleteAllSelected()
            }
        }
    }
}

/// The music of projects from before audio clips.
struct MusicInspector: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        if let music = model.audio.music {
            InspectorSection("Music", id: "music") {
                LabeledContent("File") {
                    Text(music.deletingPathExtension().lastPathComponent).lineLimit(1).truncationMode(.middle)
                }
                ValueSlider("Volume", value: $model.audio.musicVolume, in: 0...1, format: .percent)
                HStack(alignment: .top, spacing: 16) {
                    ValueSlider("Fade in", value: Binding(get: { Float(model.audio.musicFadeIn) }, set: { model.audio.musicFadeIn = Double($0) }),
                                in: 0...5, format: .seconds)
                    ValueSlider("Fade out", value: Binding(get: { Float(model.audio.musicFadeOut) }, set: { model.audio.musicFadeOut = Double($0) }),
                                in: 0...5, format: .seconds)
                }
                Button("Replace…") { model.chooseMusic() }
                    .buttonStyle(InspectorPillButtonStyle())
            }
            InspectorDeleteButton("Delete Music") { model.deleteSelection() }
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
                model.removeCensors(labeled: label)
            } label: {
                Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .help("Stop blurring these")
            .accessibilityLabel("Stop blurring \(label)")
        }
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Looks

/// The looks, from the footer's Looks button: background, device and light in one click.
struct LooksPopover: View {
    @Environment(AppModel.self) private var model
    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Looks").font(.headline)
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(Look.all) { look in
                    tile(look)
                }
                ForEach(model.presets.looks) { saved in
                    tile(saved.look)
                }
            }
        }
        .padding(14)
        .frame(width: 340)
        .onAppear { if model.lookImages.isEmpty { model.refreshThumbnails() } }
    }

    private func tile(_ look: Look) -> some View {
        Button {
            model.apply(look)
        } label: {
            LookTile(look: look, image: model.lookImages[look.id], selected: model.isCurrent(look))
        }
        .buttonStyle(.plain)
        .help(look.summary)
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

// MARK: - Shared pickers

/// Generic phone (shaped to the recording) or an installed device model, and its colour.
struct DeviceModelPicker: View {
    @Environment(AppModel.self) private var model
    /// What the recording's shape says the device is ("Phone" or "Tablet"), when there's one.
    let genericName: String?

    /// The built-in phones, by the tag the picker uses for them.
    private static let phones: [(tag: String, name: String, size: DeviceSize)] = [
        ("pro", "iPhone 18 Pro", .pro),
        ("pro-max", "iPhone 18 Pro Max", .proMax),
        ("iphone-17", "iPhone 17", .iphone17),
        ("air", "iPhone Air", .air),
        ("duo", "iPhone Duo", .duo),
        ("android", "Pixel 10 Pro", .android),
        ("pixel-xl", "Pixel 10 Pro XL", .pixelXl),
        ("galaxy", "Galaxy S26 Ultra", .galaxy),
    ]

    static let watches: [(tag: String, name: String, size: DeviceSize)] = DeviceSize.names.compactMap { tag, size in
        size.watchFrameName.map { (tag, $0, size) }
    }

    var body: some View {
        @Bindable var model = model
        let families = DeviceModels.installed
        let current = DeviceModels.parse(model.style.deviceModel)
        let tablet = genericName == "Tablet"
        let computer = genericName == "Computer"
        // A computer's screen can use MacBook Pro, iMac, Studio Display or Studio Display XDR; a tablet-shaped recording can
        // be iPad Pro, the unfolded iPhone Duo or Apple Watch; a phone-shaped recording can be any phone.
        InspectorPicker("Model", selection: Binding(
            get: {
                if let current { return "file:" + current.family.id }
                if computer { return model.style.deviceSize == .imac ? "imac" : model.style.deviceSize == .monitorXdr ? "monitor-xdr" : model.style.deviceSize == .monitor ? "monitor" : (DeviceSize.names.first { $0.1 == model.style.deviceSize && model.style.deviceSize.isLaptop }?.0 ?? "laptop-oled") }
                if model.style.deviceSize == .duo { return "duo" }
                if let watch = Self.watches.first(where: { $0.size == model.style.deviceSize }) { return watch.tag }
                if model.style.deviceSize == .monitor { return "monitor" }
                if model.style.deviceSize == .monitorXdr { return "monitor-xdr" }
                if model.style.deviceSize == .imac { return "imac" }
                return tablet ? "tablet" : (Self.phones.first { $0.size == model.style.deviceSize }?.tag ?? "pro")
            },
            set: { tag in
                if let size = DeviceSize.named(tag), size.isLaptop {
                    model.style.deviceModel = ""
                    model.style.deviceSize = size
                    model.style.deviceColor = size.fitting(model.style.deviceColor)
                } else if tag == "monitor" || tag == "monitor-xdr" || tag == "imac" {
                    let size: DeviceSize = tag == "monitor" ? .monitor : tag == "imac" ? .imac : .monitorXdr
                    model.style.deviceModel = ""
                    model.style.deviceSize = size
                    model.style.deviceColor = size.fitting(model.style.deviceColor)
                } else if let phone = (Self.phones + Self.watches).first(where: { $0.tag == tag }) {
                    model.style.deviceModel = ""
                    model.style.deviceSize = phone.size
                    model.style.deviceColor = phone.size.fitting(model.style.deviceColor)
                } else if tag == "tablet" {
                    model.style.deviceModel = ""
                    model.style.deviceSize = .pro
                    model.style.deviceColor = DeviceSize.pro.fitting(model.style.deviceColor)
                } else if let family = families.first(where: { "file:" + $0.id == tag }) {
                    model.style.deviceModel = DeviceModels.id(family: family.id, color: family.colors[0].id)
                } else {
                    model.style.deviceModel = ""
                }
            })) {
            if computer {
                Text("MacBook Pro 14\" OLED").tag("laptop-oled")
                Text("MacBook Pro 16\" OLED").tag("laptop-16-oled")
                Text("MacBook Pro 14\"").tag("laptop")
                Text("MacBook Pro 16\"").tag("laptop-16")
                Text("iMac 24\"").tag("imac")
                Text("Studio Display").tag("monitor")
                Text("Studio Display XDR").tag("monitor-xdr")
            } else if tablet {
                Text(model.preview.tabletName).tag("tablet")
                Text("iPhone Duo").tag("duo")
            } else {
                ForEach(Self.phones, id: \.tag) { Text($0.name).tag($0.tag) }
            }
            if !computer {
                ForEach(Self.watches, id: \.tag) { Text($0.name).tag($0.tag) }
            }
            if !families.isEmpty {
                Divider()
                ForEach(families) { Text($0.name).tag("file:" + $0.id) }
            }
        }
        .help("The built-in devices take the recording's shape. A model file crops the recording to its screen.")
        if let current, current.family.colors.count > 1 {
            InspectorPicker("Colour", selection: Binding(
                get: { current.color },
                set: { model.style.deviceModel = DeviceModels.id(family: current.family.id, color: $0) })) {
                ForEach(current.family.colors, id: \.id) { Text($0.name).tag($0.id) }
            }
        }
    }
}

extension Studio: CaseIterable {
    public static var allCases: [Studio] { [.soft, .strips, .ring, .rim, .bright, .halo] }
    var title: String {
        switch self {
        case .soft: "Soft"
        case .strips: "Strip lights"
        case .ring: "Ring"
        case .rim: "Rim (dark)"
        case .bright: "Bright"
        case .halo: "Halo (dark)"
        }
    }
}

/// Text animations in sections: the whole text, then letters, words and lines.
struct TextAnimPicker: View {
    let label: String
    @Binding var selection: TextAnim

    var body: some View {
        InspectorPicker(label, selection: $selection) {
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
