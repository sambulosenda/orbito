import Foundation

/// What fills the frame behind the device.
public enum BackgroundMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case auto, gradient, solid, image, video, blur, transparent
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .auto: return "Automatic"
        case .gradient: return "Gradient"
        case .solid: return "Solid Colour"
        case .image: return "Image"
        case .blur: return "Blurred Video"
        case .video: return "Video"
        case .transparent: return "Transparent"
        }
    }
}

/// A timeline row that can be switched off (left out of the preview and the export) or locked
/// against edits on the timeline, as Matte's tracks can. Extra device tracks have their own
/// switch (`DeviceTrack.hidden`) and lock.
public enum TrackLane: String, Codable, CaseIterable, Sendable {
    case titles, captions, camera, device, rotation, blur, video, taps, music, voice, effects
    /// The times a hand is in the picture for.
    case hand
    /// A foldable's cover screen: its own recording, under the video.
    case cover

    /// Whether the row has an off switch. Blurs don't: one switched off would export what it
    /// hides. The video is the scene itself.
    /// The hand's own switch is in the Device inspector.
    public var canSwitchOff: Bool { self != .blur && self != .video && self != .hand }

    /// The row's name, for messages.
    public var title: String {
        switch self {
        case .titles: return "Titles"
        case .captions: return "Captions"
        case .camera: return "Camera"
        case .device: return "Device"
        case .rotation: return "Rotation"
        case .blur: return "Blur"
        case .hand: return "Hand"
        case .video: return "Video"
        case .taps: return "Taps"
        case .music: return "Music"
        case .voice: return "Voice"
        case .effects: return "Sound Effects"
        case .cover: return "Cover"
        }
    }

    public init(_ lane: AudioLane) {
        switch lane {
        case .music: self = .music
        case .voice: self = .voice
        case .effects: self = .effects
        }
    }
}

/// A saved project: everything you edit, plus where the recording is. JSON, so it's readable:
/// Project.json in an `.orbito` package (version 4), or the whole `.orbito` file before that.
/// The app, its exports and the agent server (bezelcut-mcp) all read projects through this, and
/// render them through `renderOptions`, so what each draws is the same.
/// A note given on the cut, and what Bezelcut said it did about it.
public struct ProjectNote: Codable, Sendable, Equatable {
    public var text: String
    /// Seconds of the video where the playhead was, and the same moment on the timeline's clock.
    public var at: Double
    public var pin: Double
    public var about: String?
    public var said: String
    public var undone: Bool

    public init(text: String, at: Double, pin: Double, about: String?, said: String, undone: Bool) {
        self.text = text; self.at = at; self.pin = pin; self.about = about; self.said = said; self.undone = undone
    }
}

