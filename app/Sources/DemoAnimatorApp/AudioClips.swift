import AnimatorKit
import AppKit
import UniformTypeIdentifiers

/// Audio clips on the timeline: adding, changing and placing them, and what the timeline needs
/// to draw them (lengths and waveforms, loaded once per file).
extension AppModel {
    static let audioTypes: [UTType] = [.audio, .mp3, .mpeg4Audio, .wav, .aiff]

    var selectedAudio: UUID? {
        get { if case .audio(let id) = selection { id } else { nil } }
        set {
            if let newValue { selection = .audio(newValue) } else if case .audio = selection { selection = nil }
        }
    }

    /// Output length of the trimmed video (clip times are from its start).
    var outputLength: Double { max(0.1, preview.trimEnd - preview.trimStart) }

    /// How long a clip plays on the timeline.
    func length(of clip: AudioClip) -> Double {
        if let d = clip.duration { return max(0.05, min(d, outputLength - clip.start)) }
        if clip.loop { return max(0.05, outputLength - clip.start) }
        let file = audioLengths[clip.url] ?? 0
        return max(0.05, min((file - clip.sourceIn) / clip.rate, outputLength - clip.start))
    }

    /// Loads a file's length and waveform for the timeline (once).
    func loadAudioInfo(_ url: URL) {
        if audio.clips.contains(where: { $0.url == url && $0.lane == .music }) { loadBeat(url) }
        guard audioLengths[url] == nil else { return }
        audioLengths[url] = 0
        Task {
            let length = await AudioWaveform.length(url)
            let peaks = await AudioWaveform.peaks(url)
            audioLengths[url] = length
            audioPeaks[url] = peaks
        }
    }

    /// Adds files from an open panel as clips on `lane`, at the playhead (music at the start).
    func addAudio(lane: AudioLane) {
        guard !refuseLocked(TrackLane(lane)) else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Self.audioTypes
        panel.allowsMultipleSelection = lane == .effects
        panel.message = lane == .music ? "Choose a music track" : lane == .voice ? "Choose a voice-over" : "Choose sounds"
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        addAudio(panel.urls, lane: lane)
    }

    /// Import Media: any mix of screenshots, recordings and audio, each sorted to where it goes.
    func importMedia() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Self.clipTypes + Self.audioTypes
        panel.allowsMultipleSelection = true
        panel.message = "Choose screenshots, recordings, music or sounds"
        guard panel.runModal() == .OK else { return }
        importFiles(panel.urls)
    }

    /// Screenshots and recordings go after the last clip; audio goes on a lane (see `dropAudio`).
    /// False if none of the files can be used.
    @discardableResult
    func importFiles(_ urls: [URL]) -> Bool {
        func conforms(_ url: URL, _ t: UTType) -> Bool { UTType(filenameExtension: url.pathExtension)?.conforms(to: t) ?? false }
        let media = urls.filter { conforms($0, .movie) || conforms($0, .image) }
        let audio = urls.filter { conforms($0, .audio) && !conforms($0, .movie) }
        guard !media.isEmpty || !audio.isEmpty else { return false }
        if !media.isEmpty { switchMode(to: .edit); addClips(media) }
        if !audio.isEmpty { dropAudio(audio) }
        return true
    }

    /// Adds audio files dropped on the window: long ones (over 8 s) as music, short ones as
    /// sound effects at the playhead.
    func dropAudio(_ urls: [URL]) {
        Task {
            var music: [URL] = [], effects: [URL] = []
            for url in urls {
                if await AudioWaveform.length(url) > 8 { music.append(url) } else { effects.append(url) }
            }
            if !music.isEmpty { addAudio(music, lane: .music) }
            if !effects.isEmpty { addAudio(effects, lane: .effects) }
        }
    }

    /// Adds files as clips on `lane`, at the playhead (music at the start). One undo step.
    func addAudio(_ urls: [URL], lane: AudioLane) {
        guard !urls.isEmpty, !refuseLocked(TrackLane(lane)) else { return }
        checkpoint()
        let at = lane == .music ? 0 : max(0, preview.time - preview.trimStart)
        for url in urls {
            var clip = AudioClip(url: url, lane: lane, start: at)
            switch lane {
            case .music:
                clip.volume = 0.8; clip.fadeIn = 0.5; clip.fadeOut = 1.5; clip.loop = true; clip.duck = true
            case .voice:
                clip.volume = 1
            case .effects:
                clip.volume = 0.9
            }
            audio.clips.append(clip)
            loadAudioInfo(url)
            selectedAudio = clip.id
        }
        switchMode(to: .edit)
    }

    /// Changes a clip in place (one undo step per call; the timeline calls it on release).
    func updateAudio(_ id: UUID, _ change: (inout AudioClip) -> Void) {
        guard let i = audio.clips.firstIndex(where: { $0.id == id }) else { return }
        checkpoint()
        var c = audio.clips[i]
        change(&c)
        c.start = max(0, c.start)
        c.sourceIn = max(0, c.sourceIn)
        if let d = c.duration { c.duration = max(0.05, d) }
        audio.clips[i] = c
    }

    func removeAudio(_ id: UUID) {
        checkpoint()
        audio.clips.removeAll { $0.id == id }
        if selectedAudio == id { selectedAudio = nil }
    }

    /// Splits the audio clip under the playhead (only `only` when given, else the selected one first)
    /// into two clips. False if no matching audio clip is there.
    @discardableResult
    func splitAudioAtPlayhead(only id: UUID? = nil) -> Bool {
        let t = preview.time - preview.trimStart
        let inside = { (c: AudioClip) in t > c.start + 0.05 && t < c.start + self.length(of: c) - 0.05 }
        let idx: Int?
        if let id {
            idx = audio.clips.firstIndex { $0.id == id && inside($0) }
        } else {
            idx = audio.clips.firstIndex(where: { $0.id == selectedAudio && inside($0) })
                ?? audio.clips.firstIndex(where: inside)
        }
        guard let i = idx else { return false }
        checkpoint()
        var first = audio.clips[i], second = first
        let offset = t - first.start
        let total = length(of: first)
        first.duration = offset
        first.fadeOut = 0
        second.id = UUID()
        second.start = t
        second.duration = total - offset
        second.fadeIn = 0
        // Where the file is at the cut; a looping clip wraps around.
        let period = (audioLengths[first.url] ?? 0) - first.sourceIn
        let played = offset * first.rate // seconds of the file the first part plays
        second.sourceIn = first.sourceIn + (first.loop && period > 0.05 ? played.truncatingRemainder(dividingBy: period) : played)
        audio.clips[i] = first
        audio.clips.insert(second, at: i + 1)
        selectedAudio = second.id
        return true
    }

    /// A copy of the clip starting at each tap (on the effects lane): a click on every tap in
    /// one step. The original stays where it is.
    func placeOnEveryTap(_ id: UUID) {
        guard let clip = audio.clips.first(where: { $0.id == id }) else { return }
        let times = editedTouches.tracks.map(\.begin).map { $0 - preview.trimStart }.filter { $0 >= 0 && $0 < outputLength }
        guard !times.isEmpty else { NSSound.beep(); return }
        checkpoint()
        for t in times where abs(t - clip.start) > 0.02 {
            var copy = clip
            copy.id = UUID()
            copy.start = t
            copy.lane = .effects
            copy.loop = false
            audio.clips.append(copy)
        }
    }
}
