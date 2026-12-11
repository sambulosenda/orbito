@testable import AnimatorKit
import XCTest

/// Polish Whole Video's checks and fixes (Review.swift).
final class ReviewTests: XCTestCase {
    private func input(_ aspect: OutputAspect = .landscape, length: Double = 12) -> ReviewInput {
        // Where the screen is still isn't known unless a test says: no dead air or ending to check.
        ReviewInput(aspect: aspect, timing: CardTiming(content: length))
    }

    private func title(_ text: String, at start: Double, for duration: Double, y: Float = 0.13) -> Title {
        var t = Title()
        t.text = text
        t.start = start
        t.duration = duration
        t.y = y
        return t
    }

    // MARK: Dead air

    func testAStillStretchBetweenTapsIsDeadAirAndCutToASecond() {
        var i = input()
        i.taps = [1, 9]
        i.stills = [2.0...8.5]
        let gaps = Review.deadStretches(i)
        XCTAssertEqual(gaps.count, 1)
        XCTAssertEqual(gaps[0].lowerBound, 2.0, accuracy: 1e-9)
        XCTAssertEqual(gaps[0].upperBound, 8.5, accuracy: 1e-9)
        let cuts = Review.deadAirCuts(i)
        XCTAssertEqual(cuts.count, 1)
        // Half a second of the still is left on either side.
        XCTAssertEqual(cuts[0].lowerBound, 2.5, accuracy: 1e-9)
        XCTAssertEqual(cuts[0].upperBound, 8.0, accuracy: 1e-9)
    }

    /// A title over a still screen is being read, so only the time after reading it is dead.
    func testAFoldIsNotDeadAir() {
        // A foldable's inner screen holds still all the way through; it opens at 14 and shuts at 32.
        var i = input(length: 50)
        i.stills = [0.0...50.0]
        i.folds = [14.0...14.75, 32.0...32.75]
        let cuts = Review.deadAirCuts(i)
        XCTAssertFalse(cuts.isEmpty)
        for fold in i.folds {
            XCTAssertFalse(cuts.contains { $0.lowerBound < fold.upperBound + 0.9 && $0.upperBound > fold.lowerBound - 0.3 }, "\(cuts)")
        }
    }

    func testATitleIsReadBeforeTheStillCountsAsDead() {
        var i = input()
        i.taps = [1, 9]
        i.stills = [2.0...8.5]
        i.titles = [title("Track every run", at: 3, for: 5)]
        let gaps = Review.deadStretches(i)
        XCTAssertEqual(gaps.count, 1)
        XCTAssertEqual(gaps[0].lowerBound, 3 + Review.readingTime("Track every run") + 0.3, accuracy: 1e-9)
    }

    func testSpeechAndTheEndingAreNotDeadAir() {
        var i = input()
        i.stills = [0...12]
        i.entrance = false
        i.sounds = [0.5...7]
        // 7…9.4 is the only stretch before the ending's room, and it's 2.4 s.
        XCTAssertEqual(Review.deadStretches(i).count, 1)
        i.sounds = [0.5...8]
        XCTAssertTrue(Review.deadStretches(i).isEmpty)
    }

    func testWithoutKnowingWhereTheScreenIsStillThereIsNoDeadAir() {
        var i = input()
        i.stills = nil
        XCTAssertTrue(Review.deadStretches(i).isEmpty)
    }

    /// App Store previews can't be shorter than 15 s: the cuts stop at what that leaves.
    func testCutsStayWithinTheirBudget() {
        var i = input(length: 20)
        i.taps = [1, 9, 17]
        i.stills = [2.0...8.5, 10...16.5]
        let all = Review.deadAirCuts(i).reduce(0) { $0 + $1.upperBound - $1.lowerBound }
        XCTAssertEqual(all, 11, accuracy: 1e-6)
        let some = Review.deadAirCuts(i, budget: 5).reduce(0) { $0 + $1.upperBound - $1.lowerBound }
        XCTAssertEqual(some, 5, accuracy: 1e-6)
    }

    // MARK: The ending

    func testAnEndingThatCutsOffNeedsAHold() throws {
        var i = input()
        i.taps = [11.5]
        i.stills = nil
        let e = try XCTUnwrap(Review.ending(i))
        XCTAssertEqual(e.lastChange, 12.1, accuracy: 1e-9)
        XCTAssertEqual(e.shortfall, Review.finalHold + 0.1, accuracy: 1e-9)
        i.exit = true
        XCTAssertEqual(Review.ending(i)!.shortfall, Review.finalHold + Review.exitLength + 0.1, accuracy: 1e-9)
        i.taps = [8]
        XCTAssertEqual(Review.ending(i)!.shortfall, 0)
    }

