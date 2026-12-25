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
            foldMarkers: foldMarkers.isEmpty ? nil : foldMarkers,
            outerVideo: outerVideo,
            outerVideoOffset: outerVideo != nil && abs(outerVideoOffset) > 0.005 ? outerVideoOffset : nil,
            captions: captions.isEmpty ? nil : captions,
            offLanes: offLanes.isEmpty ? nil : offLanes.sorted { $0.rawValue < $1.rawValue },
            lockedLanes: lockedLanes.isEmpty ? nil : lockedLanes.sorted { $0.rawValue < $1.rawValue },
            lockedDeviceTracks: lockedDeviceTracks.isEmpty ? nil : lockedDeviceTracks.sorted { $0.uuidString < $1.uuidString },
            environmentImage: environmentImage)
        file.customSize = aspect == .custom ? customSize : nil
        file.screenChrome = screenChrome.isActive ? screenChrome : nil
        file.callouts = callouts.isEmpty ? nil : callouts
        let drawn = codeClipsPlayed
        file.codeClips = drawn.isEmpty ? nil : drawn
        file.hands = hands.isEmpty ? nil : hands
        file.typing = typing.isEmpty ? nil : typing
        file.scene = scene
        file.notes = notes.saved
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

    /// Every file the project could come to show, not only those it shows now: a background
    /// that's set but not chosen, a logo with no card on, a picture a code clip's control
    /// goes back to.
    var filesNamed: [URL] {
        (projectFile(savedIn: nil)?.files ?? []) + codeClipsPlayed.flatMap(\.picturesNamed)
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
        let keepOutside = keepOutside.union(movies(showing: keepOutside, outside: current))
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

    /// The code clips' movies that show one of `pictures` (paths): what's kept out of the package
    /// isn't to get in as a movie of it, filmed when a control changed. One that is already in
    /// the package `current` came with it, and stays.
    private func movies(showing pictures: Set<String>, outside current: URL?) -> [String] {
        guard !pictures.isEmpty else { return [] }
        return playedURLs.filter { url in
            codeClip(for: url)?.pictures.contains { pictures.contains($0.standardizedFileURL.path) } == true
                && current.map { ProjectPackage.isInside(url, package: $0) } != true
        }.map(\.standardizedFileURL.path)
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
            Task { _ = await present(file, from: url, savedIn: url.deletingLastPathComponent(), named: url.deletingPathExtension().lastPathComponent) }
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
    /// uses couldn't be found and nobody pointed it out. `received` is where one from another Mac
    /// was read from, while its owner hasn't been asked about the files on this Mac it uses.
    func present(_ file: ProjectFile, from url: URL?, savedIn dir: URL?, named name: String, unsaved: Bool = false,
                 receivedFrom received: URL? = nil) async -> Bool {
        var file = file
        file.follow(FileAccess.regain(file.bookmarks))
        await refilmCodeClips(&file, receivedFrom: received)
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
                documentLog.info("asking where \(path, privacy: .public) is (\(self.document?.windowControllers.first?.window?.isVisible == true ? "sheet" : "alert", privacy: .public))")
                guard let found = await locate(path, for: name) else { return false }
                file.follow([path: found])
                located = true
            } catch {
                documentLog.error("can't show \(name, privacy: .public): \(error.localizedDescription, privacy: .public)")
                return false
            }
        }
        mode = .edit // a saved project is mid-edit
        // Found by hand, the new place is a change to save, or it is asked for again next time.
        loadProject(file, footage: footage!, from: url, unsaved: located || unsaved)
        return true
    }

    /// The code clips the project names, known to the window; any whose movie is gone from
    /// everywhere the project looks (a cache cleared, a project from a Mac that didn't package
    /// it) is filmed again from its page. A project from another Mac only shows its own pictures
    /// that way: one naming a picture on this Mac would put it in a movie, and the movie in the
    /// project, before its owner has been asked (see `ProjectDocument.askAboutCopying`).
    private func refilmCodeClips(_ file: inout ProjectFile, receivedFrom received: URL?) async {
        var moved: [String: URL] = [:]
        let clips = file.codeClips ?? []
        let names = Set(clips.map(\.fileName))
        for clip in clips {
            register(clip)
            var named = file.files.filter { $0.lastPathComponent == clip.fileName }
            if named.isEmpty {
                // A picture of its has changed since, and its name with it: its movie is the one
                // of its own that no other version saved here goes by.
                let id = String(clip.id.uuidString.lowercased().prefix(8))
                let old = file.files.filter { CodeClip.parts(ofFileNamed: $0.lastPathComponent)?.id == id && !names.contains($0.lastPathComponent) }
                if let name = old.first?.lastPathComponent, old.allSatisfy({ $0.lastPathComponent == name }) {
                    named = old
                    codeClips[name] = clip
                }
            }
            guard !named.isEmpty, !named.contains(where: { FileManager.default.fileExists(atPath: $0.path) }) else { continue }
            if let received, !clip.pictures.allSatisfy({ ProjectPackage.isInside($0, package: received) }) {
                documentLog.error("not filming \(clip.name, privacy: .public) again: it names pictures outside its project")
                continue
            }
            do {
                let out = try await CodeClipRenderer.render(clip)
                for u in named { moved[u.path] = out.movie }
            } catch {
                documentLog.error("couldn't film \(clip.name, privacy: .public) again: \(String(describing: error), privacy: .public)")
            }
        }
        file.follow(moved)
    }

    /// Every code clip the project plays (each version once), to save with it.
    var codeClipsPlayed: [CodeClip] {
        var seen = Set<String>()
        return playedURLs.compactMap { url in
            guard seen.insert(url.lastPathComponent).inserted else { return nil }
            return codeClip(for: url)
        }
    }

    /// Asks where a project's recording is now. Nil when the answer is to give up. As a sheet on
    /// the project's window: an app-wide modal here, while macOS is still bringing back last
    /// time's windows, held up everything else (the agent bridge among it) and could crash on
    /// the app becoming active under it.
    private func locate(_ path: String, for project: String) async -> URL? {
        let window = document?.windowControllers.first?.window.flatMap { $0.isVisible ? $0 : nil }
        let name = URL(fileURLWithPath: path).lastPathComponent
        let alert = NSAlert()
        alert.messageText = "Where is “\(name)”?"
        alert.informativeText = FileAccess.sandboxed
            ? "“\(project)” uses this recording, and Bezelcut can't get to it at \(path). Show where it is to open the project."
            : "“\(project)” uses this recording, and it isn't at \(path) any more. Show where it is now to open the project."
        alert.addButton(withTitle: "Locate…")
        alert.addButton(withTitle: "Cancel")
        let answer = if let window { await alert.beginSheetModal(for: window) } else { alert.runModal() }
        guard answer == .alertFirstButtonReturn else { return nil }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie, .image]
        panel.message = "Choose “\(name)”, or the recording that replaces it"
        panel.prompt = "Use"
        panel.directoryURL = URL(fileURLWithPath: path).deletingLastPathComponent()
        let chosen = if let window { await panel.beginSheetModal(for: window) } else { panel.runModal() }
        return chosen == .OK ? panel.url : nil
    }

    /// The recordings a project uses, found where it says they are or, failing that, where
    /// they are relative to the project's own folder.
    func footage(of file: ProjectFile, savedIn dir: URL?) throws -> Footage {
        try file.footage(savedIn: dir) { ref in
            // A project made with Try Sample names the sample inside the copy of Bezelcut that made
            // it; once that copy is moved or renamed (or it's opened in another), use this one's.
            ref.path.hasSuffix(".app/Contents/Resources/Sample.mp4") ? Self.sampleURL : nil
        }
    }

    /// Points each extra device track at its recording: where the project says, or failing that
    /// where it is relative to the project's folder. Throws for the first that is in neither.
    func findExtraTracks(of file: inout ProjectFile, savedIn dir: URL?) throws {
        try file.findExtraTracks(savedIn: dir)
    }

    private func relativePath(from dir: URL, to file: URL) -> String {
        let a = dir.standardizedFileURL.pathComponents, b = file.standardizedFileURL.pathComponents
        var i = 0
        while i < min(a.count, b.count), a[i] == b[i] { i += 1 }
        return (Array(repeating: "..", count: a.count - i) + b[i...]).joined(separator: "/")
    }
}
