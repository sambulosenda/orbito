import AVFoundation
import Foundation

/// The audio lanes under the video.
public enum AudioLane: Int, CaseIterable, Sendable, Codable {
    case music = 0, voice = 1, effects = 2

    public var title: String {
        switch self {
        case .music: return "Music"
        case .voice: return "Voice"
        case .effects: return "Sound Effects"
        }
    }
}

/// A sound placed on the timeline: part of an audio file, at a time, with its own volume and fades.
public struct AudioClip: Identifiable, Equatable, Sendable, Codable {
    public var id = UUID()
    public var url: URL
    public var lane: AudioLane = .music
    /// Output seconds from the trim start.
    public var start: Double = 0
    /// Seconds into the file where it starts playing.
    public var sourceIn: Double = 0
    /// How long it plays (output seconds); nil: to the end of the file (or of the video, if it
    /// loops).
    public var duration: Double? = nil
    public var volume: Float = 0.8
    public var fadeIn: Double = 0
    public var fadeOut: Double = 0
    /// Start over from `sourceIn` when the file ends, until the clip's end.
    public var loop = false
    /// Lower it while the recording has sound (speech, UI sounds).
    public var duck = false
    /// Playback speed (1 = as recorded; 0.5 half, 2 double), keeping the pitch. Its times
    /// (`start`, `duration`, fades) are output seconds; `sourceIn` is seconds of the file.
    public var speed: Double = 1

    public init(url: URL, lane: AudioLane = .music, start: Double = 0) {
        self.url = url
        self.lane = lane
        self.start = start
    }

    /// How much of the file one output second plays.
    public var rate: Double { speed.isFinite ? min(4, max(0.25, speed)) : 1 }

    private enum CodingKeys: String, CodingKey {
        case id, url, lane, start, sourceIn, duration, volume, fadeIn, fadeOut, loop, duck, speed
    }

    /// Reads clips saved before a setting existed with its default.
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        url = try c.decode(URL.self, forKey: .url)
        lane = try c.decodeIfPresent(AudioLane.self, forKey: .lane) ?? .music
        start = try c.decodeIfPresent(Double.self, forKey: .start) ?? 0
        sourceIn = try c.decodeIfPresent(Double.self, forKey: .sourceIn) ?? 0
        duration = try c.decodeIfPresent(Double.self, forKey: .duration)
        volume = try c.decodeIfPresent(Float.self, forKey: .volume) ?? 0.8
        fadeIn = try c.decodeIfPresent(Double.self, forKey: .fadeIn) ?? 0
        fadeOut = try c.decodeIfPresent(Double.self, forKey: .fadeOut) ?? 0
        loop = try c.decodeIfPresent(Bool.self, forKey: .loop) ?? false
        duck = try c.decodeIfPresent(Bool.self, forKey: .duck) ?? false
        let s = try c.decodeIfPresent(Double.self, forKey: .speed) ?? 1
        speed = s.isFinite ? min(4, max(0.25, s)) : 1
    }

    public var name: String { url.deletingPathExtension().lastPathComponent }
}

/// Sound for an export: the recording's own audio plus audio clips on the lanes.
public struct AudioSettings: Equatable, Sendable, Codable {
    /// 0 mutes the recording; 1 is as recorded.
    public var recordingVolume: Float = 1
    /// Music, voice-over and sound effects on the timeline.
    public var clips: [AudioClip] = []
    /// A single music track (older projects and the CLI's --music). Opening a project turns it
    /// into a clip; see `allClips`.
    public var music: URL? = nil
    public var musicVolume: Float = 0.8
    public var musicFadeIn: Double = 0.5
    public var musicFadeOut: Double = 1.5
    /// Seconds into the music file where it starts (skip an intro).
    public var musicOffset: Double = 0
    /// Lower the music while the recording has sound (speech, UI sounds).
    public var duck = true

    public init() {}

