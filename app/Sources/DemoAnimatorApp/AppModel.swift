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
    private(set) var footage: Footage?
    /// The first clip (names the project and its exports).
    var input: URL? { footage?.first }
    /// The saved project file, once saved or opened (the document's file; it follows a rename or
    /// a move).
    var projectURL: URL?
    private var savedSnapshot: Snapshot?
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
    private(set) var lookImages: [String: CGImage] = [:]
    /// Stills for the template cards, by template name: its look and where it rests the device.
    private(set) var templateImages: [String: CGImage] = [:]
    @ObservationIgnored private var lookPoster: CGImage?
    /// The device under each studio light, for the Scene tab's tiles (see `refreshStudioImages`).
    private(set) var studioImages: [Studio: CGImage] = [:]
    @ObservationIgnored private var studioImagesKey: String?
    /// The device on each 3D desk stage, for the Scene tab's Stage tiles (see `refreshStageImages`).
    private(set) var stageImages: [Stage: CGImage] = [:]
    @ObservationIgnored private var stageImagesKey: String?
    /// A long task in progress (shown in the toolbar with Cancel).
    var activity: (title: String, progress: Double?)?
    /// The tap scan and the privacy scan can run at once; Cancel stops both. The privacy scan,
    /// which is asked for, is the one shown while both run.
    @ObservationIgnored private var tapTask: Task<Void, Never>?
    @ObservationIgnored private var privacyTask: Task<Void, Never>?
    @ObservationIgnored var captionTask: Task<Void, Never>?
    /// What the tap scan would show, for when the privacy scan ends before it.
    @ObservationIgnored private var tapActivity: (title: String, progress: Double?)?
    @ObservationIgnored private var privacyScan = 0
    var aspect: OutputAspect = .landscape {
        didSet {
            preview.setAspect(aspect)
            // The resting size follows the shape, unless it has been set by hand or by a framing
            // (and not while a project or an undo step is being put back: that brings its own size).
            if !restoring, abs(style.deviceScale - Self.restingScale(for: oldValue)) < 0.001 {
                style.deviceScale = Self.restingScale(for: aspect)
            }
            // App Store Connect only accepts H.264 at 30 fps previews.
            if aspect.isAppStore { codec = .h264; fps = 30; tenBit = false }
            // Titles and captions follow a shape chosen by hand into the part of it that shows.
            if !restoring, aspect != oldValue { shapeChanged() }
        }
    }
    var backgroundMode: BackgroundMode = .auto { didSet { pushBackground() } }
    var color1 = Color(red: 0.36, green: 0.42, blue: 0.98) { didSet { pushBackground() } }
    var color2 = Color(red: 0.09, green: 0.07, blue: 0.25) { didSet { pushBackground() } }
    var backgroundImage: URL? { didSet { pushBackground() } }
    var backgroundVideo: URL? { didSet { pushBackground() } }
    /// A picture lighting the device in place of the studio (Scene › Studio Light).
    var environmentImage: URL? { didSet { preview.setEnvironment(environmentImage) } }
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
    nonisolated static func restingScale(for aspect: OutputAspect) -> Float { aspect == .landscape ? 0.9 : defaultStyle.deviceScale }
    /// The style a project starts from (and Reset All Styling returns to) at the current shape.
    var restingStyle: Style {
        var s = Self.startingStyle
        s.deviceScale = Self.restingScale(for: aspect)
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
    private(set) var videoSummary = ""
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
    private(set) var scanningPrivacy = false
    private(set) var privacyStatus = ""
    /// When redrawing, the zoom move to update (nil: add a new one).
    @ObservationIgnored var redrawShot: UUID?
    /// Touches in recording time; shown on the edited timeline via `editedTouches`.
    private(set) var touches = TouchSet() { didSet { preview.setTouches(editedTouches) } }
    /// Cuts, speed changes and freezes (nil: the recording as is).
    var edits: EditList?
    var sourceDuration: Double = 0
    var editedTouches: TouchSet { edits.map { $0.remap(touches) } ?? touches }
    private(set) var detectingTaps = false
    /// The Simulators running now, the recording in progress (and when it began), and what went
    /// wrong with the last attempt, if anything.
    private(set) var simulators: [SimulatorDevice] = []
    /// iPhones and iPads connected by cable, which can be recorded too.
    private(set) var iPhones: [IPhoneDevice] = []
    /// Windows open on this Mac (once recording the screen is allowed): a Mac app's, a website's.
    private(set) var macWindows: [MacWindow] = []
    /// The taps a recording made as it went (a Mac window's clicks), by the movie they belong to,
    /// from stopping it until whichever window opens it takes them.
    static var recordedTouches: [URL: TouchSet] = [:]
    /// The shortcuts a Mac window's recording saw pressed, by its movie, likewise.
    static var recordedKeys: [URL: [Keystroke]] = [:]
    /// The movies recorded here of a Mac window: they play as a window, not on a device.
    static var recordedWindows: Set<URL> = []
    /// The Simulator or iPhone being recorded.
    private(set) var screenRecording: (any ScreenRecording)? {
        // The menu bar timer and ⌘⇧2 stop it from any app.
        didSet { RecordingControls.shared.update(self) }
    }
    @ObservationIgnored private var deviceObservers: [NSObjectProtocol] = []
    private(set) var recordingStarted: Date?
    private(set) var startingRecording = false
    private(set) var recordingStatus = ""
    /// Where the screen changes in a recording without taps (the Simulator's): what zooms are
    /// suggested from then. Found on open, not saved.
    private(set) var activities: [Activity] = []
    /// Whether opening a recording runs the first pass (see `directFirstPass`). nil: as chosen in
    /// Settings (on, until turned off). The screenshot harness says which it wants, so its checks
    /// don't depend on the setting.
    @ObservationIgnored var directsOnOpen: Bool?
    /// The Settings switch for the first pass.
    static let firstPassSetting = "firstPassOnOpen"
    /// Set when a new recording is opened: once its taps or moments are found, the first pass runs.
    @ObservationIgnored private var directsAfterScan = false
    /// Counts tap scans, so each can tell whether it is still the latest (see `detectTaps`).
    @ObservationIgnored private var tapScan = 0
    /// The window's start-up step has run (see ContentView): it must not run again when the
    /// window's content is rebuilt, which opening a file from Finder does.
    @ObservationIgnored var startedUp = false
    /// What the first pass did to a newly opened recording (shown in the toolbar with Undo, for a while).
    private(set) var directedSummary: String?
    /// Whether the summary's Undo has anything to take back.
    private(set) var summaryUndoable = true
    /// What the summary's Undo takes back (nil: the first pass's plain recording).
    private(set) var summaryUndoHelp: String?
    @ObservationIgnored private var directedSummaryTask: Task<Void, Never>?
    /// The project as the first pass left it, so its Undo only acts while that is still what's open.
    @ObservationIgnored private var directedState: Snapshot?
    /// The first pass as an undo step (before and after), so the Edit menu can name it.
    @ObservationIgnored private var firstPassStep: (from: Snapshot, to: Snapshot)?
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
    private(set) var tapStatus = ""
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
    /// While skimming the filmstrip: where the playhead really is (the preview shows the skimmed frame).
    private(set) var skimAnchor: Double?
    @ObservationIgnored private var skimWasPlaying = false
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

    /// Shows `template` on the canvas without changing the project: its look, motion, where the
    /// device rests, its headline and (for a headline template) no zooms, played from the start.
    /// nil puts the project back. The output shape, the ending and the cards aren't previewed.
    func previewTemplate(_ template: Template?) {
        guard input != nil else { return }
        if let template {
            if hoverResume == nil { hoverResume = (preview.time, preview.isPlaying) }
            livePreviewName = template.name
            preview.setStyle(template.style(from: style, aspect: aspect, wideDevice: deviceIsWide))
            let choice: BackgroundChoice
            switch (template.builtInLook?.background, template.builtInLook?.colors) {
            case (.solid, let c?): choice = .solid(c.0)
            case (.gradient, let c?): choice = .gradient(top: c.0, bottom: c.1)
            default: choice = .auto
            }
            Task { await preview.setBackground(choice) }
            preview.setMotion(template.motion)
            preview.setTitles(template.titles(from: liveTitles, aspect: aspect, length: preview.trimEnd - preview.trimStart,
                                              wideDevice: deviceIsWide), cards: cards)
            preview.setCameraShots(template.shots(from: liveShots, length: preview.trimEnd - preview.trimStart, trimStart: preview.trimStart))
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

    private func restorePlayback() {
        guard let r = hoverResume else { return }
        hoverResume = nil
        preview.seek(to: r.time)
        if r.playing { preview.play() } else { preview.pause() }
    }

    // MARK: Skimming

    /// Whether hovering over the filmstrip shows the frame there (S turns it off and on).
    var skimming: Bool = UserDefaults.standard.object(forKey: "timelineSkimming") as? Bool ?? true {
        didSet { UserDefaults.standard.set(skimming, forKey: "timelineSkimming") }
    }

    func toggleSkimming() {
        skimming.toggle()
        if !skimming { skim(to: nil) }
        notify(skimming ? "Skimming on: hover the filmstrip to see each frame" : "Skimming off")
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
    private(set) var exportLabel: String?
    private(set) var exportedFiles: [URL] = []
    /// While a batch runs: the presets it's exporting, in order, and which one is underway.
    private(set) var exportJobIDs: [String] = []
    private(set) var exportJobIndex = 0
    /// The presets of this batch that didn't export.
    private(set) var exportFailedIDs: Set<String> = []
    /// Stop was asked for. Kept for the whole batch: the exporter it reached may have been
    /// finishing its file, and the next file's exporter knows nothing of it.
    @ObservationIgnored private var exportStopRequested = false
    /// Progress of the job underway, 0...1.
    private(set) var exportJobProgress: Double = 0
    /// The finished (or failed) export's popover in the toolbar (not opened in Share, whose
    /// panel shows the result).
    var showExportResult = false
    var isExporting: Bool { if case .running = exportState { return true }; return false }
    @ObservationIgnored private var exporter: Exporter?
    @ObservationIgnored private var exportTask: Task<Void, Never>?
    /// A destination the save panel has just asked about replacing (so export doesn't ask again).
    @ObservationIgnored private var replaceConfirmed: URL?

    init() {
        thumbnails.configure(poster: nil, palette: [], style: style)
        preview.describeError = Self.friendly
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

    private func isBundled(_ url: URL) -> Bool { url.path.hasPrefix(Bundle.main.bundlePath + "/") }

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
    private func forgetRecent(_ url: URL) { AppWide.shared.forgetRecent(url) }

    /// Says why a file didn't open, then lets the document close a window that has nothing to
    /// show. (The screenshot harness carries on without asking.)
    private func couldntOpen(_ url: URL, because reason: String) {
        documentLog.error("couldn't open \(url.path, privacy: .public): \(reason, privacy: .public)")
        guard !Self.harness else { return }
        let alert = NSAlert()
        alert.messageText = "Couldn't open “\(url.lastPathComponent)”"
        alert.informativeText = reason
        alert.runModal()
        document?.openFailed()
    }

    /// Nothing stays selected, and no drawing or typing mode stays on, from the project before.
    private func clearSelections() {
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
    private func documentChanged() {
        guard !loadingProject else { return }
        document?.modelChanged()
    }

    /// A saved project is being put on screen (see `loadProject`).
    @ObservationIgnored private var loadingProject = false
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
            restore(Snapshot(clips: clips, motion: file.motion, aspect: file.aspect, backgroundMode: file.backgroundMode,
                             color1: color(file.color1), color2: color(file.color2), backgroundImage: file.backgroundImage,
                             backgroundVideo: file.backgroundVideo,
                             style: file.style, audio: file.audio, titles: file.titles, cards: file.cards,
                             shots: file.shots, crop: file.crop, censors: file.censors, touches: file.touches,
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
            let full = aspect.size(.hd1080)
            let w = min(gifWidth, full.width)
            return (w, Int((Double(w) * Double(full.height) / Double(full.width) / 2).rounded()) * 2)
        }
        return aspect.size(quality)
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
        preview.setAspect(spec?.aspect ?? aspect)
    }

    /// Rough output size from the encoder bitrate.
    func estimatedBytes() -> Double {
        let (w, h) = outputSize()
        let seconds = preview.outputLength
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

    private var keyMonitor: Any?

    /// Playback keys, but only when no text field, slider, picker or button has keyboard focus
    /// (so typing and keyboard navigation keep working).
    /// The preset tray has the keyboard: ← and → browse it instead of stepping frames.
    @ObservationIgnored var trayHasFocus = false

    private func handleKey(_ e: NSEvent) -> Bool {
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
    private var fpsForStepping: Int { max(1, Int(preview.frameRate.rounded())) }

    // MARK: Keyboard editing

    /// J/K/L: L plays, again for 2×, 4×, 8×; J the same backwards; K stops. The speed set in the
    /// timeline's bar comes back when the shuttle stops.
    private(set) var shuttleSpeed = 0
    @ObservationIgnored private var shuttleBaseRate: Float?
    @ObservationIgnored private var shuttleTimer: Timer?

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
    private var editPoints: [Double] {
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
    private func showTapActivity(_ a: (title: String, progress: Double?)) {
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
            case .deviceTrack(let m): return m
            }
        }
        return "Something went wrong: \(ns.localizedDescription)"
    }

    // MARK: Undo

    /// Everything the user edits: one value, so undo is a matter of keeping old ones.
    struct Snapshot: Equatable {
        var clips: [FootageClip]
        var motion: MotionPreset
        var aspect: OutputAspect
        var backgroundMode: BackgroundMode
        var color1: Color
        var color2: Color
        var backgroundImage: URL?
        var backgroundVideo: URL?
        var style: Style
        var audio: AudioSettings
        var titles: [Title]
        var cards: CardSettings
        var shots: [CameraShot]
        var crop: CropSettings
        var censors: [Censor]
        var touches: TouchSet
        var edits: EditList?
        var trim = Trim()
        var stillDuration: Double?
        var extraTracks: [DeviceTrack] = []
        var primaryPlacement = PrimaryPlacement()
        var primaryVisibleEnd: Double? = nil
        var rotationMarkers: [DeviceRotation] = []
        var foldMarkers: [DeviceFold] = []
        var outerVideo: URL? = nil
        var outerVideoOffset: Double = 0
        var captions = CaptionTrack()
        var offLanes: Set<TrackLane> = []
        var environmentImage: URL? = nil
        var callouts: [Callout] = []
        var scene: SceneChoice? = nil
    }

    /// The in and out points, in seconds of the edited video. They are kept by the preview,
    /// which everything reads them from; this is how they get into Undo and into "edited".
    struct Trim: Equatable {
        var start: Double = 0
        /// Nil: the video's end, wherever an edit puts that.
        var end: Double?

        static func == (a: Trim, b: Trim) -> Bool {
            guard abs(a.start - b.start) < 0.005 else { return false }
            switch (a.end, b.end) {
            case (nil, nil): return true
            case let (x?, y?): return abs(x - y) < 0.005
            default: return false
            }
        }
    }

    var trim: Trim { trim(start: preview.trimStart, end: preview.trimEnd) }

    private func trim(start: Double, end: Double) -> Trim {
        Trim(start: start, end: end >= preview.duration - 0.01 ? nil : end)
    }

    var snapshot: Snapshot {
        Snapshot(clips: footage?.clips ?? [], motion: motion, aspect: aspect, backgroundMode: backgroundMode, color1: color1, color2: color2,
                 backgroundImage: backgroundImage, backgroundVideo: backgroundVideo, style: style, audio: audio, titles: titles, cards: cards,
                 shots: shots, crop: crop, censors: censors, touches: touches, edits: edits, trim: trim,
                 stillDuration: preview.isStill ? preview.stillDuration : nil,
                 extraTracks: extraTracks, primaryPlacement: primaryPlacement, primaryVisibleEnd: primaryVisibleEnd,
                 rotationMarkers: rotationMarkers, foldMarkers: foldMarkers, outerVideo: outerVideo, outerVideoOffset: outerVideoOffset,
                 captions: captions, offLanes: offLanes,
                 environmentImage: environmentImage, callouts: callouts, scene: scene)
    }

    /// Moves the in or out point as one step of its own (I, O and Clear Trim).
    func setTrim(start: Double? = nil, end: Double? = nil) {
        checkpoint()
        preview.setTrim(start: start, end: end)
    }

    private var history: [Snapshot] = []
    private(set) var historyIndex = 0
    /// Goes up with every step made, undone or redone: what an agent checks to see the project
    /// is as it last saw it (see AgentBridge).
    @ObservationIgnored private(set) var revision = 0
    @ObservationIgnored private(set) var restoring = false
    /// Counts restores, so one overtaken by the next leaves the finishing to it.
    @ObservationIgnored private var restoreCount = 0
    @ObservationIgnored private var checkpointTask: Task<Void, Never>?
    @ObservationIgnored private var reduceMotionWatch: NSObjectProtocol?

    /// Starts tracking changes; called once the model exists.
    func startUndo() {
        history = [snapshot]
        historyIndex = 0
        watchSnapshot()
    }

    /// Re-arms on every change to anything in the snapshot. Changes settle for a moment
    /// before they become a step, so a slider drag is one undo.
    private func watchSnapshot() {
        withObservationTracking { _ = snapshot } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                checkpointTask?.cancel()
                checkpointTask = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(450))
                    guard !Task.isCancelled else { return }
                    self?.checkpoint()
                }
                watchSnapshot()
            }
        }
    }

    /// Folds the current state into the latest undo step, if that step already holds the
    /// current clips (otherwise the pending checkpoint will record everything together).
    private func amendLastStep() {
        guard historyIndex > 0, history.indices.contains(historyIndex), history[historyIndex].clips == footage?.clips else { return }
        history[historyIndex] = snapshot
    }

    func resetHistory() {
        history = [snapshot]
        historyIndex = 0
        revision += 1
    }

    /// An edit can move the trim (the video is now shorter than where it ended). That belongs
    /// to the edit's own step, which may have been recorded before the video was rebuilt.
    private func foldTrimIntoLastStep() {
        guard !restoring, history.indices.contains(historyIndex) else { return }
        var last = history[historyIndex]
        guard last.trim != trim else { return }
        last.trim = trim
        guard last == snapshot else { return }
        history[historyIndex] = last
        documentChanged()
    }

    func checkpoint() {
        guard !restoring, !history.isEmpty else { return }
        let now = snapshot
        guard now != history[historyIndex] else { return }
        history.removeSubrange((historyIndex + 1)...)
        history.append(now)
        if history.count > 200 { history.removeFirst(history.count - 200) }
        historyIndex = history.count - 1
        revision += 1
        documentChanged()
    }

    /// Starts a change made in several parts (some of them settling into history while the
    /// preview is rebuilt) that is to be one undo step. Returns where it starts, for `endOneStep`.
    func beginOneStep() -> Int {
        checkpoint()
        return historyIndex
    }

    /// Folds everything since `beginOneStep` into one step. Returns it (before and after), or
    /// nil if nothing changed.
    @discardableResult
    func endOneStep(from start: Int) -> (from: Snapshot, to: Snapshot)? {
        guard history.indices.contains(start) else { return nil }
        if history.count > start + 1 {
            history.removeSubrange((start + 1)...)
            historyIndex = start
        }
        checkpoint()
        return historyIndex == start + 1 ? (history[start], history[historyIndex]) : nil
    }

    /// What a style change was about, for the Undo item: the inspector's section names.
    private static func styleStepName(_ a: Style, _ b: Style) -> String {
        let size = a.deviceScale != b.deviceScale
        let place = a.deviceX != b.deviceX || a.deviceY != b.deviceY
        let turn = a.deviceYawDeg != b.deviceYawDeg || a.devicePitchDeg != b.devicePitchDeg || a.deviceRollDeg != b.deviceRollDeg
        let groups: [(Bool, String)] = [
            (a.deviceModel != b.deviceModel || a.deviceSize != b.deviceSize, "Device Model"),
            (a.flat != b.flat || a.screenOnly != b.screenOnly, "Device Style"),
            (a.lidIntro != b.lidIntro, "Lid Opening"),
            (a.deviceColor != b.deviceColor || a.clay != b.clay || a.clayColor != b.clayColor || a.deviceLogo != b.deviceLogo, "Device Finish"),
            (a.cornerRadius != b.cornerRadius || a.screenCorner != b.screenCorner, "Corner Radius"),
            (size || place || turn, [size, place, turn].filter { $0 }.count > 1 ? "Placement"
                : size ? "Device Size" : place ? "Device Position" : "Device Rotation"),
            (a.shadowSoftness != b.shadowSoftness || a.shadowOpacity != b.shadowOpacity || a.lightAngleDeg != b.lightAngleDeg
                || a.shadowBelow != b.shadowBelow || a.shadowDistance != b.shadowDistance || a.shadowTinted != b.shadowTinted
                || a.shadowTint != b.shadowTint, "Shadow"),
            (a.glow != b.glow || a.glowColor != b.glowColor, "Glow"),
            (a.cameraYawDeg != b.cameraYawDeg || a.cameraPitchDeg != b.cameraPitchDeg || a.cameraPanX != b.cameraPanX
                || a.cameraPanY != b.cameraPanY || a.cameraDistance != b.cameraDistance || a.cameraLens != b.cameraLens, "Camera"),
            (a.studio != b.studio || a.envIntensity != b.envIntensity || a.envYawDeg != b.envYawDeg || a.envPitchDeg != b.envPitchDeg
                || a.envContrast != b.envContrast || a.envBackground != b.envBackground || a.screenLight != b.screenLight, "Studio Light"),
            (a.pattern != b.pattern || a.patternColor != b.patternColor || a.patternOpacity != b.patternOpacity
                || a.patternSize != b.patternSize || a.patternWeight != b.patternWeight || a.patternRotationDeg != b.patternRotationDeg, "Pattern"),
            (a.bgVideoBlur != b.bgVideoBlur || a.bgVideoDim != b.bgVideoDim
                || a.bgImageBlur != b.bgImageBlur || a.bgImageDim != b.bgImageDim
                || a.bgGradient != b.bgGradient || a.bgGradientAngleDeg != b.bgGradientAngleDeg
                || a.bgBlend != b.bgBlend || a.bgBlendColor != b.bgBlendColor || a.bgBlendOpacity != b.bgBlendOpacity, "Background"),
            (a.bgMotion != b.bgMotion || a.bgMotionSpeed != b.bgMotionSpeed || a.bgMotionAmount != b.bgMotionAmount, "Background Motion"),
            (a.bgParallax != b.bgParallax, "Background Depth"),
            (a.bgGrain != b.bgGrain || a.grainWholeFrame != b.grainWholeFrame, "Grain"),
            (a.vignette != b.vignette || a.vignetteSoftness != b.vignetteSoftness, "Vignette"),
            (a.motionSpeed != b.motionSpeed || a.motionBounce != b.motionBounce || a.motionDelay != b.motionDelay, "Motion"),
            (a.motionBlur != b.motionBlur || a.lensBlur != b.lensBlur || a.focusOffset != b.focusOffset || a.bloom != b.bloom
                || a.bloomThreshold != b.bloomThreshold || a.bloomSpread != b.bloomSpread || a.reflection != b.reflection, "Effects"),
            (a.rippleSize != b.rippleSize || a.rippleColor != b.rippleColor || a.rippleAutoColor != b.rippleAutoColor
                || a.rippleShape != b.rippleShape || a.rippleOpacity != b.rippleOpacity
                || a.autoZoom != b.autoZoom || a.zoomHold != b.zoomHold || a.hideIndicators != b.hideIndicators, "Tap Effects"),
            (a.scrollScreen != b.scrollScreen || a.scrollTravel != b.scrollTravel || a.scrollStart != b.scrollStart
                || a.scrollDuration != b.scrollDuration, "Screenshot Scroll"),
        ]
        let changed = groups.filter(\.0).map(\.1)
        if changed.count == 1 { return changed[0] }
        return changed.count > 2 ? "Look" : "Style Change"
    }

    var canUndo: Bool { historyIndex > 0 || (!history.isEmpty && snapshot != history[historyIndex]) }
    var canRedo: Bool { historyIndex < history.count - 1 }

    /// What the step changed, for "Undo Split" style menu titles.
    private func stepName(from a: Snapshot, to b: Snapshot) -> String {
        // The first pass cuts, adds zooms and sets an ending in one step: named as a whole, not
        // after its largest part.
        if let pass = firstPassStep, a == pass.from, b == pass.to { return "Automatic Edit" }
        if let step = autoSteps.last(where: { $0.from == a && $0.to == b }) { return step.name }
        if a.edits != b.edits {
            let sa = a.edits?.segments ?? [], sb = b.edits?.segments ?? []
            let freezes = { (x: [EditSegment]) in x.filter(\.freeze).count }
            if b.edits == nil { return "Reset Edits" }
            if freezes(sb) != freezes(sa) { return "Freeze Frame" }
            if sb.count > max(1, sa.count) { return "Split" }
            if sb.count < sa.count { return "Delete Clip" }
            if a.edits?.exit != b.edits?.exit || zip(sa, sb).contains(where: { $0.transition != $1.transition }) { return "Transition" }
            if sa.map(\.id) != sb.map(\.id) { return "Reorder Clips" }
            if zip(sa, sb).contains(where: { abs($0.speed - $1.speed) > 1e-4 }) { return "Speed Change" }
            return "Clip Trim"
        }
        if a.stillDuration != b.stillDuration { return "Screenshot Length" }
        if a.extraTracks != b.extraTracks || a.primaryPlacement != b.primaryPlacement || a.primaryVisibleEnd != b.primaryVisibleEnd {
            let faces = { (s: Snapshot) in s.extraTracks.filter(\.isFaceCam).count }
            if faces(a) != faces(b) { return faces(a) < faces(b) ? "Add Face Cam" : "Delete Face Cam" }
            if a.extraTracks.count < b.extraTracks.count { return "Add Device Track" }
            if a.extraTracks.count > b.extraTracks.count { return "Delete Device Track" }
            let changed = b.extraTracks.filter { t in !a.extraTracks.contains(t) }
            return !changed.isEmpty && changed.allSatisfy(\.isFaceCam) ? "Face Cam Change" : "Device Track Change"
        }
        if a.rotationMarkers != b.rotationMarkers {
            return a.rotationMarkers.count < b.rotationMarkers.count ? "Add Rotation" : a.rotationMarkers.count > b.rotationMarkers.count ? "Delete Rotation" : "Rotation Change"
        }
        if a.foldMarkers != b.foldMarkers {
            return a.foldMarkers.count < b.foldMarkers.count ? "Add Fold" : a.foldMarkers.count > b.foldMarkers.count ? "Delete Fold" : "Fold Change"
        }
        if a.outerVideo != b.outerVideo || abs(a.outerVideoOffset - b.outerVideoOffset) > 0.005 {
            return b.outerVideo == nil ? "Clear Outer Screen" : "Outer Screen Change"
        }
        if a.offLanes != b.offLanes {
            return a.offLanes.count < b.offLanes.count ? "Turn Off Track" : "Turn On Track"
        }
        if a.captions != b.captions {
            return a.captions.cues.count < b.captions.cues.count ? "Add Captions" : a.captions.cues.count > b.captions.cues.count ? "Delete Captions" : "Caption Change"
        }
        if a.clips != b.clips { return "Clips Change" }
        if a.trim != b.trim { return "Trim" }
        if a.callouts != b.callouts {
            return a.callouts.count < b.callouts.count ? "Add Callout" : a.callouts.count > b.callouts.count ? "Delete Callout" : "Callout Change"
        }
        if a.titles != b.titles {
            // Named for what was added, removed or changed: a picture or words.
            let changed = a.titles.count < b.titles.count ? b.titles.last
                : a.titles.count > b.titles.count ? a.titles.first { t in !b.titles.contains { $0.id == t.id } }
                : zip(a.titles, b.titles).first { $0 != $1 }?.1
            let kind = changed?.isPicture == true ? "Picture" : "Title"
            return a.titles.count < b.titles.count ? "Add \(kind)" : a.titles.count > b.titles.count ? "Delete \(kind)" : "\(kind) Change"
        }
        if a.shots != b.shots {
            // A keyframe more in the camera's custom moves (Scene › Camera › Add Keyframe, or the keyframe editor).
            let keys = { (s: [CameraShot]) in s.filter { !$0.isDevice && $0.kind == .keyframes }.map(\.keys.count).reduce(0, +) }
            if a.shots.count <= b.shots.count, keys(b.shots) > keys(a.shots) { return "Add Camera Keyframe" }
            // The same moves with other keyframe values: a keyframe changed (Add Keyframe on one).
            let moves = { (s: [CameraShot]) in s.map { [$0.id.uuidString, "\($0.kind)"] } }
            if moves(a.shots) == moves(b.shots), keys(a.shots) == keys(b.shots), keys(a.shots) > 0,
               zip(a.shots, b.shots).allSatisfy({ $0.keys != $1.keys || $0 == $1 }) { return "Camera Keyframe Change" }
            return a.shots.count < b.shots.count ? "Add Camera Move" : a.shots.count > b.shots.count ? "Delete Camera Move" : "Camera Move Change"
        }
        if a.censors != b.censors { return "Blur" }
        if a.crop != b.crop { return "Crop" }
        if a.touches != b.touches { return "Taps" }
        if a.cards != b.cards { return "Intro & Outro" }
        if a.audio != b.audio { return "Audio Change" }
        if a.motion != b.motion { return "Motion Preset" }
        if a.aspect != b.aspect { return "Format" }
        if a.environmentImage != b.environmentImage { return "Studio Light" }
        if a.scene != b.scene { return "Rendered Scene" }
        if a.style != b.style { return Self.styleStepName(a.style, b.style) }
        return "Background Change"
    }

    var undoTitle: String {
        guard canUndo else { return "Undo" }
        let current = snapshot
        let base = current != history[historyIndex] ? history[historyIndex] : history[max(0, historyIndex - 1)]
        let target = current != history[historyIndex] ? current : history[historyIndex]
        return "Undo " + stepName(from: base, to: target)
    }

    var redoTitle: String {
        canRedo ? "Redo " + stepName(from: history[historyIndex], to: history[historyIndex + 1]) : "Redo"
    }

    func undo() {
        checkpoint()
        guard historyIndex > 0 else { return }
        historyIndex -= 1
        revision += 1
        restore(history[historyIndex])
        documentChanged()
    }

    func redo() {
        checkpoint()
        guard canRedo else { return }
        historyIndex += 1
        revision += 1
        restore(history[historyIndex])
        documentChanged()
    }

    // MARK: Agents' steps

    /// The steps agents made (see AgentBridge), with the undo group each was made in.
    @ObservationIgnored private var agentSteps: [(from: Snapshot, to: Snapshot, group: String?)] = []

    enum AgentStepError: Error {
        /// The step Undo (or Redo) would take is the user's, which an agent leaves alone.
        case userEditedSince(String)
        case nothingToUndo
        case nothingToRedo
    }

    /// Makes what `change` does one undo step, named "<agent>: <name>". With `group`, it joins the
    /// agent's last step when that was made in the same group and nothing changed since (several
    /// calls, one step: "<agent>: <group>"). False when nothing changed. A change that fails is
    /// taken back whole.
    func agentStep(_ name: String, agent: String, group: String? = nil, _ change: () async throws -> Void) async throws -> Bool {
        checkpoint()
        let first = historyIndex
        var start = historyIndex
        var joined = false
        if let group, historyIndex > 0, let last = agentSteps.last, last.group == group,
           last.from == history[historyIndex - 1], last.to == history[historyIndex], snapshot == history[historyIndex] {
            start = historyIndex - 1
            joined = true
        }
        let before = snapshot
        do {
            try await change()
        } catch {
            // Back to how it was, with no step for the part that was done.
            if history.count > first + 1 { history.removeSubrange((first + 1)...) }
            historyIndex = first
            revision += 1
            if snapshot != history[first] { restore(history[first]) }
            throw error
        }
        guard snapshot != before, let made = endOneStep(from: start) else { return false }
        if joined {
            agentSteps.removeLast()
            autoSteps.removeAll { $0.to == before }
        }
        agentSteps.append((made.from, made.to, group))
        if agentSteps.count > 200 { agentSteps.removeFirst(agentSteps.count - 200) }
        autoSteps.append((made.from, made.to, "\(agent): \(joined ? group ?? name : name)"))
        return true
    }

    /// Ends the agents' current group: the next step is its own, even if it names the same group.
    /// (Each note is one step; an agent that reuses the last note's group must not join it.)
    func sealAgentGroup() {
        guard let last = agentSteps.last else { return }
        agentSteps[agentSteps.count - 1] = (last.from, last.to, nil)
    }

    /// Takes back the agents' last step. Refuses when the step Undo would take is the user's.
    /// What was undone, as the Undo item named it.
    func agentUndo() throws -> String {
        checkpoint()
        guard historyIndex > 0 else { throw AgentStepError.nothingToUndo }
        let from = history[historyIndex - 1], to = history[historyIndex]
        guard agentSteps.contains(where: { $0.from == from && $0.to == to }) else { throw AgentStepError.userEditedSince(String(undoTitle.dropFirst("Undo ".count))) }
        let title = undoTitle
        undo()
        return title
    }

    /// Where the project stands now, as an agent sees it at the end of a call (see `userSteps`).
    func agentMark() -> Snapshot {
        checkpoint()
        return history[historyIndex]
    }

    /// The steps someone other than an agent made since `mark`, by name ("Undo <step>" for ones
    /// undone); nil when the history no longer reaches back to it.
    func userSteps(since mark: Snapshot) -> [String]? {
        checkpoint()
        guard history.indices.contains(historyIndex) else { return nil }
        if mark == history[historyIndex] { return [] }
        guard let i = history.lastIndex(of: mark) else { return nil }
        func agents(_ k: Int) -> Bool { agentSteps.contains { $0.from == history[k - 1] && $0.to == history[k] } }
        if i < historyIndex {
            return (i + 1...historyIndex).filter { !agents($0) }.map { stepName(from: history[$0 - 1], to: history[$0]) }
        }
        return (historyIndex + 1...i).reversed().map { "Undo " + stepName(from: history[$0 - 1], to: history[$0]) }
    }

    /// Makes again the agents' step last undone. Refuses when the step Redo would make is the user's.
    func agentRedo() throws -> String {
        checkpoint()
        guard canRedo else { throw AgentStepError.nothingToRedo }
        let from = history[historyIndex], to = history[historyIndex + 1]
        guard agentSteps.contains(where: { $0.from == from && $0.to == to }) else { throw AgentStepError.userEditedSince(String(redoTitle.dropFirst("Redo ".count))) }
        let title = redoTitle
        redo()
        return title
    }

    func restore(_ s: Snapshot) {
        restoring = true
        restoreCount += 1
        let this = restoreCount
        motion = s.motion
        aspect = s.aspect
        backgroundMode = s.backgroundMode
        color1 = s.color1
        color2 = s.color2
        backgroundImage = s.backgroundImage
        backgroundVideo = s.backgroundVideo
        environmentImage = s.environmentImage
        scene = s.scene
        style = s.style
        audio = s.audio
        titles = s.titles
        callouts = s.callouts
        cards = s.cards
        shots = s.shots
        crop = s.crop
        censors = s.censors
        touches = s.touches
        extraTracks = s.extraTracks
        primaryPlacement = s.primaryPlacement
        primaryVisibleEnd = s.primaryVisibleEnd
        rotationMarkers = s.rotationMarkers
        foldMarkers = s.foldMarkers
        outerVideo = s.outerVideo
        outerVideoOffset = s.outerVideoOffset
        captions = s.captions
        offLanes = s.offLanes
        let clipsChanged = !s.clips.isEmpty && s.clips != footage?.clips
        let stillChanged = s.stillDuration != nil && abs((s.stillDuration ?? 0) - preview.stillDuration) > 0.01
        if let d = s.stillDuration { preview.stillDuration = d }
        if clipsChanged {
            footage = Footage(s.clips)
            sourceDuration = Footage(s.clips).duration
            pauses = nil
        } else if stillChanged, let d = s.stillDuration, let url = footage?.clips.first?.url {
            footage = .single(url, duration: d)
            sourceDuration = d
        }
        // The titles, moves and sounds above are already where they were with these edits, so
        // the edits are shown as they are (not applied, which would move all of those again).
        let reloading = s.edits != edits || clipsChanged || stillChanged ? reload(edits: s.edits ?? EditList(duration: sourceDuration)) : nil
        let finish = {
            guard this == self.restoreCount else { return }
            if self.trim != s.trim { self.preview.setTrim(start: s.trim.start, end: s.trim.end ?? self.preview.duration) }
            // Stay out of history until this restore's own change notifications have settled.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { if this == self.restoreCount { self.restoring = false } }
        }
        // The trim goes back once the video it is measured along is back: rebuilding the
        // video carries the trim of the moment over to it.
        if let reloading { Task { await reloading.value; finish() } } else { finish() }
    }

    /// A saved project, by its name (`.demoanimator` is what they were called before).
    nonisolated static func isProject(_ url: URL) -> Bool { ["orbito", "demoanimator"].contains(url.pathExtension.lowercased()) }

    /// Opens a recording, a screenshot or a project. A recording or screenshot fills this window
    /// when it's empty; anything else opens in a window of its own (or brings forward the one
    /// it's already open in), so nothing here is replaced. The screenshot harness has one window
    /// and loads everything into it.
    func open(_ url: URL) {
        if Self.harness {
            if Self.isProject(url) { openProject(url) } else { loadMedia(url) }
        } else if input == nil, !Self.isProject(url) {
            loadMedia(url)
        } else {
            ProjectDocumentController.current.openFile(url)
        }
    }

    /// Makes a recording or screenshot this window's project, starting it afresh.
    func loadMedia(_ url: URL) {
        // A file that has gone (an old entry in Open Recent, a recording since moved) opens
        // nothing: what's in the window stays as it is.
        guard FileManager.default.fileExists(atPath: url.path) else {
            forgetRecent(url)
            couldntOpen(url, because: "The file isn't there any more. It may have been moved, renamed or deleted.")
            return
        }
        documentLog.info("load media \(url.lastPathComponent, privacy: .public)")
        // Scans of the recording being replaced stop here.
        cancelActivity()
        hasRecoveredChanges = false
        projectURL = nil
        savedSnapshot = nil
        mode = .style // a new recording starts by picking its look
        dismissedSuggestions = []
        directsAfterScan = directsOnOpen ?? (UserDefaults.standard.object(forKey: Self.firstPassSetting) as? Bool ?? true)
        dismissDirectedSummary()
        firstPassStep = nil
        autoSteps = []
        footage = .single(url)
        exportURL = nil
        if !isExporting { exportState = .idle }
        videoSummary = ""
        touches = TouchSet()
        activities = []
        sections = []
        pauses = nil
        edits = nil
        censors = []
        // What was made for the last recording doesn't follow to this one: its titles, camera
        // and device moves, sounds, cards and crop. (The look, motion and format carry over.)
        titles = []
        callouts = []
        captions = CaptionTrack()
        captionStatus = ""
        shots = []
        audio = AudioSettings()
        cards = CardSettings()
        crop = CropSettings()
        extraTracks = []
        primaryPlacement = PrimaryPlacement()
        primaryVisibleEnd = nil
        rotationMarkers = []
        foldMarkers = []
        outerVideo = nil
        outerVideoOffset = 0
        activeLayout = nil
        offLanes = []
        lockedLanes = []
        lockedDeviceTracks = []
        clearSelections()
        tapStatus = ""
        privacyStatus = ""
        addingTaps = false
        preview.stillDuration = MediaInput.defaultStillDuration
        Task {
            // A file that can't be read (not a video or picture, or damaged) leaves the empty
            // window with the reason, not an editor around nothing.
            guard await preview.load(url) else {
                guard input == url else { return }
                footage = nil
                resetHistory()
                couldntOpen(url, because: "It isn't a video or picture Bezelcut can read, or the file is damaged. Try a MOV or MP4 screen recording, or a PNG, JPEG or HEIC screenshot.")
                return
            }
            guard input == url else { return }
            noteRecent(url)
            sourceDuration = preview.primaryDuration
            footage = .single(url, duration: preview.primaryDuration)
            // A new recording starts on the phone it was made on (before history, so it's the
            // starting point, not a step to undo). The Model picker changes it from there.
            style.deviceSize = .matching(pixels: preview.videoSize)
            if DeviceSize.isDuoOuter(pixels: preview.videoSize) {
                style.duoPose = .closed
                style.duoFoldDeg = 0
            } else if DeviceSize.isDuoInner(pixels: preview.videoSize) {
                style.duoPose = .open
                style.duoFoldDeg = 180
            }
            if let pairedOuter = Self.recordedDuoOuter.removeValue(forKey: url) {
                style.deviceSize = .duo
                outerVideo = pairedOuter
            }
            if var recordedFolds = Self.recordedDuoFolds.removeValue(forKey: url), !recordedFolds.isEmpty {
                style.deviceSize = .duo
                // A fold at the very start is the pose the take began in (closed, then unfolded).
                if let first = recordedFolds.first, first.at <= 0 {
                    style.duoPose = first.pose
                    style.duoFoldDeg = first.foldDeg
                    recordedFolds.removeFirst()
                }
                foldMarkers = recordedFolds
            }
            // A whole computer screen (a Mac app full screen, a website) plays on a laptop; a
            // window (one recorded in Bezelcut, or one at a size no display has) floats as itself,
            // which reads larger and truer than a window shown as a laptop's whole screen; a
            // phone or tablet plays on its device.
            let size = preview.videoSize
            let window = Self.recordedWindows.contains(url)
                || (DeviceSize.isComputerScreen(pixels: size) && !DeviceSize.isWholeScreen(pixels: size))
            if DeviceSize.isComputerScreen(pixels: size) { style.deviceSize = DeviceSize.laptop(pixels: size) }
            style.screenOnly = window
            pickBezel()
            // The look taken from the window in front was made for another kind of recording (a
            // phone's, and this a website): its shape and where the device stood don't suit this
            // one (a 16:9 page opened in 9:16), so those start afresh; the look stays.
            if let was = lookFromComputer, was != DeviceSize.isComputerScreen(pixels: size) {
                aspect = .landscape
                Placement.center.apply(to: &style, resting: Self.restingScale(for: .landscape))
                style.deviceScale = Self.restingScale(for: .landscape)
            }
            lookFromComputer = nil
            documentLog.info("device for \(Int(self.preview.videoSize.width))×\(Int(self.preview.videoSize.height)): \(self.style.screenOnly ? "screen only" : "device", privacy: .public)")
            resetHistory()
            if !preview.isStill { detectTaps() }
            findRecordedIsland()
            updateSummary()
            refreshThumbnails()
            document?.projectLoaded()
        }
    }

    /// The Flat look shows the recording in an installed device picture (Settings › Device
    /// Frames) of its kind, held its way round, keeping the device and colour picked before where
    /// they fit. With none of its kind it's the drawn flat device. A model file is left alone.
    func pickBezel() {
        guard style.flat, !style.screenOnly, input != nil else { return }
        let current = Bezels.bezelID(deviceModel: style.deviceModel).flatMap { Bezels.bezel(id: $0) }
        guard current != nil || style.deviceModel.isEmpty else { return }
        let picked = Bezels.pick(forScreen: preview.videoSize, among: Bezels.devices(), current: current,
                                 size: style.deviceSize, color: style.deviceColor.title)
        let id = picked.map(Bezels.modelID) ?? ""
        if style.deviceModel != id { style.deviceModel = id }
    }

    /// The island the recording shows of its own (an earlier iPhone's is wider than the one drawn
    /// round it), for the phone's island to cover: looked for in three frames, kept when two agree.
    /// Whatever the look came with (another recording's) is replaced, also by none.
    func findRecordedIsland() {
        guard let footage else { return }
        let size = preview.videoSize, length = preview.duration
        let phone = size.height > 0 && (0.43...0.49).contains(size.width / size.height)
        Task {
            var found: (width: Float, height: Float, y: Float)?
            if phone {
                let frames = await preview.videoFrames(at: [0.1, 0.5, 0.9].map { $0 * length }, maxSize: 800)
                let seen = frames.compactMap { $0.flatMap(RecordedIsland.find) }.sorted { $0.width < $1.width }
                if seen.count >= 2 { found = seen[seen.count / 2] }
            }
            guard sameFootage(footage) else { return }
            let island = found ?? (0, 0, 0)
            if style.islandWidth != island.width || style.islandHeight != island.height || style.islandY != island.y {
                (style.islandWidth, style.islandHeight, style.islandY) = island
            }
        }
    }

    /// A new window starts with the look, motion and format of `other` (the window that was in
    /// front), as a second recording opened in one window always did. `lookFromComputer`: what
    /// `other` played (a computer's screen or a phone's), until this window's recording loads.
    func takeLook(from other: AppModel) {
        lookFromComputer = other.input == nil ? nil : DeviceSize.isComputerScreen(pixels: other.preview.videoSize)
        motion = other.motion
        aspect = other.aspect
        backgroundMode = other.backgroundMode
        color1 = other.color1
        color2 = other.color2
        backgroundImage = other.backgroundImage
        backgroundVideo = other.backgroundVideo
        style = other.style
        environmentImage = other.environmentImage
        scene = other.scene
    }

    // MARK: Taps

    var tapTimes: [Double] { editedTouches.tracks.map(\.begin) }

    /// Edited-timeline time of a recording time (for jumping to a tap).
    func editedTime(ofSource t: Double) -> Double? { edits.map { $0.editedTime(ofSource: t) } ?? t }

    // MARK: Edits

    var workingEdits: EditList { edits ?? EditList(duration: sourceDuration) }

    /// Still the same clips (lengths may fill in after loading), so a finished scan applies.
    func sameFootage(_ f: Footage) -> Bool { footage?.clips.map(\.url) == f.clips.map(\.url) }

    // MARK: Clips

    /// Asks for recordings to add after the last clip.
    func chooseClipsToAdd() {
        guard footage != nil else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Self.clipTypes
        panel.allowsMultipleSelection = true
        panel.message = "Choose recordings or screenshots to add after the last clip"
        if panel.runModal() == .OK { addClips(panel.urls) }
    }

    /// Adds recordings after the last clip, each as its own clip on the timeline, in one undo step.
    /// They must share the first clip's shape; otherwise nothing is added and the reason is shown.
    func addClips(_ urls: [URL]) {
        guard let current = footage, !urls.isEmpty else { return }
        Task {
            do {
                let added = try await checkedClips(urls, matching: shapeReference(current))
                guard sameFootage(current) else { return }
                checkpoint()
                var e = workingEdits
                var end = sourceDuration
                for clip in added {
                    e.segments.append(EditSegment(sourceStart: end, sourceEnd: end + clip.duration))
                    end += clip.duration
                }
                footage = Footage((footage?.clips ?? []) + added)
                sourceDuration = end
                pauses = nil
                reload(edits: e)
                // Find taps in the new clips too (unless they were placed by hand or imported).
                if touches.source == .detected || touches.source == .none { detectTaps(amendStep: true) }
            } catch let problem as ClipCheck.Problem {
                if case .differentShape = problem {
                    offerDifferentShapeAsDeviceTrack(urls, problem: problem)
                } else {
                    showClipProblem(problem, count: urls.count)
                }
            } catch {
                showClipProblem(error, count: urls.count)
            }
        }
    }

    /// Number of clips (recordings, or stretches of them) in the project.
    var clipCount: Int { footage?.clips.count ?? 0 }

    /// The clip (recording) under the playhead.
    var recordingAtPlayhead: Int? { recordingIndex(atSource: workingEdits.sourceTime(at: preview.time)) }

    /// The recording a timeline clip (edit segment) belongs to.
    func recording(ofSegment i: Int) -> Int? {
        let e = workingEdits
        guard e.segments.indices.contains(i) else { return nil }
        return recordingIndex(atSource: e.segments[i].sourceStart + 1e-4)
    }

    /// The name to show on timeline clip `i` if a recording starts there (only with several clips).
    func recordingStartingAt(segment i: Int) -> String? {
        guard clipCount > 1, let k = recording(ofSegment: i) else { return nil }
        if i > 0, recording(ofSegment: i - 1) == k { return nil }
        return recordingName(k)
    }

    func recordingName(_ k: Int) -> String {
        guard let clips = footage?.clips, clips.indices.contains(k) else { return "" }
        return clips[k].url.deletingPathExtension().lastPathComponent
    }

    private func recordingIndex(atSource t: Double) -> Int? {
        guard let f = footage else { return nil }
        let starts = f.starts
        return starts.indices.last { starts[$0] <= t + 1e-6 }
    }

    /// Rebuilds the clip list as `clips` (`sources[i]`: the old clip new clip i came from, nil if
    /// new) and moves edits, taps and blurs to match. One undo step unless `checkpointFirst` is off.
    private func rearrange(_ clips: [FootageClip], sources: [Int?], checkpointFirst: Bool = true,
                           adjust: (inout EditList) -> Void = { _ in }) {
        guard let old = footage else { return }
        let new = Footage(clips)
        let remap = FootageRemap(old: old, new: new, sources: sources)
        if checkpointFirst { checkpoint() }
        var e = remap.edits(workingEdits)
        adjust(&e)
        touches = remap.touches(touches)
        censors = remap.censors(censors)
        footage = new
        sourceDuration = new.duration
        pauses = nil
        selectedClip = nil
        reload(edits: e)
    }

    func moveRecording(_ k: Int, by delta: Int) {
        guard let clips = footage?.clips, clips.indices.contains(k), clips.indices.contains(k + delta) else { return }
        var order = Array(clips.indices)
        order.swapAt(k, k + delta)
        rearrange(order.map { clips[$0] }, sources: order)
    }

    func removeRecording(_ k: Int) {
        guard let clips = footage?.clips, clips.count > 1, clips.indices.contains(k) else { return }
        let order = clips.indices.filter { $0 != k }
        rearrange(order.map { clips[$0] }, sources: order)
    }

    /// Asks for recordings to put at the playhead (splitting the clip there if it's mid-clip).
    func chooseClipsToInsert() {
        guard footage != nil else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Self.clipTypes
        panel.allowsMultipleSelection = true
        panel.message = "Choose recordings to insert at the playhead"
        if panel.runModal() == .OK { insertClips(panel.urls) }
    }

    func insertClips(_ urls: [URL]) {
        guard let current = footage, !urls.isEmpty else { return }
        let source = workingEdits.sourceTime(at: preview.time)
        Task {
            do {
                let added = try await checkedClips(urls, matching: shapeReference(current))
                guard sameFootage(current), place(added, atSource: source) != nil else { return }
                if touches.source == .detected || touches.source == .none { detectTaps(amendStep: true) }
            } catch let problem as ClipCheck.Problem {
                if case .differentShape = problem {
                    offerDifferentShapeAsDeviceTrack(urls, problem: problem)
                } else {
                    showClipProblem(problem, count: urls.count)
                }
            } catch {
                showClipProblem(error, count: urls.count)
            }
        }
    }

    /// Puts `added` at recording time `source` (splitting the clip there if it's mid-clip), as one
    /// undo step; everything after moves along. Returns where the first added clip now starts.
    private func place(_ added: [FootageClip], atSource source: Double) -> Double? {
        guard var clips = footage?.clips, let k = recordingIndex(atSource: source) else { return nil }
        checkpoint()
        let local = source - Footage(clips).starts[k]
        var at = k
        if local > 0.1 && local < clips[k].duration - 0.1 {
            // Split the clip at the playhead; recording time doesn't move, so nothing else changes.
            let c = clips[k]
            clips.replaceSubrange(k...k, with: [
                FootageClip(url: c.url, duration: local, sourceIn: c.sourceIn),
                FootageClip(url: c.url, duration: c.duration - local, sourceIn: c.sourceIn + local),
            ])
            footage = Footage(clips)
            at = k + 1
        } else if local >= clips[k].duration - 0.1 {
            at = k + 1
        }
        let sources: [Int?] = Array(clips.indices[..<at]).map { $0 } + added.map { _ in nil } + Array(clips.indices[at...]).map { $0 }
        let newClips = Array(clips[..<at]) + added + Array(clips[at...])
        rearrange(newClips, sources: sources, checkpointFirst: false)
        return Footage(newClips).starts[at]
    }

    /// A take just recorded, into this project at the playhead (one undo step), with what it
    /// recorded of itself moved to where it lands: a Mac window's clicks and pointer, an agent's
    /// gestures, shortcuts as keycaps. A take of another shape is offered as a device track.
    func insertTake(_ url: URL, touches take: TouchSet?, keys: [Keystroke]) {
        guard let current = footage else { return }
        let source = workingEdits.sourceTime(at: preview.time)
        Task {
            do {
                let added = try await checkedClips([url], matching: shapeReference(current))
                guard sameFootage(current), let start = place(added, atSource: source) else { return }
                let knowsItself = take.map { !$0.tracks.isEmpty || $0.pointer != nil } ?? false
                mergeTake(take, keys: keys, at: start)
                documentLog.info("take placed at \(start) s: \(take?.tracks.count ?? 0) taps, pointer \(take?.pointer != nil), \(keys.count) keys")
                // Its own clicks are its taps; looking for drawn ones would replace them.
                if !knowsItself, touches.source == .detected || touches.source == .none { detectTaps(amendStep: true) }
            } catch let problem as ClipCheck.Problem {
                if case .differentShape = problem {
                    offerDifferentShapeAsDeviceTrack([url], problem: problem)
                } else {
                    showClipProblem(problem, count: 1)
                }
            } catch {
                showClipProblem(error, count: 1)
            }
        }
    }

    // MARK: Moving clips between Device 1 and the device rows

    /// Why video clip `i` can't go to a device row, or nil if it can.
    func cantMoveVideoClipToRow(_ i: Int) -> String? {
        let e = workingEdits
        guard e.segments.indices.contains(i) else { return "There's no such clip." }
        let seg = e.segments[i]
        if seg.freeze { return seg.isGap ? "A gap has nothing to move." : "A held frame can't move to another device." }
        if e.clipCount < 2 { return "It's the only clip of Device 1: split it first." }
        guard let k = recording(ofSegment: i), recordingIndex(atSource: seg.sourceEnd - 1e-4) == k else {
            return "This clip runs across two recordings: split it where they meet first."
        }
        if let k = recording(ofSegment: i), isScreenshot(k) { return "Screenshots stay on Device 1." }
        return nil
    }

    /// Moves video clip `i` onto a device row (nil: a new device of its own) at the same time.
    /// Device 1 is left with a gap there (or ends sooner, for its last clip). Its sound goes along
    /// as a Voice clip; its taps and blurs stay with Device 1's recording, so they're dropped.
    func moveVideoClipToRow(_ i: Int, row: UUID?) {
        if let why = cantMoveVideoClipToRow(i) { notify(why); return }
        guard !refuseLocked(.video), let f = footage, let k = recording(ofSegment: i) else { return }
        let e = workingEdits, seg = e.segments[i], start = e.starts[i]
        let clip = f.clips[k], offset = Footage(f.clips).starts[k]
        let fileStart = seg.sourceStart - offset + clip.sourceIn, fileEnd = seg.sourceEnd - offset + clip.sourceIn
        let leader = row.flatMap { r in extraTracks.first { $0.id == r } ?? extraTracks.first { $0.row == r } }
        if let leader, let hit = extraTracks.first(where: { $0.row == leader.row && $0.start < start + seg.duration - 0.01 && start < $0.start + $0.duration - 0.01 }) {
            notify("\(trackTitle(hit)) plays there at the same time. Choose another track, or a new one.")
            return
        }
        Task {
            var track: DeviceTrack
            if let leader {
                track = DeviceTrack(url: clip.url, duration: seg.duration, start: start)
                track.takeDevice(of: leader)
                track.lane = leader.row
            } else {
                guard let made = try? await makeDeviceTrack(clip.url, index: deviceRows.count) else {
                    notify("Couldn't read \(clip.url.lastPathComponent).")
                    return
                }
                track = made
                track.start = start
                track.duration = seg.duration
            }
            // A clip at another speed keeps it: the track plays its stretch of the file through an edit.
            if abs(seg.speed - 1) > 1e-4 {
                var own = EditList(duration: fileEnd)
                own.segments = [EditSegment(sourceStart: fileStart, sourceEnd: fileEnd, speed: seg.speed)]
                track.edits = own
                track.sourceIn = 0
            } else {
                track.sourceIn = fileStart
            }
            let hasSound = (try? await AVURLAsset(url: clip.url).loadTracks(withMediaType: .audio).isEmpty == false) ?? false
            var left = workingEdits
            guard left.segments.indices.contains(i), left.segments[i].id == seg.id else { return }
            if !left.deleteLeavingGap(segment: i) { left.delete(segment: i) }
            let step = beginOneStep()
            let first = deviceTracks.isEmpty
            extraTracks.append(track)
            if hasSound, audio.recordingVolume > 0 {
                var sound = AudioClip(url: clip.url, lane: .voice, start: start - preview.trimStart)
                sound.sourceIn = fileStart
                sound.duration = seg.duration
                sound.speed = seg.speed
                sound.volume = audio.recordingVolume
                audio.clips.append(sound)
                loadAudioInfo(clip.url)
            }
            if first, leader == nil { applyLayoutWithoutCheckpoint(.sideBySide) }
            selectedClip = nil
            await applyEdits(left)
            endOneStep(from: step)
            selection = .deviceTrack(track.id)
            updateSummary()
        }
    }

    /// Why a device-row clip can't go onto Device 1, or nil.
    func cantMoveDeviceClipToVideo(_ id: UUID) -> String? {
        guard let t = extraTracks.first(where: { $0.id == id }) else { return "There's no such clip." }
        if t.isFaceCam { return "A face cam stays a bubble." }
        if t.url.isStillImage { return "Add a screenshot to Device 1 with Import." }
        if t.edits != nil { return "This clip has cuts of its own: it can't join Device 1's recording as it is." }
        if footage == nil || !canEdit { return "Device 1 shows a screenshot: only recordings take more clips." }
        return nil
    }

    /// Moves a device-row clip onto Device 1 at its time: Device 1's clips from there on move
    /// later to make room. Only a recording of Device 1's shape fits.
    func moveDeviceClipToVideo(_ id: UUID) {
        if let why = cantMoveDeviceClipToVideo(id) { notify(why); return }
        guard !refuseLocked(.video), let t = extraTracks.first(where: { $0.id == id }), let current = footage else { return }
        let source = workingEdits.sourceTime(at: t.start)
        Task {
            do {
                var added = try await checkedClips([t.url], matching: shapeReference(current))
                guard sameFootage(current), !added.isEmpty else { return }
                added[0] = FootageClip(url: t.url, duration: min(t.duration, added[0].duration - t.sourceIn), sourceIn: t.sourceIn)
                let step = beginOneStep()
                removeDeviceTrack(id)
                _ = place(added, atSource: source)
                endOneStep(from: step)
                notify("Moved onto Device 1")
            } catch let problem as ClipCheck.Problem {
                if case .differentShape = problem {
                    notify("That recording is a different shape from Device 1's, so it stays on its own device.")
                } else {
                    showClipProblem(problem, count: 1)
                }
            } catch {
                showClipProblem(error, count: 1)
            }
        }
    }

    /// Adds a take's taps, pointer and keycaps, its times moved on by `start` (recording seconds).
    private func mergeTake(_ take: TouchSet?, keys: [Keystroke], at start: Double) {
        if let take, !take.tracks.isEmpty || take.pointer != nil {
            let shift = Float(start)
            var merged = touches
            merged.tracks += take.tracks.map { TouchTrack(points: $0.points.map { TouchPoint(t: $0.t + shift, x: $0.x, y: $0.y) }) }
            merged.tracks.sort { $0.begin < $1.begin }
            if let p = take.pointer?.remapped({ $0 + start }) {
                if var have = merged.pointer {
                    have.path = TouchTrack(points: (have.path.points + p.path.points).sorted { $0.t < $1.t })
                    merged.pointer = have
                } else {
                    merged.pointer = p
                }
            }
            if !take.tracks.isEmpty, merged.source == .none { merged.source = take.source }
            touches = merged
        }
        if !keys.isEmpty {
            // Keycaps are titles, in the edited video's time.
            let t0 = preview.trimStart
            let moved = keys.map { Keystroke(t: $0.t + start, keys: $0.keys) }
            titles += Keystrokes.titles(moved).map { title in
                var t = title
                t.start = max(0, (workingEdits.editedTime(ofSource: title.start) ?? title.start) - t0)
                return t
            }
        }
    }

    /// Swaps in another recording for clip `k` (a new take, say): edits, taps and blurs keep their
    /// times where they still fit.
    func chooseReplacement(for k: Int) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Self.clipTypes
        panel.message = "Choose the recording to use instead of “\(recordingName(k))”"
        if panel.runModal() == .OK, let url = panel.url { replaceRecording(k, with: url) }
    }

    func replaceRecording(_ k: Int, with url: URL) {
        guard let current = footage, current.clips.indices.contains(k) else { return }
        Task {
            do {
                // Must fit the other clips (a project's only clip can be swapped for anything).
                var others = current
                others.clips.remove(at: k)
                let new = try await checkedClips([url], matching: others.clips.isEmpty ? url : shapeReference(others))
                guard sameFootage(current), var clips = footage?.clips else { return }
                clips[k] = new[0]
                rearrange(clips, sources: Array(clips.indices))
                if touches.source == .detected || touches.source == .none { detectTaps(amendStep: true) }
            } catch {
                showClipProblem(error, count: 1)
            }
        }
    }

    static let clipTypes: [UTType] = [.movie, .mpeg4Movie, .quickTimeMovie, .png, .jpeg, .heic, .image]

    /// The clip new ones must match: the first recording (screenshots are turned to fit it), else the first clip.
    private func shapeReference(_ f: Footage) -> URL {
        (f.clips.first { !MediaInput.isImage($0.url) } ?? f.clips[0]).url
    }

    func isScreenshot(_ k: Int) -> Bool {
        guard let clips = footage?.clips, clips.indices.contains(k) else { return false }
        return MediaInput.isImage(clips[k].url)
    }

    func hold(of k: Int) -> Double { footage?.clips.indices.contains(k) == true ? footage!.clips[k].duration : 0 }

    /// How long a screenshot clip stays on screen. Its clip on the timeline grows or shrinks with it.
    func setHold(_ k: Int, seconds: Double) {
        guard isScreenshot(k), var clips = footage?.clips else { return }
        let old = clips[k].duration
        clips[k].duration = min(StillClip.maxHold, max(0.5, seconds))
        let start = Footage(clips).starts[k], now = clips[k].duration
        rearrange(clips, sources: Array(clips.indices)) { e in
            // A clip that showed the whole screenshot keeps showing all of it.
            for i in e.segments.indices where !e.segments[i].freeze
                && abs(e.segments[i].sourceStart - start) < 1e-3 && abs(e.segments[i].sourceEnd - (start + min(old, now))) < 1e-3 {
                e.segments[i].sourceEnd = start + now
            }
        }
    }

    /// Reads each file and checks it can share the device with `reference`.
    private func checkedClips(_ urls: [URL], matching reference: URL) async throws -> [FootageClip] {
        let ref = try await ClipCheck.info(reference)
        var out: [FootageClip] = []
        for url in urls {
            let info = try await ClipCheck.info(url)
            try ClipCheck.check(info, against: ref)
            out.append(FootageClip(url: url, duration: info.duration))
        }
        return out
    }

    private func showClipProblem(_ error: Error, count: Int) {
        let alert = NSAlert()
        alert.messageText = count == 1 ? "Couldn't use that recording" : "Couldn't use those recordings"
        alert.informativeText = (error as? ClipCheck.Problem)?.description ?? Self.friendly(error)
        alert.runModal()
    }

    // MARK: Pauses

    /// Still stretches of the recording (recording seconds), once found.
    private(set) var pauses: [Pause]?
    private(set) var findingPauses = false
    /// While the Trim Pauses popover is open: how long each pause would keep (the timeline
    /// highlights what would go).
    var pausePreviewKeep: Double?

    func findPauses() {
        guard let footage, !preview.isStill, !findingPauses else { return }
        findingPauses = true
        let taps = touches.tracks.map(\.begin)
        Task {
            defer { findingPauses = false }
            let found = (try? await IdleDetection.find(footage, breaks: taps)) ?? []
            guard sameFootage(footage) else { return }
            pauses = found
        }
    }

    /// Finds the pauses if they aren't known yet, and waits for them.
    func ensurePauses() async {
        guard let footage, !preview.isStill, pauses == nil else { return }
        let found = (try? await IdleDetection.find(footage, breaks: touches.tracks.map(\.begin))) ?? []
        guard sameFootage(footage), pauses == nil else { return }
        pauses = found
    }

    /// The recording time trimming would remove, keeping `keep` seconds of each pause
    /// (skipping pauses that have already been cut from the current edits).
    func pauseCuts(keep: Double) -> [Pause] {
        let e = workingEdits
        // A foldable's fold is part of the action, though the screen recorded shows nothing of
        // it (the phone turns, and the cover's recording is another file): it's never cut, nor
        // the moment before it and a beat on the screen it lights.
        let folds = foldMarkers.map { fold -> Pause in
            let at = e.sourceTime(at: fold.at)
            return Pause(start: at - 0.4, end: at + fold.duration + 1.0)
        }
        return IdleDetection.cuts(IdleDetection.cuts(for: pauses ?? [], keep: keep, sourceDuration: sourceDuration), keeping: folds).filter { p in
            e.editedSpans(sourceStart: p.start, sourceEnd: p.end).reduce(0) { $0 + ($1.1 - $1.0) } > 0.05
        }
    }

    /// The edited video's length after trimming.
    func durationAfterTrimmingPauses(keep: Double) -> Double {
        var e = workingEdits
        e.removeSource(pauseCuts(keep: keep))
        return e.duration
    }

    /// The edited timeline ranges trimming would remove (for highlighting).
    func pauseHighlights(keep: Double) -> [ClosedRange<Double>] {
        let e = workingEdits
        return pauseCuts(keep: keep).compactMap { p in
            guard let a = e.editedTime(ofSource: p.start), let b = e.editedTime(ofSource: max(p.start, p.end - 0.001)), b > a else { return nil }
            return a...b
        }
    }

    func trimPauses(keep: Double) {
        let cuts = pauseCuts(keep: keep)
        guard !cuts.isEmpty else { return }
        var e = workingEdits
        e.removeSource(cuts)
        apply(e)
    }

    /// Segments for the timeline: start, length and a badge ("2×", "Freeze").
    /// The edited video's clips, each with its segment's id so views keep track of it across edits.
    var clipSegments: [(id: UUID, start: Double, duration: Double, label: String?)] {
        guard let edits else { return [] }
        return zip(edits.segments, edits.starts).map { s, start in
            let label: String? = s.isGap ? "Gap" : s.freeze ? "Freeze" : s.speed != 1 ? String(format: s.speed < 1 ? "%.2g×" : "%g×", s.speed) : nil
            return (s.id, start, s.duration, label)
        }
    }

    var canEdit: Bool { input != nil && !preview.isStill && sourceDuration > 0 }
    var hasEdits: Bool { edits != nil }
    var canDeleteClip: Bool {
        if let id = editableDeviceTrack { return (extraTracks.first { $0.id == id }?.edits?.segments.count ?? 1) > 1 }
        return (edits?.segments.count ?? 1) > 1
    }

    private func apply(_ new: EditList) {
        checkpoint()
        if effectsFollowClips { ripple(from: workingEdits, to: new) }
        reload(edits: new)
    }

    /// `new` as the edit, as the timeline's own edits make it (titles, moves and audio follow
    /// their footage), once the preview has it.
    func applyEdits(_ new: EditList) async {
        checkpoint()
        ripple(from: workingEdits, to: new)
        await reload(edits: new)?.value
    }

    /// Keeps titles, moves and audio with the footage they sit on when clips are cut, moved,
    /// sped up or frozen: each start and end follows its recording moment to where it now plays.
    /// Something whose footage was deleted moves to where the cut is. (Blurs are kept in
    /// recording time already.)
    func ripple(from old: EditList, to new: EditList) {
        guard old != new else { return }
        let t0 = preview.trimStart
        func map(_ out: Double) -> Double {
            guard old.segmentIndex(at: t0 + out) != nil else { return out }
            return max(0, old.moved(t0 + out, to: new) - t0)
        }
        for i in titles.indices {
            let a = max(0, map(titles[i].start)), b = map(titles[i].start + titles[i].duration)
            titles[i].start = a
            titles[i].duration = b - a > 0.3 ? b - a : titles[i].duration
        }
        for i in callouts.indices {
            let a = max(0, map(callouts[i].start)), b = map(callouts[i].end)
            callouts[i].start = a
            callouts[i].duration = b - a > 0.3 ? b - a : callouts[i].duration
        }
        shots = shots.map { $0.rippled(map) }
        for i in audio.clips.indices where audio.clips[i].lane != .music || audio.clips[i].start > 0.01 {
            audio.clips[i].start = max(0, map(audio.clips[i].start))
        }
        // Captions, rotation markers and device tracks are timed from the start of the video
        // (not the trim). A time from the recording's end on (a Sequence device, Device 1's
        // handoff) moves with the end, by however much the recording got longer or shorter.
        let grew = new.duration - old.duration
        func mapAbsolute(_ t: Double) -> Double {
            t >= old.duration - 1e-3 ? t + grew : max(0, map(t - t0) + t0)
        }
        var cues = captions.cues
        for i in cues.indices {
            let a = mapAbsolute(cues[i].start), b = mapAbsolute(cues[i].end)
            if b - a > 0.15 {
                cues[i].words = cues[i].words.map { w in
                    CaptionWord(text: w.text, start: min(max(a, mapAbsolute(w.start)), b), end: min(max(a, mapAbsolute(w.end)), b))
                }
                cues[i].start = a
                cues[i].end = b
            } else {
                // Its speech was cut: it keeps its length where the cut is, as a title does.
                cues[i].retime(start: a, end: a + cues[i].duration)
            }
        }
        if cues != captions.cues { captions.cues = cues }
        var markers = rotationMarkers
        for i in markers.indices { markers[i].at = mapAbsolute(markers[i].at) }
        if markers != rotationMarkers { rotationMarkers = markers }
        var folds = foldMarkers
        for i in folds.indices { folds[i].at = mapAbsolute(folds[i].at) }
        if folds != foldMarkers { foldMarkers = folds }
        var tracks = extraTracks
        for i in tracks.indices {
            // A device's own rotations go with it.
            let shift = mapAbsolute(tracks[i].start) - tracks[i].start
            tracks[i].start += shift
            for k in tracks[i].rotationMarkers.indices { tracks[i].rotationMarkers[k].at += shift }
        }
        if tracks != extraTracks { extraTracks = tracks }
        if let end = primaryVisibleEnd { primaryVisibleEnd = mapAbsolute(end) }
    }

    /// Shows `new` (nil when it's the untouched recording) without recording an undo step.
    /// Returns the task that rebuilds the preview, for a caller that has to wait for it.
    @discardableResult
    func reload(edits new: EditList) -> Task<Void, Never>? {
        let identity = new.isIdentity(sourceDuration: sourceDuration)
        edits = identity ? nil : new
        if let i = selectedClip, (edits?.segments.count ?? 1) <= i { selectedClip = nil }
        guard let footage else { return nil }
        let target = edits
        return Task {
            await preview.load(footage, edits: target)
            foldTrimIntoLastStep()
            preview.setTouches(editedTouches)
            pushCensors()
            updateSummary()
        }
    }

    func splitAtPlayhead() {
        // A selected audio clip under the playhead splits instead of the video.
        if selectedAudio != nil, splitAudioAtPlayhead() { return }
        // So does a selected device track's recording.
        if let id = editableDeviceTrack {
            editDeviceTrack(id, "Split") { e, t in e.split(at: t) }
            return
        }
        guard canEdit else {
            if splitAudioAtPlayhead() { return }
            notify(preview.isStill ? "A screenshot has nothing to split. Split works on recordings and on audio clips."
                                   : "Open a recording to split it.")
            return
        }
        var e = workingEdits
        if e.split(at: preview.time) { apply(e) } else if !splitAudioAtPlayhead() {
            notify("Move the playhead inside a clip to split it (not on a cut or an end).")
        }
    }

    /// The clip edits act on: the selected one, else the one under the playhead.
    private func targetClip(in e: EditList) -> Int? {
        if let i = selectedClip, e.segments.indices.contains(i) { return i }
        return e.segmentIndex(at: preview.time)
    }

    func deleteClipAtPlayhead() {
        if let id = editableDeviceTrack {
            editDeviceTrack(id, "Delete Clip") { e, t in
                guard e.segments.count > 1, let i = e.segmentIndex(at: t) else { return false }
                e.delete(segment: i)
                return true
            }
            return
        }
        checkpoint()
        var e = workingEdits
        if let i = targetClip(in: e), e.segments[i].isGap { deleteGap(i); return }
        guard let i = targetClip(in: e), e.clipCount > 1 else {
            notify("There's only one clip, so there's nothing to delete. Split it first (⌘B), then delete a part.")
            return
        }
        e.delete(segment: i)
        selectedClip = nil
        apply(e)
    }

    // MARK: Gaps

    /// ⌫: deletes the picked clip (else the one under the playhead) but leaves its time as a gap,
    /// where the background shows, so nothing after it moves. On a gap, closes it.
    func deleteClipLeavingGap() {
        if editableDeviceTrack != nil { deleteClipAtPlayhead(); return }
        guard !refuseLocked(.video) else { return }
        var e = workingEdits
        guard let i = targetClip(in: e) else { return }
        if e.segments[i].isGap { deleteGap(i); return }
        guard e.deleteLeavingGap(segment: i) else {
            notify(i == e.segments.count - 1 && e.clipCount > 1
                   ? "Nothing comes after the last clip, so there's no gap to keep: use Ripple Delete (⇧⌫)."
                   : "There's only one clip, so there's nothing to delete. Split it first (⌘B), then delete a part.")
            return
        }
        apply(e)
    }

    /// Removes gap `i`: what follows moves up.
    func deleteGap(_ i: Int) {
        guard !refuseLocked(.video) else { return }
        var e = workingEdits
        guard e.deleteGap(segment: i) else { return }
        selectedClip = nil
        apply(e)
    }

    var hasGaps: Bool { edits?.hasGaps ?? false }

    /// The Position tool's drop: clip `i` moved `d` seconds in time, leaving or closing gaps;
    /// ⇧ (`rippleLater`) takes everything after it along.
    func positionClip(_ i: Int, by d: Double, rippleLater: Bool) {
        guard !refuseLocked(.video) else { return }
        var e = workingEdits
        let moved = e.position(segment: i, by: d, rippleLater: rippleLater)
        guard abs(moved) > 1e-3 else {
            if abs(d) > 0.05 {
                notify(d < 0 ? "There's no gap before this clip to move into." : "The next clip is in the way: ⇧-drag to move it along too.")
            }
            return
        }
        if abs(moved - d) > 0.05 { notify("Moved as far as the gap goes") }
        selectedClip = nil
        apply(e)
    }

    /// Removes every gap on the video track.
    func closeGaps() {
        guard !refuseLocked(.video) else { return }
        var e = workingEdits
        guard e.closeGaps() else { notify("There are no gaps on the video track."); return }
        selectedClip = nil
        apply(e)
        notify("Gaps closed")
    }

    /// Removes the trimmed-in range [in, out) from the middle of the video.
    func cutTrimmedRange() {
        let start = preview.trimStart, end = preview.trimEnd
        guard start > 0.02 || end < preview.duration - 0.02 else {
            notify("Set an In or Out point first (I / O, or drag the trim handles) to cut a range.")
            return
        }
        var e = workingEdits
        e.cut(from: start, to: end)
        checkpoint()
        if effectsFollowClips { ripple(from: workingEdits, to: e) }
        let task = reload(edits: e)
        Task {
            await task?.value
            preview.setTrim(start: 0, end: preview.duration)
        }
    }

    /// The transition into clip `i` (from the clip before it), nil for a plain cut.
    func transition(intoClip i: Int) -> TransitionKind? {
        guard let e = edits, e.segments.indices.contains(i), i > 0 else { return nil }
        return e.segments[i].transition
    }

    /// Sets how the device leaves clip `i - 1` and arrives in clip `i` (nil: a plain cut).
    /// Only the device moves, so the video isn't rebuilt.
    func setTransition(_ kind: TransitionKind?, intoClip i: Int) {
        guard var e = edits, e.segments.indices.contains(i), i > 0 else { NSSound.beep(); return }
        checkpoint()
        e.segments[i].transition = kind
        edits = e
        preview.setEdits(e)
    }

    /// How the device arrives at the start of the video (nil: as the motion preset brings it).
    var entrance: TransitionKind? { edits?.segments.first?.transition }
    /// How the device leaves at the end (nil: it stays).
    var exitMove: TransitionKind? { edits?.exit }

    func setEntrance(_ kind: TransitionKind?) {
        checkpoint()
        var e = workingEdits
        guard !e.segments.isEmpty else { return }
        e.segments[0].transition = kind
        edits = e.isIdentity(sourceDuration: sourceDuration) ? nil : e
        preview.setEdits(edits)
    }

    /// `step: false` when it's part of a larger change that is one undo step already.
    func setExit(_ kind: TransitionKind?, step: Bool = true) {
        if step { checkpoint() }
        var e = workingEdits
        e.exit = kind
        edits = e.isIdentity(sourceDuration: sourceDuration) ? nil : e
        preview.setEdits(edits)
    }

    /// The same transition at every cut.
    func setTransitionAtAllCuts(_ kind: TransitionKind?) {
        guard var e = edits, e.segments.count > 1 else { NSSound.beep(); return }
        checkpoint()
        for i in e.segments.indices.dropFirst() { e.segments[i].transition = kind }
        edits = e
        preview.setEdits(e)
    }

    /// Moves clip `i`'s start (`leading`) or end to edited time `t`, as one undo step. For a
    /// freeze, the end sets how long it holds. Beeps when the clip can't grow that way.
    func trimClip(_ i: Int, leading: Bool, toEdited t: Double) {
        var e = workingEdits
        guard e.segments.indices.contains(i) else { return }
        let seg = e.segments[i], start = e.starts[i], end = start + seg.duration
        if seg.freeze {
            guard !leading else { NSSound.beep(); return }
            checkpoint()
            e.setHold(t - start, segment: i)
            apply(e)
            return
        }
        // Edited seconds on the clip are recording seconds times its speed.
        let changed = leading
            ? e.trim(segment: i, sourceStart: seg.sourceStart + (t - start) * seg.speed, recordingLength: sourceDuration)
            : e.trim(segment: i, sourceEnd: seg.sourceEnd + (t - end) * seg.speed, recordingLength: sourceDuration)
        guard changed else { NSSound.beep(); return }
        checkpoint()
        apply(e)
    }

    /// Slips clip `i`: it shows `seconds` of recording later (earlier when negative), in the same
    /// place for the same time. Nothing else on the timeline moves (the taps go with the footage,
    /// as they're part of it). Beeps when the clip can't slip that way.
    func slipClip(_ i: Int, by seconds: Double) {
        var e = workingEdits
        guard !refuseLocked(.video), e.slip(segment: i, by: seconds, recordingLength: sourceDuration) else { NSSound.beep(); return }
        checkpoint()
        reload(edits: e)
    }

    /// What clip `i` would show (recording seconds, from the clip's recording start) slipped by
    /// `seconds`, as far as it can go; nil when it can't slip that way at all.
    func slipPreview(_ i: Int, by seconds: Double) -> ClosedRange<Double>? {
        var e = workingEdits
        guard e.slip(segment: i, by: seconds, recordingLength: sourceDuration) else { return nil }
        let seg = e.segments[i]
        // In that recording's own seconds (the footage runs several recordings end to end).
        let starts = footage?.starts ?? [0]
        let k = starts.lastIndex { $0 <= seg.sourceStart + 1e-6 } ?? 0
        let base = starts[k] - (footage?.clips.indices.contains(k) == true ? footage!.clips[k].sourceIn : 0)
        return (seg.sourceStart - base)...(seg.sourceEnd - base)
    }

    /// The cut before clip `i` can be moved (both clips are footage, not a held frame).
    func canRoll(before i: Int) -> Bool {
        guard let e = edits, i > 0, e.segments.indices.contains(i) else { return false }
        return !e.segments[i - 1].freeze && !e.segments[i].freeze
    }

    /// Moves the cut before clip `i` to edited time `t`: the clip before it gets longer by as much
    /// as clip `i` gets shorter (or the other way), so nothing after the cut moves, and titles and
    /// moves stay where they are. Beeps when it can't move that way.
    func rollCut(before i: Int, toEdited t: Double) {
        var e = workingEdits
        guard i > 0, e.segments.indices.contains(i), !refuseLocked(.video),
              e.roll(cut: i - 1, by: t - e.starts[i], recordingLength: sourceDuration) else { NSSound.beep(); return }
        checkpoint()
        reload(edits: e)
    }

    /// Moves clip `from` to play before the clip at `to` (`to` = the clip count: last).
    func moveClip(_ from: Int, to: Int) {
        var e = workingEdits
        guard e.segments.indices.contains(from), to != from, to != from + 1 else { return }
        checkpoint()
        e.move(segment: from, to: to)
        selectedClip = e.segments.firstIndex { $0.id == edits?.segments[from].id }
        apply(e)
    }

    func setClipSpeed(_ speed: Double) {
        if let id = editableDeviceTrack {
            editDeviceTrack(id, "Speed") { e, t in
                guard let i = e.segmentIndex(at: t), !e.segments[i].freeze else { return false }
                e.setSpeed(speed, segment: i)
                return true
            }
            return
        }
        checkpoint()
        var e = workingEdits
        guard let i = targetClip(in: e), !e.segments[i].freeze else { NSSound.beep(); return }
        e.setSpeed(speed, segment: i)
        apply(e)
    }

    var speedAtPlayhead: Double? {
        if let id = editableDeviceTrack, let t = extraTracks.first(where: { $0.id == id }) {
            guard let e = t.edits else { return 1 }
            guard let i = e.segmentIndex(at: preview.time - t.start + t.sourceIn) else { return nil }
            return e.segments[i].freeze ? nil : e.segments[i].speed
        }
        guard let e = edits, let i = targetClip(in: e) else { return edits == nil ? 1 : nil }
        return e.segments[i].freeze ? nil : e.segments[i].speed
    }

    func freezeAtPlayhead(seconds: Double) {
        if let id = editableDeviceTrack {
            editDeviceTrack(id, "Freeze Frame") { e, t in e.freeze(at: t, seconds: seconds); return true }
            return
        }
        var e = workingEdits
        e.freeze(at: preview.time, seconds: seconds)
        apply(e)
    }

    /// How long a screenshot project plays. Titles and moves keep their times.
    /// (The screenshot's own length, `primaryDuration`: device tracks can make the scene longer.)
    func setStillLength(_ seconds: Double) {
        guard preview.isStill, let f = footage, f.clips.count == 1, abs(seconds - preview.primaryDuration) > 0.01 else { return }
        checkpoint()
        let url = f.clips[0].url
        preview.stillDuration = seconds
        sourceDuration = seconds
        footage = .single(url, duration: seconds)
        Task {
            await preview.load(.single(url, duration: seconds), edits: nil)
            sourceDuration = preview.primaryDuration
            footage = .single(url, duration: preview.primaryDuration)
        }
    }

    func resetEdits() { apply(EditList(duration: sourceDuration)) }

    /// `amendStep`: the result belongs to the change just made (adding clips), so it joins that
    /// undo step instead of becoming one of its own.
    func detectTaps(amendStep: Bool = false) {
        guard let footage, !preview.isStill else { return }
        detectingTaps = true
        tapStatus = ""
        showTapActivity(("Looking for taps", 0))
        // Only the latest scan reports progress and clears up after itself: one still winding
        // down (for a recording since replaced) must not switch off the scan that followed it.
        tapScan += 1
        let scan = tapScan
        tapTask = Task {
            // The first pass belongs to the scan a new recording opens with, whether or not it got to run.
            defer {
                if scan == tapScan {
                    if detectingTaps { tapActivity = nil; if !scanningPrivacy { activity = nil } }
                    detectingTaps = false
                    directsAfterScan = false
                }
            }
            do {
                // A Mac window's recording knows its clicks: those are the taps. Anything else is
                // looked through for touch indicators recorded into it.
                let recorded = footage.clips.count == 1 ? Self.recordedTouches.removeValue(forKey: footage.clips[0].url) : nil
                // Its shortcuts, as keycaps (a new recording: its times are the video's).
                if footage.clips.count == 1, let keys = Self.recordedKeys.removeValue(forKey: footage.clips[0].url) {
                    titles += Keystrokes.titles(keys)
                }
                let found: TouchSet
                if let recorded {
                    found = recorded
                } else {
                    found = try await TouchDetection.detect(footage) { p in
                        Task { @MainActor in if self.detectingTaps, scan == self.tapScan { self.showTapActivity(("Looking for taps", p)) } }
                    }
                }
                try Task.checkCancellation()
                guard self.sameFootage(footage), scan == tapScan else { return }
                // No touch indicators (a Simulator recording): look for where the screen changes,
                // so there is still something to suggest zooms from.
                if found.isEmpty, touches.isEmpty {
                    let moments = try await ActivityDetection.find(footage) { p in
                        Task { @MainActor in
                            if self.detectingTaps, scan == self.tapScan { self.showTapActivity(("Looking for moments to zoom in on", p)) }
                        }
                    }
                    try Task.checkCancellation()
                    guard self.sameFootage(footage), scan == tapScan else { return }
                    activities = moments
                } else {
                    activities = []
                    sections = []
                }
                if touches.source == .manual || touches.source == .imported, found.isEmpty {
                    tapStatus = "No recorded touch indicators found"
                } else {
                    let firstScan = history.count == 1
                    // Found on the file as recorded: turned as the recording is.
                    touches = CropSettings.turn(found, by: crop.turns)
                    // Recorded clicks drew nothing into the video to paint over.
                    style.hideIndicators = !found.isEmpty && recorded == nil
                    let n = found.tracks.count
                    tapStatus = found.isEmpty ? "" : recorded != nil ? "\(n) click\(n == 1 ? "" : "s") recorded. Ripples added."
                        : "Found \(n) tap\(n == 1 ? "" : "s") in the recording. Ripples added."
                    // Detection on open is part of loading, not a step to undo.
                    if firstScan { resetHistory() } else if amendStep { amendLastStep() }
                    // (Not `firstScan`: the backdrop picked from the video can settle into an undo
                    // step of its own while the scan runs.)
                    if directsAfterScan {
                        directsAfterScan = false
                        showTapActivity(("Directing the video", nil))
                        await directFirstPass(footage)
                    }
                }
            } catch {
                tapStatus = error is CancellationError ? "" : Self.friendly(error)
            }
        }
    }

    /// The first pass over a newly opened recording, so its first export already moves: long
    /// pauses are shortened, the suggested zooms are added and the device leaves at the end.
    /// Together they are one undo step: Undo brings back the plain recording.
    private func directFirstPass(_ footage: Footage) async {
        let still = (try? await IdleDetection.find(footage, breaks: touches.tracks.map(\.begin))) ?? []
        // Only on the recording as it was opened: not if it was swapped, cut or given moves meanwhile.
        guard sameFootage(footage), !Task.isCancelled, edits == nil, shots.isEmpty else { return }
        // Whatever settled while scanning (the backdrop picked from the video, a look chosen
        // already) is the plain recording that Undo returns to; nothing below adds a step.
        checkpoint()
        let plain = historyIndex
        pauses = still
        // A second of each pause stays: longer than Trim Pauses keeps by default, since nobody asked.
        // The ending needs room: time for the camera to pull back from a last zoom, a beat on
        // the result, and the device leaving.
        let tail = 2.6
        let cuts = pauseCuts(keep: 1.0).compactMap { cut -> Pause? in
            guard cut.end >= sourceDuration - 0.05 else { return cut }
            let from = cut.start + (tail - 1.0)
            return from < cut.end - 0.1 ? Pause(start: from, end: cut.end) : nil
        }
        // A stretch of empty screen (an app showing nothing while it loads) goes whole: a
        // second of a blank screen is a second of nothing. (Not the opening or the ending.)
        let blank = ((try? await BlankDetection.find(footage)) ?? [])
            .filter { $0.start > 0.2 && $0.end < sourceDuration - 0.3 }
            .map { Pause(start: $0.start, end: $0.end) }
        guard sameFootage(footage), !Task.isCancelled, edits == nil, shots.isEmpty else { return }
        var e = workingEdits
        e.removeSource(cuts + blank)
        // The video ends held on the result, as a viewer last sees what the app did (a device
        // leaving ends on an empty frame; choose that, with an outro card after it, in Edit).
        e.exit = nil
        // The recording starts playing as it opens; a reload pauses it, which here nobody asked for.
        let wasPlaying = preview.isPlaying
        // What's on the timeline already (a foldable's folds, marked as it was recorded) stays
        // with its footage as the pauses close up.
        ripple(from: workingEdits, to: e)
        await reload(edits: e)?.value
        guard sameFootage(footage), !Task.isCancelled else { return }
        if wasPlaying { preview.play() }
        // The camera: the director's shots, framing each control tapped (or where the screen
        // changes); failing that (nothing to follow), the suggested zooms.
        await findTapTargets()
        guard sameFootage(footage), !Task.isCancelled else { return }
        let directed = applyDirector()
        if directed { selectedShot = nil }
        let zooms = directed ? [] : zoomSuggestions
        for t in zooms { addTapZoom(atEdited: t) }
        // No zoom runs into the ending: each is over a second before the device leaves.
        let last = preview.trimEnd - preview.trimStart - 1.0
        for i in shots.indices where shots[i].kind != .keyframes && shots[i].start + shots[i].duration > last {
            shots[i].duration = max(1.2, last - shots[i].start)
        }
        var did: [String] = []
        if !cuts.isEmpty { did.append("shortened \(cuts.count) pause\(cuts.count == 1 ? "" : "s")") }
        if !blank.isEmpty { did.append("cut \(blank.count) blank screen\(blank.count == 1 ? "" : "s")") }
        if directed { did.append("directed the camera") }
        if !zooms.isEmpty { did.append("added \(zooms.count) zoom\(zooms.count == 1 ? "" : "s")") }
        // One step, even if part of it settled into history while the preview was rebuilt.
        if history.count > plain + 1 {
            history.removeSubrange((plain + 1)...)
            historyIndex = plain
        }
        checkpoint()
        if historyIndex == plain + 1 { firstPassStep = (history[plain], history[historyIndex]) }
        guard !did.isEmpty else { return }
        let text = did.joined(separator: " and ")
        directedSummary = text.prefix(1).uppercased() + text.dropFirst()
        directedState = snapshot
        directedSummaryTask?.cancel()
        directedSummaryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(12))
            guard !Task.isCancelled else { return }
            self?.directedSummary = nil
        }
    }

    /// Takes the first pass back (while nothing else has been done since), and hides its summary.
    func undoFirstPass() {
        if snapshot == directedState, canUndo { undo() }
        dismissDirectedSummary()
    }

    func dismissDirectedSummary() {
        directedSummaryTask?.cancel()
        directedSummary = nil
        directedState = nil
        polishIssues = nil
        summaryUndoable = true
        summaryUndoHelp = nil
    }

    /// Shows what an automatic edit did in the toolbar, with its Undo (`undoable`: it changed
    /// something), for `seconds` (nil: until it's dismissed or something else replaces it).
    func showDirectedSummary(_ text: String, for seconds: Double?, undoable: Bool = true, undoHelp: String? = nil) {
        directedSummary = text
        directedState = undoable ? snapshot : nil
        summaryUndoable = undoable
        summaryUndoHelp = undoHelp
        directedSummaryTask?.cancel()
        guard let seconds else { return }
        directedSummaryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.directedSummary = nil
            self?.polishIssues = nil
        }
    }

    // MARK: Recording a Simulator or an iPhone

    /// What can be recorded: the running Simulators, the iPhones and iPads on a cable, then the
    /// windows open on this Mac.
    var recordingSources: [RecordingSource] {
        simulators.map(RecordingSource.simulator) + iPhones.map(RecordingSource.device) + macWindows.map(RecordingSource.window)
    }

    /// Looks again for running Simulators and connected iPhones (when the window appears or
    /// comes back to the front). The first time, it lets connected iPhones show up at all, and
    /// from then on follows them being plugged in and out.
    func refreshRecordingSources() {
        Task { simulators = await SimulatorRecording.booted() }
        guard !FileAccess.sandboxed else { return }
        // Only once allowed: listing windows before that would ask for permission unprompted.
        if MacWindowRecorder.allowed { Task { macWindows = await MacWindowRecorder.windows() } }
        if deviceObservers.isEmpty {
            IPhoneRecorder.allowScreenCaptureDevices()
            for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
                deviceObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.iPhones = IPhoneRecorder.connected() }
                })
            }
        }
        iPhones = IPhoneRecorder.connected()
    }

    func record(_ source: RecordingSource) {
        switch source {
        case .simulator(let device): recordSimulator(device)
        case .device(let device): recordIPhone(device)
        case .window(let window):
            startRecording(named: window.appName) { try await MacWindowRecording.start(window, to: $0) }
        }
    }

    /// Opens the window picker, or asks to be allowed to record the screen first.
    func pickWindowToRecord() {
        guard MacWindowRecorder.allowed else { askToRecordWindows(); return }
        WindowPicker.present(for: self)
    }

    /// Records the last picked window (or screen) again, straight to the countdown.
    func recordAgain() {
        guard MacWindowRecorder.allowed else { askToRecordWindows(); return }
        WindowPicker.recordAgain(for: self)
    }

    /// Records the window or display chosen in the picker. `excluding` is the picker's own
    /// frame, kept out of a display's movie; `hideDesktopIcons` keeps the icons out of it too.
    func recordPicked(_ target: MacWindow, excluding: [CGWindowID], hideDesktopIcons: Bool) {
        startRecording(named: target.appName) {
            try await MacWindowRecording.start(target, to: $0, excluding: excluding, hideDesktopIcons: hideDesktopIcons)
        }
    }

    /// Recording a window before recording the screen is allowed: asks (the system's question,
    /// the first time); otherwise walks through turning it on in System Settings, then offers to
    /// reopen Bezelcut, as a new permission only counts once it has.
    func askToRecordWindows() {
        if MacWindowRecorder.requestAccess() {
            refreshRecordingSources()
            return
        }
        let alert = NSAlert()
        alert.messageText = "Let Bezelcut record your screen"
        alert.informativeText = "1. Click Open System Settings.\n2. Turn on Bezelcut under Screen & System Audio Recording.\n3. Come back here and click Reopen Bezelcut."
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn,
              let settings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") else { return }
        NSWorkspace.shared.open(settings)
        let reopen = NSAlert()
        reopen.messageText = "Turned Bezelcut on?"
        reopen.informativeText = "Bezelcut reopens to start using it. Unsaved projects ask to be saved first."
        reopen.addButton(withTitle: "Reopen Bezelcut")
        reopen.addButton(withTitle: "Not Now")
        if reopen.runModal() == .alertFirstButtonReturn { Self.relaunch() }
    }

    /// Quits and opens Bezelcut again (once it has quit; given up after a minute, if quitting was
    /// cancelled).
    static func relaunch() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "for i in $(seq 1 300); do kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null || exec open \"$0\"; sleep 0.2; done",
                          Bundle.main.bundleURL.path]
        try? task.run()
        NSApp.terminate(nil)
    }


    /// Starts recording `device`'s screen into Movies/Orbito, named for it (or for `name`: the
    /// app filmed). Stopping opens the recording.
    func recordSimulator(_ device: SimulatorDevice, named name: String? = nil) {
        startRecording(named: name ?? device.name) { try await SimulatorRecording.start(device, to: $0) }
    }

    /// Starts recording a connected iPhone's or iPad's screen and sound into Movies/Orbito.
    func recordIPhone(_ device: IPhoneDevice) {
        startRecording(named: device.name) { try await IPhoneRecording.start(device, to: $0) }
    }

    private func startRecording(named name: String, _ start: @escaping (URL) async throws -> any ScreenRecording) {
        guard screenRecording == nil, !startingRecording else { return }
        startingRecording = true
        recordingStatus = ""
        // "iPhone 17 Pro 2026-11-10 at 15.34.52.mov", as the system names screen recordings.
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let stamp = format.string(from: Date())
        let folder = (FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first ?? FileManager.default.homeDirectoryForCurrentUser)
            .appendingPathComponent("Orbito", isDirectory: true)
        let url = folder.appendingPathComponent("\(name) \(stamp).mov")
        Task {
            defer { startingRecording = false }
            do {
                screenRecording = try await start(url)
                recordingStarted = Date()
            } catch {
                recordingStatus = "\(error)"
                refreshRecordingSources()
            }
        }
    }

    /// Stops the recording: it fills this window if it's empty, otherwise goes on the timeline at
    /// the playhead. `ownWindow` opens it as a project of its own whatever this window holds (an
    /// agent's take: it isn't asked about, and no alert can wait on a click it can't make).
    func stopRecording(ownWindow: Bool = false) {
        guard let recording = screenRecording else { return }
        screenRecording = nil
        recordingStarted = nil
        Task {
            do {
                let url = try await recording.stop()
                // Read once stopped, so the last click is in.
                if let touches = recording.recordedTouches { Self.recordedTouches[url] = touches }
                // A window floats as itself; a whole display plays on a laptop.
                if let mac = recording as? MacWindowRecording, mac.window.display == nil { Self.recordedWindows.insert(url) }
                let keys = recording.recordedKeys
                if !keys.isEmpty { Self.recordedKeys[url] = keys }
                if let outer = recording.outerURL { Self.recordedDuoOuter[url] = outer }
                let folds = recording.recordedFolds
                if !folds.isEmpty { Self.recordedDuoFolds[url] = folds }
                // Like Matte: a take recorded from a project with footage goes on its timeline,
                // at the playhead, bringing its clicks, pointer and shortcuts with it. A Duo's
                // (two screens, its folds) still opens on its own.
                if !ownWindow, footage != nil, recording.outerURL == nil, folds.isEmpty, !Self.harness {
                    documentLog.info("recording added to timeline \(url.lastPathComponent, privacy: .public)")
                    let take = Self.recordedTouches.removeValue(forKey: url)
                    Self.recordedKeys.removeValue(forKey: url)
                    Self.recordedWindows.remove(url)
                    insertTake(url, touches: take, keys: keys)
                } else {
                    open(url)
                }
            } catch {
                recordingStatus = "\(error)"
            }
        }
    }

    /// Abandons the recording and deletes its file (the menu bar timer's Cancel Recording).
    func cancelRecording() {
        guard let recording = screenRecording else { return }
        screenRecording = nil
        recordingStarted = nil
        recording.cancel()
    }

    /// The Simulator recording under way, for an agent to play the take on.
    var simulatorRecording: SimulatorRecording? { screenRecording as? SimulatorRecording }
    /// Where the recording under way is being written.
    var screenRecordingURL: URL? { screenRecording?.url }
    /// The name of what's being recorded.
    var recordingDevice: String? { screenRecording?.deviceName }

    /// A Simulator or an iPhone is being recorded, or is about to be.
    var isRecordingScreen: Bool { screenRecording != nil || startingRecording }

    /// Ends the recording and keeps its file without opening it (for quitting). Left alone, the
    /// tool doing the recording would outlive the app and go on writing to the file.
    func finishRecordingAndWait(atMost seconds: Double) async {
        await finished(within: seconds) {
            while self.startingRecording { try? await Task.sleep(for: .milliseconds(50)) }
            guard let recording = self.screenRecording else { return }
            self.screenRecording = nil
            self.recordingStarted = nil
            _ = try? await recording.stop()
        }
    }

    func importTapLog() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.message = "Choose a JSON tap log: [{\"t\": 1.2, \"x\": 0.5, \"y\": 0.4, \"phase\": \"began\"}, …]"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            touches = try TouchImport.load(url, videoSize: preview.videoSize)
            style.hideIndicators = false
            tapStatus = ""
        } catch {
            tapStatus = "\(error)"
        }
    }

    /// Adds a tap where the preview was clicked (x, y in 0..1 of the preview), at the playhead.
    /// Click to Focus: the lens blur's focus on what is at canvas point (x, y) (0...1), turning
    /// lens blur on if it was off. A click on nothing leaves the focus as it was.
    func focus(at preview: PreviewController, x: Double, y: Double) {
        pickingFocus = false
        guard let f = preview.focusAt(x: Float(x), y: Float(y)), f.isFinite else { NSSound.beep(); return }
        checkpoint()
        style.focusOffset = min(max(f, -2), 2)
        if style.lensBlur == 0 { style.lensBlur = 0.3 }
    }

    func addTap(previewX: Double, previewY: Double) {
        checkpoint()
        guard let p = preview.screenPoint(x: previewX, y: previewY) else {
            NSSound.beep()
            return
        }
        var set = touches
        let sourceTime = edits?.sourceTime(at: preview.time) ?? preview.time
        set.tracks.append(TouchSet.tap(at: sourceTime, x: p.x, y: p.y))
        set.tracks.sort { $0.begin < $1.begin }
        if set.source == .none { set.source = .manual }
        touches = set
        pauses = nil
    }

    /// Every touch at once (agents adding taps, swipes and pinches).
    func setTouches(_ set: TouchSet) {
        touches = set.tracks.isEmpty ? TouchSet.pointerOnly(set.pointer) : set
        pauses = nil
    }

    /// Turns the recording `quarters` quarter turns clockwise, its crop edges with it: one step.
    func turnRecording(by quarters: UInt32) {
        guard !refuseLocked(.video) else { return }
        checkpoint()
        var new = crop
        let r = CropSettings.turn(crop.rect, by: quarters)
        new.left = r[0]; new.top = r[1]; new.right = max(0, 1 - r[0] - r[2]); new.bottom = max(0, 1 - r[1] - r[3])
        new.turns = (crop.turns + quarters) % 4
        setCrop(new)
    }

    /// A new crop. A new turn turns what's placed on the recording with it: taps, blurred areas.
    func setCrop(_ new: CropSettings) {
        let by = (new.turns % 4 + 4 - crop.turns % 4) % 4
        if by != 0 {
            touches = CropSettings.turn(touches, by: by)
            censors = censors.map { c in
                var c = c
                c.rect = CropSettings.turn(c.rect, by: by)
                return c
            }
            tapTargets = []
        }
        crop = new
    }

    func removeTap(at index: Int) {
        removeTaps(at: [index])
    }

    func removeTaps(at indices: [Int], step: Bool = true) {
        let sorted = Set(indices).sorted(by: >)
        guard !sorted.isEmpty else { return }
        if step { checkpoint() }
        var set = touches
        for i in sorted where set.tracks.indices.contains(i) {
            set.tracks.remove(at: i)
        }
        touches = set.tracks.isEmpty ? TouchSet.pointerOnly(set.pointer) : set
        pauses = nil
    }

    func clearTaps() {
        checkpoint()
        // The pointer isn't a tap: it stays.
        touches = TouchSet.pointerOnly(touches.pointer)
        pauses = nil
    }

    /// How big the pointer of a Mac recording is drawn (1 the system's size; 0 not drawn). Settles
    /// into history as other settings do (a slider's drag is one step).
    func setPointerScale(_ scale: Float) {
        guard var pointer = touches.pointer else { return }
        pointer.scale = min(max(scale, 0), 3)
        touches.pointer = pointer
    }

    // MARK: Camera moves

    /// Turns a preset camera move into a custom move with the same shape (one undo step).
    func editAsKeyframes(_ id: UUID) {
        guard let i = shots.firstIndex(where: { $0.id == id }), shots[i].canEditAsKeyframes else { return }
        checkpoint()
        shots[i] = shots[i].asKeyframes()
        selectedShot = id
    }

    func addShot(_ kind: CameraMoveKind) {
        guard !refuseLocked(.camera) else { return }
        checkpoint()
        if kind == .zoomToArea {
            redrawShot = nil
            drawingZoom = true
            addingTaps = false
            return
        }
        var s = CameraShot(kind: kind, start: max(0, preview.time - preview.trimStart))
        s.duration = min(3.5, max(1, preview.trimEnd - preview.trimStart - s.start))
        shots.append(s)
        selectedShot = s.id
    }

    /// Adds a device move (the device's own keyframed pose) at the playhead: for the selected
    /// device, the main one if none of the others is selected.
    func addDeviceMove() {
        guard !refuseLocked(.device) else { return }
        checkpoint()
        let start = max(0, preview.time - preview.trimStart)
        var s = CameraShot.deviceMove(start: start, duration: min(3, max(1, preview.trimEnd - preview.trimStart - start)))
        if let id = selectedDeviceTrack, extraTracks.contains(where: { $0.id == id && !$0.isFaceCam }) {
            s.deviceTrack = id
        }
        shots.append(s)
        selectedShot = s.id
    }

    func redrawZoom(_ id: UUID) {
        redrawShot = id
        drawingZoom = true
        addingTaps = false
    }

    /// Finishes drawing: corners are 0..1 of the preview. Returns false if the drag missed the screen.
    @discardableResult
    func finishZoomArea(from a: CGPoint, to b: CGPoint) -> Bool {
        checkpoint()
        if drawingCensor { return finishCensorArea(from: a, to: b) }
        drawingZoom = false
        guard abs(a.x - b.x) > 0.01, abs(a.y - b.y) > 0.01,
              let p = preview.screenPoint(x: min(a.x, b.x), y: min(a.y, b.y)),
              let q = preview.screenPoint(x: max(a.x, b.x), y: max(a.y, b.y)) else {
            NSSound.beep()
            return false
        }
        let rect = [min(p.x, q.x), min(p.y, q.y), abs(q.x - p.x), abs(q.y - p.y)]
        if let id = redrawShot, let i = shots.firstIndex(where: { $0.id == id }) {
            shots[i].rect = rect
        } else {
            var s = CameraShot(kind: .zoomToArea, start: max(0, preview.time - preview.trimStart))
            s.duration = min(3, max(1, preview.trimEnd - preview.trimStart - s.start))
            s.rect = rect
            shots.append(s)
            selectedShot = s.id
        }
        redrawShot = nil
        return true
    }

    // MARK: Privacy

    private func pushCensors() { preview.setCensors(censorRegions(censors, edits: edits)) }

    func drawCensor() {
        guard !refuseLocked(.blur) else { return }
        drawingCensor = true
        drawingZoom = false
        addingTaps = false
    }

    @discardableResult
    func finishCensorArea(from a: CGPoint, to b: CGPoint) -> Bool {
        checkpoint()
        drawingCensor = false
        guard abs(a.x - b.x) > 0.005, abs(a.y - b.y) > 0.005,
              let p = preview.screenPoint(x: min(a.x, b.x), y: min(a.y, b.y)),
              let q = preview.screenPoint(x: max(a.x, b.x), y: max(a.y, b.y)) else {
            NSSound.beep()
            return false
        }
        let rect = [min(p.x, q.x), min(p.y, q.y), abs(q.x - p.x), abs(q.y - p.y)]
        let t = edits?.sourceTime(at: preview.time) ?? preview.time
        let c = Censor(rect: rect, start: t, end: t + 3, label: "Area", wholeVideo: true)
        censors.append(c)
        selectedCensor = c.id
        return true
    }

    func findPrivateInfo() {
        guard let footage else { return }
        scanningPrivacy = true
        privacyStatus = ""
        activity = ("Finding private info", 0)
        // As with taps: a scan stopped and winding down leaves the next one alone.
        privacyScan += 1
        let scan = privacyScan
        privacyTask = Task {
            defer {
                if scan == privacyScan {
                    if scanningPrivacy { activity = detectingTaps ? tapActivity : nil }
                    scanningPrivacy = false
                }
            }
            do {
                let found = try await PrivacyScan.scan(footage) { p in
                    Task { @MainActor in if self.scanningPrivacy, scan == self.privacyScan { self.activity = ("Finding private info", p) } }
                }
                try Task.checkCancellation()
                guard self.sameFootage(footage) else { return }
                censors.removeAll { $0.label != "Area" }
                censors += found.map { c in
                    var c = c
                    c.rect = CropSettings.turn(c.rect, by: crop.turns)
                    return c
                }
                // Says what was looked for, so "nothing found" isn't read as "nothing private here".
                let names = ["Card": "card numbers", "Email": "emails", "IBAN": "bank account numbers", "Key": "keys", "Phone": "phone numbers"]
                let kinds = Set(found.map(\.label)).sorted().map { names[$0] ?? $0.lowercased() }.joined(separator: ", ")
                privacyStatus = found.isEmpty
                    ? "No emails, phone numbers, card or bank account numbers, or keys found. Names, addresses and passwords aren't looked for: use Blur an Area."
                    : "Blurred \(kinds). Names, addresses and passwords aren't looked for: use Blur an Area."
            } catch {
                privacyStatus = Self.friendly(error)
            }
        }
    }

    func removeCensor(_ id: UUID) {
        checkpoint()
        censors.removeAll { $0.id == id }
        if selectedCensor == id { selectedCensor = nil }
    }

    func removeShot(_ id: UUID) {
        checkpoint()
        shots.removeAll { $0.id == id }
        if selectedShot == id { selectedShot = nil }
    }

    /// Spans on the timeline (edited time).
    var shotSpans: [(start: Double, end: Double, selected: Bool)] {
        shots.map { (preview.trimStart + $0.start, preview.trimStart + $0.start + $0.duration, $0.id == selectedShot) }
    }

    /// Re-renders the look thumbnails (after saving a look).
    func refreshLookImages() { renderLooks() }

    private func renderLooks() {
        lookPoster = preview.poster
        let r = ThumbnailRenderer(width: 240, height: 160)
        var images: [String: CGImage] = [:]
        for look in Look.all + presets.looks.map(\.look) {
            let palette = look.colors.map { [$0.0, $0.1] } ?? preview.palette
            var s = look.style(from: defaultStyle)
            s.deviceScale = min(s.deviceScale, 0.8)
            r.configure(poster: preview.poster, palette: palette, style: s)
            images[look.id] = r.image(.static, at: 1, cached: false)
        }
        lookImages = images
        var stills: [String: CGImage] = [:]
        let wide = ThumbnailRenderer(width: 352, height: 198)
        let tall = ThumbnailRenderer(width: 112, height: 198)
        for template in Template.all {
            // At the shape the template is made for (a wide frame, unless it sets one).
            let shape = template.aspect ?? .landscape
            let r = shape == .landscape ? wide : tall
            let colors = template.builtInLook?.colors
            var base = defaultStyle
            base.deviceSize = style.deviceSize
            base.deviceColor = style.deviceColor
            base.deviceModel = style.deviceModel
            var s = template.style(from: base, aspect: shape, wideDevice: deviceIsWide)
            if let cam = template.choreography?.thumbnailCamera {
                s.cameraYawDeg = cam.yaw
                s.cameraPitchDeg = cam.pitch
                s.cameraDistance = cam.distance
            }
            r.configure(poster: preview.poster, palette: colors.map { [$0.0, $0.1] } ?? preview.palette, style: s)
            stills[template.id] = r.image(.static, at: 1, cached: false)
        }
        templateImages = stills
    }

    /// What the studio tiles show depends on: the device's finish and the recording's picture.
    var studioImageKey: String {
        let s = style
        let poster = preview.poster.map { String(UInt(bitPattern: ObjectIdentifier($0).hashValue)) } ?? "none"
        return "\(s.deviceModel)|\(s.deviceSize)|\(s.duoPose)|\(s.duoFoldDeg)|\(s.deviceColor)|\(s.flat)|\(s.screenOnly)|\(s.screenCorner)|\(s.clay)|\(s.clayColor)|\(s.cornerRadius)|\(poster)"
    }

    /// Renders the device under each studio light: turned, so its frame and glass catch the
    /// light, on a dark neutral ground. Only when what they show has changed.
    func refreshStudioImages() {
        let key = studioImageKey
        guard key != studioImagesKey else { return }
        studioImagesKey = key
        let renderer = ThumbnailRenderer(width: 168, height: 112)
        var s = style
        s.deviceScale = 1.15
        s.deviceX = 0
        s.deviceY = 0.12
        s.deviceYawDeg = 32
        s.devicePitchDeg = -8
        s.deviceRollDeg = 0
        s.pattern = .none
        s.bloom = 0
        s.lensBlur = 0
        s.reflection = 0
        s.motionBlur = 0
        s.stage = .none
        let ground = [Rgb(r: 0.16, g: 0.16, b: 0.18), Rgb(r: 0.05, g: 0.05, b: 0.06)]
        var images: [Studio: CGImage] = [:]
        for studio in Studio.allCases {
            s.studio = studio
            renderer.configure(poster: preview.poster, palette: ground, style: s)
            images[studio] = renderer.image(.static, at: 1, cached: false)
        }
        studioImages = images
    }

    /// Renders the current device on each 3D desk stage for the Scene inspector's Stage tiles.
    func refreshStageImages() {
        let key = "\(studioImageKey)|\(style.stageProps)"
        guard key != stageImagesKey else { return }
        stageImagesKey = key
        let renderer = ThumbnailRenderer(width: 168, height: 112)
        var s = defaultStyle
        s.deviceSize = style.deviceSize
        s.deviceColor = style.deviceColor
        s.deviceModel = style.deviceModel
        s.duoPose = style.duoPose
        s.duoFoldDeg = style.duoFoldDeg
        s.flat = style.flat
        s.screenOnly = style.screenOnly
        s.screenCorner = style.screenCorner
        s.clay = style.clay
        s.clayColor = style.clayColor
        s.stageProps = style.stageProps
        s.deviceScale = 0.78
        s.cameraYawDeg = -20
        s.cameraPitchDeg = 10
        s.cameraDistance = 1.08
        s.lensBlur = 0.22
        let ground = [Rgb(r: 0.16, g: 0.16, b: 0.18), Rgb(r: 0.05, g: 0.05, b: 0.06)]
        var images: [Stage: CGImage] = [:]
        for stage in Stage.allCases where stage != .none {
            s.stage = stage
            s.studio = stage == .oak ? .bright : (stage == .obsidian || stage == .midnight) ? .rim : .soft
            s.reflection = (stage == .obsidian || stage == .midnight) ? 0.24 : stage == .concrete ? 0.12 : 0
            s.bloom = (stage == .obsidian || stage == .midnight || stage == .loft) ? 0.26 : stage == .walnut ? 0.22 : 0.16
            renderer.configure(poster: preview.poster, palette: ground, style: s)
            images[stage] = renderer.image(.static, at: 1, cached: false)
        }
        stageImages = images
    }

    private func pushTitles() { preview.setTitles(liveTitles, cards: cards) }

    /// A title with no background can't be read once the camera zooms in over it: the phone
    /// fills the frame and the words sit on its screen (white on white, for most apps). This is
    /// the first moment that happens to `t`, in output seconds, else nil. The Text inspector
    /// offers a background then; nothing is changed by itself.
    func titleOverZoomedScreen(_ t: Title) -> Double? {
        guard !t.isPicture, t.depth == .front, t.background == .none else { return nil }
        let zooms = shots.filter { shot in
            guard !shot.isDevice else { return false }
            switch shot.kind {
            case .zoomToArea, .pushIn: return true
            case .keyframes: return shot.keys.contains { $0.zoom > 1.15 }
            default: return false
            }
        }
        let frame = aspect.size(.hd1080)
        let size = TitleRenderer.box(t, frame: CGSize(width: frame.width, height: frame.height))
        let box = CGRect(x: CGFloat(t.x) - size.width / 2, y: CGFloat(t.y) - size.height / 2,
                         width: size.width, height: size.height)
        let corners: [(Float, Float)] = [(0, 0), (1, 0), (1, 1), (0, 1)]
        for shot in zooms.sorted(by: { $0.start < $1.start }) {
            let from = max(t.start, shot.start), to = min(t.start + t.duration, shot.start + shot.duration)
            guard to > from else { continue }
            for i in 0...10 {
                let time = from + (to - from) * Double(i) / 10
                let pts = corners.compactMap { preview.framePoint(at: time, x: $0.0, y: $0.1) }
                guard pts.count == 4 else { continue }
                let xs = pts.map(\.x), ys = pts.map(\.y)
                let screen = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
                if screen.intersects(box) { return time }
            }
        }
        return nil
    }

    /// Adds a title at the playhead and selects it.
    func addTitle() {
        guard !refuseLocked(.titles) else { return }
        checkpoint()
        var t = Title()
        // Headlines go above the device: make room the first time.
        if !titles.contains(where: { !$0.isPicture }) && style.deviceScale > 0.64 { style.deviceScale = 0.64 }
        t.y = aspect == .landscape ? 0.09 : 0.1
        t.start = max(0, preview.time - preview.trimStart)
        t.duration = min(3, max(1, preview.trimEnd - preview.trimStart - t.start))
        titles.append(t)
        selectedTitle = t.id
        editingTitle = t.id
        // A title takes a moment to arrive. Paused at its very start there would be nothing to
        // see, so the playhead steps to where the title has landed.
        if !preview.isPlaying { preview.seek(to: preview.trimStart + t.start + min(0.6, t.duration / 2)) }
    }

    /// Asks for a picture and adds it at the playhead, over the middle of the frame, selected:
    /// a logo, a sticker or a screenshot, placed, timed and animated as a title is.
    func addPicture() {
        guard !refuseLocked(.titles), let url = Self.choosePicture(message: "Choose a picture to show on the video") else { return }
        checkpoint()
        var t = Title.picture(url)
        t.start = max(0, preview.time - preview.trimStart)
        t.duration = min(3, max(1, preview.trimEnd - preview.trimStart - t.start))
        titles.append(t)
        selectedTitle = t.id
        showSelectionInInspector()
        if !preview.isPlaying { preview.seek(to: preview.trimStart + t.start + min(0.6, t.duration / 2)) }
    }

    /// Shows another picture in picture layer `id`, keeping its place, height, timing and look.
    func replacePicture(_ id: UUID) {
        guard titles.contains(where: { $0.id == id && $0.isPicture }),
              let url = Self.choosePicture(message: "Choose the picture to show instead") else { return }
        checkpoint()
        guard let i = titles.firstIndex(where: { $0.id == id }) else { return }
        titles[i].image = url
    }

    static func choosePicture(message: String) -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = TitleRenderer.pictureTypes
        panel.message = message
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        guard TitleRenderer.pictureAspect(url) != nil else {
            let alert = NSAlert()
            alert.messageText = "Couldn't read “\(url.lastPathComponent)”"
            alert.informativeText = "Choose a PNG, JPEG, HEIC, TIFF, GIF or WebP picture."
            alert.runModal()
            return nil
        }
        return url
    }

    /// ⌘B while typing a title on the canvas: bold on or off, as the toolbar's B does.
    func toggleBoldOfEditedTitle() {
        guard let i = titles.firstIndex(where: { $0.id == editingTitle }) else { return }
        let bold = titles[i].weight == .bold || titles[i].weight == .heavy
        titles[i].weight = bold ? .regular : .bold
    }

    func removeTitle(_ id: UUID) {
        checkpoint()
        titles.removeAll { $0.id == id }
        if selectedTitle == id { selectedTitle = nil }
    }

    func chooseLogo() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.message = "Choose a logo or app icon"
        if panel.runModal() == .OK, let url = panel.url { cards.logo = url }
    }

    func chooseMusic() { addAudio(lane: .music) }

    func updateSummary() {
        let s = preview.videoSize
        let size = s == .zero ? "" : " · \(Int(s.width))×\(Int(s.height))"
        let length = preview.isStill ? "Screenshot" : formatTime(preview.duration) + (edits == nil ? "" : " edited")
        // (The recording's shape guesses phone or tablet; a laptop is chosen, never guessed.)
        let device = style.screenOnly ? "Screen" : style.deviceSize == .monitor ? "Studio Display" : style.deviceSize == .monitorXdr ? "Studio Display XDR" : style.deviceSize == .imac ? "iMac 24\"" : style.deviceSize == .laptop ? "Laptop" : style.deviceSize == .laptop16 ? "MacBook Pro 16\"" : style.deviceSize == .laptopOled ? "MacBook Pro 14\" OLED" : style.deviceSize == .laptop16Oled ? "MacBook Pro 16\" OLED" : style.deviceSize == .duo ? "iPhone Duo" : style.deviceSize == .watch ? "Apple Watch" : style.deviceSize == .watchUltra ? "Apple Watch Ultra" : preview.deviceName
        let devices = deviceTracks.isEmpty ? device : "\(deviceTracks.filter { $0.lane == nil }.count + 1) Devices"
        // (Unsaved changes show as the dot in the window's close button, which keeps up with
        // every change; a word here only did when this summary happened to be rebuilt.)
        // Set only when it changes: a device drag rebuilds it on every step.
        let summary = length + size + " · " + devices
        if videoSummary != summary { videoSummary = summary }
    }

    func usePaletteAsGradient() {
        checkpoint()
        guard preview.palette.count == 2 else { return }
        color1 = color(preview.palette[0])
        color2 = color(preview.palette[1])
        backgroundMode = .gradient
    }

    private func pushBackground() {
        let choice = background
        Task { await preview.setBackground(choice) }
    }

    private var thumbnailTask: Task<Void, Never>?
    func refreshThumbnails() {
        thumbnailTask?.cancel()
        thumbnailTask = Task {
            try? await Task.sleep(for: .milliseconds(150)) // coalesce slider drags
            guard !Task.isCancelled else { return }
            thumbnails.configure(poster: preview.poster, palette: preview.palette, style: style)
            if lookImages.isEmpty || lookPoster !== preview.poster { renderLooks() }
        }
    }

    // MARK: Export

    func defaultExportURL() -> URL {
        let base = workingFolder
        let (w, h) = outputSize()
        let ext = outputKind == .mp4 ? codec.fileExtension : outputKind.rawValue
        return base.appendingPathComponent("\(fileName) \(w)x\(h).\(ext)")
    }

    func chooseExportURL() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [outputKind == .gif ? .gif : outputKind == .png ? .png : codec == .prores4444 ? .quickTimeMovie : .mpeg4Movie]
        panel.nameFieldStringValue = (exportURL ?? defaultExportURL()).lastPathComponent
        panel.directoryURL = (exportURL ?? defaultExportURL()).deletingLastPathComponent()
        if panel.runModal() == .OK, let url = panel.url {
            exportURL = url
            replaceConfirmed = url // the panel has already asked about a file of that name
        }
    }

    /// Options for the current project, before any per-format overrides.
    /// What a still of the video as it is now is rendered with (a note's before and after).
    func stillOptions() -> ExportOptions { baseOptions() }

    private func baseOptions() -> ExportOptions {
        var options = ExportOptions()
        options.preset = quality
        options.aspect = aspect
        options.codec = codec
        options.tenBit = tenBit
        options.touches = editedTouches
        options.edits = edits
        options.audio = liveAudio
        options.titles = liveTitles
        options.callouts = liveCallouts
        options.captions = captions
        options.cameraShots = liveShots
        options.crop = crop
        options.censors = censorRegions(censors, edits: edits)
        options.cards = cards
        options.fps = fps
        options.motion = motion
        options.background = background
        options.environment = environmentImage
        options.scene = scene?.options
        options.style = style
        options.primaryPlacement = primaryPlacement
        options.primaryVisibleEnd = primaryVisibleEnd
        options.rotationMarkers = liveRotations
        options.foldMarkers = liveFolds
        options.outerVideo = liveOuter
        options.outerVideoOffset = outerVideoOffset
        options.extraTracks = extraTracks
        options.start = preview.trimStart
        options.end = preview.trimEnd
        options.kind = outputKind
        options.gifFPS = gifFPS
        options.gifWidth = gifWidth
        if stillAtPlayhead { options.stillTime = preview.outputTime(at: preview.time) }
        if preview.isStill { options.stillDuration = preview.primaryDuration }
        // Also covers an App Store aspect restored from a project or saved settings.
        if aspect.isAppStore { options.codec = .h264; options.fps = 30; options.tenBit = false }
        options.watermark = Licence.shared.marksExports
        return options
    }

    /// The files a batch export writes: one per checked preset, into `exportFolder`.
    var batchJobs: [(url: URL, options: ExportOptions, name: String)] {
        let folder = exportFolder ?? defaultExportURL().deletingLastPathComponent()
        return ExportPresetSpec.all.filter { batchPresets.contains($0.id) }.map { spec in
            var o = baseOptions()
            spec.apply(to: &o)
            let ext = spec.kind == .gif ? "gif" : spec.kind == .png ? "png" : spec.codec.fileExtension
            return (folder.appendingPathComponent("\(fileName) – \(spec.name).\(ext)"), o, spec.name)
        }
    }

    func chooseExportFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = exportFolder ?? defaultExportURL().deletingLastPathComponent()
        if panel.runModal() == .OK { exportFolder = panel.url }
    }

    /// Titles still showing the words they were made with ("Your headline", a template's second
    /// line): stand-ins that were meant to be replaced.
    var standInTitles: [Title] {
        let standIns: Set<String> = [Title().text, Template.secondLine]
        return titles.filter { standIns.contains($0.text.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    /// Before exporting with a stand-in title still in the video: offers to go and edit it.
    /// False means don't export. (The screenshot harness exports without asking.)
    private func confirmStandInTitles() -> Bool {
        let found = standInTitles
        guard let first = found.first, ProcessInfo.processInfo.environment["DEMO_ANIMATOR_SHOTS"] == nil else { return true }
        let alert = NSAlert()
        alert.messageText = found.count == 1 ? "A title still says “\(first.text)”" : "\(found.count) titles still have their stand-in words"
        alert.informativeText = found.count == 1 ? "It will appear in the video as it is."
                                                 : "“\(found.map(\.text).joined(separator: "” and “"))” will appear in the video as they are."
        alert.addButton(withTitle: found.count == 1 ? "Edit Title" : "Edit Titles")
        alert.addButton(withTitle: "Export Anyway")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            // Open the title in Edit mode's sidebar with the cursor in its text field.
            showExport = false
            switchMode(to: .edit)
            preview.pause()
            preview.seek(to: preview.trimStart + first.start + min(0.6, first.duration / 2))
            selectedTitle = first.id
            showInspector = true
            editingTitle = first.id
            return false
        case .alertSecondButtonReturn:
            return true
        default:
            return false
        }
    }

    /// Before exporting an App Store preview of a length App Store Connect turns away (15 to 30 s
    /// only): offers to leave it out of the batch. `batch` is the batch's IDs, or nil for a single
    /// export. Returns the IDs to leave out; nil means don't export. (Not in the screenshot harness.)
    private func confirmPreviewLength(batch: [String]?) -> Set<String>? {
        let length = preview.outputLength
        guard !OutputAspect.appStorePreviewLengths.contains(length),
              ProcessInfo.processInfo.environment["DEMO_ANIMATOR_SHOTS"] == nil else { return [] }
        var previews: [String] = []
        if let batch {
            previews = ExportPresetSpec.all.filter { batch.contains($0.id) && $0.kind == .mp4 && $0.aspect.isAppStore }.map(\.id)
            guard !previews.isEmpty else { return [] }
        } else {
            guard aspect.isAppStore, outputKind == .mp4 else { return [] }
        }
        let others = (batch?.count ?? 0) > previews.count
        let alert = NSAlert()
        alert.messageText = "App Store previews must be 15 to 30 seconds long"
        alert.informativeText = "This video is \(formatTime(length)), so App Store Connect won't accept the App Store Preview."
        if others { alert.addButton(withTitle: "Leave It Out") }
        alert.addButton(withTitle: "Export Anyway")
        alert.addButton(withTitle: "Cancel")
        switch (others, alert.runModal()) {
        case (true, .alertFirstButtonReturn): return Set(previews)
        case (true, .alertSecondButtonReturn), (false, .alertFirstButtonReturn): return []
        default: return nil
        }
    }

    /// Before exporting over files that are already there: asks first. False means don't export.
    /// (Not for a name just chosen in the save panel, which asked itself; nor in the screenshot harness.)
    private func confirmReplacing(_ urls: [URL]) -> Bool {
        let existing = urls.filter { $0 != replaceConfirmed && FileManager.default.fileExists(atPath: $0.path) }
        replaceConfirmed = nil
        guard let first = existing.first, ProcessInfo.processInfo.environment["DEMO_ANIMATOR_SHOTS"] == nil else { return true }
        let folder = first.deletingLastPathComponent().lastPathComponent
        let alert = NSAlert()
        alert.messageText = existing.count == 1 ? "“\(first.lastPathComponent)” already exists. Replace it?"
                                                : "\(existing.count) of these files already exist. Replace them?"
        alert.informativeText = existing.count == 1
            ? "A file with the same name is already in “\(folder)”. Replacing it overwrites what's there now."
            : "“\(existing.map(\.lastPathComponent).joined(separator: "”, “"))” are already in “\(folder)”. Replacing them overwrites what's there now."
        alert.addButton(withTitle: "Replace")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// Puts the frame under the playhead on the clipboard as a PNG, rendered as an export would
    /// render it (at the project's size, with titles, and watermarked the same way).
    func copySnapshot() {
        guard let footage else { return }
        var options = baseOptions()
        options.kind = .png
        options.stillTime = preview.outputTime(at: preview.time)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("Bezelcut Snapshot \(UUID().uuidString).png")
        Task { @MainActor in
            defer { try? FileManager.default.removeItem(at: url) }
            do {
                _ = try await Exporter().export(footage: footage, output: url, options: options)
                let data = try Data(contentsOf: url)
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setData(data, forType: .png)
                let (w, h) = outputSize()
                notify("Snapshot copied (\(w)×\(h) PNG)")
            } catch {
                notify("Couldn't copy the snapshot: \(error.localizedDescription)")
            }
        }
    }

    /// `only`: in a batch, export just these destinations (Try Again after some failed).
    enum AgentExportRefusal: Error {
        case busy
        case standIns([String])
        case previewLength(Double)
        case noVideo
    }

    /// One file exported as an agent asks: the project's own settings (the licence's mark
    /// included), changed by `adjust`, shown in the window's toolbar as any export is, and waited
    /// for. What Export asks the user about (stand-in titles, an App Store preview's length) is
    /// refused instead, for the agent to fix.
    func agentExport(to url: URL, adjust: (inout ExportOptions) -> Void) async throws -> ExportStats {
        guard let footage else { throw AgentExportRefusal.noVideo }
        if case .running = exportState { throw AgentExportRefusal.busy }
        let standIns = standInTitles.map(\.text)
        guard standIns.isEmpty else { throw AgentExportRefusal.standIns(standIns) }
        var options = baseOptions()
        options.stillTime = nil
        options.kind = OutputKind(url: url)
        adjust(&options)
        if options.aspect.isAppStore {
            let length = preview.cardTiming.total
            guard OutputAspect.appStorePreviewLengths.contains(length) else { throw AgentExportRefusal.previewLength(length) }
        }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let exporter = Exporter()
        self.exporter = exporter
        exportedFiles = []
        exportState = .running(progress: 0, remaining: nil)
        showExportResult = false
        let started = Date()
        defer { self.exporter = nil }
        do {
            let stats = try await exporter.export(footage: footage, output: url, options: options) { p in
                Task { @MainActor in
                    guard case .running = self.exportState else { return }
                    let elapsed = Date().timeIntervalSince(started)
                    self.exportState = .running(progress: p, remaining: p > 0.05 ? elapsed / p * (1 - p) : nil)
                }
            }
            exportedFiles = [url]
            exportState = .done(url, seconds: Date().timeIntervalSince(started))
            return stats
        } catch {
            exportState = error is ExportError && "\(error)" == "cancelled" ? .idle : .failed(Self.friendly(error))
            throw error
        }
    }

    func startExport(only: Set<String>? = nil) {
        guard let footage, confirmStandInTitles() else { return }
        // In the order of `batchJobs`.
        let batchIDs = ExportPresetSpec.all.filter { batchPresets.contains($0.id) }.map(\.id)
        let wanted = batchIDs.indices.filter { only?.contains(batchIDs[$0]) ?? true }
        guard let leftOut = confirmPreviewLength(batch: exportMode == .batch ? wanted.map { batchIDs[$0] } : nil) else { return }
        let picked = wanted.filter { !leftOut.contains(batchIDs[$0]) }
        let allBatch = exportMode == .batch ? batchJobs : []
        let jobs: [(url: URL, options: ExportOptions, name: String)] = exportMode == .batch
            ? picked.map { allBatch[$0] }
            : [(exportURL ?? defaultExportURL(), baseOptions(), "")]
        guard !jobs.isEmpty, confirmReplacing(jobs.map(\.url)) else { return }
        saveExportSettings()
        exportJobIDs = exportMode == .batch ? picked.map { batchIDs[$0] } : []
        exportJobIndex = 0
        exportJobProgress = 0
        exportFailedIDs = []
        exportStopRequested = false
        // The jobs above hold a copy of every setting, so editing while this runs doesn't change it.
        exportedFiles = []
        exportState = .running(progress: 0, remaining: nil)
        showExportResult = false
        showExport = false
        ExportNotifier.prepare()
        let started = Date()
        exportTask = Task {
            // One file failing doesn't stop the ones after it: they are tried too, and the
            // message says which didn't make it.
            var failures: [(name: String, reason: String)] = []
            do {
                for (i, job) in jobs.enumerated() {
                    if exportStopRequested { throw ExportError.cancelled }
                    // (The default place, the Orbito folder in Movies, may not be there yet.)
                    try? FileManager.default.createDirectory(at: job.url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    let exporter = Exporter()
                    self.exporter = exporter
                    exportLabel = jobs.count > 1 ? "\(i + 1) of \(jobs.count) · \(job.name)" : nil
                    exportJobIndex = i
                    exportJobProgress = 0
                    do {
                        _ = try await exporter.export(footage: footage, output: job.url, options: job.options) { p in
                            Task { @MainActor in
                                guard case .running = self.exportState else { return }
                                self.exportJobProgress = p
                                let overall = (Double(i) + p) / Double(jobs.count)
                                let elapsed = Date().timeIntervalSince(started)
                                let remaining = overall > 0.05 ? elapsed / overall * (1 - overall) : nil
                                self.exportState = .running(progress: overall, remaining: remaining)
                            }
                        }
                        exportedFiles.append(job.url)
                    } catch ExportError.cancelled {
                        throw ExportError.cancelled
                    } catch {
                        failures.append((job.name, Self.friendly(error)))
                        if exportJobIDs.indices.contains(i) { exportFailedIDs.insert(exportJobIDs[i]) }
                    }
                }
                exportJobIndex = jobs.count
                exportLabel = nil
                if let first = failures.first {
                    let message: String
                    if jobs.count == 1 {
                        message = first.reason
                    } else {
                        let names = failures.map(\.name).joined(separator: ", ")
                        message = "Saved \(exportedFiles.count) of \(jobs.count). \(names) didn't export: \(first.reason)"
                    }
                    exportState = .failed(message)
                    showExportResult = mode != .share
                    ExportNotifier.failed(message)
                } else {
                    exportState = .done(jobs[0].url, seconds: Date().timeIntervalSince(started))
                    showExportResult = mode != .share
                    ExportNotifier.finished(files: exportedFiles)
                }
            } catch {
                // Stopped: the files finished before then stay.
                exportState = .idle
            }
            exportLabel = nil
            self.exporter = nil
        }
    }

    /// Stops a running export and waits until it has cleared up after itself (for quitting),
    /// but no longer than `seconds`: a writer that never answers must not keep the app from
    /// quitting. What it had written so far is in a temporary folder, not at the destination.
    func stopExportAndWait(atMost seconds: Double) async {
        cancelExport()
        guard let exportTask else { return }
        await finished(within: seconds) { await exportTask.value }
    }

    /// Returns when `work` has finished or `seconds` have passed, whichever is first.
    func finished(within seconds: Double, _ work: @escaping @MainActor () async -> Void) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            var waiting = true
            let finish: @MainActor () -> Void = {
                guard waiting else { return }
                waiting = false
                continuation.resume()
            }
            Task { @MainActor in await work(); finish() }
            Task { @MainActor in try? await Task.sleep(for: .seconds(seconds)); finish() }
        }
    }

    // MARK: Remembered export settings

    private func saveExportSettings() {
        let d = UserDefaults.standard
        d.set(codec.rawValue, forKey: "export.codec")
        d.set(quality.rawValue, forKey: "export.quality")
        d.set(fps, forKey: "export.fps")
        d.set(outputKind.rawValue, forKey: "export.kind")
        d.set(tenBit, forKey: "export.tenBit")
        d.set(gifFPS, forKey: "export.gifFPS")
        d.set(gifWidth, forKey: "export.gifWidth")
        d.set(Array(batchPresets), forKey: "export.batch")
        d.set(exportMode == .batch, forKey: "export.batchMode")
    }

    func loadExportSettings() {
        let d = UserDefaults.standard
        if let c = d.string(forKey: "export.codec").flatMap(OutputCodec.init(rawValue:)) { codec = c }
        if let q = d.string(forKey: "export.quality").flatMap(OutputPreset.init(rawValue:)) { quality = q }
        if d.object(forKey: "export.fps") != nil { fps = d.integer(forKey: "export.fps") }
        if let k = d.string(forKey: "export.kind").flatMap(OutputKind.init(rawValue:)) { outputKind = k }
        tenBit = d.bool(forKey: "export.tenBit")
        if d.object(forKey: "export.gifFPS") != nil { gifFPS = d.integer(forKey: "export.gifFPS") }
        if d.object(forKey: "export.gifWidth") != nil { gifWidth = d.integer(forKey: "export.gifWidth") }
        if let b = d.array(forKey: "export.batch") as? [String], !b.isEmpty { batchPresets = Set(b) }
        exportMode = d.bool(forKey: "export.batchMode") ? .batch : .single
        if aspect.isAppStore { codec = .h264; fps = 30; tenBit = false }
    }

    func cancelExport() {
        exportStopRequested = true
        exporter?.cancel()
    }
    func resetExport() {
        guard !isExporting else { return }
        exportState = .idle
        showExportResult = false
    }

    /// Runs the export that failed again: in a batch, only the files that didn't make it.
    func retryExport() {
        let failed = exportFailedIDs
        resetExport()
        startExport(only: exportMode == .batch && !failed.isEmpty ? failed : nil)
    }

    // MARK: Colour helpers

    func rgbColor(_ c: Color) -> Rgb { rgb(c) }

    private func rgb(_ c: Color) -> Rgb {
        let n = NSColor(c).usingColorSpace(.sRGB) ?? .white
        return Rgb(r: Float(n.redComponent), g: Float(n.greenComponent), b: Float(n.blueComponent))
    }

    func color(_ c: Rgb) -> Color {
        Color(.sRGB, red: Double(c.r), green: Double(c.g), blue: Double(c.b))
    }
}

func formatTime(_ t: Double) -> String {
    let t = max(0, t)
    let m = Int(t) / 60
    return String(format: "%d:%05.2f", m, t - Double(m * 60))
}

private extension OutputCodec {
    /// Bits per pixel per frame, for size estimates. ProRes measured: 924 MB for 4 s of 4K60.
    var bitsPerPixel: Double {
        switch self {
        case .hevc: 0.08
        case .h264: 0.14
        case .prores4444: 3.7
        }
    }
}

/// Something whose screen can be recorded.
enum RecordingSource: Identifiable {
    case simulator(SimulatorDevice)
    case device(IPhoneDevice)
    case window(MacWindow)

    var id: String {
        switch self {
        case .simulator(let d): return "sim-" + d.id
        case .device(let d): return "dev-" + d.id
        case .window(let w): return "win-\(w.id)"
        }
    }

    var name: String {
        switch self {
        case .simulator(let d): return d.name
        case .device(let d): return d.name
        case .window(let w): return w.name
        }
    }

    /// A Simulator or a device on a cable, not a Mac window.
    var isDevice: Bool { if case .window = self { false } else { true } }

    /// "Simulator", "iPhone", "iPad" or "Window", for labels.
    var kind: String {
        switch self {
        case .simulator: return "Simulator"
        case .device(let d): return d.kind
        case .window: return "Window"
        }
    }
}
