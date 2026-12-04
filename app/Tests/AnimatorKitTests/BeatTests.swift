@testable import AnimatorKit
import AVFoundation
import XCTest

/// Finding the beat in music (Beats.swift), on drum loops made here with a known tempo.
final class BeatTests: XCTestCase {
    /// `seconds` of a 4/4 loop at `bpm` starting `start` seconds in: a kick (low thump) on each
    /// bar's first beat, a click on every beat, and a quieter hi-hat between beats, over noise.
    /// In `breakdown` (seconds) the kick is gone and the drums are a fifth as loud.
    private func loop(bpm: Double, seconds: Double = 20, start: Double = 0.3, breakdown: Range<Double>? = nil) -> (samples: [Float], beats: [Double]) {
        let rate = BeatDetection.rate
        var x = [Float](repeating: 0, count: Int(seconds * rate))
        var seed: UInt32 = 7
        func noise() -> Float { seed = seed &* 1_664_525 &+ 1_013_904_223; return Float(seed >> 8) / Float(1 << 24) - 0.5 }
        for i in x.indices { x[i] = 0.02 * noise() }
        func hit(_ t: Double, freq: Double, amp: Float, decay: Double, noisy: Bool = false) {
            let a = Int(t * rate)
            for i in 0..<Int(0.25 * rate) where a + i < x.count {
                let s = Double(i) / rate
                let tone = noisy ? noise() : Float(sin(2 * .pi * freq * s))
                x[a + i] += amp * Float(exp(-s / decay)) * tone
            }
        }
        let beat = 60 / bpm
        var beats: [Double] = []
        var t = start, n = 0
        while t < seconds - 0.3 {
            beats.append(t)
            // Each beat a drum hit (noisy, so heard across the spectrum, as real drums are); a
            // kick under the first of each bar; a quiet hi-hat between.
            let soft = breakdown?.contains(t) ?? false
            if n % 4 == 0, !soft { hit(t, freq: 55, amp: 0.9, decay: 0.12) }
            hit(t, freq: 0, amp: soft ? 0.08 : 0.4, decay: 0.05, noisy: true)
            hit(t + beat / 2, freq: 0, amp: 0.08, decay: 0.015, noisy: true)
            t += beat
            n += 1
        }
        return (x, beats)
    }

    func testTheTempoAndBeatsOfALoopAreFound() throws {
        for bpm in [90.0, 120, 128, 150] {
            let (samples, truth) = loop(bpm: bpm)
            let grid = try XCTUnwrap(BeatDetection.grid(samples: samples), "\(bpm) BPM")
            XCTAssertEqual(grid.bpm, bpm, accuracy: 1.5, "\(bpm) BPM")
            // Every beat, within 25 ms, past the first second.
            for t in truth where t > 1 && t < 19 {
                let near = try XCTUnwrap(grid.nearest(t))
                XCTAssertEqual(near, t, accuracy: 0.025, "\(bpm) BPM, beat at \(t)")
            }
        }
    }

    /// On the hits, not a little before or after them: on average within 5 ms, each within 15.
    func testBeatsAreOnTheHits() throws {
        var errors: [Double] = []
        for bpm in [90.0, 120, 128, 150] {
            let (samples, truth) = loop(bpm: bpm)
            let grid = try XCTUnwrap(BeatDetection.grid(samples: samples))
            for t in truth where t > 1 && t < 19 { errors.append(try XCTUnwrap(grid.nearest(t)) - t) }
        }
        XCTAssertEqual(errors.reduce(0, +) / Double(errors.count), 0, accuracy: 0.005)
        XCTAssertLessThan(errors.map(abs).max() ?? 1, 0.015)
    }

    /// Bars start on the kick, every fourth beat.
    func testBarsStartOnTheBeatWithTheKick() throws {
        let (samples, truth) = loop(bpm: 120)
        let grid = try XCTUnwrap(BeatDetection.grid(samples: samples))
        let kicks = stride(from: 0, to: truth.count, by: 4).map { truth[$0] }.filter { $0 > 1 && $0 < 19 }
        for k in kicks {
            XCTAssertEqual(try XCTUnwrap(grid.nearest(k, bars: true)), k, accuracy: 0.025)
        }
    }