    /// The single music track as a clip: looped under the whole video, as it always played.
    var legacyMusicClip: AudioClip? {
        guard let music else { return nil }
        var c = AudioClip(url: music, lane: .music)
        c.sourceIn = musicOffset
        c.volume = musicVolume
        c.fadeIn = musicFadeIn
        c.fadeOut = musicFadeOut
        c.loop = true
        c.duck = duck
        return c
    }

    /// Every clip to play, including the single music track if one is set the old way.
    public var allClips: [AudioClip] { (legacyMusicClip.map { [$0] } ?? []) + clips }

    private enum CodingKeys: String, CodingKey {
        case recordingVolume, clips, music, musicVolume, musicFadeIn, musicFadeOut, musicOffset, duck
    }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        recordingVolume = try c.decodeIfPresent(Float.self, forKey: .recordingVolume) ?? 1
        clips = try c.decodeIfPresent([AudioClip].self, forKey: .clips) ?? []
        music = try c.decodeIfPresent(URL.self, forKey: .music)
        musicVolume = try c.decodeIfPresent(Float.self, forKey: .musicVolume) ?? 0.8
        musicFadeIn = try c.decodeIfPresent(Double.self, forKey: .musicFadeIn) ?? 0.5
        musicFadeOut = try c.decodeIfPresent(Double.self, forKey: .musicFadeOut) ?? 1.5
        musicOffset = try c.decodeIfPresent(Double.self, forKey: .musicOffset) ?? 0
        duck = try c.decodeIfPresent(Bool.self, forKey: .duck) ?? true
        // An older project's music becomes the first clip, so it can be edited like the rest.
        if let legacy = legacyMusicClip {
            clips.insert(legacy, at: 0)
            music = nil
        }
    }
}

/// A mix covering output time 0..<seconds: the trimmed recording audio and the looped music,
/// with every volume change baked into an `AVAudioMix`. Used for both export and preview, so
/// they sound the same.
public struct AudioMix: @unchecked Sendable {
    public let composition: AVMutableComposition
    public let mix: AVMutableAudioMix
    public let hasRecordingAudio: Bool
    /// Whether any audio clip is in the mix.
    public let hasMusic: Bool
}

public enum AudioMixBuilder {
    /// How much quieter the music gets under recording sound.
    static let duckLevel: Float = 0.3