public struct ProjectFile: Codable, Sendable {
    /// The newest form of the file this build writes and fully understands.
    public static let currentVersion = 4
    public var version = ProjectFile.currentVersion
    /// The first clip: absolute path, and the path relative to the project file (used if the
    /// absolute one moved). Version 1 projects have only this.
    public var video: String
    public var videoRelative: String?
    /// Every clip in order (version 2), each found the same way as `video`.
    public var clips: [ClipRef]?
    public var motion: MotionPreset
    public var aspect: OutputAspect
    /// Custom export dimensions when `aspect == .custom`.
    public var customSize: CustomExportSize? = nil
    public var backgroundMode: BackgroundMode
    public var color1: Rgb
    public var color2: Rgb
    public var backgroundImage: URL?
    public var backgroundVideo: URL?
    public var style: Style
    public var audio: AudioSettings
    public var titles: [Title]
    public var cards: CardSettings
    public var shots: [CameraShot]
    public var crop: CropSettings
    public var censors: [Censor]
    /// The times a hand is in the picture for; none: throughout (where the style has a hand).
    public var hands: [HandClip]? = nil
    /// What the hands type on a laptop.
    public var typing: [TypedText]? = nil
    public var touches: TouchSet
    public var edits: EditList?
    public var trimStart: Double
    public var trimEnd: Double
    /// How long a screenshot plays (nil: a recording, or the default length).
    public var stillDuration: Double? = nil
    /// Multi-device tracks, primary placement and mid-clip rotation markers (version 3).
    public var extraTracks: [DeviceTrack]? = nil
    /// Each extra track's recording relative to the project file, by track id (used if the
    /// absolute one moved), as for the clips.
    public var extraTrackRelatives: [String: String]? = nil
    public var primaryPlacement: PrimaryPlacement? = nil
    public var primaryVisibleEnd: Double? = nil
    public var rotationMarkers: [DeviceRotation]? = nil
    /// Timeline fold keyframes for a foldable iPhone Duo.
    public var foldMarkers: [DeviceFold]? = nil
    /// Optional paired outer cover screen recording or screenshot for iPhone Duo.
    public var outerVideo: URL? = nil
    /// Seconds offset for the paired outer screen recording relative to the primary video.
    public var outerVideoOffset: Double? = nil
    public var captions: CaptionTrack? = nil
    /// Notes given on the cut (⌘K, a sentence), pinned where they were given.
    public var notes: [ProjectNote]? = nil
    /// Callouts pointing at controls on the screen (none before they existed).
    public var callouts: [Callout]? = nil
    /// Timeline rows switched off (left out of the export) and locked, as the timeline shows them.
    public var offLanes: [TrackLane]? = nil
    public var lockedLanes: [TrackLane]? = nil
    public var lockedDeviceTracks: [UUID]? = nil
    /// A picture lighting the device in place of the studio.
    public var environmentImage: URL? = nil
    /// On-screen UI chrome (iOS status bar, browser frame, macOS menu bar, dock, desktop padding).
    public var screenChrome: ScreenChrome? = nil
    /// The pre-rendered scene the recordings play in, in place of the 3D devices.
    public var scene: SceneChoice? = nil
    /// The way back to each file the project uses, by its path, for the sandboxed copy of the
    /// app. Nil when saved by the copy that isn't sandboxed.
    public var bookmarks: [String: Data]? = nil
    /// The copies in the package (version 4): each file the project uses, by the path it's
    /// named by above, to where its copy is in the package ("Media/Recording.mov").
    public var packaged: [String: String]? = nil
    /// Files named above that a package never copies in: ones on this Mac that a project from
    /// another Mac named, which its owner chose not to copy.
    public var keepOutside: [String]? = nil
    /// The pages of the code clips the project plays (each movie it names that one was filmed
    /// from), so they can be changed and filmed again, here or on another Mac.
    public var codeClips: [CodeClip]? = nil

    public init(video: String, videoRelative: String? = nil, clips: [ClipRef]? = nil, motion: MotionPreset, aspect: OutputAspect,
                backgroundMode: BackgroundMode, color1: Rgb, color2: Rgb, backgroundImage: URL? = nil, backgroundVideo: URL? = nil,
                style: Style, audio: AudioSettings, titles: [Title], cards: CardSettings, shots: [CameraShot], crop: CropSettings,
                censors: [Censor], touches: TouchSet, edits: EditList?, trimStart: Double, trimEnd: Double, stillDuration: Double? = nil,
                extraTracks: [DeviceTrack]? = nil, extraTrackRelatives: [String: String]? = nil, primaryPlacement: PrimaryPlacement? = nil,
                primaryVisibleEnd: Double? = nil, rotationMarkers: [DeviceRotation]? = nil, foldMarkers: [DeviceFold]? = nil,
                outerVideo: URL? = nil, outerVideoOffset: Double? = nil, captions: CaptionTrack? = nil,
                offLanes: [TrackLane]? = nil, lockedLanes: [TrackLane]? = nil, lockedDeviceTracks: [UUID]? = nil,
                environmentImage: URL? = nil) {
        self.video = video
        self.videoRelative = videoRelative
        self.clips = clips
        self.motion = motion
        self.aspect = aspect
        self.backgroundMode = backgroundMode
        self.color1 = color1
        self.color2 = color2
        self.backgroundImage = backgroundImage
        self.backgroundVideo = backgroundVideo
        self.style = style
        self.audio = audio
        self.titles = titles
        self.cards = cards
        self.shots = shots
        self.crop = crop
        self.censors = censors
        self.touches = touches
        self.edits = edits
        self.trimStart = trimStart
        self.trimEnd = trimEnd
        self.stillDuration = stillDuration
        self.extraTracks = extraTracks
        self.extraTrackRelatives = extraTrackRelatives
        self.primaryPlacement = primaryPlacement
        self.primaryVisibleEnd = primaryVisibleEnd
        self.rotationMarkers = rotationMarkers
        self.foldMarkers = foldMarkers
        self.outerVideo = outerVideo
        self.outerVideoOffset = outerVideoOffset
        self.captions = captions
        self.offLanes = offLanes
        self.lockedLanes = lockedLanes
        self.lockedDeviceTracks = lockedDeviceTracks
        self.environmentImage = environmentImage
    }

