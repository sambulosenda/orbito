import AnimatorKit
import QuickLookThumbnailing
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
                                        .hoverCursor(.crosshair)
                                }
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .shadow(color: .black.opacity(0.25), radius: 18, y: 6)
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
                        HStack(spacing: 10) {
                            Label("Click the screen to add a tap · Esc when done", systemImage: "hand.tap")
                                .font(.callout)
                            Button("Done") { model.addingTaps = false }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                        }
                        .padding(.leading, 12)
                        .padding(.trailing, 8)
                        .padding(.vertical, 6)
                        .floatingGlass(in: Capsule())
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padding(.top, 14)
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let targeted: Bool
    @State private var showRecordTips = false

    static let welcomeURL: URL? = Bundle.main.url(forResource: "Welcome", withExtension: "mp4")

    /// The last few files opened that are still where they were.
    private var recents: [URL] {
        Array(model.recentFiles.filter { FileManager.default.fileExists(atPath: $0.path) }.prefix(6))
    }

    var body: some View {
        GeometryReader { geo in
            let split = !recents.isEmpty && geo.size.width >= 820
            ZStack {
                // Soft ambient studio glow harmonising with the welcome clip.
                RadialGradient(
                    colors: [
                        Color(red: 0.24, green: 0.26, blue: 0.56).opacity(0.16),
                        Color(red: 0.16, green: 0.17, blue: 0.28).opacity(0.06),
                        .clear,
                    ],
                    center: split ? UnitPoint(x: 0.36, y: 0.44) : UnitPoint(x: 0.5, y: 0.38),
                    startRadius: 20,
                    endRadius: min(geo.size.width, geo.size.height) * 0.65
                )
                .allowsHitTesting(false)

                ScrollView(.vertical, showsIndicators: false) {
                    Group {
                        if split {
                            HStack(alignment: .center, spacing: 28) {
                                heroColumn(centered: false)
                                    .frame(maxWidth: 480)
                                recentCard
                                    .frame(width: 316)
                            }
                            .frame(maxWidth: 840)
                        } else {
                            VStack(spacing: 24) {
                                heroColumn(centered: true)
                                    .frame(maxWidth: 490)
                                if !recents.isEmpty {
                                    recentCard
                                        .frame(maxWidth: 490)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 36)
                    .padding(.vertical, 32)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .center)
                }

                // Drop overlay floats above without shifting the layout.
                if targeted {
                    dropOverlay
                        .transition(.opacity)
                }
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: targeted)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func heroColumn(centered: Bool) -> some View {
        VStack(alignment: centered ? .center : .leading, spacing: 18) {
            heroPreview

            VStack(alignment: centered ? .center : .leading, spacing: 5) {
                Text("Start with a recording or screenshot")
                    .font(.title2.weight(.semibold))
                    .tracking(-0.2)
                Text("Drop a video, screenshot, or Orbito project anywhere to begin.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(centered ? .center : .leading)
            }

            HStack(spacing: 10) {
                Button {
                    model.chooseVideo()
                } label: {
                    Label("Choose File…", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut("o")
                .help("Open a recording, a screenshot or a project (⌘O)")

                // Recording a Simulator runs Xcode's own tool, which can't see the Simulators from
                // inside the sandbox: the App Store's copy doesn't offer it.
                if !FileAccess.sandboxed { RecordScreenButton() }

                if let sample = AppModel.sampleURL {
                    Button {
                        model.open(sample)
                    } label: {
                        Label("Try Sample", systemImage: "play.fill")
                    }
                    .help("Open a short recording that comes with the app")
                }
            }
            .controlSize(.large)

            if !model.recordingStatus.isEmpty {
                Label(model.recordingStatus, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.orange.opacity(0.9))
                    .multilineTextAlignment(centered ? .center : .leading)
            }

            HStack(spacing: 8) {
                Text("MOV · MP4 · PNG · HEIC · .orbito")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                Text("·")
                    .font(.caption)
                    .foregroundStyle(.quaternary)
                Button {
                    showRecordTips.toggle()
                } label: {
                    Label("How to record", systemImage: "questionmark.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showRecordTips, arrowEdge: .bottom) {
                    recordingTipsPopover
                }
            }
            .padding(.top, 2)
        }
    }

    @ViewBuilder
    private var heroPreview: some View {
        if let welcome = Self.welcomeURL {
            FilePreview(url: welcome)
                .frame(maxWidth: .infinity)
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.22), Color.white.opacity(0.05)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1
                        )
                }
                .shadow(color: .black.opacity(0.45), radius: 28, y: 14)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white.opacity(0.04))
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                    }
                Image(systemName: "iphone.gen3")
                    .font(.system(size: 48, weight: .light))
                    .foregroundStyle(.secondary)
                    .symbolRenderingMode(.hierarchical)
            }
            .aspectRatio(16 / 9, contentMode: .fit)
        }
    }

    private var recentCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Recent")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary.opacity(0.85))
                Spacer()
                Text("Click to open")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 10)
            .padding(.top, 2)
            .padding(.bottom, 4)

            VStack(spacing: 3) {
                ForEach(recents, id: \.self) { url in
                    RecentRow(url: url)
                }
            }
        }
        .padding(12)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(0.035))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
        }
    }

    private var dropOverlay: some View {
        ZStack {
            Color.black.opacity(0.42)
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2.5, dash: [10, 6]))
                .padding(20)
            VStack(spacing: 10) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 40, weight: .regular))
                    .foregroundStyle(Color.accentColor)
                    .symbolRenderingMode(.hierarchical)
                Text("Drop to Open")
                    .font(.title3.weight(.semibold))
                Text("Screen recording, screenshot, or Orbito project")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
            .floatingGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .materialEdge(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .allowsHitTesting(false)
    }

    private var recordingTipsPopover: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Recording your app")
                .font(.headline)
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "laptopcomputer")
                    .font(.system(size: 16))
                    .foregroundStyle(.secondary)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text("iOS Simulator").font(.callout.weight(.semibold))
                    Text(FileAccess.sandboxed
                         ? "Run your app in Simulator and choose File › Record Screen, then drag the saved clip here."
                         : "Boot a Simulator from Xcode, then click Record right here — Orbito opens the clip automatically.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "iphone")
                    .font(.system(size: 16))
                    .foregroundStyle(.secondary)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text("iPhone or iPad").font(.callout.weight(.semibold))
                    Text(FileAccess.sandboxed
                         ? "Start Screen Recording from Control Centre, then AirDrop the video or screenshot to this Mac."
                         : "Connect it with a cable and unlock it (tap Trust the first time), then click Record right here. Or start Screen Recording from Control Centre and AirDrop the video to this Mac.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
        .frame(width: 310)
    }
}

