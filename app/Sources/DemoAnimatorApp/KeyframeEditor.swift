import AnimatorKit
import SwiftUI

/// How one keyframed value reads in the inspector and the graph: its name, the range and units it
/// is shown in, and a colour. A device move reads the same fields as the device's own pose.
struct ChannelSpec: Identifiable {
    let channel: CameraChannel
    let title: String
    let range: ClosedRange<Float>
    let format: SliderFormat
    let help: String
    /// Depth is stored as a lens; it's shown as a distance.
    var isDepth = false

    var id: Int { channel.rawValue }

    func shown(_ stored: Float) -> Float { isDepth ? log(max(stored, 1) / 50) : stored }
    func stored(_ shown: Float) -> Float { isDepth ? 50 * exp(shown) : shown }
    var rest: Float { shown(channel.rest) }

    /// Zoom and lens travel evenly in log space, so that's how the graph plots them.
    func plotted(_ stored: Float) -> Float {
        switch channel {
        case .zoom: return log(max(stored, 0.05))
        case .lens: return log(max(stored, 1) / 50)
        default: return stored
        }
    }
    func unplotted(_ plotted: Float) -> Float {
        switch channel {
        case .zoom: return exp(plotted)
        case .lens: return 50 * exp(plotted)
        default: return plotted
        }
    }
    var storedRange: ClosedRange<Float> { stored(range.lowerBound)...stored(range.upperBound) }

    var color: Color {
        switch channel {
        case .yaw: return Color(red: 1.0, green: 0.62, blue: 0.20)
        case .pitch: return Color(red: 0.75, green: 0.48, blue: 1.0)
        case .roll: return Color(red: 0.25, green: 0.82, blue: 0.78)
        case .zoom: return Color(red: 1.0, green: 0.84, blue: 0.25)
        case .panX: return GizmoColor.x
        case .panY: return GizmoColor.y
        case .lens: return Color(red: 0.36, green: 0.62, blue: 1.0)
        case .blur: return Color(red: 0.62, green: 0.68, blue: 0.78)
        case .focus: return Color(red: 1.0, green: 0.50, blue: 0.72)
        }
    }

    static func rows(device: Bool) -> [(title: String, specs: [ChannelSpec])] {
        if device {
            return [
                ("Rotation", [
                    ChannelSpec(channel: .yaw, title: "Turn", range: -180...180, format: .degrees, help: "Turns the device; positive faces the screen to the right"),
                    ChannelSpec(channel: .pitch, title: "Tilt", range: -90...90, format: .degrees, help: "Tips the device back (positive) or forward"),
                    ChannelSpec(channel: .roll, title: "Roll", range: -180...180, format: .degrees, help: "Rolls the device clockwise (positive)"),
                ]),
                ("Position", [
                    ChannelSpec(channel: .panX, title: "Across", range: -1.5...1.5, format: .percent, help: "In device heights; positive moves right"),
                    ChannelSpec(channel: .panY, title: "Down", range: -1...1, format: .percent, help: "In device heights; positive moves down"),
                    ChannelSpec(channel: .lens, title: "Depth", range: -2...1, format: .percent, help: "Toward the camera (positive) or away, in device heights", isDepth: true),
                ]),
                ("Size", [
                    ChannelSpec(channel: .zoom, title: "Scale", range: 0.3...2.5, format: .multiplier, help: "The device's size"),
                ]),
            ]
        }
        return [
            ("Rotation", [
                ChannelSpec(channel: .yaw, title: "Turn", range: -60...60, format: .degrees, help: "The camera goes round the device"),
                ChannelSpec(channel: .pitch, title: "Tilt", range: -45...45, format: .degrees, help: "The camera rises (positive) or drops"),
                ChannelSpec(channel: .roll, title: "Roll", range: -30...30, format: .degrees, help: "Rolls the picture"),
            ]),
            ("Framing", [
                ChannelSpec(channel: .zoom, title: "Zoom", range: 0.5...4, format: .multiplier, help: "2× is twice as close"),
                ChannelSpec(channel: .panX, title: "Across", range: -0.5...0.5, format: .percent, help: "Where the camera looks, in device heights; positive looks right"),
                ChannelSpec(channel: .panY, title: "Down", range: -0.5...0.5, format: .percent, help: "Where the camera looks, in device heights; positive looks down"),
            ]),
            ("Lens", [
                ChannelSpec(channel: .lens, title: "Lens", range: 18...200, format: .millimetres, help: "Focal length. Longer lenses look flatter, shorter ones more dramatic; the device stays the same size"),
                ChannelSpec(channel: .blur, title: "Blur", range: 0...1, format: .percent, help: "Adds lens blur here, on top of the style's: soften the background for a close-up"),
                ChannelSpec(channel: .focus, title: "Focus", range: -1...1, format: .multiplier, help: "Pulls focus nearer (negative) or further from where the camera looks"),
            ]),
        ]
    }

