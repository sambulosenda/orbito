import Accelerate
import AVFoundation

/// Where the beats of a piece of music fall: its tempo, every beat, and the beats that start a
/// bar (in 4/4). Times are seconds of the file.
public struct BeatGrid: Equatable, Sendable, Codable {
    public var bpm: Double
    public var beats: [Double]
    public var bars: [Double]
    /// How loud each bar is, one for each of `bars`: 9 the loudest bar of the piece, 0 silence
    /// or near it (about 2 dB a step, the low end counting for half: a breakdown that only
    /// loses its kick and bass is plainly quieter).
    public var energy: [Int]
    /// The bar lines where the music hits after something quieter: where a cut, a close-up or
    /// the payoff lands hardest.
    public var drops: [Double]
    /// The stretches where it's quiet for two bars or more (an intro, a breakdown).
    public var quiet: [ClosedRange<Double>]

    public init(bpm: Double, beats: [Double], bars: [Double], energy: [Int] = [], drops: [Double] = [],
                quiet: [ClosedRange<Double>] = []) {
        self.bpm = bpm
        self.beats = beats
        self.bars = bars
        self.energy = energy
        self.drops = drops
        self.quiet = quiet
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bpm = try c.decode(Double.self, forKey: .bpm)
        beats = try c.decode([Double].self, forKey: .beats)
        bars = try c.decode([Double].self, forKey: .bars)
        energy = try c.decodeIfPresent([Int].self, forKey: .energy) ?? []
        drops = try c.decodeIfPresent([Double].self, forKey: .drops) ?? []
        quiet = try c.decodeIfPresent([ClosedRange<Double>].self, forKey: .quiet) ?? []
    }

    /// The length of a beat, in seconds.
    public var beat: Double { 60 / bpm }

    /// The beat (or with `bars`, the bar line) nearest `t`.
    public func nearest(_ t: Double, bars: Bool = false) -> Double? {
        let list = bars ? self.bars : beats
        guard !list.isEmpty else { return nil }
        var lo = 0, hi = list.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if list[mid] < t { lo = mid } else { hi = mid }
        }
        return abs(list[lo] - t) <= abs(list[hi] - t) ? list[lo] : list[hi]
    }

    /// The grid moved by `seconds` (where the music starts later on the timeline, say).
    public func shifted(by seconds: Double) -> BeatGrid {
        BeatGrid(bpm: bpm, beats: beats.map { $0 + seconds }, bars: bars.map { $0 + seconds }, energy: energy,
                 drops: drops.map { $0 + seconds }, quiet: quiet.map { ($0.lowerBound + seconds)...($0.upperBound + seconds) })
    }
}

/// Finds the beat in music: how much the sound changes from moment to moment (spectral flux), the
/// tempo that change repeats at most strongly (60–200 BPM, favouring the usual 90–140), and the
/// beats themselves, followed through the piece by dynamic programming (Ellis, "Beat Tracking by
/// Dynamic Programming", 2007). Bars start on the beats where the low end hits hardest.
public enum BeatDetection {
    static let rate = 22_050.0
    static let frame = 1024
    static let hop = 256
    /// How strongly the flux has to repeat at the beat (against at no lag) to count as a pulse:
    /// drum loops measure 0.8–0.9, noise 0.01.
    static let minimumPulse = 0.2

    /// The beat of the music in `url`, from its first `maxSeconds`. nil when there's no steady
    /// beat to find (speech, a piece without a pulse, or too short).
    public static func analyze(_ url: URL, maxSeconds: Double = 600) async throws -> BeatGrid? {
        let samples = try await mono(url, maxSeconds: maxSeconds)
        return grid(samples: samples)
    }

