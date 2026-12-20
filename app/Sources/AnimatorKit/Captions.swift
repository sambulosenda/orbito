import AVFoundation
import AnimatorBindings
import AppKit
import CoreGraphics
import Foundation
import Speech

// MARK: - Models

/// One spoken word with its timing on the edited timeline.
public struct CaptionWord: Equatable, Sendable, Codable {
    public var text: String
    public var start: Double
    public var end: Double

    public init(text: String, start: Double, end: Double) {
        self.text = text
        self.start = start
        self.end = max(start + 0.04, end)
    }
}

/// One caption line (a short group of words shown together).
public struct CaptionCue: Identifiable, Equatable, Sendable, Codable {
    public var id = UUID()
    /// Edited-timeline seconds.
    public var start: Double
    public var end: Double
    public var text: String
    /// Optional per-word timings for active-word highlighting.
    public var words: [CaptionWord] = []

    public init(id: UUID = UUID(), start: Double, end: Double, text: String, words: [CaptionWord] = []) {
        self.id = id
        self.start = max(0, start)
        self.end = max(self.start + 0.1, end)
        self.text = text
        self.words = words
    }

    public var duration: Double { max(0.1, end - start) }

    /// Moves the cue to `newStart`...`newEnd`, its word timings shifted and stretched with it
    /// (so the highlight still follows the words).
    public mutating func retime(start newStart: Double, end newEnd: Double) {
        let oldStart = start
        let k = (newEnd - newStart) / max(0.1, end - start)
        words = words.map { w in
            CaptionWord(text: w.text, start: newStart + (w.start - oldStart) * k, end: newStart + (w.end - oldStart) * k)
        }
        start = newStart
        end = newEnd
    }

    /// New words for the cue, their timings spread evenly across it (a hand edit has no word times).
    public mutating func setText(_ newText: String) {
        text = newText
        let tokens = newText.split { $0.isWhitespace }.map(String.init)
        let span = max(0.1, end - start)
        words = tokens.enumerated().map { i, w in
            CaptionWord(text: w,
                        start: start + span * Double(i) / Double(max(1, tokens.count)),
                        end: start + span * Double(i + 1) / Double(max(1, tokens.count)))
        }
    }

    /// Its words with times: the recognised ones, else its text spread evenly over it.
    public var timedWords: [CaptionWord] {
        guard words.isEmpty else { return words }
        var spread = self
        spread.setText(text)
        return spread.words
    }
}

