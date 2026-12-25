import AVFoundation
import AnimatorKit
import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum ExportState: Equatable {
    case idle
    case running(progress: Double, remaining: Double?)
    case done(URL, seconds: Double)
    case failed(String)
}

/// Everything the window shows and edits. Changes push straight into the live preview.
@MainActor
@Observable
final class AppModel {
    let preview = PreviewController()
    /// This window's name for agents: bezelcut-mcp's project "live:<id>" (see AgentBridge).
    let agentID = String(UUID().uuidString.prefix(6)).lowercased()
    /// Notes given on this window's cut (⌘K, then a sentence), and what came of them.
    let notes = NoteSession()
    let thumbnails = ThumbnailRenderer()

    /// The project's recordings, played back to back (one clip for most projects).
    var footage: Footage?
    /// The first clip (names the project and its exports).
    var input: URL? { footage?.first }
    /// The saved project file, once saved or opened (the document's file; it follows a rename or
    /// a move).
    var projectURL: URL?
    var savedSnapshot: Snapshot?
    /// The document this is the project of, which saves it and owns its window.
    @ObservationIgnored weak var document: ProjectDocument?
    /// The project's window, so keys pressed in another project's window are left to that one.
    @ObservationIgnored weak var window: NSWindow?
    /// The screenshot harness is running (DEMO_ANIMATOR_SHOTS): one window, nothing asked.
    nonisolated static let harness = ProcessInfo.processInfo.environment["DEMO_ANIMATOR_SHOTS"] != nil
    var motion: MotionPreset = .tiltSlide {
        didSet {
            preview.setMotion(motion)
            // Picking a preset plays it from the start, so you see what you chose
            // (with Reduce Motion: shows where it settles instead).
            if !restoring, input != nil, motion != oldValue {
                if preview.reduceMotion {
                    preview.showSettled()
                } else {
                    preview.seek(to: preview.trimStart)
                    preview.play()
                }
            }
        }
    }
    var showSafeZones = false
    /// The clip picked in the timeline; edits act on it (else on the clip under the playhead).
    /// Picking one replaces the selection and shows the clip in the inspector.
    var selectedClip: Int? {
        didSet {
            guard selectedClip != nil else { return }
            if selection != nil { selection = nil }
            inspectorTab = .item
            if mode == .edit { showInspector = true }
        }
    }
    var inspectorTab: InspectorTab = .canvas
    /// Style (looks, motion, format), Edit (timeline and overlays). Share opens the export sheet.
    var mode: AppMode = .style
    /// The preset shown on the canvas while the pointer rests on its card; nothing is changed.
    var livePreviewName: String?
    /// Where playback was when a hover preview started, to put it back afterwards.
    @ObservationIgnored var hoverResume: (time: Double, playing: Bool)?
    /// Looks and motions you saved, for every project (shared by every window).
    var presets: PresetLibrary {
        get { AppWide.shared.presets }
        set { AppWide.shared.presets = newValue }
    }
    /// The last name prompt's checkbox answer.
    var lastNameCheckbox: Bool {
        get { AppWide.shared.lastNameCheckbox }
        set { AppWide.shared.lastNameCheckbox = newValue }
    }
    /// Thumbnails for the Looks strip, rendered from the current recording.
    var lookImages: [String: CGImage] = [:]
    /// Stills for the template cards, by template name: its look and where it rests the device.
    var templateImages: [String: CGImage] = [:]
    /// The style before the last template and as it left it (see `styleBeforeTemplate`).
    @ObservationIgnored var lastTemplate: (before: Style, after: Style)?
    /// The last template while it is undone, for Redo to bring back with it.
    @ObservationIgnored var undoneTemplate: (before: Style, after: Style)?
    /// The thumbnails the pass under way has still to draw.
    @ObservationIgnored var presetStillsLeft: [PresetStill] = []
    @ObservationIgnored var lookPoster: CGImage?
    @ObservationIgnored var thumbnailsAsked = false
    /// Drawing the looks and templates, and the stage tiles.
    @ObservationIgnored var presetStills: [PresetStill] = []
    @ObservationIgnored var presetStillsTask: Task<Void, Never>?
    @ObservationIgnored var stageImagesTask: Task<Void, Never>?
    /// The photoreal room the desk is waiting for (see DeskRoom.swift).
    var room = DeskRoom.here
    @ObservationIgnored var roomTask: Task<Void, Never>?
    /// The device under each studio light, for the Scene tab's tiles (see `refreshStudioImages`).
    var studioImages: [Studio: CGImage] = [:]
    @ObservationIgnored var studioImagesKey: String?
    /// The device on each 3D desk stage, for the Scene tab's Stage tiles (see `refreshStageImages`).
    var stageImages: [Stage: CGImage] = [:]
    @ObservationIgnored var stageImagesKey: String?
    /// A long task in progress (shown in the toolbar with Cancel).
    var activity: (title: String, progress: Double?)?
    /// The tap scan and the privacy scan can run at once; Cancel stops both. The privacy scan,
    /// which is asked for, is the one shown while both run.
    @ObservationIgnored var tapTask: Task<Void, Never>?
    @ObservationIgnored var privacyTask: Task<Void, Never>?
    @ObservationIgnored var captionTask: Task<Void, Never>?
    /// What the tap scan would show, for when the privacy scan ends before it.
    @ObservationIgnored var tapActivity: (title: String, progress: Double?)?
    @ObservationIgnored var privacyScan = 0
    var aspect: OutputAspect = .landscape {
        didSet {
            // Devices still standing as a layout put them are arranged again for the new shape.
            let rearrange = !restoring && aspect != oldValue ? standingLayout(in: oldValue).map { rearranging($0, from: oldValue) } : nil
            defer { rearrange?() }
            preview.setAspect(aspect, customSize: customSize)
            // The resting size follows the shape, unless it has been set by hand or by a framing
            // (and not while a project or an undo step is being put back: that brings its own size).
            if !restoring, abs(style.deviceScale - Self.restingScale(for: oldValue, custom: customSize)) < 0.001 {
                style.deviceScale = Self.restingScale(for: aspect, custom: customSize)
            }
            // App Store Connect only accepts H.264 at 30 fps previews.
            if aspect.isAppStore { codec = .h264; fps = 30; tenBit = false }
            // Titles and captions follow a shape chosen by hand into the part of it that shows.
            if !restoring, aspect != oldValue { shapeChanged() }
        }
    }
    var customSize = CustomExportSize() {
        didSet {
            let clamped = customSize.clamped
            if clamped != customSize { customSize = clamped; return }
            if aspect == .custom {
                preview.setAspect(aspect, customSize: customSize)
                exportURL = nil
            }
        }
    }
    var backgroundMode: BackgroundMode = .auto { didSet { pushBackground() } }
    var color1 = Color(red: 0.36, green: 0.42, blue: 0.98) { didSet { pushBackground() } }
    var color2 = Color(red: 0.09, green: 0.07, blue: 0.25) { didSet { pushBackground() } }
    var backgroundImage: URL? { didSet { pushBackground() } }
    var backgroundVideo: URL? { didSet { pushBackground() } }
    /// A picture lighting the device in place of the studio (Scene › Studio Light).
    var environmentImage: URL? { didSet { preview.setEnvironment(environmentImage) } }
    /// On-screen UI chrome (iOS status bar, browser frame, macOS menu bar, dock, desktop padding).
    var screenChrome = ScreenChrome() { didSet { preview.setScreenChrome(screenChrome) } }
    /// The pre-rendered scene the recordings play in, in place of the 3D devices (Scene ›
    /// Rendered Scene). Nil: the devices.
    var scene: SceneChoice? {
        didSet {
            guard scene != oldValue else { return }
            let options = scene?.options
            Task { await preview.setScene(options) }
        }
    }
    /// The device's resting size for an output shape. A wide frame takes a larger phone: at the
    /// usual 78% of the height, most of a 16:9 picture is backdrop.
    nonisolated static func restingScale(for aspect: OutputAspect, custom: CustomExportSize? = nil) -> Float {
        aspect.isWide(custom: custom) ? 0.9 : defaultStyle.deviceScale
    }
    /// The style a project starts from (and Reset All Styling returns to) at the current shape.
    var restingStyle: Style {
        var s = Self.startingStyle
        s.deviceScale = Self.restingScale(for: aspect, custom: customSize)
        return s
    }
    /// The look a recording starts with. The device's back carries its maker's mark, as a real
    /// one does; the App Store copy starts plain (the mark is Apple's trademark, and App Review
    /// is where that matters). The Logo switch changes it either way, and a project keeps it.
    static var startingStyle: Style {
        var s = defaultStyle
        s.deviceLogo = !FileAccess.sandboxed
        // A new project's background answers the camera, as a distant backdrop does; one made
        // before parallax opens flat, as it was.
        s.bgParallax = restingParallax
        return s
    }

