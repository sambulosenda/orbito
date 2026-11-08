import AnimatorKit
import AppKit
import SwiftUI

/// A small frosted bar beside whatever is selected, with its everyday controls. It sits below the
/// selection (above it when there's no room), never over it, and steps aside while you drag.
/// Sized to the preview frame: the canvas overlays use the same space.
struct FloatingToolbar: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    @State private var barSize = CGSize(width: 320, height: 40)

    private var visible: Bool {
        model.mode == .edit && model.selection != nil && model.input != nil && !model.canvasDragging
            && !model.drawingZoom && !model.drawingCensor && !model.addingTaps
            && ToolbarContent.exists(model.selection, in: model)
    }

    var body: some View {
        GeometryReader { geo in
            if visible {
                ToolbarContent(preview: preview)
                    .padding(.horizontal, 6)
                    .frame(height: 40)
                    .background(.regularMaterial, in: Capsule())
                    .overlay { Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 1) }
                    .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
                    .environment(\.colorScheme, .dark)
                    .fixedSize()
                    .background(GeometryReader { g in
                        Color.clear
                            .onAppear { barSize = g.size }
                            .onChange(of: g.size) { _, s in barSize = s }
                    })
                    .position(position(in: geo.size))
                    .transition(.opacity.combined(with: .offset(y: 4)))
                    .id(model.selection.map { "\($0)" } ?? "")
            }
        }
        .animation(.easeOut(duration: 0.15), value: visible)
        .animation(.easeOut(duration: 0.15), value: model.selection)
    }

    /// Centre of the bar: below the anchor, else above it, else inside the frame's bottom edge.
    private func position(in size: CGSize) -> CGPoint {
        let w = barSize.width, h = barSize.height, gap: CGFloat = 10, edge: CGFloat = 8
        let clampX = { (x: CGFloat) -> CGFloat in
            w + edge * 2 > size.width ? size.width / 2 : min(max(x, w / 2 + edge), size.width - w / 2 - edge)
        }
        guard let a = anchor(in: size) else {
            return CGPoint(x: size.width / 2, y: size.height - h / 2 - 14)
        }
        let below = a.maxY + gap + h / 2
        if below + h / 2 <= size.height - edge { return CGPoint(x: clampX(a.midX), y: below) }
        let above = a.minY - gap - h / 2
        if above - h / 2 >= edge { return CGPoint(x: clampX(a.midX), y: above) }
        return CGPoint(x: clampX(a.midX), y: size.height - h / 2 - edge)
    }

    /// Where the selection is drawn in the frame, in points (nil: not on screen at the playhead).
    private func anchor(in size: CGSize) -> CGRect? {
        switch model.selection {
        case .title(let id):
            guard let t = model.titles.first(where: { $0.id == id }), t.depth != .scene else { return nil }
            let now = preview.time - preview.trimStart
            guard now >= t.start, now < t.start + t.duration else { return nil }
            let box = TitleRenderer.box(t, frame: CGSize(width: preview.width, height: preview.height))
            let w = box.width * size.width + 8, h = box.height * size.height + 8
            return CGRect(x: CGFloat(t.x) * size.width - w / 2, y: CGFloat(t.y) * size.height - h / 2, width: w, height: h)
        case .shot(let id):
            guard let s = model.shots.first(where: { $0.id == id }), s.kind == .zoomToArea else { return nil }
            return screenRect(s.rect, in: size)
        case .censor(let id):
            guard let c = model.censors.first(where: { $0.id == id }) else { return nil }
            let source = model.edits?.sourceTime(at: preview.time) ?? preview.time
            guard c.wholeVideo || (c.start...c.end).contains(source) else { return nil }
            return screenRect(c.rect, in: size)
        case .tap(let t):
            guard let i = model.tapIndex(atEdited: t), let p = model.touches.tracks[i].points.first,
                  let f = preview.framePoint(x: p.x, y: p.y) else { return nil }
            return CGRect(x: f.x * size.width - 14, y: f.y * size.height - 14, width: 28, height: 28)
        case .music, nil:
            return nil
        }
    }

    /// The bounding box of a device-screen rect, projected into the frame.
    private func screenRect(_ r: [Float], in size: CGSize) -> CGRect? {
        let corners: [(Float, Float)] = [(r[0], r[1]), (r[0] + r[2], r[1]), (r[0] + r[2], r[1] + r[3]), (r[0], r[1] + r[3])]
        let pts = corners.compactMap { preview.framePoint(x: $0.0, y: $0.1) }
        guard pts.count == 4 else { return nil }
        let xs = pts.map { $0.x * size.width }, ys = pts.map { $0.y * size.height }
        return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
    }
}

/// Esc deselects and ⌫ deletes the selection, but never while typing, in a sheet or a popover.
struct SelectionKeys: ViewModifier {
    @Environment(AppModel.self) private var model
    @State private var monitor: Any?

    func body(content: Content) -> some View {
        content
            .onAppear {
                guard monitor == nil else { return }
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { handle($0) }
            }
            .onDisappear {
                if let monitor { NSEvent.removeMonitor(monitor) }
                monitor = nil
            }
    }

    private func handle(_ e: NSEvent) -> NSEvent? {
        guard model.mode == .edit, model.selection != nil,
              let w = e.window, w.isMainWindow, w.isKeyWindow, w.attachedSheet == nil,
              !(w.firstResponder is NSText),
              e.modifierFlags.intersection([.command, .option, .control]).isEmpty,
              !model.drawingZoom, !model.drawingCensor, !model.addingTaps else { return e }
        switch e.keyCode {
        case 53: model.select(nil); return nil // Esc
        case 51, 117: model.deleteSelection(); return nil // ⌫, ⌦
        default: return e
        }
    }
}
