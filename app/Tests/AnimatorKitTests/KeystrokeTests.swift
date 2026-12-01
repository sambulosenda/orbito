@testable import AnimatorKit
import XCTest

/// Shortcuts shown from a Mac recording (Keystrokes): shortcuts only, never typing.
final class KeystrokeTests: XCTestCase {
    private func key(_ c: String?, _ code: UInt16 = 0, cmd: Bool = false, ctrl: Bool = false, opt: Bool = false, shift: Bool = false) -> String? {
        Keystrokes.shortcut(characters: c, keyCode: code, command: cmd, control: ctrl, option: opt, shift: shift)
    }

    func testShortcutsAreShownInTheMacsOrder() {
        XCTAssertEqual(key("k", 40, cmd: true), "⌘K")
        XCTAssertEqual(key("p", 35, cmd: true, shift: true), "⇧⌘P")
        XCTAssertEqual(key("a", 0, cmd: true, ctrl: true, opt: true, shift: true), "⌃⌥⇧⌘A")
        XCTAssertEqual(key(nil, 36), "↩")
        XCTAssertEqual(key(nil, 53), "esc")
        XCTAssertEqual(key(nil, 48, shift: true), "⇧⇥")
        XCTAssertEqual(key(nil, 51, cmd: true), "⌘⌫")
        XCTAssertEqual(key(nil, 126, ctrl: true), "⌃↑")
    }

    func testTypingIsNeverKept() {
        XCTAssertNil(key("h", 4))
        XCTAssertNil(key("H", 4, shift: true))
        XCTAssertNil(key("å", 0, opt: true))
        XCTAssertNil(key(nil, 51), "a plain delete is typing")
        XCTAssertNil(key(" ", 49), "a plain space is typing")
        XCTAssertNil(key(nil, 123), "a plain arrow moves through text")
    }

    func testABurstIsOneKeycapGoneBeforeTheNext() {
        let titles = Keystrokes.titles([Keystroke(t: 2, keys: "⌘C"), Keystroke(t: 2.4, keys: "⌘V"), Keystroke(t: 2.9, keys: "↩"),
                                        Keystroke(t: 4.0, keys: "⌘S")])
        XCTAssertEqual(titles.map(\.text), ["⌘C  ⌘V  ↩", "⌘S"])
        XCTAssertEqual(titles[0].start, 1.95, accuracy: 1e-9)
        XCTAssertEqual(titles[0].start + titles[0].duration, 3.9, accuracy: 1e-9)
        XCTAssertEqual(titles[1].duration, Review.readingTime("⌘S"), accuracy: 1e-9)
        XCTAssertTrue(titles.allSatisfy { $0.background == .pill && $0.y > 0.8 })
    }
}