    /// An outro over the app holds the last screen under its words: its time is the hold. One on
    /// its own background covers the result, so the video still needs one before it.
    func testAnOutroOverTheAppIsTheEndingsHold() throws {
        var i = ReviewInput(aspect: .landscape, timing: CardTiming(content: 12, outro: 2.5))
        i.taps = [11.5]
        XCTAssertEqual(Review.ending(i)!.shortfall, Review.finalHold + 0.1, accuracy: 1e-9)
        i.outroOverApp = true
        XCTAssertEqual(Review.ending(i)!.shortfall, max(0, Review.finalHold + 0.1 - (2.5 - CardTiming.outroOverlap)), accuracy: 1e-9)
        XCTAssertEqual(Review.ending(i)!.shortfall, 0)
    }

    /// A pause the video ends on, then the last frame held after it: one still stretch, so the
    /// hold counts toward the ending (it had looked like the screen changed where the hold began).
    func testAHeldLastFrameAfterAPauseCountsAsOneStill() throws {
        var i = input(length: 8.6)
        i.stills = [2...3, 6.6...8.2, 8.2...8.6]
        i.entrance = true
        let e = try XCTUnwrap(Review.ending(i))
        XCTAssertEqual(e.lastChange, 6.6, accuracy: 1e-9)
        XCTAssertEqual(e.shortfall, 0)
    }

    // MARK: Titles

    func testABriefTitleIsGivenItsReadingTime() {
        let t = title("Plan the week in one place", at: 2, for: 0.8)
        let fix = Review.fixTitles([t], aspect: .landscape, content: 12)
        XCTAssertEqual(fix.lengthened, 1)
        XCTAssertEqual(fix.titles[0].start, 2)
        XCTAssertEqual(fix.titles[0].duration, Review.readingTime(t.text), accuracy: 1e-9)
        XCTAssertTrue(Review.check({ var i = input(); i.titles = fix.titles; return i }()).filter { $0.kind == .titleBrief }.isEmpty)
    }

    /// No room after it (the video ends): it starts earlier instead.
    func testABriefTitleAtTheEndStartsEarlier() {
        let t = title("Plan the week in one place", at: 11.5, for: 0.5)
        let fixed = Review.fixTitles([t], aspect: .landscape, content: 12).titles[0]
        XCTAssertEqual(fixed.start + fixed.duration, 12, accuracy: 1e-9)
        XCTAssertEqual(fixed.duration, Review.readingTime(t.text), accuracy: 1e-9)
    }

    /// Two titles in the same place at once: the first leaves as the second arrives.
    func testOverlappingTitlesTakeTurns() {
        let a = title("Plan the week", at: 1, for: 5), b = title("Share it", at: 3, for: 3)
        var i = input()
        i.titles = [a, b]
        XCTAssertEqual(Review.check(i).filter { $0.kind == .titlesOverlap }.count, 1)
        let fix = Review.fixTitles([a, b], aspect: .landscape, content: 12)
        XCTAssertEqual(fix.titles[0].duration, 2, accuracy: 1e-9)
        i.titles = fix.titles
        XCTAssertTrue(Review.check(i).filter { $0.kind == .titlesOverlap }.isEmpty)
    }

    func testTitlesInDifferentPlacesCanShareTime() {
        var i = input()
        i.titles = [title("Plan the week", at: 1, for: 5, y: 0.13), title("Share it", at: 3, for: 3, y: 0.85)]
        XCTAssertTrue(Review.check(i).filter { $0.kind == .titlesOverlap }.isEmpty)
    }

    func testASmallTitleIsRaisedToTheSmallestThatReads() {
        var t = title("Plan the week", at: 1, for: 3)
        t.size = 0.02
        let fix = Review.fixTitles([t], aspect: .landscape, content: 12)
        XCTAssertEqual(fix.enlarged, 1)
        XCTAssertEqual(fix.titles[0].size, Review.titleFloor)
    }

    func testATitleUnderTheAppsButtonsIn916MovesClear() {
        let t = title("Plan the week", at: 1, for: 3, y: 0.9)
        var i = input(.portrait)
        i.titles = [t]
        XCTAssertEqual(Review.check(i).map(\.kind), [.titleCovered])
        let fix = Review.fixTitles([t], aspect: .portrait, content: 12)
        XCTAssertEqual(fix.moved, 1)
        let b = Review.bounds(fix.titles[0], aspect: .portrait)
        XCTAssertLessThanOrEqual(b.maxY, 1 - Review.socialBands.bottom)
        i.titles = fix.titles
        XCTAssertTrue(Review.check(i).isEmpty)
    }

