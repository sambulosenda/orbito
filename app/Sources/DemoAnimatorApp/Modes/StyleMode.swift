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
                VStack(spacing: 0) {
                    FormatBar()
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity)
                        .background(Color(white: 0.13))
                        .environment(\.colorScheme, .dark)
                    CanvasView(preview: preview, showsTimeline: false)
                        .overlay(alignment: .topLeading) { LivePreviewBadge() }
                }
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
            .background(.regularMaterial, in: Capsule())
            .environment(\.colorScheme, .dark)
            .padding(14)
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }
}

/// Output format as shapes: changing it reshapes the canvas.
struct FormatBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let main: [(OutputAspect, String)] = [(.landscape, "16:9"), (.portrait, "9:16"), (.social, "4:5"), (.square, "1:1")]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(main, id: \.0) { aspect, label in
                chip(label, aspect: aspect, selected: model.aspect == aspect) { setAspect(aspect) }
            }
            Menu {
                Button("App Preview, 886×1920 (iPhone 6.9″ and 6.5″)") { setAspect(.appStore886) }
                Button("App Preview, 1080×1920 (iPhone 5.5″)") { setAspect(.appStore1080) }
            } label: {
                chipLabel("App Store", aspect: .appStore886, selected: model.aspect.isAppStore)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(3)
        .background(Capsule().fill(.white.opacity(0.08)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Format")
    }

    private func setAspect(_ a: OutputAspect) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.86)) { model.aspect = a }
    }

    private func chip(_ label: String, aspect: OutputAspect, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { chipLabel(label, aspect: aspect, selected: selected) }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private func chipLabel(_ label: String, aspect: OutputAspect, selected: Bool) -> some View {
        let size = aspect.size(.hd1080)
        let r = CGFloat(size.width) / CGFloat(size.height)
        return HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2)
                .strokeBorder(lineWidth: 1.5)
                .frame(width: r >= 1 ? 16 : 16 * r, height: r >= 1 ? 16 / r : 16)
                .frame(width: 16, height: 16)
            Text(label).font(.system(size: 12, weight: .medium))
        }
        .foregroundStyle(selected ? .white : .white.opacity(0.65))
        .padding(.horizontal, 10)
        .frame(height: 26)
        .background(Capsule().fill(selected ? .white.opacity(0.18) : .clear))
        .contentShape(Capsule())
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
            ResetStylingSection()
            Section {
                Button {
                    model.switchMode(to: .edit)
                } label: {
                    Text("Next: Edit").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.return, modifiers: [.command])
                .help("Add titles, zooms and blurs on the timeline (⌘2)")
            }
        }
        .formStyle(.grouped)
    }
}