    /// How far a new project's background answers the camera.
    static let restingParallax: Float = 0.6
    var style: Style = { var s = AppModel.startingStyle; s.deviceScale = AppModel.restingScale(for: .landscape); return s }() {
        didSet {
            preview.setStyle(style)
            refreshThumbnails()
            // The title names the device.
            if style.deviceSize != oldValue.deviceSize || style.screenOnly != oldValue.screenOnly { updateSummary() }
        }
    }
    /// "0:15.00 · 1206×2622", set once the video has loaded.
    var videoSummary = ""
    var audio = AudioSettings() { didSet { preview.setAudio(liveAudio); audio.clips.forEach { loadAudioInfo($0.url) } } }
    /// Audio files' lengths and waveform peaks, for drawing clips (loaded on demand).
    var audioLengths: [URL: Double] = [:]
    var audioPeaks: [URL: [Float]] = [:]
    /// The beat of each music file, once found (see BeatSync.swift); and the files looked at.
    var beatGrids: [URL: BeatGrid] = [:]
    @ObservationIgnored var beatsSearched: Set<URL> = []
    var titles: [Title] = [] { didSet { pushTitles() } }
    /// Callouts pointing at controls on the screen (output seconds, as titles are).
    var callouts: [Callout] = [] { didSet { if callouts != oldValue { preview.setCallouts(liveCallouts) } } }
    var captions = CaptionTrack() { didSet { preview.setCaptions(captions) } }
    var transcribingCaptions = false
    var captionStatus = ""
    var cards = CardSettings() { didSet { pushTitles() } }
    /// A card just switched on, whose first empty field takes the cursor (see CardWords).
    var cardToFocus: CardKind?
    var shots: [CameraShot] = [] { didSet { preview.setCameraShots(liveShots) } }
    /// The keyframe being edited in the selected custom move (nil: its first).
    var selectedKeyframe: UUID?
    /// While on, dragging on the preview draws the area for a Zoom to Area move.
    var drawingZoom = false
    /// While on, dragging on the preview draws an area to blur.
    var drawingCensor = false
    var crop = CropSettings() { didSet { preview.setCrop(crop) } }
    /// The code clips this window's movies were filmed from, by movie file name. A movie's page
    /// never changes (a change films a new movie), so this only grows while the window is open,
    /// and Undo back to an older movie still finds its page.
    var codeClips: [String: CodeClip] = [:]
    /// Additional 3D device tracks composited in the same scene.
    var extraTracks: [DeviceTrack] = [] {
        didSet {
            // A row's clips are one device: a change to one goes to the others.
            let synced = DeviceTrack.syncRows(extraTracks, from: oldValue)
            if synced != extraTracks { extraTracks = synced }
            preview.setExtraTracks(extraTracks)
            updateSummary() // the title's length is the scene's, which the device tracks can change
        }
    }
    /// World-space offset & scale for the primary device in multi-device scenes.
    var primaryPlacement = PrimaryPlacement() { didSet { preview.setPrimaryPlacement(primaryPlacement) } }
    /// Optional end time after which the primary device hides (used by sequential device layouts).
    var primaryVisibleEnd: Double? = nil { didSet { preview.setPrimaryVisibleEnd(primaryVisibleEnd) } }
    /// Mid-clip rotation markers on the primary device (edited timeline seconds).
    var rotationMarkers: [DeviceRotation] = [] { didSet { preview.setPrimaryRotations(liveRotations) } }
    /// Timeline fold keyframes on a foldable iPhone Duo (edited timeline seconds).
    var foldMarkers: [DeviceFold] = [] { didSet { preview.setPrimaryFolds(liveFolds) } }
    /// Optional paired outer cover display video/screenshot for a foldable iPhone Duo.
    var outerVideo: URL? = nil { didSet { preview.setOuterVideo(liveOuter, offset: outerVideoOffset) } }
    /// Time offset (seconds) for the paired outer cover video relative to the primary clip.
    var outerVideoOffset: Double = 0 { didSet { preview.setOuterVideo(liveOuter, offset: outerVideoOffset) } }
    /// Paired outer screen video and live fold keyframes from an iPhone Duo simulator recording.
    static var recordedDuoOuter: [URL: URL] = [:]
    static var recordedDuoFolds: [URL: [DeviceFold]] = [:]
    /// Timeline rows switched off: left out of the preview and the export (see TrackLanes.swift).
    var offLanes: Set<TrackLane> = [] { didSet { if offLanes != oldValue { pushLanes() } } }
    /// Timeline rows, and extra device tracks, locked against edits on the timeline. How the
    /// timeline behaves, not part of the video: saved with the project, but no undo step.
    var lockedLanes: Set<TrackLane> = []
    var lockedDeviceTracks: Set<UUID> = []
    /// Last applied multi-device layout, for highlighting in the inspector.
    var activeLayout: MultiDeviceLayout? = nil
    /// Blurred areas, in recording time.
    var censors: [Censor] = [] { didSet { pushCensors() } }
    /// The times a hand is in the picture for, in recording time; none: throughout.
    var hands: [HandClip] = [] { didSet { pushHands() } }
    /// What the hands type on a laptop's keyboard.
    var typing: [TypedText] = [] { didSet { pushHands() } }
    var scanningPrivacy = false
    var privacyStatus = ""
    /// When redrawing, the zoom move to update (nil: add a new one).
    @ObservationIgnored var redrawShot: UUID?
    /// Touches in recording time; shown on the edited timeline via `editedTouches`.
    var touches = TouchSet() { didSet { preview.setTouches(editedTouches) } }
    /// Cuts, speed changes and freezes (nil: the recording as is).
    var edits: EditList?
    var sourceDuration: Double = 0
    var editedTouches: TouchSet { edits.map { $0.remap(touches) } ?? touches }
    var detectingTaps = false
    /// The Simulators running now, the recording in progress (and when it began), and what went
    /// wrong with the last attempt, if anything.
    var simulators: [SimulatorDevice] = []
    /// iPhones and iPads connected by cable, which can be recorded too.
    var iPhones: [IPhoneDevice] = []
    /// Windows open on this Mac (once recording the screen is allowed): a Mac app's, a website's.
    var macWindows: [MacWindow] = []
    /// The taps a recording made as it went (a Mac window's clicks), by the movie they belong to,
    /// from stopping it until whichever window opens it takes them.
    static var recordedTouches: [URL: TouchSet] = [:]
    /// The shortcuts a Mac window's recording saw pressed, by its movie, likewise.
    static var recordedKeys: [URL: [Keystroke]] = [:]
    /// The movies recorded here of a Mac window: they play as a window, not on a device.
    static var recordedWindows: Set<URL> = []
    /// The Simulator or iPhone being recorded.
    var screenRecording: (any ScreenRecording)? {
        // The menu bar timer and ⌘⇧2 stop it from any app.
        didSet { RecordingControls.shared.update(self) }
    }
    @ObservationIgnored var deviceObservers: [NSObjectProtocol] = []
    var recordingStarted: Date?
    var startingRecording = false
    var recordingStatus = ""
    /// Where the screen changes in a recording without taps (the Simulator's): what zooms are
    /// suggested from then. Found on open, not saved.
    var activities: [Activity] = []
    /// Whether opening a recording runs the first pass (see `directFirstPass`). nil: as chosen in
    /// Settings (on, until turned off). The screenshot harness says which it wants, so its checks
    /// don't depend on the setting.
    @ObservationIgnored var directsOnOpen: Bool?
    /// The Settings switch for the first pass.
    static let firstPassSetting = "firstPassOnOpen"
    /// Set when a new recording is opened: once its taps or moments are found, the first pass runs.
    @ObservationIgnored var directsAfterScan = false
    /// Counts tap scans, so each can tell whether it is still the latest (see `detectTaps`).
    @ObservationIgnored var tapScan = 0
    /// The window's start-up step has run (see ContentView): it must not run again when the
    /// window's content is rebuilt, which opening a file from Finder does.
    @ObservationIgnored var startedUp = false
    /// What the first pass did to a newly opened recording (shown in the toolbar with Undo, for a while).
    var directedSummary: String?
    /// Whether the summary's Undo has anything to take back.
    var summaryUndoable = true
    /// What the summary's Undo takes back (nil: the first pass's plain recording).
    var summaryUndoHelp: String?
    @ObservationIgnored var directedSummaryTask: Task<Void, Never>?
    /// The project as the first pass left it, so its Undo only acts while that is still what's open.
    @ObservationIgnored var directedState: Snapshot?
    /// The first pass as an undo step (before and after), so the Edit menu can name it.
    @ObservationIgnored var firstPassStep: (from: Snapshot, to: Snapshot)?
    /// The director's last move, as it made it (see `hasUntouchedDirectorMove`).
    @ObservationIgnored var lastDirected: CameraShot?
    /// The storyboard the director's move was made from (apply_board), while that move is in
    /// place: made again, it's made from these shots (see `applyDirector`).
    @ObservationIgnored var boardPlan: (shot: UUID, beats: [PlannedBeat])?
    /// Whether the look a new window took (`takeLook`) was made for a computer's screen.
    @ObservationIgnored var lookFromComputer: Bool?
    /// Make It for Me's sheet is up.
    var showMakeVideo = false
    /// The controls tapped, read off the screen (see `findTapTargets`), by recording time.
    @ObservationIgnored var tapTargets: [TapTarget] = []
    /// The controls Bezelcut tapped itself in this recording (a zero-touch take), which it read
    /// off the app: where a tap is one of these, `tapTargets` takes its place and name from here.
    @ObservationIgnored var knownControls: [KnownControl] = []
    /// What's on a page once each scroll settles (by the scroll's start, recording seconds): where
    /// the director's close-up on it goes. See `findSections`.
    /// `settled`: when the page stopped (recording seconds), which can be before the scroll's
    /// changes end.
    @ObservationIgnored var sections: [(sourceTime: Double, settled: Double, map: Review.DetailMap)] = []
    /// What each tap changed on the screen (TapOutcome), for the director to show once it's made.
    @ObservationIgnored var tapOutcomes: [TapOutcome] = []
    /// Taps on a blank part of the screen (their start, in seconds of the recording): nothing
    /// round them to read until the tap itself. Found with `tapTargets`.
    @ObservationIgnored var blankTaps: [Double] = []
    /// Steps made on the app's own initiative (Polish Whole Video, fitting text to a new shape),
    /// so the Edit menu can name each as a whole.
    @ObservationIgnored var autoSteps: [(from: Snapshot, to: Snapshot, name: String)] = []
    /// Fits titles and captions to a shape just chosen, once the change has settled.
    @ObservationIgnored var shapeFitTask: Task<Void, Never>?
    /// While Polish Whole Video runs.
    var polishing = false
    /// What Polish Whole Video couldn't fix, shown beside its summary (nil: the summary is the
    /// first pass's, or there's none).
    var polishIssues: [ReviewIssue]?
    var tapStatus = ""
    /// While on, clicking the preview adds a tap at the playhead.
    var addingTaps = false
    /// Lens Blur's Click to Focus: the next click on the canvas sets the focus there.
    var pickingFocus = false
    /// Edit mode's sidebar inspector: open by default so all controls live beside the canvas.
    var showInspector = true
    /// The one thing selected on the canvas or timeline (see Selection.swift).
    var selection: Selection? {
        didSet {
            // Nothing in a locked row can be selected, from the timeline, the canvas or anywhere
            // else, so nothing can change it until it's unlocked.
            if let s = selection, isLocked(selection: s) {
                selection = nil
                if let lane = lane(of: s) { refuseLocked(lane) } else { notify("That device is locked. Unlock it beside its name on the timeline to change it.") }
            }
            if !extendingSelection { alsoSelected = [] }
            // One thing at a time, shown in the inspector's third tab.
            if selection != nil {
                if selectedClip != nil { selectedClip = nil }
                inspectorTab = .item
                if mode == .edit { showInspector = true }
            }
        }
    }
    /// More timeline items selected with the main one (shift- or ⌘-click, or a drag box).
    var alsoSelected: [Selection] = []
    /// Set while changing `selection` without dropping the rest of a group.
    var extendingSelection = false
    /// Timeline items copied with ⌘C or ⌘X, for ⌘V (shared by every window).
    var timelineClipboard: [TimelineItem] {
        get { AppWide.shared.timelineClipboard }
        set { AppWide.shared.timelineClipboard = newValue }
    }
    /// A short message over the timeline when something can't be done (cleared after a moment).
    var timelineNotice: String?
    var noticeTask: Task<Void, Never>?
    /// True while a title or area is being dragged on the canvas, so the toolbar steps aside.
    var canvasDragging = false
    /// Auto-direct suggestions the user dismissed (keys from `suggestionKey`), for this recording.
    var dismissedSuggestions: Set<Int> = []
    /// While skimming the video track: where the playhead really is (the preview shows the skimmed frame).
    var skimAnchor: Double?
    @ObservationIgnored var skimWasPlaying = false
    /// The title being typed into on the canvas (double-click a title).
    var editingTitle: UUID?
    /// ⌘K command bar is open.
    var showCommands = false
    /// Recordings and projects opened lately, newest first (File > Open Recent and the empty window).
    var recentFiles: [URL] { AppWide.shared.recentFiles }
    // MARK: Live preview (hovering a preset card)

