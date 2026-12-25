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
        GeometryReader { col in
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
                                    // A rendered scene has no device to move and no camera to pose.
                                    if model.scene == nil {
                                        if model.posingCamera {
                                            CanvasCamera(preview: preview)
                                        } else {
                                            CanvasDevice(preview: preview)
                                        }
                                    }
                                    CanvasTitles(preview: preview)
                                    if model.scene == nil { CanvasAreas(preview: preview) }
                                }
                            }
                        }
                        .overlay {
                            if model.pickingFocus {
                                GeometryReader { geo in
                                    Color.clear
                                        .contentShape(Rectangle())
                                        .onTapGesture(coordinateSpace: .local) { p in
                                            model.focus(at: preview, x: p.x / geo.size.width, y: p.y / geo.size.height)
                                        }
                                        .hoverCursor(.crosshair)
                                        .help("Click what should be sharp")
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
                        .overlay {
                            if model.notes.picking || model.notes.spot != nil { NotePointer() }
                        }
                        // A reply's picture pointed at in the Notes tab, in place of the preview.
                        .overlay {
                            if let peek = model.notes.peek {
                                Image(decorative: peek.image, scale: 1)
                                    .resizable()
                                    .overlay(alignment: .topLeading) {
                                        Text(peek.label)
                                            .font(.system(size: 12, weight: .semibold))
                                            .padding(.horizontal, 9).padding(.vertical, 5)
                                            .background(Capsule().fill(.black.opacity(0.6)))
                                            .foregroundStyle(.white)
                                            .padding(10)
                                    }
                                    .allowsHitTesting(false)
                                    .transition(.opacity)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .contextMenu {
                            Button("Copy Snapshot") { model.copySnapshot() }
                        }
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
                    if preview.error == nil {
                        DeskRoomNote()
                            .frame(maxHeight: .infinity, alignment: .top)
                            .padding(.top, 14)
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
                    if model.notes.picking {
                        HStack(spacing: 10) {
                            Label("Click what the note is about", systemImage: "scope")
                                .font(.callout)
                            Button("Cancel") { model.notes.picking = false }
                                .controlSize(.small)
                        }
                        .padding(.leading, 12)
                        .padding(.trailing, 8)
                        .padding(.vertical, 6)
                        .floatingGlass(in: Capsule())
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padding(.top, 14)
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
                TimelinePanel(preview: preview, available: col.size.height)
                    .zIndex(1)
            } else if model.input != nil {
                // Style and Share have no timeline: a way to play and to look through the video.
                PlaybackBar(preview: preview)
            }
        }
        .frame(width: col.size.width, height: col.size.height)
        }
    }
}

struct EmptyCanvas: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let targeted: Bool
    @State private var showRecordTips = false

    @Environment(ZeroTouchRun.self) private var run

    /// As Matte's empty project: the editor round it, and in the middle one dashed card to drop a
    /// recording on, with the two ways to get one; under it, an app Bezelcut can play by itself.
    var body: some View {
        ZStack {
          EmptyStage()
          VStack(spacing: 0) {
            VStack(spacing: 10) {
                Image(systemName: "plus.rectangle.on.rectangle")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text("Start with a recording")
                    .font(.title3.weight(.bold))
                    .padding(.top, 4)
                Text("Drop a video, screenshot or project here, or record a Simulator, an iPhone or a Mac window.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
                HStack(spacing: 8) {
                    Button("Import a File…") { model.chooseVideo() }
                    if !FileAccess.sandboxed { RecordScreenButton() }
                }
                .controlSize(.large)
                .padding(.top, 8)
                if !model.recordingStatus.isEmpty {
                    Label(model.recordingStatus, systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(.orange.opacity(0.9))
                        .multilineTextAlignment(.center)
                }
                HStack(spacing: 4) {
                    if let sample = AppModel.sampleURL {
                        Text("New here?").foregroundStyle(.tertiary)
                        Button("Open the sample project") { model.open(sample) }.buttonStyle(.link)
                        Text("·").foregroundStyle(.quaternary)
                    }
                    Button("How to record") { showRecordTips.toggle() }
                        .buttonStyle(.link)
                        .popover(isPresented: $showRecordTips, arrowEdge: .bottom) { recordingTipsPopover }
                }
                .font(.caption)
                .padding(.top, 10)
            }
            .padding(.horizontal, 40)
            .padding(.vertical, 36)
            .frame(width: 560)
            .background {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    // Solid enough to read over the look shown behind it.
                    .fill(Color(white: 0.1).opacity(targeted ? 0 : 0.9))
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.white.opacity(targeted ? 0 : 0.22), style: StrokeStyle(lineWidth: 1.5, dash: [7, 5]))
            }
                if !run.choices.isEmpty, !FileAccess.sandboxed { madeForYou(run.spotted) }
          }
          .padding(32)
          .frame(maxWidth: .infinity, maxHeight: .infinity)

            if targeted {
                dropOverlay
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: targeted)
        .accessibilityElement(children: .contain)
        .onAppear { run.look() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in run.look() }
    }

    /// "Unwalked is open on iPhone 18 Pro" with the button that has Bezelcut make its videos.
    private func madeForYou(_ spotted: SpottedApp?) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "iphone")
                .font(.system(size: 18))
                .foregroundStyle(.secondary)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.black.opacity(0.3)))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                if run.choices.count > 1 && !run.busy {
                    SpottedMenu().font(.callout.weight(.semibold))
                } else {
                    HStack(spacing: 6) {
                        Text(spotted.map { "\($0.app.name) is open on \($0.device.name)" } ?? "").font(.callout.weight(.semibold))
                        BetaTag()
                    }
                }
                Text(run.status.flatMap { run.busy || run.failed ? $0 : nil } ?? "Bezelcut can play it and make the videos for you")
                    .font(.caption)
                    .foregroundStyle(run.failed ? Color.orange : .secondary)
                    .lineLimit(2)
                    .frame(maxWidth: 300, alignment: .leading)
            }
            Button {
                run.start()
            } label: {
                if run.busy { ProgressView().controlSize(.small).padding(.horizontal, 30) } else { Text("Make Videos of It").fontWeight(.semibold) }
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
            .disabled(run.busy || spotted == nil)
            .help("Bezelcut plays \(spotted?.app.name ?? "the app") by itself (it never buys, signs in, deletes or saves), records it and makes a reel, an App Store preview and a website video.")
        }
        .padding(.vertical, 10)
        .padding(.leading, 12)
        .padding(.trailing, 10)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(white: 0.1).opacity(0.9))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color(red: 0.33, green: 0.35, blue: 0.9).opacity(0.6), lineWidth: 1)
        }
        .padding(.top, 20)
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
                Text("Screen recording, screenshot, or Bezelcut project")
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
                         : "Boot a Simulator from Xcode, then click Record right here — Bezelcut opens the clip automatically.")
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
            } else if !sources.contains(where: \.isDevice) {
                // Only this Mac to record: straight to pointing at a window.
                Button {
                    model.pickWindowToRecord()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "record.circle")
                        Text("Record")
                    }
                }
                .help("Record a window or the whole screen: click Record, then click what to record (⌘⇧R)")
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
    /// Leaves out this Mac (the File menu has its own items for it).
    var devicesOnly = false
    /// Mac windows: shortcuts pressed are shown as keycaps (MacWindowRecording.recordsShortcuts).
    @AppStorage("recordKeyboardShortcuts") private var shortcuts = false
    /// And when something was typed, for hands to type along (MacWindowRecording.recordsTyping).
    @AppStorage("recordTypingTimes") private var typing = false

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
        if !devicesOnly { Section("This Mac") {
            Button("Window or Screen…") { model.pickWindowToRecord() }
                .help("Click a window to record it, or press Space for the whole screen")
            if MacWindowRecorder.allowed, windows.isEmpty {
                Button("No Windows Open") {}.disabled(true)
            } else if MacWindowRecorder.allowed {
                Menu("Mac Window") {
                    ForEach(windows) { source in Button(source.name) { model.record(source) } }
                }
            }
            if MacWindowRecorder.allowed {
                // Seeing keys pressed in another app takes Accessibility: asked for when turned on.
                Toggle("Show Keyboard Shortcuts", isOn: seeingKeys($shortcuts))
                .help("Shows the shortcuts pressed in a recorded Mac window (⌘K, ↩) as keycaps. Never what's typed.")
                Toggle("Let Hands Type Along", isOn: seeingKeys($typing))
                    .help("Notes when something is typed in a recorded Mac window, to the half second, so hands on a 3D laptop can type along. Never what, or how many keys, and nothing in a password field.")
            }
        } }
    }

    /// A setting that needs the keys pressed in other apps, which takes Accessibility.
    private func seeingKeys(_ setting: Binding<Bool>) -> Binding<Bool> {
        Binding(get: { setting.wrappedValue }, set: { on in
            setting.wrappedValue = on
            if on, !AXIsProcessTrusted() {
                _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
            }
        })
    }
}

