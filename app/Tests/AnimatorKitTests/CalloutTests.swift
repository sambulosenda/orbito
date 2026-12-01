@testable import AnimatorKit
import CoreGraphics
import XCTest

final class CalloutTests: XCTestCase {
    private func target(_ t: Double, _ text: String?, y: CGFloat = 0.4) -> TapTarget {
        TapTarget(sourceTime: t, point: CGPoint(x: 0.5, y: y), rect: CGRect(x: 0.05, y: y - 0.02, width: 0.9, height: 0.05), text: text)
    }

    /// Each leads up to its tap, long enough to read, and leaves just after it; a tap too soon
    /// after the last is left out; an icon without words gets the outline alone.
    func testCalloutsLeadUpToEachTapAndLeaveAsItHappens() {
        let made = CalloutRenderer.fromTaps([(4.0, target(4, "General >")), (4.3, target(4.3, "Too soon")),
                                             (9.0, target(9, nil)), (2.0, target(2, "Privacy & Security"))], length: 12)
        XCTAssertEqual(made.map(\.text), ["Privacy & Security", "General", ""])
        XCTAssertEqual(made.map(\.style), [.label, .label, .outline])
        for (c, tap) in zip(made, [2.0, 4.0, 9.0]) {
            XCTAssertLessThan(c.start, tap - 1.0, "\(c.text) leads up to its tap")
            XCTAssertEqual(c.end, tap + 0.3, accuracy: 1e-9, "\(c.text) leaves as it happens")
        }
        // The second starts once the first has gone.
        XCTAssertGreaterThanOrEqual(made[1].start, made[0].end + 0.04)
    }

    func testControlWordsReadAsAShortLabel() {
        XCTAssertEqual(Callout.label(from: "  Wallpaper  › "), "Wallpaper")
        XCTAssertEqual(Callout.label(from: "Sign out..."), "Sign out")
        XCTAssertNil(Callout.label(from: " > "))
        let long = Callout.label(from: "Manage your overall setup and preferences for this device")
        XCTAssertTrue(long?.hasSuffix("…") == true && long!.count <= 29, long ?? "")
    }

    /// A project file's callout with a control off the screen, or nonsense times, is brought
    /// back to something that can be drawn; missing settings take their defaults.
    func testACalloutReadFromAFileIsKeptSane() throws {
        let json = #"{"text": "Save", "rect": [[1.4, -0.2], [0.5, 0.1]], "start": -3, "duration": 900}"#
        let c = try JSONDecoder().decode(Callout.self, from: Data(json.utf8))
        XCTAssertTrue(CGRect(x: 0, y: 0, width: 1, height: 1).contains(c.rect), "\(c.rect)")
        XCTAssertGreaterThan(c.rect.width, 0)
        XCTAssertEqual(c.start, 0)
        XCTAssertEqual(c.duration, 60)
        XCTAssertEqual(c.style, .label)
        XCTAssertEqual(c.side, .auto)
        let back = try JSONDecoder().decode(Callout.self, from: JSONEncoder().encode(c))
        XCTAssertEqual(back, c)
    }

    /// A labelled callout is its label (kept in frame, pinned beside the screen), the line to it
    /// and the dot it starts from, all pinned to the screen; an outline alone draws nothing over
    /// the frame. Each rings its control on the screen, a spotlight dimming the rest.
    func testCalloutsPinTheirLabelLineAndDotToTheScreen() {
        var right = Callout(text: "General", rect: CGRect(x: 0.6, y: 0.3, width: 0.3, height: 0.05), start: 1, duration: 2)
        right.style = .spotlight
        let ring = Callout(text: "", rect: CGRect(x: 0.1, y: 0.6, width: 0.2, height: 0.05), start: 4, duration: 1, style: .outline)
        let layers = CalloutRenderer.layers([right, ring], frame: CGSize(width: 1920, height: 1080), lead: 0.5,
                                            screenAspect: 0.46, firstIndex: 3)
        XCTAssertEqual(layers.count, 3)
        let (label, line, dot) = (layers[0], layers[1], layers[2])
        XCTAssertTrue(label.keepInFrame)
        XCTAssertNil(label.lineTo)
        XCTAssertEqual(line.lineTo, 3, "the line leads to the label, by its place in the whole list")
        // The label beside the screen's right edge, level with the control; the line and dot on
        // the control's right edge.
        XCTAssertGreaterThan(label.anchor?[0] ?? 0, 1)
        XCTAssertEqual(label.anchor?[1] ?? 0, 0.325, accuracy: 1e-5)
        XCTAssertGreaterThan(label.x, 0, "its near edge at the pin")
        XCTAssertEqual(line.anchor ?? [], dot.anchor ?? [])
        XCTAssertGreaterThan(line.anchor?[0] ?? 0, 0.9)
        XCTAssertLessThan(line.anchor?[0] ?? 1, 0.95)
        // Timed from the video's start in the output: the label arrives after the line.
        XCTAssertEqual(line.start, 1.5 + 0.12, accuracy: 1e-9)
        XCTAssertGreaterThan(label.start, line.start)
        XCTAssertEqual(label.end, 3.5, accuracy: 1e-9)

        let lit = CalloutRenderer.highlights([right, ring], lead: 0.5)
        XCTAssertEqual(lit.count, 2)
        XCTAssertGreaterThan(lit[0].dim, 0.3)
        XCTAssertEqual(lit[1].dim, 0)
        XCTAssertEqual(lit[1].start, 4.5, accuracy: 1e-9)
        XCTAssertEqual(lit[1].x, 0.1, accuracy: 1e-6)
    }

