import AnimatorKit
import SwiftUI
import UniformTypeIdentifiers

struct CanvasView: View {
    @Environment(AppModel.self) private var model
    private let preview: PreviewController
    /// Style mode shows the canvas on its own; Edit mode adds the timeline under it.
    private let showsTimeline: Bool
    @State private var dropTargeted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The preview is owned by the model; observe it directly for its per-frame state.
    init(preview: PreviewController, showsTimeline: Bool = true) {
        self.preview = preview
        self.showsTimeline = showsTimeline
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                // A dark neutral stage in both appearances, like a viewer in a video editor.
                Color(white: 0.13)
                    .contentShape(Rectangle())
                    .onTapGesture { model.select(nil) } // click empty stage: deselect
                if model.input == nil {
                    EmptyCanvas(targeted: dropTargeted)
                } else {
                    PreviewView(controller: preview)
                        // The picture's own name and value. (On the whole stack they would also
                        // rename everything laid over it: the title bar's buttons, titles, areas.)
                        .accessibilityElement()
                        .accessibilityLabel("Preview")
                        .modifier(PlayheadAccessibilityValue(preview: preview, prefix: model.currentPreset.title))
                        .aspectRatio(CGFloat(preview.width) / CGFloat(preview.height), contentMode: .fit)
                        .overlay {
                            if model.drawingZoom || model.drawingCensor {
                                ZoomAreaDrawer()
                            } else if !model.addingTaps {
                                ZStack {
                                    if model.posingCamera {
                                        CanvasCamera(preview: preview)
                                    } else {
                                        CanvasDevice(preview: preview)
                                    }
                                    CanvasTitles(preview: preview)
                                    CanvasAreas(preview: preview)
                                }
                            }
                        }
                        .overlay {
                            if model.addingTaps {
                                GeometryReader { geo in
                                    Color.clear
                                        .contentShape(Rectangle())
                                        .onTapGesture(coordinateSpace: .local) { p in
                                            model.addTap(previewX: p.x / geo.size.width, previewY: p.y / geo.size.height)
                                        }
                                        .onHover { inside in
                                            if inside { NSCursor.crosshair.push() } else { NSCursor.pop() }
                                        }
                                }
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .shadow(color: .black.opacity(0.25), radius: 18, y: 6)
                        // Outside the clip, so a wide bar can overhang a narrow (vertical) frame.
                        .overlay { FloatingToolbar(preview: preview) }
                        .overlay {
                            if model.showSafeZones { SafeZones(aspect: model.aspect) }
                        }
                        .padding(20)
                        // Changing format reshapes the canvas rather than jumping.
                        .animation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.86), value: model.aspect)
                    if let error = preview.error {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.callout)
                            .padding(10)
                            .floatingGlass(in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .frame(maxHeight: .infinity, alignment: .top)
                            .padding(.top, 16)
                    }
                    if model.drawingZoom || model.drawingCensor {
                        Label(model.drawingCensor ? "Drag over what to blur · Esc to cancel"
                                                  : "Drag over the screen to choose the area to zoom to · Esc to cancel",
                              systemImage: model.drawingCensor ? "eye.slash" : "plus.viewfinder")
                            .font(.callout)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .floatingGlass(in: Capsule())
                            .frame(maxHeight: .infinity, alignment: .top)
                            .padding(.top, 14)
                            .allowsHitTesting(false)
                    }
                    if model.addingTaps {
                        Label("Click the screen to add a tap at the playhead", systemImage: "hand.tap")
                            .font(.callout)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .floatingGlass(in: Capsule())
                            .frame(maxHeight: .infinity, alignment: .top)
                            .padding(.top, 14)
                            .allowsHitTesting(false)
                    }
                    if dropTargeted {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
                            .padding(12)
                    }
                }
            }
            .environment(\.colorScheme, .dark)
            .dropDestination(for: URL.self) { urls, _ in
                // A saved project opens, as it does from Finder. Once the drop is over: opening
                // may ask about unsaved changes, and the drag must not be kept waiting on that.
                if let project = urls.first(where: AppModel.isProject) {
                    DispatchQueue.main.async { model.open(project) }
                    return true
                }
                // No project: open the first one. Otherwise add to it (File > Open replaces).
                guard model.input == nil else { return model.importFiles(urls) }
                guard let url = urls.first(where: {
                    let type = UTType(filenameExtension: $0.pathExtension)
                    return (type?.conforms(to: .movie) ?? false) || (type?.conforms(to: .image) ?? false)
                }) else { return false }
                model.open(url)
                return true
            } isTargeted: { dropTargeted = $0 }

            if model.input != nil && showsTimeline {
                TimelinePanel(preview: preview)
            } else if model.input != nil {
                // Style and Share have no timeline: a way to play and to look through the video.
                PlaybackBar(preview: preview)
            }
        }
    }
}

struct EmptyCanvas: View {
    @Environment(AppModel.self) private var model
    let targeted: Bool

    static let welcomeURL: URL? = Bundle.main.url(forResource: "Welcome", withExtension: "mp4")

