import AnimatorKit
import SwiftUI

/// A hand holding the phone (or an iPad, or the Duo): its thumb plays the recording's taps, and a
/// second hand reaches in for the ones the thumb can't reach. Only round a 3D device. It holds the phone throughout, or
/// reaches in to take it and lets go again at the times given (`AppModel.hands`). A laptop's hand
/// opens its lid and works its trackpad.
struct DeviceHandSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        if Hands.holds(model.style) {
            InspectorSection("Hand", id: "deviceHand", isOn: Binding(
                get: { model.style.hand != 0 },
                set: { model.style.hand = $0 ? Hands.Skin.medium.rawValue : 0 })) {
                HandLookRows()
                if !model.preview.isStill, model.sourceDuration >= HandClip.shortest {
                    InspectorSegmented("In the Picture", selection: Binding(get: { !model.hands.isEmpty }, set: { model.handForATime($0) }),
                                       items: [SegmentItem(false, "Throughout"), SegmentItem(true, "For a Time")])
                        .help("For a Time: the hand reaches in to take the phone, and lets go and leaves again.")
                    ForEach(model.hands) { clip in
                        HandClipRow(clip: clip, removable: model.hands.count > 1)
                    }
                    if !model.hands.isEmpty {
                        Button("Add Another Time") { model.addHand() }
                            .buttonStyle(InspectorPillButtonStyle())
                            .disabled(model.roomForHand() == nil)
                    }
                }
            }
            .help("A hand holds the phone and its thumb plays the recording's taps.")
        } else if Hands.opensLid(model.style) {
            InspectorSection("Hand", id: "deviceHand", isOn: Binding(
                get: { model.style.hand != 0 },
                set: { on in
                    model.checkpoint()
                    model.setLaptopHand(on ? Hands.Skin.medium.rawValue : 0)
                })) {
                HandSkinRow()
                InspectorSegmented("Which Hand", selection: $model.style.handLeft,
                                   items: [SegmentItem(true, "Left"), SegmentItem(false, "Right")])
                InspectorSegmented("Clicks On", selection: Binding(get: { LaptopClicks(model.style) }, set: { on in
                    model.checkpoint()
                    model.changeLaptopHand { on.apply(to: &$0) }
                }), items: LaptopClicks.allCases.map { SegmentItem($0, $0.title) })
                    .help("Trackpad: a finger follows the recording's pointer and presses at its clicks, and two fingers push what's scrolled. Screen: a finger touches the screen at each click. None: the hand only opens the lid and types.")
                TypingRows()
                if model.handIsOnDeck, !model.cameraShowsTrackpad {
                    Button("Look at the Hands") {
                        model.checkpoint()
                        model.lookAtTrackpad()
                    }
                        .buttonStyle(InspectorPillButtonStyle())
                        .help("Tilts the camera down: from straight ahead the arm is in front of the screen.")
                }
                Text("It opens the lid when that opens from shut (Open the Lid, or a lid key), and comes back for what is clicked, scrolled and typed. The other hand touches what is on its own side of the screen.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .help("A hand opens the laptop's lid, works its trackpad or touches its screen, and types with the other.")
        }
    }
}

/// One text the hands type: its words, when it starts and how fast.
private struct TypingRow: View {
    @Environment(AppModel.self) private var model
    let typed: TypedText

    var body: some View {
        let edits = model.edits
        let length = Float(max(0.1, edits?.duration ?? model.sourceDuration))
        VStack(alignment: .leading, spacing: 6) {
            if let keys = typed.recorded {
                Text(keys.contains { $0.until != nil } ? "What's typed in the recording" : "The recording's shortcuts")
                    .font(.callout)
                    .help("The hands type for as long as something was typed. Bezelcut doesn't know what, or how many keys: only shortcuts are the keys they were.")
            } else {
                TextField("Text to type", text: Binding(get: { typed.text }, set: { v in change(typed.id) { $0.text = v } }), axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...4)
                InspectorPair {
                    ValueSlider("Starts", value: Binding(get: { Float(edits?.editedTime(ofSource: typed.start) ?? typed.start) },
                                                         set: { v in change(typed.id) { $0.start = edits?.sourceTime(at: Double(v)) ?? Double(v) } }),
                                in: 0...length, format: .seconds)
                    ValueSlider("Speed", value: Binding(get: { Float(typed.rate / TypedText.defaultRate) },
                                                        set: { v in change(typed.id) { $0.rate = Double(v) * TypedText.defaultRate } }),
                                in: Float(TypedText.rates.lowerBound / TypedText.defaultRate)...Float(TypedText.rates.upperBound / TypedText.defaultRate), format: .multiplier)
                }
            }
        }
    }

