@testable import AnimatorKit
import AVFoundation
import XCTest

/// Gaps on the main track: a deleted clip's time left empty, the device out of the frame.
final class GapTests: XCTestCase {
    /// Three clips of a 20 s recording: 2–6, 8–12 and 15–18.
    private func edits() -> EditList {
        var e = EditList(duration: 20)
        e.segments = [EditSegment(sourceStart: 2, sourceEnd: 6), EditSegment(sourceStart: 8, sourceEnd: 12),
                      EditSegment(sourceStart: 15, sourceEnd: 18)]
        return e
    }

    func testDeletingLeavingAGapKeepsEverythingAfterInPlace() {
        var e = edits()
        let before = (e.starts, e.duration)
        let id = e.segments[1].id
        XCTAssertTrue(e.deleteLeavingGap(segment: 1))
        XCTAssertEqual(e.starts, before.0)
        XCTAssertEqual(e.duration, before.1, accuracy: 1e-9)
        XCTAssertTrue(e.segments[1].isGap)
        XCTAssertEqual(e.segments[1].id, id)
        XCTAssertEqual(e.clipCount, 2)
        // Where the clip was, the device is out of the frame (output time: in point 1, lead 0.5).
        let hidden = e.hiddenRanges(trimStart: 1, lead: 0.5)
        XCTAssertEqual(hidden.starts, [3.5])
        XCTAssertEqual(hidden.ends, [7.5])
    }

    func testAGapAtTheEndGoesAndTheLastClipStays() {
        var e = edits()
        XCTAssertTrue(e.deleteLeavingGap(segment: 2))
        XCTAssertEqual(e.segments.count, 2)
        XCTAssertFalse(e.hasGaps)
        XCTAssertTrue(e.deleteLeavingGap(segment: 0))
        XCTAssertFalse(e.deleteLeavingGap(segment: 1), "the only clip left")
    }

    func testNeighbouringGapsBecomeOneAndCloseUp() {
        var e = edits()
        e.segments.append(EditSegment(sourceStart: 19, sourceEnd: 20))
        e.deleteLeavingGap(segment: 1)
        e.deleteLeavingGap(segment: 2)
        XCTAssertEqual(e.segments.count, 3)
        XCTAssertEqual(e.segments[1].hold, 7, accuracy: 1e-9)
        XCTAssertTrue(e.closeGaps())
        XCTAssertEqual(e.duration, 5, accuracy: 1e-9)
        XCTAssertFalse(e.closeGaps())
    }

    func testDeletingAGapClosesIt() {
        var e = edits()
        e.deleteLeavingGap(segment: 1)
        XCTAssertFalse(e.deleteGap(segment: 0), "not a gap")
        XCTAssertTrue(e.deleteGap(segment: 1))
        XCTAssertEqual(e.duration, 7, accuracy: 1e-9)
    }

    /// Saved before gaps existed: decodes with no gaps. Saved with one: a build that predates
    /// gaps reads a freeze (the extra key is ignored).
    func testOlderProjectsReadAndGapsRoundTrip() throws {
        var e = edits()
        let old = try JSONEncoder().encode(e)
        XCTAssertFalse(try JSONDecoder().decode(EditList.self, from: old).hasGaps)
        e.deleteLeavingGap(segment: 1)
        let back = try JSONDecoder().decode(EditList.self, from: try JSONEncoder().encode(e))
        XCTAssertEqual(back, e)
        XCTAssertTrue(back.segments[1].isGap && back.segments[1].freeze)
    }

    /// Touches in a gap's time are dropped: no recording plays there.
    func testATapInADeletedClipIsDropped() {
        var e = edits()
        e.deleteLeavingGap(segment: 1)
        XCTAssertNil(e.editedTime(ofSource: 9))
        XCTAssertEqual(e.editedTime(ofSource: 16) ?? -1, 9, accuracy: 1e-9)
    }

    /// The Position tool: later opens a gap before and eats the one after; nothing else moves.
    func testPositioningAClipOpensAndClosesGaps() {
        var e = edits()
        e.deleteLeavingGap(segment: 1)              // 2–6 | gap 4 | 15–18
        let end = e.duration
        XCTAssertEqual(e.position(segment: 2, by: -3), -3, accuracy: 1e-9)
        XCTAssertEqual(e.starts[2], 5, accuracy: 1e-9)
        XCTAssertEqual(e.segments[1].hold, 1, accuracy: 1e-9)
        XCTAssertEqual(e.duration, end - 3, accuracy: 1e-9, "the last clip has nothing after it to hold")
        // Only as far as the gap before goes.
        XCTAssertEqual(e.position(segment: 2, by: -5), -1, accuracy: 1e-9)
        XCTAssertFalse(e.hasGaps)
        // The first clip later: a gap opens before it, and the clip after can't be covered.
        XCTAssertEqual(e.position(segment: 0, by: 2), 0, accuracy: 1e-9)
        XCTAssertEqual(e.position(segment: 0, by: 2, rippleLater: true), 2, accuracy: 1e-9)
        XCTAssertTrue(e.segments[0].isGap)
        XCTAssertEqual(e.starts[1], 2, accuracy: 1e-9)
        XCTAssertEqual(e.starts[2], 6, accuracy: 1e-9)
    }

