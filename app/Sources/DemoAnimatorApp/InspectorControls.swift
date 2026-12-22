import AnimatorKit
import AppKit
import SwiftUI

// The inspector's richer controls: values you drag or type, two sliders to a row, colour
// swatches, tile grids, a pad to place things, a ball to turn them and a dial for angles.
// They follow Matte's inspector, plus a few things it lacks (scrub and type every value, a mark
// at each slider's default, reset from the value's menu).

// MARK: - Values

extension SliderFormat {
    func text(_ value: Float) -> String {
        switch self {
        case .percent: return "\(Int((value * 100).rounded()))%"
        case .degrees: return "\(Int(value.rounded()))°"
        case .multiplier:
            let tenths = (value * 10).rounded() / 10
            return String(format: abs(value - tenths) < 0.005 ? "%.1f×" : "%.2f×", value)
        case .seconds: return String(format: "%.1f s", value)
        case .millimetres: return "\(Int(value.rounded())) mm"
        case .points: return titlePoints(value)
        case .stops:
            let rounded = (value * 20).rounded() / 20
            if abs(rounded) < 0.005 { return "0.0 EV" }
            return String(format: "%+.2f EV", rounded)
        case .bounce:
            return value < 0.2 ? "None" : value < 0.4 ? "Low" : value <= 0.6 ? "Normal" : value < 0.8 ? "High" : "Max"
        }
    }

    /// The number as it's typed: in the shown units, without them.
    func editText(_ value: Float) -> String {
        switch self {
        case .percent: return "\(Int((value * 100).rounded()))"
        case .degrees, .millimetres: return "\(Int(value.rounded()))"
        case .multiplier, .seconds, .stops: return String(format: "%.2f", value)
        case .points: return "\(Int((value * 1080).rounded()))"
        case .bounce: return ""
        }
    }

    /// What was typed, back in the value's own units; nil when it isn't a number.
    func parse(_ text: String) -> Float? {
        let cleaned = text.replacingOccurrences(of: "−", with: "-").replacingOccurrences(of: ",", with: ".")
            .filter { "0123456789.-".contains($0) }
        guard let n = Float(cleaned) else { return nil }
        switch self {
        case .percent: return n / 100
        case .points: return n / 1080
        case .bounce: return nil
        default: return n
        }
    }

    var typeable: Bool { self != .bounce }
}

extension ClosedRange where Bound == Float {
    var span: Float { upperBound - lowerBound }
    func clamp(_ v: Float) -> Float { Swift.min(upperBound, Swift.max(lowerBound, v)) }
}

/// A value shown small: drag it sideways to change it (Option for fine steps), click to type a
/// number, or reset it from its menu. As a pill beside a slider's name, or a box in a column.
struct ScrubValue: View {
    enum Look { case pill, box }

    let title: String
    @Binding var value: Float
    let range: ClosedRange<Float>
    let format: SliderFormat
    var look: Look = .pill
    var resetTo: Float?
    /// Off when a slider beside it already speaks for the value.
    var accessible = true

    @State private var editing = false
    @State private var draft = ""
    @State private var dragFrom: Float?
    @State private var hovering = false
    @State private var cursorPushed = false
    @FocusState private var focused: Bool