public enum CaptionPreset: String, CaseIterable, Identifiable, Sendable, Codable {
    // The originals (their names and looks are kept: projects store them).
    case boldPop
    case cleanPill
    case editorial
    case outline
    case minimal
    // Added with text presets.
    case karaoke
    case socialLines
    case highlighter
    case smokeGlass
    case gradientPill
    case subtitle
    case neon
    case mono
    case punchYellow

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .boldPop: return "Bold Pop"
        case .cleanPill: return "Clean Pill"
        case .editorial: return "Editorial"
        case .outline: return "Outline"
        case .minimal: return "Minimal"
        case .karaoke: return "Karaoke"
        case .socialLines: return "Social"
        case .highlighter: return "Highlighter"
        case .smokeGlass: return "Smoke Glass"
        case .gradientPill: return "Gradient Pill"
        case .subtitle: return "Film Subtitle"
        case .neon: return "Neon"
        case .mono: return "Mono"
        case .punchYellow: return "Punch"
        }
    }

    /// One line on what it's for.
    public var summary: String {
        switch self {
        case .boldPop: return "Rounded white words; the spoken one turns yellow"
        case .cleanPill: return "On a dark pill; the spoken word turns blue"
        case .editorial: return "Quiet serif words, no box"
        case .outline: return "Outlined capitals; the spoken word turns green"
        case .minimal: return "Small words on a dark box"
        case .karaoke: return "A bright box jumps to each spoken word"
        case .socialLines: return "A white box hugging each line"
        case .highlighter: return "Dark words on a yellow marker"
        case .smokeGlass: return "See-through dark pill with a fine edge"
        case .gradientPill: return "White words on a colour pill"
        case .subtitle: return "Plain film subtitles"
        case .neon: return "Glowing mint outline; the spoken word lights up"
        case .mono: return "Typed-out capitals in a dark tag"
        case .punchYellow: return "Big yellow capitals, a dark edge"
        }
    }

    public func apply(to s: inout CaptionStyle) {
        // Everything a preset doesn't name goes back to the plain default, so a preset looks the
        // same whatever was set before.
        let keep = (s.position, s.maxWordsPerCue)
        s = CaptionStyle(bare: ())
        (s.position, s.maxWordsPerCue) = keep
        s.preset = self
        func hex(_ h: String) -> Rgb { Rgb(hex: h) ?? Rgb(r: 1, g: 1, b: 1) }
        switch self {
        case .boldPop:
            s.font = "SF Pro Rounded"
            s.weight = .heavy
            s.size = 0.052
            s.highlightColor = Rgb(r: 1.0, g: 0.84, b: 0.18)
            s.background = .none
            s.stroke = true
            s.anim = .pop
        case .cleanPill:
            s.weight = .semibold
            s.size = 0.042
            s.highlightColor = Rgb(r: 0.45, g: 0.78, b: 1.0)
            s.background = .pill
            s.backgroundColor = Rgb(r: 0.06, g: 0.06, b: 0.08)
            s.shadow = false
            s.anim = .fade
        case .editorial:
            s.font = "New York"
            s.weight = .semibold
            s.size = 0.044
            s.textColor = Rgb(r: 0.98, g: 0.97, b: 0.94)
            s.highlightColor = Rgb(r: 1.0, g: 0.82, b: 0.42)
            s.highlightWords = false
            s.background = .none
            s.anim = .rise
        case .outline:
            s.weight = .heavy
            s.size = 0.056
            s.highlightColor = Rgb(r: 0.35, g: 0.95, b: 0.55)
            s.background = .none
            s.stroke = true
            s.anim = .pop
            s.uppercase = true
        case .minimal:
            s.weight = .medium
            s.size = 0.034
            s.textColor = Rgb(r: 0.95, g: 0.95, b: 0.97)
            s.highlightColor = Rgb(r: 1, g: 1, b: 1)
            s.highlightWords = false
            s.background = .box
            s.backgroundColor = Rgb(r: 0.04, g: 0.04, b: 0.05)
            s.shadow = false
            s.anim = .fade
        case .karaoke:
            s.font = "SF Pro Rounded"
            s.weight = .heavy
            s.size = 0.05
            s.highlightColor = hex("#FFFFFF")
            s.highlightBox = true
            s.highlightBoxColor = hex("#7C5CFF")
            s.background = .none
            s.shadow = true
            s.anim = .pop
        case .socialLines:
            s.weight = .semibold
            s.size = 0.044
            s.textColor = hex("#111114")
            s.highlightColor = hex("#E0245E")
            s.background = .lines
            s.backgroundColor = hex("#FFFFFF")
            s.backgroundOpacity = 1
            s.backgroundCorner = 0.3
            s.shadow = false
            s.anim = .pop
        case .highlighter:
            s.weight = .heavy
            s.size = 0.048
            s.textColor = hex("#111114")
            s.highlightColor = hex("#6B4BFF")
            s.background = .lines
            s.backgroundColor = hex("#FFE24D")
            s.backgroundOpacity = 1
            s.backgroundCorner = 0.12
            s.shadow = false
            s.anim = .fade
        case .smokeGlass:
            s.weight = .semibold
            s.size = 0.042
            s.highlightColor = hex("#9FD8FF")
            s.background = .pill
            s.backgroundColor = hex("#0E0E12")
            s.backgroundOpacity = 0.55
            s.backgroundBorder = 0.025
            s.backgroundBorderColor = hex("#5A5A66")
            s.shadow = false
            s.anim = .fade
        case .gradientPill:
            s.weight = .bold
            s.size = 0.042
            s.highlightColor = hex("#FFE24D")
            s.background = .pill
            s.backgroundColor = hex("#6C5CFF")
            s.backgroundGradient = true
            s.backgroundColor2 = hex("#FF5CA8")
            s.backgroundOpacity = 1
            s.shadow = false
            s.anim = .pop
        case .subtitle:
            s.weight = .medium
            s.size = 0.04
            s.highlightWords = false
            s.background = .none
            s.shadow = true
            s.anim = .fade
        case .neon:
            s.font = "SF Pro Rounded"
            s.weight = .heavy
            s.size = 0.05
            s.textColor = hex("#C9FFF4")
            s.highlightColor = hex("#FFFFFF")
            s.stroke = true
            s.strokeColor = hex("#00B89C")
            s.glow = true
            s.glowColor = hex("#00FFD0")
            s.background = .none
            s.shadow = false
            s.anim = .fade
        case .mono:
            s.font = "SF Mono"
            s.weight = .semibold
            s.size = 0.034
            s.uppercase = true
            s.textColor = hex("#E8E8EE")
            s.highlightColor = hex("#5CFF9D")
            s.background = .box
            s.backgroundColor = hex("#0B0B0E")
            s.backgroundOpacity = 1
            s.backgroundCorner = 0.2
            s.backgroundBorder = 0.04
            s.backgroundBorderColor = hex("#34343C")
            s.shadow = false
            s.anim = .fade
        case .punchYellow:
            s.weight = .heavy
            s.size = 0.06
            s.uppercase = true
            s.textColor = hex("#FFE24D")
            s.highlightColor = hex("#FFFFFF")
            s.stroke = true
            s.background = .none
            s.anim = .pop
        }
    }
}

/// A caption look you saved: a style's look under your name, kept for every project.
public struct SavedCaptionLook: Identifiable, Equatable, Sendable, Codable {
    public var id: String
    public var name: String
    public var style: CaptionStyle

    public init(id: String, name: String, style: CaptionStyle) {
        self.id = id
        self.name = name
        self.style = style.look
    }
}

public enum CaptionPosition: String, CaseIterable, Identifiable, Sendable, Codable {
    case bottom
    case lowerThird
    case middle
    case top

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .bottom: return "Bottom"
        case .lowerThird: return "Lower Third"
        case .middle: return "Middle"
        case .top: return "Top"
        }
    }

    public var y: Float {
        switch self {
        case .bottom: return 0.87
        case .lowerThird: return 0.76
        case .middle: return 0.50
        case .top: return 0.14
        }
    }
}