/// Generates and caches small thumbnails for recent recordings and screenshots.
@MainActor
enum RecentThumbCache {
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
        let vertical = aspect == .portrait || aspect == .social || aspect == .portrait34 || aspect == .portrait23
        return vertical ? (0.10, 0.20) : (0.06, 0.08)
    }

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            let vertical = aspect == .portrait || aspect == .social || aspect == .portrait34 || aspect == .portrait23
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
            TimeReadout(preview: preview, output: true)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 20)
        .padding(.bottom, 10)
        .background(Color(white: 0.13))
        .environment(\.colorScheme, .dark)
    }
}

/// Before there's a recording, the stage shows the background chosen for it (its colours,
/// pattern, moving orbs or light, grain) in the format the recording will open with. No phone:
/// a stand-in screen under the drop card only looks broken.
struct EmptyStage: View {
    @Environment(AppModel.self) private var model
    @State private var image: CGImage?

    private var palette: [Rgb] {
        switch model.background {
        case .gradient(let top, let bottom): return [top, bottom]
        case .solid(let c): return [c, c]
        default: return []
        }
    }

    private var size: (width: Int, height: Int) {
        let (w, h) = model.aspect.size(.hd1080, custom: model.customSize)
        let scale = 900.0 / Double(max(w, h))
        return (Int(Double(w) * scale), Int(Double(h) * scale))
    }

    var body: some View {
        let key = "\(model.style)|\(model.aspect)|\(model.customSize)|\(palette)"
        // (A Color, not a Group: an empty Group has no view for the task to run on.)
        ZStack {
            Color.clear
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .padding(28)
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: key) {
            // Coalesces a slider being dragged.
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            let (w, h) = size
            let renderer = ThumbnailRenderer(width: w, height: h)
            // The device moved out of the frame, with nothing it casts.
            var style = model.style
            style.deviceX = 40
            style.shadowOpacity = 0
            style.reflection = 0
            renderer.configure(poster: nil, palette: palette, style: style)
            withAnimation(.easeOut(duration: 0.2)) { image = renderer.image(.static, at: 2, cached: false) }
        }
    }
}