    func testATitleOffTheSideComesIn() {
        var t = title("Plan the week", at: 1, for: 3)
        t.x = 0.98
        let fixed = Review.fixTitles([t], aspect: .landscape, content: 12).titles[0]
        XCTAssertLessThanOrEqual(Review.bounds(fixed, aspect: .landscape).maxX, Review.safeArea(.landscape).maxX + 0.001)
    }

    /// The default title, where a new one goes, is fine as it is in every shape.
    func testTheDefaultTitleNeedsNothing() {
        for a in OutputAspect.allCases {
            var i = input(a, length: 20)
            i.titles = [Title()]
            XCTAssertTrue(Review.check(i).isEmpty, "\(a): \(Review.check(i).map(\.message))")
        }
    }

    /// Titles in the 3D scene move with the camera: where they sit isn't checked.
    func testSceneTitlesAreNotPlaced() {
        var t = title("Plan the week", at: 1, for: 3, y: 0.98)
        t.depth = .scene
        var i = input(.portrait)
        i.titles = [t]
        XCTAssertTrue(Review.check(i).isEmpty)
        XCTAssertEqual(Review.fixTitles([t], aspect: .portrait, content: 12).titles[0].y, 0.98)
    }

    /// Another shape the video is exported in is checked too, and said by name.
    func testOtherShapesAreReportedNotMoved() {
        var i = input(.landscape)
        i.titles = [title("Plan the week", at: 1, for: 3, y: 0.84)]
        i.otherAspects = [.portrait]
        let issues = Review.check(i)
        XCTAssertEqual(issues.map(\.kind), [.titleCovered])
        XCTAssertEqual(issues[0].aspect, .portrait)
        XCTAssertTrue(issues[0].message.hasPrefix("Exported in 9:16"))
    }

    // MARK: The device

    /// The device held still from 0 to 12 s, every quarter second: this screen, in a body a
    /// little larger.
    private func device(_ screen: CGRect, from: Double = 0, to: Double = 12) -> [DeviceSample] {
        stride(from: from, through: to, by: 0.25).map {
            DeviceSample(time: $0, screen: screen, body: screen.insetBy(dx: -0.02, dy: -0.01))
        }
    }

    /// A screen whose top edge runs through the middle of title `t`.
    private func screen(topThrough t: Title) -> CGRect {
        let b = Review.bounds(t, aspect: .portrait)
        return CGRect(x: 0.2, y: b.midY, width: 0.6, height: 0.6)
    }

    func testATitleAcrossTheDevicesEdgeIsListed() {
        let t = title("Every setting, in one calm place", at: 1, for: 4, y: 0.3)
        var i = input(.portrait)
        i.titles = [t]
        i.device = [.portrait: device(screen(topThrough: t))]
        XCTAssertEqual(Review.check(i).map(\.kind), [.titleOnDevice])
        // Clear of it, or wholly over the screen, it's fine.
        i.device = [.portrait: device(CGRect(x: 0.2, y: 0.5, width: 0.6, height: 0.4))]
        XCTAssertTrue(Review.check(i).isEmpty)
        i.device = [.portrait: device(CGRect(x: 0.03, y: 0.15, width: 0.94, height: 0.6))]
        XCTAssertTrue(Review.check(i).isEmpty)
    }

    /// Behind the device, any of it the device covers is hidden.
    func testATitleBehindTheDeviceIsListedWhereverItCovers() {
        var t = title("Plan the week", at: 1, for: 4, y: 0.3)
        t.depth = .back
        var i = input(.portrait)
        i.titles = [t]
        i.device = [.portrait: device(CGRect(x: 0.05, y: 0.15, width: 0.9, height: 0.6))]
        XCTAssertEqual(Review.check(i).map(\.kind), [.titleOnDevice])
    }

    /// A headline behind the device that the device hides for half a second or more (the camera
    /// pushing in on it) is listed, though the device is clear of it most of the time; a moment
    /// isn't.
    func testAHeadlineHiddenBehindTheDeviceForHalfASecondIsListed() {
        var t = title("Plan the week", at: 0.5, for: 10, y: 0.17)
        t.depth = .back
        var i = input(.portrait)
        i.titles = [t]
        let clear = CGRect(x: 0.15, y: 0.3, width: 0.7, height: 0.6), close = CGRect(x: 0.05, y: 0.04, width: 0.9, height: 0.9)
        i.device = [.portrait: device(clear, from: 0, to: 4.75) + device(close, from: 5, to: 6.5) + device(clear, from: 6.75, to: 12)]
        XCTAssertEqual(Review.check(i).map(\.kind), [.titleOnDevice])
        i.device = [.portrait: device(clear, from: 0, to: 4.75) + device(close, from: 5, to: 5.25) + device(clear, from: 5.5, to: 12)]
        XCTAssertEqual(Review.check(i).map(\.kind), [.titleOnDevice], "two samples: about half a second")
        i.device = [.portrait: device(clear, from: 0, to: 4.75) + device(close, from: 5, to: 5) + device(clear, from: 5.25, to: 12)]
        XCTAssertTrue(Review.check(i).isEmpty, "one sample: a moment")
    }

