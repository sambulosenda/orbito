import AnimatorKit
import SwiftUI

// The intro and outro cards: switching them on, showing them while they're edited, and their
// controls in the inspector. Where they play is CardTiming's business (AnimatorKit); on the
// timeline they're CardTiles.

extension CardKind {
    var symbol: String { self == .intro ? "rectangle.lefthalf.inset.filled" : "rectangle.righthalf.inset.filled" }
    var shortTitle: String { self == .intro ? "Intro" : "Outro" }
}

extension AppModel {
    /// Turns a card on or off, as one undo step. Turned on, the playhead goes to it.
    func setCard(_ kind: CardKind, on: Bool) {
        guard cards.isOn(kind) != on else { return }
        checkpoint()
        if kind == .intro { cards.intro = on } else { cards.outro = on }
        cardToFocus = on ? kind : nil
        if on { showCard(kind) } else if selection == .card(kind) { selection = nil }
    }

    /// Puts the playhead where `kind` stands complete (unless it's already in that card), so a
    /// change to the card is seen as it's made.
    func showCard(_ kind: CardKind) {
        guard input != nil, cards.shows(kind) else { return }
        if !preview.isPlaying, preview.card(at: preview.time) == kind { return }
        preview.pause()
        preview.seek(to: preview.holdTime(kind))
    }

    /// The card a change to their shared look shows: the selected one, the one under the
    /// playhead, else the first that's on.
    var cardInView: CardKind? {
        if case .card(let k) = selection, cards.shows(k) { return k }
        if let k = preview.card(at: preview.time) { return k }
        return CardKind.allCases.first { cards.shows($0) }
    }

    /// Selects a card (its settings open in the inspector) and shows it.
    func selectCard(_ kind: CardKind) {
        selection = .card(kind)
        showCard(kind)
    }

    /// Insert menu: adds the card (or selects it, when it's already on).
    func insertCard(_ kind: CardKind) {
        if input != nil, mode != .edit { switchMode(to: .edit) }
        setCard(kind, on: true)
        selection = .card(kind)
        showInspector = true
    }
}

/// The Canvas tab's Intro & Outro: a switch for each card with its own words, then the look the
/// two share.
struct CardsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        InspectorSection("Intro & Outro") {
            Text("Cards that play before and after the video, with your app's name. They add to its length; nothing of the recording is covered.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            CardSwitch(kind: .intro)
            if model.cards.intro { CardWords(kind: .intro) }
            CardSwitch(kind: .outro)
            if model.cards.outro { CardWords(kind: .outro) }
            if model.cards.intro || model.cards.outro {
                Divider()
                CardLook()
            }
        }
    }
}

/// The selection tab for a card picked on the timeline.
struct CardInspector: View {
    @Environment(AppModel.self) private var model
    let kind: CardKind

    var body: some View {
        InspectorSection(kind.title, id: "card.\(kind.rawValue)") {
            CardStylePicker(kind: kind)
            CardWords(kind: kind)
            CardContent(kind: kind)
        }
        InspectorGroupHeader("Both Cards")
        InspectorSection("Look", id: "card.look") {
            CardLook()
        }
        InspectorDeleteButton("Remove \(kind.title)") { model.setCard(kind, on: false) }
    }
}

private struct CardSwitch: View {
    @Environment(AppModel.self) private var model
    let kind: CardKind

    var body: some View {
        Toggle(kind.title, isOn: Binding(get: { model.cards.isOn(kind) }, set: { model.setCard(kind, on: $0) }))
            .help(kind == .intro ? "A card with your app's name before the video. The video starts as it leaves."
                                 : "A closing card after the video, with what to do next. It arrives over the video's last moment.")
    }
}

/// What a card shows: its name and line, a feature list, a stat, or an end card.
private struct CardStylePicker: View {
    @Environment(AppModel.self) private var model
    let kind: CardKind

    var body: some View {
        InspectorPicker("Shows", selection: Binding(get: { model.cards.style(kind) }, set: { style in
            if kind == .intro { model.cards.introStyle = style } else { model.cards.outroStyle = style }
            model.showCard(kind)
        })) {
            ForEach(CardStyle.allCases, id: \.self) { Text($0.name).tag($0) }
        }
        .help("Title: the name and a line. Feature List: a heading and up to four lines, ticked in turn. Stat: a number counting up and what it counts. End Card: the logo, the name, what to do next on a button and a web address.")
    }
}

