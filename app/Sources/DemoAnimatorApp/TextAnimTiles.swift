import AnimatorKit
import SwiftUI

// Text animations as tiles: each tile's word moves the way the animation does while the
// pointer is on it, and the title on the canvas plays it too.

/// Roughly how a text animation moves, enough to draw it small: what the pieces (the whole
/// text, letters, words or lines) start from on their way in.
struct AnimGlyphSpec {
    enum Unit { case whole, letters, words, lines }
    enum Emphasis { case pulse, wobble }

    var unit: Unit = .whole
    var dx: CGFloat = 0
    var dy: CGFloat = 0
    var scale: CGFloat = 1
    var scaleX: CGFloat = 1
    var rotate: Double = 0
    var flip: Double = 0
    var blur: CGFloat = 0
    var fades = true
    var springs = false
    /// Each piece comes from its own direction.
    var scatter: CGFloat = 0
    /// Pieces start spread apart and close in.
    var spread: CGFloat = 0
    /// Alternate pieces come from opposite sides.
    var alternates = false
    /// Pieces appear at once, one after another.
    var instant = false
    var emphasis: Emphasis?

    static func of(_ anim: TextAnim) -> AnimGlyphSpec {
        var s = AnimGlyphSpec()
        switch anim {
        case .none: s.fades = false
        case .fade: break
        case .rise: s.dy = 9
        case .descend: s.dy = -9
        case .pop: s.scale = 0.3; s.springs = true
        case .slide: s.dx = -18
        case .slideRight: s.dx = 18
        case .focus: s.blur = 4; s.scale = 1.15
        case .zoom: s.scale = 2.2
        case .settle: s.scale = 1.2; s.dy = -3
        case .squeeze: s.scaleX = 0.15
        case .drift: s.dx = -9; s.dy = 4
        case .swing: s.rotate = -30
        case .streak: s.dx = -26; s.blur = 3
        case .reveal: s.dx = -6
        case .bounce: s.dy = -12; s.springs = true
        case .punch: s.scale = 1.8; s.springs = true
        case .orbit: s.rotate = 120; s.dx = 10
        case .swoop: s.dx = -14; s.dy = 10; s.rotate = -12
        case .pulse: s.emphasis = .pulse; s.fades = false
        case .wobble: s.emphasis = .wobble; s.fades = false
        case .typewriter: s.unit = .letters; s.instant = true
        case .cascade: s.unit = .letters; s.dy = -6
        case .dissolve: s.unit = .letters; s.blur = 3
        case .ascend: s.unit = .letters; s.dy = 8
        case .wave: s.unit = .letters; s.dy = 7; s.springs = true
        case .tracking: s.unit = .letters; s.spread = 7
        case .gather: s.unit = .letters; s.scatter = 1
        case .flip: s.unit = .letters; s.flip = 90
        case .tumble: s.unit = .letters; s.rotate = 180; s.scale = 0.4
        case .twirl: s.unit = .letters; s.rotate = 360
        case .shuffle: s.unit = .letters; s.dx = -8; s.alternates = true
        case .scatter: s.unit = .letters; s.scatter = 1.7
        case .rain: s.unit = .letters; s.dy = -12
        case .words: s.unit = .words; s.dy = 7
        case .popWords: s.unit = .words; s.scale = 0.3; s.springs = true
        case .stack: s.unit = .lines; s.dy = 8
        case .fadeLines: s.unit = .lines
        case .slideLines: s.unit = .lines; s.dx = -14
        case .dropLines: s.unit = .lines; s.dy = -10
        case .weave: s.unit = .lines; s.dx = 14; s.alternates = true
        default: break
        }
        return s
    }

    var pieces: [String] {
        switch unit {
        case .whole: ["Aa"]
        case .letters: ["A", "b", "c", "d"]
        case .words: ["Hi", "there"]
        case .lines: ["Hello", "there"]
        }
    }
}