    /// The last few files opened that are still where they were.
    private var recents: [URL] {
        Array(model.recentFiles.filter { FileManager.default.fileExists(atPath: $0.path) }.prefix(5))
    }

    var body: some View {
        VStack(spacing: 16) {
            // What a recording becomes, playing, before one is opened: the first thing seen is the
            // result, not a description of it. While a file is held over the window, and in a
            // build without the clip, the drop mark shows instead.
            if let welcome = Self.welcomeURL, !targeted {
                FilePreview(url: welcome)
                    .frame(width: 352, height: 198)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.1)) }
                    .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(targeted ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.04))
                        .frame(width: 112, height: 112)
                    Image(systemName: targeted ? "arrow.down.circle.fill" : "iphone.gen3")
                        .font(.system(size: 46, weight: .light))
                        .foregroundStyle(targeted ? Color.accentColor : .secondary)
                        .symbolRenderingMode(.hierarchical)
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            VStack(spacing: 6) {
                Text("Drop a Screen Recording or Screenshot")
                    .font(.title2.weight(.semibold))
                Text("A video (MOV, MP4) or screenshot (PNG, JPEG, HEIC) from your iPhone,\niPad or Simulator becomes a device demo you can export in seconds.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            HStack(spacing: 10) {
                Button("Choose File…") { model.chooseVideo() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut("o")
                    .help("Open a recording, a screenshot or a project (⌘O)")
                // Recording a Simulator runs Xcode's own tool, which can't see the Simulators from
                // inside the sandbox: the App Store's copy doesn't offer it.
                if !FileAccess.sandboxed { RecordSimulatorButton() }
                if let sample = AppModel.sampleURL {
                    Button("Try the Sample") { model.open(sample) }
                        .help("Open a short recording that comes with the app")
                }
            }
            .controlSize(.large)
            if !model.recordingStatus.isEmpty {
                Label(model.recordingStatus, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 460)
            }
            Text(FileAccess.sandboxed
                 ? "Nothing to drop yet? Record your app in a Simulator (File > Record Screen there). On iPhone, add Screen Recording\nto Control Centre, record, then AirDrop the video to this Mac."
                 : "Nothing to drop yet? Run your app in a Simulator and record it here. On iPhone, add Screen Recording\nto Control Centre, record, then AirDrop the video to this Mac.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if !recents.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Recent").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .padding(.leading, 8).padding(.bottom, 2)
                    ForEach(recents, id: \.self) { url in RecentRow(url: url) }
                }
                .frame(width: 340)
                .padding(.top, 8)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(targeted ? Color.accentColor : Color.secondary.opacity(0.35),
                              style: StrokeStyle(lineWidth: targeted ? 2.5 : 1.5, dash: [8, 6]))
                .padding(24)
        }
        .animation(.snappy(duration: 0.2), value: targeted)
        .accessibilityElement(children: .contain)
    }
}

/// Records a running Simulator: a button for the one that's running, a menu when there are
/// several, and a way to stop while it records. With none running it says what to do.
struct RecordSimulatorButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if let recording = model.simulatorRecording {
                Button {
                    model.stopRecording()
                } label: {
                    HStack(spacing: 6) {
                        Circle().fill(.red).frame(width: 9, height: 9)
                        if let from = model.recordingStarted {
                            Text(from, style: .timer).monospacedDigit()
                        }
                        Text("Stop and Open")
                    }
                }
                .keyboardShortcut(".", modifiers: .command)
                .help("Stop recording \(recording.device.name) and open the video (⌘.)")
            } else if model.startingRecording {
                Button("Starting…") {}.disabled(true)
            } else if model.simulators.count > 1 {
                Menu {
                    ForEach(model.simulators) { device in
                        Button(device.name) { model.recordSimulator(device) }
                    }
                } label: {
                    Label("Record Simulator", systemImage: "record.circle")
                }
                .fixedSize()
                .help("Record the screen of a running Simulator")
            } else {
                Button {
                    if let device = model.simulators.first { model.recordSimulator(device) }
                } label: {
                    Label("Record Simulator", systemImage: "record.circle")
                }
                .disabled(model.simulators.isEmpty)
                .help(model.simulators.first.map { "Record the screen of \($0.name)" }
                      ?? "No Simulator is running. Open one from Xcode (or the Simulator app) and launch your app.")
            }
        }
        .onAppear { model.refreshSimulators() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if model.simulatorRecording == nil { model.refreshSimulators() }
        }
    }
}

/// A recently opened recording or project in the empty window: its name and folder; click to open.
private struct RecentRow: View {
    @Environment(AppModel.self) private var model
    let url: URL
    @State private var hovering = false

