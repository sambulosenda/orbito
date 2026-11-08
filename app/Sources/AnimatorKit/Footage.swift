import AVFoundation
import Foundation

/// One recording in a project, with its length (so timings don't need the file).
public struct FootageClip: Equatable, Hashable, Sendable, Codable {
    public var url: URL
    public var duration: Double

    public init(url: URL, duration: Double) {
        self.url = url
        self.duration = duration
    }
}

/// The project's recordings, played back to back on one device. Everything that works in
/// "recording seconds" (edits, taps, blurs, pauses) works on the joined result, so a project with
/// several clips behaves like one longer recording.
public struct Footage: Equatable, Hashable, Sendable {
    public var clips: [FootageClip]

    public init(_ clips: [FootageClip]) { self.clips = clips }

    /// A single file (a recording, or a screenshot) as footage.
    public static func single(_ url: URL, duration: Double = 0) -> Footage {
        Footage([FootageClip(url: url, duration: duration)])
    }

    public var first: URL? { clips.first?.url }
    public var duration: Double { clips.reduce(0) { $0 + $1.duration } }

    /// Where each clip starts, in recording seconds.
    public var starts: [Double] {
        var t = 0.0
        return clips.map { c in defer { t += c.duration }; return t }
    }

    /// One clip: the file itself. Several: video and sound joined back to back, in clip order.
    /// Clips must share a shape and rotation (`ClipCheck` makes sure of that before adding).
    public func asset() async throws -> AVAsset {
        guard clips.count > 1 else {
            guard let url = first else { throw ExportError.reader("no recording") }
            return AVURLAsset(url: url)
        }
        let comp = AVMutableComposition()
        guard let video = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ExportError.reader("cannot join the clips")
        }
        var audio: AVMutableCompositionTrack?
        var at = CMTime.zero
        for (i, clip) in clips.enumerated() {
            let asset = AVURLAsset(url: clip.url)
            guard let v = try await asset.loadTracks(withMediaType: .video).first else { throw ExportError.noVideoTrack }
            let duration = try await asset.load(.duration)
            if i == 0 { video.preferredTransform = try await v.load(.preferredTransform) }
            let range = CMTimeRange(start: .zero, duration: duration)
            try video.insertTimeRange(range, of: v, at: at)
            if let a = try await asset.loadTracks(withMediaType: .audio).first {
                if audio == nil {
                    audio = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
                    // Silence for the clips before the first one with sound.
                    if at > .zero { audio?.insertEmptyTimeRange(CMTimeRange(start: .zero, duration: at)) }
                }
                try audio?.insertTimeRange(range, of: a, at: at)
            } else {
                audio?.insertEmptyTimeRange(CMTimeRange(start: at, duration: duration))
            }
            at = at + duration
        }
        return comp
    }
}

/// Whether a file can join the footage: same kind of video, same shape and rotation.
public enum ClipCheck {
    public struct Info: Sendable {
        public let duration: Double
        public let displayAspect: Float
        public let quarterTurns: UInt32
        public let deviceName: String
    }

    public enum Problem: Error, CustomStringConvertible {
        case notAVideo
        case differentShape(String, String)

        public var description: String {
            switch self {
            case .notAVideo:
                return "Only screen recordings can be added as clips for now. Screenshots are coming."
            case .differentShape(let have, let new):
                return "This recording is a different shape (\(new)) from the first clip (\(have)). Clips in one video need the same device and orientation for now."
            }
        }
    }

    public static func info(_ url: URL) async throws -> Info {
        if MediaInput.isImage(url) { throw Problem.notAVideo }
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw Problem.notAVideo }
        let v = try await VideoInfo.load(track)
        let a = max(Double(v.displayAspect), 1 / Double(v.displayAspect))
        let device = a < 1.7 ? "tablet" : "phone"
        let orientation = v.displayAspect < 1 ? "portrait" : "landscape"
        return Info(duration: v.duration, displayAspect: v.displayAspect, quarterTurns: v.quarterTurns,
                    deviceName: "\(device), \(orientation)")
    }

    /// Throws `Problem.differentShape` unless `new` matches `existing` closely enough to share a device.
    public static func check(_ new: Info, against existing: Info) throws {
        let same = abs(new.displayAspect - existing.displayAspect) / existing.displayAspect < 0.02
            && new.quarterTurns == existing.quarterTurns
        if !same { throw Problem.differentShape(existing.deviceName, new.deviceName) }
    }
}