    /// Shows `preset` on the canvas without changing the project; nil puts the saved motion back.
    func previewMotion(_ preset: MotionPreset?, name: String? = nil) {
        // Nothing plays before there's a recording: a click still chooses.
        guard input != nil else { return }
        if let preset {
            if hoverResume == nil { hoverResume = (preview.time, preview.isPlaying) }
            livePreviewName = name
            preview.setMotion(preset)
            if preview.reduceMotion { preview.showSettled() } else { preview.seek(to: preview.trimStart); preview.play() }
        } else {
            livePreviewName = nil
            preview.setMotion(motion)
            restorePlayback()
        }
    }

    /// Shows `look` on the canvas without changing the project; nil puts the saved look back.
    func previewLook(_ look: Look?) {
        guard input != nil else { return }
        if let look {
            livePreviewName = look.name
            preview.setStyle(look.style(from: style))
            let choice: BackgroundChoice
            switch (look.background, look.colors) {
            case (.solid, let c?): choice = .solid(c.0)
            case (.gradient, let c?): choice = .gradient(top: c.0, bottom: c.1)
            default: choice = .auto
            }
            Task { await preview.setBackground(choice) }
        } else {
            livePreviewName = nil
            preview.setStyle(style)
            let choice = background
            Task { await preview.setBackground(choice) }
        }
    }

    @ObservationIgnored private var previewingDeskLayout = false

    private func restoreDeskLayout() {
        guard previewingDeskLayout else { return }
        preview.setPrimaryPlacement(primaryPlacement)
        preview.setPrimaryVisibleEnd(primaryVisibleEnd)
        preview.setExtraTracks(extraTracks)
        previewingDeskLayout = false
    }