/// A word that moves like `anim`: still (its end state) unless `playing`.
struct TextAnimGlyph: View {
    let anim: TextAnim
    var playing: Bool
    @State private var started = Date()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let spec = AnimGlyphSpec.of(anim)
        Group {
            if playing && !reduceMotion {
                TimelineView(.animation) { context in
                    // Plays for 1.1 s, holds, and goes again.
                    let t = context.date.timeIntervalSince(started).truncatingRemainder(dividingBy: 1.8)
                    pieces(spec, progress: min(1, t / 1.1))
                }
            } else {
                pieces(spec, progress: 1)
            }
        }
        .onChange(of: playing) { _, now in if now { started = Date() } }
        .accessibilityHidden(true)
    }

    @ViewBuilder private func pieces(_ spec: AnimGlyphSpec, progress p: Double) -> some View {
        let words = spec.pieces
        let layout = spec.unit == .lines ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: spec.unit == .words ? 3 : 0))
        layout {
            ForEach(words.indices, id: \.self) { i in
                piece(words[i], index: i, count: words.count, spec: spec, progress: p)
            }
        }
        .font(.system(size: spec.unit == .lines ? 11 : 15, weight: .semibold, design: .rounded))
    }

    private func piece(_ text: String, index i: Int, count n: Int, spec: AnimGlyphSpec, progress p: Double) -> some View {
        // Pieces start one after another across the first half.
        let stagger = n > 1 ? 0.45 / Double(n - 1) : 0
        let duration = n > 1 ? 0.55 : 1.0
        let local = min(1, max(0, (p - Double(i) * stagger) / duration))
        let e = spec.springs ? Self.backOut(local) : Self.easeOut(local)
        let away = CGFloat(1 - e)
        let side: CGFloat = spec.alternates && i % 2 == 1 ? -1 : 1
        let scatter: (CGFloat, CGFloat) = [(-10, 6), (8, -8), (-6, 10), (12, -5)][i % 4]
        let centre = CGFloat(i) - CGFloat(n - 1) / 2
        var dx = spec.dx * side + scatter.0 * spec.scatter + centre * spec.spread
        var dy = spec.dy + scatter.1 * spec.scatter
        var scale = 1 + (spec.scale - 1) * away
        var rotate = spec.rotate * Double(away)
        switch spec.emphasis {
        case .pulse?: scale = 1 + 0.18 * CGFloat(sin(.pi * p)); dx = 0; dy = 0
        case .wobble?: rotate = 9 * sin(4 * .pi * p) * (1 - p); dx = 0; dy = 0
        case nil: break
        }
        let opacity = spec.instant ? (local > 0 ? 1 : 0) : spec.fades ? min(1, local * 1.6) : 1
        return Text(text)
            .scaleEffect(x: scale * (1 + (spec.scaleX - 1) * away), y: scale)
            .rotationEffect(.degrees(rotate))
            .rotation3DEffect(.degrees(spec.flip * Double(away)), axis: (1, 0, 0))
            .blur(radius: spec.blur * away)
            .offset(x: spec.emphasis == nil ? dx * away : 0, y: spec.emphasis == nil ? dy * away : 0)
            .opacity(opacity)
    }

    static func easeOut(_ t: Double) -> Double { 1 - pow(1 - t, 3) }
    static func backOut(_ t: Double) -> Double {
        let c = 1.7, u = t - 1
        return 1 + (c + 1) * u * u * u + c * u * u
    }
}

/// The tile's word, playing while the pointer is on its tile.
private struct TileGlyph: View {
    let anim: TextAnim
    @Environment(\.tileHovered) private var hovered

    var body: some View { TextAnimGlyph(anim: anim, playing: hovered) }
}

/// The chosen animation, playing when pointed at; click for all of them.
struct TextAnimField: View {
    let label: String
    @Binding var selection: TextAnim
    /// Only animations that move the whole thing (for a picture, which has no letters).
    var wholeOnly = false
    /// The animation under the pointer in the list (nil when it leaves), for the canvas.
    let onHover: (TextAnim?) -> Void
    @State private var open = false
    @State private var hovering = false

    private var group: String {
        TextAnim.groups.first { $0.1.contains { $0.1 == selection } }?.0 ?? ""
    }

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 10) {
                TextAnimGlyph(anim: selection, playing: hovering || open)
                    .frame(width: 58, height: 36)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.07)))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(label).font(.system(size: 11)).foregroundStyle(.secondary)
                    Text(selection.title).font(.system(size: 13, weight: .semibold))
                }
                Spacer(minLength: 4)
                if !group.isEmpty {
                    Text(group).font(.system(size: 11)).foregroundStyle(.tertiary)
                }
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            }
            .padding(5)
            .padding(.trailing, 5)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(hovering ? 0.09 : 0.05)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Choose how the \(wholeOnly ? "picture" : "text") \(label == "In" ? "arrives" : "leaves")")
        .accessibilityLabel("\(label == "In" ? "Arrives" : "Leaves"): \(selection.title)")
        .popover(isPresented: $open, arrowEdge: .leading) {
            TextAnimGrid(selection: $selection, wholeOnly: wholeOnly, onHover: onHover) { open = false }
        }
    }
}

/// Every text animation as a tile, in the menu's groups.
struct TextAnimGrid: View {
    @Binding var selection: TextAnim
    var wholeOnly = false
    let onHover: (TextAnim?) -> Void
    let close: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                group("", [("None", TextAnim.none)])
                ForEach(TextAnim.groups.filter { !wholeOnly || $0.1.allSatisfy { !$0.1.isStaggered } }, id: \.0) { g in
                    group(g.0, g.1)
                }
            }
            .padding(14)
        }
        .frame(width: 360, height: 480)
        .onDisappear { onHover(nil) }
    }

    private func group(_ name: String, _ items: [(String, TextAnim)]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            if !name.isEmpty {
                Text(name.uppercased())
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(0.6)
                    .foregroundStyle(.tertiary)
                    .accessibilityAddTraits(.isHeader)
            }
            InspectorTiles(title: name.isEmpty ? "None" : name,
                           selection: Binding(get: { selection }, set: { selection = $0; close() }),
                           items: items.map { name, anim in TileItem(anim, name) { TileGlyph(anim: anim) } },
                           columns: 4, height: 58, onHover: onHover)
        }
    }
}
