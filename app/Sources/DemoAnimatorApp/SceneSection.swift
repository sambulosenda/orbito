import AnimatorKit
import SwiftUI

/// Scene › Rendered Scene: play the recordings in a pre-rendered room (a desk, a display, a
/// phone on a stand) in place of the 3D devices. Shots on this Mac are chosen at once; the
/// others download first.
struct RenderedSceneSection: View {
    @Environment(AppModel.self) private var model
    @State private var shots: [SceneLibrary.Shot] = []
    @State private var posters: [String: NSImage] = [:]
    /// Shots downloading, and how far along each is.
    @State private var downloading: [String: Double] = [:]
    @State private var problem: String?

    var body: some View {
        // With no scene on this Mac and none to download there is nothing to choose, so the
        // section stays out of the way. A project already in a scene keeps it, to get back to None.
        VStack(spacing: 0) {
            if !shots.isEmpty || model.scene != nil { section }
        }
        .task { await refresh() }
    }

    private var section: some View {
        InspectorSection("Rendered Scene", id: "Rendered Scene") {
            InspectorTiles(title: "Rendered Scene", selection: Binding(get: { model.scene?.id }, set: { choose($0) }),
                           items: [TileItem(String?.none, "None", help: "The 3D devices, as usual") { NoSceneArt() }] + shots.map(tile),
                           columns: 3, height: 60, fills: true, highlightSelection: model.scene != nil)
            if let scene = model.scene {
                ValueSlider("Screen Brightness", value: Binding(get: { scene.brightness }, set: { model.scene?.brightness = $0 }),
                            in: 0.4...1.3, format: .percent, default: 0.9)
                    .help("How bright the screens are in the room. A little under 100% leaves room for the reflections on the glass.")
                let screens = shots.first { $0.id == scene.id }?.screens ?? []
                if screens.count > 1 {
                    InspectorPicker("Recording On", selection: Binding(get: { scene.mainScreen }, set: { model.scene?.mainScreen = $0 })) {
                        Text("Automatic").tag(String?.none)
                        ForEach(screens, id: \.self) { Text($0.capitalized).tag(String?.some($0)) }
                    }
                    .help("The screen the main recording plays on. Automatic picks the one of its shape; another device's recording takes the other.")
                }
            }
            if let problem {
                Text(problem)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .help("A photographed-looking room with your recording on its screens")
    }

    private func refresh() async {
        // What's on this Mac shows at once; the catalogue adds the rest when it answers.
        show(SceneLibrary.installed())
        show(await SceneLibrary.all())
    }

    private func show(_ list: [SceneLibrary.Shot]) {
        shots = list
        for shot in list where shot.installed && posters[shot.id] == nil {
            posters[shot.id] = NSImage(contentsOf: shot.poster)
        }
    }

    private func tile(_ shot: SceneLibrary.Shot) -> TileItem<String?> {
        let title = shot.portrait ? "\(shot.title) 9:16" : shot.title
        let help = shot.installed
            ? "\(shot.sceneTitle): \(shot.title), \(Int(shot.seconds.rounded())) s of camera move"
            : "\(shot.sceneTitle): \(shot.title). Click to download (\(ByteCountFormatter.string(fromByteCount: Int64(shot.download?.bytes ?? 0), countStyle: .file)))"
        return TileItem(String?.some(shot.id), title, help: help) {
            ZStack {
                if let img = posters[shot.id] {
                    Color.clear.overlay { Image(nsImage: img).resizable().scaledToFill() }.clipped()
                } else {
                    AsyncImage(url: shot.poster) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Color(white: 0.16)
                    }
                    .opacity(0.55)
                }
                if let done = downloading[shot.id] {
                    ProgressView(value: done)
                        .progressViewStyle(.circular)
                        .controlSize(.small)
                } else if !shot.installed {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(.white, .black.opacity(0.45))
                }
            }
        }
    }

    private func choose(_ id: String?) {
        problem = nil
        guard let id, let shot = shots.first(where: { $0.id == id }) else {
            model.scene = nil
            return
        }
        if shot.installed { use(shot); return }
        guard downloading[id] == nil else { return }
        downloading[id] = 0
        Task {
            do {
                try await SceneLibrary.download(shot) { done in
                    Task { @MainActor in if downloading[id] != nil { downloading[id] = done } }
                }
                downloading[id] = nil
                show(await SceneLibrary.all())
                if let now = shots.first(where: { $0.id == id }), now.installed { use(now) }
            } catch {
                downloading[id] = nil
                problem = "\(error)"
            }
        }
    }

    /// Plays the recordings in `shot`, in its own shape.
    private func use(_ shot: SceneLibrary.Shot) {
        model.scene = SceneChoice(id: shot.id, brightness: model.scene?.brightness ?? 0.9)
        // The scene takes the place of a desk stage built round the 3D devices.
        if model.style.stage != .none { model.style.stage = .none }
        let tall = !model.aspect.isWide(custom: model.customSize)
        if shot.portrait != tall { model.aspect = shot.portrait ? .portrait : .landscape }
    }
}

private struct NoSceneArt: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(white: 0.22), Color(white: 0.08)], startPoint: .top, endPoint: .bottom)
            Image(systemName: "rectangle.dashed")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.white.opacity(0.65))
        }
    }
}
