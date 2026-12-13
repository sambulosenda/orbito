import AnimatorKit
import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension AppModel {
    /// Your brand kit, kept for every project with the saved looks.
    var brandKit: BrandKit {
        get { presets.brand ?? BrandKit() }
        set {
            guard newValue != presets.brand else { return }
            presets.brand = newValue
            presets.save()
        }
    }

    /// Asks for the kit's logo and keeps a copy with Bezelcut's own files, so it's there for every
    /// project after the original moves.
    func chooseBrandLogo() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.message = "Choose your logo or app icon (a see-through background works best)"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        brandKit.logo = Self.keepBrandLogo(url) ?? url
    }

    /// A copy of `url` in Application Support/Orbito/Brand; nil if it couldn't be made.
    static func keepBrandLogo(_ url: URL) -> URL? {
        let dir = PresetLibrary.url.deletingLastPathComponent().appendingPathComponent("Brand", isDirectory: true)
        let kept = dir.appendingPathComponent("logo-\(UUID().uuidString.prefix(8)).\(url.pathExtension.isEmpty ? "png" : url.pathExtension)")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: url, to: kept)
            return kept
        } catch {
            NSLog("[brand] couldn't keep \(url.path): \(error)")
            return nil
        }
    }

    /// The project's settings a brand kit changes.
    var brandedSettings: BrandedSettings {
        get {
            BrandedSettings(titles: titles, cards: cards, callouts: callouts, captions: captions.style, style: style,
                            extraTracks: extraTracks, background: backgroundMode, gradient: (rgbColor(color1), rgbColor(color2)))
        }
        set {
            if titles != newValue.titles { titles = newValue.titles }
            if cards != newValue.cards { cards = newValue.cards }
            if callouts != newValue.callouts { callouts = newValue.callouts }
            if captions.style != newValue.captions { captions.style = newValue.captions }
            if style != newValue.style { style = newValue.style }
            if extraTracks != newValue.extraTracks { extraTracks = newValue.extraTracks }
            if rgbColor(color1) != newValue.gradient.top { color1 = color(newValue.gradient.top) }
            if rgbColor(color2) != newValue.gradient.bottom { color2 = color(newValue.gradient.bottom) }
            if backgroundMode != newValue.background { backgroundMode = newValue.background }
        }
    }

    /// The output frame's size, which titles are measured in.
    var brandFrame: CGSize {
        let s = aspect.size(.hd1080)
        return CGSize(width: s.width, height: s.height)
    }

    /// Puts the video in your brand (see `BrandKit.apply`), as one undo step.
    func applyBrandKit(_ kit: BrandKit? = nil) {
        let kit = kit ?? brandKit
        guard !kit.isEmpty, !refuseLocked(.titles) else { return }
        let step = beginOneStep()
        brandedSettings = kit.apply(to: brandedSettings, length: max(0.5, preview.trimEnd - preview.trimStart), frame: brandFrame)
        if let made = endOneStep(from: step) { autoSteps.append((made.from, made.to, "Apply Brand Kit")) }
    }
}

/// Your brand kit: name, logo, colours and font, kept for every project, and the button that
/// puts the video in them.
struct BrandKitSection: View {
    @Environment(AppModel.self) private var model

    private func binding<T>(_ key: WritableKeyPath<BrandKit, T>) -> Binding<T> {
        Binding(get: { model.brandKit[keyPath: key] }, set: { model.brandKit[keyPath: key] = $0 })
    }

    var body: some View {
        InspectorSection("Brand Kit", id: "brandKit", collapsed: true) {
            Text("Saved for every project. Apply puts this video in it: words in your font, cards and background in your colours, callouts and taps in your accent.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            LabeledContent("Name") {
                TextField("Your app", text: binding(\.name))
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 150)
            }
            LabeledContent("Logo") {
                if let logo = model.brandKit.logo {
                    HStack(spacing: 6) {
                        Text(logo.lastPathComponent).lineLimit(1).truncationMode(.middle)
                        Button {
                            model.brandKit.logo = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Remove brand logo")
                    }
                } else {
                    Button("Choose…") { model.chooseBrandLogo() }
                }
            }
            InspectorColorRow("Primary", spoken: "Brand primary colour",
                              selection: Binding(get: { model.color(model.brandKit.primary) },
                                                 set: { model.brandKit.primary = model.rgbColor($0) }))
                .help("The background and the cards: this colour, falling to a deep shade of it")
            InspectorColorRow("Accent", spoken: "Brand accent colour",
                              selection: Binding(get: { model.color(model.brandKit.accentColor) },
                                                 set: { model.brandKit.accent = model.rgbColor($0) }))
                .help("What points things out: callouts, taps, highlighted caption words, a face cam's ring")
            LabeledContent("Font") {
                FontPicker(family: binding(\.font))
            }
            Toggle("Logo in the corner", isOn: binding(\.logoInCorner))
                .disabled(model.brandKit.logo == nil)
                .help("Your logo small in the top right for the whole video")
            Button {
                model.applyBrandKit()
            } label: {
                Label("Apply to This Video", systemImage: "paintbrush.pointed")
            }
            .buttonStyle(InspectorPillButtonStyle())
            .disabled(model.brandKit.isEmpty)
        }
    }
}