    /// Every file the project reads besides itself.
    public var files: [URL] {
        let recordings = clips?.map { URL(fileURLWithPath: $0.path) } ?? []
        let extra = extraTracks?.map(\.url) ?? []
        let others = [backgroundImage, backgroundVideo, cards.logo, environmentImage, audio.music, outerVideo].compactMap { $0 }
        return [URL(fileURLWithPath: video)] + recordings + extra + others + audio.clips.map(\.url) + titles.compactMap(\.image)
            + codeClipPictures
    }

    /// The pictures code clips show: kept with the project, to film them again.
    var codeClipPictures: [URL] { (codeClips ?? []).flatMap(\.pictures) }

    /// The files the project shows, which a package copies in. A background picture or video
    /// that isn't the background, and a logo with no card on, stay names only: nothing the
    /// project doesn't show leaves with it.
    public var filesInUse: [URL] {
        var shown: [URL?] = [environmentImage, audio.music]
        if style.deviceSize == .duo { shown.append(outerVideo) }
        if backgroundMode == .image { shown.append(backgroundImage) }
        if backgroundMode == .video { shown.append(backgroundVideo) }
        if cards.intro || cards.outro { shown.append(cards.logo) }
        let recordings = clips?.map { URL(fileURLWithPath: $0.path) } ?? []
        let extra = extraTracks?.map(\.url) ?? []
        return [URL(fileURLWithPath: video)] + recordings + extra + shown.compactMap { $0 } + audio.clips.map(\.url)
            + titles.compactMap(\.image) + codeClipPictures
    }

    /// Follows files that have moved since the project was saved (`moved`: old path to where
    /// the file is now).
    public mutating func follow(_ moved: [String: URL]) {
        guard !moved.isEmpty else { return }
        func now(_ url: URL?) -> URL? { url.map { moved[$0.path] ?? $0 } }
        video = moved[video]?.path ?? video
        for i in (clips ?? []).indices { clips![i].path = moved[clips![i].path]?.path ?? clips![i].path }
        for i in (extraTracks ?? []).indices {
            extraTracks![i].url = moved[extraTracks![i].url.path] ?? extraTracks![i].url
        }
        backgroundImage = now(backgroundImage)
        backgroundVideo = now(backgroundVideo)
        cards.logo = now(cards.logo)
        environmentImage = now(environmentImage)
        audio.music = now(audio.music)
        for i in audio.clips.indices { audio.clips[i].url = moved[audio.clips[i].url.path] ?? audio.clips[i].url }
        for i in titles.indices { titles[i].image = now(titles[i].image) }
        for i in (codeClips ?? []).indices { codeClips![i].follow(moved) }
    }
}

/// One of a project's recordings, played back to back with the others.
public struct ClipRef: Codable, Sendable {
    public var path: String
    public var relative: String?
    public var duration: Double
    /// Seconds into the file where the clip starts (a recording split into clips).
    public var sourceIn: Double?

