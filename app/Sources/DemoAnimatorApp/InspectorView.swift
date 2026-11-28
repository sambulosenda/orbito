import AnimatorKit
import SwiftUI

// MARK: - The inspector

/// The sidebar beside the canvas, the same in Style and Edit. Two tabs hold what applies to
/// the whole video (Canvas; Device & Scene), and a third, there only while something is
/// selected, holds that one thing's settings and opens by itself when it is picked. The
/// timeline is the list of things in the video; the inspector never lists them again.
struct InspectorView: View {
    @Environment(AppModel.self) private var model
    private let preview: PreviewController

    init(preview: PreviewController) { self.preview = preview }

    var body: some View {
        @Bindable var model = model
        let item = model.inspectedItem
        let tab: InspectorTab = model.inspectorTab == .item && item == nil ? .canvas : model.inspectorTab
        VStack(spacing: 0) {
            InspectorTabBar(selection: $model.inspectorTab, shown: tab, item: item)
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 6)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if model.input == nil {
                        NeedsVideo()
                    } else {
                        switch tab {
                        case .canvas: CanvasPage(preview: preview)
                        case .scene: ScenePage(preview: preview)
                        case .item: ItemPage(preview: preview)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 16)
            }
            // A new tab or a new selection starts at the top.
            .id(tab == .item ? item?.key ?? "item" : "\(tab)")
            InspectorFooter()
        }
        .toggleStyle(InspectorToggleStyle())
        .labeledContentStyle(InspectorLabeledContentStyle())
    }
}

/// The inspector's tabs. The third is whatever is selected.
enum InspectorTab: Hashable {
    case canvas, scene, item
}

/// The selected thing, as the third tab shows it.
struct InspectedItem: Equatable {
    /// Changes when a different thing is selected.
    let key: String
    let symbol: String
    let name: String
}

