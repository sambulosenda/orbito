import AVFoundation
import Foundation

/// Sound for an export: the recording's own audio plus an optional music track.
public struct AudioSettings: Equatable, Sendable, Codable {
    /// 0 mutes the recording; 1 is as recorded.
    public var recordingVolume: Float = 1
    public var music: URL? = nil
    public var musicVolume: Float = 0.8
    public var musicFadeIn: Double = 0.5
    public var musicFadeOut: Double = 1.5
    /// Seconds into the music file where it starts (skip an intro).
    public var musicOffset: Double = 0
    /// Lower the music while the recording has sound (speech, UI sounds).
    public var duck = true

    public init() {}
}

/// A mix covering output time 0..<seconds: the trimmed recording audio and the looped music,
/// with every volume change baked into an `AVAudioMix`. Used for both export and preview, so
/// they sound the same.
public struct AudioMix: @unchecked Sendable {
    public let composition: AVMutableComposition
    public let mix: AVMutableAudioMix
    public let hasRecordingAudio: Bool
    public let hasMusic: Bool
}

public enum AudioMixBuilder {
    /// How much quieter the music gets under recording sound.
    static let duckLevel: Float = 0.3

    /// `recording` is nil for stills. `start` is the trim start (input seconds). `includeRecording`
    /// false leaves the recording out (the preview's player already plays it).
    public static func build(recording: AVAsset?, start: Double, seconds: Double, settings: AudioSettings,
                             includeRecording: Bool = true) async throws -> AudioMix? {
        let comp = AVMutableComposition()
        var params: [AVMutableAudioMixInputParameters] = []
        let range = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600),
                                duration: CMTime(seconds: seconds, preferredTimescale: 600))
        var recordingTrack: AVAssetTrack?
        if let recording, let track = try await recording.loadTracks(withMediaType: .audio).first {
            recordingTrack = track
        }
        let useRecording = recordingTrack != nil && settings.recordingVolume > 0
        if includeRecording, useRecording, let track = recordingTrack,
           let ct = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try ct.insertTimeRange(range, of: track, at: .zero)
            let p = AVMutableAudioMixInputParameters(track: ct)
            p.setVolume(settings.recordingVolume, at: .zero)
            params.append(p)
        }
        var hasMusic = false
        if let url = settings.music {
            let music = AVURLAsset(url: url)
            if let track = try await music.loadTracks(withMediaType: .audio).first,
               let ct = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                let length = try await music.load(.duration).seconds
                let offset = min(max(0, settings.musicOffset), max(0, length - 0.5))
                // Loop the music until the video is covered.
                var at = 0.0
                var from = offset
                while at < seconds - 0.01, length - from > 0.05 {
                    let piece = min(length - from, seconds - at)
                    try ct.insertTimeRange(CMTimeRange(start: CMTime(seconds: from, preferredTimescale: 600),
                                                       duration: CMTime(seconds: piece, preferredTimescale: 600)),
                                           of: track, at: CMTime(seconds: at, preferredTimescale: 600))
                    at += piece
                    from = 0
                }
                let duck = settings.duck && useRecording && recordingTrack != nil
                    ? try await loudness(recordingTrack!, start: start, seconds: seconds)
                    : nil
                let p = AVMutableAudioMixInputParameters(track: ct)
                applyMusicEnvelope(p, settings: settings, seconds: seconds, loud: duck)
                params.append(p)
                hasMusic = true
            }
        }
        guard !params.isEmpty else { return nil }
        let mix = AVMutableAudioMix()
        mix.inputParameters = params
        return AudioMix(composition: comp, mix: mix, hasRecordingAudio: includeRecording && useRecording, hasMusic: hasMusic)
    }

    /// Music volume over time: fade in, fade out, and duck where the recording is loud.
    /// Sampled every 0.1 s into linear ramps.
    static func applyMusicEnvelope(_ p: AVMutableAudioMixInputParameters, settings: AudioSettings,
                                   seconds: Double, loud: [Bool]?) {
        let step = 0.1
        func duckAmount(_ t: Double) -> Float {
            guard let loud, !loud.isEmpty else { return 0 }
            // Ducked when sound is near (0.3 s look-ahead and release), eased in and out.
            var best: Double = 0
            for k in stride(from: -0.5, through: 0.5, by: step) {
                let i = Int(((t + k) / step).rounded())
                if i >= 0, i < loud.count, loud[i] {
                    best = max(best, 1 - abs(k) / 0.5)
                }
            }
            let s = min(1, best * 1.6)
            return Float(s * s * (3 - 2 * s))
        }
        func volume(_ t: Double) -> Float {
            var v = settings.musicVolume
            if settings.musicFadeIn > 0 { v *= Float(min(1, t / settings.musicFadeIn)) }
            if settings.musicFadeOut > 0 { v *= Float(min(1, max(0, (seconds - t) / settings.musicFadeOut))) }
            v *= 1 - (1 - duckLevel) * duckAmount(t)
            return v
        }
        var t = 0.0
        var prev = volume(0)
        p.setVolume(prev, at: .zero)
        while t < seconds {
            let next = min(seconds, t + step)
            let v = volume(next)
            p.setVolumeRamp(fromStartVolume: prev, toEndVolume: v,
                            timeRange: CMTimeRange(start: CMTime(seconds: t, preferredTimescale: 600),
                                                   end: CMTime(seconds: next, preferredTimescale: 600)))
            prev = v
            t = next
        }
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
            var data = [Float](repeating: 0, count: length / 4)
            data.withUnsafeMutableBytes { _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: $0.baseAddress!) }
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

    init(mix: AudioMix) throws {
        reader = try AVAssetReader(asset: mix.composition)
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
                    input.append(sample)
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
}