    static func all(device: Bool) -> [ChannelSpec] { rows(device: device).flatMap(\.specs) }
}

/// Inspector for a custom move. It follows the playhead rather than listing keyframes: every
/// value shows what the move gives it right now, with a diamond that says whether it's keyed
/// here. Changing a value keys just that value, so each one can keep its own timing; the graph
/// shows all of them over the whole move, and its dots drag.
struct KeyframeEditor: View {
    @Environment(AppModel.self) private var model
    @Binding var shot: CameraShot
    @State private var hidden: Set<CameraChannel> = []
    @State private var showingBigGraph = false

    /// Where the playhead is through the move, kept inside it.
    private var local: Double {
        min(1, max(0, (model.preview.time - model.preview.trimStart - shot.start) / max(shot.duration, 0.01)))
    }
    /// One frame either side of a keyframe counts as on it.
    private var snap: Double { (1.0 / 30) / max(shot.duration, 0.01) }
    private var sortedKeys: [CameraKeyframe] { shot.keys.sorted { $0.at < $1.at } }
    private var keyHere: CameraKeyframe? { shot.keyIndex(at: local, snap: snap).map { shot.keys[$0] } }
    /// The keyframe whose easing shapes the stretch the playhead is in.
    private var easingIndex: Int? {
        let before = shot.keys.indices.filter { shot.keys[$0].at <= local + snap }
        return before.max { shot.keys[$0].at < shot.keys[$1].at } ?? shot.keys.indices.min { shot.keys[$0].at < shot.keys[$1].at }
    }

