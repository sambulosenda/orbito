import AnimatorKit
import AppKit
import SwiftUI

/// The selected Zoom to Area move's area, or the selected blur, drawn on the device screen where
/// it really is (following the tilt and motion). Drag inside to move it, drag a corner to resize.
/// Areas are stored in screen coordinates, so the pointer is mapped back through the renderer.
struct CanvasAreas: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    @State private var drag: AreaDrag?

    private struct AreaDrag {
        /// nil: moving the whole area; 0...3: the corner being dragged (TL, TR, BR, BL).
        let corner: Int?
        let startRect: [Float]
        let startPoint: (x: Float, y: Float)
    }

    private enum Target: Equatable { case shot(UUID), censor(UUID) }

    private struct Area {
        let target: Target
        let rect: [Float]
        let color: Color
        let label: String
    }

    var body: some View {
        GeometryReader { geo in
            if let area = current {
                // The box is pinned to the screen, which moves with the camera and the style: redraw
                // it with them (the renderer has the new style by now).
                let _ = model.style
                if let pts = corners(area.rect, in: geo.size) {
                ZStack(alignment: .topLeading) {
                    let outline = Path { p in p.addLines(pts); p.closeSubpath() }
                    outline
                        .fill(area.color.opacity(0.14))
                        .overlay { outline.stroke(area.color, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])) }
                        .contentShape(outline)
                        .gesture(DragGesture(minimumDistance: 1)
                            .onChanged { v in model.canvasDragging = true; update(area, corner: nil, v, in: geo.size) }
                            .onEnded { _ in drag = nil; model.canvasDragging = false })
                        .onHover(inside: outline) { inside in
                            if inside { NSCursor.openHand.push() } else { NSCursor.pop() }
                        }
                        .help("Drag to move. Drag a corner to resize.")
                    ForEach(0..<4, id: \.self) { k in
                        Circle()
                            .fill(.white)
                            .overlay { Circle().strokeBorder(area.color, lineWidth: 1.5) }
                            .frame(width: 11, height: 11)
                            .contentShape(Circle().inset(by: -6))
                            .hoverCursor(.crosshair)
                            .position(pts[k])
                            .gesture(DragGesture(minimumDistance: 0)
                                .onChanged { v in model.canvasDragging = true; update(area, corner: k, v, in: geo.size) }
                                .onEnded { _ in drag = nil; model.canvasDragging = false })
                            .accessibilityHidden(true)
                    }
                    Text(area.label)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(area.color, in: Capsule())
                        .fixedSize()
                        .position(x: pts[0].x, y: pts[0].y - 12)
                        .allowsHitTesting(false)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(area.label)
                .accessibilityHint("Use the actions to move or resize the area")
                .accessibilityAction(named: "Move Up") { nudge(area, dx: 0, dy: -0.02, grow: 0) }
                .accessibilityAction(named: "Move Down") { nudge(area, dx: 0, dy: 0.02, grow: 0) }
                .accessibilityAction(named: "Move Left") { nudge(area, dx: -0.02, dy: 0, grow: 0) }
                .accessibilityAction(named: "Move Right") { nudge(area, dx: 0.02, dy: 0, grow: 0) }
                .accessibilityAction(named: "Make Larger") { nudge(area, dx: 0, dy: 0, grow: 0.02) }
                .accessibilityAction(named: "Make Smaller") { nudge(area, dx: 0, dy: 0, grow: -0.02) }
                }
            }
        }
    }

    /// The selected zoom move's area, else the selected blur if it's on screen at the playhead.
    private var current: Area? {
        if let id = model.selectedShot, let shot = model.shots.first(where: { $0.id == id }), shot.kind == .zoomToArea {
            return Area(target: .shot(id), rect: shot.rect, color: .accentColor, label: "Zoom Area")
        }
        if let id = model.selectedCensor, let c = model.censors.first(where: { $0.id == id }) {
            let source = model.edits?.sourceTime(at: preview.time) ?? preview.time
            guard c.wholeVideo || (c.start...c.end).contains(source) else { return nil }
            return Area(target: .censor(id), rect: c.rect, color: .pink, label: c.label == "Area" ? "Blur" : "Blur · \(c.label)")
        }
        return nil
    }

    /// The area's corners in view points (TL, TR, BR, BL), projected onto the device screen.
    private func corners(_ r: [Float], in size: CGSize) -> [CGPoint]? {
        let screen: [(Float, Float)] = [(r[0], r[1]), (r[0] + r[2], r[1]), (r[0] + r[2], r[1] + r[3]), (r[0], r[1] + r[3])]
        let pts = screen.compactMap { preview.framePoint(x: $0.0, y: $0.1) }
        guard pts.count == 4 else { return nil }
        return pts.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
    }

    private func screenPoint(_ p: CGPoint, in size: CGSize) -> (x: Float, y: Float)? {
        guard size.width > 0, size.height > 0 else { return nil }
        return preview.screenPoint(x: p.x / size.width, y: p.y / size.height)
    }

    private func update(_ area: Area, corner: Int?, _ v: DragGesture.Value, in size: CGSize) {
        if drag == nil {
            guard let start = screenPoint(v.startLocation, in: size) else { return }
            model.preview.pause()
            drag = AreaDrag(corner: corner, startRect: area.rect, startPoint: start)
        }
        // Off the device screen: keep the last good rect.
        guard let d = drag, let p = screenPoint(v.location, in: size) else { return }
        let r = d.startRect
        let minSide: Float = 0.03
        var out: [Float]
        if let k = d.corner {
            // The opposite corner stays put.
            let fx = (k == 0 || k == 3) ? r[0] + r[2] : r[0]
            let fy = (k == 0 || k == 1) ? r[1] + r[3] : r[1]
            let x0 = min(p.x, fx), x1 = max(p.x, fx), y0 = min(p.y, fy), y1 = max(p.y, fy)
            out = [x0, y0, max(minSide, x1 - x0), max(minSide, y1 - y0)]
        } else {
            out = [r[0] + p.x - d.startPoint.x, r[1] + p.y - d.startPoint.y, r[2], r[3]]
        }
        set(area.target, rect: clamp(out))
    }

    private func nudge(_ area: Area, dx: Float, dy: Float, grow: Float) {
        let r = area.rect
        set(area.target, rect: clamp([r[0] + dx - grow / 2, r[1] + dy - grow / 2,
                                      max(0.03, r[2] + grow), max(0.03, r[3] + grow)]))
    }

    /// Keeps the area on the screen.
    private func clamp(_ r: [Float]) -> [Float] {
        let w = min(r[2], 1), h = min(r[3], 1)
        return [min(max(r[0], 0), 1 - w), min(max(r[1], 0), 1 - h), w, h]
    }

    private func set(_ target: Target, rect: [Float]) {
        switch target {
        case .shot(let id):
            if let i = model.shots.firstIndex(where: { $0.id == id }) { model.shots[i].rect = rect }
        case .censor(let id):
            if let i = model.censors.firstIndex(where: { $0.id == id }) { model.censors[i].rect = rect }
        }
    }
}