    private func change(_ id: UUID, _ change: (inout TypedText) -> Void) {
        guard let i = model.typing.firstIndex(where: { $0.id == id }) else { return }
        change(&model.typing[i])
    }
}

/// What the hands type at one place, picked on the timeline.
struct TypingInspector: View {
    @Environment(AppModel.self) private var model
    let id: UUID

    var body: some View {
        if let typed = model.typing.first(where: { $0.id == id }) {
            InspectorSection("Typing", id: "typing") {
                TypingRow(typed: typed)
                Text(typed.recorded == nil
                     ? "Both hands type this on the laptop's keyboard. Drag its bar to move it, or an end to type slower or faster."
                     : "The hands type along with the recording, so this stays where it was typed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Delete", role: .destructive) { model.removeTyping(id) }
                    .buttonStyle(InspectorPillButtonStyle())
            }
        }
    }
}

extension AppModel {
    /// Whether a hand works the laptop's trackpad or its keys in this video: it is on, with something to do.
    var handIsOnDeck: Bool {
        style.hand != 0 && Hands.opensLid(style)
            && (!typing.isEmpty || (style.handPointer && !style.handTouchScreen && (!touches.isEmpty || touches.pointer != nil)))
    }

    /// Whether the camera looks down at the deck, where the hand is.
    var cameraShowsTrackpad: Bool {
        let camera = shots.filter { !$0.isDevice }
        let keyed = camera.flatMap(\.keys).map(\.pitch).min() ?? 0
        return style.cameraPitchDeg + keyed >= Hands.leastPitch
    }

    /// Brings the camera to the trackpad: the director's move made again for it, or the scene's camera.
    func lookAtTrackpad() {
        // (A Front On move stays level: the scene's camera tilts for it.)
        if hasDirectorMove, motion != .frontOn, !isLocked(.camera) {
            direct()
        } else {
            Hands.lookAtTrackpad(&style)
        }
    }

    private func direct() {
        let chosen = selectedShot
        if applyDirector() { selectedShot = chosen.flatMap { id in shots.contains { $0.id == id } ? id : nil } }
    }

    /// Gives a laptop a hand (0: takes it away), on its trackpad or only to open its lid. The
    /// camera goes to the trackpad with a hand that is on it, and back without: the director's
    /// move is made again, or the scene's camera moves. One of the user's own stays as it is.
    func setLaptopHand(_ skin: UInt32, trackpad: Bool? = nil, touch: Bool? = nil) {
        changeLaptopHand { s in
            s.hand = skin
            if let trackpad { s.handPointer = trackpad }
            if let touch { s.handTouchScreen = touch }
        }
    }

    func removeTyping(_ id: UUID) {
        checkpoint()
        setTyping(typing.filter { $0.id != id })
        if case .typing(id) = selection { selection = nil }
    }

    /// The same for what is typed.
    func setTyping(_ list: [TypedText]) { changeLaptopHand(typing: list) { _ in } }

    func changeLaptopHand(typing list: [TypedText]? = nil, _ change: (inout Style) -> Void) {
        let was = handIsOnDeck
        var s = style
        change(&s)
        if s != style { style = s }
        if let list { typing = list }
        guard handIsOnDeck != was else { return }
        if hasUntouchedDirectorMove, !isLocked(.camera) {
            direct()
        } else if was {
            Hands.lookBack(&style)
        } else if !shots.contains(where: { !$0.isDevice }), Hands.cameraIsUntouched(style) {
            Hands.lookAtTrackpad(&style)
        }
    }
}

/// Where a laptop's hand plays the recording's clicks.
enum LaptopClicks: CaseIterable, Hashable {
    case trackpad, screen, none

    var title: String {
        switch self {
        case .trackpad: return "Trackpad"
        case .screen: return "Screen"
        case .none: return "None"
        }
    }

    init(_ s: Style) { self = s.handTouchScreen ? .screen : s.handPointer ? .trackpad : .none }

    func apply(to s: inout Style) {
        s.handTouchScreen = self == .screen
        s.handPointer = self == .trackpad
    }
}