    /// Shows `template` on the canvas without changing the project: its look, motion, where the
    /// device rests, its headline and (for a headline template) no zooms, played from the start.
    /// nil puts the project back. The output shape, the ending and the cards aren't previewed.
    func previewTemplate(_ template: Template?) {
        guard input != nil else { return }
        restoreDeskLayout()
        if let template {
            if hoverResume == nil { hoverResume = (preview.time, preview.isPlaying) }
            livePreviewName = template.name
            var shown = template.style(from: styleBeforeTemplate, aspect: aspect, wideDevice: deviceIsWide, wideGroup: groupIsWide)
            var placement = primaryPlacement
            var rows = deviceTracks.filter { $0.lane == nil }
            if template.choreography != nil, hasMultipleDevices {
                // Preview the same physical layout as Apply without retiming the project on hover.
                let end = MultiDeviceLayout.ecosystemDesk.apply(primaryDuration: preview.primaryDuration,
                    primaryStyle: &shown, primaryPlacement: &placement, tracks: &rows, frame: frameAspect, primaryAspect: shownAspect)
                preview.setPrimaryPlacement(placement)
                preview.setPrimaryVisibleEnd(end)
                preview.setExtraTracks(extraTracks.map { original in
                    var track = original
                    if let placed = rows.first(where: { $0.id == original.row }) { track.takeDevice(of: placed) }
                    return track
                })
                previewingDeskLayout = true
            }
            preview.setStyle(shown)
            let choice: BackgroundChoice
            switch (template.builtInLook?.background, template.builtInLook?.colors) {
            case (.solid, let c?): choice = .solid(c.0)
            case (.gradient, let c?): choice = .gradient(top: c.0, bottom: c.1)
            default: choice = .auto
            }
            Task { await preview.setBackground(choice) }
            preview.setMotion(template.motion)
            preview.setTitles(template.titles(from: liveTitles, aspect: aspect, length: preview.trimEnd - preview.trimStart,
                                              wideDevice: groupIsWide), cards: cards)
            preview.setCameraShots(template.shots(from: liveShots, length: preview.trimEnd - preview.trimStart,
                                                  pair: deskPair(style: shown, placement: placement, rows: rows),
                                                  tall: !groupIsWide && frameAspect > 1, computer: deviceIsWide))
            if preview.reduceMotion { preview.showSettled() } else { preview.seek(to: preview.trimStart); preview.play() }
        } else {
            livePreviewName = nil
            preview.setStyle(style)
            let choice = background
            Task { await preview.setBackground(choice) }
            preview.setMotion(motion)
            pushTitles()
            preview.setCameraShots(liveShots)
            restorePlayback()
        }
    }

    /// A previewed template is being applied: no jump back to where the playhead was on leaving the card.
    func endTemplatePreview() {
        restoreDeskLayout()
        hoverResume = nil
        livePreviewName = nil
    }

    /// Makes the previewed motion the project's: one undo step, and no jump back on leaving.
    func applyMotion(_ preset: MotionPreset) {
        hoverResume = nil
        livePreviewName = nil
        motion = preset
    }

    // MARK: Live preview (hovering an inspector tile)

    /// Shows `choice` behind the device without changing the project; nil puts the project's back.
    func previewBackground(_ choice: BackgroundChoice?, name: String? = nil) {
        livePreviewName = choice == nil ? nil : name
        let shown = choice ?? background
        Task { await preview.setBackground(shown) }
    }

    /// Shows `look` (the device, its light, the pattern) without changing the project; nil puts
    /// the project's back.
    func previewStyle(_ look: Style?, name: String? = nil) {
        livePreviewName = look == nil ? nil : name
        preview.setStyle(look ?? style)
    }

    /// Plays the device arriving (or, `leaving`, going) with `kind`, without changing the project.
    /// `.none` (no argument) puts the project's transitions back and the playhead where it was.
    func previewTransition(_ kind: TransitionKind?? = .none, leaving: Bool = false, name: String? = nil) {
        if case .some(let shown) = kind {
            var e = workingEdits
            guard !e.segments.isEmpty else { return }
            if hoverResume == nil { hoverResume = (preview.time, preview.isPlaying) }
            if leaving { e.exit = shown } else { e.segments[0].transition = shown }
            livePreviewName = name
            preview.setEdits(e)
            if preview.reduceMotion { preview.showSettled(); return }
            preview.seek(to: leaving ? max(preview.trimStart, preview.trimEnd - 1.6) : preview.trimStart)
            preview.play()
        } else {
            livePreviewName = nil
            preview.setEdits(edits)
            restorePlayback()
        }
    }

    /// Shows device track `id` with `change` made, without changing the project; nil puts the
    /// project's tracks back (and the playhead, if the preview played). `play` plays the track
    /// arriving (from its start) or leaving (from just before its end).
    enum TrackPreviewPlay { case arriving, leaving }
    func previewDeviceTrack(_ id: UUID, name: String? = nil, play: TrackPreviewPlay? = nil,
                            _ change: ((inout DeviceTrack) -> Void)?) {
        guard let change else {
            livePreviewName = nil
            preview.setExtraTracks(extraTracks)
            restorePlayback()
            return
        }
        guard let track = extraTracks.first(where: { $0.id == id }) else { return }
        livePreviewName = name
        preview.setExtraTracks(extraTracks.map { t in
            var t = t
            if t.id == id { change(&t) }
            return t
        })
        guard let play, !preview.reduceMotion else { return }
        if hoverResume == nil { hoverResume = (preview.time, preview.isPlaying) }
        let from = play == .arriving ? track.start : track.start + max(0, track.duration - 1.6)
        preview.seek(to: preview.trimStart + from)
        preview.play()
    }

    /// Plays title `id` arriving (or leaving) with `anim`, without changing the project; nil puts
    /// the project's titles back and the playhead where it was.
    func previewTitleAnim(_ anim: TextAnim?, title id: UUID, leaving: Bool, name: String? = nil) {
        if let anim, let t = titles.first(where: { $0.id == id }) {
            if hoverResume == nil { hoverResume = (preview.time, preview.isPlaying) }
            livePreviewName = name
            let shown = liveTitles.map { u -> Title in
                guard u.id == id else { return u }
                var v = u
                if leaving { v.animOut = anim } else { v.animIn = anim }
                return v
            }
            preview.setTitles(shown, cards: cards)
            if preview.reduceMotion { preview.showSettled(); return }
            let from = leaving ? t.start + max(0, t.duration - 1.2) : max(0, t.start - 0.15)
            preview.seek(to: preview.trimStart + from)
            preview.play()
        } else {
            livePreviewName = nil
            pushTitles()
            restorePlayback()
        }
    }

    /// Plays title `id` arriving in `preset`'s look (its animation too), without changing the
    /// project; nil puts the project's titles back and the playhead where it was.
    func previewTextPreset(_ preset: TextPreset?, title id: UUID) {
        if let preset, let t = titles.first(where: { $0.id == id }), !t.isPicture {
            if hoverResume == nil { hoverResume = (preview.time, preview.isPlaying) }
            livePreviewName = preset.name
            let shown = liveTitles.map { u -> Title in
                guard u.id == id else { return u }
                var v = u
                preset.style.apply(to: &v, keepLayer: true)
                return v
            }
            preview.setTitles(shown, cards: cards)
            if preview.reduceMotion { preview.showSettled(); return }
            preview.seek(to: preview.trimStart + max(0, t.start - 0.15))
            preview.play()
        } else {
            livePreviewName = nil
            pushTitles()
            restorePlayback()
        }
    }

    /// A previewed text preset is being applied: hold the playhead on the title, not where it was.
    func endTextPresetPreview() {
        hoverResume = nil
        livePreviewName = nil
    }

    func restorePlayback() {
        guard let r = hoverResume else { return }
        hoverResume = nil
        preview.seek(to: r.time)
        if r.playing { preview.play() } else { preview.pause() }
    }

    // MARK: Skimming

    /// Whether hovering over the video track shows the frame there (S turns it off and on).
    var skimming: Bool = UserDefaults.standard.object(forKey: "timelineSkimming") as? Bool ?? true {
        didSet { UserDefaults.standard.set(skimming, forKey: "timelineSkimming") }
    }