    /// The beat of mono samples at `rate`.
    static func grid(samples: [Float]) -> BeatGrid? {
        let (flux, low) = onsets(samples)
        guard flux.count > Int(4 * rate) / hop, let period = tempo(flux) else { return nil }
        let frames = track(flux, period: period)
        guard frames.count >= 4 else { return nil }
        let step = Double(hop) / rate
        // When a frame's change is heard: about half a window and half a step in (measured on
        // drum loops with known hits: within ±8 ms).
        let offset = Double(frame) / 2 / rate + step / 2
        let beats = frames.map { Double($0) * step + offset }
        // Bars: of the four ways to group the beats, the one whose first beats have the most bass.
        let phase = (0..<4).max { a, b in
            strength(low, frames, from: a) < strength(low, frames, from: b)
        } ?? 0
        let bars = stride(from: phase, to: beats.count, by: 4).map { beats[$0] }
        // The tempo from all the beats (a line through them), finer than one frame's step.
        let n = Double(beats.count), mean = (n - 1) / 2, meanT = beats.reduce(0, +) / n
        let slope = beats.enumerated().reduce(0.0) { $0 + (Double($1.offset) - mean) * ($1.element - meanT) }
            / beats.indices.reduce(0.0) { $0 + pow(Double($1) - mean, 2) }
        let bpm = slope > 0 ? 60 / slope : 60 / (period * step)
        let shape = dynamics(samples, bars: bars, bar: 4 * 60 / bpm)
        return BeatGrid(bpm: bpm, beats: beats, bars: bars, energy: shape.energy, drops: shape.drops, quiet: shape.quiet)
    }

    /// At or under this a bar is quiet; a drop is a bar at `loudBar` or over that's `dropRise`
    /// or more over the bar before it.
    static let quietBar = 4, loudBar = 6, dropRise = 3

    /// The piece's shape, bar by bar (`BeatGrid.energy`, `drops`, `quiet`): each bar's loudness
    /// (the whole sound's, and the low end's under about 150 Hz, in dB, averaged) against the
    /// loudest bar's.
    static func dynamics(_ x: [Float], bars: [Double], bar length: Double) -> (energy: [Int], drops: [Double], quiet: [ClosedRange<Double>]) {
        guard !bars.isEmpty, !x.isEmpty else { return ([], [], []) }
        // The low end: a one-pole low-pass, twice.
        let k = Float(1 - exp(-2 * Double.pi * 150 / rate))
        var low = [Float](repeating: 0, count: x.count)
        var a: Float = 0, b: Float = 0
        for i in x.indices {
            a += k * (x[i] - a)
            b += k * (a - b)
            low[i] = b
        }
        func db(_ v: [Float], _ from: Int, _ to: Int) -> Double {
            guard to > from else { return -120 }
            var sum: Float = 0
            v.withUnsafeBufferPointer { vDSP_svesq($0.baseAddress! + from, 1, &sum, vDSP_Length(to - from)) }
            return 10 * log10(Double(sum) / Double(to - from) + 1e-12)
        }
        let spans: [(Int, Int)] = bars.indices.map { i in
            let end = i + 1 < bars.count ? bars[i + 1] : bars[i] + length
            return (min(x.count, max(0, Int(bars[i] * rate))), min(x.count, Int(end * rate)))
        }
        // A last bar the file ends inside (under half of it there) takes the bar before's.
        var full = spans.map { db(x, $0.0, $0.1) }, bass = spans.map { db(low, $0.0, $0.1) }
        if let last = spans.last, spans.count > 1, Double(last.1 - last.0) < 0.5 * length * rate {
            full[full.count - 1] = full[full.count - 2]
            bass[bass.count - 1] = bass[bass.count - 2]
        }
        let top = (full.max() ?? 0, bass.max() ?? 0)
        let energy: [Int] = full.indices.map { i in
            let delta = ((full[i] - top.0) + (bass[i] - top.1)) * 0.25
            return min(9, max(0, Int((9 + delta).rounded())))
        }
        let drops = energy.indices.dropFirst().filter { energy[$0] >= loudBar && energy[$0] - energy[$0 - 1] >= dropRise }.map { bars[$0] }
        var quiet: [ClosedRange<Double>] = []
        var run: Int?
        for i in 0...energy.count {
            if i < energy.count, energy[i] <= quietBar {
                run = run ?? i
            } else if let from = run {
                if i - from >= 2 { quiet.append(bars[from]...(i < bars.count ? bars[i] : bars[i - 1] + length)) }
                run = nil
            }
        }
        return (energy, drops, quiet)
    }