public struct CaptionStyle: Equatable, @unchecked Sendable, Codable {
    public var preset: CaptionPreset = .cleanPill
    public var font: String = "SF Pro"
    public var weight: TitleWeight = .semibold
    public var size: Float = 0.042
    public var position: CaptionPosition = .lowerThird
    public var textColor = Rgb(r: 1, g: 1, b: 1)
    public var highlightColor = Rgb(r: 1.0, g: 0.84, b: 0.18)
    public var highlightWords = true
    public var background: TitleBackground = .pill
    public var backgroundColor = Rgb(r: 0.06, g: 0.06, b: 0.08)
    public var stroke = false
    public var shadow = true
    public var anim: TextAnim = .fade
    public var uppercase = false
    public var maxWordsPerCue: Int = 5
    /// The background's opacity (0.78 is how it always was).
    public var backgroundOpacity: Float = 0.78
    /// A box's (or each line's) corner radius as a fraction of the font size; a pill is round.
    public var backgroundCorner: Float = 0.25
    /// A border just inside the background, as a fraction of the font size (0: none).
    public var backgroundBorder: Float = 0
    public var backgroundBorderColor = Rgb(r: 1, g: 1, b: 1)
    /// Fills the background left to right from `backgroundColor` to `backgroundColor2`.
    public var backgroundGradient = false
    public var backgroundColor2 = Rgb(r: 0.42, g: 0.3, b: 0.95)
    public var strokeColor = Rgb(r: 0, g: 0, b: 0)
    /// The spoken word sits on a box of its own (karaoke), as well as taking `highlightColor`.
    public var highlightBox = false
    public var highlightBoxColor = Rgb(r: 0.49, g: 0.36, b: 1)
    /// A soft glow round the letters, in `glowColor`.
    public var glow = false
    public var glowColor = Rgb(r: 0, g: 1, b: 0.82)

    public init() {
        CaptionPreset.cleanPill.apply(to: &self)
    }

    /// Every setting at its plain default, no preset applied.
    init(bare: Void) {}

    /// None of the newer options: drawn exactly as captions were before them.
    public var plainLook: Bool {
        background != .lines && abs(backgroundOpacity - 0.78) < 0.0001 && backgroundBorder == 0 && !backgroundGradient
            && !highlightBox && !glow && strokeColor == Rgb(r: 0, g: 0, b: 0) && abs(backgroundCorner - 0.25) < 0.0001
    }

    private enum CodingKeys: String, CodingKey {
        case preset, font, weight, size, position, textColor, highlightColor, highlightWords, background, backgroundColor,
             stroke, shadow, anim, uppercase, maxWordsPerCue, backgroundOpacity, backgroundCorner, backgroundBorder,
             backgroundBorderColor, backgroundGradient, backgroundColor2, strokeColor, highlightBox, highlightBoxColor,
             glow, glowColor
    }

    /// Reads styles saved before a setting existed with its default.
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        let b = CaptionStyle(bare: ())
        func get<T: Decodable>(_ k: CodingKeys, _ fallback: T) throws -> T { try c.decodeIfPresent(T.self, forKey: k) ?? fallback }
        // A preset this build doesn't know (from a newer one) reads as Clean Pill; the look itself is kept.
        preset = ((try? c.decodeIfPresent(CaptionPreset.self, forKey: .preset)) ?? nil) ?? .cleanPill
        font = try get(.font, b.font)
        weight = try get(.weight, b.weight)
        size = try get(.size, b.size)
        position = try get(.position, b.position)
        textColor = try get(.textColor, b.textColor)
        highlightColor = try get(.highlightColor, b.highlightColor)
        highlightWords = try get(.highlightWords, b.highlightWords)
        background = try get(.background, b.background)
        backgroundColor = try get(.backgroundColor, b.backgroundColor)
        stroke = try get(.stroke, b.stroke)
        shadow = try get(.shadow, b.shadow)
        anim = try get(.anim, b.anim)
        uppercase = try get(.uppercase, b.uppercase)
        maxWordsPerCue = try get(.maxWordsPerCue, b.maxWordsPerCue)
        backgroundOpacity = try get(.backgroundOpacity, b.backgroundOpacity)
        backgroundCorner = try get(.backgroundCorner, b.backgroundCorner)
        backgroundBorder = try get(.backgroundBorder, b.backgroundBorder)
        backgroundBorderColor = try get(.backgroundBorderColor, b.backgroundBorderColor)
        backgroundGradient = try get(.backgroundGradient, b.backgroundGradient)
        backgroundColor2 = try get(.backgroundColor2, b.backgroundColor2)
        strokeColor = try get(.strokeColor, b.strokeColor)
        highlightBox = try get(.highlightBox, b.highlightBox)
        highlightBoxColor = try get(.highlightBoxColor, b.highlightBoxColor)
        glow = try get(.glow, b.glow)
        glowColor = try get(.glowColor, b.glowColor)
        clampNumbers()
    }

    /// Keeps the numbers that size the picture sane (a project file can hold anything).
    public mutating func clampNumbers() {
        func bound(_ v: Float, _ r: ClosedRange<Float>, _ f: Float) -> Float { v.isFinite ? min(r.upperBound, max(r.lowerBound, v)) : f }
        size = bound(size, 0.01...0.2, 0.042)
        backgroundOpacity = bound(backgroundOpacity, 0...1, 0.78)
        backgroundCorner = bound(backgroundCorner, 0...1, 0.25)
        backgroundBorder = bound(backgroundBorder, 0...0.2, 0)
        maxWordsPerCue = min(12, max(1, maxWordsPerCue))
    }

    /// The look without where it sits or how words are grouped: what a caption preset holds.
    public var look: CaptionStyle {
        var s = self
        s.position = CaptionStyle(bare: ()).position
        s.maxWordsPerCue = CaptionStyle(bare: ()).maxWordsPerCue
        s.preset = .cleanPill
        return s
    }

    /// Gives this style `other`'s look, keeping where captions sit and how words are grouped.
    public mutating func takeLook(_ other: CaptionStyle) {
        let keep = (position, maxWordsPerCue)
        self = other
        (position, maxWordsPerCue) = keep
    }
}