/// What both hands type on the laptop's keyboard, each with its start and its speed.
private struct TypingRows: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ForEach(model.typing) { typed in
            HStack(spacing: 6) {
                TypingRow(typed: typed)
                Button { model.removeTyping(typed.id) } label: { Image(systemName: "minus.circle") }
                    .buttonStyle(.plain)
                    .help("Remove this typing")
            }
        }
        Button("Add Typing") {
            model.checkpoint()
            let at = model.edits?.sourceTime(at: model.preview.time) ?? model.preview.time
            model.setTyping(model.typing + [TypedText(text: "Hello there", start: at)])
        }
            .buttonStyle(InspectorPillButtonStyle())
            .help("Both hands type some text on the laptop's keyboard, from the playhead on.")
    }
}

private struct HandSkinRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        InspectorSwatches(title: "Skin", selection: $model.style.hand, items: Hands.Skin.allCases.map {
            SwatchItem(value: $0.rawValue, name: $0.title, color: Color(.sRGB, red: $0.tone.red / 255, green: $0.tone.green / 255, blue: $0.tone.blue / 255))
        })
    }
}

/// What the hand looks like and which one it is: the same for every time it is in the picture.
private struct HandLookRows: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        HandSkinRow()
        // The Duo is held by the half that stays still as it opens: the right one.
        if Hands.canOnlyPoint(model.style) {
            InspectorSegmented("The Hand", selection: $model.style.handHold,
                               items: [SegmentItem(true, "Holds"), SegmentItem(false, "Only Points")])
                .help("Holds: it has the device in it. Only Points: the device floats, and a finger reaches in for each tap and leaves again.")
            InspectorSegmented(model.style.handHold ? "Holds With" : "Points With", selection: $model.style.handLeft,
                               items: [SegmentItem(true, "Left"), SegmentItem(false, "Right")])
        }
        if Hands.canBeInBoth(model.style) {
            InspectorSegmented("Held In", selection: $model.style.handBoth,
                               items: [SegmentItem(false, "One Hand"), SegmentItem(true, "Two Hands")])
                .help("Two Hands: while it lies open, one hand is on each half. Shut, it is in the right hand only.")
        }
        if Hands.canOnlyPoint(model.style), !model.style.handHold {
            // The finger presses them all.
        } else if !Hands.thumbReaches(model.style, displayAspect: model.preview.displayAspect) {
            InspectorSegmented("Taps With", selection: Binding(get: { model.style.handPointer }, set: { ($0 ? Hands.Taps.both : .thumb).apply(to: &model.style) }),
                               items: [SegmentItem(true, "Finger"), SegmentItem(false, "None")])
                .help(Hands.canBeInBoth(model.style) && model.style.handBoth
                    ? "With the phone in both hands no finger is free: taps show as ripples, but for those on the shut phone."
                    : "Held by its side, the thumb stays at the edge: the other hand's finger presses the taps, or they show as ripples only.")
        } else {
            InspectorSegmented("Taps With", selection: Binding(get: { Hands.Taps(model.style) }, set: { $0.apply(to: &model.style) }),
                               items: Hands.Taps.allCases.map { SegmentItem($0, $0.title) })
                .help("Both: the thumb presses the taps it can reach and the other hand's finger the rest. Thumb: the far ones show as ripples only. Finger: the other hand presses them all.")
        }
    }
}

/// One time the hand is in the picture for. Its times are kept in the recording's seconds, before
/// cuts and speed changes (as a blur's are), but shown on the timeline's clock, where its bar is.
private struct HandClipRow: View {
    @Environment(AppModel.self) private var model
    let clip: HandClip
    let removable: Bool

    var body: some View {
        let edits = model.edits
        let spans = handSpans([clip], edits: edits)
        let shownStart = spans.first?.start ?? clip.start, shownEnd = spans.last?.end ?? clip.end
        let source = { (t: Float) in edits?.sourceTime(at: Double(t)) ?? Double(t) }
        let length = Float(edits?.duration ?? model.sourceDuration), shortest = Float(HandClip.shortest)
        HStack(spacing: 6) {
            InspectorPair {
                ValueSlider("Reaches In", value: Binding(get: { Float(shownStart) }, set: { model.moveHand(clip.id, start: source($0)) }),
                            in: 0...max(0.1, length - shortest), format: .seconds)
                ValueSlider("Leaves", value: Binding(get: { Float(shownEnd) }, set: { model.moveHand(clip.id, end: source($0)) }),
                            in: shortest...max(shortest + 0.1, length), format: .seconds)
            }
            if removable {
                Button { model.hands.removeAll { $0.id == clip.id } } label: { Image(systemName: "minus.circle") }
                    .buttonStyle(.plain)
                    .help("Remove this time")
            }
        }
    }
}