    var body: some View {
        let box = look == .box
        Group {
            if editing {
                TextField(title, text: $draft)
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(box ? .leading : .trailing)
                    .focused($focused)
                    .onSubmit(commit)
                    .onExitCommand { editing = false }
            } else {
                Text(format.text(value)).lineLimit(1)
            }
        }
        .font(.system(size: 11).monospacedDigit())
        .foregroundStyle(editing ? Color.primary : Color.secondary)
        .padding(.horizontal, 6)
        .frame(minWidth: box ? 0 : 34, maxWidth: box ? .infinity : nil, minHeight: box ? 22 : 18,
               alignment: box ? .leading : .trailing)
        .fixedSize(horizontal: !box, vertical: false)
        .background(RoundedRectangle(cornerRadius: box ? 6 : 5, style: .continuous)
            .fill(Color.primary.opacity(editing ? 0.14 : hovering ? 0.1 : 0.07)))
        .overlay {
            if editing {
                RoundedRectangle(cornerRadius: box ? 6 : 5, style: .continuous)
                    .strokeBorder(Color.accentColor.opacity(0.8), lineWidth: 1)
            }
        }
        .contentShape(Rectangle())
        .onHover { inside in
            hovering = inside
            setCursor(inside && !editing)
        }
        .onDisappear { setCursor(false) }
        .onTapGesture(perform: beginEditing)
        .gesture(scrub)
        .onChange(of: focused) { _, now in if !now && editing { commit() } }
        .contextMenu {
            if let resetTo {
                Button("Reset to \(format.text(resetTo))") { value = resetTo }
            }
        }
        .help(format.typeable ? "Drag to change, click to type" : "Drag to change")
        // To VoiceOver it is the slider it stands for.
        .accessibilityRepresentation {
            Slider(value: $value, in: range)
                .accessibilityLabel(title)
                .accessibilityValue(format.text(value))
        }
        .accessibilityHidden(!accessible)
    }

    private var scrub: some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { g in
                if editing { return }
                let from = dragFrom ?? value
                if dragFrom == nil { dragFrom = value }
                let fine = NSEvent.modifierFlags.contains(.option)
                let perPoint = range.span / (fine ? 2000 : 200)
                value = range.clamp(from + Float(g.translation.width) * perPoint)
            }
            .onEnded { _ in dragFrom = nil }
    }

    /// The sideways-arrows cursor while the pointer is over a value that can be dragged.
    private func setCursor(_ on: Bool) {
        guard on != cursorPushed else { return }
        if on { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
        cursorPushed = on
    }

    private func beginEditing() {
        guard format.typeable, !editing else { return }
        draft = format.editText(value)
        editing = true
        setCursor(false)
        DispatchQueue.main.async { focused = true }
    }

    private func commit() {
        if let v = format.parse(draft) { value = range.clamp(v) }
        editing = false
        focused = false
        setCursor(hovering)
    }
}

/// A small boxed number with its axis letter, for a column beside a pad or ball.
struct AxisField: View {
    let letter: String
    let name: String
    @Binding var value: Float
    let range: ClosedRange<Float>
    let format: SliderFormat
    var resetTo: Float?

    var body: some View {
        HStack(spacing: 6) {
            Text(letter)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(["X": GizmoColor.x, "Y": GizmoColor.y, "Z": GizmoColor.z][letter] ?? .primary)
                .frame(width: 11, alignment: .leading)
                .accessibilityHidden(true)
            ScrubValue(title: name, value: $value, range: range, format: format, look: .box, resetTo: resetTo)
                .frame(width: 54)
        }
    }
}

// MARK: - Sliders

/// The name and value on one line, the slider the full width under them. The value can be
/// dragged or typed; a small mark under the track shows the default, and double-clicking the
/// name goes back to it. Optional symbols at the ends say which way is which (a small and a
/// large phone for size).
struct ValueSlider: View {
    let title: String
    @Binding var value: Float
    let range: ClosedRange<Float>
    let format: SliderFormat
    let defaultValue: Float?
    let ends: (String, String)?