public struct CaptionTrack: Equatable, Sendable, Codable {
    public var enabled: Bool = true
    public var cues: [CaptionCue] = []
    public var style = CaptionStyle()

    public init(enabled: Bool = true, cues: [CaptionCue] = [], style: CaptionStyle = CaptionStyle()) {
        self.enabled = enabled
        self.cues = cues
        self.style = style
    }

    public var isEmpty: Bool { cues.isEmpty }
}

// MARK: - SRT / WebVTT Parser & Formatter

public enum CaptionSRT {
    /// Parses `.srt` or `.vtt` caption text into `CaptionCue`s.
    public static func parse(_ raw: String) -> [CaptionCue] {
        let text = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let blocks = text.components(separatedBy: "\n\n")
        var cues: [CaptionCue] = []
        for block in blocks {
            let lines = block.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            guard let arrowIdx = lines.firstIndex(where: { $0.contains("-->") }) else { continue }
            let parts = lines[arrowIdx].components(separatedBy: "-->")
            guard parts.count >= 2,
                  let start = parseTimestamp(parts[0]),
                  let end = parseTimestamp(parts[1]) else { continue }
            let body = lines[(arrowIdx + 1)...].joined(separator: "\n")
                .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !body.isEmpty else { continue }
            // Distribute approximate word timestamps evenly so active-word highlight works on imported SRTs too.
            let tokens = body.split { $0.isWhitespace }.map(String.init)
            let span = max(0.1, end - start)
            let words: [CaptionWord] = tokens.enumerated().map { idx, w in
                let ws = start + span * Double(idx) / Double(max(1, tokens.count))
                let we = start + span * Double(idx + 1) / Double(max(1, tokens.count))
                return CaptionWord(text: w, start: ws, end: we)
            }
            cues.append(CaptionCue(start: start, end: max(start + 0.1, end), text: body, words: words))
        }
        return cues.sorted { $0.start < $1.start }
    }

    /// Formats cues as a standard UTF-8 `.srt` subtitle file.
    public static func format(_ cues: [CaptionCue]) -> String {
        let sorted = cues.sorted { $0.start < $1.start }
        return sorted.enumerated().map { i, cue in
            "\(i + 1)\n\(formatTimestamp(cue.start)) --> \(formatTimestamp(cue.end))\n\(cue.text)"
        }.joined(separator: "\n\n") + (sorted.isEmpty ? "" : "\n")
    }

    /// The same words split into lines again, `maxWords` at most to a line (and breaking at
    /// pauses, as transcribing does). Longer lines may run to two rows. A gap between two lines
    /// stays a break: typed lines have no pauses in their words to break at.
    public static func regroup(_ cues: [CaptionCue], maxWords: Int, lineGap: Double = 0.15) -> [CaptionCue] {
        var runs: [[CaptionCue]] = []
        for cue in cues.sorted(by: { $0.start < $1.start }) {
            if let last = runs.last?.last, cue.start - last.end < lineGap { runs[runs.count - 1].append(cue) } else { runs.append([cue]) }
        }
        return runs.flatMap { run in
            groupWords(run.flatMap(\.timedWords), maxWords: maxWords, maxChars: max(34, min(12, maxWords) * 7))
        }
    }

    /// Groups word-level timestamps into readable, tightly paced caption cues.
    public static func groupWords(_ words: [CaptionWord], maxWords: Int = 5, maxGap: Double = 0.65, maxChars: Int = 34) -> [CaptionCue] {
        guard !words.isEmpty else { return [] }
        let limit = max(1, min(12, maxWords))
        var cues: [CaptionCue] = []
        var bucket: [CaptionWord] = []
        var charCount = 0

        func flush() {
            guard let first = bucket.first, let last = bucket.last else { return }
            let line = bucket.map(\.text).joined(separator: " ")
            cues.append(CaptionCue(start: first.start, end: max(first.start + 0.2, last.end), text: line, words: bucket))
            bucket = []
            charCount = 0
        }

        for word in words {
            let trimmed = word.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let clean = CaptionWord(text: trimmed, start: word.start, end: word.end)
            if let prev = bucket.last {
                let gap = clean.start - prev.end
                let endsSentence = prev.text.last.map { ".!?".contains($0) } ?? false
                if bucket.count >= limit || gap > maxGap || endsSentence || (charCount + trimmed.count + 1 > maxChars && !bucket.isEmpty) {
                    flush()
                }
            }
            bucket.append(clean)
            charCount += trimmed.count + (bucket.count > 1 ? 1 : 0)
        }
        flush()
        return cues
    }

