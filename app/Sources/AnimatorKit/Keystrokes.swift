import Foundation

/// A keyboard shortcut pressed while a Mac window was recorded: when (seconds of the recording)
/// and its keys as they're shown ("⌘K", "⇧⌘P", "↩"). Or a stretch of typing, so that hands can type
/// along: `keys` is empty, and all that's kept is about when it began and ended.
public struct Keystroke: Equatable, Sendable, Codable {
    public var t: Double
    public var keys: String
    /// Where a stretch of typing ends (nil: a shortcut).
    public var until: Double?

    public init(t: Double, keys: String, until: Double? = nil) {
        self.t = t
        self.keys = keys
        self.until = until
    }
}

/// Showing the shortcuts pressed in a Mac recording, as keycaps at the bottom of the video. Only
/// shortcuts: a key with ⌘ or ⌃, or Return, Esc or Tab. What's typed (letters, words, a password)
/// is never kept, nor how many keys it was or their times: a password's length, or a person's
/// rhythm, could be read from those.
public enum Keystrokes {
    /// Notes that something was typed at `t`: a stretch of typing, to the half second, made longer
    /// by what is typed within a second and a half of its end.
    public static func noteTyping(at t: Double, in keys: inout [Keystroke]) {
        let from = (t * 2).rounded(.down) / 2, to = from + 0.5
        if let i = keys.lastIndex(where: { $0.until != nil }), let end = keys[i].until, t - end < 1.5 {
            keys[i].until = max(end, to)
        } else {
            keys.append(Keystroke(t: from, keys: "", until: to))
        }
    }

    /// The keys of a press as a shortcut ("⌃⌥⇧⌘K", in the order the Mac shows them), or nil for a
    /// key that's typing. `characters` is the key's character without modifiers; `keyCode` the
    /// hardware key (for the keys without a character of their own).
    public static func shortcut(characters: String?, keyCode: UInt16, command: Bool, control: Bool,
                                option: Bool, shift: Bool) -> String? {
        let special = names[keyCode]
        guard command || control || [36, 76, 53, 48].contains(keyCode) else { return nil }
        let key: String
        if let special {
            key = special
        } else if let c = characters?.trimmingCharacters(in: .whitespacesAndNewlines), !c.isEmpty,
                  c.unicodeScalars.allSatisfy({ $0.value >= 0x20 && !(0xF700...0xF8FF).contains($0.value) }) {
            key = c.uppercased()
        } else {
            return nil
        }
        return (control ? "⌃" : "") + (option ? "⌥" : "") + (shift ? "⇧" : "") + (command ? "⌘" : "") + key
    }

    /// The keys with no character of their own (or one that doesn't read), by key code.
    static let names: [UInt16: String] = [
        36: "↩", 76: "↩", 48: "⇥", 53: "esc", 51: "⌫", 117: "⌦", 49: "Space",
        123: "←", 124: "→", 125: "↓", 126: "↑", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12",
    ]

    /// Keycaps for `keys`: one title for each burst of presses (each within 0.7 s of the one before),
    /// on a dark pill at the bottom of the frame, up for as long as it takes to read (as the review
    /// asks of any title) and gone before the next burst. Times are seconds of the recording (a
    /// new recording: the video's own).
    public static func titles(_ keys: [Keystroke]) -> [Title] {
        var bursts: [[Keystroke]] = []
        for k in keys.filter({ !$0.keys.isEmpty }).sorted(by: { $0.t < $1.t }) {
            if let last = bursts.last?.last, k.t - last.t < 0.7 { bursts[bursts.count - 1].append(k) } else { bursts.append([k]) }
        }
        return bursts.enumerated().map { i, burst in
            var t = Title()
            t.text = burst.map(\.keys).joined(separator: "  ")
            t.font = "SF Pro"
            t.weight = .semibold
            t.size = 0.045
            t.background = .pill
            t.backgroundColor = Rgb(r: 0.08, g: 0.08, b: 0.1)
            t.shadow = false
            t.x = 0.5
            t.y = 0.86
            t.animIn = .fade
            t.animOut = .fade
            t.start = max(0, burst[0].t - 0.05)
            let end = max(burst[burst.count - 1].t + 1.0, t.start + Review.readingTime(t.text))
            let next = i + 1 < bursts.count ? bursts[i + 1][0].t - 0.1 : .infinity
            t.duration = max(0.4, min(end, next) - t.start)
            return t
        }
    }
}