    /// A headline behind the device that only a close-up hides is never brought in front of it
    /// (over the screen the close-up is there to show) nor sent to a corner the close-up crops: it
    /// stays where it stands, behind, and is listed, since the close-up is what's wrong.
    func testAHeadlineHiddenOnlyByACloseUpStaysBehindAndIsListed() {
        var t = title("Plan the week", at: 0.5, for: 10, y: 0.17)
        t.depth = .back
        let clear = CGRect(x: 0.15, y: 0.3, width: 0.7, height: 0.6), close = CGRect(x: 0.05, y: 0.04, width: 0.9, height: 0.9)
        let device = device(clear, from: 0, to: 4.75) + device(close, from: 5, to: 6) + device(clear, from: 6.25, to: 12)
        var placed = t
        let r = Review.place(&placed, aspect: .portrait, content: 12, device: device)
        XCTAssertFalse(r.cleared)
        XCTAssertEqual(placed, t)
        XCTAssertTrue(Review.onDevice(placed, aspect: .portrait, content: 12, device: device))
        var i = input(.portrait)
        i.titles = [placed]
        i.device = [.portrait: device]
        XCTAssertEqual(Review.check(i).map(\.kind), [.titleOnDevice])
    }

    /// The device passing over a title for a moment (a move, its entrance) isn't listed.
    func testADeviceCrossingBrieflyIsNotListed() {
        let t = title("Plan the week", at: 1, for: 4, y: 0.3)
        var i = input(.portrait)
        i.titles = [t]
        i.device = [.portrait: device(screen(topThrough: t), from: 1, to: 2) + device(CGRect(x: 0.2, y: 0.5, width: 0.6, height: 0.4), from: 2.25, to: 12)]
        XCTAssertTrue(Review.check(i).isEmpty)
    }

    /// A headline too wide for a tall frame goes on two lines at its size rather than shrinking,
    /// its words as they were.
    func testATooWideHeadlineGoesOnTwoLinesBeforeShrinking() {
        var t = title("Every run you take, at a glance", at: 1, for: 4, y: 0.3)
        t.size = 0.09
        // (Too wide on one line at that size.)
        XCTAssertGreaterThan(Review.bounds(t, aspect: .portrait).width, 0.86)
        let fixed = Review.fixTitles([t], aspect: .portrait, content: 12).titles[0]
        XCTAssertTrue(fixed.text.contains("\n"), fixed.text)
        XCTAssertEqual(fixed.text.replacingOccurrences(of: "\n", with: " "), t.text)
        XCTAssertEqual(fixed.size, t.size, accuracy: 0.001)
    }

    /// Moved out from under the apps' interface, a title would land across the device: it goes to
    /// the nearest spot clear of it instead (above it, a little smaller), and nothing's left to list.
    func testATitleIsMovedClearOfTheDevice() {
        let t = title("Every setting, in one calm place", at: 1, for: 4, y: 0.08)
        // Where it would go without the device.
        let free = Review.fixTitles([t], aspect: .portrait, content: 12).titles[0]
        XCTAssertNotEqual(free.y, t.y)
        let d = device(screen(topThrough: free))
        let fix = Review.fixTitles([t], aspect: .portrait, content: 12, device: d)
        // Moved out from under the band, it was never on the device: moved clear of the edges
        // (placed clear of the device too), not "moved off the device".
        XCTAssertEqual(fix.moved, 1)
        XCTAssertEqual(fix.cleared, 0)
        let b = Review.bounds(fix.titles[0], aspect: .portrait)
        XCTAssertGreaterThanOrEqual(b.minY, Review.socialBands.top)
        XCTAssertGreaterThanOrEqual(fix.titles[0].size, Review.titleFloor)
        var i = input(.portrait)
        i.titles = fix.titles
        i.device = [.portrait: d]
        XCTAssertTrue(Review.check(i).isEmpty, "\(Review.check(i).map(\.message))")
        // With room above the device as it is, it moves as it would without one.
        let low = CGRect(x: 0.2, y: Review.bounds(free, aspect: .portrait).maxY + 0.05, width: 0.6, height: 0.5)
        XCTAssertEqual(Review.fixTitles([t], aspect: .portrait, content: 12, device: device(low)).titles[0], free)
    }

