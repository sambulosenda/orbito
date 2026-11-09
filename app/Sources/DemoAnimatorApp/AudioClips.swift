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
        return max(0.05, min(file - clip.sourceIn, outputLength - clip.start))
    }

    /// Loads a file's length and waveform for the timeline (once).
    func loadAudioInfo(_ url: URL) {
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
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Self.audioTypes
        panel.allowsMultipleSelection = lane == .effects
        panel.message = lane == .music ? "Choose a music track" : lane == .voice ? "Choose a voice-over" : "Choose sounds"
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        checkpoint()
        let at = lane == .music ? 0 : max(0, preview.time - preview.trimStart)
        for url in panel.urls {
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
        inspectorTab = .audio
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