    init(_ title: String, value: Binding<Float>, in range: ClosedRange<Float>, format: SliderFormat,
         default defaultValue: Float? = nil, ends: (String, String)? = nil) {
        self.title = title
        _value = value
        self.range = range
        self.format = format
        self.defaultValue = defaultValue
        self.ends = ends
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(title)
                    .lineLimit(1)
                    .onTapGesture(count: 2) { if let d = defaultValue { value = d } }
                    .accessibilityHidden(true)
                Spacer(minLength: 8)
                ScrubValue(title: title, value: $value, range: range, format: format,
                           resetTo: defaultValue, accessible: false)
            }
            HStack(spacing: 6) {
                if let ends {
                    Image(systemName: ends.0).font(.system(size: 9)).foregroundStyle(.tertiary).accessibilityHidden(true)
                }
                Slider(value: $value, in: range)
                    .labelsHidden()
                    .controlSize(.small)
                    .background(alignment: .bottom) { defaultMark }
                    .accessibilityLabel(title)
                    .accessibilityValue(format.text(value))
                if let ends {
                    Image(systemName: ends.1).font(.system(size: 14)).foregroundStyle(.tertiary).accessibilityHidden(true)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var defaultMark: some View {
        if let d = defaultValue, range.contains(d), range.span > 0 {
            GeometryReader { g in
                // The knob's centre travels between these insets.
                let inset: CGFloat = 8
                let f = CGFloat((d - range.lowerBound) / range.span)
                Capsule()
                    .fill(Color.primary.opacity(0.3))
                    .frame(width: 1.5, height: 4)
                    .position(x: inset + (g.size.width - inset * 2) * f, y: g.size.height + 2)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// Two controls side by side, sharing the row (Matte's In | Out, Pan X | Pan Y).
struct InspectorPair<Content: View>: View {
    private let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        HStack(alignment: .top, spacing: 14) { content }
    }
}

// MARK: - Hover previews

/// Reports which of a group's choices the pointer rests on, for a live preview on the canvas:
/// the value on entering, nil a moment after leaving the last one (so passing from one to the
/// next doesn't flash the project's own back in between), and nil when the group goes away.
@MainActor
final class HoverReporter<Value: Hashable> {
    private var current: Value?
    private var generation = 0
    var report: ((Value?) -> Void)?

    func changed(_ value: Value, inside: Bool) {
        guard let report else { return }
        if inside {
            current = value
            generation += 1
            report(value)
        } else if current == value {
            current = nil
            generation += 1
            let mine = generation
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                guard let self, self.generation == mine, self.current == nil else { return }
                report(nil)
            }
        }
    }

    func end() {
        guard current != nil else { return }
        current = nil
        generation += 1
        report?(nil)
    }
}

// MARK: - Swatches

struct SwatchItem<Value: Hashable> {
    let value: Value
    let name: String
    let color: Color
}

/// Round colour chips; the chosen one gets a ring. An optional colour well goes at the end.
struct InspectorSwatches<Value: Hashable>: View {
    let title: String?
    @Binding var selection: Value
    let items: [SwatchItem<Value>]
    var size: CGFloat = 24
    var centred = true
    var custom: Binding<Color>?
    /// Called with the swatch under the pointer (nil when it leaves), for a live preview.
    var onHover: ((Value?) -> Void)?
    @State private var hover = HoverReporter<Value>()

    var body: some View {
        // The latest closure, so it sees what the view sees now (In or Out, say).
        let _ = (hover.report = onHover)
        VStack(alignment: .leading, spacing: 8) {
            if let title { Text(title).accessibilityHidden(true) }
            HStack(spacing: 10) {
                ForEach(items.indices, id: \.self) { i in
                    SwatchChip(color: items[i].color, name: items[i].name, size: size,
                               selected: items[i].value == selection,
                               onHover: onHover == nil ? nil : { hover.changed(items[i].value, inside: $0) }) {
                        selection = items[i].value
                    }
                }
                if let custom {
                    ColorWell(title: title ?? "Colour", color: custom, look: .chip)
                }
            }
            .frame(maxWidth: .infinity, alignment: centred ? .center : .leading)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(title ?? "Colours")
        }
        .onDisappear { hover.end() }
    }
}

/// One round colour chip.
struct SwatchChip: View {
    let color: Color
    let name: String
    var size: CGFloat = 24
    let selected: Bool
    var onHover: ((Bool) -> Void)?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(color)
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.18), lineWidth: 1))
                .frame(width: size, height: size)
                .padding(3)
                .overlay(Circle().strokeBorder(selected ? Color.accentColor : Color.primary.opacity(hovering ? 0.25 : 0),
                                               lineWidth: 2))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0; onHover?($0) }
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Tiles

private struct TileHoveredKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// True inside a tile's picture while the pointer is on the tile (a picture that moves can
    /// play then).
    var tileHovered: Bool {
        get { self[TileHoveredKey.self] }
        set { self[TileHoveredKey.self] = newValue }
    }
}