    private static func parseTimestamp(_ raw: String) -> Double? {
        // Handles "00:01:02,340", "00:01:02.340", "01:02.340" (with optional VTT cue settings after space).
        let token = raw.trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init) ?? ""
        let normalized = token.replacingOccurrences(of: ",", with: ".")
        let parts = normalized.split(separator: ":").compactMap { Double($0) }
        switch parts.count {
        case 3: return parts[0] * 3600 + parts[1] * 60 + parts[2]
        case 2: return parts[0] * 60 + parts[1]
        default: return nil
        }
    }

    private static func formatTimestamp(_ seconds: Double) -> String {
        let ms = Int((max(0, seconds) * 1000).rounded())
        let h = ms / 3_600_000
        let m = (ms % 3_600_000) / 60_000
        let s = (ms % 60_000) / 1000
        let rem = ms % 1000
        return String(format: "%02d:%02d:%02d,%03d", h, m, s, rem)
    }
}

// MARK: - On-Device Speech Transcription

public enum CaptionError: Error, CustomStringConvertible {
    case permissionDenied
    case recognizerUnavailable(String)
    case noAudioTrack
    case transcriptionFailed(String)

    public var description: String {
        switch self {
        case .permissionDenied:
            return "Speech recognition permission was denied. Enable it in System Settings › Privacy & Security › Speech Recognition."
        case .recognizerUnavailable(let locale):
            return "On-device speech recognition isn't available for \(locale) on this Mac. Download dictation/speech languages in System Settings › Keyboard › Dictation."
        case .noAudioTrack:
            return "This file has no audio track to transcribe. Add a voice-over or record with audio first."
        case .transcriptionFailed(let msg):
            return "Couldn't transcribe the audio: \(msg)"
        }
    }
}

/// On-device speech-to-caption transcriber using Apple's local Speech recognizer
/// (`requiresOnDeviceRecognition = true`). Nothing is uploaded off this Mac.
public enum CaptionTranscriber {
    public static func requestPermission() async -> Bool {
        let current = SFSpeechRecognizer.authorizationStatus()
        if current == .authorized { return true }
        if current == .denied || current == .restricted { return false }
        return await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { status in
                cont.resume(returning: status == .authorized)
            }
        }
    }

    /// Transcribes speech in `url` (video or audio) completely on-device into word-timed caption cues.
    public static func transcribe(
        url: URL,
        locale: Locale = .current,
        maxWordsPerCue: Int = 5,
        timeOffset: Double = 0,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> [CaptionCue] {
        let asset = AVURLAsset(url: url)
        return try await transcribe(asset: asset, locale: locale, maxWordsPerCue: maxWordsPerCue, timeOffset: timeOffset, progress: progress)
    }

    /// Transcribes speech in an `AVAsset` (including an edited composition or voice-over audio file).
    public static func transcribe(
        asset: AVAsset,
        locale: Locale = .current,
        maxWordsPerCue: Int = 5,
        timeOffset: Double = 0,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> [CaptionCue] {
        let tracks = (try? await asset.loadTracks(withMediaType: .audio)) ?? []
        guard !tracks.isEmpty else { throw CaptionError.noAudioTrack }
        guard await requestPermission() else { throw CaptionError.permissionDenied }

        let recognizer = SFSpeechRecognizer(locale: locale) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        guard let recognizer, recognizer.isAvailable else {
            throw CaptionError.recognizerUnavailable(locale.identifier)
        }
        guard recognizer.supportsOnDeviceRecognition else {
            throw CaptionError.recognizerUnavailable(locale.identifier)
        }

        progress?(0.1)
        let audioURL = try await exportAudioM4A(from: asset)
        defer { try? FileManager.default.removeItem(at: audioURL) }
        progress?(0.3)

        let words = try await recognizeOnDevice(recognizer: recognizer, audioURL: audioURL, timeOffset: timeOffset, progress: progress)
        progress?(1.0)
        return CaptionSRT.groupWords(words, maxWords: maxWordsPerCue)
    }

    private static func exportAudioM4A(from asset: AVAsset) async throws -> URL {
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("orbito-captions-\(UUID().uuidString).m4a")
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw CaptionError.transcriptionFailed("cannot prepare audio for transcription")
        }
        session.outputURL = tmp
        session.outputFileType = .m4a
        await session.export()
        if session.status != .completed {
            throw CaptionError.transcriptionFailed(session.error?.localizedDescription ?? "audio extraction failed")
        }
        return tmp
    }

    private static func recognizeOnDevice(
        recognizer: SFSpeechRecognizer,
        audioURL: URL,
        timeOffset: Double,
        progress: (@Sendable (Double) -> Void)?
    ) async throws -> [CaptionWord] {
        let request = SFSpeechURLRecognitionRequest(url: audioURL)
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false
        if #available(macOS 13.0, *) {
            request.addsPunctuation = true
        }
        return try await withCheckedThrowingContinuation { cont in
            var resumed = false
            var task: SFSpeechRecognitionTask?
            task = recognizer.recognitionTask(with: request) { result, error in
                guard !resumed else { return }
                if let error {
                    resumed = true
                    task?.cancel()
                    cont.resume(throwing: CaptionError.transcriptionFailed(error.localizedDescription))
                    return
                }
                guard let result else { return }
                progress?(0.7)
                if result.isFinal {
                    resumed = true
                    let words = result.bestTranscription.segments.map { seg in
                        CaptionWord(
                            text: seg.substring,
                            start: max(0, seg.timestamp + timeOffset),
                            end: max(0, seg.timestamp + max(0.06, seg.duration) + timeOffset)
                        )
                    }
                    cont.resume(returning: words)
                }
            }
        }
    }
}

