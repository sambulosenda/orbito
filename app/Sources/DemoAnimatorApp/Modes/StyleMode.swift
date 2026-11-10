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
                FineTunePanel(preview: preview)
                    .frame(width: 300)
            }
            PresetTray()
        }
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

/// The output format, as a toolbar menu: one control in the toolbar, like Preview's zoom or
/// Keynote's slide size. Choosing reshapes the canvas.
struct FormatMenu: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let video: [(OutputAspect, String)] = [
        (.landscape, "16:9 Landscape"), (.portrait, "9:16 Vertical"), (.social, "4:5 Feed"), (.square, "1:1 Square"),
    ]
    private static let appStore: [(OutputAspect, String)] = [
        (.appStore886, "App Preview 886×1920"), (.appStore1080, "App Preview 1080×1920"),
    ]

    static func symbol(_ a: OutputAspect) -> String {
        switch a {
        case .landscape: return "rectangle"
        case .square: return "square"
        default: return "rectangle.portrait"
        }
    }

    private var shortName: String { model.aspect.isAppStore ? "App Store" : model.aspect.rawValue }

    var body: some View {
        Menu {
            Picker("Video", selection: binding) {
                ForEach(Self.video, id: \.0) { Label($0.1, systemImage: Self.symbol($0.0)).tag($0.0) }
            }
            .pickerStyle(.inline)
            Picker("App Store", selection: binding) {
                ForEach(Self.appStore, id: \.0) { Label($0.1, systemImage: Self.symbol($0.0)).tag($0.0) }
            }
            .pickerStyle(.inline)
        } label: {
            Label(shortName, systemImage: Self.symbol(model.aspect))
                .labelStyle(.titleAndIcon)
        }
        .help("Format of the video (the canvas reshapes to match)")
        .accessibilityLabel("Format, \(shortName)")
    }

    private var binding: Binding<OutputAspect> {
        Binding(get: { model.aspect }, set: { a in
            withAnimation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.86)) { model.aspect = a }
        })
    }
}

/// The look's settings, beside the canvas.
struct FineTunePanel: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController

    var body: some View {
        Form {
            MotionTuningSection()
            BackgroundSection(preview: preview)
            DeviceSection(preview: preview)
            ShadowLightSection()
            CardsSection()
            ResetStylingSection()
        }
        .formStyle(.grouped)
        // The next step stays in view however far the settings are scrolled.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button {
                model.switchMode(to: .edit)
            } label: {
                Text("Next: Edit").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.return, modifiers: [.command])
            .help("Add titles, zooms and blurs on the timeline (⌘2)")
            .padding(12)
            .background(.bar)
            // (A Divider here draws upright.)
            .overlay(alignment: .top) { Rectangle().fill(.separator).frame(height: 1) }
        }
    }
}
