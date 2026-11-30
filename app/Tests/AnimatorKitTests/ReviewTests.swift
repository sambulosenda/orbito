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

    /// The device's screen held still from 0 to 12 s, every quarter second.
    private func device(_ screen: CGRect, from: Double = 0, to: Double = 12) -> [DeviceSample] {
        stride(from: from, through: to, by: 0.25).map { DeviceSample(time: $0, screen: screen) }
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
        i.device = device(screen(topThrough: t))
        XCTAssertEqual(Review.check(i).map(\.kind), [.titleOnDevice])
        // Clear of it, or wholly over the screen, it's fine.
        i.device = device(CGRect(x: 0.2, y: 0.5, width: 0.6, height: 0.4))
        XCTAssertTrue(Review.check(i).isEmpty)
        i.device = device(CGRect(x: 0.05, y: 0.15, width: 0.9, height: 0.6))
        XCTAssertTrue(Review.check(i).isEmpty)
    }

    /// Behind the device, any of it the device covers is hidden.
    func testATitleBehindTheDeviceIsListedWhereverItCovers() {
        var t = title("Plan the week", at: 1, for: 4, y: 0.3)
        t.depth = .back
        var i = input(.portrait)
        i.titles = [t]
        i.device = device(CGRect(x: 0.05, y: 0.15, width: 0.9, height: 0.6))
        XCTAssertEqual(Review.check(i).map(\.kind), [.titleOnDevice])
    }

    /// The device passing over a title for a moment (a move, its entrance) isn't listed.
    func testADeviceCrossingBrieflyIsNotListed() {
        let t = title("Plan the week", at: 1, for: 4, y: 0.3)
        var i = input(.portrait)
        i.titles = [t]
        i.device = device(screen(topThrough: t), from: 1, to: 2) + device(CGRect(x: 0.2, y: 0.5, width: 0.6, height: 0.4), from: 2.25, to: 12)
        XCTAssertTrue(Review.check(i).isEmpty)
    }

    /// Moved out from under the apps' interface, a title would land across the device: it stays,
    /// and the review lists it.
    func testATitleIsNotMovedOntoTheDevice() {
        let t = title("Every setting, in one calm place", at: 1, for: 4, y: 0.08)
        // Where it would go without the device.
        let free = Review.fixTitles([t], aspect: .portrait, content: 12).titles[0]
        XCTAssertNotEqual(free.y, t.y)
        let screen = screen(topThrough: free)
        let fix = Review.fixTitles([t], aspect: .portrait, content: 12, device: device(screen))
        XCTAssertEqual(fix.moved, 0)
        XCTAssertEqual(fix.titles[0], t)
        var i = input(.portrait)
        i.titles = fix.titles
        i.device = device(screen)
        XCTAssertEqual(Review.check(i).map(\.kind), [.titleCovered])
        // With room above the device, it moves as before.
        let low = CGRect(x: 0.2, y: Review.bounds(free, aspect: .portrait).maxY + 0.05, width: 0.6, height: 0.5)
        XCTAssertEqual(Review.fixTitles([t], aspect: .portrait, content: 12, device: device(low)).titles[0], free)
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
}

