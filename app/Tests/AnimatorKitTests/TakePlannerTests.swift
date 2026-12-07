import XCTest
@testable import AnimatorKit

final class TakePlannerTests: XCTestCase {
    private func el(_ label: String, _ traits: UInt64, _ x: Double, _ y: Double, _ w: Double, _ h: Double, value: String? = nil) -> SimulatorTree.Element {
        SimulatorTree.Element(label: label, value: value, id: nil, traits: traits, frame: CGRect(x: x, y: y, width: w, height: h))
    }
    private let button: UInt64 = 1, header: UInt64 = 65536, text: UInt64 = 64, selected: UInt64 = 8

    private var walkHome: SimulatorTree {
        SimulatorTree(app: "com.unwalked.app", size: CGSize(width: 402, height: 874), elements: [
            el("Settings", button, 0.85, 0.076, 0.11, 0.05),
            el("Every street here is unwalked", header, 0.05, 0.614, 0.73, 0.03),
            el("Your first loop starts from where you are now.", text, 0.05, 0.649, 0.77, 0.02),
            el("Decrement", button, 0.68, 0.70, 0.12, 0.05),
            el("40", button, 0.28, 0.79, 0.2, 0.05),
            el("Find my first loop", button, 0.05, 0.87, 0.9, 0.06),
            el("Deals", button, 0, 0.88, 0.25, 0.08), el("Map", button | selected, 0.25, 0.88, 0.25, 0.08),
            el("Journal", button, 0.5, 0.88, 0.25, 0.08), el("Profile", button, 0.75, 0.88, 0.25, 0.08),
        ])
    }

    func testAPermissionAlertIsAnsweredAllowWhileUsingTheApp() {
        let alert = SimulatorTree(app: "com.apple.springboard", size: .zero, elements: [
            el("Allow “Unwalked” to use your location?", text, 0.1, 0.4, 0.8, 0.05),
            el("Allow Once", button, 0.1, 0.55, 0.8, 0.05),
            el("Allow While Using App", button, 0.1, 0.6, 0.8, 0.05),
            el("Don’t Allow", button, 0.1, 0.65, 0.8, 0.05),
        ])
        XCTAssertEqual(TakePlanner.allowButton(in: alert)?.label, "Allow While Using App")
        XCTAssertNil(TakePlanner.allowButton(in: walkHome))
    }

    func testAScreenStillLoadingIsWaitedFor() {
        let finding = SimulatorTree(app: "com.unwalked.app", size: .zero, elements: [
            el("Finding loops…", header, 0.05, 0.5, 0.4, 0.03),
            el("Start walk", button | 256, 0.05, 0.858, 0.9, 0.064),
        ])
        XCTAssertTrue(TakePlanner.isLoading(finding))
        XCTAssertFalse(TakePlanner.isLoading(walkHome))
    }

    func testAnErrorOrEmptyScreenIsNothingToShow() {
        let none = SimulatorTree(app: "com.unwalked.app", size: .zero, elements: [
            el("No loops yet", header, 0.05, 0.6, 0.4, 0.03),
            el("Couldn't find a walking loop from here. Try a different time.", text, 0.05, 0.65, 0.8, 0.04),
        ])
        XCTAssertTrue(TakePlanner.failed(none))
        XCTAssertFalse(TakePlanner.failed(walkHome))
    }

    func testAChoiceCanBeAListOfRoutesOneAboveAnother() {
        let loops = SimulatorTree(app: "com.unwalked.app", size: .zero, elements: [
            el("Powell St, 62 min · 4.9 km", button | selected, 0.05, 0.62, 0.9, 0.06),
            el("Pine St, 59 min", button, 0.05, 0.69, 0.9, 0.06),
            el("Powell St, 60 min", button, 0.05, 0.76, 0.9, 0.06),
            el("Go", button, 0.05, 0.86, 0.9, 0.065),
        ])
        XCTAssertEqual(TakePlanner.choice(in: loops)?.label, "Pine St, 59 min")
    }

    func testTrialsAndTheAppStoresSheetsAreNeverTapped() {
        for label in ["Try 7 days free", "Start free trial", "Go Premium", "Get Pro", "Unlock everything", "Save verse", "Like", "Follow"] {
            XCTAssertFalse(TakePlanner.isSafe(label), label)
        }
        XCTAssertTrue(TakePlanner.isSafe("Find my first loop"))
        let signIn = SimulatorTree(app: "com.apple.springboard", size: .zero, elements: [
            el("Sign in to Apple Account", header, 0.1, 0.3, 0.8, 0.05),
            el("Continue", button, 0.1, 0.6, 0.8, 0.06),
        ])
        XCTAssertTrue(TakePlanner.storeSheet(signIn))
        XCTAssertNil(TakePlanner.allowButton(in: signIn))
        let location = SimulatorTree(app: "com.apple.springboard", size: .zero, elements: [
            el("Allow “Unwalked” to use your location?", header, 0.1, 0.3, 0.8, 0.05),
            el("Allow While Using App", button, 0.1, 0.6, 0.8, 0.06),
        ])
        XCTAssertFalse(TakePlanner.storeSheet(location))
        let paywall = SimulatorTree(app: "com.example.game", size: .zero, elements: [
            el("Start free trial", button, 0.1, 0.8, 0.8, 0.06),
            el("Close and continue with the free puzzle", button, 0.85, 0.05, 0.1, 0.04),
        ])
        XCTAssertEqual(TakePlanner.onwardButton(in: paywall)?.label, "Close and continue with the free puzzle")
        XCTAssertEqual(TakePlanner.allowButton(in: location)?.label, "Allow While Using App")
    }