    public init(path: String, relative: String? = nil, duration: Double, sourceIn: Double? = nil) {
        self.path = path
        self.relative = relative
        self.duration = duration
        self.sourceIn = sourceIn
    }
}

public enum ProjectError: Error, CustomStringConvertible, LocalizedError {
    case missingVideo(String)
    case newer
    /// Not a project file Bezelcut can read (damaged, or not JSON of a project at all).
    case unreadable
    /// Nothing open to save.
    case empty

    /// Running in the App Sandbox (the App Store copy), where a file that's there but was never
    /// handed to the app looks the same as one that's gone.
    static let sandboxed = ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil

    // What AppKit's alerts show (opening or saving a document).
    public var errorDescription: String? {
        switch self {
        case .empty: return "There's nothing in this window to save yet."
        default: return "This project can't be opened."
        }
    }
    public var recoverySuggestion: String? {
        if case .empty = self { return "Open a recording or screenshot first." }
        return description
    }

    public var description: String {
        switch self {
        case .newer: return "It was saved by a newer version of Bezelcut. Opening it here could lose what this version doesn't know about, so it's left alone. Update Bezelcut to open it."
        case .unreadable: return "The project file couldn't be read. It may be damaged, or not a Bezelcut project."
        case .empty: return "There's nothing to save yet."
        case .missingVideo(let path):
            return Self.sandboxed
                ? "Bezelcut can't get to the recording this project uses (\(path)). If it is still there, open the recording itself once with File > Open, then open the project again."
                : "Can't find the recording this project uses (\(path)). Move it back, or open the video and redo the edit."
        }
    }
}

extension ProjectFile {
    /// A project file's contents, checked first for a version newer than this build knows.
    public static func decode(_ data: Data) throws -> ProjectFile {
        // Asked of the file before anything else is read from it: a later version may
        // have changed what the rest means.
        struct Stamp: Decodable { var version: Int? }
        if let version = (try? JSONDecoder().decode(Stamp.self, from: data))?.version, version > ProjectFile.currentVersion {
            throw ProjectError.newer
        }
        return try JSONDecoder().decode(ProjectFile.self, from: data)
    }

    /// Reads a project: a package, whose files are then found at their copies in it, or a
    /// project file from before packages.
    public static func read(from url: URL) throws -> ProjectFile {
        let data = try Data(contentsOf: ProjectPackage.jsonURL(for: url))
        var file: ProjectFile
        do {
            file = try decode(data)
        } catch let error as ProjectError {
            throw error
        } catch {
            throw ProjectError.unreadable
        }
        if ProjectPackage.isPackage(url) { file.follow(ProjectPackage.packagedURLs(file.packaged, in: url)) }
        return file
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    /// The recordings, found where the project says they are or, failing that, where they are
    /// relative to the project's own folder `dir` (then `fallback`'s answer for a clip, if any).
    public func footage(savedIn dir: URL?, fallback: (ClipRef) -> URL? = { _ in nil }) throws -> Footage {
        // A list of clips with nothing in it (a file edited by hand, or cut short) is no
        // list: the project still names its first recording.
        let listed = clips ?? []
        let refs = listed.isEmpty ? [ClipRef(path: video, relative: videoRelative, duration: 0)] : listed
        return Footage(try refs.map { ref -> FootageClip in
            var video = URL(fileURLWithPath: ref.path)
            if !FileManager.default.fileExists(atPath: video.path), let rel = ref.relative, let dir {
                video = URL(fileURLWithPath: rel, relativeTo: dir).standardizedFileURL
            }
            if !FileManager.default.fileExists(atPath: video.path), let other = fallback(ref) { video = other }
            guard FileManager.default.fileExists(atPath: video.path) else { throw ProjectError.missingVideo(ref.path) }
            return FootageClip(url: video, duration: ref.duration, sourceIn: ref.sourceIn ?? 0)
        })
    }

    /// Points each extra device track at its recording: where the project says, or failing that
    /// where it is relative to the project's folder `dir`. Throws for the first in neither.
    public mutating func findExtraTracks(savedIn dir: URL?) throws {
        for i in (extraTracks ?? []).indices {
            let track = extraTracks![i]
            guard !FileManager.default.fileExists(atPath: track.url.path) else { continue }
            if let rel = extraTrackRelatives?[track.id.uuidString], let dir {
                let moved = URL(fileURLWithPath: rel, relativeTo: dir).standardizedFileURL
                if FileManager.default.fileExists(atPath: moved.path) {
                    extraTracks![i].url = moved
                    continue
                }
            }
            throw ProjectError.missingVideo(track.url.path)
        }
    }
}

// MARK: - What it draws

extension ProjectFile {
    /// The rows switched off.
    public var off: Set<TrackLane> { Set(offLanes ?? []) }