    var body: some View {
        Button {
            model.open(url)
        } label: {
            HStack(spacing: 8) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable().frame(width: 18, height: 18)
                    .accessibilityHidden(true)
                Text(url.deletingPathExtension().lastPathComponent).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                Text(url.deletingLastPathComponent().lastPathComponent)
                    .foregroundStyle(.secondary).lineLimit(1)
            }
            .font(.callout)
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(hovering ? 0.08 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(url.path)
        .accessibilityLabel("Open \(url.lastPathComponent)")
    }
}

/// Drag to draw the rectangle a Zoom to Area move frames.
struct ZoomAreaDrawer: View {
    @Environment(AppModel.self) private var model
    @State private var from: CGPoint?
    @State private var to: CGPoint?

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Color.black.opacity(0.18)
                if let a = from, let b = to {
                    let r = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
                    Rectangle()
                        .fill(Color.accentColor.opacity(0.15))
                        .overlay { Rectangle().strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6, 4])) }
                        .frame(width: r.width, height: r.height)
                        .offset(x: r.minX, y: r.minY)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 2)
                .onChanged { v in
                    if from == nil { from = v.startLocation }
                    to = v.location
                }
                .onEnded { v in
                    let size = geo.size
                    model.finishZoomArea(from: CGPoint(x: v.startLocation.x / size.width, y: v.startLocation.y / size.height),
                                         to: CGPoint(x: v.location.x / size.width, y: v.location.y / size.height))
                    from = nil
                    to = nil
                })
            .onHover { inside in
                if inside { NSCursor.crosshair.push() } else { NSCursor.pop() }
            }
            .onExitCommand {
                model.drawingZoom = false
                model.drawingCensor = false
            }
        }
    }
}

/// Where social apps draw their own interface over a vertical video (about the top 10% and
/// bottom 20%), so titles placed there get covered.
struct SafeZones: View {
    let aspect: OutputAspect

    /// The covered parts of a video of this format, as fractions of its height.
    static func bands(_ aspect: OutputAspect) -> (top: CGFloat, bottom: CGFloat) {
        aspect == .portrait || aspect == .social ? (0.10, 0.20) : (0.06, 0.08)
    }

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            let vertical = aspect == .portrait || aspect == .social
            let bands = Self.bands(aspect)
            VStack(spacing: 0) {
                band("Platform UI").frame(height: h * bands.top)
                Spacer(minLength: 0)
                band(vertical ? "Captions and buttons" : "Platform UI").frame(height: h * bands.bottom)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func band(_ label: String) -> some View {
        ZStack {
            Rectangle().fill(Color.red.opacity(0.14))
            Rectangle().strokeBorder(Color.red.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            Text(label).font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
        }
    }
}

extension AppModel {
    /// The covered part of a 9:16 video that a title reaches into.
    enum CoveredBand {
        case top, bottom

        var explanation: String {
            switch self {
            case .top: return "Reels, TikTok and Shorts draw their own interface over the top of a 9:16 video. Part of this title is under it."
            case .bottom: return "Reels, TikTok and Shorts put captions and buttons over the bottom of a 9:16 video. Part of this title is under them."
            }
        }
    }

    /// Only for 9:16, the format those apps play full screen. (A title in the 3D scene moves
    /// with the camera, so where it ends up isn't known from its position.)
    func coveredBand(of title: Title) -> CoveredBand? {
        guard aspect == .portrait, title.depth != .scene,
              !title.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let (top, bottom) = titleEdges(title)
        let bands = SafeZones.bands(aspect)
        if top < bands.top - 0.004 { return .top }
        if bottom > 1 - bands.bottom + 0.004 { return .bottom }
        return nil
    }

    /// Moves a title down or up until it is just inside the part that stays visible.
    func moveClear(_ id: UUID) {
        guard let i = titles.firstIndex(where: { $0.id == id }), let band = coveredBand(of: titles[i]) else { return }
        let (top, bottom) = titleEdges(titles[i])
        let half = (bottom - top) / 2, bands = SafeZones.bands(aspect), margin: CGFloat = 0.01
        switch band {
        case .top: titles[i].y = Float(bands.top + margin + half)
        case .bottom: titles[i].y = Float(1 - bands.bottom - margin - half)
        }
    }

    /// The top and bottom of a title's box, as fractions of the frame's height (0 at the top).
    private func titleEdges(_ title: Title) -> (top: CGFloat, bottom: CGFloat) {
        let size = aspect.size(.hd1080)
        let box = TitleRenderer.box(title, frame: CGSize(width: size.width, height: size.height))
        return (CGFloat(title.y) - box.height / 2, CGFloat(title.y) + box.height / 2)
    }
}

/// Play, a scrubber and the time, under the canvas where there is no timeline (Style and Share).
/// The scrubber and the time draw themselves (see PlayheadViews): nothing here changes per frame.
struct PlaybackBar: View {
    let preview: PreviewController

    var body: some View {
        HStack(spacing: 12) {
            Button { preview.togglePlay() } label: {
                Image(systemName: preview.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(.primary.opacity(0.1)))
                    .contentShape(Circle())
            }
            .buttonStyle(.borderless)
            .help(preview.isPlaying ? "Pause (Space)" : "Play (Space)")
            .accessibilityLabel(preview.isPlaying ? "Pause" : "Play")
            Scrubber(preview: preview)
            TimeReadout(preview: preview)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 20)
        .padding(.bottom, 10)
        .background(Color(white: 0.13))
        .environment(\.colorScheme, .dark)
    }
}
