import XCTest
@testable import AnimatorKit

final class TakeBrainTests: XCTestCase {
    private func e(_ label: String?, traits: UInt64, _ x: Double, _ y: Double, _ w: Double = 0.4, _ h: Double = 0.06, value: String? = nil, id: String? = nil) -> SimulatorTree.Element {
        SimulatorTree.Element(label: label, value: value, id: id, traits: traits, frame: CGRect(x: x, y: y, width: w, height: h))
    }
    private let button: UInt64 = 1, header: UInt64 = 65536, text: UInt64 = 64, field: UInt64 = 1 << 18

    private var habits: SimulatorTree {
        SimulatorTree(app: "com.example.habits", size: .zero, elements: [
            e("Today", traits: header, 0.05, 0.04),
            e("Drink water", traits: text, 0.05, 0.2),
            e("Done", traits: button, 0.8, 0.2, 0.15),
            e("Read", traits: text, 0.05, 0.3),
            e("Done", traits: button, 0.8, 0.3, 0.15),
            e("New habit", traits: field, 0.05, 0.5, 0.9),
            e("Upgrade to Pro", traits: button, 0.05, 0.7, 0.9),
            e(nil, traits: button, 0.85, 0.05, 0.1, id: "addButton"),
            e("Password", traits: field, 0.05, 0.8, 0.9),
            e("Archive", traits: button | 256, 0.05, 0.9, 0.2),
        ], below: 4)
    }

    func testAScreenIsPutIntoNumberedWords() {
        let words = TakeBrain.describe(habits)
        XCTAssertTrue(words.contains("1. header “Today” @ top bar left"), words)
        XCTAssertTrue(words.contains("3. button “Done” @ upper right"), words)
        XCTAssertTrue(words.contains("6. field “New habit” @ middle"), words)
        // One with no label goes by its identifier; one that can't be tapped says so.
        XCTAssertTrue(words.contains("8. button (addButton)"), words)
        XCTAssertTrue(words.contains("10. button “Archive” [disabled]"), words)
        XCTAssertTrue(words.contains("More below the screen: 4"), words)
        let asked = TakeBrain.question(app: "Habits", brief: "adding a habit", steps: [.tap(label: "Done", nth: 1), .scroll], last: "done, and it's in the take.", screen: habits, left: 5)
        XCTAssertTrue(asked.contains("Asked to show: adding a habit"), asked)
        XCTAssertTrue(asked.contains("1. tap “Done” (number 2 of those); 2. scroll."), asked)
        XCTAssertTrue(asked.contains("Moves left in the take: 5."), asked)
    }