    var body: some View {
        let specs = ChannelSpec.all(device: shot.isDevice)
        let pose = shot.framing(at: local)
        navigator
        KeyframeGraph(shot: $shot, specs: specs, hidden: $hidden)
            .frame(height: 124)
            .overlay(alignment: .topTrailing) {
              HStack(spacing: 0) {
                Button { model.showKeyLanes.toggle() } label: {
                    Image(systemName: "list.bullet.indent")
                        .font(.system(size: 9, weight: .semibold))
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(model.showKeyLanes ? Color.accentColor : Color.secondary)
                .help(model.showKeyLanes ? "Hide this move's lanes on the timeline" : "Show a lane for rotation, framing and lens on the timeline")
                .accessibilityLabel("Lanes on the timeline")
                .accessibilityValue(model.showKeyLanes ? "Shown" : "Hidden")
                Button { showingBigGraph = true } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 9, weight: .semibold))
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Open a larger graph")
                .accessibilityLabel("Open a larger graph")
                .popover(isPresented: $showingBigGraph, arrowEdge: .leading) {
                    VStack(alignment: .leading, spacing: 10) {
                        KeyframeGraph(shot: $shot, specs: specs, hidden: $hidden, ruler: true)
                            .frame(width: 720, height: 360)
                        ChannelChips(shot: shot, specs: specs, hidden: $hidden)
                        Text("Drag a dot up or down to change a value, sideways to move its keyframe · double-click a curve to key it there · click a curve for handles that shape its speed · drag elsewhere to scrub")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    .padding(14)
                }
              }
            }
        ChannelChips(shot: shot, specs: specs, hidden: $hidden)
        ForEach(ChannelSpec.rows(device: shot.isDevice), id: \.title) { row in
            VStack(alignment: .leading, spacing: 6) {
                Text(row.title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                HStack(alignment: .top, spacing: 8) {
                    ForEach(row.specs) { spec in
                        KeyedField(spec: spec, value: value(spec, pose),
                                   keyed: shot.isKeyed(spec.channel, at: local, snap: snap),
                                   animated: shot.isAnimated(spec.channel),
                                   toggle: { toggleKey(spec) })
                    }
                    // Short rows keep the column width of full ones.
                    ForEach(0..<(3 - row.specs.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                }
            }
        }
        if let i = easingIndex {
            if sortedKeys.last?.id == shot.keys[i].id {
                Text(shot.isDevice
                     ? (shot.hold ? "After the last keyframe the device stays in its pose until the next custom move."
                                  : "After the last keyframe the device eases back to its resting pose.")
                     : (shot.hold ? "After the last keyframe the camera stays on its framing until the next custom move."
                                  : "After the last keyframe the camera eases back to its resting view."))
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                InspectorPicker("Easing to next", selection: easing(i)) {
                    ForEach(CameraEasing.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .help("How the values set at the keyframe before the playhead travel on to their next ones")
                if shot.keys[i].easing.bezier != nil || shot.keys[i].easing == .custom {
                    CurveEditor(curve: curve(i))
                        .frame(height: 110)
                        .padding(.vertical, 4)
                }
            }
        }
        Toggle("Hold Framing After the Move", isOn: $shot.hold)
            .help("Keep the last keyframe's framing until the next custom move, instead of easing back")
        HStack(alignment: .bottom, spacing: 8) {
            ValueSlider("In", value: Binding(get: { Float(shot.blend) }, set: { shot.blend = Double($0) }),
                        in: 0...2, format: .seconds)
                .help("How long the \(shot.isDevice ? "device" : "camera") takes to move from rest into the first keyframe. 0 cuts straight to it")
            Button {
                shot.blendOut = shot.blendOut == nil ? shot.blend : nil
            } label: {
                Image(systemName: "link")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(shot.blendOut == nil ? Color.accentColor : Color.secondary.opacity(0.6))
                    .frame(width: 22, height: 22)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.07)))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(shot.blendOut == nil ? "In and Out take the same time. Click to set them apart" : "In and Out are set apart. Click to link them")
            .accessibilityLabel("Link In and Out")
            .accessibilityValue(shot.blendOut == nil ? "Linked" : "Apart")
            ValueSlider("Out", value: Binding(get: { Float(shot.blendOut ?? shot.blend) }, set: {
                            if shot.blendOut == nil { shot.blend = Double($0) } else { shot.blendOut = Double($0) }
                        }), in: 0...2, format: .seconds)
                .disabled(shot.hold)
                .opacity(shot.hold ? 0.45 : 1)
                .help(shot.hold ? "A held framing has no way out: the next custom move blends from it"
                      : "How long it takes to ease back to rest after the last keyframe. 0 cuts straight back")
        }
    }

    /// Steps between keyframes, says where the playhead is among them, and keys or clears the
    /// whole pose here.
    private var navigator: some View {
        let keys = sortedKeys
        let here = keyHere
        let around = shot.neighbours(of: local, snap: snap)
        return HStack(spacing: 6) {
            stepButton("chevron.left", "Previous keyframe", to: around.before)
            VStack(spacing: 1) {
                Text(here.flatMap { k in keys.firstIndex { $0.id == k.id } }.map { "Keyframe \($0 + 1) of \(keys.count)" }
                     ?? "\(keys.count) keyframes")
                    .font(.system(size: 12, weight: .medium))
                Text(formatTime(model.preview.introLead + shot.start + local * shot.duration) + (here == nil ? " · between" : here!.isWhole ? "" : " · some values"))
                    .font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            stepButton("chevron.right", "Next keyframe", to: around.after)
            Button { keyAll() } label: {
                Label("Key All", systemImage: here?.isWhole == true ? "diamond.fill" : "diamond")
            }
            .buttonStyle(InspectorPillButtonStyle())
            .disabled(here?.isWhole == true)

            .help("Keys every value here, as the pose the move has at the playhead")
            Button { deleteHere() } label: {
                Image(systemName: "trash").frame(width: 22, height: 22).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .disabled(here == nil || shot.keys.count <= 2)
            .help(here == nil ? "The playhead isn't on a keyframe"
                  : shot.keys.count <= 2 ? "A custom move needs at least two keyframes" : "Delete the keyframe at the playhead")
            .accessibilityLabel("Delete keyframe at playhead")
        }
    }

    private func stepButton(_ symbol: String, _ label: String, to at: Double?) -> some View {
        Button { if let at { seek(at) } } label: {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.07)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(at == nil)
        .help(label)
        .accessibilityLabel(label)
    }

    /// One value at the playhead; setting it keys it here.
    private func value(_ spec: ChannelSpec, _ pose: CameraKeyframe) -> Binding<Float> {
        Binding(get: { spec.shown(pose[keyPath: spec.channel.keyPath]) }, set: { v in
            let at = local
            let i = shot.set(spec.channel, to: spec.stored(v), at: at, snap: snap)
            landed(on: i, at: at)
        })
    }

    private func toggleKey(_ spec: ChannelSpec) {
        let at = local
        if shot.isKeyed(spec.channel, at: at, snap: snap) {
            if !shot.unkey(spec.channel, at: at, snap: snap) { NSSound.beep() }
        } else {
            let i = shot.set(spec.channel, to: shot.framing(at: at)[keyPath: spec.channel.keyPath], at: at, snap: snap)
            landed(on: i, at: at)
        }
    }

    private func keyAll() {
        let at = local
        landed(on: shot.keyAll(at: at, snap: snap), at: at)
    }

    private func deleteHere() {
        guard let k = keyHere, shot.keys.count > 2 else { return }
        shot.removeKey(k.id)
        if model.selectedKeyframe == k.id { model.selectedKeyframe = nil }
    }

    /// After an edit made a keyframe (or changed one): it's the selected one, and a playhead that
    /// was outside the move comes to it.
    private func landed(on i: Int, at: Double) {
        guard shot.keys.indices.contains(i) else { return }
        model.selectedKeyframe = shot.keys[i].id
        let t = model.preview.trimStart + shot.start + at * shot.duration
        if abs(model.preview.time - t) > 1e-3 { model.preview.pause(); model.preview.seek(to: t) }
    }

    private func seek(_ at: Double) {
        model.preview.pause()
        model.preview.seek(to: model.preview.trimStart + shot.start + at * shot.duration)
        model.selectedKeyframe = shot.keyIndex(at: at, snap: snap).map { shot.keys[$0].id }
    }

    private func easing(_ i: Int) -> Binding<CameraEasing> {
        Binding(get: { shot.keys[i].easing }, set: { e in
            shot.keys[i].easing = e
            if let b = e.bezier { shot.keys[i].curve = b }
            shot.settle()
        })
    }

    /// Dragging a handle makes the curve custom.
    private func curve(_ i: Int) -> Binding<[Float]> {
        Binding(get: { shot.keys[i].easing.bezier ?? shot.keys[i].curve }, set: { c in
            shot.keys[i].curve = c
            shot.keys[i].easing = .custom
            shot.settle()
        })
    }
}

/// A value at the playhead in a small box (drag or type), with its keyframe diamond: filled when
/// the value is keyed here, outlined when it isn't. The diamond adds or removes that key.
private struct KeyedField: View {
    let spec: ChannelSpec
    @Binding var value: Float
    let keyed: Bool
    let animated: Bool
    let toggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Circle().fill(spec.color).frame(width: 5, height: 5).opacity(animated ? 1 : 0.35).accessibilityHidden(true)
                Text(spec.title).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            ScrubValue(title: spec.title, value: $value, range: spec.range, format: spec.format, look: .box, resetTo: spec.rest)
                .overlay {
                    if keyed {
                        RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.accentColor.opacity(0.7), lineWidth: 1)
                    }
                }
                .overlay(alignment: .trailing) {
                    Button(action: toggle) {
                        Image(systemName: keyed ? "diamond.fill" : "diamond")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(keyed ? Color.accentColor : animated ? Color.primary.opacity(0.55) : Color.primary.opacity(0.3))
                            .frame(width: 18, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(keyed ? "Remove the \(spec.title) keyframe here" : "Key \(spec.title) here")
                    .accessibilityLabel(keyed ? "Remove \(spec.title) keyframe" : "Add \(spec.title) keyframe")
                }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(spec.help)
    }
}

/// The values the graph can show: a coloured chip each. Ones that change over the move can be
/// hidden; ones that stay put are listed dimmed (they'd be flat lines).
private struct ChannelChips: View {
    let shot: CameraShot
    let specs: [ChannelSpec]
    @Binding var hidden: Set<CameraChannel>

    var body: some View {
        FlowRow(spacing: 5) {
            ForEach(specs) { spec in
                let animated = shot.isAnimated(spec.channel)
                let on = animated && !hidden.contains(spec.channel)
                Button {
                    if hidden.contains(spec.channel) { hidden.remove(spec.channel) } else { hidden.insert(spec.channel) }
                } label: {
                    HStack(spacing: 4) {
                        Circle().fill(spec.color).frame(width: 6, height: 6).opacity(on ? 1 : 0.3)
                        Text(spec.title).font(.system(size: 10, weight: .medium))
                    }
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Capsule().fill(Color.primary.opacity(on ? 0.1 : 0.04)))
                    .foregroundStyle(on ? Color.primary : Color.secondary.opacity(animated ? 1 : 0.6))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!animated)
                .help(!animated ? "\(spec.title) doesn't change in this move" : on ? "Hide \(spec.title) in the graph" : "Show \(spec.title) in the graph")
                .accessibilityLabel("\(spec.title) curve")
                .accessibilityValue(!animated ? "Not animated" : on ? "Shown" : "Hidden")
            }
        }
    }
}

/// Lays chips out in rows, wrapping to the width.
private struct FlowRow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: rows.last.map { $0.y + $0.height } ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(subviews, width: bounds.width) {
            for (i, x) in row.items {
                subviews[i].place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + row.y), proposal: .unspecified)
            }
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [(items: [(Int, CGFloat)], y: CGFloat, width: CGFloat, height: CGFloat)] {
        var rows: [(items: [(Int, CGFloat)], y: CGFloat, width: CGFloat, height: CGFloat)] = []
        var x: CGFloat = 0, y: CGFloat = 0, height: CGFloat = 0
        var items: [(Int, CGFloat)] = []
        for i in subviews.indices {
            let size = subviews[i].sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                rows.append((items, y, x - spacing, height))
                y += height + spacing; x = 0; height = 0; items = []
            }
            items.append((i, x))
            x += size.width + spacing
            height = max(height, size.height)
        }
        if !items.isEmpty { rows.append((items, y, x - spacing, height)) }
        return rows
    }
}

// MARK: - Graph

/// Every animated value's curve over the whole move, sampled from the move itself so it shows
/// exactly what plays, each scaled to its own range.
struct KeyframeCurves: Equatable {
    static let steps = 96
    /// Per spec: the plotted value at each step, and the range it's drawn in.
    var values: [[Float]] = []
    var ranges: [ClosedRange<Float>] = []