struct TileItem<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    var help: String?
    let art: AnyView

    var id: String { title }

    init<Art: View>(_ value: Value, _ title: String, help: String? = nil, @ViewBuilder art: () -> Art) {
        self.value = value
        self.title = title
        self.help = help
        self.art = AnyView(art())
    }
}

/// A grid of choices drawn as small pictures (transitions, studios, patterns, wallpapers).
struct InspectorTiles<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let items: [TileItem<Value>]
    var columns = 4
    var height: CGFloat = 58
    /// The picture fills the tile and the name sits on it (images); else the picture is small
    /// and centred with the name under it (icons).
    var fills = false
    var showsTitles = true
    /// False dims the selected border to a neutral outline (used when a mutually exclusive section
    /// elsewhere is the active one, so two "active" red outlines never compete).
    var highlightSelection = true
    /// Called with the tile under the pointer (nil when it leaves), for a live preview.
    var onHover: ((Value?) -> Void)?
    @State private var hover = HoverReporter<Value>()

    var body: some View {
        let _ = (hover.report = onHover)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 8) {
            ForEach(items) { item in
                Tile(item: item, selected: item.value == selection, highlightSelection: highlightSelection,
                     height: height, fills: fills,
                     showsTitle: showsTitles,
                     hovered: onHover == nil ? nil : { hover.changed(item.value, inside: $0) }) { selection = item.value }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
        .onDisappear { hover.end() }
    }

    private struct Tile: View {
        let item: TileItem<Value>
        let selected: Bool
        let highlightSelection: Bool
        let height: CGFloat
        let fills: Bool
        let showsTitle: Bool
        let hovered: ((Bool) -> Void)?
        let action: () -> Void
        @State private var hovering = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
            let borderColor: Color = selected
                ? (highlightSelection ? Color.accentColor : Color.primary.opacity(0.28))
                : Color.primary.opacity(0.08)
            let borderWidth: CGFloat = selected ? (highlightSelection ? 2 : 1.5) : 1
            Button(action: action) {
                ZStack(alignment: .bottom) {
                    shape.fill(Color.primary.opacity(hovering ? 0.1 : 0.06))
                    if fills {
                        // The tile sets the size; the picture fills it, whatever its own shape.
                        Color.clear
                            .overlay { item.art.environment(\.tileHovered, hovering) }
                            .clipped()
                        if showsTitle {
                            LinearGradient(stops: [
                                .init(color: .clear, location: 0.25),
                                .init(color: .black.opacity(0.45), location: 0.65),
                                .init(color: .black.opacity(0.84), location: 1.0),
                            ], startPoint: .top, endPoint: .bottom)
                        }
                    } else {
                        item.art
                            .environment(\.tileHovered, hovering)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(.bottom, showsTitle ? 12 : 0)
                            .foregroundStyle(selected ? Color.primary : Color.secondary)
                    }
                    if showsTitle {
                        Text(item.title)
                            .font(.system(size: 9.5, weight: selected ? .semibold : .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .foregroundStyle(fills ? Color.white : selected ? Color.primary : Color.secondary)
                            .shadow(color: fills ? .black.opacity(0.65) : .clear, radius: 1.5, y: 1)
                            .padding(.horizontal, 3)
                            .padding(.bottom, 5)
                    }
                }
                .frame(height: height)
                .clipShape(shape)
                .overlay(shape.strokeBorder(borderColor, lineWidth: borderWidth))
                .contentShape(shape)
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0; hovered?($0) }
            .help(item.help ?? item.title)
            .accessibilityLabel(item.title)
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        }
    }
}

/// The dashed box that takes a dropped file, or opens a panel when clicked.
struct DropZone: View {
    let text: String
    var symbol = "photo.badge.plus"
    let accepts: (URL) -> Bool
    let choose: () -> Void
    @State private var targeted = false

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 14))
                Text(text).font(.system(size: 11))
            }
            .foregroundStyle(targeted ? Color.accentColor : Color.secondary)
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(targeted ? Color.accentColor.opacity(0.08) : Color.clear))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                .foregroundStyle(targeted ? Color.accentColor : Color.primary.opacity(0.25)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            return accepts(url)
        } isTargeted: { targeted = $0 }
        .accessibilityLabel(text)
    }
}

