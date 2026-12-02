import AnimatorKit
import SwiftUI

/// The toolbar's primary action: glass-prominent on macOS 26+, bordered-prominent before.
struct ProminentToolbarButton: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.buttonStyle(.glassProminent)
        } else {
            content.buttonStyle(.borderedProminent)
        }
    }
}

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        @Bindable var model = model
        Group {
            if model.mode == .style && model.input != nil {
                StyleMode(preview: model.preview)
            } else if model.mode == .share && model.input != nil {
                ShareMode(preview: model.preview)
            } else {
                CanvasView(preview: model.preview)
                    .overlay(alignment: .topLeading) { if model.input != nil { StyleChip() } }
                    .overlay(alignment: .top) { LivePreviewBadge() }
                    .modifier(SelectionKeys())
                    // Only with a video open: the start screen has nothing to inspect, and its
                    // toolbar has no button to close the inspector with.
                    .inspector(isPresented: Binding(get: { model.input != nil && model.showInspector },
                                                    set: { model.showInspector = $0 })) {
                        InspectorView(preview: model.preview)
                            .inspectorColumnWidth(min: 320, ideal: 340, max: 420)
                    }
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: model.mode)
        .overlay(alignment: .top) {
            // (The screenshot harness pastes the preview frame on top of everything, so this
            // can't be checked there; in the app it draws over the canvas like the toolbar.)
            if model.showCommands {
                ZStack(alignment: .top) {
                    Color.black.opacity(0.18)
                        .contentShape(Rectangle())
                        .onTapGesture { model.showCommands = false }
                    CommandPalette()
                        .padding(.top, 70)
                }
                .transition(.opacity)
            }
        }

        // The title is the document's (its name, file icon and Edited mark): a navigationTitle
        // here would overwrite it whenever it changed.
        .navigationSubtitle(subtitle)
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 12) {
                // The start screen shows only what can be done there: no modes until there's a video.
                if model.input != nil { ModeSwitcher() }
                // A recording started with a project open is stopped from here.
                if model.screenRecording != nil, model.input != nil { RecordScreenButton() }
                if let a = model.activity {
                    HStack(spacing: 8) {
                        if let p = a.progress {
                            ProgressView(value: p).frame(width: 90)
                        } else {
                            ProgressView().controlSize(.small)
                        }
                        Text(a.title + "…").font(.callout).foregroundStyle(.secondary)
                        Button {
                            model.cancelActivity()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .help("Stop")
                        .accessibilityLabel("Stop \(a.title)")
                    }
                    .padding(.horizontal, 10)
                    .accessibilityElement(children: .contain)
                } else if let done = model.directedSummary {
                    // What opening the recording (or Polish Whole Video) did on its own, with a way back.
                    HStack(spacing: 8) {
                        // (A Label in a toolbar shows only its icon.)
                        Image(systemName: "sparkles").foregroundStyle(.secondary).accessibilityHidden(true)
                        // Narrow enough that Make It for Me and Export stay in the toolbar.
                        Text(done).font(.callout).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.tail)
                            .frame(maxWidth: 260, alignment: .leading)
                            .help(done)
                        if let issues = model.polishIssues {
                            if !issues.isEmpty { ReviewIssuesButton(issues: issues) }
                        } else {
                            Button("Polish") { model.switchMode(to: .edit); model.polishWholeVideo() }
                                .buttonStyle(.borderless)
                                .disabled(!model.canPolish)
                                .help("Polish Whole Video: direct the camera, then cut where nothing happens and make every title readable")
                        }
                        if model.summaryUndoable {
                            Button("Undo") { model.undoFirstPass() }
                                .buttonStyle(.borderless)
                                .help(model.summaryUndoHelp ?? "Bring back the plain recording: no trims, zooms or exit")
                        }
                        Button {
                            model.dismissDirectedSummary()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .help("Hide")
                        .accessibilityLabel("Hide this message")
                    }
                    .padding(.horizontal, 10)
                    .accessibilityElement(children: .contain)
                }
                }
            }
            ToolbarItem(placement: .primaryAction) {
                if model.input != nil { ImportMenu() }
            }
            // Each control on its own glass, with the system's gap between them: without the
            // spacers the toolbar packs them edge to edge.
            if #available(macOS 26.0, *) { ToolbarSpacer(.fixed, placement: .primaryAction) }
            ToolbarItem(placement: .primaryAction) {
                if model.input != nil && model.mode != .share { FormatMenu() }
            }
            ToolbarItem(placement: .primaryAction) {
                if model.input != nil && model.mode == .edit {
                    Button {
                        model.showInspector.toggle()
                    } label: {
                        Label(model.showInspector ? "Hide Inspector" : "Show Inspector", systemImage: "sidebar.trailing")
                    }
                    .help("Show or hide the Edit inspector: crop, privacy scan, taps, audio and keyframes (⌥⌘I)")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                ExportStatusItem()
            }
            if #available(macOS 26.0, *) { ToolbarSpacer(.fixed, placement: .primaryAction) }
            ToolbarItem(placement: .primaryAction) {
                if model.mode != .share && model.input != nil {
                    Button {
                        model.showMakeVideo = true
                    } label: {
                        Label("Make It for Me", systemImage: "wand.and.sparkles")
                            .labelStyle(.titleAndIcon)
                    }
                    .disabled(!model.canPolish)
                    .help("A finished video for where it's going: the best part, styled, directed, polished and exported (⇧⌘M)")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                if model.mode != .share && model.input != nil {
                Button {
                    model.switchMode(to: .share)
                } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                        .labelStyle(.titleAndIcon)
                }
                .modifier(ProminentToolbarButton())
                .tint(.accentColor)
                .help("Choose where it's going and export (⌘E)")
                }
            }
        }
        .sheet(isPresented: $model.showExport) {
            ExportSheet().environment(model)
        }
        .sheet(isPresented: $model.showMakeVideo) {
            MakeVideoSheet().environment(model)
        }
        .task {
            // Once per window: this task starts again whenever the window's content is rebuilt.
            // (What a launch opens is the app delegate's; the harness has one window.)
            guard !model.startedUp else { return }
            model.startedUp = true
            await ShotScript.runIfRequested(model)
        }
    }

    private var subtitle: String {
        guard model.input != nil else { return "No video" }
        return model.videoSummary.isEmpty ? "Loading…" : model.videoSummary
    }

    /// The file named among the launch arguments: the first that is neither a `-Key` nor the
    /// value after one (`-NSRequiresAquaSystemAppearance YES` names no file). It need not
    /// exist: opening it is what says so.
    static func launchPath(_ arguments: some Sequence<String>) -> String? {
        var afterKey = false
        for argument in arguments {
            if argument.hasPrefix("-") {
                afterKey = true
            } else if afterKey {
                afterKey = false
            } else {
                return argument
            }
        }
        return nil
    }
}