    /// A title that is on the device is moved off it, and counted as that.
    func testATitleOnTheDeviceIsCountedAsMovedOffIt() {
        let t = title("Plan the week", at: 1, for: 4, y: 0.3)
        let d = device(screen(topThrough: t))
        let fix = Review.fixTitles([t], aspect: .portrait, content: 12, device: d)
        XCTAssertEqual(fix.cleared, 1)
        XCTAssertEqual(fix.clearedTitles, [t.id])
        XCTAssertEqual(fix.moved, 0)
        XCTAssertFalse(Review.onDevice(fix.titles[0], aspect: .portrait, content: 12, device: d))
    }

    /// With nowhere clear of the device, a title isn't moved onto it: it stays, and is listed.
    func testATitleIsNeverMovedOntoTheDevice() {
        let t = title("Every setting, in one calm place", at: 1, for: 4, y: 0.06)
        let d = device(CGRect(x: 0.03, y: 0.13, width: 0.94, height: 0.85))
        let fix = Review.fixTitles([t], aspect: .portrait, content: 12, device: d)
        XCTAssertEqual(fix.moved + fix.cleared, 0)
        XCTAssertEqual(fix.titles[0], t)
        var i = input(.portrait)
        i.titles = fix.titles
        i.device = [.portrait: d]
        XCTAssertEqual(Review.check(i).map(\.kind), [.titleCovered])
    }

    /// On a pill (or outlined), a title in front reads across the device's edge: it isn't listed.
    func testATitleOnAPillMayCrossTheDevice() {
        var t = title("Plan the week", at: 1, for: 4, y: 0.3)
        t.background = .pill
        var i = input(.portrait)
        i.titles = [t]
        i.device = [.portrait: device(screen(topThrough: t))]
        XCTAssertTrue(Review.check(i).isEmpty, "\(Review.check(i).map(\.message))")
        t.background = .none
        i.titles = [t]
        XCTAssertEqual(Review.check(i).map(\.kind), [.titleOnDevice])
    }

    /// Two in the same place that can't take turns (the first still being read when the second
    /// must go): the second goes to the nearest spot clear of the first.
    func testATitleThatCantWaitMovesClearOfTheOther() {
        let a = title("Plan the week in one place", at: 1, for: 10)
        let b = title("Share it with the team", at: 2, for: 3)
        let fix = Review.fixTitles([a, b], aspect: .landscape, content: 12)
        XCTAssertEqual(fix.titles[0], a)
        XCTAssertEqual(fix.titles[1].start, b.start)
        XCTAssertFalse(Review.overlapping(fix.titles[0], fix.titles[1], aspect: .landscape))
        XCTAssertEqual(fix.retimed, 1)
        var i = input(.landscape)
        i.titles = fix.titles
        XCTAssertTrue(Review.check(i).isEmpty, "\(Review.check(i).map(\.message))")
    }

    /// A turned device's box reaches past its corners: a title there, clear of the device itself,
    /// isn't on it.
    func testATitleBesideATurnedDevicesCornerIsClear() {
        let t = title("Plan the week", at: 1, for: 4, y: 0.2)
        let b = Review.bounds(t, aspect: .portrait)
        // A diamond whose box holds the title, its left corner just under it.
        let diamond = [CGPoint(x: 0.5, y: b.maxY + 0.02), CGPoint(x: 0.95, y: 0.55), CGPoint(x: 0.5, y: 0.95), CGPoint(x: 0.05, y: 0.55)]
        var i = input(.portrait)
        i.titles = [t]
        i.device = [.portrait: stride(from: 0, through: 12, by: 0.25).map { DeviceSample(time: $0, screen: diamond, body: diamond) }]
        XCTAssertTrue(Review.check(i).isEmpty)
        // Its top corner up through the title is on it.
        let raised = diamond.map { CGPoint(x: $0.x, y: $0.y - 0.1) }
        i.device = [.portrait: stride(from: 0, through: 12, by: 0.25).map { DeviceSample(time: $0, screen: raised, body: raised) }]
        XCTAssertEqual(Review.check(i).map(\.kind), [.titleOnDevice])
    }

    /// The camera zoomed in on the screen puts a title in front wholly over it, which is fine; one
    /// behind the device is hidden.
    func testZoomedInATitleInFrontIsOverTheScreenAndOneBehindIsHidden() {
        var t = title("Plan the week", at: 1, for: 4, y: 0.3)
        var i = input(.portrait)
        i.titles = [t]
        i.device = [.portrait: device(CGRect(x: -0.2, y: -0.2, width: 1.4, height: 1.4))]
        XCTAssertTrue(Review.check(i).isEmpty)
        t.depth = .back
        i.titles = [t]
        XCTAssertEqual(Review.check(i).map(\.kind), [.titleOnDevice])
    }

    // MARK: Cuts, the device's place and turn, typefaces