    /// What the preview and the export get: everything except what's switched off.
    public var liveTitles: [Title] { off.contains(.titles) ? [] : titles }

    /// Callouts are words on screen: they go with the titles' row.
    public var liveCallouts: [Callout] { off.contains(.titles) ? [] : (callouts ?? []) }

    public var liveShots: [CameraShot] {
        off.isDisjoint(with: [.camera, .device]) ? shots : shots.filter { !off.contains($0.isDevice ? .device : .camera) }
    }

    public var liveRotations: [DeviceRotation] { off.contains(.rotation) ? [] : (rotationMarkers ?? []) }

    public var liveFolds: [DeviceFold] { off.contains(.rotation) ? [] : (foldMarkers ?? []) }

    public var liveOuter: URL? { off.contains(.cover) ? nil : outerVideo }

    public var liveAudio: AudioSettings {
        guard !off.isDisjoint(with: [.music, .voice, .effects]) else { return audio }
        var a = audio
        a.clips.removeAll { off.contains(TrackLane($0.lane)) }
        if off.contains(.music) { a.music = nil }
        return a
    }

    /// The background as the renderer takes it.
    public var background: BackgroundChoice {
        switch backgroundMode {
        case .auto: return .auto
        case .gradient: return .gradient(top: color1, bottom: color2)
        case .solid: return .solid(color1)
        case .image: return backgroundImage.map { .image($0) } ?? .auto
        case .video: return backgroundVideo.map { .video($0) } ?? .auto
        case .blur: return .blurredVideo
        case .transparent: return .transparent
        }
    }

    /// The video's own length: from the in point to the out point (the cards not counted).
    public var content: Double { max(0.1, trimEnd - trimStart) }

    /// The project as the renderer draws it: the scene, the edit, the words and the sound, in
    /// the project's own shape. What a file is written as (size, codec, frame rate, GIF or PNG)
    /// is the caller's to add.
    public func renderOptions() -> ExportOptions {
        var o = ExportOptions()
        o.aspect = aspect
        o.customSize = customSize
        o.touches = edits.map { $0.remap(touches) } ?? touches
        o.edits = edits
        o.audio = liveAudio
        o.titles = liveTitles
        o.callouts = liveCallouts
        o.captions = captions ?? CaptionTrack()
        o.cameraShots = liveShots
        o.crop = crop
        o.censors = censorRegions(censors, edits: edits)
        o.handSpans = handSpans(hands ?? [], edits: edits)
        o.typing = Typing.keys(typing ?? [], edits: edits)
        o.cards = cards
        o.motion = motion
        o.background = background
        o.environment = environmentImage
        o.screenChrome = screenChrome ?? ScreenChrome()
        o.scene = scene?.options
        o.style = style
        o.primaryPlacement = primaryPlacement ?? PrimaryPlacement()
        o.primaryVisibleEnd = primaryVisibleEnd
        o.rotationMarkers = liveRotations
        o.foldMarkers = liveFolds
        o.outerVideo = liveOuter
        o.outerVideoOffset = outerVideoOffset ?? 0
        o.extraTracks = extraTracks ?? []
        o.start = trimStart
        o.end = trimEnd
        if let stillDuration { o.stillDuration = stillDuration }
        return o
    }
}