    func toggleSkimming() {
        skimming.toggle()
        if !skimming { skim(to: nil) }
        notify(skimming ? "Skimming on: hover the video track to see each frame" : "Skimming off")
    }

    /// Shows the frame at `t` without moving the playhead; nil goes back to the playhead. Not while
    /// playing: hovering must not stop the video.
    func skim(to t: Double?) {
        if let t {
            guard skimming, skimAnchor != nil || !preview.isPlaying else { return }
            if skimAnchor == nil {
                skimAnchor = preview.time
                skimWasPlaying = preview.isPlaying
                preview.pause()
            }
            preview.seek(to: t)
        } else if let anchor = skimAnchor {
            skimAnchor = nil
            preview.seek(to: anchor)
            if skimWasPlaying { preview.play() }
        }
    }

    /// A click while skimming: the skimmed frame becomes the playhead.
    func commitSkim() {
        skimAnchor = nil
        skimWasPlaying = false
    }

    /// Timeline zoom, 1 = whole video fits. Shared so the View menu can zoom too.
    var timelineZoom: CGFloat = 1
    /// The stretch of the timeline in view (timeline seconds), kept by the timeline as it scrolls.
    @ObservationIgnored var timelineSeen: (start: Double, end: Double)?
    /// A time an agent asked to show (navigate): the timeline scrolls it into view, then clears it.
    var revealTime: Double?
    /// What an agent says it's doing between its calls (progress), shown in the toolbar.
    var agentProgress: AgentProgress?
    func zoomTimeline(by factor: CGFloat) { timelineZoom = min(12, max(1, timelineZoom * factor)) }
    var showExport = false

    // Export settings.
    var outputKind: OutputKind = .mp4 { didSet { exportURL = nil } }
    var gifFPS = 20
    var gifWidth = 800
    /// PNG: true captures the frame at the playhead instead of the final pose.
    var stillAtPlayhead = false
    /// Range export (when on, exports only `exportRangeStart...exportRangeEnd` of the output).
    var exportRangeEnabled = false
    var exportRangeStart: Double = 0
    var exportRangeEnd: Double = 0

    /// The selected export range clamped to the output's length.
    var clampedExportRange: ClosedRange<Double> {
        let total = max(0.1, preview.outputLength)
        let lo = min(max(0, exportRangeStart), max(0, total - 0.1))
        let hi = min(max(lo + 0.1, exportRangeEnd > 0 ? exportRangeEnd : total), total)
        return lo...hi
    }

    /// Output length being exported in single-file mode (full output, or the chosen range).
    var exportDuration: Double {
        guard exportRangeEnabled && outputKind != .png else { return preview.outputLength }
        let r = clampedExportRange
        return max(0.1, r.upperBound - r.lowerBound)
    }

    func prepareExportRange() {
        let total = max(0.1, preview.outputLength)
        if exportRangeEnd <= exportRangeStart + 0.05 || exportRangeEnd > total + 0.05 {
            exportRangeStart = 0
            exportRangeEnd = total
        }
    }
    var codec: OutputCodec = .hevc {
        // ProRes goes in a .mov, the others in an .mp4: a chosen file keeps its place and name.
        didSet { if let url = exportURL, url.pathExtension != codec.fileExtension { exportURL = url.deletingPathExtension().appendingPathExtension(codec.fileExtension) } }
    }
    var tenBit = false
    var quality: OutputPreset = .uhd4k
    var fps = 60
    var exportURL: URL?
    var exportState: ExportState = .idle
    enum ExportMode { case single, batch }
    var exportMode: ExportMode = .single
    var batchPresets: Set<String> = ["youtube-4k", "reels", "app-store"]
    var exportFolder: URL?
    /// "2 of 4 · Reels" while a batch runs.
    var exportLabel: String?
    var exportedFiles: [URL] = []
    /// While a batch runs: the presets it's exporting, in order, and which one is underway.
    var exportJobIDs: [String] = []
    var exportJobIndex = 0
    /// The presets of this batch that didn't export.
    var exportFailedIDs: Set<String> = []
    /// Stop was asked for. Kept for the whole batch: the exporter it reached may have been
    /// finishing its file, and the next file's exporter knows nothing of it.
    @ObservationIgnored var exportStopRequested = false
    /// Progress of the job underway, 0...1.
    var exportJobProgress: Double = 0
    /// The finished (or failed) export's popover in the toolbar (not opened in Share, whose
    /// panel shows the result).
    var showExportResult = false
    var isExporting: Bool { if case .running = exportState { return true }; return false }
    @ObservationIgnored var exporter: Exporter?
    @ObservationIgnored var exportTask: Task<Void, Never>?
    /// A destination the save panel has just asked about replacing (so export doesn't ask again).
    @ObservationIgnored var replaceConfirmed: URL?