    /// `recording` is nil for stills. `start` is the trim start (input seconds) and `seconds` the
    /// video's length. `includeRecording` false leaves the recording out (the preview's player
    /// already plays it). With cards the video starts `lead` seconds into the mix and the mix runs
    /// `tail` seconds past its end: clips move with the video, except music from the video's start,
    /// which starts with the intro instead.
    public static func build(recording: AVAsset?, start: Double, seconds: Double, settings: AudioSettings,
                             includeRecording: Bool = true, lead: Double = 0, tail: Double = 0) async throws -> AudioMix? {
        let comp = AVMutableComposition()
        var params: [AVMutableAudioMixInputParameters] = []
        let range = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600),
                                duration: CMTime(seconds: seconds, preferredTimescale: 600))
        let lead = max(0, lead)
        let video = seconds
        let seconds = lead + video + max(0, tail)
        var recordingTrack: AVAssetTrack?
        if let recording, let track = try await recording.loadTracks(withMediaType: .audio).first {
            recordingTrack = track
        }
        let useRecording = recordingTrack != nil && settings.recordingVolume > 0
        if includeRecording, useRecording, let track = recordingTrack,
           let ct = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try ct.insertTimeRange(range, of: track, at: CMTime(seconds: lead, preferredTimescale: 600))
            let p = AVMutableAudioMixInputParameters(track: ct)
            p.setVolume(settings.recordingVolume, at: .zero)
            params.append(p)
        }
        var hasMusic = false
        // Recording loudness, for clips that duck under it (measured once).
        var loudFlags: [Bool]?? = nil
        for clip in settings.allClips {
            let asset = AVURLAsset(url: clip.url)
            guard let track = try await asset.loadTracks(withMediaType: .audio).first,
                  let ct = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
            let length = try await asset.load(.duration).seconds
            let sourceIn = min(max(0, clip.sourceIn), max(0, length - 0.05))
            // Music laid from the video's start is the bed: it starts under the intro.
            let bed = clip.lane == .music && clip.start <= 0.01 && lead > 0
            let begin = bed ? 0 : lead + max(0, clip.start)
            guard begin < seconds - 0.01 else { continue }
            // Where the clip ends: its own length, else the file's end (or the video's, if looping).
            // At another speed each piece of the file is stretched or squeezed in time.
            let rate = clip.rate
            let natural = clip.loop ? seconds - begin : (length - sourceIn) / rate
            let end = min(seconds, begin + max(0.05, clip.duration.map { bed ? $0 + lead : $0 } ?? natural))
            var at = begin
            var from = sourceIn
            while at < end - 0.01, length - from > 0.05 {
                let piece = min((length - from) / rate, end - at)
                let source = piece * rate
                try ct.insertTimeRange(CMTimeRange(start: CMTime(seconds: from, preferredTimescale: 600),
                                                   duration: CMTime(seconds: source, preferredTimescale: 600)),
                                       of: track, at: CMTime(seconds: at, preferredTimescale: 600))
                if abs(rate - 1) > 0.001 {
                    ct.scaleTimeRange(CMTimeRange(start: CMTime(seconds: at, preferredTimescale: 600),
                                                  duration: CMTime(seconds: source, preferredTimescale: 600)),
                                      toDuration: CMTime(seconds: piece, preferredTimescale: 600))
                }
                at += piece
                from = clip.loop ? sourceIn : length
            }
            var loud: [Bool]?
            if clip.duck && useRecording, let rec = recordingTrack {
                if loudFlags == nil { loudFlags = .some(try await loudness(rec, start: start, seconds: video)) }
                loud = loudFlags ?? nil
            }
            let p = AVMutableAudioMixInputParameters(track: ct)
            // Faster or slower without going higher or lower.
            if abs(rate - 1) > 0.001 { p.audioTimePitchAlgorithm = .spectral }
            applyEnvelope(p, clip: clip, begin: begin, end: at, seconds: seconds, loud: loud, loudFrom: lead)
            params.append(p)
            hasMusic = true
        }
        guard !params.isEmpty else { return nil }
        let mix = AVMutableAudioMix()
        mix.inputParameters = params
        return AudioMix(composition: comp, mix: mix, hasRecordingAudio: includeRecording && useRecording, hasMusic: hasMusic)
    }

    /// A clip's volume over time: its level, fades at its own start and end, and ducking where
    /// the recording is loud. Sampled every 0.1 s into linear ramps.
    /// `loud` covers the video, which starts `loudFrom` seconds into the mix.
    static func applyEnvelope(_ p: AVMutableAudioMixInputParameters, clip: AudioClip, begin: Double, end: Double,
                              seconds: Double, loud: [Bool]?, loudFrom: Double = 0) {
        let step = 0.1
        func duckAmount(_ t: Double) -> Float {
            guard let loud, !loud.isEmpty else { return 0 }
            // Ducked when sound is near (0.3 s look-ahead and release), eased in and out.
            var best: Double = 0
            for k in stride(from: -0.5, through: 0.5, by: step) {
                let i = Int(((t - loudFrom + k) / step).rounded())
                if i >= 0, i < loud.count, loud[i] {
                    best = max(best, 1 - abs(k) / 0.5)
                }
            }
            let s = min(1, best * 1.6)
            return Float(s * s * (3 - 2 * s))
        }
        func volume(_ t: Double) -> Float {
            guard t >= begin - 1e-6, t <= end + 1e-6 else { return 0 }
            var v = clip.volume
            if clip.fadeIn > 0 { v *= Float(min(1, (t - begin) / clip.fadeIn)) }
            if clip.fadeOut > 0 { v *= Float(min(1, max(0, (end - t) / clip.fadeOut))) }
            v *= 1 - (1 - duckLevel) * duckAmount(t)
            return v
        }
        // Only ramp across the clip's own span; silence elsewhere is the track's empty time.
        var t = begin
        var prev = volume(begin)
        p.setVolume(prev, at: CMTime(seconds: begin, preferredTimescale: 600))
        while t < end {
            let next = min(end, t + step)
            let v = volume(next)
            p.setVolumeRamp(fromStartVolume: prev, toEndVolume: v,
                            timeRange: CMTimeRange(start: CMTime(seconds: t, preferredTimescale: 600),
                                                   end: CMTime(seconds: next, preferredTimescale: 600)))
            prev = v
            t = next
        }
        _ = seconds
    }

    /// Whether each 0.1 s window of the recording's audio has sound (RMS above about -34 dBFS).
    static func loudness(_ track: AVAssetTrack, start: Double, seconds: Double) async throws -> [Bool] {
        guard let asset = track.asset else { return [] }
        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600),
                                       duration: CMTime(seconds: seconds, preferredTimescale: 600))
        let rate = 16_000.0
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: rate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false,
            AVLinearPCMIsBigEndianKey: false,
        ])
        reader.add(out)
        guard reader.startReading() else { return [] }
        let window = Int(rate * 0.1)
        var flags: [Bool] = []
        var acc: Double = 0
        var n = 0
        while let sample = out.copyNextSampleBuffer(), let block = CMSampleBufferGetDataBuffer(sample) {
            let length = CMBlockBufferGetDataLength(block)
            guard length >= 4 else { continue } // no samples: nothing to copy into
            var data = [Float](repeating: 0, count: length / 4)
            data.withUnsafeMutableBytes { _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!) }
            for x in data {
                acc += Double(x * x)
                n += 1
                if n == window {
                    flags.append((acc / Double(n)).squareRoot() > 0.02)
                    acc = 0
                    n = 0
                }
            }
        }
        return flags
    }
}