    func testAnAnswerIsReadAsAMove() {
        XCTAssertEqual(TakeBrain.parse(#"{"move":"tap","n":3,"why":"ticks a habit"}"#)?.move, .tap(3))
        XCTAssertEqual(TakeBrain.parse(#"{"move":"tap","n":3,"why":"ticks a habit"}"#)?.why, "ticks a habit")
        // Wrapped in words or a code fence, as a model sometimes answers.
        XCTAssertEqual(TakeBrain.parse("```json\n{\"move\": \"type\", \"n\": 6, \"text\": \"Stretch\", \"submit\": true}\n```")?.move, .type(6, text: "Stretch", submit: true))
        XCTAssertEqual(TakeBrain.parse(#"Sure: {"move":"done","headline":"Habits that stick.","why":"x"}"#)?.move, .done(headline: "Habits that stick."))
        XCTAssertEqual(TakeBrain.parse(#"{"move":"scroll"}"#)?.move, .scroll)
        XCTAssertEqual(TakeBrain.parse(#"{"move":"undo","why":"premium"}"#)?.move, .undo)
        XCTAssertNil(TakeBrain.parse("I'd tap the Done button."))
        XCTAssertNil(TakeBrain.parse(#"{"move":"swipe","n":1}"#))
        XCTAssertNil(TakeBrain.parse(#"{"move":"tap"}"#))
        XCTAssertEqual(TakeBrain.headline("Habits that stick."), "Habits that stick")
        XCTAssertNil(TakeBrain.headline("A very long sentence that goes on and on about everything this app could ever do"))
    }

    func testOrbitoRefusesWhatItNeverDoesWhateverIsAsked() {
        XCTAssertNil(TakeBrain.refusal(of: .tap(3), on: habits))
        XCTAssertNil(TakeBrain.refusal(of: .tap(8), on: habits))
        XCTAssertNil(TakeBrain.refusal(of: .type(6, text: "Stretch", submit: true), on: habits))
        XCTAssertNil(TakeBrain.refusal(of: .scroll, on: habits))
        // A purchase, a header, something disabled, a number that isn't there.
        XCTAssertNotNil(TakeBrain.refusal(of: .tap(7), on: habits))
        XCTAssertNotNil(TakeBrain.refusal(of: .tap(1), on: habits))
        XCTAssertNotNil(TakeBrain.refusal(of: .tap(10), on: habits))
        XCTAssertNotNil(TakeBrain.refusal(of: .tap(0), on: habits))
        XCTAssertNotNil(TakeBrain.refusal(of: .tap(99), on: habits))
        // Typing: into a field or what a tap gives the keyboard to (a puzzle's square is a button);
        // not into words, not a password, not what the keyboard hasn't got, not an essay.
        XCTAssertNil(TakeBrain.refusal(of: .type(3, text: "x", submit: false), on: habits))
        XCTAssertNotNil(TakeBrain.refusal(of: .type(2, text: "x", submit: false), on: habits))
        XCTAssertNotNil(TakeBrain.refusal(of: .type(9, text: "hunter2", submit: false), on: habits))
        XCTAssertNotNil(TakeBrain.refusal(of: .type(6, text: "Café", submit: false), on: habits))
        XCTAssertNotNil(TakeBrain.refusal(of: .type(6, text: String(repeating: "a", count: 41), submit: false), on: habits))
    }

    func testAMoveBecomesAStepFoundAgainByItsWords() {
        // The second "Done" is remembered as the second, and found as it.
        XCTAssertEqual(TakeBrain.step(for: .tap(5), on: habits), .tap(label: "Done", nth: 1))
        XCTAssertEqual(TakePlanner.find("Done", nth: 1, in: habits)?.frame.minY, 0.3)
        XCTAssertEqual(TakePlanner.find("Done", in: habits)?.frame.minY, 0.2)
        // One more than there are: the first, rather than nothing.
        XCTAssertEqual(TakePlanner.find("Done", nth: 5, in: habits)?.frame.minY, 0.2)
        XCTAssertEqual(TakeBrain.step(for: .tap(8), on: habits), .tap(label: "addButton", nth: 0))
        XCTAssertEqual(TakePlanner.find("addButton", in: habits)?.id, "addButton")
        XCTAssertEqual(TakeBrain.step(for: .type(6, text: "Stretch", submit: true), on: habits), .type(label: "New habit", nth: 0, text: "Stretch", submit: true))
        XCTAssertNil(TakeBrain.step(for: .done(headline: nil), on: habits))
    }

    func testAScreenDrawnWithoutNamesIsShownAndTappedByPlace() {
        let game = SimulatorTree(app: "com.example.game", size: .zero, elements: [e(nil, traits: button, 0.1, 0.5), e("Score", traits: text, 0.1, 0.1)])
        XCTAssertTrue(TakeBrain.needsPicture(game))
        XCTAssertFalse(TakeBrain.needsPicture(habits))
        XCTAssertTrue(TakeBrain.question(app: "Game", brief: nil, steps: [], last: nil, screen: game, left: 7, pictured: true).contains("A picture of the screen is attached"))
        let move = TakeBrain.parse(#"{"move":"tap_at","x":0.5,"y":"0.62","what":"Play","why":"starts a round"}"#)?.move
        XCTAssertEqual(move, .tapAt(x: 0.5, y: 0.62, what: "Play"))
        XCTAssertNil(TakeBrain.refusal(of: .tapAt(x: 0.5, y: 0.62, what: "Play"), on: game))
        XCTAssertEqual(TakeBrain.step(for: .tapAt(x: 0.5, y: 0.62, what: "Play"), on: game), .tapAt(x: 0.5, y: 0.62, what: "Play"))
        // Off the picture, the phone's own bars, nothing said to be there, a purchase.
        XCTAssertNotNil(TakeBrain.refusal(of: .tapAt(x: 1.4, y: 0.5, what: "Play"), on: game))
        XCTAssertNotNil(TakeBrain.refusal(of: .tapAt(x: 0.5, y: 0.02, what: "Clock"), on: game))
        XCTAssertNotNil(TakeBrain.refusal(of: .tapAt(x: 0.5, y: 0.5, what: ""), on: game))
        XCTAssertNotNil(TakeBrain.refusal(of: .tapAt(x: 0.5, y: 0.5, what: "Buy coins"), on: game))
        // On something that has a name: sent to its number, so it's checked and found by name.
        XCTAssertEqual(TakeBrain.refusal(of: .tapAt(x: 0.85, y: 0.22, what: "Done"), on: habits)?.contains("number 3"), true)
    }

    func testWhatsNeverTappedIsFoundHoweverItsNamed() throws {
        // An identifier runs its words together; a typed-into control is tapped first.
        for name in ["buyButton", "deleteAccount", "btnSubscribe2", "share_sheet", "Delete note", "Buy 3 coins"] {
            XCTAssertFalse(TakePlanner.isSafe(name), name)
        }
        for name in ["addButton", "Reorder", "tab_home", "iPhone", "2 Down, letter 3 of 5", "Morning run"] {
            XCTAssertTrue(TakePlanner.isSafe(name), name)
        }
        let notes = SimulatorTree(app: "com.example.notes", size: .zero, elements: [
            e("Delete note", traits: button, 0.1, 0.2), e(nil, traits: button, 0.1, 0.4, id: "postComment"), e("Title", traits: button, 0.1, 0.6)])
        XCTAssertNotNil(TakeBrain.refusal(of: .type(1, text: "hello", submit: false), on: notes))
        XCTAssertNotNil(TakeBrain.refusal(of: .type(2, text: "hello", submit: true), on: notes))
        XCTAssertNil(TakeBrain.refusal(of: .type(3, text: "hello", submit: false), on: notes))
        // A screen whose words sell something takes no tap by place.
        let shop = SimulatorTree(app: "com.example.game", size: .zero, elements: [e("Start your free trial", traits: text, 0.1, 0.1)])
        XCTAssertNotNil(TakeBrain.refusal(of: .tapAt(x: 0.5, y: 0.6, what: "Play"), on: shop))
    }

    func testATapByPlaceIsAllowedByWhatThePictureShowsThere() throws {
        // A drawn screen: "Play" in the middle, "Buy coins" lower down. Whatever the tap is said
        // to be on, it's the words read at the spot that decide.
        func screen(_ words: [(String, CGFloat)]) throws -> Data {
            let w = 600, h = 1300
            let context = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(CGColor(gray: 0.96, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: w, height: h))
            let font = CTFontCreateWithName("Helvetica" as CFString, 44, nil)
            for (text, top) in words {
                let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                    kCTFontAttributeName as NSAttributedString.Key: font,
                    kCTForegroundColorAttributeName as NSAttributedString.Key: CGColor(gray: 0.1, alpha: 1),
                ]))
                context.textPosition = CGPoint(x: 200, y: CGFloat(h) - top - 44)
                CTLineDraw(line, context)
            }
            let data = NSMutableData()
            let out = try XCTUnwrap(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
            CGImageDestinationAddImage(out, try XCTUnwrap(context.makeImage()), nil)
            XCTAssertTrue(CGImageDestinationFinalize(out))
            return data as Data
        }
        let menu = try screen([("Play", 500), ("Buy coins", 900)])
        XCTAssertNil(TakeBrain.spotRefusal(x: 0.42, y: 0.40, picture: menu, drawn: true))
        XCTAssertNotNil(TakeBrain.spotRefusal(x: 0.45, y: 0.71, picture: menu, drawn: true))
        // Nothing drawn with words there (an orb): allowed on a screen drawn without names.
        XCTAssertNil(TakeBrain.spotRefusal(x: 0.5, y: 0.1, picture: menu, drawn: true))
        // In an app whose controls have names, a wordless spot (an icon: a bin, a share button)
        // isn't tapped: nothing says what it does. Words that may be tapped still are, and
        // those that may not still aren't.
        XCTAssertNotNil(TakeBrain.spotRefusal(x: 0.5, y: 0.1, picture: menu, drawn: false))
        XCTAssertNil(TakeBrain.spotRefusal(x: 0.42, y: 0.40, picture: menu, drawn: false))
        XCTAssertNotNil(TakeBrain.spotRefusal(x: 0.45, y: 0.71, picture: menu, drawn: false))
        // A paywall anywhere on the picture, or no picture: no tap by place.
        let paywall = try screen([("Play", 500), ("Start your free trial", 900)])
        XCTAssertNotNil(TakeBrain.spotRefusal(x: 0.42, y: 0.40, picture: paywall, drawn: true))
        XCTAssertNotNil(TakeBrain.spotRefusal(x: 0.5, y: 0.5, picture: Data(), drawn: true))
    }

    func testATapByPlaceIsJudgedByThePicture() throws {
        func screen(_ draw: (CGContext) -> Void) throws -> Data {
            let context = try XCTUnwrap(CGContext(data: nil, width: 240, height: 480, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(CGColor(gray: 0.1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 240, height: 480))
            draw(context)
            let data = NSMutableData()
            let out = try XCTUnwrap(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
            CGImageDestinationAddImage(out, try XCTUnwrap(context.makeImage()), nil)
            XCTAssertTrue(CGImageDestinationFinalize(out))
            return data as Data
        }
        let menu = try screen { $0.setFillColor(CGColor(gray: 1, alpha: 1)); $0.fill(CGRect(x: 70, y: 200, width: 100, height: 40)) }
        let game = try screen { $0.setFillColor(CGColor(gray: 0.9, alpha: 1)); $0.fill(CGRect(x: 20, y: 60, width: 200, height: 300)) }
        // Only the clock (the top of the picture; a context's origin is its bottom) ticking over.
        let later = try screen { $0.setFillColor(CGColor(gray: 1, alpha: 1)); $0.fill(CGRect(x: 70, y: 200, width: 100, height: 40)); $0.fill(CGRect(x: 20, y: 462, width: 40, height: 12)) }
        // One small thing gone from the screen (an orb caught) is a change too.
        let orb = try screen { $0.setFillColor(CGColor(gray: 1, alpha: 1)); $0.fill(CGRect(x: 70, y: 200, width: 100, height: 40)); $0.fillEllipse(in: CGRect(x: 30, y: 300, width: 36, height: 36)) }
        XCTAssertTrue(TakeBrain.differ(menu, orb))
        XCTAssertTrue(TakeBrain.differ(menu, game))
        XCTAssertFalse(TakeBrain.differ(menu, menu))
        XCTAssertFalse(TakeBrain.differ(menu, later))
        XCTAssertFalse(TakeBrain.differ(menu, Data()))
    }

    func testATapOrbitoMadeIsNamedAsTheAppNamesIt() {
        XCTAssertEqual(TapTargets.calloutName("Start Puzzle"), "Start Puzzle")
        XCTAssertEqual(TapTargets.calloutName("Ask about Scripture, Bring your questions to the Word"), "Ask about Scripture")
        XCTAssertEqual(TapTargets.calloutName("Genesis, 50"), "Genesis")
        // A sentence, a programmer's name, a number: no name for a callout.
        XCTAssertNil(TapTargets.calloutName("Jeremiah 29 verse 11 for I know the thoughts that I think toward you"))
        XCTAssertNil(TapTargets.calloutName("addButton"))
        XCTAssertNil(TapTargets.calloutName("tab_home"))
        XCTAssertNil(TapTargets.calloutName("40"))
        XCTAssertNil(TapTargets.calloutName(nil))
        let controls = [KnownControl(point: CGPoint(x: 0.5, y: 0.9), rect: CGRect(x: 0.4, y: 0.88, width: 0.2, height: 0.05), label: "Bible"),
                        KnownControl(point: CGPoint(x: 0.2, y: 0.3), rect: CGRect(x: 0.1, y: 0.28, width: 0.2, height: 0.04), label: "Search")]
        XCTAssertEqual(TapTargets.known(at: CGPoint(x: 0.502, y: 0.899), among: controls)?.label, "Bible")
        XCTAssertNil(TapTargets.known(at: CGPoint(x: 0.6, y: 0.9), among: controls))
    }

    func testAShopsPricesArentAPaywall() {
        let shop = SimulatorTree(app: "com.example.shop", size: .zero, elements: [e("Oat milk", traits: text, 0.05, 0.2), e("$3.49", traits: text, 0.7, 0.2)])
        let wall = SimulatorTree(app: "com.example.game", size: .zero, elements: [e("Try 7 days free, then $4.99/week", traits: text, 0.05, 0.2), e("Restore Purchases", traits: button, 0.3, 0.9)])
        XCTAssertTrue(TakePlanner.sells(shop))
        XCTAssertFalse(TakePlanner.paywall(shop))
        XCTAssertTrue(TakePlanner.paywall(wall))
    }
}