    /// Two clips: the recording's 0–3 s and 5–10 s (the 2 s between cut out).
    private func cutInput(gestures: [ClosedRange<Double>]) -> ReviewInput {
        var e = EditList(duration: 10)
        e.segments = [EditSegment(sourceStart: 0, sourceEnd: 3), EditSegment(sourceStart: 5, sourceEnd: 10)]
        var i = input(.landscape, length: 8)
        i.edits = e
        i.gestures = gestures
        return i
    }

    func testACutWhileAFingerIsDownIsListedAndTheTouchPutBack() {
        // A drag still going as the first clip ends, and a tap already down as the second starts.
        let i = cutInput(gestures: [2.8...3.4, 4.9...5.1])
        XCTAssertEqual(Review.check(i).map(\.kind), [.cutMidGesture])
        XCTAssertEqual(Review.check(i)[0].start, 3, accuracy: 1e-9)
        let fix = Review.fixGestureCuts(i, recordingLength: 10)
        XCTAssertEqual(fix?.fixed, 1)
        XCTAssertEqual(fix?.edits.segments[0].sourceEnd ?? 0, 3.65, accuracy: 1e-9)
        XCTAssertEqual(fix?.edits.segments[1].sourceStart ?? 0, 4.65, accuracy: 1e-9)
        var fixed = i
        fixed.edits = fix?.edits
        XCTAssertTrue(Review.check(fixed).isEmpty)
        // Touches clear of the cut are fine.
        XCTAssertTrue(Review.check(cutInput(gestures: [1...1.1, 6...6.1])).isEmpty)
    }

    /// A finger held down on a still screen is something happening, not dead air.
    func testALongPressIsNotDeadAir() {
        var i = input(.landscape, length: 12)
        i.stills = [1...9]
        XCTAssertFalse(Review.deadStretches(i).isEmpty)
        i.gestures = [1.5...8.5]
        XCTAssertTrue(Review.deadStretches(i).isEmpty)
    }

    private func sample(_ t: Double, body: CGRect) -> DeviceSample {
        DeviceSample(time: t, screen: body.insetBy(dx: 0.01, dy: 0.01), body: body)
    }

    func testADeviceRunningIntoTheFramesEdgeIsListed() {
        var i = input(.landscape)
        // A sliver off the right edge for the whole video.
        i.device = [.landscape: stride(from: 0, through: 12, by: 0.25).map { sample($0, body: CGRect(x: 0.6, y: 0.1, width: 0.42, height: 0.8)) }]
        XCTAssertEqual(Review.check(i).map(\.kind), [.deviceAtEdge])
        // Touching it.
        i.device = [.landscape: stride(from: 0, through: 12, by: 0.25).map { sample($0, body: CGRect(x: 0.6, y: 0.1, width: 0.398, height: 0.8)) }]
        XCTAssertEqual(Review.check(i).map(\.kind), [.deviceAtEdge])
        // Each side is judged on its own: cropped well past the bottom on purpose, but touching the
        // right edge, or grazing both sides (a close-up framed screen edge to edge), still reads as
        // a mistake.
        for body in [CGRect(x: 0.6, y: 0.4, width: 0.4, height: 0.8), CGRect(x: -0.01, y: 0.14, width: 1.02, height: 1.28)] {
            i.device = [.landscape: stride(from: 0, through: 12, by: 0.25).map { sample($0, body: body) }]
            XCTAssertEqual(Review.check(i).map(\.kind), [.deviceAtEdge], "\(body)")
        }
        // Clear of it; mostly off the frame (zoomed in, or cropped well past the edges on purpose);
        // grazing it for a moment.
        for body in [CGRect(x: 0.3, y: 0.1, width: 0.4, height: 0.8), CGRect(x: -0.3, y: -0.3, width: 1.6, height: 1.6),
                     CGRect(x: 0.7, y: 0.4, width: 0.4, height: 0.8)] {
            i.device = [.landscape: stride(from: 0, through: 12, by: 0.25).map { sample($0, body: body) }]
            XCTAssertTrue(Review.check(i).isEmpty, "\(body)")
        }
        i.device = [.landscape: stride(from: 0, through: 12, by: 0.25).map {
            sample($0, body: $0 >= 4 && $0 < 4.5 ? CGRect(x: 0.6, y: 0.1, width: 0.42, height: 0.8) : CGRect(x: 0.3, y: 0.1, width: 0.4, height: 0.8))
        }]
        XCTAssertTrue(Review.check(i).isEmpty)
    }

    /// A screen turned to its right (its right side further off, so shorter), beside a title.
    private func turned(right: Bool) -> [DeviceSample] {
        let near: CGFloat = 0.6, far: CGFloat = 0.5
        let (l, r) = right ? (near, far) : (far, near)
        let screen = [CGPoint(x: 0.6, y: 0.5 - l / 2), CGPoint(x: 0.85, y: 0.5 - r / 2),
                      CGPoint(x: 0.85, y: 0.5 + r / 2), CGPoint(x: 0.6, y: 0.5 + l / 2)]
        return stride(from: 0, through: 12, by: 0.25).map { DeviceSample(time: $0, screen: screen, body: screen) }
    }