/// Feeds a mix into an AVAssetWriter as AAC, alongside the video, on its own queue.
final class AudioWriter {
    let input: AVAssetWriterInput
    private let reader: AVAssetReader
    private let output: AVAssetReaderAudioMixOutput
    private let queue = DispatchQueue(label: "demo-animator.audio")
    private let done = DispatchGroup()

    /// Moves every sample this much earlier: a window of the output starts at 0 in its file.
    private let shift: CMTime

    /// `window`: only that stretch of the mix (output seconds), written from 0.
    init(mix: AudioMix, window: ClosedRange<Double>? = nil) throws {
        reader = try AVAssetReader(asset: mix.composition)
        if let window {
            let from = CMTime(seconds: window.lowerBound, preferredTimescale: 48_000)
            reader.timeRange = CMTimeRange(start: from, end: CMTime(seconds: window.upperBound, preferredTimescale: 48_000))
            shift = from
        } else {
            shift = .zero
        }
        output = AVAssetReaderAudioMixOutput(audioTracks: mix.composition.tracks(withMediaType: .audio), audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsNonInterleaved: false,
            AVLinearPCMIsBigEndianKey: false,
        ])
        output.audioMix = mix.mix
        reader.add(output)
        input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 192_000,
        ])
        input.expectsMediaDataInRealTime = false
    }

    /// Call after the writer has started its session.
    func start() throws {
        guard reader.startReading() else { throw ExportError.reader(reader.error?.localizedDescription ?? "audio start failed") }
        done.enter()
        var finished = false
        input.requestMediaDataWhenReady(on: queue) { [self] in
            while input.isReadyForMoreMediaData, !finished {
                if let sample = output.copyNextSampleBuffer() {
                    input.append(Self.shifted(sample, by: shift) ?? sample)
                } else {
                    finished = true
                    input.markAsFinished()
                    done.leave()
                }
            }
        }
    }

    func wait() { done.wait() }

    func cancel() { reader.cancelReading() }

    /// The sample `by` earlier (nil: no shift, or it couldn't be retimed).
    private static func shifted(_ sample: CMSampleBuffer, by shift: CMTime) -> CMSampleBuffer? {
        guard shift != .zero else { return nil }
        var count: CMItemCount = 0
        guard CMSampleBufferGetSampleTimingInfoArray(sample, entryCount: 0, arrayToFill: nil, entriesNeededOut: &count) == noErr, count > 0 else { return nil }
        var timing = [CMSampleTimingInfo](repeating: CMSampleTimingInfo(), count: count)
        guard CMSampleBufferGetSampleTimingInfoArray(sample, entryCount: count, arrayToFill: &timing, entriesNeededOut: &count) == noErr else { return nil }
        for i in timing.indices {
            timing[i].presentationTimeStamp = CMTimeSubtract(timing[i].presentationTimeStamp, shift)
            if timing[i].decodeTimeStamp.isValid { timing[i].decodeTimeStamp = CMTimeSubtract(timing[i].decodeTimeStamp, shift) }
        }
        var out: CMSampleBuffer?
        guard CMSampleBufferCreateCopyWithNewTiming(allocator: nil, sampleBuffer: sample, sampleTimingEntryCount: count,
                                                    sampleTimingArray: &timing, sampleBufferOut: &out) == noErr else { return nil }
        return out
    }
}

