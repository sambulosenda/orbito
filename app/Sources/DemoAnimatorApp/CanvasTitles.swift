import AnimatorKit
import AppKit
import SwiftUI

/// Titles on the canvas: click to select, drag to move. Snaps to the centre lines, the thirds and
/// the top/bottom title positions, with a guide line and a haptic tick when it snaps.
/// Titles placed "In 3D Scene" are skipped: their box isn't flat on the frame.
struct CanvasTitles: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    @State private var drag: DragState?
    @State private var hovered: UUID?

    private struct DragState {
        let id: UUID
        let startX: Float
        let startY: Float
        var snapX: Float?
        var snapY: Float?
    }

    private static let snapXs: [Float] = [0.5, 1.0 / 3, 2.0 / 3]
    private static let snapYs: [Float] = [0.5, 1.0 / 3, 2.0 / 3, 0.1, 0.87]

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let frame = CGSize(width: preview.width, height: preview.height)
            ZStack(alignment: .topLeading) {
                ForEach(onScreen) { title in
                    if model.editingTitle == title.id {
                        TitleTextEditor(id: title.id, box: TitleRenderer.box(title, frame: frame), in: size)
                    } else {
                        handle(title, box: TitleRenderer.box(title, frame: frame), in: size)
                    }
                }
                if let d = drag {
                    if let x = d.snapX { guide(vertical: true, at: CGFloat(x) * size.width, length: size.height) }
                    if let y = d.snapY { guide(vertical: false, at: CGFloat(y) * size.height, length: size.width) }
                }
            }
        }
    }

    /// Titles visible at the playhead (plus the one being dragged or edited inline).
    private var onScreen: [Title] {
        let t = preview.time - preview.trimStart
        return model.titles.filter { title in
            guard title.depth != .scene else { return false }
            if title.id == model.editingTitle { return true }
            guard !title.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
            return title.id == drag?.id || (t >= title.start && t < title.start + title.duration)
        }
    }

    private func handle(_ title: Title, box: CGSize, in size: CGSize) -> some View {
        let selected = model.selectedTitle == title.id
        let showOutline = selected || hovered == title.id || drag?.id == title.id
        return RoundedRectangle(cornerRadius: 4, style: .continuous)
            .strokeBorder(selected ? Color.accentColor : Color.white.opacity(0.8),
                          style: StrokeStyle(lineWidth: selected ? 1.5 : 1, dash: selected ? [] : [4, 3]))
            .opacity(showOutline ? 1 : 0)
            .contentShape(Rectangle())
            .frame(width: box.width * size.width + 8, height: box.height * size.height + 8)
            // Before `position`: after it the view is as large as the canvas, and so was the hover.
            .onHover { inside in
                if inside { hovered = title.id } else if hovered == title.id { hovered = nil }
            }
            .hoverCursor(.openHand)
            .position(x: CGFloat(title.x) * size.width, y: CGFloat(title.y) * size.height)
            // Double-click types into the title; a single click selects it.
            .gesture(TapGesture(count: 2).onEnded { select(title); model.editingTitle = title.id }
                .exclusively(before: TapGesture().onEnded { select(title) }))
            .gesture(DragGesture(minimumDistance: 2)
                .onChanged { v in model.canvasDragging = true; move(title, by: v.translation, box: box, in: size) }
                .onEnded { _ in drag = nil; model.canvasDragging = false })
            .help("Drag to move. Double-click to change the words.")
            .accessibilityElement()
            .accessibilityLabel("Title: \(title.text)")
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { select(title) }
            .accessibilityAction(named: "Move Up") { nudge(title, dx: 0, dy: -0.02) }
            .accessibilityAction(named: "Move Down") { nudge(title, dx: 0, dy: 0.02) }
            .accessibilityAction(named: "Move Left") { nudge(title, dx: -0.02, dy: 0) }
            .accessibilityAction(named: "Move Right") { nudge(title, dx: 0.02, dy: 0) }
    }

    private func guide(vertical: Bool, at position: CGFloat, length: CGFloat) -> some View {
        Rectangle()
            .fill(Color.accentColor)
            .frame(width: vertical ? 1 : length, height: vertical ? length : 1)
            .offset(x: vertical ? position : 0, y: vertical ? 0 : position)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func select(_ title: Title) {
        model.selectedTitle = title.id
        model.inspectorTab = .text
    }

    private func move(_ title: Title, by translation: CGSize, box: CGSize, in size: CGSize) {
        guard let i = model.titles.firstIndex(where: { $0.id == title.id }), size.width > 0, size.height > 0 else { return }
        if drag?.id != title.id {
            model.preview.pause()
            select(title)
            drag = DragState(id: title.id, startX: title.x, startY: title.y)
        }
        guard var d = drag else { return }
        var x = d.startX + Float(translation.width / size.width)
        var y = d.startY + Float(translation.height / size.height)
        // Snap within 6 points.
        let tx = Float(6 / size.width), ty = Float(6 / size.height)
        let sx = Self.snapXs.min { abs($0 - x) < abs($1 - x) }.flatMap { abs($0 - x) < tx ? $0 : nil }
        let sy = Self.snapYs.min { abs($0 - y) < abs($1 - y) }.flatMap { abs($0 - y) < ty ? $0 : nil }
        if (sx != nil && sx != d.snapX) || (sy != nil && sy != d.snapY) {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        if let sx { x = sx }
        if let sy { y = sy }
        d.snapX = sx
        d.snapY = sy
        drag = d
        // Keep the whole title inside the frame.
        let hw = Float(box.width / 2), hh = Float(box.height / 2)
        model.titles[i].x = min(max(x, hw), 1 - hw)
        model.titles[i].y = min(max(y, hh), 1 - hh)
    }

    private func nudge(_ title: Title, dx: Float, dy: Float) {
        guard let i = model.titles.firstIndex(where: { $0.id == title.id }) else { return }
        model.titles[i].x = min(max(model.titles[i].x + dx, 0), 1)
        model.titles[i].y = min(max(model.titles[i].y + dy, 0), 1)
    }
}

/// Typing into a title on the canvas. Return (or clicking away) finishes; Option-Return adds a line.
private struct TitleTextEditor: View {
    @Environment(AppModel.self) private var model
    let id: UUID
    let box: CGSize
    let size: CGSize
    @FocusState private var focused: Bool

    init(id: UUID, box: CGSize, in size: CGSize) {
        self.id = id
        self.box = box
        self.size = size
    }

    var body: some View {
        @Bindable var model = model
        if let i = model.titles.firstIndex(where: { $0.id == id }) {
            let t = model.titles[i]
            TextField("Title", text: $model.titles[i].text, axis: .vertical)
                .textFieldStyle(.plain)
                .multilineTextAlignment(.center)
                .font(.system(size: max(13, min(28, CGFloat(t.size) * size.height * 0.6)), weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1...4)
                .focused($focused)
                .onSubmit { model.editingTitle = nil }
                .onExitCommand { model.editingTitle = nil }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(width: max(200, box.width * size.width + 40))
                .background(RoundedRectangle(cornerRadius: 8).fill(.black.opacity(0.55)))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor, lineWidth: 2))
                .position(x: CGFloat(t.x) * size.width, y: CGFloat(t.y) * size.height)
                .onAppear { focused = true }
                .onChange(of: focused) { _, f in if !f { model.editingTitle = nil } }
                .accessibilityLabel("Title text")
        }
    }
}