    /// A list row as wide as the screen is ringed just inside the screen's edges (its outline
    /// would otherwise run off the glass), and its line leaves from there.
    func testAFullWidthRowIsRingedInsideTheScreen() {
        let row = Callout(text: "General", rect: CGRect(x: 0, y: 0.34, width: 1, height: 0.04), start: 0, duration: 2)
        let lit = CalloutRenderer.highlights([row], lead: 0, screenAspect: 0.46)[0]
        XCTAssertGreaterThan(lit.x, 0.02)
        XCTAssertLessThan(lit.x + lit.w, 0.98)
        XCTAssertEqual(lit.y, 0.34, accuracy: 1e-6, "rows well inside the screen keep their height")
        var right = row
        right.side = .right
        let line = CalloutRenderer.layers([right], frame: CGSize(width: 1920, height: 1080), lead: 0, screenAspect: 0.46, firstIndex: 0)[1]
        XCTAssertLessThan(line.anchor?[0] ?? 1, 1, "the line leaves from on the screen")
    }

    /// Auto puts a label on the side the control is nearer; on a wide screen, above or below.
    func testAutoPicksTheSideTheControlIsNearer() {
        var c = Callout()
        c.rect = CGRect(x: 0.05, y: 0.7, width: 0.2, height: 0.05)
        XCTAssertEqual(c.resolvedSide(screenAspect: 0.46), .left)
        XCTAssertEqual(c.resolvedSide(screenAspect: 1.6), .below)
        c.rect.origin.x = 0.7
        c.rect.origin.y = 0.1
        XCTAssertEqual(c.resolvedSide(screenAspect: 0.46), .right)
        XCTAssertEqual(c.resolvedSide(screenAspect: 1.6), .above)
        c.side = .left
        XCTAssertEqual(c.resolvedSide(screenAspect: 1.6), .left)
    }

    /// A phone held straight on in the middle of a 16:9 frame, every quarter second.
    private func phone(until end: Double) -> [DeviceSample] {
        stride(from: 0.0, through: end, by: 0.25).map {
            DeviceSample(time: $0, screen: CGRect(x: 0.4, y: 0.1, width: 0.2, height: 0.8),
                         body: CGRect(x: 0.39, y: 0.09, width: 0.22, height: 0.82))
        }
    }

    private func input(_ callouts: [Callout], titles: [Title] = [], taps: [Double] = []) -> ReviewInput {
        var i = ReviewInput(aspect: .landscape, timing: CardSettings().timing(content: 10))
        i.callouts = callouts
        i.titles = titles
        i.taps = taps
        i.screenAspect = 0.46
        i.device[.landscape] = phone(until: 10)
        return i
    }

