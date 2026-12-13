import XCTest
@testable import AnimatorKit

final class SimulatorHandsTests: XCTestCase {
    private let listed = Data("""
    {"result":{"displays":[
      {"displayId":1,"uniqueId":"COVER","backlightState":"activeOn","nativeSize":[1206,2622],"type":{"integrated":{}}},
      {"displayId":3,"uniqueId":"INNER","backlightState":"off","nativeSize":[2006,2852],"type":{"integrated":{}}},
      {"displayId":7,"uniqueId":"TV","backlightState":"activeOn","nativeSize":[3840,2160],"type":{"external":{}}}
    ]}}
    """.utf8)

    func testAFoldablesScreensAreItsOwnAndTheLargerIsTheInner() {
        let screens = SimulatorHands.screens(listedIn: listed, duo: true)
        XCTAssertEqual(screens, [SimulatorScreen(id: "1", unique: "COVER", lit: true, inner: false),
                                 SimulatorScreen(id: "3", unique: "INNER", lit: false, inner: true)])
        // A phone that doesn't fold has no inner screen, whatever it lists.
        XCTAssertFalse(SimulatorHands.screens(listedIn: listed, duo: false).contains(where: \.inner))
    }

    func testATouchIsAskedForWhereThePanelHasIt() {
        let cover = SimulatorScreen(id: "1", unique: "COVER", lit: true, inner: false)
        let inner = SimulatorScreen(id: "3", unique: "INNER", lit: true, inner: true)
        XCTAssertEqual(SimulatorHands.line(.tap(x: 0.25, y: 0.8), on: cover), "tap COVER 0.2500 0.8000")
        // The inner panel lies on its side, its top along the left edge: the picture's top
        // right is the panel's top left.
        XCTAssertEqual(SimulatorHands.line(.tap(x: 1, y: 0), on: inner), "tap INNER 0.0000 0.0000")
        XCTAssertEqual(SimulatorHands.line(.tap(x: 0.5, y: 0.857), on: inner), "tap INNER 0.8570 0.5000")
        XCTAssertEqual(SimulatorHands.line(.swipe(x1: 0.5, y1: 0.8, x2: 0.5, y2: 0.2, seconds: 0.45, flick: true), on: cover),
                       "swipe COVER 0.5000 0.8000 0.5000 0.2000 0.450 flick")
        // Off the screen is its edge.
        XCTAssertEqual(SimulatorHands.line(.hold(x: 1.4, y: -1, seconds: 0.8), on: cover), "hold COVER 1.0000 0.0000 0.800")
    }