    private static func strength(_ env: [Float], _ frames: [Int], from phase: Int) -> Float {
        stride(from: phase, to: frames.count, by: 4).reduce(0) { sum, i in
            let f = frames[i]
            // A frame either side, as a beat can land a hop early or late.
            return sum + (max(0, f - 1)...min(env.count - 1, f + 1)).map { env[$0] }.max()!
        }
    }

    /// Spectral flux, frame by frame (each frame `hop` samples after the last): how much louder
    /// the sound got, band by band, summed; with the same for the low end alone (under about
    /// 200 Hz). The bands are spaced as the ear hears (each a fixed share of an octave, 40 Hz to
    /// 11 kHz), so a kick or a snare counts for as much as the hi-hats and plucks above it, which
    /// in even-width bins would outnumber it and pull the beat onto the off-beat.
    static func onsets(_ x: [Float]) -> (flux: [Float], low: [Float]) {
        let n = frame, bins = n / 2
        guard x.count >= n,
              let dft = try? vDSP.DiscreteFourierTransform(previous: nil, count: n, direction: .forward, transformType: .complexComplex, ofType: Float.self)
        else { return ([], []) }
        let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: n, isHalfWindow: false)
        let width = rate / Double(n)
        // Band edges in bins: 48 steps from 40 Hz to 11 kHz, each at least a bin wide.
        var edges: [Int] = []
        for k in 0...48 {
            let bin = Int((40 * pow(11_000 / 40, Double(k) / 48) / width).rounded())
            if bin > (edges.last ?? 0), bin < bins { edges.append(bin) }
        }
        let bands = zip(edges, edges.dropFirst()).map { $0..<$1 }
        let lowBands = bands.filter { Double($0.upperBound) * width <= 220 }.count
        let zeros = [Float](repeating: 0, count: n)
        var re = [Float](repeating: 0, count: n), im = [Float](repeating: 0, count: n)
        var previous = [Float](repeating: 0, count: bands.count)
        var flux: [Float] = [], low: [Float] = []
        flux.reserveCapacity(x.count / hop)
        low.reserveCapacity(x.count / hop)
        var start = 0
        while start + n <= x.count {
            let windowed = vDSP.multiply(x[start..<(start + n)], window)
            dft.transform(inputReal: windowed, inputImaginary: zeros, outputReal: &re, outputImaginary: &im)
            var f: Float = 0, l: Float = 0
            var level = [Float](repeating: 0, count: bands.count)
            for (b, band) in bands.enumerated() {
                var sum: Float = 0
                for k in band { sum += sqrtf(re[k] * re[k] + im[k] * im[k]) }
                level[b] = log1pf(100 * sum / Float(band.count))
                let rise = max(0, level[b] - previous[b])
                f += rise
                if b < lowBands { l += rise }
            }
            flux.append(f)
            low.append(l)
            previous = level
            start += hop
        }
        return (normalized(flux), normalized(low))
    }

    /// Less the local average (so steady loudness doesn't count), floored at zero, in units of
    /// its spread.
    private static func normalized(_ v: [Float]) -> [Float] {
        guard !v.isEmpty else { return v }
        let w = 16
        var prefix = [Float](repeating: 0, count: v.count + 1)
        for i in v.indices { prefix[i + 1] = prefix[i] + v[i] }
        var out = v.indices.map { i -> Float in
            let a = max(0, i - w), b = min(v.count, i + w + 1)
            return max(0, v[i] - (prefix[b] - prefix[a]) / Float(b - a))
        }
        let mean = out.reduce(0, +) / Float(out.count)
        let sd = sqrtf(out.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Float(out.count))
        if sd > 0 { out = out.map { $0 / sd } }
        return out
    }

    /// The beat's length in frames: the lag the flux repeats at most strongly, 60–200 BPM,
    /// weighed toward 120. nil when no lag stands out.
    static func tempo(_ env: [Float]) -> Double? {
        let step = Double(hop) / rate
        let lo = Int((60 / 200 / step).rounded()), hi = Int((60 / 60 / step).rounded())
        guard env.count > 2 * hi else { return nil }
        func corr(_ lag: Int) -> Float {
            var s: Float = 0
            vDSP_dotpr(env, 1, Array(env[lag...]), 1, &s, vDSP_Length(env.count - lag))
            return s / Float(env.count - lag)
        }
        var scores: [(lag: Int, raw: Double, score: Double)] = []
        for lag in lo...hi {
            let bpm = 60 / (Double(lag) * step)
            let prior = exp(-0.5 * pow(log2(bpm / 120) / 0.9, 2))
            let raw = Double(corr(lag))
            scores.append((lag, raw, raw * prior))
        }
        guard let best = scores.max(by: { $0.score < $1.score }) else { return nil }
        // How strongly the flux repeats at the beat, against how strong it is at all (its
        // repeat at no lag): a pulse repeats; noise and speech hardly do.
        let whole = Double(corr(0))
        guard whole > 0, best.raw / whole > minimumPulse else { return nil }
        // Between whole frames: the top of a parabola through the best lag and its neighbours.
        guard let i = scores.firstIndex(where: { $0.lag == best.lag }), i > 0, i < scores.count - 1 else { return Double(best.lag) }
        let (a, b, c) = (scores[i - 1].score, scores[i].score, scores[i + 1].score)
        let d = a - 2 * b + c
        return Double(best.lag) + (d < 0 ? min(0.5, max(-0.5, 0.5 * (a - c) / d)) : 0)
    }

    /// The beats, frame by frame: the path through the flux that lands on the most change while
    /// keeping close to `period` between beats.
    static func track(_ env: [Float], period: Double) -> [Int] {
        let n = env.count, p = period, tightness = 100.0
        var score = env.map(Double.init), back = [Int](repeating: -1, count: n)
        let lo = max(1, Int(p / 2)), hi = Int(p * 2)
        for t in 0..<n {
            var best = -Double.infinity, from = -1
            var tau = lo
            while tau <= hi && t - tau >= 0 {
                let s = score[t - tau] - tightness * pow(log(Double(tau) / p), 2)
                if s > best { best = s; from = t - tau }
                tau += 1
            }
            if from >= 0, best > 0 {
                score[t] += best
                back[t] = from
            }
        }
        // End on the best beat in the last period, and follow it back.
        let tail = max(0, n - Int(period.rounded()))
        guard var t = (tail..<n).max(by: { score[$0] < score[$1] }) else { return [] }
        var out: [Int] = []
        while t >= 0 {
            out.append(t)
            t = back[t]
        }
        return out.reversed()
    }

    /// The file's sound as one channel at `rate`, from its first `maxSeconds`.
    static func mono(_ url: URL, maxSeconds: Double) async throws -> [Float] {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { return [] }
        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: maxSeconds, preferredTimescale: 600))
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: rate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false,
            AVLinearPCMIsBigEndianKey: false,
        ])
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadCorruptFile) }
        var out: [Float] = []
        while let buffer = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            let length = CMBlockBufferGetDataLength(block)
            var chunk = [Float](repeating: 0, count: length / 4)
            chunk.withUnsafeMutableBytes { _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: $0.baseAddress!) }
            out += chunk
        }
        return out
    }
}
