import AnimatorKit
import SwiftUI

/// Style mode: the canvas large, the output format above it, fine-tuning on the right, and the
/// motion and look presets in a tray along the bottom.
struct StyleMode: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                CanvasView(preview: preview, showsTimeline: false)
                    .overlay(alignment: .topLeading) { LivePreviewBadge() }
                Divider()
                // The same inspector as Edit's, with the next step pinned under it.
                InspectorView(preview: preview)
                    .frame(width: 340)
            }
            // Before a recording, the cards show a stand-in screen, and choosing one sets the look,
            // motion and format the recording opens with.
            PresetTray()
        }
        .onAppear { if model.input == nil { model.refreshThumbnails() } }
    }
}

/// "Previewing Spin Reveal · click to apply", while the pointer rests on a card.
struct LivePreviewBadge: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let name = model.livePreviewName {
            HStack(spacing: 6) {
                Circle().fill(.orange).frame(width: 7, height: 7)
                Text("Previewing ").foregroundStyle(.secondary) + Text(name).bold() + Text(" · click to apply").foregroundStyle(.secondary)
            }
            .font(.callout)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .floatingGlass(in: Capsule())
            .environment(\.colorScheme, .dark)
            .padding(14)
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }
}

/// The output formats, as the inspector's Canvas › Aspect Ratio and the Export sheet list them.
enum OutputFormats {
    static let video: [(OutputAspect, String)] = [
        (.landscape, "16:9 Landscape"),
        (.ultrawide, "21:9 Cinema"),
        (.classic, "4:3 Classic"),
        (.photo, "3:2 Photo"),
        (.portrait, "9:16 Vertical"),
        (.social, "4:5 Feed"),
        (.portrait34, "3:4 Portrait"),
        (.portrait23, "2:3 Tall"),
        (.square, "1:1 Square"),
    ]
    static let appStore: [(OutputAspect, String)] = [
        (.appStore886, "App Preview 886×1920"),
        (.appStore1080, "App Preview 1080×1920"),
        (.appStore1920x886, "App Preview 1920×886 (Landscape)"),
    ]
    static let appStoreScreenshots: [(OutputAspect, String)] = [
        (.appStoreIPhone, "iPhone Screenshot 1290×2796"),
        (.appStoreIPad, "iPad Screenshot 2064×2752"),
        (.appStoreMac, "Mac Screenshot 2880×1800"),
    ]
}
