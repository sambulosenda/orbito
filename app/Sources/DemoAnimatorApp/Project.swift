import AVFoundation
import AnimatorKit
import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let demoProject = UTType(exportedAs: "com.sambulosenda.orbito.project", conformingTo: .json)
}

/// A saved project: everything you edit, plus where the recording is. JSON, so it's readable.
struct ProjectFile: Codable {
    var version = 2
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
}

struct ClipRef: Codable {
    var path: String
    var relative: String?
    var duration: Double
    /// Seconds into the file where the clip starts (a recording split into clips).
    var sourceIn: Double?
}

enum ProjectError: Error, CustomStringConvertible {
    case missingVideo(String)
    var description: String {
        switch self {
        case .missingVideo(let path): return "Can't find the recording this project uses (\(path)). Move it back, or open the video and redo the edit."
        }
    }
}

extension AppModel {
    func save() {
        if let url = projectURL { write(to: url) } else { saveAs() }
    }

    func saveAs() {
        guard input != nil else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.demoProject]
        panel.nameFieldStringValue = fileName + ".orbito"
        panel.directoryURL = projectURL?.deletingLastPathComponent() ?? workingFolder
        if panel.runModal() == .OK, let url = panel.url { write(to: url) }
    }

    func write(to url: URL) {
        guard let input, let footage else { return }
        let dir = url.deletingLastPathComponent()
        let file = ProjectFile(
            video: input.path, videoRelative: relativePath(from: dir, to: input),
            clips: footage.clips.map { ClipRef(path: $0.url.path, relative: relativePath(from: dir, to: $0.url), duration: $0.duration,
                                                sourceIn: $0.sourceIn > 0 ? $0.sourceIn : nil) },
            motion: motion, aspect: aspect, backgroundMode: backgroundMode, color1: rgbColor(color1), color2: rgbColor(color2),
            backgroundImage: backgroundImage, backgroundVideo: backgroundVideo, style: style, audio: audio, titles: titles, cards: cards, shots: shots,
            crop: crop, censors: censors, touches: touches, edits: edits,
            trimStart: preview.trimStart, trimEnd: preview.trimEnd,
            stillDuration: preview.isStill ? preview.duration : nil)
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(file).write(to: url, options: .atomic)
            didSave(to: url)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    func openProject(_ url: URL) {
        do {
            let file = try JSONDecoder().decode(ProjectFile.self, from: Data(contentsOf: url))
            // A list of clips with nothing in it (a file edited by hand, or cut short) is no
            // list: the project still names its first recording.
            let listed = file.clips ?? []
            let refs = listed.isEmpty ? [ClipRef(path: file.video, relative: file.videoRelative, duration: 0)] : listed
            let clips = try refs.map { ref -> FootageClip in
                var video = URL(fileURLWithPath: ref.path)
                if !FileManager.default.fileExists(atPath: video.path), let rel = ref.relative {
                    video = URL(fileURLWithPath: rel, relativeTo: url.deletingLastPathComponent()).standardizedFileURL
                }
                guard FileManager.default.fileExists(atPath: video.path) else { throw ProjectError.missingVideo(ref.path) }
                return FootageClip(url: video, duration: ref.duration, sourceIn: ref.sourceIn ?? 0)
            }
            mode = .edit // a saved project is mid-edit
            loadProject(file, footage: Footage(clips), from: url)
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't open “\(url.deletingPathExtension().lastPathComponent)”"
            alert.informativeText = (error as? ProjectError)?.description ?? "The project file couldn't be read."
            alert.runModal()
        }
    }

    private func relativePath(from dir: URL, to file: URL) -> String {
        let a = dir.standardizedFileURL.pathComponents, b = file.standardizedFileURL.pathComponents
        var i = 0
        while i < min(a.count, b.count), a[i] == b[i] { i += 1 }
        return (Array(repeating: "..", count: a.count - i) + b[i...]).joined(separator: "/")
    }
}
