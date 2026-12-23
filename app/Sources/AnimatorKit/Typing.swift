import AnimatorBindings
import Foundation

/// Something the hands type on a laptop's keyboard (`Style.hand` on a 3D laptop): written text,
/// from `start` at `rate` keys a second; or the keys of a Mac recording, at the times they were
/// pressed. Times are recording seconds, like touches.
public struct TypedText: Identifiable, Equatable, Sendable, Codable {
    public var id = UUID()
    public var text: String
    public var start: Double
    /// Keys a second.
    public var rate: Double
    /// The presses of a recording, in place of `text`: which key is known for shortcuts only.
    public var recorded: [Keystroke]?

    public static let defaultRate = 7.0
    public static let rates = 2.0...14.0

    public init(text: String, start: Double, rate: Double = TypedText.defaultRate) {
        self.text = text
        self.start = max(0, start)
        self.rate = min(max(rate, Self.rates.lowerBound), Self.rates.upperBound)
    }

    public init(recorded keys: [Keystroke]) {
        self.init(text: "", start: keys.map(\.t).min() ?? 0)
        recorded = keys.sorted { $0.t < $1.t }
    }

    /// Its presses, recording seconds. A person's: no two gaps are quite the same, and a word or a
    /// sentence is thought about before it is begun.
    public var presses: [TypedKey] {
        if let recorded {
            // (what was typed isn't kept, only that a key was: letters as they come in English)
            let letters = Array("the hands can type it all on time and so in turn ")
            return recorded.enumerated().compactMap { i, k in
                k.keys.isEmpty ? TypedKey(t: k.t, key: String(letters[i % letters.count]), held: 0) : Typing.key(k.keys, at: k.t)
            }
        }
        var t = start
        var before: Character = "a"
        return text.enumerated().map { i, c in
            if i > 0 {
                let uneven = abs(sin(Double(i) * 12.9898) * 43758.5453).truncatingRemainder(dividingBy: 1)
                t += (0.80 + 0.40 * uneven + (before == " " ? 0.12 : ".,!?\n".contains(before) ? 0.9 : 0)) / rate
            }
            before = c
            return TypedKey(t: t, key: String(c == "\r\n" ? "\n" : c), held: 0)
        }
    }

    /// When its last key is pressed.
    public var end: Double { presses.last?.t ?? start }
}

public enum Typing {
    /// Every press on the edited timeline, for the renderer: one in a part that's cut is gone.
    public static func keys(_ typed: [TypedText], edits: EditList?) -> [TypedKey] {
        typed.flatMap(\.presses).compactMap { k in
            guard let edits else { return k }
            return edits.editedTime(ofSource: k.t).map { TypedKey(t: $0, key: k.key, held: k.held) }
        }.sorted { $0.t < $1.t }
    }

    /// A shortcut as it's shown ("⇧⌘P", "↩") as a press, nil for a key no finger is known for.
    public static func key(_ shown: String, at t: Double) -> TypedKey? {
        var held: UInt8 = 0
        var rest = Substring(shown)
        let mods: [(Character, UInt8)] = [("⌘", 1), ("⌃", 2), ("⌥", 4), ("⇧", 8)]
        while rest.count > 1, let first = rest.first, let mod = mods.first(where: { $0.0 == first }) {
            held |= mod.1
            rest = rest.dropFirst()
        }
        let named = ["↩": "\n", "⇥": "\t", "esc": "\u{1b}", "⌫": "\u{8}", "Space": " "]
        let key = named[String(rest)] ?? rest.lowercased()
        return key.count == 1 ? TypedKey(t: t, key: key, held: held) : nil
    }
}