// MARK: - Placing and turning

/// A little picture of the frame, shaped like it: drag the dot to place something. The
/// crosshair marks the centre, and the dot snaps to it.
struct XYPad: View {
    let title: String
    @Binding var x: Float
    @Binding var y: Float
    let xRange: ClosedRange<Float>
    let yRange: ClosedRange<Float>
    /// Width over height of the frame the pad stands for.
    var aspect: CGFloat = 4 / 3
    /// Where the crosshair is, in the values' units.
    var centre: (x: Float, y: Float)?

    var body: some View {
        let cx = centre?.x ?? (xRange.lowerBound + xRange.span / 2)
        let cy = centre?.y ?? (yRange.lowerBound + yRange.span / 2)
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let fx = CGFloat((x - xRange.lowerBound) / xRange.span)
            let fy = CGFloat((y - yRange.lowerBound) / yRange.span)
            let ccx = CGFloat((cx - xRange.lowerBound) / xRange.span) * w
            let ccy = CGFloat((cy - yRange.lowerBound) / yRange.span) * h
            let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
            ZStack {
                shape.fill(Color.primary.opacity(0.04))
                Path { p in
                    p.move(to: CGPoint(x: ccx, y: 0)); p.addLine(to: CGPoint(x: ccx, y: h))
                    p.move(to: CGPoint(x: 0, y: ccy)); p.addLine(to: CGPoint(x: w, y: ccy))
                }
                .stroke(Color.primary.opacity(0.16), lineWidth: 1)
                shape.strokeBorder(Color.primary.opacity(0.18), lineWidth: 1)
                Circle()
                    .fill(Color.accentColor)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.85), lineWidth: 1.5))
                    .frame(width: 14, height: 14)
                    .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                    .position(x: min(max(fx * w, 7), w - 7), y: min(max(fy * h, 7), h - 7))
            }
            .contentShape(shape)
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                var px = min(max(v.location.x, 0), w)
                var py = min(max(v.location.y, 0), h)
                if abs(px - ccx) < 5 { px = ccx }
                if abs(py - ccy) < 5 { py = ccy }
                x = xRange.clamp(xRange.lowerBound + Float(px / w) * xRange.span)
                y = yRange.clamp(yRange.lowerBound + Float(py / h) * yRange.span)
            })
            .onHover { inside in if inside { NSCursor.crosshair.push() } else { NSCursor.pop() } }
        }
        .aspectRatio(aspect, contentMode: .fit)
        .frame(maxWidth: 150, maxHeight: 112)
        .help("Drag to place · the dot snaps to the centre")
        .accessibilityElement()
        .accessibilityLabel(title)
        .accessibilityValue("\(Int(((x - xRange.lowerBound) / xRange.span * 100).rounded()))% across, \(Int(((y - yRange.lowerBound) / yRange.span * 100).rounded()))% down")
    }
}

/// A ball to turn something in 3D: drag sideways to turn it, up and down to tilt it. The red
/// lines are the ball's own equator and meridian, so the angle reads at a glance.
struct RotationBall: View {
    let title: String
    /// Turn about the vertical axis, in degrees.
    @Binding var yaw: Float
    /// Tilt about the horizontal axis, in degrees.
    @Binding var pitch: Float
    let yawRange: ClosedRange<Float>
    let pitchRange: ClosedRange<Float>
    @State private var from: (yaw: Float, pitch: Float)?