/// A time the hand is in the picture for, picked on the timeline.
struct HandClipInspector: View {
    @Environment(AppModel.self) private var model
    let id: UUID

    var body: some View {
        if let clip = model.hands.first(where: { $0.id == id }) {
            InspectorSection("Hand", id: "handClip") {
                HandClipRow(clip: clip, removable: false)
                HandLookRows()
                Text(model.hands.count > 1
                     ? "The hand reaches in to take the phone, plays the taps made while it holds it, and lets go and leaves. Its skin and which hand it is are the same each time."
                     : "The hand reaches in to take the phone, plays the taps made while it holds it, and lets go and leaves.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Delete", role: .destructive) { model.removeHand(id) }
                    .buttonStyle(InspectorPillButtonStyle())
            }
        }
    }
}

extension AppModel {
    /// The hand in the picture for a time (the middle half of the recording to begin with), or
    /// throughout.
    func handForATime(_ on: Bool) {
        if !on {
            hands = []
        } else if hands.isEmpty {
            let length = max(HandClip.shortest, sourceDuration)
            hands = [HandClip(start: length * 0.25, end: max(length * 0.25 + HandClip.shortest, length * 0.75))]
        }
    }

    /// The longest stretch of the recording no hand is in the picture for, if one could come in for it.
    func roomForHand() -> (Double, Double)? {
        let taken = hands.sorted { $0.start < $1.start }
        var gaps: [(Double, Double)] = [], at = 0.0
        for c in taken {
            gaps.append((at, c.start))
            at = max(at, c.end)
        }
        gaps.append((at, sourceDuration))
        return gaps.filter { $0.1 - $0.0 >= HandClip.shortest }.max { $0.1 - $0.0 < $1.1 - $1.0 }
    }

    /// Takes one of the hand's times away; with none left the hand holds the phone throughout.
    func removeHand(_ id: UUID) {
        checkpoint()
        hands.removeAll { $0.id == id }
        if case .hand(id) = selection { selection = nil }
    }

    /// A hand reaches in at the playhead and holds the phone for a few seconds (to the next time
    /// one is there, or the end): the timeline's Add menu. Gives the phone a hand if it has none.
    func addHandAtPlayhead() {
        guard !refuseLocked(.hand) else { return }
        let length = sourceDuration
        var from = min(max(0, edits?.sourceTime(at: preview.time) ?? preview.time), length - HandClip.shortest)
        // Not inside a time one is already there for: after it.
        if let inside = hands.first(where: { from >= $0.start && from < $0.end }) { from = inside.end }
        let to = min(length, hands.map(\.start).filter { $0 > from }.min() ?? length, from + 6)
        guard to - from >= HandClip.shortest else { NSSound.beep(); return }
        checkpoint()
        if style.hand == 0 { style.hand = Hands.Skin.medium.rawValue }
        let clip = HandClip(start: from, end: to)
        hands.append(clip)
        hands.sort { $0.start < $1.start }
        selection = .hand(clip.id)
    }

    func addHand() {
        guard let (from, to) = roomForHand() else { return }
        hands.append(HandClip(start: from, end: to))
        hands.sort { $0.start < $1.start }
    }

    /// Moves one end of a hand's time; the other end gives way to keep it long enough, and both
    /// stay inside the recording.
    func moveHand(_ id: UUID, start: Double? = nil, end: Double? = nil) {
        guard let i = hands.firstIndex(where: { $0.id == id }) else { return }
        var c = hands[i]
        let length = max(HandClip.shortest, sourceDuration)
        if let start {
            c.start = min(max(0, start), length - HandClip.shortest)
            c.end = min(length, max(c.end, c.start + HandClip.shortest))
        }
        if let end {
            c.end = min(length, max(HandClip.shortest, end))
            c.start = max(0, min(c.start, c.end - HandClip.shortest))
        }
        if c != hands[i] { hands[i] = c }
    }
}