    func testADeviceTurnedAwayFromTheTitleBesideItIsListed() {
        var t = title("Ship faster", at: 1, for: 4, y: 0.5)
        t.x = 0.3
        var i = input(.landscape)
        i.titles = [t]
        i.device = [.landscape: turned(right: true)]
        XCTAssertEqual(Review.check(i).map(\.kind), [.deviceTurnedAway])
        XCTAssertEqual(Review.turnedAwayTitles([t], aspect: .landscape, content: 12, device: turned(right: true))[t.id], -1)
        // Turned toward it, it's fine; so is a title above the device rather than beside it.
        i.device = [.landscape: turned(right: false)]
        XCTAssertTrue(Review.check(i).isEmpty)
        t.x = 0.72
        t.y = 0.08
        i.titles = [t]
        i.device = [.landscape: turned(right: true)]
        XCTAssertTrue(Review.check(i).filter { $0.kind == .deviceTurnedAway }.isEmpty)
    }

    func testThreeTypefacesAreListedAndTheOddOneOutChanged() {
        var a = title("Plan the week", at: 1, for: 3), b = title("Share it", at: 5, for: 3), c = title("Done", at: 9, for: 2)
        a.font = "New York"
        b.font = "New York"
        c.font = "SF Mono"
        var captions = CaptionTrack(cues: [CaptionCue(start: 1, end: 3, text: "Plan the whole week")])
        captions.style.font = "SF Pro Rounded"
        var i = input(.landscape)
        i.titles = [a, b, c]
        XCTAssertTrue(Review.check(i).filter { $0.kind == .tooManyFonts }.isEmpty)
        i.captions = captions
        XCTAssertEqual(Review.check(i).filter { $0.kind == .tooManyFonts }.count, 1)
        let fix = Review.fixTypefaces([a, b, c], captions: captions)
        XCTAssertEqual(fix?.changed, 1)
        XCTAssertEqual(fix?.titles.map(\.font), ["New York", "New York", "New York"])
        i.titles = fix?.titles ?? []
        XCTAssertTrue(Review.check(i).filter { $0.kind == .tooManyFonts }.isEmpty)
    }

    // MARK: The shapes exported

    /// Exported only in other shapes (Share mode's destinations), the canvas's own isn't checked,
    /// and what's found is said with the shape it's in.
    func testOnlyTheShapesExportedAreChecked() {
        var i = input(.portrait)
        i.titles = [title("Plan the week", at: 1, for: 4, y: 0.05)]
        i.otherAspects = [.landscape]
        i.canvasExported = false
        XCTAssertEqual(Review.check(i).map(\.aspect), [.landscape])
        XCTAssertTrue(Review.check(i).allSatisfy { $0.message.hasPrefix("Exported in 16:9") })
        // Too small captions are said once, whichever shapes.
        var small = CaptionTrack(cues: [CaptionCue(start: 1, end: 3, text: "Plan the whole week")])
        small.style.size = 0.02
        small.style.position = .middle
        i.captions = small
        i.otherAspects = [.landscape, .square]
        XCTAssertEqual(Review.check(i).filter { $0.kind == .captionsSmall }.count, 1)
    }

    // MARK: Captions

    private func captions(_ position: CaptionPosition) -> CaptionTrack {
        var c = CaptionTrack(cues: [CaptionCue(start: 1, end: 3, text: "Plan the whole week in one place")])
        c.style.position = position
        return c
    }

    func testCaptionsAtTheBottomOfA916VideoMoveUp() {
        var i = input(.portrait)
        i.captions = captions(.bottom)
        XCTAssertEqual(Review.check(i).map(\.kind), [.captionsCovered])
        let fix = Review.fixCaptions(i.captions, aspect: .portrait)
        XCTAssertTrue(fix.moved)
        XCTAssertEqual(fix.track.style.position, .lowerThird)
        i.captions = fix.track
        XCTAssertTrue(Review.check(i).isEmpty)
    }

    func testCaptionsAtTheBottomOfA169VideoAreFine() {
        var i = input(.landscape)
        i.captions = captions(.bottom)
        XCTAssertTrue(Review.check(i).isEmpty)
    }

    // MARK: Camera moves

