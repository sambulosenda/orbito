import Foundation

/// Fitting a video to a length without losing what happens in it: the waits between its taps
/// are shortened (the longest first), each tap keeping a moment after it for what it does to
/// show and a moment before the next. A stretch of fifteen seconds cut out whole keeps the
/// waits and drops the taps outside it.
public enum Tighten {
    /// The least a wait is shortened to: what a tap does shown for 1.2 s, and 0.8 s before the next.
    static let least = 2.0

    /// The stretches to cut (seconds of the video, in order, apart) so it's about `aim` long:
    /// the wait before the first of `events`, the waits between them and the wait after the
    /// last, each shortened no further than it need be and never below `least`. Empty when
    /// it's short enough, or nothing happens in it.
    public static func cuts(events: [Double], length: Double, aim: Double) -> [(from: Double, to: Double)] {
        let events = events.filter { $0 >= 0 && $0 <= length }.sorted()
        guard !events.isEmpty, length > aim + 0.25 else { return [] }
        // The cuts with no wait longer than `most`.
        func cuts(_ most: Double) -> [(from: Double, to: Double)] {
            var out: [(from: Double, to: Double)] = []
            // Before the first: the hook, at most 1.2 s of it (or half the longest wait allowed).
            let lead = max(1.2, most * 0.4)
            if events[0] > lead + 0.1 { out.append((0, events[0] - lead)) }
            for (a, b) in zip(events, events.dropFirst()) where b - a > most + 0.1 {
                // What the tap does stays; the rest of the wait goes, up to just before the next.
                let after = max(1.2, most * 0.6)
                out.append((a + after, b - (most - after)))
            }
            // After the last: the result held, as long as two waits (the ending needs room).
            let tail = max(2.6, most)
            if length - events[events.count - 1] > tail + 0.1 { out.append((events[events.count - 1] + tail, length)) }
            return out
        }
        func left(_ c: [(from: Double, to: Double)]) -> Double { length - c.reduce(0) { $0 + $1.to - $1.from } }
        // The longest wait allowed that fits: looked for between the least and the longest there is.
        var low = least, high = max(least, length)
        guard left(cuts(high)) > aim else { return cuts(high) }
        for _ in 0..<24 {
            let mid = (low + high) / 2
            if left(cuts(mid)) > aim { high = mid } else { low = mid }
        }
        return cuts(low)
    }
}
