import AnimatorBindings
@testable import AnimatorKit
import XCTest

/// What the hands type on a laptop (Typing).
final class TypingTests: XCTestCase {
    func testWrittenTextIsTypedAtItsSpeedAndNeverEvenly() {
        let typed = TypedText(text: "Hello there, you", start: 2, rate: 8)
        let presses = typed.presses
        XCTAssertEqual(presses.map(\.key).joined(), "Hello there, you")
        XCTAssertEqual(presses[0].t, 2)
        let gaps = zip(presses.dropFirst(), presses).map { $0.t - $1.t }
        XCTAssertTrue(gaps.allSatisfy { $0 > 0.05 && $0 < 0.4 })
        XCTAssertGreaterThan(Set(gaps.map { ($0 * 1000).rounded() }).count, 5)
        XCTAssertEqual(Double(gaps.count) / (typed.end - 2), 8, accuracy: 2)
        XCTAssertEqual(typed.presses, presses, "the same every time")
        XCTAssertEqual(TypedText(text: "a", start: -1, rate: 90).rate, TypedText.rates.upperBound)
    }

    func testARecordingsShortcutsAreTheirKeysAndItsTypingOnlyMoments() {
        let typed = TypedText(recorded: [Keystroke(t: 3, keys: "⇧⌘P"), Keystroke(t: 1, keys: ""), Keystroke(t: 1.2, keys: ""), Keystroke(t: 4, keys: "↩"), Keystroke(t: 5, keys: "F5")])
        XCTAssertEqual(typed.start, 1)
        let presses = typed.presses
        XCTAssertEqual(presses.map(\.t), [1, 1.2, 3, 4])
        XCTAssertEqual(presses[2], TypedKey(t: 3, key: "p", held: 9))
        XCTAssertEqual(presses[3].key, "\n")
        XCTAssertTrue(Keystrokes.titles([Keystroke(t: 1, keys: "")]).isEmpty, "no keycap for typing")
        XCTAssertEqual(Typing.key("⌘", at: 0)?.held, 0)
    }

    func testCutsAndSpeedGoForTypingToo() throws {
        var edits = EditList(duration: 10)
        edits.cut(from: 1, to: 2)
        let typed = TypedText(recorded: [0.5, 1.5, 3].map { Keystroke(t: $0, keys: "") })
        XCTAssertEqual(Typing.keys([typed], edits: edits).map(\.t), [0.5, 2])
        XCTAssertEqual(Typing.keys([typed], edits: nil).count, 3)
    }

    func testTypingAndTouchingTheScreenAreSaved() throws {
        let typed = [TypedText(text: "Hi\n", start: 1.5), TypedText(recorded: [Keystroke(t: 2, keys: "⌘S")])]
        XCTAssertEqual(try JSONDecoder().decode([TypedText].self, from: JSONEncoder().encode(typed)), typed)
        var style = defaultStyle
        XCTAssertFalse(style.handTouchScreen)
        XCTAssertNil(try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(style)) as? [String: Any])["handTouchScreen"])
        (style.hand, style.handTouchScreen) = (1, true)
        XCTAssertTrue(try JSONDecoder().decode(Style.self, from: JSONEncoder().encode(style)).handTouchScreen)
    }

    /// The hands are in the picture while they type and gone after; a touch on the screen brings one.
    func testTheToolDrawsThem() async throws {
        try XCTSkipUnless(Hands.isAvailable, "the hand's files aren't built (tools/hands)")
        let folder = try scratchFolder(self)
        let clip = folder.appendingPathComponent("clip.mp4"), log = folder.appendingPathComponent("taps.json")
        try await writeVideo(width: 1512, height: 982, seconds: 8, to: clip)
        try Data(#"[{"t":3.9,"x":0.5,"y":0.5,"phase":"began"},{"t":4.1,"x":0.5,"y":0.5,"phase":"ended"}]"#.utf8).write(to: log)
        func still(_ name: String, _ extra: [String], at time: String) throws -> URL {
            let out = folder.appendingPathComponent(name + ".png")
            let run = try runCLI([clip.path, out.path, "--res", "1080p", "--preset", "static", "--device-size", "laptop", "--hand", "light", "--still-time", time] + extra)
            XCTAssertEqual(run.status, 0, run.output)
            return out
        }
        let typing = ["--type", "3.5:8,Hello, you"]
        XCTAssertGreaterThan(try difference(still("bare", [], at: "4"), still("typing", typing, at: "4")), 0.02, "no hands type")
        XCTAssertLessThan(try difference(still("bare-late", [], at: "7.5"), still("typed", typing, at: "7.5")), 0.0005, "the hands stay")
        let taps = ["--taps", log.path]
        let pad = try still("pad", taps, at: "4"), screen = try still("screen", taps + ["--touch-screen"], at: "4")
        XCTAssertGreaterThan(try difference(pad, screen), 0.01, "it is on the trackpad still")
        XCTAssertEqual(try runCLI([clip.path, folder.appendingPathComponent("o.png").path, "--type", "hello"]).status, 2)
    }
}