    var body: some View {
        GeometryReader { g in
            let r = min(g.size.width, g.size.height) / 2 - 1
            let c = CGPoint(x: g.size.width / 2, y: g.size.height / 2)
            let ya = Double(yaw) * .pi / 180, pa = Double(pitch) * .pi / 180
            let front = project(lon: 0, lat: 0, ya, pa)
            ZStack {
                Circle().fill(Color.primary.opacity(0.04))
                Circle().strokeBorder(Color.primary.opacity(0.18), lineWidth: 1)
                Circle().stroke(Color.primary.opacity(0.08), lineWidth: 1).frame(width: r * 1.1, height: r * 1.1)
                arc(points: stride(from: -90.0, through: 90.0, by: 4).map { project(lon: 0, lat: $0 * .pi / 180, ya, pa) },
                    c: c, r: r)
                arc(points: stride(from: -180.0, through: 180.0, by: 4).map { project(lon: $0 * .pi / 180, lat: 0, ya, pa) },
                    c: c, r: r)
                Circle()
                    .fill(Color.accentColor)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.85), lineWidth: 1.5))
                    .frame(width: 12, height: 12)
                    .position(x: c.x + r * front.x, y: c.y - r * front.y)
                    .opacity(front.z >= 0 ? 1 : 0.35)
            }
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    let start = from ?? (yaw, pitch)
                    if from == nil { from = start }
                    let fine: Float = NSEvent.modifierFlags.contains(.option) ? 0.1 : 1
                    yaw = yawRange.clamp(start.yaw + Float(v.translation.width / (2 * r)) * yawRange.span * fine)
                    pitch = pitchRange.clamp(start.pitch - Float(v.translation.height / (2 * r)) * pitchRange.span * fine)
                }
                .onEnded { _ in from = nil })
            .onHover { inside in if inside { NSCursor.openHand.push() } else { NSCursor.pop() } }
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 112, maxHeight: 112)
        .help("Drag to turn and tilt · Option for fine steps")
        .accessibilityElement()
        .accessibilityLabel(title)
        .accessibilityValue("Turned \(Int(yaw.rounded())) degrees, tilted \(Int(pitch.rounded())) degrees")
    }

    /// A point of the ball (longitude, latitude), turned and tilted, seen from the front.
    private func project(lon: Double, lat: Double, _ ya: Double, _ pa: Double) -> (x: CGFloat, y: CGFloat, z: Double) {
        let x0 = sin(lon) * cos(lat), y0 = sin(lat), z0 = cos(lon) * cos(lat)
        let x1 = x0 * cos(ya) + z0 * sin(ya), z1 = -x0 * sin(ya) + z0 * cos(ya)
        let y2 = y0 * cos(pa) + z1 * sin(pa), z2 = -y0 * sin(pa) + z1 * cos(pa)
        return (CGFloat(x1), CGFloat(y2), z2)
    }

    /// The front half of a line on the ball.
    private func arc(points: [(x: CGFloat, y: CGFloat, z: Double)], c: CGPoint, r: CGFloat) -> some View {
        Path { p in
            var drawing = false
            for pt in points {
                let at = CGPoint(x: c.x + r * pt.x, y: c.y - r * pt.y)
                if pt.z >= -0.001 {
                    if drawing { p.addLine(to: at) } else { p.move(to: at); drawing = true }
                } else {
                    drawing = false
                }
            }
        }
        .stroke(Color.accentColor.opacity(0.85), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
    }
}