// MARK: - GPU Overlay Renderer (with active word highlight!)

public enum CaptionRenderer {
    /// Renders enabled caption cues into GPU `OverlayLayer`s ready for `FrameRenderer.setOverlays`.
    public static func layers(track: CaptionTrack, frame: CGSize, trimStart: Double, palette: (Rgb, Rgb)?) -> [OverlayLayer] {
        guard track.enabled, !track.cues.isEmpty else { return [] }
        let style = track.style
        let shortSide = min(frame.width, frame.height)
        let maxWidth = frame.width * 0.86
        let y = style.position.y
        var out: [OverlayLayer] = []

        for cue in track.cues {
            let trimmedText = cue.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedText.isEmpty else { continue }
            let cueStart = cue.start - trimStart
            let cueEnd = cue.end - trimStart
            guard cueEnd > 0 else { continue }

            let displayText = style.uppercase ? trimmedText.uppercased() : trimmedText

            if style.highlightWords, !cue.words.isEmpty {
                // Render one crisp overlay per active word slice inside the cue so the spoken word
                // pops in the highlight color at its exact timestamp.
                let words = cue.words
                for (idx, word) in words.enumerated() {
                    let sliceStart = idx == 0 ? cueStart : max(cueStart, word.start - trimStart)
                    let nextStart = idx + 1 < words.count ? (words[idx + 1].start - trimStart) : cueEnd
                    let sliceEnd = min(cueEnd, max(sliceStart + 0.04, nextStart))
                    guard sliceEnd > 0, sliceEnd > sliceStart + 0.005 else { continue }
                    let animIn: TextAnim = idx == 0 ? style.anim.wholeEquivalent : .none
                    let animOut: TextAnim = idx == words.count - 1 ? .fade : .none
                    let durIn: Double = idx == 0 ? 0.16 : 0
                    let durOut: Double = idx == words.count - 1 ? 0.12 : 0
                    if let pic = renderPicture(
                        words: words.map { style.uppercase ? $0.text.uppercased() : $0.text },
                        highlightIndex: idx,
                        style: style,
                        shortSide: shortSide,
                        maxWidth: maxWidth
                    ) {
                        out.append(OverlayLayer(
                            rgba: pic.data,
                            width: UInt32(pic.width),
                            height: UInt32(pic.height),
                            x: 0.5,
                            y: y,
                            size: Float(CGFloat(pic.height) / frame.height),
                            start: max(0, sliceStart),
                            end: sliceEnd,
                            animIn: animIn,
                            animOut: animOut,
                            durIn: durIn,
                            durOut: durOut,
                            depth: .front,
                            pieces: [],
                            rotationDeg: 0
                        ))
                    }
                }
            } else if let pic = renderPicture(
                words: [displayText],
                highlightIndex: nil,
                style: style,
                shortSide: shortSide,
                maxWidth: maxWidth
            ) {
                out.append(OverlayLayer(
                    rgba: pic.data,
                    width: UInt32(pic.width),
                    height: UInt32(pic.height),
                    x: 0.5,
                    y: y,
                    size: Float(CGFloat(pic.height) / frame.height),
                    start: max(0, cueStart),
                    end: cueEnd,
                    animIn: style.anim.wholeEquivalent,
                    animOut: .fade,
                    durIn: 0.18,
                    durOut: 0.14,
                    depth: .front,
                    pieces: [],
                    rotationDeg: 0
                ))
            }
        }
        return out
    }

    /// `layers` made with `trimStart: 0`, timed as `layers(…, trimStart:)` would time them: the
    /// same pictures, without drawing them again.
    public static func retimed(_ layers: [OverlayLayer], trimStart: Double) -> [OverlayLayer] {
        guard trimStart != 0 else { return layers }
        return layers.compactMap { layer in
            var l = layer
            l.end -= trimStart
            guard l.end > 0 else { return nil }
            l.start = max(0, l.start - trimStart)
            return l
        }
    }