    func testAScreenThatsOffShowsNothing() throws {
        func png(_ gray: CGFloat, dot: Bool) throws -> Data {
            let context = try XCTUnwrap(CGContext(data: nil, width: 200, height: 400, bitsPerComponent: 8, bytesPerRow: 0,
                                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.setFillColor(gray: gray, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: 200, height: 400))
            if dot {
                context.setFillColor(gray: 1, alpha: 1)
                context.fill(CGRect(x: 80, y: 180, width: 40, height: 40))
            }
            let data = NSMutableData()
            let to = try XCTUnwrap(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
            CGImageDestinationAddImage(to, try XCTUnwrap(context.makeImage()), nil)
            XCTAssertTrue(CGImageDestinationFinalize(to))
            return data as Data
        }
        XCTAssertFalse(SimulatorHands.showsSomething(try png(0, dot: false)))
        // A dark app is still on.
        XCTAssertTrue(SimulatorHands.showsSomething(try png(0, dot: true)))
        XCTAssertTrue(SimulatorHands.showsSomething(try png(0.9, dot: false)))
        XCTAssertFalse(SimulatorHands.showsSomething(Data()))
    }

    func testTextIsTypedOnlyIfAKeyboardHasAllOfIt() {
        XCTAssertNil(SimulatorHands.untypeable(in: "Hello, Bezelcut 27!\n"))
        XCTAssertEqual(SimulatorHands.untypeable(in: "café"), "é")
        XCTAssertEqual(SimulatorHands.line(typing: "Hi there", apart: 0.06), "type SGkgdGhlcmU= 0.060")
        XCTAssertNil(SimulatorHands.line(typing: "🙂", apart: 0.06))
        XCTAssertNil(SimulatorHands.line(typing: "", apart: 0.06))
    }

    func testASwipesPathEndsWhereItsAskedAndEasesToAStop() {
        let path = SimulatorGesture.swipe(x1: 0.5, y1: 0.8, x2: 0.5, y2: 0.2, seconds: 0.5, flick: false).path
        XCTAssertEqual(path.first?.y ?? 0, 0.8, accuracy: 1e-9)
        XCTAssertEqual(path.last?.y ?? 0, 0.2, accuracy: 1e-9)
        XCTAssertEqual(path.last?.after ?? 0, 0.5, accuracy: 1e-9)
        // Slower over its last step than over its middle.
        let n = path.count
        XCTAssertLessThan(abs(path[n - 1].y - path[n - 2].y), abs(path[n / 2].y - path[n / 2 - 1].y))
        XCTAssertEqual(SimulatorGesture.tap(x: 0.1, y: 0.2).path.count, 2)
    }

    func testATreeIsReadWithEachElementsRoleAndPlace() throws {
        let json = Data("""
        {"app":"com.example.walk","width":402,"height":874,"elements":[
          {"label":"Start walk","traits":8589934593,"frame":[0.1,0.8,0.8,0.06]},
          {"label":"Journal","traits":8589934601,"frame":[0.75,0.9,0.25,0.08]},
          {"label":"Today","traits":65600,"frame":[0.05,0.1,0.5,0.05]},
          {"label":"Search","value":"park","traits":1024,"frame":[0.05,0.2,0.9,0.05]},
          {"label":"Locked","traits":257,"frame":[0,0,0.1,0.1]}]}
        """.utf8)
        let tree = try XCTUnwrap(SimulatorTree(json: json))
        XCTAssertEqual(tree.app, "com.example.walk")
        XCTAssertEqual(tree.size, CGSize(width: 402, height: 874))
        XCTAssertEqual(tree.elements.map(\.role), ["button", "button", "header", "field", "button"])
        XCTAssertEqual(tree.elements[0].center.y, 0.83, accuracy: 1e-9)
        XCTAssertTrue(tree.elements[1].isSelected)
        XCTAssertEqual(tree.elements[3].value, "park")
        XCTAssertEqual(tree.elements.map(\.isTappable), [true, true, false, true, false])
        XCTAssertNil(SimulatorTree(json: Data("{}".utf8)))
    }
}

final class SimulatorAppsTests: XCTestCase {
    func testRunningAppsAreReadFromLaunchd() {
        let listed = """
        PID\tStatus\tLabel
        4021\t0\tUIKitApplication:app.unwalked.ios[8d1c][rb-legacy]
        -\t0\tcom.apple.backboardd
        3990\t0\tUIKitApplication:com.apple.springboard[1a2b][rb-legacy]
        """
        XCTAssertEqual(SimulatorApps.runningIDs(listed: listed), ["app.unwalked.ios", "com.apple.springboard"])
    }

    func testTheSchemeBuiltIsTheProjectsOwnElseItsFirstApp() {
        func listed(_ schemes: [String]) -> Data {
            try! JSONSerialization.data(withJSONObject: ["project": ["name": "Unwalked", "schemes": schemes]])
        }
        XCTAssertEqual(SimulatorApps.defaultScheme(listed: listed(["UnwalkedWidgets", "Unwalked", "UnwalkedTests"]), named: "Unwalked"), "Unwalked")
        XCTAssertEqual(SimulatorApps.defaultScheme(listed: listed(["AppTests", "WalkWidget", "Walk"]), named: "Unwalked"), "Walk")
        let workspace = try! JSONSerialization.data(withJSONObject: ["workspace": ["name": "W", "schemes": ["Pods-App", "App"]]])
        XCTAssertEqual(SimulatorApps.defaultScheme(listed: workspace, named: "App"), "App")
        XCTAssertNil(SimulatorApps.defaultScheme(listed: Data("{}".utf8), named: "X"))
    }
}