/// The words a feature list, a stat or an end card has besides the name and line.
private struct CardContent: View {
    @Environment(AppModel.self) private var model
    let kind: CardKind

    var body: some View {
        @Bindable var model = model
        switch model.cards.style(kind) {
        case .title: EmptyView()
        case .features:
            VStack(alignment: .leading, spacing: 6) {
                ForEach(0..<4, id: \.self) { i in
                    TextField("Feature \(i + 1)", text: Binding(
                        get: { i < model.cards.features.count ? model.cards.features[i] : "" },
                        set: { v in
                            while model.cards.features.count <= i { model.cards.features.append("") }
                            model.cards.features[i] = v
                            while model.cards.features.last?.isEmpty == true { model.cards.features.removeLast() }
                            model.showCard(kind)
                        }), prompt: Text(i == 0 ? "What it does, in a few words" : "Another (optional)"))
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("Feature \(i + 1)")
                }
            }
        case .stat:
            TextField("Number", text: $model.cards.statValue, prompt: Text("10×, 2,500+, 99.9%"))
                .textFieldStyle(.roundedBorder)
                .help("The number it counts up to, as it should read")
            TextField("What it counts", text: $model.cards.statLabel, prompt: Text("faster than by hand"))
                .textFieldStyle(.roundedBorder)
        case .endCard:
            if kind == .outro {
                TextField("Line", text: $model.cards.outroLine, prompt: Text("Over the button (optional)"))
                    .textFieldStyle(.roundedBorder)
                    .help("A line between the name and the button: the video's headline, say")
            }
            TextField("Web address", text: $model.cards.url, prompt: Text("yourapp.com (optional)"))
                .textFieldStyle(.roundedBorder)
                .help("Shown under the call to action")
        }
    }
}

/// A card's words and length.
private struct CardWords: View {
    @Environment(AppModel.self) private var model
    let kind: CardKind
    @FocusState private var focused: Field?

    private enum Field { case name, line }

    private func focusIfNew() {
        guard model.cardToFocus == kind else { return }
        model.cardToFocus = nil
        let w = model.cards.words(kind)
        if w.name.isEmpty { focused = .name } else if w.line.isEmpty { focused = .line }
    }

    var body: some View {
        @Bindable var model = model
        let cards = model.cards
        VStack(alignment: .leading, spacing: 10) {
            if cards.style(kind) == .stat {
                // A stat shows its number and what it counts, not the name.
            } else if kind == .intro {
                TextField("Name", text: $model.cards.name, prompt: Text("App name"))
                    .textFieldStyle(.roundedBorder)
                    .focused($focused, equals: .name)
                    .accessibilityLabel("Intro name")
                TextField("Tagline", text: $model.cards.tagline, prompt: Text("What it does (optional)"))
                    .textFieldStyle(.roundedBorder)
                    .focused($focused, equals: .line)
                    .accessibilityLabel("Intro tagline")
            } else {
                TextField("Name", text: $model.cards.outroName,
                          prompt: Text(cards.name.isEmpty ? "App name" : cards.name))
                    .textFieldStyle(.roundedBorder)
                    .help("Left empty, the outro shows the intro's name")
                    .focused($focused, equals: .name)
                    .accessibilityLabel("Outro name")
                TextField("Call to action", text: $model.cards.outroTagline, prompt: Text("Download on the App Store"))
                    .textFieldStyle(.roundedBorder)
                    .focused($focused, equals: .line)
                    .help("What viewers should do next: where to get the app, a website, a launch date")
                    .accessibilityLabel("Outro call to action")
            }
            if !cards.shows(kind) {
                Label(cards.style(kind) == .features ? "Type a feature to show the \(kind.shortTitle.lowercased())."
                      : cards.style(kind) == .stat ? "Type a number to show the \(kind.shortTitle.lowercased())."
                      : "Type a name or choose a logo to show the \(kind.shortTitle.lowercased()).", systemImage: "exclamationmark.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ValueSlider("Length", value: Binding(get: { Float(cards.length(kind)) },
                                                set: { v in
                                                    if kind == .intro { model.cards.duration = Double(v) } else { model.cards.outroDuration = Double(v) }
                                                }),
                        in: Float(CardSettings.lengths.lowerBound)...Float(CardSettings.lengths.upperBound), format: .seconds)
                .help(kind == .intro ? "How long the intro plays; its last half second dissolves into the video"
                                     : "How long the outro plays, from when it starts to arrive")
        }
        // A card just turned on: the cursor goes where its words are missing. (Only then: a text
        // field with the cursor in it would take Space, which plays.)
        .onAppear(perform: focusIfNew)
        .onChange(of: model.cardToFocus) { focusIfNew() }
        .onChange(of: kind == .intro ? cards.name : cards.outroName) { model.showCard(kind) }
        .onChange(of: kind == .intro ? cards.tagline : cards.outroTagline) { model.showCard(kind) }
    }
}