    func testABriefZoomIsLengthenedUpToTheNextMove() {
        var a = CameraShot(kind: .zoomToArea, start: 1, duration: 0.6)
        a.id = UUID()
        let b = CameraShot(kind: .zoomToArea, start: 2.0, duration: 2)
        let fix = Review.fixZooms([a, b], content: 12)
        XCTAssertEqual(fix.lengthened, 1)
        XCTAssertEqual(fix.shots[0].duration, 1.0, accuracy: 1e-9)
        let alone = Review.fixZooms([a], content: 12)
        XCTAssertEqual(alone.shots[0].duration, Review.briefZoom, accuracy: 1e-9)
    }

    // MARK: Video seconds to recording seconds

    func testEditedRangesMapBackThroughSpeedAndCuts() {
        var e = EditList(duration: 10)
        _ = e.split(at: 4)
        e.setSpeed(2, segment: 1)
        // 0…4 plays 0…4; 4…7 plays 4…10 at twice the speed.
        let r = e.sourceRanges(editedFrom: 3, to: 5)
        XCTAssertEqual(r.count, 2)
        XCTAssertEqual(r[0].start, 3, accuracy: 1e-9)
        XCTAssertEqual(r[0].end, 4, accuracy: 1e-9)
        XCTAssertEqual(r[1].start, 4, accuracy: 1e-9)
        XCTAssertEqual(r[1].end, 6, accuracy: 1e-9)
    }

    // MARK: Contrast

    func testWhiteWordsOverAWhiteScreenAreHardToRead() {
        let white = Review.luminance(Rgb(r: 1, g: 1, b: 1))
        let screen = Review.luminance(Rgb(r: 0.95, g: 0.95, b: 0.97))
        let backdrop = Review.luminance(Rgb(r: 0.2, g: 0.25, b: 0.7))
        XCTAssertTrue(Review.hardToRead(text: white, behind: Array(repeating: screen, count: 20), samples: 27))
        XCTAssertFalse(Review.hardToRead(text: white, behind: Array(repeating: backdrop, count: 27), samples: 27))
        // Mostly over the backdrop, a corner over the screen: still reads.
        XCTAssertFalse(Review.hardToRead(text: white, behind: Array(repeating: screen, count: 5), samples: 27))
    }

    func testABackingIsDarkBehindLightWordsAndLightBehindDarkOnes() {
        var t = Title()
        XCTAssertLessThan(Review.luminance(Review.backed(t).backgroundColor), 0.1)
        XCTAssertEqual(Review.backed(t).background, .pill)
        t.color = Rgb(r: 0.1, g: 0.1, b: 0.1)
        XCTAssertGreaterThan(Review.luminance(Review.backed(t).backgroundColor), 0.8)
        XCTAssertTrue(Review.carriesItsOwnContrast(Review.backed(t)))
    }

    // MARK: A new shape

    /// Going from 16:9 to 9:16 moves what the apps would cover, and nothing else about it.
    func testANewShapeMovesTextClearAndChangesNothingElse() {
        let t = title("Plan the week", at: 1, for: 3, y: 0.84)
        let fit = Review.fitToShape(titles: [t], captions: captions(.bottom), aspect: .portrait)
        XCTAssertEqual(fit.movedTitles, 1)
        XCTAssertTrue(fit.movedCaptions)
        XCTAssertEqual(fit.captions.style.position, .lowerThird)
        let moved = fit.titles[0]
        XCTAssertLessThanOrEqual(Review.bounds(moved, aspect: .portrait).maxY, 1 - Review.socialBands.bottom)
        XCTAssertEqual(moved.start, t.start)
        XCTAssertEqual(moved.duration, t.duration)
        XCTAssertEqual(moved.size, t.size)
        XCTAssertEqual(moved.text, t.text)
        // Already in place in 16:9: nothing to do.
        XCTAssertFalse(Review.fitToShape(titles: [t], captions: captions(.bottom), aspect: .landscape).changed)
    }

    /// A headline beside the device, its words replaced by longer ones that run to the frame's
    /// edge on one line, goes onto two lines and moves in only as far as it must, rather than sliding across the frame.
    func testAHeadlineTooNearTheEdgeGoesOnTwoLinesInPlace() {
        var t = Title()
        t.text = "Demo videos in minutes"
        (t.size, t.x, t.y, t.align, t.depth) = (0.102, 0.19, 0.5, .left, .back)
        var placed = t
        _ = Review.place(&placed, aspect: .landscape)
        XCTAssertEqual(placed.text, "Demo videos\nin minutes")
        XCTAssertEqual(placed.size, t.size)
        XCTAssertEqual(placed.y, t.y, accuracy: 0.001)
        // In from the edge only as far as it must: its far edge short of the frame's middle,
        // where one line slid in would cross into the device's half.
        let b = Review.bounds(placed, aspect: .landscape)
        XCTAssertGreaterThanOrEqual(b.minX, Review.safeArea(.landscape).minX - 0.002)
        XCTAssertLessThan(b.maxX, 0.42)
    }
}