extension AppModel {
    /// What the third tab is about: the selection, else the clip picked in the timeline.
    var inspectedItem: InspectedItem? {
        switch selection {
        case .title(let id):
            guard titles.contains(where: { $0.id == id }) else { return nil }
            return InspectedItem(key: "title.\(id)", symbol: "textformat", name: "Title")
        case .shot(let id):
            guard let shot = shots.first(where: { $0.id == id }) else { return nil }
            return shot.isDevice
                ? InspectedItem(key: "shot.\(id)", symbol: "iphone.gen3", name: "Device Move")
                : InspectedItem(key: "shot.\(id)", symbol: "point.topleft.down.to.point.bottomright.curvepath", name: "Camera Move")
        case .censor(let id):
            guard censors.contains(where: { $0.id == id }) else { return nil }
            return InspectedItem(key: "censor.\(id)", symbol: "eye.slash", name: "Blur")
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
            return InspectedItem(key: "deviceTrack.\(id)", symbol: track.linked ? "link" : "iphone.gen3", name: track.name)
        case .rotation(let id):
            guard rotationMarkers.contains(where: { $0.id == id }) else { return nil }
            return InspectedItem(key: "rotation.\(id)", symbol: "rotate.right", name: "Rotation")
        case .caption(let id):
            guard captions.cues.contains(where: { $0.id == id }) else { return nil }
            return InspectedItem(key: "caption.\(id)", symbol: "captions.bubble", name: "Caption")
        case nil:
            guard let i = selectedClip else { return nil }
            return InspectedItem(key: "clip.\(i)", symbol: "film", name: "Clip")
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

/// Icon tabs on one track: Canvas, Device & Scene, and the selection's own.
struct InspectorTabBar: View {
    @Binding var selection: InspectorTab
    /// The tab on screen (the selection's tab falls back to Canvas when nothing is selected).
    let shown: InspectorTab
    let item: InspectedItem?

    var body: some View {
        HStack(spacing: 2) {
            segment(.canvas, symbol: "square.on.square", name: "Canvas")
            segment(.scene, symbol: "globe", name: "Device & Scene")
            if let item { segment(.item, symbol: item.symbol, name: item.name) }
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
            Group {
                if model.mode == .style {
                    Button {
                        model.switchMode(to: .edit)
                    } label: {
                        Text("Next: Edit").frame(maxWidth: .infinity)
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
    let selection: Binding<Color>

    init(_ title: String, selection: Binding<Color>) {
        self.title = title
        self.selection = selection
    }

    var body: some View {
        InspectorRow(title) {
            ColorPicker(title, selection: selection, supportsOpacity: false).labelsHidden()
        }
    }
}

struct SegmentItem<Value: Hashable> {
    let value: Value
    let title: String
    var symbol: String?

    init(_ value: Value, _ title: String, symbol: String? = nil) {
        self.value = value
        self.title = title
        self.symbol = symbol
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
                    Image(systemName: symbol)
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

enum SliderFormat { case percent, degrees, multiplier, bounce, seconds, millimetres, points }

/// A title's size as it is shown everywhere: in points on a 1080p video (the value itself is a
/// fraction of the frame's shorter side).
func titlePoints(_ size: Float) -> String { "\(Int((size * 1080).rounded())) pt" }

/// The name and value on one line, the slider the full width under them.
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
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(title).lineLimit(1)
                Spacer(minLength: 8)
                Text(text)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.primary.opacity(0.07)))
            }
            .accessibilityHidden(true)
            Slider(value: $value, in: range)
                .labelsHidden()
                .controlSize(.small)
                .accessibilityLabel(title)
                .accessibilityValue(text)
        }
    }
}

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
    @Binding var selection: Rgb

    init(_ title: String, selection: Binding<Rgb>) {
        self.title = title
        _selection = selection
    }

    var body: some View {
        let swatches = [Rgb(r: 1, g: 1, b: 1), Rgb(r: 0, g: 0, b: 0)] + model.preview.palette
        InspectorRow(title) {
            HStack(spacing: 6) {
                ForEach(Array(swatches.enumerated()), id: \.offset) { idx, c in
                    let on = abs(c.r - selection.r) + abs(c.g - selection.g) + abs(c.b - selection.b) < 0.02
                    Button {
                        selection = c
                    } label: {
                        Circle()
                            .fill(model.color(c))
                            .overlay(Circle().strokeBorder(on ? Color.accentColor : Color.secondary.opacity(0.4), lineWidth: on ? 2 : 1))
                            .frame(width: 17, height: 17)
                    }
                    .buttonStyle(.plain)
                    .help(idx == 0 ? "White" : idx == 1 ? "Black" : "From the video")
                    .accessibilityLabel(idx == 0 ? "\(title): white" : idx == 1 ? "\(title): black" : "\(title): video palette colour \(idx - 1)")
                }
                ColorPicker(title, selection: Binding(get: { model.color(selection) },
                                                      set: { selection = model.rgbColor($0) }),
                            supportsOpacity: false)
                    .labelsHidden()
                    .help("Any colour")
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

// MARK: - Canvas tab

struct CanvasPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let preview: PreviewController

    var body: some View {
        InspectorSection("Canvas") {
            InspectorPicker("Aspect Ratio", selection: aspect) {
                ForEach(FormatMenu.video, id: \.0) { Text($0.1).tag($0.0) }
                Divider()
                ForEach(FormatMenu.appStore, id: \.0) { Text($0.1).tag($0.0) }
            }
        }
        BackgroundSection(preview: preview)
        CardsSection()
        CaptionsCanvasSection()
    }

    private var aspect: Binding<OutputAspect> {
        Binding(get: { model.aspect }, set: { a in
            withAnimation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.86)) { model.aspect = a }
        })
    }
}

struct BackgroundSection: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController

    var body: some View {
        @Bindable var model = model
        InspectorSection("Background") {
            InspectorPicker("Style", selection: $model.backgroundMode) {
                ForEach(BackgroundMode.allCases) { Text($0.title).tag($0) }
            }
            switch model.backgroundMode {
            case .auto:
                LabeledContent(preview.isStill ? "From screenshot" : "From video") { PaletteSwatches(colors: preview.palette) }
                if preview.palette.count == 2 {
                    Button("Edit as Gradient") { model.usePaletteAsGradient() }
                        .buttonStyle(InspectorPillButtonStyle())
                        .help("Start a custom gradient from the video's colours")
                }
            case .gradient:
                InspectorColorRow("Top", selection: $model.color1)
                InspectorColorRow("Bottom", selection: $model.color2)
                if preview.palette.count == 2 {
                    LabeledContent(preview.isStill ? "From screenshot" : "From video") {
                        Button { model.usePaletteAsGradient() } label: { PaletteSwatches(colors: preview.palette) }
                            .buttonStyle(.plain)
                            .help("Use the video's colours")
                    }
                }
            case .solid:
                InspectorColorRow("Colour", selection: $model.color1)
            case .image:
                LabeledContent("Image") {
                    Button(model.backgroundImage?.lastPathComponent ?? "Choose…") { model.chooseBackgroundImage() }
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            case .blur:
                Text("The recording itself, blurred and dimmed behind the device.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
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
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        if [.auto, .gradient, .solid].contains(model.backgroundMode) {
            InspectorSection("Pattern", isOn: Binding(
                get: { model.style.pattern != .none },
                set: { model.style.pattern = $0 ? .dots : .none })) {
                InspectorPicker("Kind", selection: $model.style.pattern) {
                    ForEach(BackgroundPattern.allCases.filter { $0 != .none }, id: \.self) { Text($0.title).tag($0) }
                }
                InspectorColorRow("Colour", selection: Binding(get: { model.color(model.style.patternColor) },
                                                              set: { model.style.patternColor = model.rgbColor($0) }))
                ValueSlider("Opacity", value: $model.style.patternOpacity, in: 0.02...0.6, format: .percent)
                ValueSlider("Spacing", value: $model.style.patternSize, in: 0.01...0.2, format: .percent)
                ValueSlider("Weight", value: $model.style.patternWeight, in: 0.05...0.9, format: .percent)
                ValueSlider("Rotation", value: $model.style.patternRotationDeg, in: -90...90, format: .degrees)
            }
        }
    }
}

struct CardsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        InspectorSection("Intro & Outro") {
            Toggle("Intro Card", isOn: $model.cards.intro)
                .help("A title card that opens the video, then fades to the device")
            Toggle("Outro Card", isOn: $model.cards.outro)
                .help("A closing card that fades in over the end")
            if model.cards.intro || model.cards.outro {
                TextField("Name", text: $model.cards.name, prompt: Text("App Name"))
                    .textFieldStyle(.roundedBorder)
                TextField("Tagline", text: $model.cards.tagline, prompt: Text("Tagline (optional)"))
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
                InspectorPicker("Layout", selection: $model.cards.layout) {
                    ForEach(CardLayout.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .help("Where the logo sits next to the name and tagline")
                InspectorPicker("Logo arrives", selection: $model.cards.logoAnim) {
                    ForEach([("Pop", TextAnim.pop), ("Rise", .rise), ("Fade", .fade), ("Orbit", .orbit),
                             ("Swoop", .swoop), ("Zoom", .zoom), ("Twist", .swing)], id: \.0) { Text($0.0).tag($0.1) }
                }
                .help("How the logo arrives")
                TextAnimPicker(label: "Text arrives", selection: $model.cards.textAnim)
                    .help("How the name and tagline arrive")
                ValueSlider("Length", value: Binding(get: { Float(model.cards.duration) },
                                                    set: { model.cards.duration = Double($0) }),
                            in: 1.5...5, format: .seconds)
            }
        }
    }
}

// MARK: - Device & Scene tab

struct ScenePage: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController

    var body: some View {
        MultiDeviceSection()
        InspectorGroupHeader("Look")
        DeviceSection(preview: preview)
        InspectorGroupHeader("Motion")
        MotionTuningSection()
        InspectorGroupHeader("Lighting")
        ShadowLightSection()
        Button("Reset All Styling") { model.style = model.restingStyle }
            .buttonStyle(.plain)
            .foregroundStyle(.red)
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .help("Puts the device, background and light back as the look had them")
    }
}

struct DeviceSection: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController

    var body: some View {
        @Bindable var model = model
        InspectorSection("Device") {
            DeviceModelPicker(genericName: model.input != nil ? preview.deviceName : nil)
            if model.style.deviceModel.isEmpty {
                if !model.style.flat && !model.style.clay {
                    InspectorPicker("Colour", selection: $model.style.deviceColor) {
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
                InspectorSegmented("Style", selection: $model.style.flat,
                                   items: [SegmentItem(false, "Realistic"), SegmentItem(true, "Flat")])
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
                InspectorColorRow("Clay colour", selection: Binding(get: { model.color(model.style.clayColor) },
                                                                   set: { model.style.clayColor = model.rgbColor($0) }))
            }
        }
        InspectorGroupHeader("Transform")
        InspectorSection("Size & Placement", id: "Transform") {
            ValueSlider("Size", value: $model.style.deviceScale, in: 0.4...1.6, format: .percent)
            DevicePlacementControls()
        }
        InspectorSection("Position & Angle", collapsed: true) {
            DevicePoseSliders()
        }
        .help("Or drag the device on the canvas")
    }
}

struct MotionTuningSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        InspectorSection("Timing & Transitions", id: "Motion") {
            ValueSlider("Speed", value: $model.style.motionSpeed, in: 0.5...2, format: .multiplier)
            ValueSlider("Bounciness", value: $model.style.motionBounce, in: 0...1, format: .bounce)
            ValueSlider("Motion blur", value: $model.style.motionBlur, in: 0...1, format: .percent)
            InspectorPicker("Enter", selection: Binding(get: { model.entrance }, set: { model.setEntrance($0) })) {
                Text("With the Motion").tag(TransitionKind?.none)
                ForEach(TransitionKind.allCases, id: \.self) { Text($0.title).tag(TransitionKind?.some($0)) }
            }
            .help("How the device arrives at the start of the video, on top of the motion preset")
            InspectorPicker("Leave", selection: Binding(get: { model.exitMove }, set: { model.setExit($0) })) {
                Text("Stay").tag(TransitionKind?.none)
                ForEach(TransitionKind.allCases, id: \.self) { Text($0.title).tag(TransitionKind?.some($0)) }
            }
            .help("How the device leaves at the end of the video")
            if model.motion != .static {
                Button("Edit as Keyframes") { model.editMotionAsKeyframes() }
                    .buttonStyle(InspectorPillButtonStyle())
                    .help("Turn this motion into device keyframes you can change one by one (it stops following Speed and Bounciness)")
            }
            Text(model.currentPreset.summary)
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct ShadowLightSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        InspectorSection("Shadow") {
            ValueSlider("Softness", value: $model.style.shadowSoftness, in: 0...1, format: .percent)
            ValueSlider("Opacity", value: $model.style.shadowOpacity, in: 0...1, format: .percent)
            ValueSlider("Light angle", value: $model.style.lightAngleDeg, in: -180...180, format: .degrees)
        }
        InspectorSection("Studio Light") {
            InspectorPicker("Studio", selection: $model.style.studio) {
                ForEach(Studio.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            ValueSlider("Brightness", value: $model.style.envIntensity, in: 0.2...2.5, format: .multiplier)
            ValueSlider("Turn", value: $model.style.envYawDeg, in: -180...180, format: .degrees)
            ValueSlider("Screen light", value: $model.style.screenLight, in: 0...1, format: .percent)
        }
        InspectorGroupHeader("Effects")
        InspectorSection("Bloom", isOn: Binding(get: { model.style.bloom > 0 },
                                                set: { model.style.bloom = $0 ? 0.4 : 0 })) {
            ValueSlider("Amount", value: $model.style.bloom, in: 0.05...1, format: .percent)
            ValueSlider("Threshold", value: $model.style.bloomThreshold, in: 0.5...1.5, format: .multiplier)
            ValueSlider("Spread", value: $model.style.bloomSpread, in: 0...1, format: .percent)
        }
        InspectorSection("Lens Blur", isOn: Binding(get: { model.style.lensBlur > 0 },
                                                    set: { model.style.lensBlur = $0 ? 0.3 : 0 })) {
            ValueSlider("Amount", value: $model.style.lensBlur, in: 0.05...1, format: .percent)
            ValueSlider("Focus", value: $model.style.focusOffset, in: -1...1, format: .multiplier)
        }
        InspectorSection("Reflection", isOn: Binding(get: { model.style.reflection > 0 },
                                                     set: { model.style.reflection = $0 ? 0.6 : 0 })) {
            ValueSlider("Strength", value: $model.style.reflection, in: 0.05...1, format: .percent)
        }
    }
}

// MARK: - Selection tab

struct ItemPage: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController

    var body: some View {
        let length = max(0.5, preview.trimEnd - preview.trimStart)
        switch model.selection {
        case .title(let id):
            if let title = model.binding(title: id) { TitleInspector(title: title, length: length) }
        case .shot(let id):
            if let shot = model.binding(shot: id) { ShotInspector(shot: shot, length: length) }
        case .censor(let id):
            if let censor = model.binding(censor: id) { CensorInspector(censor: censor, preview: preview) }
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
        case .caption(let id):
            if let cue = model.binding(caption: id) { CaptionCueInspector(cue: cue, maxDuration: preview.duration) }
        case nil:
            if let i = model.selectedClip { VideoClipInspector(index: i, preview: preview) }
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
        InspectorActions {
            Button {
                showPresets.toggle()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "square.grid.2x2")
                    Text("Text Presets")
                    Spacer(minLength: 4)
                    Text(TitlePreset.matching(title)?.name ?? "Custom").foregroundStyle(.secondary)
                }
            }
            .buttonStyle(InspectorPillButtonStyle(alignment: .leading))
            .help("Size, weight, colour and background together")
            .popover(isPresented: $showPresets, arrowEdge: .leading) { TitlePresetList(title: $title) }
        }

        InspectorGroupHeader("Content")
        InspectorSection("Text") {
            TextField("Text", text: $title.text, axis: .vertical)
                .lineLimit(3...6)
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
            ValueSlider("Starts", value: seconds(\.start), in: 0...Float(length), format: .seconds)
            ValueSlider("Lasts", value: seconds(\.duration), in: 0.5...max(0.6, Float(length)), format: .seconds)
        }

        InspectorGroupHeader("Transform")
        InspectorSection("Position") {
            InspectorSegmented("Layering", selection: $title.depth, items: [
                SegmentItem(LayerDepth.scene, "3D"), SegmentItem(LayerDepth.front, "Front"), SegmentItem(LayerDepth.back, "Back"),
            ])
            .help("Front: over the device. Back: behind it. 3D: beside the device in the scene, moving with the camera")
            InspectorPicker("Place", selection: position) {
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
        }

        InspectorGroupHeader("Animation")
        InspectorSection("Enter & Leave", id: "Animation") {
            TextAnimPicker(label: "Enters", selection: $title.animIn)
            TextAnimPicker(label: "Leaves", selection: $title.animOut)
        }

        InspectorGroupHeader("Appearance")
        InspectorSection("Font") {
            InspectorPicker("Font", selection: $title.font) {
                ForEach(TitleRenderer.fontChoices, id: \.self) { Text($0).tag($0) }
            }
            InspectorPicker("Weight", selection: $title.weight) {
                ForEach(TitleWeight.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
            }
            InspectorSegmented("Alignment", selection: $title.align, items: [
                SegmentItem(TitleAlign.left, "Left", symbol: "text.alignleft"),
                SegmentItem(TitleAlign.center, "Centre", symbol: "text.aligncenter"),
                SegmentItem(TitleAlign.right, "Right", symbol: "text.alignright"),
            ])
            ValueSlider("Size", value: $title.size, in: 0.03...0.16, format: .points)
                .help("Text size, in points on a 1080p video")
            SwatchRow("Colour", selection: $title.color)
        }
        InspectorSection("Background", id: "title.background", isOn: Binding(
            get: { title.background != .none },
            set: { title.background = $0 ? .pill : .none })) {
            InspectorSegmented(nil, selection: $title.background, items: [
                SegmentItem(TitleBackground.pill, "Pill"), SegmentItem(TitleBackground.box, "Box"),
            ])
            SwatchRow("Colour", selection: $title.backgroundColor)
        }
        InspectorSection("Outline", id: "title.outline", isOn: $title.stroke) {
            SwatchRow("Colour", selection: $title.strokeColor)
        }
        InspectorSwitchSection("Shadow", isOn: $title.shadow)
        InspectorDeleteButton(model.deleteLabel(singular: "Title", plural: "Titles")) {
            model.deleteAllSelected()
        }
    }
}

/// Ready-made title looks.
struct TitlePreset {
    let name: String
    let apply: (inout Title) -> Void
    /// What `apply` sets, to tell which style a title currently has.
    let matches: (Title) -> Bool

    static let all: [TitlePreset] = [
        TitlePreset(name: "Headline", apply: { $0.weight = .bold; $0.size = 0.075; $0.background = .none; $0.shadow = true },
                    matches: { $0.weight == .bold && abs($0.size - 0.075) < 0.002 && $0.background == .none }),
        TitlePreset(name: "Big Statement", apply: { $0.weight = .heavy; $0.size = 0.12; $0.background = .none; $0.shadow = true },
                    matches: { $0.weight == .heavy && abs($0.size - 0.12) < 0.002 && $0.background == .none }),
        TitlePreset(name: "Subtitle", apply: { $0.weight = .regular; $0.size = 0.045; $0.background = .none; $0.shadow = true },
                    matches: { $0.weight == .regular && abs($0.size - 0.045) < 0.002 && $0.background == .none }),
        TitlePreset(name: "Caption", apply: { $0.weight = .semibold; $0.size = 0.035; $0.background = .pill; $0.shadow = false },
                    matches: { $0.background == .pill && abs($0.size - 0.035) < 0.002 }),
        TitlePreset(name: "Label", apply: { $0.weight = .bold; $0.size = 0.04; $0.background = .box; $0.shadow = false },
                    matches: { $0.background == .box && abs($0.size - 0.04) < 0.002 }),
    ]

    static func matching(_ t: Title) -> TitlePreset? { all.first { $0.matches(t) } }
}

/// The title styles, as a list beside the Text Presets button.
struct TitlePresetList: View {
    @Binding var title: Title

    var body: some View {
        let current = TitlePreset.matching(title)?.name
        VStack(alignment: .leading, spacing: 0) {
            ForEach(TitlePreset.all, id: \.name) { preset in
                Button {
                    preset.apply(&title)
                } label: {
                    HStack {
                        Text(preset.name)
                        Spacer()
                        if current == preset.name { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(current == preset.name ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(6)
        .frame(width: 220)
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

    var body: some View {
        InspectorSection(shot.isDevice ? "Device Move" : "Camera Move", id: "shot") {
            if !shot.isDevice {
                InspectorPicker("Move", selection: $shot.kind) {
                    ForEach(CameraMoveKind.choices.filter { $0.kind != .keyframes || shot.kind == .keyframes }, id: \.name) {
                        Label($0.name, systemImage: $0.symbol).tag($0.kind)
                    }
                }
            }
            ValueSlider("Starts", value: seconds(\.start), in: 0...Float(length), format: .seconds)
            ValueSlider("Lasts", value: seconds(\.duration), in: 1...max(1.1, Float(length)), format: .seconds)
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
        InspectorSection("Ripples", isOn: Binding(get: { model.style.rippleSize > 0 },
                                                  set: { model.style.rippleSize = $0 ? 0.4 : 0 })) {
            ValueSlider("Size", value: $model.style.rippleSize, in: 0.1...1, format: .percent)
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
                ValueSlider("Volume", value: binding(\.volume, 0.8), in: 0...1.5, format: .percent)
                Toggle("Loop to the End", isOn: Binding(
                    get: { clip.loop },
                    set: { v in model.updateAudio(id) { $0.loop = v; $0.duration = nil } }))
                if preview.hasRecordingAudio {
                    Toggle("Lower Under Recording Sound", isOn: binding(\.duck, false))
                }
            }
            InspectorSection("Timing", id: "audio.timing") {
                ValueSlider("Starts", value: seconds(\.start), in: 0...Float(model.outputLength), format: .seconds)
                ValueSlider("Start in file", value: seconds(\.sourceIn), in: 0...Float(max(1, model.audioLengths[clip.url] ?? 60)), format: .seconds)
                    .help("Skip into the file (an intro, say)")
            }
            InspectorSection("Fade", id: "audio.fade") {
                HStack(alignment: .top, spacing: 16) {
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

/// A clip of the recording: its sound, what is cropped and blurred, and its taps.
struct VideoClipInspector: View {
    @Environment(AppModel.self) private var model
    let index: Int
    let preview: PreviewController

    private func edge(_ key: WritableKeyPath<CropSettings, Float>) -> Binding<Float> {
        Binding(get: { model.crop[keyPath: key] }, set: { model.crop[keyPath: key] = $0 })
    }

    private var tapSourceText: String {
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
        InspectorActions {
            Button {
                model.findPrivateInfo()
            } label: {
                Label("Auto-Blur", systemImage: "text.viewfinder")
            }
            .disabled(model.scanningPrivacy)
            .help("Reads the recording on this Mac and blurs emails, phone numbers, card and bank account numbers and API keys")
            Button {
                model.drawCensor()
            } label: {
                Label("Blur Area", systemImage: "eye.slash")
            }
            .help("Drag over anything else to hide")
        }
        .buttonStyle(InspectorPillButtonStyle())

        if preview.hasRecordingAudio {
            InspectorGroupHeader("Sound")
            InspectorSection("Recording Sound", id: "clip.sound") {
                ValueSlider("Volume", value: $model.audio.recordingVolume, in: 0...1, format: .percent)
                    .help("The recording's own sound. 0% mutes it.")
            }
        }

        InspectorGroupHeader("Privacy")
        InspectorSection("Crop") {
            Toggle("Hide Status Bar", isOn: Binding(
                get: { model.crop.top >= CropSettings.statusBar - 0.001 },
                set: { model.crop.top = $0 ? CropSettings.statusBar : 0 }))
                .help("Crops the clock, signal and battery off the top of the recording")
            Toggle("Hide Home Indicator", isOn: Binding(
                get: { model.crop.bottom >= CropSettings.homeIndicator - 0.001 },
                set: { model.crop.bottom = $0 ? CropSettings.homeIndicator : 0 }))
        }
        InspectorSection("Crop Edges", collapsed: true) {
            ValueSlider("Top", value: edge(\.top), in: 0...0.4, format: .percent)
            ValueSlider("Bottom", value: edge(\.bottom), in: 0...0.4, format: .percent)
            ValueSlider("Left", value: edge(\.left), in: 0...0.4, format: .percent)
            ValueSlider("Right", value: edge(\.right), in: 0...0.4, format: .percent)
        }
        InspectorSection("Private Info", id: "clip.private") {
            if model.scanningPrivacy {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Reading the recording…").foregroundStyle(.secondary)
                }
            } else if !model.privacyStatus.isEmpty {
                Text(model.privacyStatus).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Auto-Blur finds emails, phone numbers, card and bank numbers and API keys, and blurs them. The recording is read on this Mac.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            let found = Dictionary(grouping: model.censors.filter { $0.label != "Area" }, by: \.label)
            ForEach(found.keys.sorted(), id: \.self) { label in
                FoundRow(label: label, count: found[label]?.count ?? 0)
            }
        }

        if !preview.isStill || !model.touches.isEmpty {
            InspectorGroupHeader("Taps")
            InspectorSection("Detection", id: "clip.taps") {
                HStack(spacing: 8) {
                    if model.detectingTaps {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: model.touches.isEmpty ? "hand.tap" : "hand.tap.fill")
                            .foregroundStyle(model.touches.isEmpty ? Color.secondary : Color.accentColor)
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(model.detectingTaps ? "Looking for taps…" : tapSourceText)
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
                Toggle("Click Preview to Add Taps", isOn: $model.addingTaps)
                    .help("Pause where the finger lands, then click that spot on the device")
            }
            if !model.touches.isEmpty { TapEffectsSections() }
        }

        if model.canDeleteClip {
            InspectorDeleteButton("Delete Clip") {
                model.selectedClip = index
                model.deleteClipAtPlayhead()
            }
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
            InspectorPicker("Model", selection: Binding(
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
                InspectorPicker("Colour", selection: Binding(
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
