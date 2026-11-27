import AppKit
import SwiftUI

extension View {
    /// Liquid Glass for controls that float over the canvas (macOS 26 and later); the frosted
    /// material before that. Glass is for the controls layer, never for content.
    @ViewBuilder
    func floatingGlass<S: Shape>(in shape: S, interactive: Bool = false) -> some View {
        if #available(macOS 26.0, *) {
            glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
        }
    }

    /// The edge and drop shadow the frosted material needs to stand off the canvas; glass draws
    /// its own, so they're left off there.
    @ViewBuilder
    func materialEdge<S: InsettableShape>(_ shape: S) -> some View {
        if #available(macOS 26.0, *) {
            self
        } else {
            overlay { shape.strokeBorder(.white.opacity(0.12), lineWidth: 1) }
                .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
        }
    }

    /// Pushes `cursor` while hovered and always pops it if the view disappears (Esc, delete, mode switch).
    func hoverCursor(_ cursor: NSCursor) -> some View {
        modifier(HoverCursor(cursor: cursor))
    }
}

private struct HoverCursor: ViewModifier {
    let cursor: NSCursor
    @State private var pushed = false

    func body(content: Content) -> some View {
        content
            .onHover { inside in
                if inside, !pushed {
                    cursor.push()
                    pushed = true
                } else if !inside, pushed {
                    NSCursor.pop()
                    pushed = false
                }
            }
            .onDisappear {
                if pushed {
                    NSCursor.pop()
                    pushed = false
                }
            }
    }
}