/// A round dial for an angle: drag around it. It snaps to the straight angles.
struct AngleDial: View {
    let title: String
    @Binding var degrees: Float
    let range: ClosedRange<Float>
    var size: CGFloat = 64

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { g in
                let r = min(g.size.width, g.size.height) / 2
                let c = CGPoint(x: g.size.width / 2, y: g.size.height / 2)
                let a = (Double(degrees) - 90) * .pi / 180
                ZStack {
                    Circle().fill(Color.primary.opacity(0.06))
                    Circle().strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
                    Path { p in
                        p.move(to: c)
                        p.addLine(to: CGPoint(x: c.x + (r - 9) * cos(a), y: c.y + (r - 9) * sin(a)))
                    }
                    .stroke(Color.accentColor.opacity(0.35), lineWidth: 1.5)
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 8, height: 8)
                        .position(x: c.x + (r - 9) * cos(a), y: c.y + (r - 9) * sin(a))
                    Text("\(Int(degrees.rounded()))°")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 3)
                        .background(Capsule().fill(.background.opacity(0.6)))
                }
                .contentShape(Circle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                    var d = Float(atan2(v.location.y - c.y, v.location.x - c.x) * 180 / .pi) + 90
                    if d > 180 { d -= 360 }
                    for snap in stride(from: Float(-180), through: 180, by: 45) where abs(d - snap) < 4 { d = snap }
                    degrees = range.clamp(d)
                })
            }
            .frame(width: size, height: size)
            .contextMenu { Button("Reset to 0°") { degrees = range.clamp(0) } }
            Text(title).font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .help("Drag around to turn · it snaps to the straight angles")
        .accessibilityRepresentation {
            Slider(value: $degrees, in: range, step: 5)
                .accessibilityLabel(title)
                .accessibilityValue("\(Int(degrees.rounded())) degrees")
        }
    }
}

/// A round arrow that puts a group of values back.
struct ResetButton: View {
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.counterclockwise")
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 24, height: 24)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.07)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help(help)
        .accessibilityLabel(help)
    }
}

/// X and Y (and Z) boxes, the pad, and a reset: Matte's Position row.
struct PositionControl: View {
    let title: String
    let x: Binding<Float>
    let y: Binding<Float>
    var z: Binding<Float>?
    let xRange: ClosedRange<Float>
    let yRange: ClosedRange<Float>
    var zRange: ClosedRange<Float> = -1...1
    var format: SliderFormat = .percent
    var aspect: CGFloat = 4 / 3
    var centre: (x: Float, y: Float)?
    var defaults: (x: Float, y: Float, z: Float)?
    let reset: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).accessibilityHidden(true)
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    AxisField(letter: "X", name: "\(title) across", value: x, range: xRange, format: format, resetTo: defaults?.x)
                    AxisField(letter: "Y", name: "\(title) down", value: y, range: yRange, format: format, resetTo: defaults?.y)
                    if let z {
                        AxisField(letter: "Z", name: "\(title) depth", value: z, range: zRange, format: format, resetTo: defaults?.z)
                    }
                }
                XYPad(title: title, x: x, y: y, xRange: xRange, yRange: yRange, aspect: aspect, centre: centre)
                    .frame(maxWidth: .infinity)
                ResetButton(help: "Reset \(title.lowercased())", action: reset)
            }
        }
    }
}

/// X, Y and Z angles beside the ball, and a reset: Matte's Rotation row.
struct RotationControl: View {
    let title: String
    /// Tilt (about X), turn (about Y), roll (about Z), in degrees.
    let pitch: Binding<Float>
    let yaw: Binding<Float>
    let roll: Binding<Float>
    let pitchRange: ClosedRange<Float>
    let yawRange: ClosedRange<Float>
    let rollRange: ClosedRange<Float>
    let reset: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).accessibilityHidden(true)
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    AxisField(letter: "X", name: "Tilt", value: pitch, range: pitchRange, format: .degrees, resetTo: 0)
                    AxisField(letter: "Y", name: "Turn", value: yaw, range: yawRange, format: .degrees, resetTo: 0)
                    AxisField(letter: "Z", name: "Roll", value: roll, range: rollRange, format: .degrees, resetTo: 0)
                }
                RotationBall(title: title, yaw: yaw, pitch: pitch, yawRange: yawRange, pitchRange: pitchRange)
                    .frame(maxWidth: .infinity)
                ResetButton(help: "Reset \(title.lowercased())", action: reset)
            }
        }
    }
}

// MARK: - Colour wells

/// Ties the shared colour panel to whichever well opened it last.
@MainActor
final class ColorPanelLink: NSObject {
    static let shared = ColorPanelLink()
    private var onChange: ((Color) -> Void)?
    private(set) var owner: UUID?