/// In Edit mode, the current motion and look; click to go back and change them.
struct StyleChip: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let look = Look.all.first(where: { model.isCurrent($0) })?.name ?? "Custom look"
        Button {
            model.switchMode(to: .style)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "paintpalette")
                Text("\(model.currentPreset.title) · \(look)")
            }
            .font(.callout)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .floatingGlass(in: Capsule(), interactive: true)
        }
        .buttonStyle(.plain)
        .environment(\.colorScheme, .dark)
        .padding(14)
        .help("Change the motion or look (⌘1)")
    }
}

/// Import in the toolbar: clips and audio into the open project, from any tab.
struct ImportMenu: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        Menu {
            Button("Import Media…  (⌘I)") { model.importMedia() }
            Divider()
            Button("Add Device Track…") { model.chooseDeviceTrack() }
            Button("Picture on the Video…") { model.switchMode(to: .edit); model.addPicture() }
            Button("Add Clip at End…") { model.switchMode(to: .edit); model.chooseClipsToAdd() }
            Button("Insert Clip at Playhead…") { model.switchMode(to: .edit); model.chooseClipsToInsert() }
            Divider()
            Button("Music…") { model.addAudio(lane: .music) }
            Button("Voice-over…") { model.addAudio(lane: .voice) }
            Button("Sound…") { model.addAudio(lane: .effects) }
        } label: {
            Label("Import", systemImage: "square.and.arrow.down")
                .labelStyle(.titleAndIcon)
        }
        .help("Import screenshots, recordings, music or sounds (⌘I, or drop files on the window)")
    }
}


/// "2 to check": what Polish Whole Video couldn't fix, each a click away from where it is.
struct ReviewIssuesButton: View {
    @Environment(AppModel.self) private var model
    let issues: [ReviewIssue]
    /// The button's words (nil: "2 to check").
    var label: String? = nil
    /// Before going to an issue (the Export sheet closes).
    var onShow: (() -> Void)? = nil
    @State private var open = false

    var body: some View {
        trigger
            .popover(isPresented: $open, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("To Check").font(.headline).padding([.horizontal, .top], 14).padding(.bottom, 6)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(issues) { issue in
                                Button {
                                    open = false
                                    onShow?()
                                    model.show(issue)
                                } label: {
                                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                                        Image(systemName: Self.symbol(issue.kind))
                                            .foregroundStyle(.secondary)
                                            .frame(width: 16)
                                        Text(issue.message)
                                            .fixedSize(horizontal: false, vertical: true)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        Text(formatTime(model.preview.displayTime(model.preview.trimStart + issue.start)))
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 6)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help("Go to it")
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.bottom, 10)
                    }
                    .frame(maxHeight: 320)
                }
                .frame(width: 380)
            }
    }

    /// In the toolbar a plain "2 to check"; in the Export sheet a button like the ones beside it.
    @ViewBuilder private var trigger: some View {
        if let label {
            Button(label) { open.toggle() }
                .help("What to check before exporting")
        } else {
            Button("\(issues.count) to check") { open.toggle() }
                .buttonStyle(.borderless)
                .help("What polishing couldn't fix on its own")
        }
    }

    static func symbol(_ kind: ReviewIssue.Kind) -> String {
        switch kind {
        case .deadAir: return "hourglass"
        case .shortEnding: return "forward.end"
        case .briefZoom: return "plus.viewfinder"
        case .previewLength: return "clock"
        case .titleBrief: return "timer"
        case .titleSmall, .captionsSmall: return "textformat.size.smaller"
        case .titleOffFrame, .titleNearEdge, .captionsNearEdge: return "rectangle.dashed"
        case .titleCovered, .captionsCovered: return "rectangle.bottomhalf.inset.filled"
        case .titleOnDevice: return "iphone.gen3"
        case .cutMidGesture: return "scissors"
        case .deviceAtEdge: return "crop"
        case .deviceTurnedAway: return "rotate.3d"
        case .tooManyFonts: return "textformat"
        case .titlesOverlap: return "square.on.square"
        case .titleLowContrast: return "circle.lefthalf.filled"
        case .calloutBrief: return "timer"
        case .calloutAfterTap: return "hand.tap"
        case .calloutOverTitle: return "square.on.square"
        case .calloutOnDevice: return "iphone.gen3"
        case .closeUpEmpty: return "viewfinder"
        }
    }
}