    init(shot: CameraShot, specs: [ChannelSpec]) {
        let poses = (0...Self.steps).map { shot.framing(at: Double($0) / Double(Self.steps)) }
        for spec in specs {
            let v = poses.map { spec.plotted($0[keyPath: spec.channel.keyPath]) }
            let keyed = shot.keys.filter { $0.sets(spec.channel) }.map { spec.plotted($0[keyPath: spec.channel.keyPath]) }
            let lo = min(v.min() ?? 0, keyed.min() ?? .infinity), hi = max(v.max() ?? 0, keyed.max() ?? -.infinity)
            // A value that barely moves isn't blown up to the full height.
            let full = spec.plotted(spec.storedRange.upperBound) - spec.plotted(spec.storedRange.lowerBound)
            let pad = max(0, full * 0.08 - (hi - lo)) / 2
            values.append(v)
            ranges.append((lo - pad)...(hi + pad))
        }
    }

    /// 0 at the bottom of the plot, 1 at the top.
    func height(_ s: Int, _ plotted: Float) -> CGFloat {
        let r = ranges[s]
        return CGFloat((plotted - r.lowerBound) / max(r.upperBound - r.lowerBound, 1e-6))
    }
}

/// The graph of a custom move. Drag a dot up or down to change that value at its keyframe, or
/// sideways to move the keyframe in time; double-click a curve to key that value there; click
/// or drag anywhere else to move the playhead.
struct KeyframeGraph: View {
    @Environment(AppModel.self) private var model
    @Binding var shot: CameraShot
    let specs: [ChannelSpec]
    @Binding var hidden: Set<CameraChannel>
    var ruler = false