    /// One caption's picture as an image (the inspector's preset thumbnails): `words`, the one at
    /// `highlight` spoken.
    public static func image(style: CaptionStyle, words: [String], highlight: Int?, shortSide: CGFloat, maxWidth: CGFloat) -> CGImage? {
        let shown = style.uppercase ? words.map { $0.uppercased() } : words
        guard let pic = renderPicture(words: shown, highlightIndex: highlight, style: style, shortSide: shortSide, maxWidth: maxWidth),
              let provider = CGDataProvider(data: pic.data as CFData) else { return nil }
        return CGImage(width: pic.width, height: pic.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: pic.width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private static func renderPicture(
        words: [String],
        highlightIndex: Int?,
        style: CaptionStyle,
        shortSide: CGFloat,
        maxWidth: CGFloat
    ) -> (data: Data, width: Int, height: Int)? {
        let pt = max(14, CGFloat(style.size) * shortSide)
        let font = captionFont(name: style.font, size: pt, weight: style.weight)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineSpacing = pt * 0.12

        let baseColor = NSColor(srgbRed: CGFloat(style.textColor.r), green: CGFloat(style.textColor.g), blue: CGFloat(style.textColor.b), alpha: 1)
        let hiColor = NSColor(srgbRed: CGFloat(style.highlightColor.r), green: CGFloat(style.highlightColor.g), blue: CGFloat(style.highlightColor.b), alpha: 1)

        var baseAttrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: baseColor,
            .paragraphStyle: paragraph,
        ]
        if style.stroke {
            baseAttrs[.strokeColor] = NSColor.black
            baseAttrs[.strokeWidth] = -5.5
        }
        if style.shadow {
            let sh = NSShadow()
            sh.shadowColor = NSColor(white: 0, alpha: 0.65)
            sh.shadowBlurRadius = pt * 0.22
            sh.shadowOffset = NSSize(width: 0, height: -pt * 0.06)
            baseAttrs[.shadow] = sh
        }

        if !style.plainLook {
            baseAttrs[.strokeColor] = style.stroke ? nsColor(style.strokeColor) : nil
            if style.glow {
                let sh = NSShadow()
                sh.shadowColor = nsColor(style.glowColor).withAlphaComponent(0.95)
                sh.shadowBlurRadius = pt * 0.45
                sh.shadowOffset = .zero
                baseAttrs[.shadow] = sh
            }
        }

        let attr = NSMutableAttributedString()
        var wordRanges: [NSRange] = []
        for (i, w) in words.enumerated() {
            if i > 0 { attr.append(NSAttributedString(string: " ", attributes: baseAttrs)) }
            var attrs = baseAttrs
            if highlightIndex == i {
                attrs[.foregroundColor] = hiColor
            }
            wordRanges.append(NSRange(location: attr.length, length: (w as NSString).length))
            attr.append(NSAttributedString(string: w, attributes: attrs))
        }

        let lines = style.background == .lines
        let padX: CGFloat = style.background == .none ? (style.highlightBox ? pt * 0.2 : 0) : lines ? pt * 0.32 : pt * 0.55
        let padY: CGFloat = style.background == .none ? (style.highlightBox ? pt * 0.1 : 0) : lines ? pt * 0.1 : pt * 0.28
        let margin: CGFloat = ceil(pt * 0.45)
        let limitW = max(60, maxWidth - (padX + margin) * 2)
        let bounds = attr.boundingRect(with: NSSize(width: limitW, height: .greatestFiniteMagnitude),
                                       options: [.usesLineFragmentOrigin, .usesFontLeading])
        let textW = ceil(bounds.width) + 4
        let textH = ceil(bounds.height) + 4
        let w = Int(ceil(textW + (padX + margin) * 2))
        let h = Int(ceil(textH + (padY + margin) * 2))
        guard w > 0, h > 0 else { return nil }

        var data = Data(count: w * h * 4)
        let drawn = data.withUnsafeMutableBytes { raw -> Bool in
            guard let ptr = raw.baseAddress,
                  let ctx = CGContext(
                    data: ptr, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return false }
            let ns = NSGraphicsContext(cgContext: ctx, flipped: false)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = ns

            let boxRect = CGRect(x: margin, y: margin, width: textW + padX * 2, height: textH + padY * 2)
            let textRect = CGRect(x: margin + padX, y: margin + padY, width: textW, height: textH)
            if !style.plainLook {
                drawRich(attr, style: style, ctx: ctx, boxRect: boxRect, textRect: textRect, pt: pt,
                         highlight: highlightIndex.flatMap { wordRanges.indices.contains($0) ? wordRanges[$0] : nil })
                NSGraphicsContext.restoreGraphicsState()
                return true
            }
            if style.background != .none {
                let radius = style.background == .pill ? min(boxRect.height * 0.42, pt * 0.65) : pt * 0.25
                let path = NSBezierPath(roundedRect: boxRect, xRadius: radius, yRadius: radius)
                NSColor(srgbRed: CGFloat(style.backgroundColor.r), green: CGFloat(style.backgroundColor.g),
                        blue: CGFloat(style.backgroundColor.b), alpha: 0.78).setFill()
                path.fill()
            }
            attr.draw(with: textRect, options: [.usesLineFragmentOrigin, .usesFontLeading])
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
        return drawn ? (data, w, h) : nil
    }

    static func nsColor(_ c: Rgb, alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(c.r), green: CGFloat(c.g), blue: CGFloat(c.b), alpha: alpha)
    }

    /// The newer looks: a background per line or as a box/pill, at its opacity, with a gradient
    /// and a border; the spoken word on a box of its own. The context draws y up.
    private static func drawRich(_ attr: NSAttributedString, style: CaptionStyle, ctx: CGContext, boxRect: CGRect,
                                 textRect: CGRect, pt: CGFloat, highlight: NSRange?) {
        // Line and word rects come from a layout y down from the top of the text.
        let storage = NSTextStorage(attributedString: attr)
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: textRect.width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.usesFontLeading = true
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        manager.ensureLayout(for: container)
        // The text is drawn by this same layout (below), so boxes and words share one line break;
        // it sits centred in the text rect, which is a little taller (its +4).
        let used = manager.usedRect(for: container)
        let top = textRect.maxY - max(0, (textRect.height - used.height) / 2)
        func up(_ r: CGRect) -> CGRect { CGRect(x: textRect.minX + r.minX, y: top - r.maxY, width: r.width, height: r.height) }
        func rounded(_ r: CGRect, _ radius: CGFloat) -> CGPath {
            let c = min(radius, r.height / 2, r.width / 2)
            return CGPath(roundedRect: r, cornerWidth: c, cornerHeight: c, transform: nil)
        }

        if style.background != .none {
            var path: CGPath
            if style.background == .lines {
                var merged: CGPath?
                let text = attr.string as NSString
                manager.enumerateLineFragments(forGlyphRange: manager.glyphRange(for: container)) { frag, _, _, glyphs, _ in
                    var chars = manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
                    while chars.length > 0, let u = UnicodeScalar(text.character(at: chars.location + chars.length - 1)),
                          CharacterSet.whitespacesAndNewlines.contains(u) { chars.length -= 1 }
                    guard chars.length > 0 else { return }
                    let ink = manager.boundingRect(forGlyphRange: manager.glyphRange(forCharacterRange: chars, actualCharacterRange: nil),
                                                   in: container)
                    let r = up(CGRect(x: ink.minX, y: frag.minY, width: ink.width, height: frag.height))
                        .insetBy(dx: -pt * 0.32, dy: -pt * 0.1)
                    let one = rounded(r, pt * CGFloat(style.backgroundCorner))
                    merged = merged.map { $0.union(one) } ?? one
                }
                path = merged ?? rounded(boxRect, pt * CGFloat(style.backgroundCorner))
            } else {
                let radius = style.background == .pill ? min(boxRect.height * 0.42, pt * 0.65) : pt * CGFloat(style.backgroundCorner)
                path = rounded(boxRect, radius)
            }
            let alpha = CGFloat(style.backgroundOpacity)
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            let bounds = path.boundingBoxOfPath
            if alpha > 0 {
                if style.backgroundGradient,
                   let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                      colors: [nsColor(style.backgroundColor, alpha: alpha).cgColor,
                                               nsColor(style.backgroundColor2, alpha: alpha).cgColor] as CFArray,
                                      locations: [0, 1]) {
                    ctx.drawLinearGradient(g, start: CGPoint(x: bounds.minX, y: bounds.midY), end: CGPoint(x: bounds.maxX, y: bounds.midY), options: [])
                } else {
                    ctx.setFillColor(nsColor(style.backgroundColor, alpha: alpha).cgColor)
                    ctx.fill(bounds)
                }
            }
            if style.backgroundBorder > 0 {
                ctx.addPath(path)
                ctx.setLineWidth(2 * pt * CGFloat(style.backgroundBorder))
                ctx.setStrokeColor(nsColor(style.backgroundBorderColor).cgColor)
                ctx.strokePath()
            }
            ctx.restoreGState()
        }

        if style.highlightBox, let range = highlight {
            let glyphs = manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            let r = up(manager.boundingRect(forGlyphRange: glyphs, in: container)).insetBy(dx: -pt * 0.16, dy: -pt * 0.02)
            ctx.addPath(rounded(r, pt * 0.22))
            ctx.setFillColor(nsColor(style.highlightBoxColor).cgColor)
            ctx.fillPath()
        }
        // Drawn y down from the top of the text, as the layout measures it.
        ctx.saveGState()
        ctx.translateBy(x: 0, y: top)
        ctx.scaleBy(x: 1, y: -1)
        let previous = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        manager.drawGlyphs(forGlyphRange: manager.glyphRange(for: container), at: CGPoint(x: textRect.minX, y: 0))
        NSGraphicsContext.current = previous
        ctx.restoreGState()
    }

    private static func captionFont(name: String, size: CGFloat, weight: TitleWeight) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight.nsWeight)
        switch name {
        case "SF Pro", "": return base
        case "SF Pro Rounded":
            return base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
        case "New York":
            return base.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: size) } ?? base
        case "SF Mono":
            return NSFont.monospacedSystemFont(ofSize: size, weight: weight.nsWeight)
        default:
            return NSFont(name: name, size: size) ?? base
        }
    }
}
