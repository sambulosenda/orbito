import AnimatorBindings
import Foundation

/// Something the hands type on a laptop's keyboard (`Style.hand` on a 3D laptop): written text,
/// from `start` at `rate` keys a second; or along with a Mac recording: its shortcuts when they were
/// pressed, and keys of our own for as long as something was typed. Times are recording seconds,
/// like touches; written text only starts at its one, and is typed on from there whatever is cut.
public struct TypedText: Identifiable, Equatable, Sendable, Codable {
    public var id = UUID()
    public var text: String
    public var start: Double
    /// Keys a second.
    public var rate: Double
    /// A recording's shortcuts and stretches of typing, in place of `text`.
    public var recorded: [Keystroke]?

    public static let defaultRate = 7.0
    public static let rates = 2.0...14.0

    public init(text: String, start: Double, rate: Double = TypedText.defaultRate) {
        self.text = text
        self.start = max(0, start)
        self.rate = min(max(rate, Self.rates.lowerBound), Self.rates.upperBound)
    }

    enum CodingKeys: String, CodingKey { case id, text, start, rate, recorded }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(text: try c.decode(String.self, forKey: .text), start: min(try c.decode(Double.self, forKey: .start), 86_400),
                  rate: try c.decode(Double.self, forKey: .rate))
        id = try c.decode(UUID.self, forKey: .id)
        recorded = try c.decodeIfPresent([Keystroke].self, forKey: .recorded)?.map { k in
            Keystroke(t: min(max(k.t, 0), 86_400), keys: k.keys, until: k.until.map { min(max($0, 0), 86_400) })
        }
    }

    /// The most keys a recording's typing is shown with: hours of it.
    private static let mostKeys = 100_000

    public init(recorded keys: [Keystroke]) {
        self.init(text: "", start: keys.map(\.t).min() ?? 0)
        recorded = keys.sorted { $0.t < $1.t }
    }

    /// Its presses, recording seconds. A person's: no two gaps are quite the same, and a word or a
    /// sentence is thought about before it is begun.
    public var presses: [TypedKey] {
        if let recorded {
            let shortcuts = recorded.compactMap { Typing.key($0.keys, at: $0.t) }
            // What was typed isn't known, nor how many keys: letters as they come in English.
            let letters = String(repeating: "the hands can type it all on time and so in turn ", count: 4)
            var left = Self.mostKeys
            let typed = recorded.flatMap { k in
                var keys: [TypedKey] = [], from = k.t
                defer { left -= keys.count }
                while keys.count < left, let until = k.until, let last = Self.spell(letters, from: from, rate: Self.defaultRate).last {
                    keys += Self.spell(letters, from: from, rate: Self.defaultRate).filter { $0.t < until }
                    guard last.t < until else { break }
                    from = last.t + 0.2
                }
                return keys
            }.filter { k in !shortcuts.contains { abs($0.t - k.t) < 0.2 } }
            return (shortcuts + typed).sorted { $0.t < $1.t }
        }
        return Self.spell(text, from: start, rate: rate)
    }

    private static func spell(_ text: String, from start: Double, rate: Double) -> [TypedKey] {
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

    /// How long after the last key its bar on the timeline goes on for.
    public static let settle = 0.3

    /// When written text starts on the edited timeline: where its moment plays or, with that cut,
    /// where the recording goes on after it. Nil with all of the footage it was typed over gone.
    public func editedStart(_ edits: EditList?) -> Double? {
        guard let edits else { return start }
        if let at = edits.editedTime(ofSource: start) { return at }
        let next = edits.segments.filter { !$0.freeze && $0.sourceStart > start }.map(\.sourceStart).min()
        return next.flatMap { $0 < end ? edits.editedTime(ofSource: $0) : nil }
    }

    /// Puts its bar at `from` (recording seconds): moved there or, `resized`, typed at the speed
    /// that fills `length` (seconds of the video). Past the fastest and slowest it stays as it is.
    public mutating func span(from: Double, length: Double, resized: Bool) {
        guard recorded == nil else { return }
        if resized {
            let now = end - start, wanted = length - Self.settle
            guard now > 0, wanted > 0 else { return }
            let faster = rate * now / wanted
            guard Self.rates.contains(faster) else { return }
            rate = faster
        }
        start = max(0, from)
    }
}

public enum Typing {
    /// Every press on the edited timeline, for the renderer. A recording's in a part that's cut is
    /// gone; written text is typed whole, as fast as it's set to.
    public static func keys(_ typed: [TypedText], edits: EditList?) -> [TypedKey] {
        guard let edits else { return typed.flatMap(\.presses).sorted { $0.t < $1.t } }
        return typed.flatMap { typed -> [TypedKey] in
            let at = typed.recorded == nil ? typed.editedStart(edits) : nil
            return typed.presses.compactMap { k in
                let t = typed.recorded == nil ? at.map { $0 + k.t - typed.start } : edits.editedTime(ofSource: k.t)
                return t.map { TypedKey(t: $0, key: k.key, held: k.held) }
            }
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