    private enum Drag {
        case scrub
        /// A dot: the keyframe, which spec, where it started, and which way the drag goes.
        case key(id: UUID, spec: Int, at: Double, plotted: Float, curves: KeyframeCurves, axis: Axis?)
        /// One of the two handles of the selected stretch of curve.
        case handle(Int, curves: KeyframeCurves)
    }
    @State private var drag: Drag?
    /// The stretch of curve whose speed handles show: from this keyframe on, along this value.
    @State private var stretch: (key: UUID, channel: CameraChannel)?

    private static let inset = CGSize(width: 8, height: 10)

    private var shown: [Int] { specs.indices.filter { !hidden.contains(specs[$0].channel) && shot.isAnimated(specs[$0].channel) } }

    var body: some View {
        GeometryReader { geo in
            let plot = CGRect(origin: .zero, size: geo.size).insetBy(dx: Self.inset.width, dy: Self.inset.height)
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.05))
                CurvesLayer(shot: shot, specs: specs, shown: shown, plot: plot, ruler: ruler)
                    .equatable()
                PlayheadLayer(shot: shot, plot: plot)
                if stretch != nil, let h = handles(plot, KeyframeCurves(shot: shot, specs: specs)) {
                    Path { p in p.move(to: h.from); p.addLine(to: h.one); p.move(to: h.to); p.addLine(to: h.two) }
                        .stroke(Color.white.opacity(0.7), lineWidth: 1)
                        .allowsHitTesting(false)
                    ForEach(0..<2, id: \.self) { n in
                        Circle().fill(Color.white)
                            .overlay { Circle().strokeBorder(h.color, lineWidth: 2) }
                            .frame(width: 10, height: 10)
                            .opacity(h.live ? 1 : 0.6)
                            .position(n == 0 ? h.one : h.two)
                            .allowsHitTesting(false)
                    }
                }
                if shown.isEmpty {
                    Text("Nothing changes yet. Move the playhead and change a value.")
                        .font(.system(size: 11)).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(12)
                }
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture(count: 2).onEnded { key(at: $0.location, plot) })
            .simultaneousGesture(DragGesture(minimumDistance: 0)
                .onChanged { dragged($0, plot) }
                .onEnded { _ in
                    switch drag {
                    case .key, .handle: shot.settle()
                    default: break
                    }
                    drag = nil
                    model.canvasDragging = false
                })
        }
        .accessibilityElement()
        .accessibilityLabel("Keyframe graph")
        .accessibilityValue("\(shot.keys.count) keyframes, \(shown.count) values changing")
    }

    private func local(_ x: CGFloat, _ plot: CGRect) -> Double { min(1, max(0, Double((x - plot.minX) / max(plot.width, 1)))) }
    private func point(_ at: Double, _ h: CGFloat, _ plot: CGRect) -> CGPoint {
        CGPoint(x: plot.minX + CGFloat(at) * plot.width, y: plot.maxY - h * plot.height)
    }

    /// The dot under `p`: a keyframe and one of the values it sets.
    private func dot(at p: CGPoint, _ plot: CGRect, _ curves: KeyframeCurves) -> (key: CameraKeyframe, spec: Int)? {
        var best: (CameraKeyframe, Int, CGFloat)?
        for s in shown {
            for k in shot.keys where k.sets(specs[s].channel) {
                let q = point(k.at, curves.height(s, specs[s].plotted(k[keyPath: specs[s].channel.keyPath])), plot)
                let d = hypot(q.x - p.x, q.y - p.y)
                if d <= 9, d < (best?.2 ?? .infinity) { best = (k, s, d) }
            }
        }
        return best.map { ($0.0, $0.1) }
    }

    /// The selected stretch: its two keyframes, the value's spec, and the easing curve between.
    private func stretchEnds() -> (a: CameraKeyframe, b: CameraKeyframe, spec: Int, curve: [Float], live: Bool)? {
        guard let stretch, let s = specs.firstIndex(where: { $0.channel == stretch.channel }), shown.contains(s),
              let a = shot.keys.first(where: { $0.id == stretch.key && $0.sets(stretch.channel) }),
              let b = shot.keys.filter({ $0.at > a.at && $0.sets(stretch.channel) }).min(by: { $0.at < $1.at }) else { return nil }
        let own = a.easing.bezier ?? (a.easing == .custom && a.curve.count == 4 ? a.curve : nil)
        return (a, b, s, own ?? [0.42, 0, 0.58, 1], own != nil)
    }

    /// Where the selected stretch's handles sit. Nil when nothing is selected, or the value is the
    /// same at both ends (there's no speed to shape along a flat line).
    private func handles(_ plot: CGRect, _ curves: KeyframeCurves) -> (from: CGPoint, to: CGPoint, one: CGPoint, two: CGPoint, color: Color, live: Bool)? {
        guard let e = stretchEnds() else { return nil }
        let spec = specs[e.spec]
        let va = spec.plotted(e.a[keyPath: spec.channel.keyPath]), vb = spec.plotted(e.b[keyPath: spec.channel.keyPath])
        guard abs(vb - va) > 1e-4, e.b.at - e.a.at > 1e-4 else { return nil }
        let at = { (x: Float, y: Float) in
            point(e.a.at + Double(x) * (e.b.at - e.a.at), curves.height(e.spec, va + y * (vb - va)), plot)
        }
        return (at(0, 0), at(1, 1), at(e.curve[0], e.curve[1]), at(e.curve[2], e.curve[3]), spec.color, e.live)
    }

    /// The curve under `p`: which value, and the keyframe its stretch there starts from.
    private func curve(at p: CGPoint, _ plot: CGRect, _ curves: KeyframeCurves) -> (key: UUID, channel: CameraChannel)? {
        let at = local(p.x, plot)
        let step = min(KeyframeCurves.steps, max(0, Int((at * Double(KeyframeCurves.steps)).rounded())))
        let gap = { (s: Int) in abs(point(at, curves.height(s, curves.values[s][step]), plot).y - p.y) }
        guard let s = shown.min(by: { gap($0) < gap($1) }), gap(s) <= 7 else { return nil }
        let channel = specs[s].channel
        guard let a = shot.keys.filter({ $0.at <= at && $0.sets(channel) }).max(by: { $0.at < $1.at }) else { return nil }
        return (a.id, channel)
    }

    private func dragged(_ g: DragGesture.Value, _ plot: CGRect) {
        if drag == nil {
            let curves = KeyframeCurves(shot: shot, specs: specs)
            if let h = handles(plot, curves),
               let n = [h.one, h.two].enumerated().min(by: { hypot($0.1.x - g.startLocation.x, $0.1.y - g.startLocation.y) < hypot($1.1.x - g.startLocation.x, $1.1.y - g.startLocation.y) }),
               hypot(n.element.x - g.startLocation.x, n.element.y - g.startLocation.y) <= 9 {
                drag = .handle(n.offset, curves: curves)
                model.preview.pause()
                model.checkpoint()
                model.canvasDragging = true
            } else if let hit = dot(at: g.startLocation, plot, curves) {
                let spec = specs[hit.spec]
                drag = .key(id: hit.key.id, spec: hit.spec, at: hit.key.at,
                            plotted: spec.plotted(hit.key[keyPath: spec.channel.keyPath]), curves: curves, axis: nil)
                model.preview.pause()
                model.selectedKeyframe = hit.key.id
                seek(hit.key.at)
            } else {
                // A click on a curve shows that stretch's handles; on empty space, puts them away.
                stretch = curve(at: g.startLocation, plot, curves)
                drag = .scrub
                model.preview.pause()
            }
        }
        switch drag {
        case .scrub:
            seek(local(g.location.x, plot))
        case .handle(let n, let curves):
            guard let e = stretchEnds(), let i = shot.keys.firstIndex(where: { $0.id == e.a.id }) else { return }
            let spec = specs[e.spec]
            let va = spec.plotted(e.a[keyPath: spec.channel.keyPath]), vb = spec.plotted(e.b[keyPath: spec.channel.keyPath])
            let r = curves.ranges[e.spec]
            let plotted = r.lowerBound + Float((plot.maxY - g.location.y) / max(plot.height, 1)) * (r.upperBound - r.lowerBound)
            let x = Float((local(g.location.x, plot) - e.a.at) / max(e.b.at - e.a.at, 1e-6))
            var c = e.curve
            c[n * 2] = (min(1, max(0, x)) * 100).rounded() / 100
            c[n * 2 + 1] = (min(1.5, max(-0.5, (plotted - va) / (vb - va))) * 100).rounded() / 100
            shot.keys[i].curve = c
            shot.keys[i].easing = .custom
        case .key(let id, let s, let at, let plotted, let curves, var axis):
            let t = g.translation
            // The first few points decide whether this changes the value or the time.
            if axis == nil, max(abs(t.width), abs(t.height)) >= 4 {
                axis = abs(t.height) >= abs(t.width) ? .vertical : .horizontal
                drag = .key(id: id, spec: s, at: at, plotted: plotted, curves: curves, axis: axis)
                model.checkpoint()
                model.canvasDragging = true
            }
            guard let axis, let i = shot.keys.firstIndex(where: { $0.id == id }) else { return }
            let spec = specs[s]
            if axis == .vertical {
                let r = curves.ranges[s]
                let moved = plotted - Float(t.height / max(plot.height, 1)) * (r.upperBound - r.lowerBound)
                let fine: Float = spec.format == .degrees ? 2 : spec.format == .millimetres ? 1 : 100
                let v = (spec.storedRange.clamp(spec.unplotted(moved)) * fine).rounded() / fine
                shot.keys[i][keyPath: spec.channel.keyPath] = v
            } else {
                shot.keys[i].at = min(1, max(0, at + Double(t.width / max(plot.width, 1))))
                seek(shot.keys[i].at)
            }
        case nil:
            break
        }
    }

    /// Double-click: keys the value whose curve is nearest, where it was clicked.
    private func key(at p: CGPoint, _ plot: CGRect) {
        let curves = KeyframeCurves(shot: shot, specs: specs)
        let at = local(p.x, plot)
        let step = min(KeyframeCurves.steps, max(0, Int((at * Double(KeyframeCurves.steps)).rounded())))
        guard let s = shown.min(by: {
            abs(point(at, curves.height($0, curves.values[$0][step]), plot).y - p.y) < abs(point(at, curves.height($1, curves.values[$1][step]), plot).y - p.y)
        }) else { return }
        model.checkpoint()
        let channel = specs[s].channel
        let i = shot.set(channel, to: shot.framing(at: at)[keyPath: channel.keyPath], at: at, snap: (1.0 / 30) / max(shot.duration, 0.01))
        model.selectedKeyframe = shot.keys[i].id
        seek(at)
    }

    private func seek(_ at: Double) {
        model.preview.seek(to: model.preview.trimStart + shot.start + at * shot.duration)
    }
}