/// What the two cards share: logo, layout, background and how things arrive.
private struct CardLook: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 12) {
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
                        .help("An app icon (rounded like one) or a logo or wordmark with a see-through background")
                }
            }
            LabeledContent("Font") {
                FontPicker(family: $model.cards.font)
            }
            .onChange(of: model.cards.font) { if let k = model.cardInView { model.showCard(k) } }
            ValueSlider("Text Size", value: $model.cards.textScale, in: CardSettings.textScales, format: .percent, default: 1)
                .onChange(of: model.cards.textScale) { if let k = model.cardInView { model.showCard(k) } }
            InspectorPicker("Layout", selection: $model.cards.layout) {
                ForEach(CardLayout.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .help("Where the logo sits next to the name")
            InspectorSegmented("Behind", selection: $model.cards.background,
                               items: CardBackground.allCases.map { SegmentItem($0, $0.name) })
                .help("The cards' own colours; the scene's background (moving, when it moves) with the device out of the frame while a card is up; or, for the outro, the app itself: the device eases low and holds the last screen under the card's words")
            if model.cards.background == .colours {
                InspectorPicker("Background", selection: customColours) {
                    Text("Video’s Colours").tag(false)
                    Text("Custom").tag(true)
                }
                .help("The cards' gradient: the background's colours, or your own")
            }
            if model.cards.background == .colours, let colours = model.cards.colors {
                InspectorColorRow("Top", selection: Binding(get: { model.color(colours.top) },
                                                           set: { model.cards.colors?.top = model.rgbColor($0) }))
                InspectorColorRow("Bottom", selection: Binding(get: { model.color(colours.bottom) },
                                                              set: { model.cards.colors?.bottom = model.rgbColor($0) }))
            }
            InspectorPicker("Logo arrives", selection: $model.cards.logoAnim) {
                ForEach([("Pop", TextAnim.pop), ("Rise", .rise), ("Fade", .fade), ("Orbit", .orbit),
                         ("Swoop", .swoop), ("Zoom", .zoom), ("Twist", .swing)], id: \.0) { Text($0.0).tag($0.1) }
            }
            .help("How the logo arrives")
            TextAnimPicker(label: "Text arrives", selection: $model.cards.textAnim)
                .help("How the name and the line under it arrive")
        }
        .onChange(of: model.cards.logo) { if let k = model.cardInView { model.showCard(k) } }
        .onChange(of: model.cards.layout) { if let k = model.cardInView { model.showCard(k) } }
        .onChange(of: model.cards.colors?.top) { if let k = model.cardInView { model.showCard(k) } }
        .onChange(of: model.cards.colors?.bottom) { if let k = model.cardInView { model.showCard(k) } }
    }

    private var customColours: Binding<Bool> {
        Binding(get: { model.cards.colors != nil }, set: { custom in
            if custom {
                let p = model.preview.palette
                model.cards.colors = p.count == 2 ? (p[0], p[1]) : (Rgb(r: 0.36, g: 0.42, b: 0.98), Rgb(r: 0.09, g: 0.07, b: 0.25))
            } else {
                model.cards.colors = nil
            }
        })
    }
}