/// Records a running Simulator or an iPhone on a cable: a button for the one there is, a menu
/// when there are several, and a way to stop while it records. With none it says what to do.
struct RecordScreenButton: View {
    @Environment(AppModel.self) private var model
    /// In the toolbar: "Record" and "Stop", the device named in the help.
    var compact = false

    var body: some View {
        let sources = model.recordingSources
        Group {
            if let recording = model.screenRecording {
                Button {
                    model.stopRecording()
                } label: {
                    HStack(spacing: 6) {
                        Circle().fill(.red).frame(width: 9, height: 9)
                        if let from = model.recordingStarted {
                            Text(from, style: .timer).monospacedDigit()
                        }
                        Text(compact ? "Stop" : "Stop and Open")
                    }
                }
                .keyboardShortcut(".", modifiers: .command)
                .help("Stop recording \(recording.deviceName) and open the video (⌘., or ⌘⇧2 from any app)")
            } else if model.startingRecording {
                Button("Starting…") {}.disabled(true)
            } else if sources.count > 1 || !MacWindowRecorder.allowed {
                Menu {
                    RecordingSourceItems(sources: sources)
                } label: {
                    HStack(spacing: 6) {
                        if sources.isEmpty {
                            Image(systemName: "record.circle")
                        } else {
                            Circle().fill(.green).frame(width: 7, height: 7)
                        }
                        Text("Record")
                    }
                }
                .fixedSize()
                .help("Record a running Simulator, an iPhone or iPad on a cable, or a window on this Mac")
            } else {
                Button {
                    if let source = sources.first { model.record(source) }
                } label: {
                    HStack(spacing: 6) {
                        if !sources.isEmpty {
                            Circle().fill(.green).frame(width: 7, height: 7)
                        } else {
                            Image(systemName: "record.circle")
                        }
                        Text(compact ? "Record" : sources.first.map { "Record \($0.kind)" } ?? "Record")
                    }
                }
                .disabled(sources.isEmpty)
                .help(sources.first.map { "Record the screen of \($0.name)" }
                      ?? "Nothing to record yet. Open a Simulator from Xcode, or connect your iPhone or iPad with a cable and unlock it.")
            }
        }
        .onAppear { model.refreshRecordingSources() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if model.screenRecording == nil { model.refreshRecordingSources() }
        }
    }
}