    /// A piece's shape: each bar's loudness, the bar the music comes back in on after a
    /// breakdown (a drop), and the breakdown itself (a quiet stretch).
    func testDropsAndQuietStretchesAreFound() throws {
        // 120 BPM: a bar is 2 s. Bars at 0.3, 2.3, ...; a breakdown over the four from 8.3 s.
        let (samples, _) = loop(bpm: 120, seconds: 28, breakdown: 8.2..<16.2)
        let grid = try XCTUnwrap(BeatDetection.grid(samples: samples))
        XCTAssertEqual(grid.energy.count, grid.bars.count)
        XCTAssertEqual(grid.drops.count, 1, "\(grid.drops) of \(grid.energy)")
        XCTAssertEqual(try XCTUnwrap(grid.drops.first), 16.3, accuracy: 0.05)
        XCTAssertEqual(grid.quiet.count, 1, "\(grid.quiet) of \(grid.energy)")
        let quiet = try XCTUnwrap(grid.quiet.first)
        XCTAssertEqual(quiet.lowerBound, 8.3, accuracy: 0.05)
        XCTAssertEqual(quiet.upperBound, 16.3, accuracy: 0.05)
        for (bar, e) in zip(grid.bars, grid.energy) where bar < 7 || bar > 17 { XCTAssertGreaterThanOrEqual(e, 8, "bar at \(bar)") }
        // Moved with the grid.
        XCTAssertEqual(try XCTUnwrap(grid.shifted(by: 2).drops.first), 18.3, accuracy: 0.05)
        // A steady loop has neither.
        let steady = try XCTUnwrap(BeatDetection.grid(samples: loop(bpm: 120).samples))
        XCTAssertTrue(steady.drops.isEmpty && steady.quiet.isEmpty, "\(steady.energy)")
        // A grid saved before it had a shape still opens.
        let old = try JSONDecoder().decode(BeatGrid.self, from: Data(#"{"bpm":120,"beats":[0.5,1],"bars":[0.5]}"#.utf8))
        XCTAssertTrue(old.energy.isEmpty && old.drops.isEmpty)
    }

    /// Noise has no beat.
    func testNoiseHasNoBeat() {
        var seed: UInt32 = 3
        let samples = (0..<Int(15 * BeatDetection.rate)).map { _ -> Float in
            seed = seed &* 1_664_525 &+ 1_013_904_223
            return Float(seed >> 8) / Float(1 << 24) - 0.5
        }
        XCTAssertNil(BeatDetection.grid(samples: samples))
    }

    /// From a file, as the app reads music.
    func testAFileIsRead() async throws {
        let (samples, _) = loop(bpm: 120, seconds: 12)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("beat-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        // At 44.1 kHz in stereo, so reading it means converting; written (and closed) first.
        try {
            let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2))
            let file = try AVAudioFile(forWriting: url, settings: format.settings)
            let frames = AVAudioFrameCount(samples.count * 2)
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
            buffer.frameLength = frames
            for i in 0..<Int(frames) {
                buffer.floatChannelData![0][i] = samples[i / 2]
                buffer.floatChannelData![1][i] = samples[i / 2]
            }
            try file.write(from: buffer)
        }()
        let grid = try await XCTUnwrapAsync(try await BeatDetection.analyze(url))
        XCTAssertEqual(grid.bpm, 120, accuracy: 1.5)
    }

    /// A real piece of music, when BEAT_FILE names one (a diagnostic): prints what's found.
    func testAFileNamedInTheEnvironment() async throws {
        guard let path = ProcessInfo.processInfo.environment["BEAT_FILE"] else { throw XCTSkip("BEAT_FILE not set") }
        let start = Date()
        let grid = try await BeatDetection.analyze(URL(fileURLWithPath: path))
        if let w = ProcessInfo.processInfo.environment["BEAT_WINDOW"]?.split(separator: "-").compactMap({ Double($0) }), w.count == 2 {
            // Where the low end hits (peaks of its flux), to check the beats against.
            let x = try await BeatDetection.mono(URL(fileURLWithPath: path), maxSeconds: w[1] + 1)
            let (_, low) = BeatDetection.onsets(x)
            let step = Double(BeatDetection.hop) / BeatDetection.rate, off = Double(BeatDetection.frame) / 2 / BeatDetection.rate + step / 2
            let peaks = low.indices.dropFirst().dropLast().filter { low[$0] > 1.5 && low[$0] >= low[$0 - 1] && low[$0] > low[$0 + 1] }
                .map { Double($0) * step + off }.filter { $0 >= w[0] && $0 <= w[1] }
            print("KICKS \(peaks.map { String(format: "%.2f", $0) }.joined(separator: " "))")
        }
        if let w = ProcessInfo.processInfo.environment["BEAT_WINDOW"]?.split(separator: "-").compactMap({ Double($0) }), w.count == 2, let g = grid {
            print("WINDOW beats \(g.beats.filter { $0 >= w[0] && $0 <= w[1] }.map { String(format: "%.2f", $0) }.joined(separator: " ")) bars \(g.bars.filter { $0 >= w[0] && $0 <= w[1] }.map { String(format: "%.2f", $0) }.joined(separator: " "))")
        }
        if let g = grid {
            print("SHAPE energy \(g.energy.map(String.init).joined()) drops \(g.drops.map { String(format: "%.1f", $0) }) quiet \(g.quiet.map { String(format: "%.1f-%.1f", $0.lowerBound, $0.upperBound) })")
        }
        print("BEAT \(path.split(separator: "/").last ?? ""): \(grid.map { String(format: "%.1f BPM, %d beats, first %@, bars from %@", $0.bpm, $0.beats.count, $0.beats.prefix(6).map { String(format: "%.2f", $0) }.joined(separator: " "), $0.bars.prefix(3).map { String(format: "%.2f", $0) }.joined(separator: " ")) } ?? "no beat") in \(String(format: "%.1f", Date().timeIntervalSince(start))) s")
    }

    private func XCTUnwrapAsync<T>(_ value: T?) async throws -> T { try XCTUnwrap(value) }
}