    func open(_ color: Color, owner: UUID, onChange: @escaping (Color) -> Void) {
        self.owner = nil
        let panel = NSColorPanel.shared
        panel.showsAlpha = false
        panel.isContinuous = true
        panel.setTarget(nil)
        panel.color = NSColor(color)
        self.onChange = onChange
        self.owner = owner
        panel.setTarget(self)
        panel.setAction(#selector(changed(_:)))
        panel.makeKeyAndOrderFront(nil)
    }

    @objc private func changed(_ panel: NSColorPanel) {
        onChange?(Color(nsColor: panel.color))
    }

    /// Lets go of the well (its project's window is no longer in front), closing the panel.
    func detach() {
        guard onChange != nil else { return }
        onChange = nil
        owner = nil
        if NSColorPanel.sharedColorPanelExists {
            NSColorPanel.shared.setTarget(nil)
            NSColorPanel.shared.orderOut(nil)
        }
    }
}

/// A colour you can change: a round chip ringed with a spectrum (beside swatches) or a small
/// rounded square (at the end of a row). Opens the colour panel.
struct ColorWell: View {
    enum Look { case chip, square }
    let title: String
    @Binding var color: Color
    var look: Look = .square
    /// What VoiceOver calls it, when the title alone is ambiguous ("Colour" under Shadow).
    var spoken: String?
    @State private var id = UUID()
    @State private var hovering = false

    var body: some View {
        Button {
            ColorPanelLink.shared.open(color, owner: id) { color = $0 }
        } label: {
            switch look {
            case .chip:
                Circle()
                    .fill(color)
                    .frame(width: 16, height: 16)
                    .padding(4)
                    .background(Circle().strokeBorder(
                        AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], center: .center),
                        lineWidth: 3))
                    .frame(width: 30, height: 30)
                    .opacity(hovering ? 0.85 : 1)
            case .square:
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(color)
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.primary.opacity(hovering ? 0.35 : 0.2), lineWidth: 1))
                    .frame(width: 34, height: 22)
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("\(title): any colour")
        .accessibilityLabel(spoken ?? title)
        .accessibilityHint("Opens the colour panel")
    }
}

// MARK: - Fonts

/// The font menu, each family drawn in its own face; the families the app suggests first,
/// then every installed one in a submenu.
struct FontPicker: NSViewRepresentable {
    @Binding var family: String

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.controlSize = .regular
        button.setContentHuggingPriority(.defaultLow, for: .horizontal)
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        button.setAccessibilityLabel("Font")
        context.coordinator.rebuild(button)
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.parent = self
        context.coordinator.rebuild(button)
    }

    @MainActor
    final class Coordinator: NSObject {
        var parent: FontPicker
        private var builtFor: String?
        private static var allFamilies: NSMenu?

        init(_ parent: FontPicker) { self.parent = parent }

        static func item(_ name: String, target: AnyObject, action: Selector) -> NSMenuItem {
            let item = NSMenuItem(title: name, action: action, keyEquivalent: "")
            item.target = target
            item.representedObject = name
            item.attributedTitle = NSAttributedString(string: name, attributes: [
                .font: TitleRenderer.font(name, size: 13, weight: .regular),
            ])
            return item
        }

        func rebuild(_ button: NSPopUpButton) {
            guard builtFor != parent.family else { return }
            builtFor = parent.family
            let menu = NSMenu()
            var names = TitleRenderer.fontChoices
            if !names.contains(parent.family) { names.insert(parent.family, at: 0) }
            for name in names {
                menu.addItem(Self.item(name, target: self, action: #selector(picked(_:))))
            }
            menu.addItem(.separator())
            let all = NSMenuItem(title: "All Fonts", action: nil, keyEquivalent: "")
            let sub = NSMenu()
            for name in NSFontManager.shared.availableFontFamilies.filter({ !$0.hasPrefix(".") }) {
                sub.addItem(Self.item(name, target: self, action: #selector(picked(_:))))
            }
            all.submenu = sub
            menu.addItem(all)
            button.menu = menu
            button.selectItem(at: names.firstIndex(of: parent.family) ?? 0)
        }

        @objc func picked(_ item: NSMenuItem) {
            guard let name = item.representedObject as? String else { return }
            parent.family = name
        }
    }
}
