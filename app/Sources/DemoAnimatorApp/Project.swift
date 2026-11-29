import AVFoundation
import AnimatorKit
import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// A package (a folder shown as one file) holding Project.json and the media (see
    /// ProjectPackage). 1.0's projects, plain JSON files, have the same extension.
    static let demoProject = UTType(exportedAs: "com.sambulosenda.orbito.project", conformingTo: .package)
}

/// A saved project: everything you edit, plus where the recording is. JSON, so it's readable:
/// Project.json in an `.orbito` package (version 4), or the whole `.orbito` file before that.
struct ProjectFile: Codable {
    /// The newest form of the file this build writes and fully understands.
    static let currentVersion = 4
    var version = ProjectFile.currentVersion
    /// The first clip: absolute path, and the path relative to the project file (used if the
    /// absolute one moved). Version 1 projects have only this.
    var video: String
    var videoRelative: String?
    /// Every clip in order (version 2), each found the same way as `video`.
    var clips: [ClipRef]?
    var motion: MotionPreset
    var aspect: OutputAspect
    var backgroundMode: BackgroundMode
    var color1: Rgb
    var color2: Rgb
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
    var trimStart: Double
    var trimEnd: Double
    /// How long a screenshot plays (nil: a recording, or the default length).
    var stillDuration: Double? = nil
    /// Multi-device tracks, primary placement and mid-clip rotation markers (version 3).
    var extraTracks: [DeviceTrack]? = nil
    /// Each extra track's recording relative to the project file, by track id (used if the
    /// absolute one moved), as for the clips.
    var extraTrackRelatives: [String: String]? = nil
    var primaryPlacement: PrimaryPlacement? = nil
    var primaryVisibleEnd: Double? = nil
    var rotationMarkers: [DeviceRotation]? = nil
    var captions: CaptionTrack? = nil
    /// Timeline rows switched off (left out of the export) and locked, as the timeline shows them.
    var offLanes: [TrackLane]? = nil
    var lockedLanes: [TrackLane]? = nil
    var lockedDeviceTracks: [UUID]? = nil
    /// A picture lighting the device in place of the studio.
    var environmentImage: URL? = nil
    /// The way back to each file the project uses, by its path, for the sandboxed copy of the
    /// app (see FileAccess). Nil when saved by the copy that isn't sandboxed.
    var bookmarks: [String: Data]? = nil
    /// The copies in the package (version 4): each file the project uses, by the path it's
    /// named by above, to where its copy is in the package ("Media/Recording.mov").
    var packaged: [String: String]? = nil
    /// Files named above that a package never copies in: ones on this Mac that a project from
    /// another Mac named, which its owner chose not to copy (see ProjectDocument).
    var keepOutside: [String]? = nil

    /// Every file the project reads besides itself.
    var files: [URL] {
        let recordings = clips?.map { URL(fileURLWithPath: $0.path) } ?? []
        let extra = extraTracks?.map(\.url) ?? []
        let others = [backgroundImage, backgroundVideo, cards.logo, environmentImage, audio.music].compactMap { $0 }
        return [URL(fileURLWithPath: video)] + recordings + extra + others + audio.clips.map(\.url) + titles.compactMap(\.image)
    }

    /// The files the project shows, which a package copies in. A background picture or video
    /// that isn't the background, and a logo with no card on, stay names only: nothing the
    /// project doesn't show leaves with it.
    var filesInUse: [URL] {
        var shown: [URL?] = [environmentImage, audio.music]
        if backgroundMode == .image { shown.append(backgroundImage) }
        if backgroundMode == .video { shown.append(backgroundVideo) }
        if cards.intro || cards.outro { shown.append(cards.logo) }
        let recordings = clips?.map { URL(fileURLWithPath: $0.path) } ?? []
        let extra = extraTracks?.map(\.url) ?? []
        return [URL(fileURLWithPath: video)] + recordings + extra + shown.compactMap { $0 } + audio.clips.map(\.url)
            + titles.compactMap(\.image)
    }