/// The Simulators, the iPhones and iPads on a cable, then this Mac's windows, as menu items that
/// start recording.
struct RecordingSourceItems: View {
    @Environment(AppModel.self) private var model
    let sources: [RecordingSource]
    /// Mac windows: shortcuts pressed are shown as keycaps (MacWindowRecording.recordsShortcuts).
    @AppStorage("recordKeyboardShortcuts") private var shortcuts = false

    var body: some View {
        let simulators = sources.filter { if case .simulator = $0 { true } else { false } }
        let devices = sources.filter { if case .device = $0 { true } else { false } }
        let windows = sources.filter { if case .window = $0 { true } else { false } }
        if !simulators.isEmpty {
            Section("Simulators") {
                ForEach(simulators) { source in Button(source.name) { model.record(source) } }
            }
        }
        if !devices.isEmpty {
            Section("Connected by Cable") {
                ForEach(devices) { source in Button(source.name) { model.record(source) } }
            }
        }
        Section("This Mac") {
            if !MacWindowRecorder.allowed {
                Button("Mac Window…") { model.askToRecordWindows() }
            } else if windows.isEmpty {
                Button("No Windows Open") {}.disabled(true)
            } else {
                Menu("Mac Window") {
                    ForEach(windows) { source in Button(source.name) { model.record(source) } }
                }
            }
            if MacWindowRecorder.allowed {
                // Seeing keys pressed in another app takes Accessibility: asked for when turned on.
                Toggle("Show Keyboard Shortcuts", isOn: Binding(get: { shortcuts }, set: { on in
                    shortcuts = on
                    if on, !AXIsProcessTrusted() {
                        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
                    }
                }))
                .help("Shows the shortcuts pressed in a recorded Mac window (⌘K, ↩) as keycaps. Never what's typed.")
            }
        }
    }
}

/// Generates and caches small thumbnails for recent recordings and screenshots.
@MainActor
private enum RecentThumbCache {
    private static var images: [URL: NSImage] = [:]

    static func cached(_ url: URL) -> NSImage? { images[url] }

    static func load(_ url: URL) async -> NSImage? {
        if let hit = images[url] { return hit }
        guard !AppModel.isProject(url) else { return nil }
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: 96, height: 64),
            scale: 2,
            representationTypes: .thumbnail
        )
        guard let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) else {
            return nil
        }
        let img = rep.nsImage
        images[url] = img
        return img
    }
}

/// A recently opened recording or project in the empty window: thumbnail, name, kind & folder.
private struct RecentRow: View {
    @Environment(AppModel.self) private var model
    let url: URL
    @State private var hovering = false
    @State private var thumb: NSImage?

    private var kindLabel: String {
        if AppModel.isProject(url) { return "Project" }
        let type = UTType(filenameExtension: url.pathExtension)
        if type?.conforms(to: .image) == true { return "Screenshot" }
        return "Recording"
    }

    private var fallbackSymbol: String {
        if AppModel.isProject(url) { return "cube.transparent" }
        let type = UTType(filenameExtension: url.pathExtension)
        if type?.conforms(to: .image) == true { return "photo" }
        return "film"
    }

    var body: some View {
        Button {
            model.open(url)
        } label: {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(AppModel.isProject(url) ? Color.accentColor.opacity(0.16) : Color.white.opacity(0.06))
                    if let thumb {
                        Image(nsImage: thumb)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 44, height: 30)
                            .clipped()
                    } else {
                        Image(systemName: fallbackSymbol)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(AppModel.isProject(url) ? Color.accentColor : .secondary)
                    }
                }
                .frame(width: 44, height: 30)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.1), lineWidth: 0.75)
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(url.deletingPathExtension().lastPathComponent)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("\(kindLabel) · \(url.deletingLastPathComponent().lastPathComponent)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .opacity(hovering ? 1 : 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.white.opacity(hovering ? 0.08 : 0))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .task(id: url) {
            if let hit = RecentThumbCache.cached(url) {
                thumb = hit
            } else {
                thumb = await RecentThumbCache.load(url)
            }
        }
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
            .hoverCursor(.crosshair)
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