    /// One left up long after its tap is ended just after it; one too short to read is started
    /// earlier, never into the one before.
    func testReviewEndsACalloutAtItsTapAndGivesOneTimeToBeRead() {
        let late = Callout(text: "General", rect: CGRect(x: 0.1, y: 0.3, width: 0.3, height: 0.05), start: 1, duration: 4)
        let quick = Callout(text: "Privacy & Security", rect: CGRect(x: 0.1, y: 0.5, width: 0.3, height: 0.05), start: 5.6, duration: 0.8)
        let issues = Review.check(input([late, quick], taps: [2.5, 6.3]))
        XCTAssertEqual(Set(issues.filter { $0.kind == .calloutAfterTap }.map(\.target)), [.callout(late.id)])
        XCTAssertEqual(Set(issues.filter { $0.kind == .calloutBrief }.map(\.target)), [.callout(quick.id)])
        let fix = Review.fixCallouts(input([late, quick], taps: [2.5, 6.3]))
        XCTAssertEqual(fix.ended, 1)
        XCTAssertEqual(fix.lengthened, 1)
        XCTAssertEqual(fix.callouts[0].end, 2.8, accuracy: 1e-9)
        XCTAssertGreaterThanOrEqual(fix.callouts[1].start, fix.callouts[0].end)
        XCTAssertEqual(fix.callouts[1].end, quick.end, accuracy: 1e-9, "it still leaves when it did")
        XCTAssertTrue(Review.check(input(fix.callouts, taps: [2.5, 6.3])).filter { $0.kind == .calloutAfterTap || $0.kind == .calloutBrief }.isEmpty)
    }

    /// A label landing on a title beside the device is reported, and moved to the other side.
    func testALabelOverATitleMovesToTheOtherSide() {
        let c = Callout(text: "General", rect: CGRect(x: 0.6, y: 0.3, width: 0.3, height: 0.05), start: 1, duration: 3)
        var t = Title()
        t.text = "Ship faster"
        t.x = 0.73
        t.y = 0.36
        t.start = 0.5
        t.duration = 4
        guard let label = CalloutRenderer.labelRect(c, frame: CGSize(width: 1920, height: 1080),
                                                    screenCorners: phone(until: 0)[0].screen, screenAspect: 0.46) else {
            return XCTFail("no label")
        }
        XCTAssertGreaterThan(label.minX, 0.6, "right of the phone: \(label)")
        XCTAssertEqual(label.midY, 0.1 + 0.8 * 0.325, accuracy: 0.01, "level with the control")
        let issues = Review.check(input([c], titles: [t]))
        XCTAssertEqual(issues.filter { $0.kind == .calloutOverTitle }.map(\.target), [.callout(c.id)])
        let fix = Review.fixCallouts(input([c], titles: [t]))
        XCTAssertEqual(fix.moved, 1)
        XCTAssertEqual(fix.callouts[0].side, .left)
        XCTAssertTrue(Review.check(input(fix.callouts, titles: [t])).filter { $0.kind == .calloutOverTitle }.isEmpty)
    }

    /// The key callouts of many: labelled ones first, the first and last always, spread between.
    func testTheKeyCalloutsAreSpreadOverTheVideo() {
        let many = (0..<7).map { k in
            Callout(text: k == 3 ? "" : "Step \(k)", rect: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.05),
                    start: Double(k) * 2, duration: 1.5, style: k == 3 ? .outline : .label)
        }
        let three = CalloutRenderer.key(many, count: 3)
        XCTAssertEqual(three.map(\.text), ["Step 0", "Step 4", "Step 6"])
        XCTAssertEqual(CalloutRenderer.key(many, count: .max).count, 7, "every step, an icon's outline included")
        XCTAssertEqual(CalloutRenderer.key(Array(many.prefix(2)), count: 3).count, 2)
        XCTAssertTrue(CalloutRenderer.key(many, count: 0).isEmpty)
    }

    /// A phone at the frame's right edge leaves no room for a label on its right: it would slide
    /// over the screen. Reported, and moved to the left, where there's room.
    func testALabelWithNoRoomBesideTheDeviceMovesToWhereThereIs() {
        let c = Callout(text: "Manage your overall setup", rect: CGRect(x: 0.6, y: 0.3, width: 0.3, height: 0.05), start: 1, duration: 3)
        var i = input([c])
        i.device[.landscape] = stride(from: 0.0, through: 10, by: 0.25).map {
            DeviceSample(time: $0, screen: CGRect(x: 0.76, y: 0.1, width: 0.2, height: 0.8),
                         body: CGRect(x: 0.75, y: 0.09, width: 0.22, height: 0.82))
        }
        XCTAssertEqual(Review.check(i).filter { $0.kind == .calloutOnDevice }.map(\.target), [.callout(c.id)])
        let fix = Review.fixCallouts(i)
        XCTAssertEqual(fix.moved, 1)
        XCTAssertEqual(fix.callouts[0].side, .left)
        i.callouts = fix.callouts
        XCTAssertTrue(Review.check(i).filter { $0.kind == .calloutOnDevice }.isEmpty)
    }
}