    func testMovingEarlierLeavesAGapAfterSoLaterClipsStay() {
        var e = edits()
        e.deleteLeavingGap(segment: 0)              // gap 4 | 8–12 | 15–18
        let third = e.starts[2]
        XCTAssertEqual(e.position(segment: 1, by: -1.5), -1.5, accuracy: 1e-9)
        XCTAssertEqual(e.starts[1], 2.5, accuracy: 1e-9)
        XCTAssertTrue(e.segments[2].isGap)
        XCTAssertEqual(e.starts[3], third, accuracy: 1e-9)
    }
}

/// An export with a gap: the device leaves the frame for the gap's time, then comes back.
final class GapExportTests: XCTestCase {
    func testTheDeviceIsOutOfTheFrameInAGap() async throws {
        let folder = try scratchFolder(self)
        let clip = folder.appendingPathComponent("clip.mp4")
        try await writeVideo(width: 600, height: 1300, seconds: 3, to: clip)
        var edits = EditList(duration: 3)
        edits.segments = [EditSegment(sourceStart: 0, sourceEnd: 1), EditSegment(sourceStart: 1, sourceEnd: 2),
                          EditSegment(sourceStart: 2, sourceEnd: 3)]
        XCTAssertTrue(edits.deleteLeavingGap(segment: 1))
        var options = ExportOptions()
        options.preset = .hd1080
        options.motion = .static
        options.background = .solid(Rgb(r: 0.2, g: 0.4, b: 0.6))
        options.edits = edits
        let out = folder.appendingPathComponent("gap.mp4")
        _ = try await Exporter().export(input: clip, output: out, options: options)

        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: out))
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        /// The share of the frame that isn't the background colour.
        func covered(at seconds: Double) async throws -> Double {
            let image = try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
            let url = folder.appendingPathComponent("f\(seconds).png")
            let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
            CGImageDestinationAddImage(dest, image, nil)
            XCTAssertTrue(CGImageDestinationFinalize(dest))
            let p = try pixels(of: url)
            // Solid backgrounds still carry the shader's built-in 0.35 radial vignette (~26 L1 RGB
            // from corner to centre on (0.2, 0.4, 0.6)); 48 clears the vignette on any encoder
            // while still catching the device, bezel and shadow.
            let bg = (p.bytes[0], p.bytes[1], p.bytes[2])
            var off = 0
            for i in stride(from: 0, to: p.bytes.count, by: 4) {
                let d = abs(Int(p.bytes[i]) - Int(bg.0)) + abs(Int(p.bytes[i + 1]) - Int(bg.1)) + abs(Int(p.bytes[i + 2]) - Int(bg.2))
                if d > 48 { off += 1 }
            }
            return Double(off) / Double(p.width * p.height)
        }
        let before = try await covered(at: 0.5), inGap = try await covered(at: 1.5), after = try await covered(at: 2.5)
        print("gap export coverage before \(before) gap \(inGap) after \(after)")
        XCTAssertGreaterThan(before, 0.05, "the device is in the first clip")
        XCTAssertLessThan(inGap, 0.005, "nothing but the background in the gap")
        XCTAssertGreaterThan(after, 0.05, "the device is back after the gap")
    }

    func testCompositionWaveformKeepsSilenceAlignedAcrossEmptyRanges() async throws {
        let folder = try scratchFolder(self)
        let toneURL = folder.appendingPathComponent("tone.wav")
        do {
            let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1))
            let file = try AVAudioFile(forWriting: toneURL, settings: format.settings)
            let frameCount = AVAudioFrameCount(44_100 * 3)
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount))
            buffer.frameLength = frameCount
            let channel = try XCTUnwrap(buffer.floatChannelData?[0])
            for i in 0..<Int(frameCount) {
                channel[i] = 0.7 * Float(sin(2 * .pi * 440 * Double(i) / 44_100))
            }
            try file.write(from: buffer)
        }

        let source = AVURLAsset(url: toneURL)
        let audioTracks = try await source.loadTracks(withMediaType: .audio)
        let track = try XCTUnwrap(audioTracks.first)
        let comp = AVMutableComposition()
        let compTrack = try XCTUnwrap(comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid))
        let one = CMTime(seconds: 1, preferredTimescale: 6000)
        try compTrack.insertTimeRange(CMTimeRange(start: .zero, duration: one), of: track, at: .zero)
        compTrack.insertEmptyTimeRange(CMTimeRange(start: one, duration: one))
        try compTrack.insertTimeRange(CMTimeRange(start: CMTime(seconds: 2, preferredTimescale: 6000), duration: one),
                                      of: track, at: CMTime(seconds: 2, preferredTimescale: 6000))

        let peaks = await AudioWaveform.peaks(comp, perSecond: 40)
        XCTAssertGreaterThanOrEqual(peaks.count, 115)
        guard peaks.count >= 115 else { return }
        let maxFirst = peaks[8..<32].max() ?? 0
        let maxGap = peaks[48..<72].max() ?? 1
        let maxLast = peaks[88..<112].max() ?? 0
        XCTAssertGreaterThan(maxFirst, 0.3, "first second should carry the tone")
        XCTAssertLessThan(maxGap, 0.01, "empty range should remain silent in the waveform")
        XCTAssertGreaterThan(maxLast, 0.3, "last second should stay aligned after the gap")
    }
}