/// Peak levels of an audio file or composition for drawing its waveform: one value (0..1) per
/// 1/`perSecond` of a second, the loudest sample in that slice. Decoded at a low rate, mono.
public enum AudioWaveform {
    public static func peaks(_ url: URL, perSecond: Int = 40) async -> [Float] {
        await peaks(AVURLAsset(url: url), perSecond: perSecond)
    }

    public static func peaks(_ asset: AVAsset, perSecond: Int = 40) async -> [Float] {
        guard let tracks = try? await asset.loadTracks(withMediaType: .audio), let track = tracks.first,
              let reader = try? AVAssetReader(asset: asset) else { return [] }
        let rate = 8_000.0
        let out = AVAssetReaderAudioMixOutput(audioTracks: [track], audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: rate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false,
            AVLinearPCMIsBigEndianKey: false,
        ])
        out.alwaysCopiesSampleData = false
        reader.add(out)
        guard reader.startReading() else { return [] }
        let bucket = max(1, Int(rate) / max(1, perSecond))
        var peaks: [Float] = []
        var peak: Float = 0
        var n = 0
        while let sample = out.copyNextSampleBuffer() {
            if Task.isCancelled { reader.cancelReading(); return [] }
            let pts = CMSampleBufferGetPresentationTimeStamp(sample)
            if pts.isValid, !pts.seconds.isNaN, pts.seconds > 0 {
                let targetBucket = Int((pts.seconds * Double(perSecond)).rounded(.down))
                if targetBucket > peaks.count + 1 {
                    if n > 0 { peaks.append(min(1, peak)); peak = 0; n = 0 }
                    if targetBucket > peaks.count {
                        peaks.append(contentsOf: repeatElement(0, count: targetBucket - peaks.count))
                    }
                }
            }
            guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
            let length = CMBlockBufferGetDataLength(block)
            guard length >= 4 else { continue } // no samples: nothing to copy into
            var data = [Float](repeating: 0, count: length / 4)
            data.withUnsafeMutableBytes { _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!) }
            for x in data {
                peak = max(peak, abs(x))
                n += 1
                if n == bucket { peaks.append(min(1, peak)); peak = 0; n = 0 }
            }
        }
        if n > 0 { peaks.append(min(1, peak)) }
        return peaks
    }

    /// The file's length in seconds (0 if unreadable).
    public static func length(_ url: URL) async -> Double {
        (try? await AVURLAsset(url: url).load(.duration).seconds) ?? 0
    }
}