    init() {
        thumbnails.configure(poster: nil, palette: [], style: style)
        preview.describeError = Self.friendly
        preview.deskChanged = { [weak self] in self?.lookForRoom() }
        preview.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        reduceMotionWatch = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.preview.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            }
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return MainActor.assumeIsolated { self.handleKey(event) } ? nil : event
        }
        DispatchQueue.main.async {
            self.startUndo()
            self.loadExportSettings()
        }
    }

    var fileName: String {
        (projectURL ?? input)?.deletingPathExtension().lastPathComponent ?? AppInfo.name
    }

    /// Changes since the last save (or since opening, for a project).
    var isEdited: Bool {
        guard input != nil else { return false }
        if hasRecoveredChanges { return true }
        return savedSnapshot.map { $0 != snapshot } ?? (historyIndex > 0 || canUndo)
    }

    /// The window holds unsaved work brought back after the app last ended without quitting:
    /// edited until it is saved, whatever Undo has to say.
    var hasRecoveredChanges = false
    /// Unsaved work from last time is on disk and its owner hasn't been asked about it yet:
    /// until they are, nothing replaces or removes it.
    @ObservationIgnored var recoveryUnanswered = false
    /// Waiting for the app to come to the front, to ask again.
    @ObservationIgnored var recoveryObserver: NSObjectProtocol?

    /// The recording shipped inside the app for trying it out, when the build has one.
    static let sampleURL: URL? = Bundle.main.url(forResource: "Sample", withExtension: "mp4")

    func isBundled(_ url: URL) -> Bool { url.path.hasPrefix(Bundle.main.bundlePath + "/") }

    /// Where exports and projects go by default: beside the recording, or Movies for the sample
    /// (which lives inside the app).
    var workingFolder: URL {
        let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first ?? FileManager.default.homeDirectoryForCurrentUser
        // Sandboxed, the recording was handed over but the folder it is in was not: nothing can
        // be written beside it. The Orbito folder in Movies is the one place open without asking.
        if FileAccess.sandboxed { return movies.appendingPathComponent("Orbito", isDirectory: true) }
        guard var dir = input?.deletingLastPathComponent() else { return FileManager.default.homeDirectoryForCurrentUser }
        guard !isBundled(dir.appendingPathComponent("x")) else { return movies }
        // A recording opened from inside a project's package (its Media folder): beside that
        // project, not inside it, where a new project would be hidden within the other.
        var above = dir
        while above.path != "/" {
            if above.pathExtension == "orbito" { dir = above.deletingLastPathComponent(); break }
            above = above.deletingLastPathComponent()
        }
        return dir
    }

    func noteRecent(_ url: URL) {
        // The screenshot harness opens test clips: they don't belong in the user's Recents.
        guard !isBundled(url), !Self.harness else { return }
        AppWide.shared.noteRecent(url)
    }

    func clearRecents() { AppWide.shared.clearRecents() }

    /// Takes a file that can't be opened any more out of the recents.
    func forgetRecent(_ url: URL) { AppWide.shared.forgetRecent(url) }

    /// Says why a file didn't open, then lets the document close a window that has nothing to
    /// show. (The screenshot harness carries on without asking.)
    func couldntOpen(_ url: URL, because reason: String) {
        documentLog.error("couldn't open \(url.path, privacy: .public): \(reason, privacy: .public)")
        guard !Self.harness else { return }
        let alert = NSAlert()
        alert.messageText = "Couldn't open “\(url.lastPathComponent)”"
        alert.informativeText = reason
        alert.runModal()
        document?.openFailed()
    }

    /// Nothing stays selected, and no drawing or typing mode stays on, from the project before.
    func clearSelections() {
        selection = nil
        alsoSelected = []
        selectedClip = nil
        selectedKeyframe = nil
        editingTitle = nil
        drawingZoom = false
        drawingCensor = false
        redrawShot = nil
    }

    /// The project was saved to `url` (by its document, or the harness): what's on screen is
    /// what's in the file.
    func didSave(to url: URL) {
        projectURL = url
        hasRecoveredChanges = false
        savedSnapshot = snapshot
        noteRecent(url)
        updateSummary()
    }

    /// A step was made, undone or redone: the document autosaves it and the window's Edited
    /// mark follows. (Not while a project loads: those steps are its starting point.)
    func documentChanged() {
        guard !loadingProject else { return }
        document?.modelChanged()
    }

    /// A saved project is being put on screen (see `loadProject`).
    @ObservationIgnored var loadingProject = false
    /// A saved project is still going on screen: what's changed before it's there is lost (its
    /// history starts once it is), so an agent waits for this.
    var isLoadingProject: Bool { loadingProject }

    /// The window is closing: nothing of this project keeps running or listening after it.
    func tearDown() {
        documentLog.info("tear down \(self.fileName, privacy: .public)")
        cancelActivity()
        captionTask?.cancel()
        directedSummaryTask?.cancel()
        shapeFitTask?.cancel()
        presetStillsTask?.cancel()
        stageImagesTask?.cancel()
        roomTask?.cancel()
        preview.pause()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        if let reduceMotionWatch { NSWorkspace.shared.notificationCenter.removeObserver(reduceMotionWatch) }
        reduceMotionWatch = nil
        deviceObservers.forEach(NotificationCenter.default.removeObserver)
        deviceObservers = []
        if let recoveryObserver { NotificationCenter.default.removeObserver(recoveryObserver) }
        recoveryObserver = nil
    }

    /// `url` is the project's file (nil for unsaved work brought back that never had one).
    /// `recovered`: the changes in `file` were never saved, so it opens as edited.
    /// `unsaved`: opened from its file, but changed on the way in (a recording found by hand).
    func loadProject(_ file: ProjectFile, footage loaded: Footage, from url: URL?, recovered: Bool = false, unsaved: Bool = false) {
        // Scans of the recording being replaced stop here, and what they found goes with it.
        cancelActivity()
        (lastTemplate, undoneTemplate) = (nil, nil)
        loadingProject = true
        // What was unsaved in the window is given up from here (its owner was asked).
        hasRecoveredChanges = false
        dismissDirectedSummary()
        firstPassStep = nil
        autoSteps = []
        directsAfterScan = false
        activities = []
        sections = []
        pauses = nil
        dismissedSuggestions = []
        clearSelections()
        footage = loaded
        exportURL = nil
        if !isExporting { exportState = .idle }
        tapStatus = ""
        privacyStatus = ""
        addingTaps = false
        videoSummary = ""
        edits = file.edits
        Task {
            // Older projects don't store clip lengths: read them.
            var clips = loaded.clips
            for i in clips.indices where clips[i].duration <= 0 {
                clips[i].duration = (try? await AVURLAsset(url: clips[i].url).load(.duration).seconds) ?? 0
            }
            footage = Footage(clips)
            preview.stillDuration = file.stillDuration ?? MediaInput.defaultStillDuration
            // A recording that can't be read (damaged, or replaced by something else of the same
            // name) leaves the empty window with the reason, as opening it by itself does.
            guard await preview.load(Footage(clips), edits: file.edits) else {
                guard sameFootage(Footage(clips)) else { return }
                loadingProject = false
                footage = nil
                projectURL = nil
                savedSnapshot = nil
                resetHistory()
                // (Sandboxed, a recording this copy of the app was never handed can be seen to
                // be there and still not be read.)
                couldntOpen(url ?? clips[0].url, because: FileAccess.sandboxed
                    ? "Bezelcut can't read the recording it uses (\(clips[0].url.path)). If it is still there, open the recording itself once with File > Open, then open the project again."
                    : "The recording it uses can't be read. It may be damaged, or no longer a video or picture.")
                return
            }
            sourceDuration = clips.count > 1 ? Footage(clips).duration
                : ((try? await AVURLAsset(url: clips[0].url).load(.duration).seconds) ?? preview.primaryDuration)
            restore(Snapshot(clips: clips, motion: file.motion, aspect: file.aspect,
                             customSize: file.customSize ?? CustomExportSize(), backgroundMode: file.backgroundMode,
                             color1: color(file.color1), color2: color(file.color2), backgroundImage: file.backgroundImage,
                             backgroundVideo: file.backgroundVideo,
                             style: file.style, audio: file.audio, titles: file.titles, cards: file.cards,
                             shots: file.shots, crop: file.crop, censors: file.censors, hands: file.hands ?? [], typing: file.typing ?? [], touches: file.touches,
                             edits: file.edits, trim: trim(start: file.trimStart, end: file.trimEnd),
                             extraTracks: file.extraTracks ?? [],
                             primaryPlacement: file.primaryPlacement ?? PrimaryPlacement(),
                             primaryVisibleEnd: file.primaryVisibleEnd,
                             rotationMarkers: file.rotationMarkers ?? [],
                             foldMarkers: file.foldMarkers ?? [],
                             outerVideo: file.outerVideo,
                             outerVideoOffset: file.outerVideoOffset ?? 0,
                             captions: file.captions ?? CaptionTrack(),
                             offLanes: Set(file.offLanes ?? []),
                             environmentImage: file.environmentImage,
                             screenChrome: file.screenChrome ?? ScreenChrome(),
                             callouts: file.callouts ?? [], scene: file.scene))
            lockedLanes = Set(file.lockedLanes ?? [])
            lockedDeviceTracks = Set(file.lockedDeviceTracks ?? [])
            notes.load(file.notes ?? [])
            preview.setTouches(editedTouches)
            preview.setTrim(start: file.trimStart, end: file.trimEnd)
            preview.seek(to: file.trimStart)
            projectURL = url
            if let url, !recovered { noteRecent(url) }
            try? await Task.sleep(for: .milliseconds(700))
            resetHistory()
            savedSnapshot = recovered ? nil : snapshot
            hasRecoveredChanges = recovered || unsaved
            updateSummary()
            refreshThumbnails()
            loadingProject = false
            document?.projectLoaded()
            if preview.reduceMotion { preview.showSettled() } else { preview.play() }
        }
    }
    var currentPreset: MotionPresetInfo { motionPresets.first { $0.preset == motion } ?? motionPresets[0] }

    var background: BackgroundChoice {
        switch backgroundMode {
        case .auto: return .auto
        case .gradient: return .gradient(top: rgb(color1), bottom: rgb(color2))
        case .solid: return .solid(rgb(color1))
        case .image: return backgroundImage.map { .image($0) } ?? .auto
        case .video: return backgroundVideo.map { .video($0) } ?? .auto
        case .blur: return .blurredVideo
        case .transparent: return .transparent
        }
    }

    func outputSize() -> (width: Int, height: Int) {
        if outputKind == .gif {
            let full = aspect.size(.hd1080, custom: customSize)
            let w = min(gifWidth, full.width)
            return (w, Int((Double(w) * Double(full.height) / Double(full.width) / 2).rounded()) * 2)
        }
        return aspect.size(quality, custom: customSize)
    }

    /// Rough file size for a destination preset at the current trim.
    func estimatedBytes(for spec: ExportPresetSpec) -> Double {
        let size = spec.aspect.size(spec.quality)
        let seconds = preview.outputLength
        switch spec.kind {
        case .png: return Double(size.width * size.height) * 1.2
        case .gif:
            let w = min(spec.gifWidth, spec.aspect.size(.hd1080).width)
            let h = Double(w) * Double(size.height) / Double(size.width)
            return min(15_000_000, Double(w) * h * 20 * seconds * 0.18)
        case .mp4:
            return Double(size.width * size.height * spec.fps) * spec.codec.bitsPerPixel * seconds / 8
        }
    }

    /// Share mode: shows a destination's shape on the canvas; nil goes back to the project's.
    func previewDestination(_ spec: ExportPresetSpec?) {
        preview.setAspect(spec?.aspect ?? aspect, customSize: customSize)
    }

    /// Rough output size from the encoder bitrate.
    func estimatedBytes() -> Double {
        let (w, h) = outputSize()
        let seconds = exportDuration
        switch outputKind {
        case .png: return Double(w * h) * 1.2
        case .gif: return min(15_000_000, Double(w * h * gifFPS) * seconds * 0.18)
        case .mp4: break
        }
        return Double(w * h * fps) * codec.bitsPerPixel * seconds / 8
    }

    // MARK: Files

    /// File > Open: a recording or screenshot fills this window when it's empty and opens in a
    /// window of its own otherwise; a project always opens in its own.
    func chooseVideo() {
        guard let url = Self.chooseFile() else { return }
        open(url)
    }

    /// The Open panel: recordings, screenshots and projects.
    static func chooseFile() -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie, .mpeg4Movie, .quickTimeMovie, .png, .jpeg, .heic, .image, .demoProject]
        panel.message = "Choose a screen recording, a screenshot or a project"
        return panel.runModal() == .OK ? panel.url : nil
    }

    func chooseBackgroundVideo() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie]
        if panel.runModal() == .OK, let url = panel.url {
            backgroundVideo = url
            backgroundMode = .video
        }
    }

    /// A picture to light the device with in place of the studio (a panorama ideally).
    func chooseEnvironmentImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.message = "Choose a panorama (HDR, JPEG or PNG) to light the device with"
        if panel.runModal() == .OK, let url = panel.url { environmentImage = url }
    }

    func chooseBackgroundImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK, let url = panel.url {
            backgroundImage = url
            backgroundMode = .image
        }
    }

    // MARK: Keys

    var keyMonitor: Any?

    /// Playback keys, but only when no text field, slider, picker or button has keyboard focus
    /// (so typing and keyboard navigation keep working).
    /// The preset tray has the keyboard: ← and → browse it instead of stepping frames.
    @ObservationIgnored var trayHasFocus = false

    func handleKey(_ e: NSEvent) -> Bool {
        // The palette takes the typing: its letters must never reach I/O and trim the video.
        if showCommands {
            guard e.keyCode == 53 else { return false }   // escape
            showCommands = false
            return true
        }
        // Another project's window has the keys (every window's model sees every key press).
        if let window, NSApp.keyWindow !== window { return false }
        guard input != nil, !showExport, NSApp.keyWindow?.attachedSheet == nil,
              e.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        // Typing, or a control focused with Full Keyboard Access, keeps its keys. A list (the
        // sidebar takes focus when a tile is clicked) doesn't, so Space still plays after picking a preset.
        if let r = NSApp.keyWindow?.firstResponder, r is NSText || (r is NSControl && !(r is NSTableView)) { return false }
        let shift = e.modifierFlags.contains(.shift)
        switch e.keyCode {
        case 123 where trayHasFocus, 124 where trayHasFocus: return false
        case 49: endShuttle(); preview.togglePlay()             // space
        case 123: step(frames: shift ? -fpsForStepping : -1)    // left
        case 124: step(frames: shift ? fpsForStepping : 1)      // right
        // Up and down: the previous and next cut. A list keeps them, to move through its rows.
        case 125 where trayHasFocus || NSApp.keyWindow?.firstResponder is NSTableView,
             126 where trayHasFocus || NSApp.keyWindow?.firstResponder is NSTableView:
            return false
        case 126 where shift: jumpToTap(next: false)            // ⇧↑, ⇧↓: taps
        case 125 where shift: jumpToTap(next: true)
        case 126: jumpToEditPoint(next: false)
        case 125: jumpToEditPoint(next: true)
        case 43: nudgeSelection(frames: shift ? -10 : -1)       // ,
        case 47: nudgeSelection(frames: shift ? 10 : 1)         // .
        case 53 where timelineTool != .select && !(drawingZoom || drawingCensor || addingTaps):
            timelineTool = .select
        case 53:                                                // escape
            guard drawingZoom || drawingCensor || addingTaps else { return false }
            drawingZoom = false; drawingCensor = false; addingTaps = false
        default:
            switch e.charactersIgnoringModifiers?.lowercased() {
            case "i": setTrim(start: preview.time)
            case "o": setTrim(end: preview.time)
            case "j": shuttle(-1)
            case "k": endShuttle(); preview.pause()
            case "l": shuttle(1)
            case "v": timelineTool = .select
            case "b": timelineTool = timelineTool == .blade ? .select : .blade
            case "y": timelineTool = timelineTool == .slip ? .select : .slip
            case "p": timelineTool = timelineTool == .position ? .select : .position
            case "n": toggleSnapping()
            case "s": toggleSkimming()
            default: return false
            }
        }
        return true
    }

    /// Frames in a second of the recording (Shift-arrow steps one second).
    var fpsForStepping: Int { max(1, Int(preview.frameRate.rounded())) }

    // MARK: Keyboard editing

    /// J/K/L: L plays, again for 2×, 4×, 8×; J the same backwards; K stops. The speed set in the
    /// timeline's bar comes back when the shuttle stops.
    var shuttleSpeed = 0
    @ObservationIgnored var shuttleBaseRate: Float?
    @ObservationIgnored var shuttleTimer: Timer?

    func shuttle(_ direction: Int) {
        if shuttleBaseRate == nil { shuttleBaseRate = preview.playbackRate }
        let base = shuttleBaseRate ?? 1
        if direction > 0 {
            shuttleSpeed = shuttleSpeed > 0 ? min(shuttleSpeed * 2, 8) : 1
            preview.playbackRate = base * Float(shuttleSpeed)
            if !preview.isPlaying { preview.play() }
        } else {
            shuttleSpeed = shuttleSpeed < 0 ? max(shuttleSpeed * 2, -8) : -1
            if preview.isPlaying { preview.pause() }
            preview.playbackRate = base
        }
        if abs(shuttleSpeed) > 1 { notify(shuttleSpeed > 0 ? "▶▶ \(shuttleSpeed)×" : "◀◀ \(-shuttleSpeed)×") }
        guard shuttleTimer == nil else { return }
        // Backwards is a run of seeks (the player can't play an edited video in reverse); forwards
        // only needs watching, to put the speed back when playback stops by itself.
        shuttleTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.shuttleSpeed > 0 {
                    if !self.preview.isPlaying { self.endShuttle() }
                } else if self.shuttleSpeed < 0 {
                    let back = Double(-self.shuttleSpeed) * Double(base) / 30
                    let t = self.preview.time - back
                    self.preview.seek(to: max(self.preview.timelineStart, t))
                    if t <= self.preview.timelineStart { self.endShuttle() }
                } else {
                    self.endShuttle()
                }
            }
        }
    }

    func endShuttle() {
        shuttleTimer?.invalidate()
        shuttleTimer = nil
        if let base = shuttleBaseRate { preview.playbackRate = base }
        shuttleBaseRate = nil
        shuttleSpeed = 0
    }

    /// Every cut, the trim and the video's ends: where ↑ and ↓ take the playhead.
    var editPoints: [Double] {
        var pts = [preview.timelineStart, 0, preview.duration, preview.timelineEnd, preview.trimStart, preview.trimEnd]
        for c in clipSegments { pts += [c.start, c.start + c.duration] }
        return pts
    }

    func jumpToEditPoint(next: Bool) {
        endShuttle()
        preview.pause()
        let t = preview.time, pts = editPoints
        let target = next ? pts.filter { $0 > t + 1e-3 }.min() : pts.filter { $0 < t - 1e-3 }.max()
        guard let target else { NSSound.beep(); return }
        preview.seek(to: target)
    }

    /// ⇧↑ / ⇧↓: the playhead to the previous or next tap, click or swipe.
    func jumpToTap(next: Bool) {
        endShuttle()
        preview.pause()
        let t = preview.time, taps = tapTimes
        let target = next ? taps.filter { $0 > t + 1e-3 }.min() : taps.filter { $0 < t - 1e-3 }.max()
        guard let target else { NSSound.beep(); return }
        preview.seek(to: target)
    }

    /// , and . move what's selected on the timeline by a frame (Shift: ten).
    func nudgeSelection(frames: Int) {
        let items = allSelected
        guard !items.isEmpty else { step(frames: frames); return }
        let d = Double(frames) / preview.frameRate
        let events = EventTrack.events(self, preview: preview).filter { items.contains(EventTrack.selection(for: $0)) && $0.movable }
        let audioIDs = items.compactMap { if case .audio(let id) = $0 { id } else { nil } }
        guard !events.isEmpty || !audioIDs.isEmpty else { NSSound.beep(); return }
        // Keep the group inside the video.
        let lo = events.map(\.start).min() ?? 0, hi = events.map(\.end).max() ?? 0
        let shift = min(max(d, -lo), preview.duration - hi)
        guard abs(shift) > 1e-6 else { NSSound.beep(); return }
        checkpoint()
        for e in events { EventTrack.setSpan(e, start: e.start + shift, end: e.end + shift, model: self, preview: preview) }
        for id in audioIDs {
            if let i = audio.clips.firstIndex(where: { $0.id == id }) { audio.clips[i].start = max(0, audio.clips[i].start + shift) }
        }
        checkpoint()
    }

    /// Cuts the clip under the playhead at the playhead and drops the part before it (start) or
    /// after it (end); the clips after close up.
    func trimClipToPlayhead(start: Bool) {
        guard !refuseLocked(.video) else { return }
        endShuttle()
        preview.pause()
        let t = preview.time
        guard let e = edits, let i = e.segmentIndex(at: t) else { NSSound.beep(); return }
        let s = e.starts[i], end = s + e.segments[i].duration
        guard t > s + 0.02, t < end - 0.02 else { NSSound.beep(); return }
        trimClip(i, leading: start, toEdited: t)
        if start { preview.seek(to: s) }
    }

    // MARK: Timeline tools

    /// What a click or drag on a video clip does: select and move it, cut it where clicked
    /// (Blade), or slide its footage under it (Slip).
    enum TimelineTool: String, CaseIterable { case select, blade, slip, position }
    var timelineTool: TimelineTool = .select

    nonisolated static let snappingSetting = "timelineSnapping"
    static let effectsFollowSetting = "effectsFollowClips"
    /// Whether dragged clips, bars and keyframes snap to the playhead, cuts, taps and beats (N).
    var snapping: Bool = UserDefaults.standard.object(forKey: AppModel.snappingSetting) as? Bool ?? true {
        didSet { UserDefaults.standard.set(snapping, forKey: Self.snappingSetting) }
    }
    /// Whether titles, moves, captions and sounds keep to their footage when clips are cut,
    /// moved or sped up on the timeline. Off, they stay at their times.
    /// A selected custom move opens lanes under it on the timeline, one per group of values
    /// (rotation, framing, lens), each with its own keyframes.
    var showKeyLanes: Bool = UserDefaults.standard.object(forKey: "timeline.keyLanes") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showKeyLanes, forKey: "timeline.keyLanes") }
    }
    var effectsFollowClips: Bool = UserDefaults.standard.object(forKey: AppModel.effectsFollowSetting) as? Bool ?? true {
        didSet { UserDefaults.standard.set(effectsFollowClips, forKey: Self.effectsFollowSetting) }
    }

    /// The Blade tool's click: a cut at `t` (timeline seconds) in the clip there.
    func blade(at t: Double) {
        guard !refuseLocked(.video) else { return }
        preview.pause()
        preview.seek(to: t)
        splitAtPlayhead()
    }

    func toggleSnapping() {
        snapping.toggle()
        notify(snapping ? "Snapping on" : "Snapping off: drags go exactly where you let go")
    }

    /// Moves the playhead by whole frames (at 30 fps) and pauses.
    func step(frames: Int) {
        preview.pause()
        preview.seek(to: min(preview.timelineEnd, max(preview.timelineStart, preview.time + Double(frames) / Double(fpsForStepping))))
    }

    // MARK: Activity and messages

    /// The tap scan's progress, shown unless the privacy scan is running.
    func showTapActivity(_ a: (title: String, progress: Double?)) {
        tapActivity = a
        if !scanningPrivacy { activity = a }
    }

    func cancelActivity() {
        tapTask?.cancel()
        privacyTask?.cancel()
        captionTask?.cancel()
        tapTask = nil
        privacyTask = nil
        captionTask = nil
        tapActivity = nil
        activity = nil
        detectingTaps = false
        scanningPrivacy = false
        transcribingCaptions = false
        // A stopped scan is no longer the latest (see `detectTaps`), and a tap scan takes the
        // first pass it would have led to with it.
        tapScan += 1
        privacyScan += 1
        directsAfterScan = false
    }

    /// A sentence a person can act on, instead of an error code.
    static func friendly(_ error: Error) -> String {
        if error is CancellationError { return "Stopped." }
        let text = "\(error)"
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain && (ns.code == NSFileWriteOutOfSpaceError) || text.contains("No space") {
            return "Your disk is full. Free some space and try again."
        }
        if text.contains("e5rt") || text.contains("nilError") || text.contains("unknownError") {
            return "Couldn't read the screen text. Free a few GB of disk space (macOS needs room for its text model) and try again."
        }
        if let e = error as? ClipCheck.Problem { return e.description }
        if case BackgroundError.unreadableImage(let url) = error {
            return "Couldn't read the background image “\(url.lastPathComponent)”."
        }
        if let e = error as? ExportError {
            switch e {
            case .noVideoTrack: return "This file has no video in it."
            case .cancelled: return "Stopped."
            case .reader(let m): return "Couldn't read this file (\(m)). Try a MOV or MP4 screen recording, or a PNG, JPEG or HEIC screenshot."
            case .writer(let m): return "Couldn't write the video (\(m)). Check there's free space where you're saving."
            case .pixelBuffer: return "Ran out of video memory. Try a smaller resolution."
            case .deviceTrack(let m), .room(let m): return m
            }
        }
        return "Something went wrong: \(ns.localizedDescription)"
    }


    // MARK: History, pause & thumbnail state (used by AppModel extensions)
    var history: [Snapshot] = []
    var historyIndex = 0
    /// Goes up with every step made, undone or redone: what an agent checks to see the project
    /// is as it last saw it (see AgentBridge).
    @ObservationIgnored var revision = 0
    @ObservationIgnored var restoring = false
    /// Counts restores, so one overtaken by the next leaves the finishing to it.
    @ObservationIgnored var restoreCount = 0
    @ObservationIgnored var checkpointTask: Task<Void, Never>?
    @ObservationIgnored var reduceMotionWatch: NSObjectProtocol?
    /// The steps agents made (see AgentBridge), with the undo group each was made in.
    @ObservationIgnored var agentSteps: [(from: Snapshot, to: Snapshot, group: String?)] = []
    /// Still stretches of the recording (recording seconds), once found.
    var pauses: [Pause]?
    var findingPauses = false
    /// While the Trim Pauses popover is open: how long each pause would keep (the timeline
    /// highlights what would go).
    var pausePreviewKeep: Double?
    var thumbnailTask: Task<Void, Never>?
}

func formatTime(_ t: Double) -> String {
    let t = max(0, t)
    let m = Int(t) / 60
    return String(format: "%d:%05.2f", m, t - Double(m * 60))
}