    /// Follows files that have moved since the project was saved (`moved`: old path to where
    /// the file is now, from its bookmark).
    mutating func follow(_ moved: [String: URL]) {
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
    }
}

struct ClipRef: Codable {
    var path: String
    var relative: String?
    var duration: Double
    /// Seconds into the file where the clip starts (a recording split into clips).
    var sourceIn: Double?
}

enum ProjectError: Error, CustomStringConvertible, LocalizedError {
    case missingVideo(String)
    case newer
    /// Not a project file Orbito can read (damaged, or not JSON of a project at all).
    case unreadable
    /// Nothing open to save.
    case empty

    // What AppKit's alerts show (opening or saving a document).
    var errorDescription: String? {
        switch self {
        case .empty: return "There's nothing in this window to save yet."
        default: return "This project can't be opened."
        }
    }
    var recoverySuggestion: String? {
        if case .empty = self { return "Open a recording or screenshot first." }
        return description
    }

    var description: String {
        switch self {
        case .newer: return "It was saved by a newer version of Orbito. Opening it here could lose what this version doesn't know about, so it's left alone. Update Orbito to open it."
        case .unreadable: return "The project file couldn't be read. It may be damaged, or not an Orbito project."
        case .empty: return "There's nothing to save yet."

        case .missingVideo(let path):
            // Sandboxed, a recording that is there but was never handed to this copy of the
            // app looks the same as one that is gone.
            return FileAccess.sandboxed
                ? "Orbito can't get to the recording this project uses (\(path)). If it is still there, open the recording itself once with File > Open, then open the project again."
                : "Can't find the recording this project uses (\(path)). Move it back, or open the video and redo the edit."
        }
    }
}

