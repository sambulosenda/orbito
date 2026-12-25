import AnimatorKit
import Foundation

/// Code clips in a window: which of its movies were drawn from a page, and swapping a clip's
/// movie for a new one when the page or a control changes.
extension AppModel {
    /// The code clip `url` is the movie of, if it is one.
    func codeClip(for url: URL) -> CodeClip? {
        if let clip = codeClips[url.lastPathComponent] { return clip }
        guard CodeClip.parts(ofFileNamed: url.lastPathComponent) != nil else { return nil }
        return CodeClip.sidecar(forMovie: url)
    }

    func register(_ clip: CodeClip) {
        if codeClips[clip.fileName] != clip { codeClips[clip.fileName] = clip }
    }

    /// Whether every clip on Device 1 was drawn from a page.
    func isDrawn(_ footage: Footage) -> Bool {
        !footage.clips.isEmpty && footage.clips.allSatisfy { codeClip(for: $0.url) != nil }
    }

    /// Every movie the window plays: Device 1's clips, its cover screen's, then the other devices' clips.
    var playedURLs: [URL] { (footage?.clips.map(\.url) ?? []) + (outerVideo.map { [$0] } ?? []) + extraTracks.map(\.url) }

    /// The code clips the window plays now, each once, in the order they first play.
    var codeClipsInUse: [CodeClip] {
        var seen = Set<UUID>()
        return playedURLs.compactMap { url in
            guard let clip = codeClip(for: url), seen.insert(clip.id).inserted else { return nil }
            return clip
        }
    }

    /// The clip with this id (its whole id, or the first 8 characters), as the window plays it now.
    func codeClipInUse(_ id: String) -> CodeClip? {
        let key = id.lowercased()
        return codeClipsInUse.first { $0.id.uuidString.lowercased() == key || $0.id.uuidString.lowercased().hasPrefix(key) && key.count >= 8 }
    }

    /// Whether the window still plays `clip` as it is here. Filming takes long enough for the user
    /// to change it meanwhile.
    func stillPlays(_ clip: CodeClip) -> Bool { codeClipInUse(clip.id.uuidString)?.fileName == clip.fileName }

    /// Where a code clip plays: "Device 1" and the other devices' clips, for an agent.
    func placesOf(_ clip: CodeClip) -> [String] {
        var places: [String] = []
        if footage?.clips.contains(where: { codeClip(for: $0.url)?.id == clip.id }) == true { places.append("device 1") }
        if let outer = outerVideo, codeClip(for: outer)?.id == clip.id { places.append("cover screen") }
        for t in extraTracks where codeClip(for: t.url)?.id == clip.id { places.append("device clip \(t.id.uuidString)") }
        return places
    }

    /// Plays `new` (filmed into `movie`) wherever `old` plays. A different length carries over to
    /// the clips that showed the whole of the old one; Device 1's cuts start afresh then, since
    /// they were made along the old length. Call inside a step. True when Device 1's cuts were reset.
    @discardableResult
    func swapCodeClip(_ old: CodeClip, for new: CodeClip, movie: URL) async -> Bool {
        register(new)
        let lengthChanged = abs(new.duration - old.duration) > 0.001
        var tracks = extraTracks
        for i in tracks.indices where codeClip(for: tracks[i].url)?.id == old.id {
            if lengthChanged {
                if abs(tracks[i].duration - old.duration) < 0.05 { tracks[i].duration = new.duration }
                tracks[i].duration = min(tracks[i].duration, new.duration)
                tracks[i].edits = nil
                tracks[i].sourceIn = 0
            }
            tracks[i].url = movie
        }
        if tracks != extraTracks { extraTracks = tracks }
        if let outer = outerVideo, codeClip(for: outer)?.id == old.id { outerVideo = movie }
        guard var clips = footage?.clips, clips.contains(where: { codeClip(for: $0.url)?.id == old.id }) else { return false }
        for i in clips.indices where codeClip(for: clips[i].url)?.id == old.id {
            if lengthChanged, clips[i].sourceIn < 0.001, abs(clips[i].duration - old.duration) < 0.05 { clips[i].duration = new.duration }
            clips[i].sourceIn = min(clips[i].sourceIn, max(0, new.duration - 0.1))
            clips[i].duration = min(clips[i].duration, new.duration - clips[i].sourceIn)
            clips[i].url = movie
        }
        let resetCuts = lengthChanged && !(edits?.isIdentity(sourceDuration: sourceDuration) ?? true)
        await replaceFootageClips(clips, keepingEdits: !lengthChanged)
        return resetCuts
    }
}
