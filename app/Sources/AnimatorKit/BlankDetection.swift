import AVFoundation
import Foundation

/// Finds the stretches of a recording where the screen shows nothing: one flat colour all over
/// (but for a status bar), as an app shows for a moment while it loads the next screen. A
/// second of that in a video is a second of nothing; the first pass cuts it.
public enum BlankDetection {
    /// The stretches at least `least` seconds long (a few frames: even a flash of empty screen
    /// reads as a glitch), in recording seconds. Frames are read small
    /// and grey, as for pauses.
    public static func find(_ footage: Footage, least: Double = 0.08) async throws -> [Pause] {
        let asset = try await footage.asset()
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw ExportError.noVideoTrack }
        let info = try await VideoInfo.load(track)
        let natural = try await track.load(.naturalSize)
        let scale = min(1, 96 / max(natural.width, natural.height) * 2)
        let sw = max(8, Int((natural.width * scale / 2).rounded()) * 2)
        let sh = max(8, Int((natural.height * scale / 2).rounded()) * 2)
        let work = Task.detached(priority: .userInitiated) { () -> [Pause] in
            let reader = try AVAssetReader(asset: asset)
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: sw,
                kCVPixelBufferHeightKey as String: sh,
            ])
            output.alwaysCopiesSampleData = false
            reader.add(output)
            guard reader.startReading() else { throw ExportError.reader(reader.error?.localizedDescription ?? "start failed") }
            var seen: [(t: Double, blank: Bool)] = []
            var lastT = -1.0
            var levels = [UInt8](repeating: 0, count: sw * sh)
            while let sample = output.copyNextSampleBuffer() {
                if Task.isCancelled { reader.cancelReading(); throw CancellationError() }
                let t = CMSampleBufferGetPresentationTimeStamp(sample).seconds
                guard t - lastT >= 1.0 / 30 - 1e-4, let pb = CMSampleBufferGetImageBuffer(sample) else { continue }
                lastT = t
                CVPixelBufferLockBaseAddress(pb, .readOnly)
                var n = 0
                if let base = CVPixelBufferGetBaseAddress(pb) {
                    let stride = CVPixelBufferGetBytesPerRow(pb)
                    let w = min(CVPixelBufferGetWidth(pb), sw), h = min(CVPixelBufferGetHeight(pb), sh)
                    for y in 0..<h {
                        let row = base.advanced(by: y * stride).assumingMemoryBound(to: UInt8.self)
                        for x in 0..<w {
                            let p = row + x * 4
                            levels[n] = UInt8((Int(p[2]) * 77 + Int(p[1]) * 150 + Int(p[0]) * 29) >> 8)
                            n += 1
                        }
                    }
                }
                CVPixelBufferUnlockBaseAddress(pb, .readOnly)
                seen.append((t, n > 0 && isBlank(levels[0..<n])))
            }
            return stretches(seen, end: info.duration, least: least)
        }
        return try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
    }

    /// Whether a picture's brightnesses are one flat colour: all but 3% of it (a status bar's
    /// clock and symbols) within a tenth of its commonest brightness.
    static func isBlank(_ levels: ArraySlice<UInt8>) -> Bool { !levels.isEmpty && odd(levels) < 0.03 }

    /// How much of a picture isn't its commonest brightness (within a tenth of it).
    static func odd(_ levels: ArraySlice<UInt8>) -> Double {
        guard !levels.isEmpty else { return 1 }
        var counts = [Int](repeating: 0, count: 32)
        for v in levels { counts[Int(v) >> 3] += 1 }
        let common = counts.indices.max { counts[$0] < counts[$1] } ?? 0
        let middle = common * 8 + 4
        return Double(levels.filter { abs(Int($0) - middle) > 24 }.count) / Double(levels.count)
    }

    /// The stretches where the frames seen are blank: from the first blank one to the next
    /// that isn't (a recording that holds a frame until the screen changes shows it till then).
    static func stretches(_ seen: [(t: Double, blank: Bool)], end: Double, least: Double) -> [Pause] {
        var out: [Pause] = []
        var from: Double?
        for frame in seen {
            if frame.blank { from = from ?? frame.t } else if let f = from {
                if frame.t - f >= least { out.append(Pause(start: f, end: frame.t)) }
                from = nil
            }
        }
        if let f = from, end - f >= least { out.append(Pause(start: f, end: end)) }
        return out
    }
}