/// The curves and their dots. Redrawn only when the move changes, not as the playhead passes.
private struct CurvesLayer: View, Equatable {
    let shot: CameraShot
    let specs: [ChannelSpec]
    let shown: [Int]
    let plot: CGRect
    let ruler: Bool

    static func == (a: Self, b: Self) -> Bool { a.shot == b.shot && a.shown == b.shown && a.plot == b.plot && a.specs.count == b.specs.count }

    var body: some View {
        let curves = KeyframeCurves(shot: shot, specs: specs)
        Canvas { ctx, _ in
            let at = { (f: Double, h: CGFloat) in CGPoint(x: plot.minX + CGFloat(f) * plot.width, y: plot.maxY - h * plot.height) }
            // Where the keyframes are.
            for k in shot.keys {
                var line = Path()
                line.move(to: CGPoint(x: at(k.at, 0).x, y: plot.minY - 4))
                line.addLine(to: CGPoint(x: at(k.at, 0).x, y: plot.maxY + 4))
                ctx.stroke(line, with: .color(.primary.opacity(0.08)), lineWidth: 1)
            }
            if ruler {
                let seconds = max(1, Int(shot.duration.rounded(.up)))
                let every = max(1, seconds / 10)
                for s in stride(from: 0, through: seconds, by: every) where Double(s) <= shot.duration {
                    let x = at(Double(s) / max(shot.duration, 0.01), 0).x
                    ctx.draw(Text("\(s)s").font(.system(size: 9)).foregroundStyle(.secondary), at: CGPoint(x: x + 2, y: plot.minY - 9), anchor: .topLeading)
                }
            }
            for s in shown {
                var path = Path()
                for (n, v) in curves.values[s].enumerated() {
                    let p = at(Double(n) / Double(KeyframeCurves.steps), curves.height(s, v))
                    if n == 0 { path.move(to: p) } else { path.addLine(to: p) }
                }
                ctx.stroke(path, with: .color(specs[s].color), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            }
            for s in shown {
                for k in shot.keys where k.sets(specs[s].channel) {
                    let p = at(k.at, curves.height(s, specs[s].plotted(k[keyPath: specs[s].channel.keyPath])))
                    let dot = Path(ellipseIn: CGRect(x: p.x - 3.5, y: p.y - 3.5, width: 7, height: 7))
                    ctx.fill(dot, with: .color(specs[s].color))
                    ctx.stroke(dot, with: .color(.black.opacity(0.35)), lineWidth: 0.5)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// The playhead's line across the graph.
private struct PlayheadLayer: View {
    @Environment(AppModel.self) private var model
    let shot: CameraShot
    let plot: CGRect

    var body: some View {
        let local = (model.preview.time - model.preview.trimStart - shot.start) / max(shot.duration, 0.01)
        if local >= 0, local <= 1 {
            Rectangle()
                .fill(Color.accentColor)
                .frame(width: 1.5, height: plot.height + 12)
                .position(x: plot.minX + CGFloat(local) * plot.width, y: plot.midY)
                .allowsHitTesting(false)
        }
    }
}

/// A cubic-bezier easing curve (like CSS cubic-bezier) with two draggable handles.
struct CurveEditor: View {
    @Binding var curve: [Float]
    @State private var dragging: Int?

    var body: some View {
        GeometryReader { geo in
            let inset: CGFloat = 12
            let box = CGRect(x: inset, y: inset, width: geo.size.width - 2 * inset, height: geo.size.height - 2 * inset)
            // y = 1 at the top; the box leaves room for overshoot either side.
            let point = { (x: Float, y: Float) -> CGPoint in
                CGPoint(x: box.minX + CGFloat(x) * box.width, y: box.maxY - CGFloat(y) * box.height)
            }
            let c = curve.count == 4 ? curve : [0.42, 0, 0.58, 1]
            let p0 = point(0, 0), p3 = point(1, 1), p1 = point(c[0], c[1]), p2 = point(c[2], c[3])
            ZStack {
                RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.04))
                Path { p in p.move(to: p0); p.addLine(to: p3) }
                    .stroke(Color.secondary.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                Path { p in p.move(to: p0); p.addLine(to: p1); p.move(to: p3); p.addLine(to: p2) }
                    .stroke(Color.secondary, lineWidth: 1)
                Path { p in p.move(to: p0); p.addCurve(to: p3, control1: p1, control2: p2) }
                    .stroke(Color.accentColor, lineWidth: 2.5)
                ForEach(0..<2, id: \.self) { h in
                    Circle()
                        .fill(dragging == h ? Color.accentColor : Color.white)
                        .overlay { Circle().strokeBorder(Color.accentColor, lineWidth: 2) }
                        .frame(width: 12, height: 12)
                        .position(h == 0 ? p1 : p2)
                        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("curve"))
                            .onChanged { v in
                                dragging = h
                                let x = Float((v.location.x - box.minX) / box.width).clamped(0, 1)
                                let y = Float((box.maxY - v.location.y) / box.height).clamped(-0.5, 1.5)
                                var n = c
                                n[h * 2] = (x * 100).rounded() / 100
                                n[h * 2 + 1] = (y * 100).rounded() / 100
                                curve = n
                            }
                            .onEnded { _ in dragging = nil })
                }
            }
            .coordinateSpace(.named("curve"))
        }
        .help("Drag the handles to shape how the camera speeds up and slows down between keyframes")
        .accessibilityElement()
        .accessibilityLabel("Easing curve")
        .accessibilityValue(String(format: "cubic bezier %.2f, %.2f, %.2f, %.2f", curve[safe: 0], curve[safe: 1], curve[safe: 2], curve[safe: 3]))
    }
}

private extension Float {
    func clamped(_ lo: Float, _ hi: Float) -> Float { Swift.min(Swift.max(self, lo), hi) }
}

private extension Array where Element == Float {
    subscript(safe i: Int) -> Float { indices.contains(i) ? self[i] : 0 }
}