extension ProjectFile {
    /// A project file's contents, checked first for a version newer than this build knows.
    static func decode(_ data: Data) throws -> ProjectFile {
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
    static func read(from url: URL) throws -> ProjectFile {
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

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}

extension AppModel {
    /// The project as it stands. `dir` is the folder its file goes in: the recordings are
    /// also noted relative to it, so the project and its recordings can move together (nil
    /// for a copy that isn't the user's to move, which notes only where they are).
    func projectFile(savedIn dir: URL?) -> ProjectFile? {
        guard let input, let footage else { return nil }
        var file = ProjectFile(
            video: input.path, videoRelative: dir.map { relativePath(from: $0, to: input) },
            clips: footage.clips.map { clip in
                ClipRef(path: clip.url.path, relative: dir.map { relativePath(from: $0, to: clip.url) }, duration: clip.duration,
                        sourceIn: clip.sourceIn > 0 ? clip.sourceIn : nil)
            },
            motion: motion, aspect: aspect, backgroundMode: backgroundMode, color1: rgbColor(color1), color2: rgbColor(color2),
            backgroundImage: backgroundImage, backgroundVideo: backgroundVideo, style: style, audio: audio, titles: titles, cards: cards, shots: shots,
            crop: crop, censors: censors, touches: touches, edits: edits,
            trimStart: preview.trimStart, trimEnd: preview.trimEnd,
            // The screenshot's own length: with device tracks the scene can run longer.
            stillDuration: preview.isStill ? preview.primaryDuration : nil,
            extraTracks: extraTracks.isEmpty ? nil : extraTracks,
            extraTrackRelatives: extraTracks.isEmpty ? nil : dir.map { dir in
                Dictionary(uniqueKeysWithValues: extraTracks.map { ($0.id.uuidString, relativePath(from: dir, to: $0.url)) })
            },
            primaryPlacement: primaryPlacement.isIdentity ? nil : primaryPlacement,
            primaryVisibleEnd: primaryVisibleEnd,
            rotationMarkers: rotationMarkers.isEmpty ? nil : rotationMarkers,
            captions: captions.isEmpty ? nil : captions,
            offLanes: offLanes.isEmpty ? nil : offLanes.sorted { $0.rawValue < $1.rawValue },
            lockedLanes: lockedLanes.isEmpty ? nil : lockedLanes.sorted { $0.rawValue < $1.rawValue },
            lockedDeviceTracks: lockedDeviceTracks.isEmpty ? nil : lockedDeviceTracks.sorted { $0.uuidString < $1.uuidString },
            environmentImage: environmentImage)
        file.bookmarks = FileAccess.bookmarks(for: file.files)
        return file
    }

    /// What a package holds: the JSON, and the files to copy into its Media folder.
    struct PackageContents: Sendable {
        var json: Data
        var copies: [ProjectPackage.Copy]
        /// Each file named in the JSON to its copy in the package, for `lastPackaged`.
        var packaged: [String: String]
    }

    /// The project as a package. `dir` is the folder the package goes in (recordings are also
    /// noted relative to it, as before packages). Files inside the project's own package
    /// (`current`) are always copied in, since that's the package being replaced; the rest only
    /// when `embedOthers` (not for an autosaved draft, which would copy a recording on another
    /// disk every few seconds). A file that has gone since it was added is copied from where an
    /// earlier save put it (`lastPackaged`, in `current`).
    func packageContents(savedIn dir: URL?, embedOthers: Bool, current: URL? = nil,
                         lastPackaged: [String: String] = [:], keepOutside: Set<String> = []) throws -> PackageContents {
        guard var file = projectFile(savedIn: dir) else { throw ProjectError.empty }
        file.keepOutside = keepOutside.isEmpty ? nil : keepOutside.sorted()
        var copies: [ProjectPackage.Copy] = []
        var packaged: [String: String] = [:]
        var names = Set<String>()
        var seen = Set<String>()
        for url in file.filesInUse {
            let path = url.standardizedFileURL.path
            guard seen.insert(path).inserted else { continue }
            guard !keepOutside.contains(path) else { continue }
            guard embedOthers || current.map({ ProjectPackage.isInside(url, package: $0) }) == true else { continue }
            var source = url
            if !FileManager.default.fileExists(atPath: source.path) {
                guard let current, let relative = lastPackaged[url.path] ?? lastPackaged[path] else { continue }
                let kept = current.appendingPathComponent(relative)
                guard FileManager.default.fileExists(atPath: kept.path) else { continue }
                source = kept
            }
            guard ProjectPackage.isEmbeddable(source) else { continue }
            let name = ProjectPackage.uniqueName(url.lastPathComponent, used: &names)
            copies.append(ProjectPackage.Copy(from: source, name: name))
            packaged[url.path] = ProjectPackage.mediaFolder + "/" + name
        }
        file.packaged = packaged.isEmpty ? nil : packaged
        return PackageContents(json: try file.encoded(), copies: copies, packaged: packaged)
    }

    /// Writes the project as a package at `url` outside its document (the screenshot harness).
    func write(to url: URL) {
        do {
            let contents = try packageContents(savedIn: url.deletingLastPathComponent(), embedOthers: true)
            try? FileManager.default.removeItem(at: url)
            try ProjectPackage.write(json: contents.json, copies: contents.copies, to: url)
            didSave(to: url)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    /// Loads the project at `url` into this window (the screenshot harness; a document reads its
    /// file itself and calls `present`).
    func openProject(_ url: URL) {
        do {
            let file = try ProjectFile.read(from: url)
            _ = present(file, from: url, savedIn: url.deletingLastPathComponent(), named: url.deletingPathExtension().lastPathComponent)
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't open “\(url.deletingPathExtension().lastPathComponent)”"
            alert.informativeText = (error as? ProjectError)?.description ?? "The project file couldn't be read."
            alert.runModal()
        }
    }

    /// Shows a project read from its file. `url` is the project's file (nil for a draft never
    /// saved, brought back from autosave), `dir` the folder its relative paths start from, and
    /// `unsaved` that what's in `file` isn't in a file of its own yet. False when a recording it
    /// uses couldn't be found and nobody pointed it out.
    func present(_ file: ProjectFile, from url: URL?, savedIn dir: URL?, named name: String, unsaved: Bool = false) -> Bool {
        var file = file
        file.follow(FileAccess.regain(file.bookmarks))
        // A recording that isn't where the project says (moved, renamed, or, in the
        // sandboxed copy, never handed over) can be pointed out, one at a time.
        var located = false
        var footage: Footage?
        while footage == nil {
            do {
                let found = try self.footage(of: file, savedIn: dir)
                // The other devices' recordings are needed as much: found the same way.
                try findExtraTracks(of: &file, savedIn: dir)
                footage = found
            } catch ProjectError.missingVideo(let path) {
                guard let found = locate(path, for: name) else { return false }
                file.follow([path: found])
                located = true
            } catch {
                return false
            }
        }
        mode = .edit // a saved project is mid-edit
        // Found by hand, the new place is a change to save, or it is asked for again next time.
        loadProject(file, footage: footage!, from: url, unsaved: located || unsaved)
        return true
    }

    /// Asks where a project's recording is now. Nil when the answer is to give up.
    private func locate(_ path: String, for project: String) -> URL? {
        let name = URL(fileURLWithPath: path).lastPathComponent
        let alert = NSAlert()
        alert.messageText = "Where is “\(name)”?"
        alert.informativeText = FileAccess.sandboxed
            ? "“\(project)” uses this recording, and Orbito can't get to it at \(path). Show where it is to open the project."
            : "“\(project)” uses this recording, and it isn't at \(path) any more. Show where it is now to open the project."
        alert.addButton(withTitle: "Locate…")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie, .image]
        panel.message = "Choose “\(name)”, or the recording that replaces it"
        panel.prompt = "Use"
        panel.directoryURL = URL(fileURLWithPath: path).deletingLastPathComponent()
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// The recordings a project uses, found where it says they are or, failing that, where
    /// they are relative to the project's own folder.
    func footage(of file: ProjectFile, savedIn dir: URL?) throws -> Footage {
        // A list of clips with nothing in it (a file edited by hand, or cut short) is no
        // list: the project still names its first recording.
        let listed = file.clips ?? []
        let refs = listed.isEmpty ? [ClipRef(path: file.video, relative: file.videoRelative, duration: 0)] : listed
        return Footage(try refs.map { ref -> FootageClip in
            var video = URL(fileURLWithPath: ref.path)
            if !FileManager.default.fileExists(atPath: video.path), let rel = ref.relative, let dir {
                video = URL(fileURLWithPath: rel, relativeTo: dir).standardizedFileURL
            }
            // A project made with Try Sample names the sample inside the copy of Orbito that made
            // it; once that copy is moved or renamed (or it's opened in another), use this one's.
            if !FileManager.default.fileExists(atPath: video.path),
               ref.path.hasSuffix(".app/Contents/Resources/Sample.mp4"), let sample = Self.sampleURL {
                video = sample
            }
            guard FileManager.default.fileExists(atPath: video.path) else { throw ProjectError.missingVideo(ref.path) }
            return FootageClip(url: video, duration: ref.duration, sourceIn: ref.sourceIn ?? 0)
        })
    }

    /// Points each extra device track at its recording: where the project says, or failing that
    /// where it is relative to the project's folder. Throws for the first that is in neither.
    func findExtraTracks(of file: inout ProjectFile, savedIn dir: URL?) throws {
        for i in (file.extraTracks ?? []).indices {
            let track = file.extraTracks![i]
            guard !FileManager.default.fileExists(atPath: track.url.path) else { continue }
            if let rel = file.extraTrackRelatives?[track.id.uuidString], let dir {
                let moved = URL(fileURLWithPath: rel, relativeTo: dir).standardizedFileURL
                if FileManager.default.fileExists(atPath: moved.path) {
                    file.extraTracks![i].url = moved
                    continue
                }
            }
            throw ProjectError.missingVideo(track.url.path)
        }
    }

    private func relativePath(from dir: URL, to file: URL) -> String {
        let a = dir.standardizedFileURL.pathComponents, b = file.standardizedFileURL.pathComponents
        var i = 0
        while i < min(a.count, b.count), a[i] == b[i] { i += 1 }
        return (Array(repeating: "..", count: a.count - i) + b[i...]).joined(separator: "/")
    }
}