    func testAnAppDrawnOnItsSideIsNoticed() {
        let turned = SimulatorTree(app: "com.example.bible", size: CGSize(width: 402, height: 874), elements: [
            el("for by grace you have been saved through faith", text, 0, 0.112, 0.104, 0.699),
            el("Daily verse", text, 0.151, 0.124, 0.036, 0.074),
            el("BEREA", header, 0.859, 0.44, 0.054, 0.12),
            el("Settings", button, 0.844, 0.907, 0.089, 0.045),
        ])
        XCTAssertTrue(TakePlanner.isSideways(turned))
        let upright = SimulatorTree(app: "com.example.bible", size: CGSize(width: 402, height: 874), elements: [
            el("for by grace you have been saved through faith", text, 0.09, 0.456, 0.803, 0.097),
            el("Daily verse", text, 0.114, 0.418, 0.162, 0.016),
            el("BEREA", header, 0.369, 0.084, 0.261, 0.025),
        ])
        XCTAssertFalse(TakePlanner.isSideways(upright))
        XCTAssertFalse(TakePlanner.isSideways(walkHome))
    }

    func testTheTabBarIsTheRowOfButtonsAlongTheBottom() {
        XCTAssertEqual(TakePlanner.tabBar(in: walkHome).compactMap(\.label), ["Deals", "Map", "Journal", "Profile"])
        let noTabs = SimulatorTree(app: "a", size: .zero, elements: [el("Continue", button, 0.05, 0.88, 0.9, 0.06)])
        XCTAssertTrue(TakePlanner.tabBar(in: noTabs).isEmpty)
    }

    func testTheMainButtonIsTheWideCallToActionNotFurnitureOrATab() {
        XCTAssertEqual(TakePlanner.mainButton(in: walkHome)?.label, "Find my first loop")
        XCTAssertEqual(TakePlanner.mainButton(in: walkHome, tried: ["Find my first loop"])?.label, "40")
    }

    func testPurchasesDeletionsAndLeavingAreNeverTapped() {
        for label in ["Buy now", "Subscribe for $4.99", "Delete account", "Sign Out", "Start free trial", "£29.99/year", "Order"] {
            XCTAssertFalse(TakePlanner.isSafe(label), label)
        }
        for label in ["Find my first loop", "Reorder list", "Start walking", "Add a stop"] {
            XCTAssertTrue(TakePlanner.isSafe(label), label)
        }
    }

    func testOnboardingIsGotPastAndSignInIsAWall() {
        let welcome = SimulatorTree(app: "a", size: .zero, elements: [el("Welcome", header, 0.1, 0.3, 0.8, 0.05), el("Get Started", button, 0.05, 0.88, 0.9, 0.06)])
        XCTAssertEqual(TakePlanner.onwardButton(in: welcome)?.label, "Get Started")
        XCTAssertNil(TakePlanner.onwardButton(in: walkHome))
        XCTAssertNil(TakePlanner.wall(in: welcome, app: "a"))
        let signIn = SimulatorTree(app: "a", size: .zero, elements: [el("Email", 1 << 18, 0.1, 0.4, 0.8, 0.05), el("Password", 1 << 18, 0.1, 0.5, 0.8, 0.05), el("Log In", button, 0.1, 0.6, 0.8, 0.05)])
        XCTAssertEqual(TakePlanner.wall(in: signIn, app: "a"), .signIn)
        XCTAssertEqual(TakePlanner.wall(in: walkHome, app: "other"), .notInFront)
    }

    func testTheHeadlineIsTheFirstScreensOwnHeading() {
        XCTAssertEqual(TakePlanner.headline(in: walkHome), "Every street here is unwalked")
        let paywall = SimulatorTree(app: "a", size: .zero, elements: [el("Annual, £29.99/year", button, 0.1, 0.5, 0.8, 0.05)])
        XCTAssertTrue(TakePlanner.sells(paywall))
        XCTAssertFalse(TakePlanner.sells(walkHome))
    }

    func testAChoiceIsTheOptionAfterTheChosenOne() {
        let chips = SimulatorTree(app: "a", size: .zero, elements: [
            el("20 minutes", button, 0.05, 0.753, 0.211, 0.05), el("40 minutes", button | selected, 0.28, 0.753, 0.21, 0.05),
            el("60 minutes", button, 0.51, 0.753, 0.211, 0.05), el("90 minutes", button, 0.741, 0.753, 0.21, 0.05),
            el("Find my first loop", button, 0.05, 0.858, 0.9, 0.064),
        ])
        XCTAssertEqual(TakePlanner.choice(in: chips)?.label, "60 minutes")
        XCTAssertNil(TakePlanner.choice(in: walkHome), "a selected tab isn't a choice")
    }
}
